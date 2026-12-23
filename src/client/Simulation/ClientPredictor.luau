--!strict
-- Zero-Latency Client-Side RENDA & Sprint Kinematics Predictor
-- Reconciles smoothly against authoritative 20Hz Rem_RaceSnapshot packets.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local RendaPhysics = require(ReplicatedStorage.Shared.MathCore.RendaPhysics)
local RhythmCombo = require(ReplicatedStorage.Shared.MathCore.RhythmCombo)
local SprintKinematics = require(ReplicatedStorage.Shared.MathCore.SprintKinematics)

local ClientPredictor = {}
ClientPredictor.__index = ClientPredictor

export type ClientPredictorInstance = typeof(setmetatable(
	{} :: {
		_rendaCfg: RendaPhysics.RendaConfig,
		_sprintCfg: SprintKinematics.SprintConfig,
		_comboCfg: RhythmCombo.RhythmComboConfig,
		_renda: RendaPhysics.RendaState,
		_combo: RhythmCombo.RhythmComboState,
		_runner: SprintKinematics.SprintRunnerState,
		_localLaneIndex: number,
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

	local rendaCfg: RendaPhysics.RendaConfig = {
		quadDragRatePerSec = params.quadDragRatePerSec :: number,
		linearDragPerSec = params.linearDragPerSec :: number,
		impulseAlternating = params.impulseAlternating :: number,
		impulseSimultaneous = params.impulseSimultaneous :: number,
		impulseSingle = params.impulseSingle :: number,
		minAlternatingSeparationMs = ActiveProfile.controlsAndFeel.minAlternatingSeparationMs,
		uncappedZeroDragMode = false,
	}

	local sprintCfg: SprintKinematics.SprintConfig = {
		trackLengthMeters = params.trackLengthMeters :: number,
		trackLengthStuds = params.trackLengthStuds :: number,
		overdriveTriggerNorm = params.overdriveTriggerNorm :: number,
		homestretchTriggerNorm = params.homestretchTriggerNorm :: number,
		launchBurstNorm = params.launchBurstNorm :: number,
		minSpeedFloorNorm = params.minSpeedFloorNorm :: number,
		maxSpeedNormPerSec = params.maxSpeedNormPerSec :: number,
		lagAssistEnabled = false,
		lagAssistMultipliers = params.lagAssistMultipliers :: { number },
		strideCycleTriggerStuds = ActiveProfile.controlsAndFeel.strideCycleTriggerStuds,
		archetypeSpeedMult = 1.0,
	}

	local comboCfg: RhythmCombo.RhythmComboConfig = {
		maxDragReliefPct = ActiveProfile.controlsAndFeel.rhythmComboDragReliefMaxPct,
	}

	return setmetatable({
		_rendaCfg = rendaCfg,
		_sprintCfg = sprintCfg,
		_comboCfg = comboCfg,
		_renda = RendaPhysics.NewState(sprintCfg.launchBurstNorm),
		_combo = RhythmCombo.NewState(),
		_runner = SprintKinematics.NewRunnerState(),
		_localLaneIndex = 1,
		_active = false,
	}, ClientPredictor)
end

function ClientPredictor.ResetForHeat(self: ClientPredictorInstance, laneIndex: number)
	self._localLaneIndex = laneIndex
	self._renda = RendaPhysics.NewState(self._sprintCfg.launchBurstNorm)
	self._combo = RhythmCombo.NewState()
	self._runner = SprintKinematics.NewRunnerState()
	self._active = false
end

function ClientPredictor.SetActive(self: ClientPredictorInstance, active: boolean)
	self._active = active
end

function ClientPredictor.OnLocalPulse(self: ClientPredictorInstance, actionMask: number): boolean
	if not self._active then
		return false
	end
	local outcome = RendaPhysics.ApplyInputPulse(self._renda, actionMask, self._rendaCfg, 1.0)
	RhythmCombo.RecordPulse(self._combo, outcome.wasCleanAlternating, true, self._comboCfg)
	return outcome.wasCleanAlternating
end

function ClientPredictor.Step(
	self: ClientPredictorInstance,
	dt: number
): SprintKinematics.SprintStepEvents?
	if not self._active then
		return nil
	end
	local relief = RhythmCombo.Step(self._combo, dt, self._comboCfg)
	local v0 = self._renda.speedNorm
	local v1 = RendaPhysics.Step(self._renda, dt, self._rendaCfg, relief)
	return SprintKinematics.StepRunner(
		self._runner,
		v0,
		v1,
		self._runner.posNorm,
		dt,
		self._sprintCfg
	)
end

function ClientPredictor.ReconcileSnapshot(
	self: ClientPredictorInstance,
	snapshot: GameTypes.RaceSnapshot
)
	local laneSnap = snapshot.lanes[self._localLaneIndex]
	if not laneSnap then
		return
	end
	local posError = laneSnap.posNorm - self._runner.posNorm
	if math.abs(posError) >= 0.05 then
		self._runner.posNorm = laneSnap.posNorm
	elseif math.abs(posError) >= 0.004 then
		self._runner.posNorm += posError * 0.25
	end

	local speedError = laneSnap.speedNorm - self._renda.speedNorm
	if math.abs(speedError) >= 0.15 then
		self._renda.speedNorm += speedError * 0.35
	end
end

function ClientPredictor.GetState(self: ClientPredictorInstance): (number, number, number, boolean)
	return self._runner.posNorm, self._renda.speedNorm, self._combo.stacks, self._runner.inOverdrive
end

return ClientPredictor
