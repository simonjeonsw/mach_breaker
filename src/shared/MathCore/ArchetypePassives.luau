--!strict
-- Pure Archetype Casual Passive Resolver & Per-Step/Per-Pulse Modifiers
-- Implements ALL 7 advertised Casual Passives from ActiveProfile.archetypes cleanly per-lane
-- (Zero mutation of shared configs; 100% normalized 1.00x in RANKED_TIMETRIAL; Lune-testable).

-- selene: allow(incorrect_standard_library_use)
local ActiveProfile = require("../Profiles/ActiveProfile")
-- selene: allow(incorrect_standard_library_use)
local Policy = require("./ModePolicy")
-- selene: allow(incorrect_standard_library_use)
local RendaPhysics = require("./RendaPhysics")
-- selene: allow(incorrect_standard_library_use)
local RhythmCombo = require("./RhythmCombo")
-- selene: allow(incorrect_standard_library_use)
local SprintKinematics = require("./SprintKinematics")

export type LanePassiveRuntime = {
	archetypeId: string,
	passiveId: string,
	isCasualActive: boolean,
	initialLaunchNorm: number,
	highSpeedDragPenaltyPct: number, -- Zephyr: +6% quad drag above 85% speed if cadence drops
	overdriveSurgePct: number, -- Pulse: +10% speed surge on Overdrive trigger for 2.0s
	overdriveSurgeRemainingSec: number,
	earlyImpulsePenaltyPct: number, -- Colossus: -8% per-tap impulse during 0-40% track
	homestretchBoostPct: number, -- Ironclad: +7% velocity boost in last 20% (posNorm >= 0.80)
	midTrackSpeedPenaltyPct: number, -- Ironclad: -4% base cruising speed during 20-80% track
	baseArchetypeSpeedMult: number,
	baseQuadDragRatePerSec: number,
}

export type LanePassiveBundle = {
	rendaCfg: RendaPhysics.RendaConfig,
	sprintCfg: SprintKinematics.SprintConfig,
	comboCfg: RhythmCombo.RhythmComboConfig,
	runtime: LanePassiveRuntime,
}

local ArchetypePassives = {}

function ArchetypePassives.FindArchetype(archetypeId: string): ActiveProfile.ArchetypeSpec?
	for _, spec in ipairs(ActiveProfile.archetypes) do
		if spec.id == archetypeId then
			return spec
		end
	end
	return nil
end

function ArchetypePassives.AllowsPassives(mode: string): boolean
	local modes = ActiveProfile.archetypeBalanceRules.casualPassivesEnabledModes
	return not Policy.normalized(mode) and table.find(modes, mode) ~= nil
end

