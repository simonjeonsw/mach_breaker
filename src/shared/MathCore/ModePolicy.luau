--!strict
-- Shared by the server, client, and offline scenarios. Unregistered modes have no permissions.
-- selene: allow(incorrect_standard_library_use)
local profile = require("../Profiles/ActiveProfile")
local gp = profile.session.grandPrix
local Policy = {}
local series = { FRIENDLY_SERIES = true, GRAND_PRIX = true } :: { [string]: boolean }
local retry = { CASUAL_HEAT = "NEW_HEAT", FRIENDLY_SERIES = "NEW_CUP" } :: { [string]: string }
local podium =
	{ CASUAL_HEAT = true, FRIENDLY_SERIES = true, KNOCKOUT_TOURNAMENT = true } :: { [string]: boolean }

function Policy.validRotation(rotation: { string }, events: { any }): boolean
	if #rotation ~= 5 then
		return false
	end
	local seen: { [string]: boolean } = {}
	for _, id in rotation do
		if seen[id] then
			return false
		end
		local found = false
		for _, ev in events do
			if
				ev.id == id
				and ev.enabledInVerticalSlice
				and (
					ev.scoreDirection == "lower_is_better"
					or ev.scoreDirection == "higher_is_better"
				)
			then
				found = true
			end
		end
		if not found then
			return false
		end
		seen[id] = true
	end
	return true
end

Policy.gpEnabled = gp.enabled and Policy.validRotation(gp.rotation, profile.stagesOrEvents)
function Policy.enabled(mode: string): boolean
	return table.find(profile.session.gameModes, mode) ~= nil
		and (mode ~= "GRAND_PRIX" or Policy.gpEnabled)
end
function Policy.isSeries(mode: string): boolean
	return series[mode] == true
end
function Policy.retryAction(mode: string, final: boolean): string?
	return if final and Policy.enabled(mode) then retry[mode] else nil
end
function Policy.normalized(mode: string): boolean
	return mode == "RANKED_TIMETRIAL" or mode == "GRAND_PRIX"
end
function Policy.officialRecords(mode: string): boolean
	return mode == "RANKED_TIMETRIAL"
end
function Policy.podium(mode: string): boolean
	return podium[mode] == true
end
function Policy.grantsRewards(mode: string): boolean
	return Policy.podium(mode) or Policy.officialRecords(mode)
end
function Policy.level(mode: string, round: number): number
	return if mode == "GRAND_PRIX" then gp.level else math.clamp(round, 1, 8)
end
function Policy.minimum(mode: string): number
	return if mode == "GRAND_PRIX" then gp.minStart else profile.session.minPlayersToStart
end
function Policy.needsBots(mode: string, humans: number): boolean
	return mode == "CASUAL_HEAT"
		or mode == "KNOCKOUT_TOURNAMENT"
		or (mode == "FRIENDLY_SERIES" and humans == 1)
end
return table.freeze(Policy)
