--!strict
local cup = require("../../src/shared/MathCore/FriendlySeries")
local queue = require("../../src/shared/MathCore/QueueManager")
local profile = require("../../src/shared/Profiles/ActiveProfile")
local playlist = require("../../src/shared/MathCore/EventPlaylist")
local spec = profile.playlists.presets[profile.playlists.active]
local ids = {}
local higher = {}
for _, ev in profile.stagesOrEvents do
	if ev.enabledInVerticalSlice then
		table.insert(ids, ev.id)
		higher[ev.id] = ev.scoreDirection == "higher_is_better"
	end
end
local rotation: { string } = {}
local seed = 812
local function draw(n: number): number
	seed = (seed * 48271) % 2147483647
	return seed % n + 1
end
local changes = 0
local ties = 0
local attempts = 0
local finishes = 0
for match = 1, 10000 do
	local n = draw(7) + 1
	local roster = {}
	local q = queue.New(8)
	for i = 1, n do
		assert(queue.JoinQueue(q, i, "FRIENDLY_SERIES"), "join")
		roster[i] = { userId = i, displayName = "P" .. i }
	end
	assert(#queue.DequeueMatchBatch(q, "FRIENDLY_SERIES", 8) == n, "queue count")
	local series = cup.New(roster)
	rotation = playlist.Build(spec, ids, rotation, draw)
	local leader = ""
	for index, eventId in rotation do
		local results: { any } = {}
		local completed = 0
		for lane = 1, n do
			local dnf = draw(20) == 1
			results[lane] = {
				laneIndex = lane,
				scoreValue = draw(30),
				incompleteReason = if dnf then "TIMEOUT" else nil,
			}
			if not dnf then
				completed += 1
			end
		end
		attempts += n
		finishes += completed
		local board = cup.Finish(series, higher[eventId], results, rotation)
		local sum = 0
		for _, row in board.rows do
			sum += row.gained
		end
		assert(sum == completed * (2 * n - completed + 1) / 2, "points conservation")
		local first = board.rows[1]
		if index == #rotation - 1 and first and (not board.rows[2] or board.rows[2].place ~= 1) then
			leader = first.id
		end
		if index == #rotation and first then
			if board.rows[2] and board.rows[2].place == 1 then
				ties += 1
			elseif leader ~= "" and leader ~= first.id then
				changes += 1
			end
		end
		assert(cup.Advance(series, #rotation) == (index < #rotation), "advance guard")
	end
end
print(
	string.format(
		"SIM 10000 synthetic cups, %d rounds, %d/%d finishes, %d final lead changes, %d shared wins",
		10000 * #rotation,
		finishes,
		attempts,
		changes,
		ties
	)
)
