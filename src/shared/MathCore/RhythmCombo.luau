--!strict
-- Pure Rhythm Combo Streak Tracker
-- Rewards organic alternating L <-> R cadence with up to rhythmComboDragReliefMaxPct drag relief.

export type RhythmComboConfig = {
	maxDragReliefPct: number, -- e.g. 12 -> 0.12 max drag reduction
	maxStacks: number?, -- defaults to 12
	comboTimeoutSec: number?, -- defaults to 0.35s
	comboBuildMult: number?, -- Casual passive modifier (default 1.0)
	dragReliefEfficiencyMult: number?, -- Casual passive modifier (default 1.0)
	dragReliefMinStacks: number?, -- Minimum stacks required before efficiency mult applies (default 0)
	hardResetOnMistime: boolean?, -- Casual passive tradeoff (default false)
}

export type RhythmComboState = {
	stacks: number,
	timeSinceCleanHitSec: number,
}

local RhythmCombo = {}

local DEFAULT_MAX_STACKS = 12
local DEFAULT_TIMEOUT_SEC = 0.35

function RhythmCombo.NewState(): RhythmComboState
	return {
		stacks = 0,
		timeSinceCleanHitSec = 0,
	}
end

function RhythmCombo.Step(state: RhythmComboState, dt: number, config: RhythmComboConfig): number
	if dt <= 0 then
		return RhythmCombo.GetDragReliefFraction(state, config)
	end

	local timeout = config.comboTimeoutSec or DEFAULT_TIMEOUT_SEC
	state.timeSinceCleanHitSec += dt
	if state.timeSinceCleanHitSec > timeout and state.stacks > 0 then
		-- Smooth decay of 4 stacks/sec when cadence stalls
		state.stacks = math.max(0, state.stacks - 4.0 * dt)
	end

	return RhythmCombo.GetDragReliefFraction(state, config)
end

function RhythmCombo.RecordPulse(
	state: RhythmComboState,
	wasCleanAlternating: boolean,
	antiMacroClean: boolean,
	config: RhythmComboConfig
): number
	local maxStacks = config.maxStacks or DEFAULT_MAX_STACKS
	local buildMult = config.comboBuildMult or 1.0

	if not antiMacroClean then
		-- Macro / robotic cadence immediately strips combo bonus
		state.stacks = 0
		return 0
	end

	if wasCleanAlternating then
		state.stacks = math.min(maxStacks, state.stacks + buildMult)
		state.timeSinceCleanHitSec = 0
	else
		if config.hardResetOnMistime then
			state.stacks = 0
		else
			state.stacks = math.max(0, state.stacks - 2)
		end
	end

	return RhythmCombo.GetDragReliefFraction(state, config)
end

function RhythmCombo.GetDragReliefFraction(
	state: RhythmComboState,
	config: RhythmComboConfig
): number
	local maxStacks = config.maxStacks or DEFAULT_MAX_STACKS
	if maxStacks <= 0 or state.stacks <= 0 then
		return 0
	end
	local ratio = math.clamp(state.stacks / maxStacks, 0, 1)
	local minStacks = config.dragReliefMinStacks or 0
	local effMult = if state.stacks >= minStacks
		then (config.dragReliefEfficiencyMult or 1.0)
		else 1.0
	local maxRelief = (config.maxDragReliefPct / 100) * effMult
	return math.clamp(ratio * maxRelief, 0, 0.25)
end

return RhythmCombo
