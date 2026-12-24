--!strict
-- Parameterized Event Qualifying & World Record Verdict Engine
-- Supports all 4 difficulties (EASY/MEDIUM/HARD/VERY_HARD) x 8 levels (1..8)
-- Matches ROM verdict routine 0x008CB0 (0=QUALIFIED, 1=NEW_WORLD_RECORD, 2=DISQUALIFIED)

-- selene: allow(incorrect_standard_library_use)
local GameTypes = require("../Types/GameTypes")

export type EventVerdictRule = {
	scoreDirection: GameTypes.ScoreDirection,
	defaultWorldRecord: number,
	qualifyingByDifficulty: { [string]: { number } }?,
	qualifyingMediumByLevel: { number },
	noDisqualification: boolean?,
}

export type VerdictOutput = {
	verdict: GameTypes.VerdictCode,
	qualifyingThreshold: number?,
	worldRecord: number,
	nearMissDelta: number?, -- Positive distance from qualifying or WR when close
}

local VerdictEngine = {}

function VerdictEngine.GetQualifyingThreshold(
	rule: EventVerdictRule,
	difficulty: GameTypes.DifficultyTier,
	levelIndex: number
): number?
	if rule.noDisqualification then
		return nil
	end

	local levels: { number }? = nil
	if rule.qualifyingByDifficulty then
		levels = rule.qualifyingByDifficulty[difficulty]
	end
	if not levels then
		levels = rule.qualifyingMediumByLevel
	end
	if not levels or #levels == 0 then
		return nil
	end

	local clampedIdx = math.clamp(math.floor(levelIndex), 1, #levels)
	return levels[clampedIdx]
end

local function isBetterOrEqual(
	score: number,
	target: number,
	direction: GameTypes.ScoreDirection
): boolean
	if direction == "lower_is_better" then
		return score <= target
	end
	return score >= target
end

local function isStrictlyBetter(
	score: number,
	target: number,
	direction: GameTypes.ScoreDirection
): boolean
	if direction == "lower_is_better" then
		return score < target
	end
	return score > target
end

function VerdictEngine.Evaluate(
	scoreValue: number,
	rule: EventVerdictRule,
	difficulty: GameTypes.DifficultyTier,
	levelIndex: number,
	currentWorldRecord: number?,
	rankedValid: boolean?
): VerdictOutput
	local wr = currentWorldRecord or rule.defaultWorldRecord
	local threshold = VerdictEngine.GetQualifyingThreshold(rule, difficulty, levelIndex)
	local canClaimWr = if rankedValid == nil then true else rankedValid

	if threshold ~= nil and not isBetterOrEqual(scoreValue, threshold, rule.scoreDirection) then
		local missDelta = math.abs(scoreValue - threshold)
		return {
			verdict = "DISQUALIFIED",
			qualifyingThreshold = threshold,
			worldRecord = wr,
			nearMissDelta = math.floor(missDelta * 100 + 0.5) / 100,
		}
	end

	if canClaimWr and isStrictlyBetter(scoreValue, wr, rule.scoreDirection) then
		return {
			verdict = "NEW_WORLD_RECORD",
			qualifyingThreshold = threshold,
			worldRecord = wr,
			nearMissDelta = nil,
		}
	end

	local wrDelta = math.abs(scoreValue - wr)
	return {
		verdict = "QUALIFIED",
		qualifyingThreshold = threshold,
		worldRecord = wr,
		nearMissDelta = math.floor(wrDelta * 100 + 0.5) / 100,
	}
end

-- Fix #3 (TASK-040): Prevent solo AFK / Ranked podium bonus farming.
-- Podium bonus coins are ONLY granted when QUALIFIED/WR in a multi-racer non-Ranked heat (>= 2 lanes).
function VerdictEngine.IsPodiumBonusEligible(
	modeId: string,
	verdict: GameTypes.VerdictCode,
	totalParticipants: number
): boolean
	local isQualified = (verdict == "QUALIFIED" or verdict == "NEW_WORLD_RECORD")
	return isQualified and modeId ~= "RANKED_TIMETRIAL" and totalParticipants >= 2
end

-- TASK-040B Fix #2: Official World Records (+3 Apex Medals & WR persistence) are strictly
-- eligible in normalized RANKED_TIMETRIAL with an anti-macro-clean run (rankedValid == true).
function VerdictEngine.CanClaimOfficialWorldRecord(modeId: string, rankedValid: boolean): boolean
	return modeId == "RANKED_TIMETRIAL" and rankedValid == true
end

-- Pure strict comparator used to guard multi-WR updates in the same heat so a slower #2 WR
-- never overwrites a faster #1 WR.
function VerdictEngine.IsStrictlyBetterScore(
	candidate: number,
	currentBest: number,
	direction: GameTypes.ScoreDirection
): boolean
	return isStrictlyBetter(candidate, currentBest, direction)
end

return VerdictEngine
