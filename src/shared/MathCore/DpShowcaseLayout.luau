--!strict
-- Pure Parameterized DP Showcase Exhibition Layout Calculator (Zero Roblox Instance dependencies)
-- Shared single source of truth for runtime DpShowcaseService, Edit-mode bake_studio_preview,
-- and headless Lune verification (Test_24). Guarantees non-overlapping pedestals isolated from HeliosLobbyHub.

-- selene: allow(incorrect_standard_library_use)
local AssetRegistry = require("../AssetRegistry")

export type PedestalPlacement = {
	logicalKey: string,
	rowIndex: number, -- 1 = Characters, 2 = Track/Maglev/Stadium Props
	centerX: number,
	centerZ: number,
	pedestalWidth: number,
	pedestalDepth: number,
	pedestalHeight: number,
	assetSizeX: number,
	assetSizeY: number,
	assetSizeZ: number,
	colorRgb: { number },
	mode: "greybox" | "production",
}

export type ShowcaseDeckBounds = {
	minX: number,
	maxX: number,
	minZ: number,
	maxZ: number,
	centerX: number,
	centerZ: number,
	sizeX: number,
	sizeZ: number,
	walkwayX: number,
	walkwayZ: number,
}

export type ShowcaseLayoutResult = {
	pedestals: { PedestalPlacement },
	deck: ShowcaseDeckBounds,
}

local DpShowcaseLayout = {
	ORIGIN_X = 220.0,
	ORIGIN_Y = 0.0,
	ORIGIN_Z = -220.0,
	WALKWAY_Z = -258.0,
	ROW1_Z = -244.0,
	ROW2_Z = -188.0,
	PEDESTAL_HEIGHT = 1.5,
	ROW1_GAP_STUDS = 8.0,
	ROW2_GAP_STUDS = 10.0,
	PEDESTAL_PADDING_STUDS = 3.0,
	MIN_PEDESTAL_FOOTPRINT = 6.0,
	DECK_MARGIN_STUDS = 14.0,
	MIN_SAFE_DECK_X = 96.0, -- Guarantees >= 26 studs clear sky gap from HeliosLobbyHub (X=-70..+70)
	STUD_TO_METER = 0.28,
}

local PREFERRED_ROW1_ORDER = {
	"char_vanguard_r15",
	"char_zephyr_r15",
	"char_colossus_r15",
}

local PREFERRED_ROW2_ORDER = {
	"prop_starting_block",
	"prop_overdrive_sonic_cone_vfx",
	"prop_maglev_express_head",
	"arena_sprint_track_segment",
	"prop_finish_gate_arch",
	"prop_stadium_bleacher_kit",
}

local function collectRowKeys(
	models: { [string]: AssetRegistry.ModelSpec }
): ({ string }, { string })
	local seen: { [string]: boolean } = {}
	local row1: { string } = {}
	local row2: { string } = {}

	for _, key in ipairs(PREFERRED_ROW1_ORDER) do
		if models[key] ~= nil then
			table.insert(row1, key)
			seen[key] = true
		end
	end
	for _, key in ipairs(PREFERRED_ROW2_ORDER) do
		if models[key] ~= nil then
			table.insert(row2, key)
			seen[key] = true
		end
	end

	-- Any future models added to AssetRegistry are deterministically appended by alphabetical key
	local extras: { string } = {}
	for key in pairs(models) do
		if not seen[key] then
			table.insert(extras, key)
		end
	end
	table.sort(extras)
	for _, key in ipairs(extras) do
		if string.sub(key, 1, 5) == "char_" then
			table.insert(row1, key)
		else
			table.insert(row2, key)
		end
	end

	return row1, row2
end

function DpShowcaseLayout.FormatDimensionLabel(sizeX: number, sizeY: number, sizeZ: number): string
	local r = DpShowcaseLayout.STUD_TO_METER
	return string.format(
		"%.1f x %.2f x %.1f studs | %.2f x %.2f x %.2f m",
		sizeX,
		sizeY,
		sizeZ,
		sizeX * r,
		sizeY * r,
		sizeZ * r
	)
end

