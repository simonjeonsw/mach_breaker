--!strict
-- Pure Cross-Platform Simultaneous-Chord & Key-Rollover Policy (Zero Roblox Instance dependencies)
-- Eliminates false ACTION_BOTH penalties during organic 10-15 Hz PC 2-key rollover (dwell overlap 10-25ms
-- when inter-press gap is 65-95ms) while applying identical simultaneous-chord rules (< chordWindowMs)
-- across PC keyboard, Console gamepad buttons, and Mobile dual-thumb touch pads.

-- selene: allow(incorrect_standard_library_use)
local GameTypes = require("../Types/GameTypes")

export type ChordSide = "LEFT" | "RIGHT"

export type InputChordState = {
	lastLeftDownAt: number?,
	lastRightDownAt: number?,
}

local InputChordPolicy = {}

function InputChordPolicy.NewState(): InputChordState
	return {
		lastLeftDownAt = nil,
		lastRightDownAt = nil,
	}
end

function InputChordPolicy.Reset(state: InputChordState)
	state.lastLeftDownAt = nil
	state.lastRightDownAt = nil
end

function InputChordPolicy.ResolveDirectionalPulse(
	state: InputChordState,
	side: ChordSide,
	nowSec: number,
	chordWindowMs: number
): number
	local windowMs = math.max(0, chordWindowMs)

	if side == "LEFT" then
		local oppositePressTime = state.lastRightDownAt
		state.lastLeftDownAt = nowSec
		if oppositePressTime ~= nil then
			local deltaMs = (nowSec - oppositePressTime) * 1000
			if deltaMs >= 0 and deltaMs < windowMs then
				return GameTypes.ACTION_BOTH
			end
		end
		return GameTypes.ACTION_LEFT
	end

	local oppositePressTime = state.lastLeftDownAt
	state.lastRightDownAt = nowSec
	if oppositePressTime ~= nil then
		local deltaMs = (nowSec - oppositePressTime) * 1000
		if deltaMs >= 0 and deltaMs < windowMs then
			return GameTypes.ACTION_BOTH
		end
	end
	return GameTypes.ACTION_RIGHT
end

return InputChordPolicy
