--!strict
local Shared = script.Parent.Parent
local profile = require(Shared.Profiles.ActiveProfile)
local Playlist = require(Shared.MathCore.EventPlaylist)
local enabled: { string } = {}
local packs: { [string]: { module: string, label: string, short: string, hint: string } } = {}
for _, ev in profile.stagesOrEvents do
	if ev.enabledInVerticalSlice then
		local pack = assert(ev.pack, "Missing event pack: " .. ev.id)
		packs[ev.id] = pack
		table.insert(enabled, ev.id)
	end
end
local spec = profile.playlists.presets[profile.playlists.active]
local count = math.min(spec.eventCount, #Playlist.Candidates(spec, enabled))
assert(count > 0, "No friendly events")
return table.freeze({
	enabled = table.freeze(enabled),
	packs = table.freeze(packs),
	defaultId = enabled[1],
	friendly = spec,
	friendlyCount = count,
})
