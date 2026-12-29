--!strict
-- Smooth 60 FPS CFrame Interpolator for 8 Lane Runners & Parallel 3-Car Maglev Express
-- Event-aware:
--   - slice_01_turbo_sprint: interpolates 8 LaneRunners + 3-car Maglev along +Z from 20Hz snapshot.
--   - ev01_aero_glider & ev02_tower_breaker: preserves authoritative server-driven 3D positions
--     (never flattens Y to 3.1 during glider runway/flight, and never drives LaneRunner down Z in Tower Breaker).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local EntityVisualAdapter = require(ReplicatedStorage.Shared.Visuals.EntityVisualAdapter)

local LANE_SPACING_STUDS = ActiveProfile.arenaLayout.sprintLaneSpacingStuds
local TOWER_LANE_SPACING_STUDS = ActiveProfile.arenaLayout.towerLaneSpacingStuds
local MAGLEV_X_OFFSET = ActiveProfile.arenaLayout.maglevXOffsetStuds
local MAGLEV_CAR_SPACING_STUDS = ActiveProfile.arenaLayout.maglevCarSpacingStuds

local RivalInterpolator = {}
RivalInterpolator.__index = RivalInterpolator

export type RivalInterpolatorInstance = typeof(setmetatable(
	{} :: {
		_activeEventId: string,
		_trackLengthStuds: number,
		_targetLanePos: { number },
		_displayLanePos: { number },
		_laneSpeeds: { number },
		_laneOverdrive: { boolean },
		_laneFinished: { boolean },
		_targetMaglevPos: number,
		_displayMaglevPos: number,
	},
	RivalInterpolator
))

local function getTrackLengthStuds(): number
	for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
		if ev.id == "slice_01_turbo_sprint" then
			return ev.parameters.trackLengthStuds :: number
		end
	end
	return 357.14
end

function RivalInterpolator.new(): RivalInterpolatorInstance
	local zeros = table.create(GameTypes.MAX_LANES, 0)
	local display = table.create(GameTypes.MAX_LANES, 0)
	local speeds = table.create(GameTypes.MAX_LANES, 0)
	local overdrive = table.create(GameTypes.MAX_LANES, false)

	return setmetatable({
		_activeEventId = "slice_01_turbo_sprint",
		_trackLengthStuds = getTrackLengthStuds(),
		_targetLanePos = zeros,
		_displayLanePos = display,
		_laneSpeeds = speeds,
		_laneOverdrive = overdrive,
		_laneFinished = table.create(GameTypes.MAX_LANES, false),
		_targetMaglevPos = 0,
		_displayMaglevPos = 0,
	}, RivalInterpolator)
end

function RivalInterpolator.SetEventId(self: RivalInterpolatorInstance, eventId: string)
	self._activeEventId = eventId
end

function RivalInterpolator.Reset(self: RivalInterpolatorInstance)
	for i = 1, GameTypes.MAX_LANES do
		self._targetLanePos[i] = 0
		self._displayLanePos[i] = 0
		self._laneSpeeds[i] = 0
		self._laneOverdrive[i] = false
		self._laneFinished[i] = false
	end
	self._targetMaglevPos = 0
	self._displayMaglevPos = 0
end

function RivalInterpolator.IngestSnapshot(
	self: RivalInterpolatorInstance,
	snapshot: GameTypes.RaceSnapshot
)
	self._targetMaglevPos = snapshot.maglevPosNorm
	for i = 1, GameTypes.MAX_LANES do
		local lane = snapshot.lanes[i]
		if lane then
			self._targetLanePos[i] = lane.posNorm
			self._laneFinished[i] = lane.isFinished
			local stopped = self._activeEventId == "slice_01_turbo_sprint" and lane.isFinished
			self._laneSpeeds[i] = if stopped then 0 else lane.speedNorm
			self._laneOverdrive[i] = not stopped and lane.isOverdrive
		end
	end
end

