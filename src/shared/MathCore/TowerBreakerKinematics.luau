--!strict
-- Pure Ev02 Tower Breaker Kinematics (Zero Roblox Instance dependencies)
-- Uses ROM-extracted Zero-Drag Uncapped Cumulative Mash Mode (quadDragRatePerSec = 0.0)
-- with Anti-Macro enforcement, 24 reinforced monolith slabs, and ACTION_CENTER Power Smash bursts.

-- selene: allow(incorrect_standard_library_use)
local GameTypes = require("../Types/GameTypes")
-- selene: allow(incorrect_standard_library_use)
local RendaPhysics = require("./RendaPhysics")

export type TowerBreakerConfig = {
	totalSlabs: number,
	energyPerSlab: number,
	hitEnergyAlternating: number,
	hitEnergySimultaneous: number,
	hitEnergySingle: number,
	minAlternatingSeparationMs: number,
	powerSmashGaugeMax: number,
	powerSmashBonusEnergy: number,
	casualPowerMult: number, -- 1.12 for Colossus/Ironclad in Casual; 1.00 in Ranked
}

export type TowerBreakerState = {
	renda: RendaPhysics.RendaState,
	cumulativeEnergy: number,
	totalRequiredEnergy: number,
	slabsBroken: number,
	slabsRemaining: number,
	powerSmashCharge: number,
	powerSmashReady: boolean,
	powerSmashesUsed: number,
	elapsedSec: number,
	progressNorm: number,
	finished: boolean,
	finishTimeSec: number?,
	lockedOnTimeout: boolean,
	triggeredOverdrive: boolean,
}

export type BreakerPulseOutcome = {
	wasCleanAlternating: boolean,
	energyAdded: number,
	slabsBrokenNow: number,
	triggeredPowerSmash: boolean,
	triggeredOverdrive: boolean,
	crossedFinish: boolean,
}

local TowerBreakerKinematics = {}

-- Applies archetype-specific Casual modifiers (+12% Colossus/Ironclad power, -10% Flashpoint weak-power tradeoff);
-- returns exact normalized 1.00x clone in RANKED_TIMETRIAL.
function TowerBreakerKinematics.ApplyArchetypeModifiers(
	baseCfg: TowerBreakerConfig,
	archetypeId: string,
	isRanked: boolean,
	casualPowerBonusPct: number?,
	casualWeakPenaltyPct: number?
): TowerBreakerConfig
	local cfg = table.clone(baseCfg)
	cfg.casualPowerMult = 1.0
	if isRanked then
		return cfg
	end
	if archetypeId == "archetype_heavy_titan" or archetypeId == "archetype_martial_power" then
		local bonus = casualPowerBonusPct or 12
		cfg.casualPowerMult = 1 + bonus / 100
	elseif archetypeId == "archetype_ultra_speed" then
		local penalty = casualWeakPenaltyPct or 10
		cfg.casualPowerMult = math.max(0.1, 1 - penalty / 100)
	end
	return cfg
end

function TowerBreakerKinematics.NewState(cfg: TowerBreakerConfig): TowerBreakerState
	local totalReq = cfg.totalSlabs * cfg.energyPerSlab
	return {
		renda = RendaPhysics.NewState(0),
		cumulativeEnergy = 0,
		totalRequiredEnergy = totalReq,
		slabsBroken = 0,
		slabsRemaining = cfg.totalSlabs,
		powerSmashCharge = 0,
		powerSmashReady = false,
		powerSmashesUsed = 0,
		elapsedSec = 0,
		progressNorm = 0,
		finished = false,
		finishTimeSec = nil,
		lockedOnTimeout = false,
		triggeredOverdrive = false,
	}
end

function TowerBreakerKinematics.LockOnTimeout(state: TowerBreakerState)
	state.lockedOnTimeout = true
end

