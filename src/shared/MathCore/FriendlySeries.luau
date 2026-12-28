--!strict
-- Series points are independent of currency, qualification and ranked records.
export type Result = { id: string, score: number? }
export type Round = { higherWins: boolean, results: { Result } }
export type Entry = { id: string, points: number, place: number }
local FriendlySeries = {}

-- Use only the original roster. Missing results and unfinished runs get zero.
-- Average occupied rank points for tied scores so a tie cannot mint points.
function FriendlySeries.Score(
	roster: { string },
	rounds: { Round },
	withdrawn: { [string]: boolean }
): { Entry }
	local totals: { [string]: number } = {}
	for _, id in roster do
		assert(totals[id] == nil, "duplicate entrant")
		totals[id] = 0
	end
	for _, round in rounds do
		local scores: { [string]: number } = {}
		local seen: { [string]: boolean } = {}
		for _, row in round.results do
			assert(totals[row.id] ~= nil and not seen[row.id], "unknown or duplicate entrant")
			seen[row.id] = true
			local score = row.score
			if score ~= nil then
				assert(score == score and math.abs(score) < math.huge, "non-finite score")
				scores[row.id] = score
			end
		end
		for id, score in scores do
			local points = #roster
			for other, value in scores do
				if other ~= id then
					if value == score then
						points -= 0.5
					elseif if round.higherWins then value > score else value < score then
						points -= 1
					end
				end
			end
			totals[id] += points
		end
	end
	local board: { Entry } = {}
	for id, points in totals do
		if not withdrawn[id] and points > 0 then
			table.insert(board, { id = id, points = points, place = 0 })
		end
	end
	table.sort(board, function(a, b)
		if a.points == b.points then
			return a.id < b.id
		end
		return a.points > b.points
	end)
	for i, row in board do
		local prev = board[i - 1]
		row.place = if prev and prev.points == row.points then prev.place else i
	end
	return board
end
export type State = {
	ids: { string },
	lanes: { string },
	names: { [string]: string },
	withdrawn: { [string]: boolean },
	rounds: { Round },
	index: number,
}
function FriendlySeries.New(roster: { any }): State
	local ids: { string } = {}
	local names: { [string]: string } = {}
	for lane, r in roster do
		local id = if r.userId then tostring(r.userId) else "AI" .. lane
		ids[lane] = id
		names[id] = r.displayName
	end
	return {
		ids = ids,
		lanes = table.clone(ids),
		names = names,
		withdrawn = {},
		rounds = {},
		index = 1,
	}
end

-- A later session with the same account must wait for the next cup.
function FriendlySeries.Withdraw(state: State, userId: number)
	state.withdrawn[tostring(userId)] = true
end

function FriendlySeries.IsActive(state: State, userId: number?): boolean
	if not userId then
		return true
	end
	local id = tostring(userId)
	return not state.withdrawn[id] and table.find(state.lanes, id) ~= nil
end

-- Keep historical IDs stable even if a vacant lane is removed between events.
function FriendlySeries.Advance(state: State, total: number): boolean
	if state.index >= total or #state.rounds ~= state.index then
		return false
	end
	local lanes: { string } = {}
	for _, id in state.lanes do
		if not state.withdrawn[id] then
			table.insert(lanes, id)
		end
	end
	state.lanes = lanes
	state.index += 1
	return true
end

function FriendlySeries.Finish(
	state: State,
	higherWins: boolean,
	verdicts: { any },
	rotation: { string }
)
	assert(#state.rounds + 1 == state.index, "round already scored")
	local previous = FriendlySeries.Score(state.ids, state.rounds, state.withdrawn)
	local before: { [string]: Entry } = {}
	for _, row in previous do
		before[row.id] = row
	end
	local round: Round = { higherWins = higherWins, results = {} }
	for _, v in verdicts do
		local id = state.lanes[v.laneIndex]
		if not state.withdrawn[id] and not v.incompleteReason then
			table.insert(round.results, { id = id, score = v.scoreValue })
		end
	end
	table.insert(state.rounds, round)
	local board = FriendlySeries.Score(state.ids, state.rounds, state.withdrawn)
	local rows = {}
	for _, row in board do
		local old = before[row.id]
		local gained = row.points - (if old then old.points else 0)
		-- Equal event scores share both points and displayed rank, regardless of lane order.
		local eventPlace = 1
		for _, other in board do
			local prior = before[other.id]
			if other.points - (if prior then prior.points else 0) > gained then
				eventPlace += 1
			end
		end
		table.insert(rows, {
			name = state.names[row.id],
			id = row.id,
			points = row.points,
			place = row.place,
			gained = gained,
			eventPlace = if gained > 0 then eventPlace else nil,
			climb = if old then old.place - row.place else 0,
		})
	end
	return {
		rows = rows,
		fieldSize = #state.ids,
		index = state.index,
		total = #rotation,
		nextEvent = rotation[state.index + 1],
	}
end
return FriendlySeries
