--!strict
-- Pure server settlement. The fixed first roster, not the current lane count, sets points.
-- selene: allow(incorrect_standard_library_use)
local Series = require("./FriendlySeries")
-- selene: allow(incorrect_standard_library_use)
local profile = require("../Profiles/ActiveProfile")
local cfg = profile.session.grandPrix
local GP = {}

function GP.active(state: Series.State): number
	local n = 0
	for _, id in state.ids do
		if not state.withdrawn[id] then
			n += 1
		end
	end
	return n
end

function GP.void(state: Series.State, reason: string): any
	return {
		grandPrix = true,
		version = cfg.version,
		status = reason,
		void = true,
		rows = {},
		index = state.index,
		total = #cfg.rotation,
		fieldSize = #state.ids,
	}
end

function GP.finish(
	state: Series.State,
	higher: boolean,
	verdicts: { any },
	rotation: { string }
): any
	if #state.rounds + 1 ~= state.index then
		return GP.void(state, "DUPLICATE")
	end
	local seen: { [string]: boolean } = {}
	local dq: { [string]: boolean } = {}
	for _, v in verdicts do
		local id = state.lanes[v.laneIndex]
		if not id or id ~= tostring(v.userId) or seen[id] or state.withdrawn[id] then
			return GP.void(state, "INVALID_BATCH")
		end
		seen[id] = true
		if not v.incompleteReason then
			if
				type(v.scoreValue) ~= "number"
				or not (v.scoreValue > 0 and v.scoreValue < math.huge)
			then
				return GP.void(state, "INVALID_BATCH")
			end
			if v.rankedValid ~= true then
				dq[id] = true
			end
		end
	end
	for _, id in state.ids do
		if not state.withdrawn[id] and not seen[id] then
			return GP.void(state, "INVALID_BATCH")
		end
	end
	for id in dq do
		state.withdrawn[id] = true
	end
	if GP.active(state) < cfg.minRemaining then
		return GP.void(state, "VOID_FIELD")
	end
	local board: any = Series.Finish(state, higher, verdicts, rotation)
	local final = state.index == #rotation
	if final and #board.rows < cfg.minRemaining then
		return GP.void(state, "VOID_RESULTS")
	end
	board.grandPrix = true
	board.version = cfg.version
	board.disqualified = dq
	board.status = if final then "FINAL" else "OPEN"
	board.unplaced = {}
	local placed: { [string]: boolean } = {}
	local history: { [string]: { number } } = {}
	for _, id in state.ids do
		history[id] = table.create(state.index, 0)
	end
	for i, round in state.rounds do
		for _, entry in Series.Score(state.ids, { round }, {}) do
			history[entry.id][i] = entry.points
		end
	end
	for _, row in board.rows do
		placed[row.id] = true
		row.history = history[row.id]
	end
	for _, id in state.ids do
		if not placed[id] then
			table.insert(
				board.unplaced,
				{ id = id, name = state.names[id], out = state.withdrawn[id] == true }
			)
		end
	end
	return board
end

return GP
