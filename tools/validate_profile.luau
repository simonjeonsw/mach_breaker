--!strict
local fs = require("@lune/fs")
local Playlist = require("../src/shared/MathCore/EventPlaylist")
local function positive(v: any): boolean
	return type(v) == "number" and v > 0 and v < math.huge
end
local function validate(data: any)
	local seen = {}
	local modules = {}
	local enabled = {}
	local translations = fs.readFile("src/shared/MathCore/LocaleText.luau")
	for _, ev in data.stagesOrEvents do
		assert(
			type(ev.id) == "string" and ev.id:match("^[%w_]+$") and not seen[ev.id],
			"Duplicate/invalid event ID: " .. tostring(ev.id)
		)
		seen[ev.id] = true
		if not ev.enabledInVerticalSlice then
			continue
		end
		local pack = assert(ev.pack, "Missing event pack: " .. ev.id)
		assert(
			pack.module:match("^[%a][%w_]*$") and not modules[pack.module],
			"Invalid or duplicate server module: " .. ev.id
		)
		modules[pack.module] = true
		local path = "src/server/Events/" .. pack.module .. ".luau"
		assert(fs.isFile(path), "Missing " .. path)
		local source = fs.readFile(path)
		assert(source:find('"' .. ev.id .. '"', 1, true), "Check event identifier in " .. path)
		if source:find("require(script.Parent.TimingHeat)", 1, true) then
			assert(
				source:find('TimingHeat.new("' .. ev.id .. '")', 1, true),
				"Invalid timing pack " .. ev.id
			)
			source = fs.readFile("src/server/Events/TimingHeat.luau")
			local timing = require("../src/shared/MathCore/TimingTrial")
			timing.Validate(ev.id, ev.parameters, ev.durationSec)
			local p = ev.parameters
			local best = if ev.scoreUnit == "pts"
				then timing.MaxPoints(p)
				else (p.count + 1) * p.interval
			local higher = ev.scoreDirection == "higher_is_better"
			assert(
				if higher then best > ev.defaultWorldRecord else best < ev.defaultWorldRecord,
				"Unreachable record"
			)
			for _, target in ev.qualifyingMediumByLevel do
				assert(
					if higher then target <= best else target >= best,
					"Unreachable qualification"
				)
			end
		end
		for _, method in
			{
				"new",
				"Prepare",
				"OnInputPulse",
				"Step",
				"GetSnapshot",
				"WriteSnapshot",
				"EvaluateVerdicts",
				"LockUnfinishedOnTimeout",
				"SetTelemetryCallbacks",
				"GetHumanProgressMap",
				"Cleanup",
			}
		do
			assert(
				source:match("function%s+[%w_]+[.:]" .. method .. "%s*%("),
				path .. " missing " .. method
			)
		end
		for _, field in { "label", "short", "hint" } do
			assert(
				translations:find('["' .. pack[field] .. '"]', 1, true),
				"Missing Korean " .. field .. " for " .. ev.id
			)
		end
		assert(
			positive(ev.durationSec) and positive(ev.defaultWorldRecord),
			"Invalid event duration or record: " .. ev.id
		)
		assert(
			ev.scoreDirection == "higher_is_better" or ev.scoreDirection == "lower_is_better",
			"Invalid scoring direction: " .. ev.id
		)
		assert(#ev.qualifyingMediumByLevel == 8, "Expected eight difficulty levels: " .. ev.id)
		for _, value in ev.qualifyingMediumByLevel do
			assert(positive(value), "Invalid target: " .. ev.id)
		end
		table.insert(enabled, ev.id)
	end
	assert(#enabled > 0, "No playable event packs")
	local function checkIds(ids: { string })
		for _, id in ids do
			assert(seen[id], "Unknown event ID: " .. id)
		end
	end
	local cfg = data.playlists
	local gp = data.session.grandPrix
	assert(
		type(gp.enabled) == "boolean" and #gp.version > 0 and gp.recruitSec > 0,
		"Invalid Grand Prix settings"
	)
	assert(
		gp.minStart % 1 == 0
			and gp.minRemaining % 1 == 0
			and gp.minRemaining >= 2
			and gp.minRemaining <= gp.minStart
			and gp.minStart <= data.session.maxPlayersPerMatch,
		"Invalid Grand Prix field"
	)
	assert(gp.level % 1 == 0 and gp.level >= 1 and gp.level <= 8, "Invalid Grand Prix level")
	local seen = {}
	for _, mode in data.session.gameModes do
		assert(not seen[mode], "Duplicate game mode")
		seen[mode] = true
	end
	for _, mode in
		{
			"CASUAL_HEAT",
			"FRIENDLY_SERIES",
			"KNOCKOUT_TOURNAMENT",
			"RANKED_TIMETRIAL",
			"GRAND_PRIX",
		}
	do
		assert(seen[mode], "Missing game mode " .. mode)
	end
	assert(#data.session.gameModes == 5, "Unknown game mode")
	assert(cfg.presets[cfg.active], "Unknown active playlist")
	for name, spec in cfg.presets do
		checkIds(spec.pool)
		checkIds(spec.exclude)
		assert(type(spec.avoidRecent) == "boolean", "Expected avoidRecent boolean")
		local count = #Playlist.Candidates(spec, enabled)
		if name == cfg.active then
			assert(count > 0, "No playable candidates in " .. name)
		end
	end
	local enabledSet: { [string]: boolean } = {}
	for _, id in enabled do
		enabledSet[id] = true
	end
	assert(#data.tournamentConfig.eventRotation > 0, "Empty tournament eventRotation")
	for _, id in data.tournamentConfig.eventRotation do
		assert(enabledSet[id], "Tournament rotation event not enabled: " .. id)
	end
	local previous = data.session.maxPlayersPerMatch + 1
	for _, size in data.tournamentConfig.rounds do
		assert(size >= 2 and size < previous and size % 1 == 0, "Invalid tournament bracket")
		previous = size
	end
	assert(previous == 2, "Tournament must end with two finalists")
	local themes = data.worldThemes
	assert(themes.presets[themes.active], "Unknown world theme")
	for _, palette in themes.presets do
		for _, color in { palette.deck, palette.trim, palette.track } do
			assert(color:match("^#%x%x%x%x%x%x$"), "Invalid palette")
		end
	end
	local anchors = {
		LobbyOrigin = true,
		ChampionPodium_1st = true,
		ChampionPodium_2nd = true,
		ChampionPodium_3rd = true,
	}
	local budget = 0
	for _, slot in themes.lobbySlots do
		assert(
			anchors[slot.anchor]
				and slot.key:match("^[%w_]+$")
				and (
					slot.key:match("^decor_")
					or slot.key:match("^building_")
					or slot.key:match("^prop_")
				),
			"Invalid lobby slot"
		)
		assert(
			positive(slot.scale)
				and slot.scale <= 10
				and positive(slot.maxParts)
				and slot.maxParts % 1 == 0,
			"Invalid lobby model budget/scale"
		)
		assert(#slot.offset == 3 and math.abs(slot.yaw) <= 360, "Invalid lobby transform")
		for _, v in slot.offset do
			assert(math.abs(v) <= 500, "Invalid lobby offset")
		end
		budget += slot.maxParts
	end
	assert(budget <= 1000, "Lobby decoration budget exceeds 1000 parts")
end
return validate
