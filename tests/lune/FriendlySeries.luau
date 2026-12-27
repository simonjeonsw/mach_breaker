--!strict
-- Offline design experiment only. Never grants coins, modifies profiles or joins the queue.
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
return FriendlySeries
