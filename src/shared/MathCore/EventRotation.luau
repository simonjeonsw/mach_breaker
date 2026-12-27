--!strict
-- Build the tournament playlist once. Repeated slots are intentional.
local EventRotation = {}

function EventRotation.Build(configured: { string }, enabled: { string }): { string }
	assert(#enabled > 0, "No playable event modules")
	local slots: { string } = {}
	for _, id in configured do
		if table.find(enabled, id) then
			table.insert(slots, id)
		end
	end
	if #slots == 0 then
		return table.clone(enabled)
	end
	return slots
end

function EventRotation.ForRound(slots: { string }, roundIndex: number): string
	assert(#slots > 0 and roundIndex >= 1 and roundIndex % 1 == 0, "Invalid tournament round")
	return slots[(roundIndex - 1) % #slots + 1]
end

return EventRotation
