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

export type SymmetricLaneInput = {
	incompleteReason: ("NO_START" | "TIMEOUT")?,
	laneIndex: number,
	userId: number?,
	scoreValue: number,
	rankedValid: boolean,
}

local VerdictEngine = {}
-- selene: allow(incorrect_standard_library_use)
local Policy = require("./ModePolicy")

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
	return isQualified and Policy.podium(modeId) and totalParticipants >= 2
end

-- The server supplies sorted verdicts after removing departures. Friendly ties
-- share the occupied slots, including zero-value slots beyond the podium.
function VerdictEngine.PodiumAward(
	modeId: string,
	verdicts: { GameTypes.LaneVerdict },
	index: number,
	bonuses: { number }
): (number, number)
	local lane = verdicts[index]
	if lane.incompleteReason then
		return index, 0
	end
	local first, last = index, index
	if modeId == "FRIENDLY_SERIES" then
		-- Use the exact official score, as in FriendlySeries.Score.
		while first > 1 and verdicts[first - 1].scoreValue == lane.scoreValue do
			first -= 1
		end
		while last < #verdicts do
			local nextLane = verdicts[last + 1]
			if nextLane.incompleteReason or nextLane.scoreValue ~= lane.scoreValue then
				break
			end
			last += 1
		end
	end
	if not VerdictEngine.IsPodiumBonusEligible(modeId, lane.verdict, #verdicts) then
		return first, 0
	end
	local pool = 0
	for rank = first, last do
		pool += bonuses[rank] or 0
	end
	return first, math.floor(pool / (last - first + 1))
end

-- TASK-040B Fix #2: Official World Records (+3 Apex Medals & WR persistence) are strictly
-- eligible in normalized RANKED_TIMETRIAL with an anti-macro-clean run (rankedValid == true).
function VerdictEngine.CanClaimOfficialWorldRecord(modeId: string, rankedValid: boolean): boolean
	return Policy.officialRecords(modeId) and rankedValid == true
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

-- TASK-041 [P1-4]: Pure symmetric multi-lane adjudication against a frozen baselineWorldRecord.
-- Guarantees lane-order-independent verdicts when multiple players beat WR in the same heat.
function VerdictEngine.EvaluateSymmetricBatch(
	entries: { SymmetricLaneInput },
	rule: EventVerdictRule,
	difficulty: GameTypes.DifficultyTier,
	levelIndex: number,
	baselineWorldRecord: number,
	modeId: string
): ({ GameTypes.LaneVerdict }, number)
	local verdicts: { GameTypes.LaneVerdict } = {}
	for _, entry in ipairs(entries) do
		local canClaimWr = VerdictEngine.CanClaimOfficialWorldRecord(modeId, entry.rankedValid)
		local eval = VerdictEngine.Evaluate(
			entry.scoreValue,
			rule,
			difficulty,
			levelIndex,
			baselineWorldRecord,
			canClaimWr
		)
		table.insert(verdicts, {
			laneIndex = entry.laneIndex,
			userId = entry.userId,
			scoreValue = entry.scoreValue,
			qualifyingThreshold = eval.qualifyingThreshold,
			worldRecord = eval.worldRecord,
			incompleteReason = entry.incompleteReason,
			verdict = if entry.incompleteReason then "DISQUALIFIED" else eval.verdict,
			nearMissDelta = eval.nearMissDelta,
			rankedValid = not entry.incompleteReason and entry.rankedValid,
			ghostBuffer = nil,
		})
	end

	local isHigherBetter = (rule.scoreDirection == "higher_is_better")
	table.sort(verdicts, function(a, b)
		if (a.incompleteReason ~= nil) ~= (b.incompleteReason ~= nil) then
			return b.incompleteReason ~= nil
		end
		if math.abs(a.scoreValue - b.scoreValue) > 1e-6 then
			if isHigherBetter then
				return a.scoreValue > b.scoreValue
			end
			return a.scoreValue < b.scoreValue
		end
		return a.laneIndex < b.laneIndex
	end)

	local nextWr = baselineWorldRecord
	local best = verdicts[1]
	if
		best
		and best.userId ~= nil
		and best.verdict == "NEW_WORLD_RECORD"
		and VerdictEngine.CanClaimOfficialWorldRecord(modeId, best.rankedValid)
	then
		nextWr = best.scoreValue
	end

	return verdicts, nextWr
end

-- The nearest human finish can be separated by several bots. Earlier rank wins equal gaps.
function VerdictEngine.ClosestPlayer(verdicts: { GameTypes.LaneVerdict }, myRank: number): number?
	local me = verdicts[myRank]
	if not me or me.incompleteReason or not me.userId then
		return nil
	end
	local bestRank: number? = nil
	local bestGap = math.huge
	for rank, v in verdicts do
		if v.userId and v.userId ~= me.userId and not v.incompleteReason then
			local gap = math.round(math.abs(v.scoreValue - me.scoreValue) * 100)
			if gap < bestGap then
				bestGap = gap
				bestRank = rank
			end
		end
	end
	return bestRank
end

-- Six lines fit the card. Keep the podium and the local three-runner contest together.
function VerdictEngine.ShowStanding(rank: number, myRank: number, count: number): boolean
	if rank < 1 or rank > count then
		return false
	end
	local start = math.clamp(myRank - 1, 4, math.max(4, count - 2))
	return rank <= 3 or (rank >= start and rank < start + 3)
end

return VerdictEngine
