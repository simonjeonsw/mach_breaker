--!strict
-- Pure AI Bot Controller (Proportional Rubber-Band Follower + Skill Tier Mash Generator)
-- Extracted from ROM 0x0ADAFC (Kp = 1.125, tau = 0.2667s, floor = 0.25)

-- selene: allow(incorrect_standard_library_use)
local GameTypes = require("../Types/GameTypes")

export type BotSkillTier = {
	targetMashHz: number,
	jitterHz: number,
}

export type BotConfig = {
	rubberBandProportionalGainKp: number,
	velocitySmoothingTauSec: number,
	minSpeedFloorNorm: number,
	skillTier: BotSkillTier,
	enableRubberBand: boolean,
}

export type BotState = {
	currentSpeedNorm: number,
	nextPulseTimerSec: number,
	nextHandLeft: boolean,
	rngSeed: number,
}

local BotController = { STEP_SEC = 1 / 60 }

-- Reproduce the 60 Hz bot cadence regardless of Heartbeat grouping. No player time scaling.
function BotController.CountSteps(elapsedSec: number, dt: number): number
	local function ticks(t: number): number
		return math.floor(math.max(0, t) / BotController.STEP_SEC + 1e-7)
	end
	return math.max(0, ticks(elapsedSec) - ticks(elapsedSec - dt))
end

-- Deterministic LCG PRNG matching ROM 0x009288 (seed = seed * 5 + 1)
local function nextRand01(state: BotState): number
	state.rngSeed = (state.rngSeed * 5 + 1) % 4294967296
	local upper16 = math.floor(state.rngSeed / 65536)
	return upper16 / 65535
end

function BotController.NewState(initialSpeedNorm: number, seed: number?): BotState
	return {
		currentSpeedNorm = initialSpeedNorm,
		nextPulseTimerSec = 0.04,
		nextHandLeft = true,
		rngSeed = seed or 0x1634FAD7,
	}
end

-- Exact dt-normalized proportional rubber-band follower (ROM 0x0ADAFC)
function BotController.StepRubberBandSpeed(
	state: BotState,
	targetPosNorm: number,
	botPosNorm: number,
	targetSpeedNorm: number,
	dt: number,
	config: BotConfig
): number
	if dt <= 0 then
		return state.currentSpeedNorm
	end

	local posDelta = targetPosNorm - botPosNorm
	local desiredSpeed = targetSpeedNorm + config.rubberBandProportionalGainKp * posDelta
	local tau = math.max(0.01, config.velocitySmoothingTauSec)
	local alpha = 1 - math.exp(-dt / tau)

	state.currentSpeedNorm = state.currentSpeedNorm
		+ (desiredSpeed - state.currentSpeedNorm) * alpha
	state.currentSpeedNorm = math.clamp(state.currentSpeedNorm, config.minSpeedFloorNorm, 1.0)
	return state.currentSpeedNorm
end

-- The follower provides a ceiling, not a replacement for the runner's cadence.
function BotController.AssistSprint(
	state: BotState,
	speed: number,
	gap: number,
	leaderSpeed: number,
	dt: number,
	config: BotConfig
): number
	if not config.enableRubberBand or gap <= 0 or dt <= 0 then
		return speed
	end
	local guided = BotController.StepRubberBandSpeed(state, gap, 0, leaderSpeed, dt, config)
	return math.max(speed, math.min(guided, speed + dt * gap * config.rubberBandProportionalGainKp))
end

-- Generates organic alternating L/R pulses for AI Bot Backfill lanes
function BotController.StepSkillPulse(
	state: BotState,
	dt: number,
	config: BotConfig,
	carryRemainder: boolean?
): number
	state.nextPulseTimerSec -= dt
	if state.nextPulseTimerSec > 0 then
		return GameTypes.ACTION_NONE
	end

	local jitterOffset = (nextRand01(state) * 2 - 1) * config.skillTier.jitterHz
	local effectiveHz = math.max(2.0, config.skillTier.targetMashHz + jitterOffset)
	local interval = 1.0 / effectiveHz
	state.nextPulseTimerSec = if carryRemainder
		then math.max(0, state.nextPulseTimerSec + interval)
		else interval

	local mask = if state.nextHandLeft then GameTypes.ACTION_LEFT else GameTypes.ACTION_RIGHT
	state.nextHandLeft = not state.nextHandLeft
	return mask
end

return BotController
