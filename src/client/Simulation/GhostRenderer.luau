--!strict
-- Client Holographic Ghost Runner Renderer (PB Ghost + Server #1 Ghost)
-- Event-aware: scales along active event's actual track/canyon/tower geometry and only renders
-- when a valid ghost buffer exists for the active eventId.
-- Cleans up deterministically via Wally Janitor on every heat reset.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local GhostCodec = require(ReplicatedStorage.Shared.MathCore.GhostCodec)
local GhostLaneAllocator = require(ReplicatedStorage.Shared.MathCore.GhostLaneAllocator)

local LANE_SPACING_STUDS = ActiveProfile.arenaLayout.sprintLaneSpacingStuds
local TOWER_LANE_SPACING_STUDS = ActiveProfile.arenaLayout.towerLaneSpacingStuds
local INITIAL_TOWER_HEIGHT = ActiveProfile.arenaLayout.towerInitialHeightStuds

local GhostRenderer = {}
GhostRenderer.__index = GhostRenderer

export type GhostRendererInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_enabled: boolean,
		_activeEventId: string,
		_payloadEventId: string?,
		_trackLengthStuds: number,
		_runwayLengthStuds: number,
		_canyonLengthStuds: number,
		_pbBuf: buffer?,
		_pbLabel: string,
		_serverBuf: buffer?,
		_serverLabel: string,
		_pbPart: BasePart?,
		_serverPart: BasePart?,
		_pbLaneIdx: number,
		_serverLaneIdx: number,
	},
	GhostRenderer
))

local function readEventGeometry(): (number, number, number)
	local trackLen = 357.14
	local runwayLen = 160.0
	local canyonLen = 680.0
	for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
		if ev.id == "slice_01_turbo_sprint" then
			trackLen = (ev.parameters.trackLengthStuds :: number?) or trackLen
		elseif ev.id == "ev01_aero_glider" then
			runwayLen = (ev.parameters.runwayLengthStuds :: number?) or runwayLen
			canyonLen = (ev.parameters.canyonLengthStuds :: number?) or canyonLen
		end
	end
	return trackLen, runwayLen, canyonLen
end

local timing: { [string]: { [string]: any } } = {}
for _, ev in ActiveProfile.stagesOrEvents do
	if ev.id == "ev07_reflex_sniper" or ev.id == "ev08_hyper_hurdle" then
		timing[ev.id] = ev.parameters
	end
end
local function laneXForEvent(eventId: string, laneIndex: number): number
	local spacing = if timing[eventId]
		then timing[eventId].laneSpacing
		elseif eventId == "ev02_tower_breaker" then TOWER_LANE_SPACING_STUDS
		else LANE_SPACING_STUDS
	return (laneIndex - 4.5) * spacing
end

local function formatGhostScore(val: number, scoreUnit: string?): string
	if scoreUnit == "pts" then
		return string.format("%d PTS", val)
	end
	if scoreUnit == "m" then
		return string.format("%.1fm", val)
	end
	return string.format("%.2fs", val)
end

