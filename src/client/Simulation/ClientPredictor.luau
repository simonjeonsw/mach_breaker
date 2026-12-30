--!strict
-- Zero-Latency Client-Side RENDA & Sprint Kinematics Predictor
-- Active ONLY during slice_01_turbo_sprint; syncs mode (Casual vs Ranked) and archetype passives
-- via ArchetypePassives so client prediction matches server-authoritative kinematics cleanly.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Policy = require(ReplicatedStorage.Shared.MathCore.ModePolicy)

local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local ArchetypePassives = require(ReplicatedStorage.Shared.MathCore.ArchetypePassives)
local RendaPhysics = require(ReplicatedStorage.Shared.MathCore.RendaPhysics)
local RhythmCombo = require(ReplicatedStorage.Shared.MathCore.RhythmCombo)
local SprintKinematics = require(ReplicatedStorage.Shared.MathCore.SprintKinematics)

local ClientPredictor = {}
ClientPredictor.__index = ClientPredictor

export type ClientPredictorInstance = typeof(setmetatable(
	{} :: {
		_baseRendaCfg: RendaPhysics.RendaConfig,
		_baseSprintCfg: SprintKinematics.SprintConfig,
		_baseComboCfg: RhythmCombo.RhythmComboConfig,
		_rendaCfg: RendaPhysics.RendaConfig,
		_sprintCfg: SprintKinematics.SprintConfig,
		_comboCfg: RhythmCombo.RhythmComboConfig,
		_passiveRuntime: ArchetypePassives.LanePassiveRuntime,
		_renda: RendaPhysics.RendaState,
		_combo: RhythmCombo.RhythmComboState,
		_runner: SprintKinematics.SprintRunnerState,
		_localLaneIndex: number,
		_activeEventId: string,
		_modeId: string,
		_archetypeId: string,
		_active: boolean,
	},
	ClientPredictor
))

local function findEv00Spec()
	for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
		if ev.id == "slice_01_turbo_sprint" then
			return ev
		end
	end
	error("[ClientPredictor] Missing slice_01_turbo_sprint in ActiveProfile")
end

function ClientPredictor.new(): ClientPredictorInstance
	local ev00 = findEv00Spec()
	local params = ev00.parameters

	local baseRendaCfg: RendaPhysics.RendaConfig = {
		quadDragRatePerSec = params.quadDragRatePerSec :: number,
		linearDragPerSec = params.linearDragPerSec :: number,
		impulseAlternating = params.impulseAlternating :: number,
		impulseSimultaneous = params.impulseSimultaneous :: number,
		impulseSingle = params.impulseSingle :: number,
		minAlternatingSeparationMs = ActiveProfile.controlsAndFeel.minAlternatingSeparationMs,
		uncappedZeroDragMode = false,
	}

	local baseSprintCfg: SprintKinematics.SprintConfig = {
		trackLengthMeters = params.trackLengthMeters :: number,
		trackLengthStuds = params.trackLengthStuds :: number,
		overdriveTriggerNorm = params.overdriveTriggerNorm :: number,
		homestretchTriggerNorm = params.homestretchTriggerNorm :: number,
		launchBurstNorm = params.launchBurstNorm :: number,
		minSpeedFloorNorm = params.minSpeedFloorNorm :: number,
		maxSpeedNormPerSec = params.maxSpeedNormPerSec :: number,
		lagAssistEnabled = params.casualLagAssistEnabled :: boolean,
		lagAssistMultipliers = params.lagAssistMultipliers :: { number },
		strideCycleTriggerStuds = ActiveProfile.controlsAndFeel.strideCycleTriggerStuds,
		archetypeSpeedMult = 1.0,
	}

	local baseComboCfg: RhythmCombo.RhythmComboConfig = {
		maxDragReliefPct = ActiveProfile.controlsAndFeel.rhythmComboDragReliefMaxPct,
	}

	local bundle = ArchetypePassives.BuildLaneBundle(
		"archetype_allrounder",
		false,
		baseRendaCfg,
		baseSprintCfg,
		baseComboCfg
	)

	return setmetatable({
		_baseRendaCfg = baseRendaCfg,
		_baseSprintCfg = baseSprintCfg,
		_baseComboCfg = baseComboCfg,
		_rendaCfg = bundle.rendaCfg,
		_sprintCfg = bundle.sprintCfg,
		_comboCfg = bundle.comboCfg,
		_passiveRuntime = bundle.runtime,
		_renda = RendaPhysics.NewState(bundle.runtime.initialLaunchNorm),
		_combo = RhythmCombo.NewState(),
		_runner = SprintKinematics.NewRunnerState(),
		_localLaneIndex = 1,
		_activeEventId = "slice_01_turbo_sprint",
		_modeId = "CASUAL_HEAT",
		_archetypeId = "archetype_allrounder",
		_active = false,
	}, ClientPredictor)
end

function ClientPredictor.SetEventId(self: ClientPredictorInstance, eventId: string)
	self._activeEventId = eventId
end

function ClientPredictor.SetRunContext(
	self: ClientPredictorInstance,
	modeId: string,
	archetypeId: string?
)
	self._modeId = modeId
	if type(archetypeId) == "string" and #archetypeId > 0 then
		self._archetypeId = archetypeId
	end
end

