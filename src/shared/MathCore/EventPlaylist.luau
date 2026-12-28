--!strict
-- Empty pool means all playable packs. Explicit pools never silently opt in other packs.
export type Spec = {
	selection: string,
	eventCount: number,
	pool: { string },
	exclude: { string },
	avoidRecent: boolean,
}
local Playlist = {}
function Playlist.Candidates(spec: Spec, enabled: { string }): { string }
	assert(spec.selection == "FIXED" or spec.selection == "RANDOM", "Unknown selection")
	assert(
		spec.eventCount >= 1 and spec.eventCount % 1 == 0 and spec.eventCount <= 255,
		"Invalid event count"
	)
	local seen: { [string]: boolean } = {}
	local available = {}
	for _, id in enabled do
		available[id] = true
	end
	for _, id in spec.exclude do
		available[id] = nil
	end
	local candidates: { string } = {}
	local source: { string } = if #spec.pool == 0 then enabled else spec.pool
	for _, id in ipairs(source) do
		if available[id] and not seen[id] then
			seen[id] = true
			table.insert(candidates, id)
		end
	end
	return candidates
end

function Playlist.Build(
	spec: Spec,
	enabled: { string },
	previous: { string },
	draw: (number) -> number
): { string }
	local pool = Playlist.Candidates(spec, enabled)
	assert(#pool > 0, "Playlist contains no playable events")
	local count = math.min(spec.eventCount, #pool)
	if spec.selection == "RANDOM" then
		-- Fisher-Yates, then stable partition so recent events fill only unavoidable slots.
		for i = #pool, 2, -1 do
			local j = draw(i)
			assert(j >= 1 and j <= i and j % 1 == 0, "Invalid random index")
			pool[i], pool[j] = pool[j], pool[i]
		end
		if spec.avoidRecent and #previous > 0 then
			local fresh: { string } = {}
			local recent: { string } = {}
			for _, id in pool do
				table.insert(if table.find(previous, id) then recent else fresh, id)
			end
			for _, id in recent do
				table.insert(fresh, id)
			end
			pool = fresh
			if count > 1 and pool[1] == previous[1] then
				pool[1], pool[2] = pool[2], pool[1]
			end
		end
	end
	while #pool > count do
		table.remove(pool)
	end
	return pool
end
return Playlist
