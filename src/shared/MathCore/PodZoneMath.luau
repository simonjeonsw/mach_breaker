--!strict
-- Pure AABB Spatial Occupancy Math for DOORS-Style Hyperloop Launch Pods
-- Deterministic and headless-Lune testable (zero Roblox runtime dependencies).

export type PodModeId = "CASUAL_HEAT" | "RANKED_TIMETRIAL" | "KNOCKOUT_TOURNAMENT"

export type PodZoneSpec = {
	modeId: PodModeId,
	centerX: number,
	centerY: number,
	centerZ: number,
	halfSizeX: number,
	halfSizeY: number,
	halfSizeZ: number,
}

local PodZoneMath = {}

function PodZoneMath.FindOccupyingMode(
	posX: number,
	posY: number,
	posZ: number,
	zones: { PodZoneSpec }
): PodModeId?
	for _, z in ipairs(zones) do
		if
			math.abs(posX - z.centerX) <= z.halfSizeX
			and math.abs(posZ - z.centerZ) <= z.halfSizeZ
			and posY >= (z.centerY - 2.0)
			and posY <= (z.centerY + z.halfSizeY)
		then
			return z.modeId
		end
	end
	return nil
end

return PodZoneMath
