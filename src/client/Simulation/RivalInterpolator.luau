--!strict
-- Smooth 60 FPS CFrame Interpolator for 8 Lane Runners & Parallel Maglev Express
-- Consumes 20Hz 32-byte Rem_RaceSnapshot packets for stutter-free visuals.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)

local LANE_SPACING_STUDS = 6.5
local MAGLEV_X_OFFSET = -34.0

local RivalInterpolator = {}
RivalInterpolator.__index = RivalInterpolator

export type RivalInterpolatorInstance = typeof(setmetatable(
	{} :: {
		_trackLengthStuds: number,
		_targetLanePos: { number },
		_displayLanePos: { number },
		_laneSpeeds: { number },
		_laneOverdrive: { boolean },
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
		_trackLengthStuds = getTrackLengthStuds(),
		_targetLanePos = zeros,
		_displayLanePos = display,
		_laneSpeeds = speeds,
		_laneOverdrive = overdrive,
		_targetMaglevPos = 0,
		_displayMaglevPos = 0,
	}, RivalInterpolator)
end

function RivalInterpolator.Reset(self: RivalInterpolatorInstance)
	for i = 1, GameTypes.MAX_LANES do
		self._targetLanePos[i] = 0
		self._displayLanePos[i] = 0
		self._laneSpeeds[i] = 0
		self._laneOverdrive[i] = false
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
			self._laneSpeeds[i] = lane.speedNorm
			self._laneOverdrive[i] = lane.isOverdrive
		end
	end
end

function RivalInterpolator.Step(
	self: RivalInterpolatorInstance,
	dt: number,
	localLaneIndex: number?,
	localPredictedPosNorm: number?
)
	local arena = workspace:FindFirstChild("ActiveArena")
	if not arena then
		return
	end

	local alpha = 1 - math.exp(-dt * 18)

	-- Smooth Maglev Express Bullet Train
	self._displayMaglevPos += (self._targetMaglevPos - self._displayMaglevPos) * alpha
	local maglev = arena:FindFirstChild("MaglevExpressHead")
	if maglev and maglev:IsA("BasePart") then
		maglev.CFrame = CFrame.new(
			MAGLEV_X_OFFSET,
			maglev.Size.Y * 0.5,
			self._displayMaglevPos * self._trackLengthStuds
		)
	end

	-- Smooth all 8 lanes (preferring client-predicted position for local lane)
	for i = 1, GameTypes.MAX_LANES do
		local target = if (localLaneIndex == i and localPredictedPosNorm ~= nil)
			then localPredictedPosNorm
			else self._targetLanePos[i]
		self._displayLanePos[i] += (target - self._displayLanePos[i]) * alpha

		local part = arena:FindFirstChild(string.format("LaneRunner_%d", i))
		if part and part:IsA("BasePart") then
			local lx = (i - 4.5) * LANE_SPACING_STUDS
			part.CFrame =
				CFrame.new(lx, part.Size.Y * 0.5, self._displayLanePos[i] * self._trackLengthStuds)
		end
	end
end

function RivalInterpolator.GetLaneWorldPosition(
	self: RivalInterpolatorInstance,
	laneIndex: number
): Vector3
	local lx = (laneIndex - 4.5) * LANE_SPACING_STUDS
	local z = (self._displayLanePos[laneIndex] or 0) * self._trackLengthStuds
	return Vector3.new(lx, 3.1, z)
end

function RivalInterpolator.GetMaglevPosNorm(self: RivalInterpolatorInstance): number
	return self._displayMaglevPos
end

return RivalInterpolator
