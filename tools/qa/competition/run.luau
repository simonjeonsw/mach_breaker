--!strict
-- selene: allow(incorrect_standard_library_use)
local fs = require("@lune/fs")
-- selene: allow(incorrect_standard_library_use)
local serde = require("@lune/serde")
-- selene: allow(incorrect_standard_library_use)
local process = require("@lune/process")
-- selene: allow(incorrect_standard_library_use)
local model = require("./Model")
-- selene: allow(incorrect_standard_library_use)
local queue = require("../../../src/shared/MathCore/QueueManager")
-- selene: allow(incorrect_standard_library_use)
local ui = require("../../../src/shared/MathCore/UIStateResolver")
-- selene: allow(incorrect_standard_library_use)
local verdict = require("../../../src/shared/MathCore/VerdictEngine")
-- selene: allow(incorrect_standard_library_use)
local profile = require("../../../src/shared/Profiles/ActiveProfile")
-- selene: allow(incorrect_standard_library_use)
local bracket = require("../../../src/shared/MathCore/TournamentBracket")

local checks = 0
local function check(ok: boolean, reason: string)
	assert(ok, reason)
	checks += 1
end

-- Input columns are in the units of this edition. Reject silent playlist drift.
local contract = {
	{ "slice_01_turbo_sprint", "sec", "lower_is_better" },
	{ "ev08_hyper_hurdle", "sec", "lower_is_better" },
	{ "ev01_aero_glider", "m", "higher_is_better" },
	{ "ev07_reflex_sniper", "pts", "higher_is_better" },
	{ "ev02_tower_breaker", "sec", "lower_is_better" },
}
for index, expected in contract do
	local matches = 0
	for _, event in profile.stagesOrEvents do
		if
			event.id == expected[1]
			and event.scoreUnit == expected[2]
			and event.scoreDirection == expected[3]
		then
			matches += 1
		end
	end
	check(
		matches == 1 and model.rotation[index] == expected[1],
		"GP 01 contract changed at event " .. index
	)
end

local policies: { { mode: string, action: string? } } = {
	{ mode = "CASUAL_HEAT", action = "NEW_HEAT" },
	{ mode = "FRIENDLY_SERIES", action = "NEW_CUP" },
	{ mode = "KNOCKOUT_TOURNAMENT" },
	{ mode = "RANKED_TIMETRIAL" },
	{ mode = "GRAND_PRIX" },
	{ mode = "UNKNOWN" },
}
for _, item in policies do
	local mode = item.mode
	for mask = 0, 31 do
		local function bit(b: number): boolean
			return bit32.btest(mask, b)
		end
		local action = model.retry(
			mode,
			if bit(1) then "JUDGING" else "RESET",
			bit(2),
			bit(4),
			bit(8),
			bit(16)
		)
		check(action == (if mask == 15 then item.action else nil), mode .. " retry mask " .. mask)
		local allowed = queue.CanRetry(
			if bit(1) then "JUDGING" else "RESET",
			mode,
			5,
			if bit(8) then 5 else 4,
			bit(4),
			if bit(2) then 1 else nil,
			bit(16)
		)
		check(allowed == (action ~= nil), mode .. " server mismatch " .. mask)
	end
	local ctx = {
		phase = "JUDGING",
		isInHeat = true,
		isEliminatedInKnockout = false,
		isTournamentActive = false,
		hasActiveLanes = true,
		modeId = mode,
		seriesFinal = true,
		isQueued = false,
		activeDrawer = "NONE" :: "NONE",
		eventId = model.rotation[1],
	}
	check(ui.Resolve(ctx).verdictRetry == (item.action ~= nil), mode .. " final UI")
	print(
		string.format(
			"SIM %s final retry | UI=%s guard=%s | action=%s",
			mode,
			tostring(ui.Resolve(ctx).verdictRetry),
			tostring(queue.CanRetry("JUDGING", mode, 5, 5, true, 1, false)),
			item.action or "OFF"
		)
	)
end