function DpShowcaseLayout.ComputeLayout(
	modelsOverride: { [string]: AssetRegistry.ModelSpec }?
): ShowcaseLayoutResult
	local models = modelsOverride or AssetRegistry.Models
	local row1Keys, row2Keys = collectRowKeys(models)
	local pedestals: { PedestalPlacement } = {}

	local function placeRow(
		keys: { string },
		rowIndex: number,
		rowZ: number,
		gapStuds: number,
		anchorCenterX: number,
		minLeftX: number
	)
		local widths: { number } = {}
		local depths: { number } = {}
		local totalWidth = 0
		for i, key in ipairs(keys) do
			local spec = models[key]
			local pw = math.max(
				spec.sizeStuds.x + DpShowcaseLayout.PEDESTAL_PADDING_STUDS,
				DpShowcaseLayout.MIN_PEDESTAL_FOOTPRINT
			)
			local pd = math.max(
				spec.sizeStuds.z + DpShowcaseLayout.PEDESTAL_PADDING_STUDS,
				DpShowcaseLayout.MIN_PEDESTAL_FOOTPRINT
			)
			widths[i] = pw
			depths[i] = pd
			totalWidth += pw
			if i > 1 then
				totalWidth += gapStuds
			end
		end

		local startLeftX = math.max(minLeftX, anchorCenterX - totalWidth * 0.5)
		local cursorX = startLeftX
		for i, key in ipairs(keys) do
			local spec = models[key]
			local pw = widths[i]
			local pd = depths[i]
			local cx = cursorX + pw * 0.5
			table.insert(pedestals, {
				logicalKey = key,
				rowIndex = rowIndex,
				centerX = cx,
				centerZ = rowZ,
				pedestalWidth = pw,
				pedestalDepth = pd,
				pedestalHeight = DpShowcaseLayout.PEDESTAL_HEIGHT,
				assetSizeX = spec.sizeStuds.x,
				assetSizeY = spec.sizeStuds.y,
				assetSizeZ = spec.sizeStuds.z,
				colorRgb = spec.colorRgb,
				mode = spec.mode,
			})
			cursorX += pw + gapStuds
		end
	end

	local minPedestalLeftX = DpShowcaseLayout.MIN_SAFE_DECK_X + DpShowcaseLayout.DECK_MARGIN_STUDS
	placeRow(
		row1Keys,
		1,
		DpShowcaseLayout.ROW1_Z,
		DpShowcaseLayout.ROW1_GAP_STUDS,
		DpShowcaseLayout.ORIGIN_X,
		minPedestalLeftX
	)
	placeRow(
		row2Keys,
		2,
		DpShowcaseLayout.ROW2_Z,
		DpShowcaseLayout.ROW2_GAP_STUDS,
		DpShowcaseLayout.ORIGIN_X,
		minPedestalLeftX
	)

	local minX = DpShowcaseLayout.ORIGIN_X - 24
	local maxX = DpShowcaseLayout.ORIGIN_X + 24
	local minZ = DpShowcaseLayout.WALKWAY_Z - 12
	local maxZ = DpShowcaseLayout.ROW2_Z + 20

	for _, p in ipairs(pedestals) do
		minX =
			math.min(minX, p.centerX - p.pedestalWidth * 0.5 - DpShowcaseLayout.DECK_MARGIN_STUDS)
		maxX =
			math.max(maxX, p.centerX + p.pedestalWidth * 0.5 + DpShowcaseLayout.DECK_MARGIN_STUDS)
		minZ =
			math.min(minZ, p.centerZ - p.pedestalDepth * 0.5 - DpShowcaseLayout.DECK_MARGIN_STUDS)
		maxZ =
			math.max(maxZ, p.centerZ + p.pedestalDepth * 0.5 + DpShowcaseLayout.DECK_MARGIN_STUDS)
	end

	minX = math.max(minX, DpShowcaseLayout.MIN_SAFE_DECK_X)

	local deck: ShowcaseDeckBounds = {
		minX = minX,
		maxX = maxX,
		minZ = minZ,
		maxZ = maxZ,
		centerX = (minX + maxX) * 0.5,
		centerZ = (minZ + maxZ) * 0.5,
		sizeX = maxX - minX,
		sizeZ = maxZ - minZ,
		walkwayX = DpShowcaseLayout.ORIGIN_X,
		walkwayZ = DpShowcaseLayout.WALKWAY_Z,
	}

	return {
		pedestals = pedestals,
		deck = deck,
	}
end

function DpShowcaseLayout.PedestalsOverlapXZ(a: PedestalPlacement, b: PedestalPlacement): boolean
	local aMinX = a.centerX - a.pedestalWidth * 0.5
	local aMaxX = a.centerX + a.pedestalWidth * 0.5
	local aMinZ = a.centerZ - a.pedestalDepth * 0.5
	local aMaxZ = a.centerZ + a.pedestalDepth * 0.5

	local bMinX = b.centerX - b.pedestalWidth * 0.5
	local bMaxX = b.centerX + b.pedestalWidth * 0.5
	local bMinZ = b.centerZ - b.pedestalDepth * 0.5
	local bMaxZ = b.centerZ + b.pedestalDepth * 0.5

	return aMinX < bMaxX and aMaxX > bMinX and aMinZ < bMaxZ and aMaxZ > bMinZ
end

return DpShowcaseLayout