function ClientPredictor.ResetForHeat(self: ClientPredictorInstance, laneIndex: number)
	self._localLaneIndex = laneIndex
	local isRanked = Policy.normalized(self._modeId)
	local bundle = ArchetypePassives.BuildLaneBundle(
		self._archetypeId,
		isRanked,
		self._baseRendaCfg,
		self._baseSprintCfg,
		self._baseComboCfg,
		self._modeId
	)
	self._rendaCfg = bundle.rendaCfg
	self._sprintCfg = bundle.sprintCfg
	self._comboCfg = bundle.comboCfg
	self._passiveRuntime = bundle.runtime

	self._renda = RendaPhysics.NewState(bundle.runtime.initialLaunchNorm)
	self._combo = RhythmCombo.NewState()
	self._runner = SprintKinematics.NewRunnerState()
	self._active = false
end

function ClientPredictor.SetActive(self: ClientPredictorInstance, active: boolean)
	self._active = active
end

function ClientPredictor.OnLocalPulse(self: ClientPredictorInstance, actionMask: number): boolean
	if not self._active or self._activeEventId ~= "slice_01_turbo_sprint" then
		return false
	end
	local pulseMult =
		ArchetypePassives.ComputePulseMultiplier(self._passiveRuntime, self._runner.posNorm, 1.0)
	local outcome = RendaPhysics.ApplyInputPulse(self._renda, actionMask, self._rendaCfg, pulseMult)
	RhythmCombo.RecordPulse(self._combo, outcome.wasCleanAlternating, true, self._comboCfg)
	return outcome.wasCleanAlternating
end

function ClientPredictor.Step(
	self: ClientPredictorInstance,
	dt: number,
	leaderPosNorm: number?
): SprintKinematics.SprintStepEvents?
	if not self._active or self._activeEventId ~= "slice_01_turbo_sprint" then
		return nil
	end
	ArchetypePassives.PrepareStepModifiers(
		self._passiveRuntime,
		self._renda,
		self._runner.posNorm,
		dt,
		self._rendaCfg,
		self._sprintCfg
	)
	local relief = RhythmCombo.Step(self._combo, dt, self._comboCfg)
	local v0 = self._renda.speedNorm
	local v1 = RendaPhysics.Step(self._renda, dt, self._rendaCfg, relief)
	-- TASK-041 [P1-5]: Sync Casual Lag-Assist prediction against true race leaderPosNorm
	local effectiveLeader = if type(leaderPosNorm) == "number"
		then math.max(leaderPosNorm, self._runner.posNorm)
		else self._runner.posNorm
	local stepEvents = SprintKinematics.StepRunner(
		self._runner,
		v0,
		v1,
		effectiveLeader,
		dt,
		self._sprintCfg,
		RendaPhysics.CanAdvanceSprint(self._renda, ActiveProfile.controlsAndFeel.sprintCoastSec)
	)
	if stepEvents.triggeredOverdrive then
		ArchetypePassives.OnOverdriveTriggered(self._passiveRuntime)
	end
	return stepEvents
end

function ClientPredictor.ReconcileSnapshot(
	self: ClientPredictorInstance,
	snapshot: GameTypes.RaceSnapshot
)
	local laneSnap = snapshot.lanes[self._localLaneIndex]
	if not laneSnap then
		return
	end

	-- For non-sprint events (Ev01 Aero Glider / Ev02 Tower Breaker), mirror server-authoritative telemetry directly
	if self._activeEventId ~= "slice_01_turbo_sprint" then
		self._runner.posNorm = laneSnap.posNorm
		self._renda.speedNorm = laneSnap.speedNorm
		self._runner.inOverdrive = laneSnap.isOverdrive
		return
	end

	-- A predicted finish may precede the server. Only the authoritative bit ends playback.
	if laneSnap.isFinished then
		self._runner.posNorm = 1
		self._runner.finished = true
		self._runner.inOverdrive = false
		self._active = false
		return
	end
	if self._runner.finished then
		self._runner.finished = false
		self._runner.finishTimeSec = nil
		self._runner.posNorm = math.min(laneSnap.posNorm, 1 - 1 / 65535)
	end
	local posError = laneSnap.posNorm - self._runner.posNorm
	if math.abs(posError) >= 0.05 then
		self._runner.posNorm = laneSnap.posNorm
	elseif math.abs(posError) >= 0.004 then
		self._runner.posNorm += posError * 0.25
	end

	if
		not RendaPhysics.CanAdvanceSprint(self._renda, ActiveProfile.controlsAndFeel.sprintCoastSec)
		or laneSnap.posNorm == 0
	then
		return
	end
	local speedError = laneSnap.speedNorm - self._renda.speedNorm
	if math.abs(speedError) >= 0.15 then
		self._renda.speedNorm += speedError * 0.35
	end
end

function ClientPredictor.GetState(self: ClientPredictorInstance): (number, number, number, boolean)
	if
		self._activeEventId == "slice_01_turbo_sprint"
		and self._runner.finished
		and not self._active
	then
		return self._runner.posNorm, 0, self._combo.stacks, false
	end
	local speed = if self._activeEventId == "slice_01_turbo_sprint"
			and not RendaPhysics.CanAdvanceSprint(
				self._renda,
				ActiveProfile.controlsAndFeel.sprintCoastSec
			)
		then 0
		else self._renda.speedNorm
	return self._runner.posNorm, speed, self._combo.stacks, self._runner.inOverdrive
end

return ClientPredictor
