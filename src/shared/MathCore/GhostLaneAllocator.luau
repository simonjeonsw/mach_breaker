--!strict
-- Pure Non-Colliding Ranked Ghost Lane Allocator (Zero Roblox Instance dependencies)
-- Dynamically assigns Personal Best (PB) and Server #1 ghosts to unoccupied lanes (searching downward
-- from maxLanes so Lanes 1..N human party racers never visually overlap with holographic ghosts),
-- with deterministic fallback when all lanes are occupied.

-- selene: allow(incorrect_standard_library_use)
local GameTypes = require("../Types/GameTypes")

local GhostLaneAllocator = {}

function GhostLaneAllocator.PickNonCollidingLanes(
	localLaneIndex: number,
	occupiedLanes: { number }?,
	maxLanes: number?
): (number, number)
	local totalLanes = math.max(2, math.floor(maxLanes or GameTypes.MAX_LANES))
	local clampedLocal = math.clamp(math.floor(localLaneIndex), 1, totalLanes)

	local occupiedSet: { [number]: boolean } = {
		[clampedLocal] = true,
	}
	if occupiedLanes then
		for _, lane in ipairs(occupiedLanes) do
			if type(lane) == "number" and lane == lane then
				local idx = math.floor(lane)
				if idx >= 1 and idx <= totalLanes then
					occupiedSet[idx] = true
				end
			end
		end
	end

	local freeLanes: { number } = {}
	for laneIdx = totalLanes, 1, -1 do
		if not occupiedSet[laneIdx] then
			table.insert(freeLanes, laneIdx)
		end
	end

	if #freeLanes >= 2 then
		return freeLanes[1], freeLanes[2]
	elseif #freeLanes == 1 then
		return freeLanes[1], freeLanes[1]
	end

	-- Full 8-player Ranked heat fallback: pick deterministic lanes distinct from localLaneIndex
	local fallbackPb = (clampedLocal % totalLanes) + 1
	local fallbackServer = ((clampedLocal + 1) % totalLanes) + 1
	if fallbackServer == clampedLocal then
		fallbackServer = fallbackPb
	end
	return fallbackPb, fallbackServer
end

return GhostLaneAllocator
