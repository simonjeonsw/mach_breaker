--!strict
-- Offline adapter to runtime settlement. Fixtures supply adjudicated results, never raw input.
-- selene: allow(incorrect_standard_library_use)
local series = require("../../../src/shared/MathCore/FriendlySeries")
-- selene: allow(incorrect_standard_library_use)
local profile = require("../../../src/shared/Profiles/ActiveProfile")
-- selene: allow(incorrect_standard_library_use)
local gp = require("../../../src/shared/MathCore/GrandPrix")
-- selene: allow(incorrect_standard_library_use)
local policy = require("../../../src/shared/MathCore/ModePolicy")

local model = {}

function model.retry(
	mode: string,
	phase: string,
	participant: boolean,
	final: boolean,
	current: boolean,
	voted: boolean
): string?
	if phase ~= "JUDGING" or not participant or not final or not current or voted then
		return nil
	end
	return policy.retryAction(mode, final)
end

local events: { [string]: any } = {}
for _, event in profile.stagesOrEvents do
	if event.enabledInVerticalSlice then
		events[event.id] = event
	end
end
local spec = profile.session.grandPrix
assert(policy.validRotation(spec.rotation, profile.stagesOrEvents), "incomplete GP schedule")
local rotation = table.clone(spec.rotation)
model.rotation = table.freeze(rotation)
model.minStart = spec.minStart
model.minActive = spec.minRemaining

type State = {
	key: string,
	cup: series.State,
	removed: { [string]: string },
	status: string,
	frames: { any },
}

function model.new(key: string, ids: { number }): State
	assert(
		#key > 0 and #ids >= model.minStart and #ids <= profile.session.maxPlayersPerMatch,
		"field size"
	)
	local roster, seen = {}, {}
	for i, id in ipairs(ids) do
		assert(type(id) == "number" and id > 0 and id % 1 == 0 and not seen[id], "invalid entrant")
		seen[id] = true
		roster[i] = { userId = id, displayName = "P" .. i }
	end
	return { key = key, cup = series.New(roster), removed = {}, status = "OPEN", frames = {} }
end

-- Columns always address the original entrants. Rebuild the lane lookup after withdrawals.
-- Reject a stale, malformed or incomplete batch before mutating the series.
function model.submit(state: State, key: string, index: number, eventId: string, values: { any })
	local cup = state.cup
	assert(
		state.status == "OPEN"
			and key == state.key
			and index == cup.index
			and rotation[index] == eventId,
		"stale round"
	)
	assert(#values == #cup.ids, "missing or extra column")
	local event = events[eventId]
	local verdicts: { { laneIndex: number, scoreValue: number, incompleteReason: string? } } = {}
	local departures: { [string]: string } = {}
	local scale = ({ sec = 100, m = 10, pts = 1 })[event.scoreUnit]
	assert(
		scale
			and (
				event.scoreDirection == "higher_is_better"
				or event.scoreDirection == "lower_is_better"
			),
		"event contract"
	)
	for i, id in ipairs(cup.ids) do
		local value = values[i]
		if state.removed[id] then
			assert(value == "-", "withdrawn entrant returned")
		elseif value == "OUT" or value == "DQ" then
			departures[id] = value
		else
			local lane = assert(table.find(cup.lanes, id), "unknown lane")
			if value == "DNF" then
				table.insert(
					verdicts,
					{ laneIndex = lane, incompleteReason = "TIMEOUT", scoreValue = 0 }
				)
			else
				assert(type(value) == "number" and value > 0 and value < math.huge, "invalid score")
				local scaled = value * scale
				assert(math.abs(scaled - math.round(scaled)) < 1e-6, "unrounded score")
				table.insert(
					verdicts,
					{ laneIndex = lane, scoreValue = math.round(scaled) / scale }
				)
			end
		end
	end
	for id, reason in departures do
		state.removed[id] = reason
		series.Withdraw(cup, assert(tonumber(id)))
	end
	local inputs = {}
	for _, v in verdicts do
		table.insert(inputs, {
			laneIndex = v.laneIndex,
			userId = tonumber(cup.lanes[v.laneIndex]),
			scoreValue = v.scoreValue,
			incompleteReason = v.incompleteReason,
			rankedValid = true,
		})
	end
	local board = gp.finish(cup, event.scoreDirection == "higher_is_better", inputs, rotation)
	local status: string = board.status
	if status == "OPEN" then
		assert(series.Advance(cup, #rotation))
	end
	-- Keep DNF-only and withdrawn entrants visible even though they have no place.
	local ranked: { [string]: any } = {}
	if board then
		for _, row in board.rows do
			ranked[row.id] = row
		end
	end
	local rows = {}
	for i, id in ipairs(cup.ids) do
		local r = ranked[id]
		table.insert(rows, {
			slot = i,
			value = state.removed[id] or values[i],
			gained = if r then r.gained else 0,
			points = if r then r.points else 0,
			place = if r then r.place else nil,
			eventPlace = if r then r.eventPlace else nil,
			winner = status == "FINAL" and r ~= nil and r.place == 1,
		})
	end
	state.status = status
	local frame = { status = status, event = eventId, unit = event.scoreUnit, rows = rows }
	table.insert(state.frames, frame)
	return frame
end

return model
