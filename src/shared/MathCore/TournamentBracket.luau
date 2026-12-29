--!strict
-- Pure 3-Round Survival Knockout Tournament State Machine (8 -> 4 -> 2 -> Champion)
-- Includes deterministic tie-breaking and zero-risk free-coin Finalist Cheer Prediction.
-- Zero Roblox Instance dependencies; 100% testable headlessly in Lune.

export type Contestant = {
	id: string, -- "u:<userId>" for human or "b:<botIndex>" for AI bot
	userId: number?,
	displayName: string,
	archetypeId: string,
	isBot: boolean,
	botSkillTier: string?,
}

export type RoundResultEntry = {
	incompleteReason: ("NO_START" | "TIMEOUT")?,
	contestantId: string,
	laneIndex: number,
	scoreValue: number, -- lower is better for sprint
}

export type CheerReward = {
	userId: number,
	pickedContestantId: string,
	won: boolean,
	bonusCoins: number,
}

export type BracketState = {
	roundIndex: number, -- 1 (8->4), 2 (4->2), 3 (Final 2->1)
	roundsConfig: { number }, -- { 8, 4, 2 }
	activeContestants: { Contestant },
	eliminatedUserIds: { [number]: boolean },
	cheerPicks: { [number]: string }, -- spectator userId -> finalist contestantId
	champion: Contestant?,
	isComplete: boolean,
}

export type RoundAdvanceOutcome = {
	advancing: { Contestant },
	eliminated: { Contestant },
	champion: Contestant?,
	nextRoundIndex: number,
	isTournamentComplete: boolean,
	cheerRewards: { CheerReward },
}

export type DisconnectOutcome = {
	wasActive: boolean,
	remainingActiveHumans: number,
	remainingTotalHumans: number,
}

local TournamentBracket = {}

function TournamentBracket.FormatChampionScore(value: number, unit: string): string
	if unit == "pts" then
		return string.format("%d PTS", value)
	elseif unit == "m" then
		return string.format("%.1fm", value)
	elseif unit == "sec" then
		return string.format("%.2fs", value)
	end
	return string.format("%.2f %s", value, unit)
end

function TournamentBracket.New(
	initialContestants: { Contestant },
	roundsConfig: { number }?
): BracketState
	local cfg = roundsConfig or { 8, 4, 2 }
	local copied: { Contestant } = table.clone(initialContestants)
	return {
		roundIndex = 1,
		roundsConfig = table.clone(cfg),
		activeContestants = copied,
		eliminatedUserIds = {},
		cheerPicks = {},
		champion = nil,
		isComplete = false,
	}
end

function TournamentBracket.GetTargetCutoff(state: BracketState): number
	local nextSize = state.roundsConfig[state.roundIndex + 1]
	if nextSize ~= nil then
		return nextSize
	end
	return 1 -- Final round crowns 1 Champion
end

function TournamentBracket.IsFinalRound(state: BracketState): boolean
	return state.roundIndex >= #state.roundsConfig
end

-- Close before the first competitive input, including the finish-coast interval.
function TournamentBracket.CanPick(phase: string): boolean
	return phase == "COUNTDOWN"
end

function TournamentBracket.SetCheerPick(
	state: BracketState,
	spectatorUserId: number,
	targetContestantId: string
): boolean
	if not state.eliminatedUserIds[spectatorUserId] then
		return false
	end
	for _, c in ipairs(state.activeContestants) do
		if c.id == targetContestantId then
			state.cheerPicks[spectatorUserId] = targetContestantId
			return true
		end
	end
	return false
end

function TournamentBracket.ResolveRound(
	state: BracketState,
	results: { RoundResultEntry },
	cheerBonusCoins: number,
	scoreDirection: string?
): RoundAdvanceOutcome
	local byId: { [string]: Contestant } = {}
	for _, c in ipairs(state.activeContestants) do
		byId[c.id] = c
	end

	-- Deterministic sort: lowest scoreValue for lower_is_better, highest for higher_is_better; ties broken by laneIndex
	local isHigherBetter = (scoreDirection == "higher_is_better")
	local sorted: { RoundResultEntry } = {}
	for _, result in results do
		if byId[result.contestantId] then
			table.insert(sorted, result)
		end
	end
	table.sort(sorted, function(a, b)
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

	local cutoff = TournamentBracket.GetTargetCutoff(state)
	local advancing: { Contestant } = {}
	local eliminated: { Contestant } = {}

	for rank, res in ipairs(sorted) do
		local contestant = byId[res.contestantId]
		if contestant then
			if rank <= cutoff and not res.incompleteReason then
				table.insert(advancing, contestant)
			else
				table.insert(eliminated, contestant)
				if contestant.userId ~= nil then
					state.eliminatedUserIds[contestant.userId] = true
				end
			end
		end
	end

	local cheerRewards: { CheerReward } = {}
	local champion: Contestant? = nil

	if TournamentBracket.IsFinalRound(state) or cutoff <= 1 or #advancing == 0 then
		champion = advancing[1]
		state.champion = champion
		state.activeContestants = advancing
		state.isComplete = true

		-- Resolve zero-risk free-coin Cheer Predictions (correct pick wins bonusCoins; wrong pick loses 0)
		local champId = if champion then champion.id else ""
		for specUserId, pickedId in pairs(state.cheerPicks) do
			local won = (champId ~= "" and pickedId == champId)
			table.insert(cheerRewards, {
				userId = specUserId,
				pickedContestantId = pickedId,
				won = won,
				bonusCoins = if won then cheerBonusCoins else 0,
			})
		end
		table.sort(cheerRewards, function(a, b)
			return a.userId < b.userId
		end)
	else
		state.activeContestants = advancing
		state.roundIndex += 1
	end

	return {
		advancing = advancing,
		eliminated = eliminated,
		champion = champion,
		nextRoundIndex = state.roundIndex,
		isTournamentComplete = state.isComplete,
		cheerRewards = cheerRewards,
	}
end

-- TASK-041 [P1-3]: Pure tournament disconnect cleanup for active contestants and eliminated spectators.
-- Generic & reusable across any elimination bracket game.
function TournamentBracket.HandlePlayerDisconnect(
	state: BracketState,
	userId: number
): DisconnectOutcome
	local wasActive = false
	for i = #state.activeContestants, 1, -1 do
		local c = state.activeContestants[i]
		if not c.isBot and c.userId == userId then
			table.remove(state.activeContestants, i)
			wasActive = true
		end
	end

	state.cheerPicks[userId] = nil
	state.eliminatedUserIds[userId] = nil

	local remainingActiveHumans = 0
	for _, c in ipairs(state.activeContestants) do
		if not c.isBot and c.userId ~= nil then
			remainingActiveHumans += 1
		end
	end

	local remainingEliminatedHumans = 0
	for _, isElim in pairs(state.eliminatedUserIds) do
		if isElim == true then
			remainingEliminatedHumans += 1
		end
	end

	return {
		wasActive = wasActive,
		remainingActiveHumans = remainingActiveHumans,
		remainingTotalHumans = remainingActiveHumans + remainingEliminatedHumans,
	}
end

return TournamentBracket
