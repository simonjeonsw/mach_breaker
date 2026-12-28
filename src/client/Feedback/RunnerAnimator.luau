--!strict
-- Client 60fps R15 Avatar Runner Animator (Velocity-Coupled Idle <-> Sprint Transition)
-- Watches LaneRunner_<idx> Models inside Workspace.ActiveArena containing a Humanoid + Animator,
-- safely loads IdleAnimId & RunAnimId attributes, scales sprint cadence to normalized velocity u,
-- and cleans up deterministically via Janitor on heat reset.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local RunnerAnimPolicy = require(ReplicatedStorage.Shared.MathCore.RunnerAnimPolicy)

type RunnerTrackEntry = {
	model: Model,
	runTrack: AnimationTrack?,
	idleTrack: AnimationTrack?,
	lastSpeed: number,
	mode: "NONE" | "IDLE" | "RUN",
}

local RunnerAnimator = {}
RunnerAnimator.__index = RunnerAnimator

export type RunnerAnimatorInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_entries: { [number]: RunnerTrackEntry },
	},
	RunnerAnimator
))

function RunnerAnimator.new(): RunnerAnimatorInstance
	return setmetatable({
		_janitor = Janitor.new(),
		_entries = {} :: { [number]: RunnerTrackEntry },
	}, RunnerAnimator)
end

local function loadTrackSafely(
	animator: Animator,
	animId: string,
	janitor: any,
	priority: Enum.AnimationPriority
): AnimationTrack?
	if #animId == 0 then
		return nil
	end
	local anim = Instance.new("Animation")
	anim.AnimationId = animId
	janitor:Add(anim, "Destroy")
	local ok, track = pcall(function()
		return animator:LoadAnimation(anim)
	end)
	if ok and track then
		track.Looped = true
		track.Priority = priority
		return track
	end
	return nil
end

function RunnerAnimator._ensureEntry(
	self: RunnerAnimatorInstance,
	laneIndex: number,
	model: Model
): RunnerTrackEntry?
	local existing = self._entries[laneIndex]
	if existing and existing.model == model then
		return existing
	end
	if existing then
		if existing.runTrack then
			pcall(function()
				existing.runTrack:Stop(0)
			end)
		end
		if existing.idleTrack then
			pcall(function()
				existing.idleTrack:Stop(0)
			end)
		end
		self._entries[laneIndex] = nil
	end

	local hum = model:FindFirstChildOfClass("Humanoid")
	if not hum then
		return nil
	end
	local animator = hum:FindFirstChildOfClass("Animator")
	if not animator then
		return nil
	end

	local runAttr = model:GetAttribute("RunAnimId")
	local idleAttr = model:GetAttribute("IdleAnimId")
	local runAnimId = if type(runAttr) == "string" and #runAttr > 0
		then runAttr
		else ActiveProfile.visualsAndTraining.defaultRunAnimId
	local idleAnimId = if type(idleAttr) == "string" and #idleAttr > 0
		then idleAttr
		else ActiveProfile.visualsAndTraining.defaultIdleAnimId

	local entry: RunnerTrackEntry = {
		model = model,
		runTrack = loadTrackSafely(
			animator,
			runAnimId,
			self._janitor,
			Enum.AnimationPriority.Movement
		),
		idleTrack = loadTrackSafely(
			animator,
			idleAnimId,
			self._janitor,
			Enum.AnimationPriority.Idle
		),
		lastSpeed = -1,
		mode = "NONE",
	}
	self._entries[laneIndex] = entry
	return entry
end

function RunnerAnimator.Step(
	self: RunnerAnimatorInstance,
	phase: string,
	activeEventId: string,
	getLaneSpeed: (laneIndex: number) -> number
)
	local arena = workspace:FindFirstChild("ActiveArena")
	if not arena then
		return
	end

	local minFloor = ActiveProfile.rendaPhysicsDefaults.minSpeedFloorNorm
	for laneIndex = 1, GameTypes.MAX_LANES do
		local existing = self._entries[laneIndex]
		local inst = if existing and existing.model.Parent == arena
			then existing.model
			else arena:FindFirstChild(string.format("LaneRunner_%d", laneIndex))
		if inst and inst:IsA("Model") then
			local entry = self:_ensureEntry(laneIndex, inst)
			if entry then
				local speedNorm = math.clamp(getLaneSpeed(laneIndex), 0, 1.2)
				local gliderPhaseAttr = if activeEventId == "ev01_aero_glider"
					then inst:GetAttribute("GliderPhase")
					else nil
				local gliderPhaseStr = if type(gliderPhaseAttr) == "string"
					then gliderPhaseAttr
					else nil
				local decision = RunnerAnimPolicy.Evaluate(
					phase,
					activeEventId,
					speedNorm,
					gliderPhaseStr,
					minFloor
				)

				if decision.mode == "RUN" then
					if entry.mode ~= "RUN" then
						if entry.idleTrack and entry.idleTrack.IsPlaying then
							entry.idleTrack:Stop(0.1)
						end
						if entry.runTrack and not entry.runTrack.IsPlaying then
							entry.runTrack:Play(0.1)
						end
						entry.lastSpeed = -1
						entry.mode = "RUN"
					end
					if
						entry.runTrack
						and math.abs(entry.lastSpeed - decision.playbackSpeed) >= 0.01
					then
						entry.lastSpeed = decision.playbackSpeed
						entry.runTrack:AdjustSpeed(decision.playbackSpeed)
					end
				else
					if entry.mode ~= "IDLE" then
						if entry.runTrack and entry.runTrack.IsPlaying then
							entry.runTrack:Stop(0.15)
						end
						if entry.idleTrack and not entry.idleTrack.IsPlaying then
							entry.idleTrack:Play(0.15)
						end
						entry.mode = "IDLE"
					end
				end
			end
		end
	end
end

function RunnerAnimator.Reset(self: RunnerAnimatorInstance)
	for _, entry in pairs(self._entries) do
		if entry.runTrack then
			pcall(function()
				entry.runTrack:Stop(0)
			end)
		end
		if entry.idleTrack then
			pcall(function()
				entry.idleTrack:Stop(0)
			end)
		end
	end
	table.clear(self._entries)
	self._janitor:Cleanup()
end

return RunnerAnimator