function RivalInterpolator.Step(
	self: RivalInterpolatorInstance,
	dt: number,
	localLaneIndex: number?,
	localPredictedPosNorm: number?
)
	local alpha = 1 - math.exp(-dt * 18)
	self._displayMaglevPos += (self._targetMaglevPos - self._displayMaglevPos) * alpha

	-- Multi-Event Sync Fix #1:
	-- Only overwrite LaneRunner & Maglev CFrames during slice_01_turbo_sprint.
	-- For ev01_aero_glider and ev02_tower_breaker, let authoritative server-replicated CFrames drive world positions!
	if self._activeEventId ~= "slice_01_turbo_sprint" then
		for i = 1, GameTypes.MAX_LANES do
			self._displayLanePos[i] += (self._targetLanePos[i] - self._displayLanePos[i]) * alpha
		end
		return
	end

	local arena = workspace:FindFirstChild("ActiveArena")
	if not arena then
		return
	end

	-- Smooth 3-Car Maglev Express Bullet Train facing +Z (yaw = math.pi) grounded at Y = 0
	local maglevZ = self._displayMaglevPos * self._trackLengthStuds
	local maglev = arena:FindFirstChild("MaglevExpressHead")
	if maglev and EntityVisualAdapter.IsVisualEntity(maglev) then
		EntityVisualAdapter.SetWorldPose(maglev, Vector3.new(MAGLEV_X_OFFSET, 0, maglevZ), math.pi)
	end
	for carIdx = 1, 2 do
		local car = arena:FindFirstChild(string.format("MaglevExpressCar_%d", carIdx))
		if car and EntityVisualAdapter.IsVisualEntity(car) then
			EntityVisualAdapter.SetWorldPose(
				car,
				Vector3.new(MAGLEV_X_OFFSET, 0, maglevZ - carIdx * MAGLEV_CAR_SPACING_STUDS),
				math.pi
			)
		end
	end

	-- Smooth all 8 sprint lanes (Native R15 avatars & AI Bot exosuits facing +Z, feet planted at Y = 0)
	for i = 1, GameTypes.MAX_LANES do
		local target = if (localLaneIndex == i and localPredictedPosNorm ~= nil)
			then localPredictedPosNorm
			else self._targetLanePos[i]
		self._displayLanePos[i] += (target - self._displayLanePos[i]) * alpha

		local entity = arena:FindFirstChild(string.format("LaneRunner_%d", i))
		if entity and EntityVisualAdapter.IsVisualEntity(entity) then
			local lx = (i - 4.5) * LANE_SPACING_STUDS
			EntityVisualAdapter.SetWorldPose(
				entity,
				Vector3.new(lx, 0, self._displayLanePos[i] * self._trackLengthStuds),
				math.pi
			)
		end
	end
end

function RivalInterpolator.GetLaneWorldPosition(
	self: RivalInterpolatorInstance,
	laneIndex: number
): Vector3
	-- For Ev01 Aero Glider & Ev02 Tower Breaker, always read the authoritative server-driven entity position!
	if self._activeEventId ~= "slice_01_turbo_sprint" then
		local arena = workspace:FindFirstChild("ActiveArena")
		if arena then
			local entity = arena:FindFirstChild(string.format("LaneRunner_%d", laneIndex))
			if entity and EntityVisualAdapter.IsVisualEntity(entity) then
				return EntityVisualAdapter.GetWorldPosition(entity)
			end
		end
		local spacing = if self._activeEventId == "ev02_tower_breaker"
			then TOWER_LANE_SPACING_STUDS
			else LANE_SPACING_STUDS
		local lx = (laneIndex - 4.5) * spacing
		local fallbackY = if self._activeEventId == "ev01_aero_glider" then 31.0 else 3.1
		return Vector3.new(lx, fallbackY, 0)
	end

	local lx = (laneIndex - 4.5) * LANE_SPACING_STUDS
	local z = (self._displayLanePos[laneIndex] or 0) * self._trackLengthStuds
	return Vector3.new(lx, 3.1, z)
end

function RivalInterpolator.IsFinished(self: RivalInterpolatorInstance, laneIndex: number): boolean
	return self._laneFinished[laneIndex] == true
end

function RivalInterpolator.GetLaneSnapshot(
	self: RivalInterpolatorInstance,
	laneIndex: number
): (number, number, boolean)
	return if self._activeEventId == "ev02_tower_breaker"
		then self._targetLanePos[laneIndex] or 0
		else self._displayLanePos[laneIndex] or 0,
		self._laneSpeeds[laneIndex] or 0,
		self._laneOverdrive[laneIndex] == true
end

function RivalInterpolator.GetLocalGliderAngleNorm(
	self: RivalInterpolatorInstance,
	laneIndex: number,
	angleMinDeg: number,
	angleMaxDeg: number
): number
	local arena = workspace:FindFirstChild("ActiveArena")
	if arena then
		local part = arena:FindFirstChild(string.format("LaneRunner_%d", laneIndex))
		if part then
			local attr = part:GetAttribute("LaunchAngleDeg")
			if type(attr) == "number" then
				return math.clamp(
					(attr - angleMinDeg) / math.max(1, angleMaxDeg - angleMinDeg),
					0,
					1
				)
			end
		end
	end
	return self._displayMaglevPos
end

function RivalInterpolator.GetLeaderPosNorm(
	self: RivalInterpolatorInstance,
	localLaneIndex: number?,
	localPosNorm: number?
): number
	local leader = 0.0
	for i = 1, GameTypes.MAX_LANES do
		local lanePos = if (localLaneIndex == i and type(localPosNorm) == "number")
			then localPosNorm
			else (self._targetLanePos[i] or 0)
		if lanePos > leader then
			leader = lanePos
		end
	end
	if type(localPosNorm) == "number" and localPosNorm > leader then
		leader = localPosNorm
	end
	return leader
end

function RivalInterpolator.GetLocalGliderPhase(
	_self: RivalInterpolatorInstance,
	laneIndex: number
): string
	local arena = workspace:FindFirstChild("ActiveArena")
	if arena then
		local entity = arena:FindFirstChild(string.format("LaneRunner_%d", laneIndex))
		if entity then
			local phaseAttr = entity:GetAttribute("GliderPhase")
			if type(phaseAttr) == "string" then
				return phaseAttr
			end
		end
	end
	return "RUNWAY"
end

function RivalInterpolator.GetMaglevPosNorm(self: RivalInterpolatorInstance): number
	return self._displayMaglevPos
end

return RivalInterpolator