function ArchetypePassives.BuildLaneBundle(
	archetypeId: string,
	isRanked: boolean,
	baseRendaCfg: RendaPhysics.RendaConfig,
	baseSprintCfg: SprintKinematics.SprintConfig,
	baseComboCfg: RhythmCombo.RhythmComboConfig,
	mode: string?
): LanePassiveBundle
	local laneRendaCfg: RendaPhysics.RendaConfig = table.clone(baseRendaCfg)
	local laneSprintCfg: SprintKinematics.SprintConfig = table.clone(baseSprintCfg)
	local laneComboCfg: RhythmCombo.RhythmComboConfig = table.clone(baseComboCfg)

	laneSprintCfg.lagAssistEnabled = not isRanked and baseSprintCfg.lagAssistEnabled
	laneComboCfg.maxDragReliefPct = if isRanked
		then ActiveProfile.controlsAndFeel.rankedRhythmComboDragReliefMaxPct
		else ActiveProfile.controlsAndFeel.rhythmComboDragReliefMaxPct

	local initialLaunch = laneSprintCfg.launchBurstNorm
	local archSpec = ArchetypePassives.FindArchetype(archetypeId)

	local runtime: LanePassiveRuntime = {
		archetypeId = archetypeId,
		passiveId = "RANKED_NORMALIZED",
		isCasualActive = not isRanked and (mode == nil or ArchetypePassives.AllowsPassives(mode)),
		initialLaunchNorm = initialLaunch,
		highSpeedDragPenaltyPct = 0,
		overdriveSurgePct = 0,
		overdriveSurgeRemainingSec = 0,
		earlyImpulsePenaltyPct = 0,
		homestretchBoostPct = 0,
		midTrackSpeedPenaltyPct = 0,
		baseArchetypeSpeedMult = ActiveProfile.archetypeBalanceRules.rankedNormalizedBaseSpeedMult,
		baseQuadDragRatePerSec = laneRendaCfg.quadDragRatePerSec,
	}

	if not runtime.isCasualActive or not archSpec then
		laneSprintCfg.archetypeSpeedMult = runtime.baseArchetypeSpeedMult
		return {
			rendaCfg = laneRendaCfg,
			sprintCfg = laneSprintCfg,
			comboCfg = laneComboCfg,
			runtime = runtime,
		}
	end

	runtime.passiveId = archSpec.casualPassive.id
	runtime.baseArchetypeSpeedMult = archSpec.stats.speedMult
	laneSprintCfg.archetypeSpeedMult = archSpec.stats.speedMult

	local pParams = archSpec.casualPassive.parameters

	-- 1. Vanguard (Steady Cadence): comboBuildMult (+20% combo build) & forgiving separation window
	local comboBuildMult = pParams.comboBuildMult
	if type(comboBuildMult) == "number" then
		laneComboCfg.comboBuildMult = comboBuildMult
		laneRendaCfg.minAlternatingSeparationMs *= 0.95
	end

	-- 2. Zephyr (Tailwind Launch): +8% launch burst, +6% high-speed drag penalty above 85% speed on cadence drop
	local launchBonus = pParams.launchBurstBonusPct
	if type(launchBonus) == "number" then
		initialLaunch = math.min(1.0, initialLaunch * (1 + launchBonus / 100))
	end
	local highSpeedDragPenalty = pParams.highSpeedDragPenaltyPct
	if type(highSpeedDragPenalty) == "number" then
		runtime.highSpeedDragPenaltyPct = highSpeedDragPenalty
	end

	-- 3. Pulse (Kinetic Surge): +10% acceleration surge on Overdrive for 2.0s, -3% launch burst
	local launchPenalty = pParams.launchBurstPenaltyPct
	if type(launchPenalty) == "number" then
		initialLaunch = math.max(0.25, initialLaunch * (1 - launchPenalty / 100))
	end
	local overdriveSurge = pParams.overdriveSurgePct
	if type(overdriveSurge) == "number" then
		runtime.overdriveSurgePct = overdriveSurge
	end

	-- 4. Aero (Slipstream Lock): +15% Rhythm Combo drag relief efficiency at >= 8 hits, hard reset on mistime
	local dragReliefEff = pParams.dragReliefEfficiencyMult
	if type(dragReliefEff) == "number" then
		laneComboCfg.dragReliefEfficiencyMult = dragReliefEff
		laneComboCfg.dragReliefMinStacks = 8
	end
	if pParams.hardResetOnMistime == true then
		laneComboCfg.hardResetOnMistime = true
	end

	-- 5. Colossus (Juggernaut Inertia): -14% quad drag, -8% early impulse (0-40% track)
	local dragReduction = pParams.quadDragReductionPct
	if type(dragReduction) == "number" then
		laneRendaCfg.quadDragRatePerSec *= (1 - dragReduction / 100)
	end
	local earlyPenalty = pParams.earlyImpulsePenaltyPct
	if type(earlyPenalty) == "number" then
		runtime.earlyImpulsePenaltyPct = earlyPenalty
	end

	-- 6. Flashpoint (Hyper Redline): 65% early Overdrive trigger, +12% quad drag decay
	local customOverdrive = pParams.overdriveTriggerNorm
	if type(customOverdrive) == "number" then
		laneSprintCfg.overdriveTriggerNorm = customOverdrive
	end
	local dragPenalty = pParams.quadDragPenaltyPct
	if type(dragPenalty) == "number" then
		laneRendaCfg.quadDragRatePerSec *= (1 + dragPenalty / 100)
	end

	-- 7. Ironclad (Iron Finish): +7% homestretch velocity boost (>= 80% track), -4% mid-track speed (20-80%)
	local homestretchBoost = pParams.homestretchBoostPct
	if type(homestretchBoost) == "number" then
		runtime.homestretchBoostPct = homestretchBoost
	end
	local midPenalty = pParams.midTrackSpeedPenaltyPct
	if type(midPenalty) == "number" then
		runtime.midTrackSpeedPenaltyPct = midPenalty
	end

	runtime.initialLaunchNorm = initialLaunch
	runtime.baseQuadDragRatePerSec = laneRendaCfg.quadDragRatePerSec

	return {
		rendaCfg = laneRendaCfg,
		sprintCfg = laneSprintCfg,
		comboCfg = laneComboCfg,
		runtime = runtime,
	}