-- Cross-check the existing modes. These do not simulate persistent writes.
for _, item in policies do
	check(
		verdict.CanClaimOfficialWorldRecord(item.mode, true) == (item.mode == "RANKED_TIMETRIAL"),
		"record eligibility"
	)
	check(not verdict.CanClaimOfficialWorldRecord(item.mode, false), "invalid record")
end
local tied: { any } = {}
for i = 1, 3 do
	tied[i] = { scoreValue = 14.68, verdict = "QUALIFIED", laneIndex = i }
end
for i = 1, #tied do
	local place, coins = verdict.PodiumAward(
		"FRIENDLY_SERIES",
		tied,
		i,
		profile.economy.matchRewards.podiumBonusCoins
	)
	check(place == 1 and coins == 83, "tied friendly award")
end
local entrants: { any } = {}
for i = 1, 8 do
	entrants[i] = {
		id = tostring(i),
		displayName = "P" .. i,
		userId = i,
		archetypeId = "test",
		isBot = false,
	}
end
local ko = bracket.New(entrants, profile.tournamentConfig.rounds)
for i, size in profile.tournamentConfig.rounds do
	local results = {}
	for lane, player in ko.activeContestants do
		results[lane] = { contestantId = player.id, laneIndex = lane, scoreValue = 10 + lane }
	end
	check(#results == size, "knockout field")
	local nextRound = bracket.ResolveRound(
		ko,
		results,
		0,
		if i == 2 then "higher_is_better" else "lower_is_better"
	)
	check(#nextRound.advancing == size / 2, "knockout cut")
end
check(ko.isComplete and ko.champion ~= nil and ko.champion.id == "4", "knockout winner")

local ids = { 71, 12, 53, 24 }
local function rejected(callback: () -> (), expected: string)
	local ok, message = pcall(function()
		callback()
		return ""
	end)
	check(not ok and string.find(tostring(message), expected, 1, true) ~= nil, expected)
end
for _, bad in { { 1, 2, 3 }, { 1, 2, 3, 4, 5, 6, 7, 8, 9 }, { 1, 2, 3, 3 }, { 1, 2, 3, 0 } } do
	rejected(function()
		model.new("test", bad)
	end, if #bad == 4 then "invalid entrant" else "field size")
end
local function testRefusals()
	local state = model.new("test", ids)
	local function refuse(
		key: string,
		index: number,
		event: number,
		values: { any },
		reason: string
	)
		local before = serde.encode("json", state)
		rejected(function()
			model.submit(state, key, index, model.rotation[event], values)
		end, reason)
		check(serde.encode("json", state) == before, "rejection mutated state")
	end
	refuse("old", 1, 1, {}, "stale round")
	refuse("test", 2, 2, {}, "stale round")
	refuse("test", 1, 2, {}, "stale round")
	refuse("test", 1, 1, { 1, 2, 3 }, "missing or extra column")
	local invalid: { any } = { 0, -1, math.huge, 0 / 0, "X" }
	for _, bad in invalid do
		refuse("test", 1, 1, { "OUT", 2, 3, bad }, "invalid score")
	end
	refuse("test", 1, 1, { 10.123, 2, 3, 4 }, "unrounded score")
	local scores: { any } = { 10, "OUT", 11, 12 }
	model.submit(state, "test", 1, model.rotation[1], scores)
	refuse("test", 1, 1, scores, "stale round")
	refuse("test", 2, 2, { 14, 15, 16, 17 }, "withdrawn entrant returned")
	local frame = model.submit(state, "test", 2, model.rotation[2], { 14, "-", 13, 15 })
	check(
		frame.rows[3].points == 7 and frame.rows[3].eventPlace == 1 and frame.rows[2].place == nil,
		"remapped lane"
	)
	frame = model.submit(state, "test", 3, model.rotation[3], { "DQ", "-", "OUT", 311 })
	check(
		frame.status == "VOID_FIELD" and not frame.rows[4].winner and #state.cup.rounds == 2,
		"solo victory"
	)
	refuse("test", 3, 3, {}, "stale round")
end
testRefusals()

-- Enumerate four possible results per player for four players, in both directions.
-- The oracle groups occupied ranks by score, independently of FriendlySeries.
local batches = 0
for code = 0, 255 do
	local state = model.new("oracle", ids)
	local values: { any } = {}
	local counts = { 0, 0, 0 }
	for slot = 1, 4 do
		local x = math.floor(code / 4 ^ (slot - 1)) % 4
		values[slot] = if x == 0 then "DNF" else x
		if x ~= 0 then
			counts[x] += 1
		end
	end
	for step = 1, 3 do
		local frame = model.submit(state, "oracle", step, model.rotation[step], values)
		if step == 2 then
			continue
		end
		local remaining = 4
		local expected = { DNF = 0 } :: { [any]: number }
		for offset = 1, 3 do
			local score = if step == 1 then offset else 4 - offset
			expected[score] = remaining - (counts[score] - 1) / 2
			remaining -= counts[score]
		end
		for i, row in frame.rows do
			check(row.gained == expected[values[i]], "score distribution " .. code)
		end
		batches += 1
	end
end
for n = 4, 8 do
	local players = {}
	for i = 1, n do
		players[i] = i
	end
	for completed = 0, 2 do
		local state = model.new("finish", players)
		local values: { any } = table.create(n, "DNF")
		for i = 1, completed do
			values[i] = 10
		end
		for step, event in model.rotation do
			local frame = model.submit(state, "finish", step, event, values)
			for i, row in frame.rows do
				check(
					row.winner == (step == 5 and completed == 2 and i <= 2),
					"shared victory or void"
				)
			end
		end
		check(state.status == (if completed == 2 then "FINAL" else "VOID_RESULTS"), "final result")
		rejected(function()
			model.submit(state, "finish", 5, model.rotation[5], values)
		end, "stale round")
	end
end

local scenarios =
	serde.decode("json", fs.readFile(process.args[1] or "tools/qa/competition/cases.json"))
assert(#scenarios > 0, "empty file")
local report = {}
local expectedWinners = { "P2=16.5", "P1=17.5, P2=17.5", "P1=16", "", "P1=28" }
if not process.args[1] then
	check(#scenarios == #expectedWinners, "default fixture count")
end
for i, scenario in ipairs(scenarios) do
	assert(
		type(scenario.title) == "string" and type(scenario.note) == "string",
		"missing title or note"
	)
	local players = {}
	for j = 1, #scenario.rounds[1] do
		players[j] = j
	end
	local state = model.new("case-" .. i, players)
	for step, values in ipairs(scenario.rounds) do
		model.submit(state, state.key, step, model.rotation[step], values)
	end
	assert(state.status ~= "OPEN", "missing rounds in case " .. i)
	local winners = {}
	for _, row in state.frames[#state.frames].rows do
		if row.winner then
			table.insert(winners, "P" .. row.slot .. "=" .. row.points)
		end
	end
	local result = table.concat(winners, ", ")
	if not process.args[1] then
		check(result == expectedWinners[i], "default winner " .. i)
		if i == 1 then
			local fourth = state.frames[4].rows
			check(fourth[1].points - fourth[2].points == 1, "before reversal")
		elseif i == 2 then
			check(state.frames[5].rows[3].place == 3, "shared first skips second")
		elseif i == 3 then
			check(
				state.frames[2].rows[2].gained == 4 and not state.frames[5].rows[4].place,
				"DNF handling"
			)
		elseif i == 4 then
			check(state.status == "VOID_FIELD", "void field")
		elseif i == 5 then
			check(state.frames[1].rows[5].gained == 5, "eight player split")
		end
	end
	print(string.format("SIM case %d | %s | %s", i, state.status, result))
	report[i] = { title = scenario.title, note = scenario.note, frames = state.frames }
end
if not fs.isDir("local_backups/qa") then
	fs.writeDir("local_backups/qa")
end
fs.writeFile("local_backups/qa/competition.json", serde.encode("json", report, true))
print(
	string.format(
		"SIM competition PASS | %d assertions, %d scoring batches, %d scenarios",
		checks,
		batches,
		#report
	)
)
