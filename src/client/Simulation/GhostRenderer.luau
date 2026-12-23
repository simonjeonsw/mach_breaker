--!strict
-- Client Holographic Ghost Runner Renderer (PB Ghost + Server #1 Ghost)
-- Renders translucent neon holographic runners synced smoothly to GhostCodec.EvaluateAt(buf, elapsedSec).
-- Cleans up deterministically via Wally Janitor on every heat reset.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local GhostCodec = require(ReplicatedStorage.Shared.MathCore.GhostCodec)

local LANE_SPACING_STUDS = 6.5

local GhostRenderer = {}
GhostRenderer.__index = GhostRenderer

export type GhostRendererInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_enabled: boolean,
		_trackLengthStuds: number,
		_pbBuf: buffer?,
		_pbLabel: string,
		_serverBuf: buffer?,
		_serverLabel: string,
		_pbPart: BasePart?,
		_serverPart: BasePart?,
		_pbLaneX: number,
		_serverLaneX: number,
	},
	GhostRenderer
))

local function getEv00TrackLength(): number
	for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
		if ev.id == "slice_01_turbo_sprint" then
			return (ev.parameters.trackLengthStuds :: number?) or 357.14
		end
	end
	return 357.14
end

local function laneX(laneIndex: number): number
	return (laneIndex - 4.5) * LANE_SPACING_STUDS
end

local function spawnGhostPart(
	name: string,
	color: Color3,
	labelText: string,
	xPos: number,
	parent: Instance
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.Material = Enum.Material.ForceField
	part.Color = color
	part.Transparency = 0.35
	part.Size = Vector3.new(2.4, 6.2, 1.8)
	part.CFrame = CFrame.new(xPos, 3.1, 0)
	part.Parent = parent

	local bill = Instance.new("BillboardGui")
	bill.Size = UDim2.fromOffset(140, 26)
	bill.StudsOffset = Vector3.new(0, 4.2, 0)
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
	return setmetatable({
		_janitor = Janitor.new(),
		_enabled = false,
		_trackLengthStuds = getEv00TrackLength(),
		_pbBuf = nil :: buffer?,
		_pbLabel = "PB GHOST",
		_serverBuf = nil :: buffer?,
		_serverLabel = "SERVER #1",
		_pbPart = nil :: BasePart?,
		_serverPart = nil :: BasePart?,
		_pbLaneX = laneX(2),
		_serverLaneX = laneX(3),
	}, GhostRenderer)
end

function GhostRenderer.Clear(self: GhostRendererInstance)
	self._janitor:Cleanup()
	self._pbPart = nil
	self._serverPart = nil
end

function GhostRenderer.SetGhostPayload(
	self: GhostRendererInstance,
	payload: any,
	localLaneIndex: number
)
	self:Clear()
	if type(payload) ~= "table" or payload.enabled ~= true then
		self._enabled = false
		self._pbBuf = nil
		self._serverBuf = nil
		return
	end

	self._enabled = true
	self._pbBuf = if type(payload.pbGhostBuf) == "buffer"
			and GhostCodec.IsSupportedByteLength(buffer.len(payload.pbGhostBuf))
		then payload.pbGhostBuf
		else nil
	self._serverBuf = if type(payload.serverBestBuf) == "buffer"
			and GhostCodec.IsSupportedByteLength(buffer.len(payload.serverBestBuf))
		then payload.serverBestBuf
		else nil

	self._pbLabel = if type(payload.pbTimeSec) == "number"
		then string.format("PB GHOST (%.2fs)", payload.pbTimeSec)
		else "PB GHOST"
	self._serverLabel = if type(payload.serverBestHolder) == "string"
			and type(payload.serverBestTimeSec) == "number"
		then string.format("#1 %s (%.2fs)", payload.serverBestHolder, payload.serverBestTimeSec)
		else "SERVER #1 GHOST"

	local pbLane = (localLaneIndex % 8) + 1
	local srvLane = ((localLaneIndex + 1) % 8) + 1
	self._pbLaneX = laneX(pbLane)
	self._serverLaneX = laneX(srvLane)
end

function GhostRenderer._ensurePartsSpawned(self: GhostRendererInstance)
	if not self._enabled then
		return
	end
	local arena = workspace:FindFirstChild("ActiveArena")
	if not arena then
		return
	end

	if self._pbBuf and (not self._pbPart or not self._pbPart.Parent) then
		local p = spawnGhostPart(
			"GhostRunner_PB",
			Color3.fromRGB(0, 212, 255),
			self._pbLabel,
			self._pbLaneX,
			arena
		)
		self._janitor:Add(p, "Destroy")
		self._pbPart = p
	end

	if self._serverBuf and (not self._serverPart or not self._serverPart.Parent) then
		local s = spawnGhostPart(
			"GhostRunner_ServerBest",
			Color3.fromRGB(255, 208, 0),
			self._serverLabel,
			self._serverLaneX,
			arena
		)
		self._janitor:Add(s, "Destroy")
		self._serverPart = s
	end
end

function GhostRenderer.Step(self: GhostRendererInstance, elapsedSec: number)
	if not self._enabled then
		return
	end
	self:_ensurePartsSpawned()

	if self._pbPart and self._pbBuf then
		local progress = GhostCodec.EvaluateAt(self._pbBuf, elapsedSec)
		self._pbPart.CFrame = CFrame.new(self._pbLaneX, 3.1, progress * self._trackLengthStuds)
	end

	if self._serverPart and self._serverBuf then
		local progress = GhostCodec.EvaluateAt(self._serverBuf, elapsedSec)
		self._serverPart.CFrame =
			CFrame.new(self._serverLaneX, 3.1, progress * self._trackLengthStuds)
	end
end

return GhostRenderer