end

-- Computes per-pulse multiplier incorporating Colossus early-track impulse penalty and Pulse Overdrive surge.
function ArchetypePassives.ComputePulseMultiplier(
	runtime: LanePassiveRuntime,
	posNorm: number,
	baseMult: number
): number
	if not runtime.isCasualActive then
		return baseMult
	end
	local mult = baseMult
	if runtime.earlyImpulsePenaltyPct > 0 and posNorm < 0.40 then
		mult *= (1 - runtime.earlyImpulsePenaltyPct / 100)
	end
	if runtime.overdriveSurgeRemainingSec > 0 and runtime.overdriveSurgePct > 0 then
		mult *= (1 + runtime.overdriveSurgePct / 100)
	end
	return mult
end

-- Updates per-frame dynamic quad drag (Zephyr) and track-segment speed multiplier (Ironclad + Pulse).
function ArchetypePassives.PrepareStepModifiers(
	runtime: LanePassiveRuntime,
	renda: RendaPhysics.RendaState,
	posNorm: number,
	dt: number,
	laneRendaCfg: RendaPhysics.RendaConfig,
	laneSprintCfg: SprintKinematics.SprintConfig
)
	if not runtime.isCasualActive then
		laneRendaCfg.quadDragRatePerSec = runtime.baseQuadDragRatePerSec
		laneSprintCfg.archetypeSpeedMult = runtime.baseArchetypeSpeedMult
		return
	end

	-- Zephyr: +6% quadratic drag above 85% speed if cadence drops (> 0.14s gap)
	local quadDrag = runtime.baseQuadDragRatePerSec
	if
		runtime.highSpeedDragPenaltyPct > 0
		and renda.speedNorm > 0.85
		and renda.timeSinceLastPressSec > 0.14
	then
		quadDrag *= (1 + runtime.highSpeedDragPenaltyPct / 100)
	end
	laneRendaCfg.quadDragRatePerSec = quadDrag

	-- Ironclad & Pulse dynamic velocity multipliers
	local speedMult = runtime.baseArchetypeSpeedMult
	if runtime.midTrackSpeedPenaltyPct > 0 and posNorm >= 0.20 and posNorm < 0.80 then
		speedMult *= (1 - runtime.midTrackSpeedPenaltyPct / 100)
	elseif runtime.homestretchBoostPct > 0 and posNorm >= 0.80 then
		speedMult *= (1 + runtime.homestretchBoostPct / 100)
	end

	if runtime.overdriveSurgeRemainingSec > 0 and runtime.overdriveSurgePct > 0 then
		speedMult *= (1 + runtime.overdriveSurgePct / 100)
		runtime.overdriveSurgeRemainingSec = math.max(0, runtime.overdriveSurgeRemainingSec - dt)
	end

	laneSprintCfg.archetypeSpeedMult = speedMult
end

function ArchetypePassives.OnOverdriveTriggered(runtime: LanePassiveRuntime)
	if runtime.isCasualActive and runtime.overdriveSurgePct > 0 then
		runtime.overdriveSurgeRemainingSec = 2.0
	end
end

return ArchetypePassives