local function spawnGhostPart(
	name: string,
	color: Color3,
	labelText: string,
	initialCf: CFrame,
	sizeVec: Vector3,
	parent: Instance
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Material = Enum.Material.ForceField
	part.Color = color
	part.Transparency = 0.35
	part.Size = sizeVec
	part.CFrame = initialCf
	part.Parent = parent

	local bill = Instance.new("BillboardGui")
	bill.Size = UDim2.fromOffset(156, 26)
	bill.StudsOffset = Vector3.new(0, sizeVec.Y * 0.5 + 1.5, 0)
	bill.AlwaysOnTop = true
	bill.Parent = part

	local txt = Instance.new("TextLabel")
	txt.Size = UDim2.fromScale(1, 1)
	txt.BackgroundTransparency = 0.35
	txt.BackgroundColor3 = Color3.fromRGB(16, 22, 34)
	txt.Font = Enum.Font.GothamBlack
	txt.TextSize = 11
	txt.TextColor3 = color
	txt.Text = labelText
	txt.Parent = bill

	return part
end

function GhostRenderer.new(): GhostRendererInstance
	local trackLen, runwayLen, canyonLen = readEventGeometry()
	return setmetatable({
		_janitor = Janitor.new(),
		_enabled = false,
		_activeEventId = "slice_01_turbo_sprint",
		_payloadEventId = nil :: string?,
		_trackLengthStuds = trackLen,
		_runwayLengthStuds = runwayLen,
		_canyonLengthStuds = canyonLen,
		_pbBuf = nil :: buffer?,
		_pbLabel = "PB GHOST",
		_serverBuf = nil :: buffer?,
		_serverLabel = "SERVER #1",
		_pbPart = nil :: BasePart?,
		_serverPart = nil :: BasePart?,
		_pbLaneIdx = 2,
		_serverLaneIdx = 3,
	}, GhostRenderer)
end

function GhostRenderer.SetEventId(self: GhostRendererInstance, eventId: string)
	if self._activeEventId ~= eventId then
		self._activeEventId = eventId
		self:Clear()
	end
end

function GhostRenderer.Clear(self: GhostRendererInstance)
	self._janitor:Cleanup()
	self._pbPart = nil
	self._serverPart = nil
end

function GhostRenderer.SetGhostPayload(
	self: GhostRendererInstance,
	payload: any,
	localLaneIndex: number,
	occupiedLanes: { number }?
)
	self:Clear()
	if type(payload) ~= "table" or payload.enabled ~= true then
		self._enabled = false
		self._payloadEventId = nil
		self._pbBuf = nil
		self._serverBuf = nil
		return
	end

	self._enabled = true
	self._payloadEventId = if type(payload.eventId) == "string" then payload.eventId else nil
	self._pbBuf = if type(payload.pbGhostBuf) == "buffer"
			and GhostCodec.IsSupportedByteLength(buffer.len(payload.pbGhostBuf))
		then payload.pbGhostBuf
		else nil
	self._serverBuf = if type(payload.serverBestBuf) == "buffer"
			and GhostCodec.IsSupportedByteLength(buffer.len(payload.serverBestBuf))
		then payload.serverBestBuf
		else nil

	local unit = if type(payload.scoreUnit) == "string" then payload.scoreUnit else "sec"
	self._pbLabel = if type(payload.pbTimeSec) == "number"
		then string.format("PB GHOST (%s)", formatGhostScore(payload.pbTimeSec, unit))
		else "PB GHOST"
	self._serverLabel = if type(payload.serverBestHolder) == "string"
			and type(payload.serverBestTimeSec) == "number"
		then string.format(
			"#1 %s (%s)",
			payload.serverBestHolder,
			formatGhostScore(payload.serverBestTimeSec, unit)
		)
		else "SERVER #1 GHOST"

	self._pbLaneIdx, self._serverLaneIdx =
		GhostLaneAllocator.PickNonCollidingLanes(localLaneIndex, occupiedLanes, GameTypes.MAX_LANES)
end

function GhostRenderer.UpdateOccupiedLanes(
	self: GhostRendererInstance,
	localLaneIndex: number,
	occupiedLanes: { number }?
)
	self._pbLaneIdx, self._serverLaneIdx =
		GhostLaneAllocator.PickNonCollidingLanes(localLaneIndex, occupiedLanes, GameTypes.MAX_LANES)
end

function GhostRenderer._computePose(
	self: GhostRendererInstance,
	laneIdx: number,
	progress: number,
	endpoint: number?
): (CFrame, Vector3)
	local x = laneXForEvent(self._activeEventId, laneIdx)
	local p = math.clamp(progress, 0, 1)

	if self._activeEventId == "ev08_hyper_hurdle" then
		local config = timing[self._activeEventId]
		return CFrame.new(x, 3, p * (config.count + 1) * config.gateSpacing),
			Vector3.new(2.4, 6, 1.8)
	elseif self._activeEventId == "ev07_reflex_sniper" then
		local h = math.max(0.2, 10 * p)
		return CFrame.new(x, h / 2, 14), Vector3.new(2, h, 0.5)
	elseif self._activeEventId == "ev01_aero_glider" then
		local zPos: number
		local yPos: number
		if p <= 0.25 then
			local runFrac = p / 0.25
			zPos = runFrac * self._runwayLengthStuds
			yPos = 31.0
		else
			local glideFrac = (p - 0.25) / 0.75
			zPos = self._runwayLengthStuds + glideFrac * self._canyonLengthStuds
			-- Horizontal ease is 1 - (1 - t)^2, relative to this replay's landing distance.
			local ratio = math.clamp((p - 0.25) / math.max(1e-6, (endpoint or 1) - 0.25), 0, 1)
			local t = 1 - math.sqrt(1 - ratio)
			local alt = 4 * t * (1 - t)
			yPos = 3.0 + alt * 46.0 + (1 - t) * 26.0
		end
		return CFrame.new(x, yPos, zPos), Vector3.new(2.4, 5.8, 1.8)
	elseif self._activeEventId == "ev02_tower_breaker" then
		local h = math.max(0.8, INITIAL_TOWER_HEIGHT * (1 - p))
		return CFrame.new(x, h * 0.5, 6.0), Vector3.new(4.8, h, 4.8)
	end

	return CFrame.new(x, 3.1, p * self._trackLengthStuds), Vector3.new(2.4, 6.2, 1.8)
end

function GhostRenderer._ensurePartsSpawned(self: GhostRendererInstance)
	if not self._enabled then
		return
	end
	if self._payloadEventId ~= nil and self._payloadEventId ~= self._activeEventId then
		return
	end
	local arena = workspace:FindFirstChild("ActiveArena")
	if not arena then
		return
	end

	if self._pbBuf and (not self._pbPart or not self._pbPart.Parent) then
		local cf, sz = self:_computePose(self._pbLaneIdx, 0)
		local p = spawnGhostPart(
			"GhostRunner_PB",
			Color3.fromRGB(0, 212, 255),
			self._pbLabel,
			cf,
			sz,
			arena
		)
		self._janitor:Add(p, "Destroy")
		self._pbPart = p
	end

	if self._serverBuf and (not self._serverPart or not self._serverPart.Parent) then
		local cf, sz = self:_computePose(self._serverLaneIdx, 0)
		local s = spawnGhostPart(
			"GhostRunner_ServerBest",
			Color3.fromRGB(255, 208, 0),
			self._serverLabel,
			cf,
			sz,
			arena
		)
		self._janitor:Add(s, "Destroy")
		self._serverPart = s
	end
end

local function landing(eventId: string, buf: buffer): number?
	if eventId ~= "ev01_aero_glider" then
		return nil
	end
	return buffer.readu16(buf, buffer.len(buf) - 2) / 65535
end

function GhostRenderer.Step(self: GhostRendererInstance, elapsedSec: number)
	if not self._enabled then
		return
	end
	if self._payloadEventId ~= nil and self._payloadEventId ~= self._activeEventId then
		return
	end
	self:_ensurePartsSpawned()

	if self._pbPart and self._pbBuf then
		local progress = GhostCodec.EvaluateAt(self._pbBuf, elapsedSec)
		local cf, sz =
			self:_computePose(self._pbLaneIdx, progress, landing(self._activeEventId, self._pbBuf))
		self._pbPart.Size = sz
		self._pbPart.CFrame = cf
	end

	if self._serverPart and self._serverBuf then
		local progress = GhostCodec.EvaluateAt(self._serverBuf, elapsedSec)
		local cf, sz = self:_computePose(
			self._serverLaneIdx,
			progress,
			landing(self._activeEventId, self._serverBuf)
		)
		self._serverPart.Size = sz
		self._serverPart.CFrame = cf
	end
end

return GhostRenderer