function TowerBreakerKinematics.ApplyInputPulse(
	state: TowerBreakerState,
	actionMask: GameTypes.ActionMask,
	cfg: TowerBreakerConfig,
	externalMult: number
): BreakerPulseOutcome
	local res: BreakerPulseOutcome = {
		wasCleanAlternating = false,
		energyAdded = 0,
		slabsBrokenNow = 0,
		triggeredPowerSmash = false,
		triggeredOverdrive = false,
		crossedFinish = false,
	}

	if state.finished or state.lockedOnTimeout then
		return res
	end

	local prevEnergy = state.cumulativeEnergy
	local prevSlabs = state.slabsBroken

	-- Power Smash finisher burst on ACTION_CENTER when Overdrive gauge is full
	if actionMask == GameTypes.ACTION_CENTER then
		if state.powerSmashReady then
			local bonus = cfg.powerSmashBonusEnergy
				* cfg.casualPowerMult
				* math.clamp(externalMult, 0, 1)
			state.cumulativeEnergy += bonus
			state.powerSmashCharge = 0
			state.powerSmashReady = false
			state.powerSmashesUsed += 1
			res.energyAdded = bonus
			res.triggeredPowerSmash = true
		end
	else
		-- Zero-Drag Uncapped Cumulative Mash via RendaPhysics
		local rendaCfg: RendaPhysics.RendaConfig = {
			quadDragRatePerSec = 0.0,
			linearDragPerSec = 0.0,
			impulseAlternating = cfg.hitEnergyAlternating * cfg.casualPowerMult,
			impulseSimultaneous = cfg.hitEnergySimultaneous * cfg.casualPowerMult,
			impulseSingle = cfg.hitEnergySingle * cfg.casualPowerMult,
			minAlternatingSeparationMs = cfg.minAlternatingSeparationMs,
			uncappedZeroDragMode = true,
		}
		local beforeSpeed = state.renda.speedNorm
		local outcome =
			RendaPhysics.ApplyInputPulse(state.renda, actionMask, rendaCfg, externalMult)
		local deltaEnergy = math.max(0, state.renda.speedNorm - beforeSpeed)
		state.cumulativeEnergy += deltaEnergy
		res.wasCleanAlternating = outcome.wasCleanAlternating
		res.energyAdded = deltaEnergy

		if outcome.wasCleanAlternating and externalMult >= 0.99 then
			state.powerSmashCharge = math.min(cfg.powerSmashGaugeMax, state.powerSmashCharge + 1)
			if state.powerSmashCharge >= cfg.powerSmashGaugeMax then
				state.powerSmashReady = true
			end
		end
	end

	local newSlabs =
		math.min(cfg.totalSlabs, math.floor(state.cumulativeEnergy / cfg.energyPerSlab))
	state.slabsBroken = newSlabs
	state.slabsRemaining = math.max(0, cfg.totalSlabs - newSlabs)
	state.progressNorm =
		math.clamp(state.cumulativeEnergy / math.max(1, state.totalRequiredEnergy), 0, 1)
	res.slabsBrokenNow = math.max(0, newSlabs - prevSlabs)

	if not state.triggeredOverdrive and state.progressNorm >= 0.50 then
		state.triggeredOverdrive = true
		res.triggeredOverdrive = true
	end

	if
		state.cumulativeEnergy >= state.totalRequiredEnergy
		and prevEnergy < state.totalRequiredEnergy
	then
		state.finished = true
		state.finishTimeSec = state.elapsedSec
		state.slabsBroken = cfg.totalSlabs
		state.slabsRemaining = 0
		state.progressNorm = 1.0
		res.crossedFinish = true
	end

	return res
end

function TowerBreakerKinematics.Step(state: TowerBreakerState, dt: number)
	if state.finished or state.lockedOnTimeout then
		return
	end
	-- Advance RENDA separation timer without decay (quadDrag = 0, linDrag = 0)
	local zeroCfg: RendaPhysics.RendaConfig = {
		quadDragRatePerSec = 0,
		linearDragPerSec = 0,
		impulseAlternating = 0,
		impulseSimultaneous = 0,
		impulseSingle = 0,
		minAlternatingSeparationMs = 33.33,
		uncappedZeroDragMode = true,
	}
	RendaPhysics.Step(state.renda, dt, zeroCfg, 0)
	state.elapsedSec += dt
end

return TowerBreakerKinematics
