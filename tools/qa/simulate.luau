--!strict
local cup = require("../../src/shared/MathCore/FriendlySeries")
local queue = require("../../src/shared/MathCore/QueueManager")
local summary = require("../../src/shared/MathCore/CupSummary")
local translator = require("../../src/shared/MathCore/LocaleText")
local ko, en = translator("ko"), translator("en")
local summaries = 0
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
		for i = 1, n do
			local result = results[i]
			local report = summary.Render(
				board,
				tostring(i),
				if result.incompleteReason then nil else tostring(result.scoreValue),
				if i % 2 == 0 then ko else en
			)
			local winner = false
			for _, row in board.rows do
				if row.id == tostring(i) then
					winner = row.place == 1 and index == #rotation
					if result.incompleteReason then
						assert(not row.eventPlace, "incomplete lane placement")
					else
						local place = 1
						for _, other in results do
							if
								not other.incompleteReason
								and (
									if higher[eventId]
										then other.scoreValue > result.scoreValue
										else other.scoreValue < result.scoreValue
								)
							then
								place += 1
							end
						end
						assert(row.eventPlace == place, "event order")
					end
				end
			end
			assert(
				report.winner == winner and utf8.len(report.hint) ~= nil and #report.standings > 0,
				"invalid personal result"
			)
			summaries += 1
		end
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

print("SIM " .. summaries .. " personal result checks")
-- Deterministic response delays include the combined display, decision and transport time.
-- These are synthetic input schedules, never measured player/device latency.
local Trial = require("../../src/shared/MathCore/TimingTrial")
for _, ev in profile.stagesOrEvents do
	if
		not ev.enabledInVerticalSlice
		or (ev.id ~= "ev07_reflex_sniper" and ev.id ~= "ev08_hyper_hurdle")
	then
		continue
	end
	local shooting = ev.id == "ev07_reflex_sniper"
	local p = ev.parameters
	local summary = {}
	for _, lag in { 0.22, 0.38, 0.60 } do
		local completes = 0
		local qualifies = 0
		local total = 0
		for sample = 1, 120 do
			local state = Trial.New(p, if shooting then Trial.Deck(p.count, draw) else {})
			local pending = 0
			local scheduled = 0
			local mask = 0
			local hz = if sample % 2 == 0 then 30 else 60
			for step = 1, ev.durationSec * hz do
				local t = step / hz
				Trial.Step(state, t)
				if state.done then
					break
				end
				local cue = Trial.Cue(state, t)
				if
					scheduled ~= state.index and (cue == "LEFT" or cue == "RIGHT" or cue == "JUMP")
				then
					scheduled = state.index
					pending = t + lag + (draw(161) - 81) / 1000
					mask = if cue == "JUMP" then 0x20 elseif cue == "LEFT" then 0x40 else 0x10
					if shooting and draw(10) == 1 then
						mask = 0x50 - mask
					end
				end
				if pending > 0 and t >= pending then
					if scheduled == state.index then
						Trial.Press(state, t, mask)
					end
					pending = 0
				end
			end
			assert(state.done, "Trial exceeded time budget")
			total += state.score
			if Trial.Complete(state) then
				completes += 1
				local target = ev.qualifyingMediumByLevel[5]
				if
					(shooting and state.score >= target) or (not shooting and state.score <= target)
				then
					qualifies += 1
				end
			end
		end
		table.insert(
			summary,
			string.format(
				"%dms finish=%d/120 qualify=%d mean=%.2f",
				lag * 1000,
				completes,
				qualifies,
				total / 120
			)
		)
	end
	print("SIM " .. ev.id .. " " .. table.concat(summary, " | "))
end
