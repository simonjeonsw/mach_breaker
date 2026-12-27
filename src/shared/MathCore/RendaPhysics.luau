--!strict
-- Pure dt-normalized RENDA (Rapid Alternating Mash) Physics Engine
-- Zero Roblox Instance dependencies; 100% Lune testable.
-- Exact analytical integration of du/dt = -(K_quad * (1 - dragRelief) * u^2 + K_lin)

-- selene: allow(incorrect_standard_library_use)
local GameTypes = require("../Types/GameTypes")

export type RendaConfig = {
	quadDragRatePerSec: number,
	linearDragPerSec: number,
	impulseAlternating: number,
	impulseSimultaneous: number,
	impulseSingle: number,
	minAlternatingSeparationMs: number,
	uncappedZeroDragMode: boolean?,
}

export type RendaState = {
	hasInput: boolean,
	idleSec: number,
	speedNorm: number, -- [0, 1] normally; uncapped when uncappedZeroDragMode == true
	lastActionMask: number,
	timeSinceLastPressSec: number,
}

export type PulseOutcome = {
	classification: "ALTERNATING"
		| "SIMULTANEOUS"
		| "SUB_SEPARATION_DOWNGRADE"
		| "SINGLE_REPEAT"
		| "STANDSTILL_KICK"
		| "NONE",
	deltaSpeed: number,
	newSpeedNorm: number,
	wasCleanAlternating: boolean,
}

local RendaPhysics = {}

function RendaPhysics.NewState(initialSpeedNorm: number?): RendaState
	return {
		hasInput = false,
		idleSec = 0,
		speedNorm = initialSpeedNorm or 0,
		lastActionMask = GameTypes.ACTION_NONE,
		timeSinceLastPressSec = 10.0,
	}
end

-- Exact closed-form Riccati ODE integration for du/dt = -(kQuad * u^2 + kLin)
-- Guarantees framerate invariance across 30 / 60 / 144+ FPS.
function RendaPhysics.IntegrateDecay(
	u0: number,
	dt: number,
	quadDragRatePerSec: number,
	linearDragPerSec: number,
	dragReliefFraction: number?
): number
	if dt <= 0 or u0 <= 0 then
		return math.max(0, u0)
	end

	local relief = math.clamp(dragReliefFraction or 0, 0, 0.95)
	local kQuad = math.max(0, quadDragRatePerSec * (1 - relief))
	local kLin = math.max(0, linearDragPerSec)

	if kQuad == 0 and kLin == 0 then
		return u0
	elseif kQuad == 0 then
		return math.max(0, u0 - kLin * dt)
	elseif kLin == 0 then
		return u0 / (1 + kQuad * u0 * dt)
	end

	local a = math.sqrt(kQuad * kLin)
	local r = math.sqrt(kQuad / kLin)
	local theta = math.atan(r * u0) - a * dt
	if theta <= 0 then
		return 0
	end
	return math.tan(theta) / r
end

-- Parabolic non-linear response curve extracted from 0x009420:
-- f(u; k) = clamp(u - (k / 256) * u * (1 - u), 0, 1)
function RendaPhysics.ApplyParabolicCurve(u: number, curveK: number): number
	local clamped = math.clamp(u, 0, 1)
	local y = clamped - (curveK / 256) * clamped * (1 - clamped)
	return math.clamp(y, 0, 1)
end

function RendaPhysics.Step(
	state: RendaState,
	dt: number,
	config: RendaConfig,
	dragReliefFraction: number?
): number
	if dt <= 0 then
		return state.speedNorm
	end

	state.idleSec += dt
	state.timeSinceLastPressSec += dt

	if not config.uncappedZeroDragMode then
		state.speedNorm = RendaPhysics.IntegrateDecay(
			state.speedNorm,
			dt,
			config.quadDragRatePerSec,
			config.linearDragPerSec,
			dragReliefFraction
		)
	end

	if state.speedNorm <= 0 then
		state.speedNorm = 0
		state.lastActionMask = GameTypes.ACTION_NONE
	end

	return state.speedNorm
end

function RendaPhysics.CanAdvanceSprint(state: RendaState, coastSec: number): boolean
	return state.hasInput and state.idleSec <= coastSec
end

function RendaPhysics.ApplyInputPulse(
	state: RendaState,
	actionMask: number,
	config: RendaConfig,
	externalMultiplier: number?
): PulseOutcome
	local lrMask = bit32.band(actionMask, GameTypes.ACTION_BOTH)
	if lrMask == GameTypes.ACTION_NONE then
		return {
			classification = "NONE",
			deltaSpeed = 0,
			newSpeedNorm = state.speedNorm,
			wasCleanAlternating = false,
		}
	end

	local mult = if externalMultiplier ~= nil then math.max(0, externalMultiplier) else 1.0
	local minSepSec = config.minAlternatingSeparationMs / 1000
	local classification: "ALTERNATING" | "SIMULTANEOUS" | "SUB_SEPARATION_DOWNGRADE" | "SINGLE_REPEAT" | "STANDSTILL_KICK"
	local baseImpulse = 0
	local wasCleanAlternating = false

	if lrMask == GameTypes.ACTION_BOTH then
		classification = "SIMULTANEOUS"
		baseImpulse = config.impulseSimultaneous
	elseif state.lastActionMask == GameTypes.ACTION_NONE then
		classification = "STANDSTILL_KICK"
		baseImpulse = config.impulseAlternating
		wasCleanAlternating = true
	elseif (lrMask + state.lastActionMask) == GameTypes.ACTION_BOTH then
		-- 2-frame (33.33ms) minimum alternating separation gate (ROM 0x035224)
		if state.timeSinceLastPressSec + 1e-6 >= minSepSec then
			classification = "ALTERNATING"
			baseImpulse = config.impulseAlternating
			wasCleanAlternating = true
		else
			classification = "SUB_SEPARATION_DOWNGRADE"
			baseImpulse = config.impulseSimultaneous
		end
	else
		classification = "SINGLE_REPEAT"
		baseImpulse = config.impulseSingle
	end

	local delta = baseImpulse * mult
	if delta > 0 then
		state.hasInput = true
		state.idleSec = 0
	end
	local nextSpeed = state.speedNorm + delta
	if not config.uncappedZeroDragMode then
		nextSpeed = math.min(1.0, nextSpeed)
	end

	state.speedNorm = nextSpeed
	state.lastActionMask = lrMask
	state.timeSinceLastPressSec = 0

	return {
		classification = classification,
		deltaSpeed = delta,
		newSpeedNorm = nextSpeed,
		wasCleanAlternating = wasCleanAlternating,
	}
end

return RendaPhysics
