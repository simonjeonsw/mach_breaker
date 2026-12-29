--!strict
-- Server-selected art only. No player inventory, event physics or rewards here.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local themes = require(ReplicatedStorage.Shared.Profiles.ActiveProfile).worldThemes
local palette = assert(themes.presets[themes.active], "Unknown world theme")

local limits: { [string]: number } = { arena_range_backdrop = 160, arena_hurdles_backdrop = 160 }
for _, slot in themes.lobbySlots do
	limits[slot.key] = slot.maxParts
end

local WorldTheme = {
	Id = themes.active,
	Deck = Color3.fromHex(palette.deck),
	Trim = Color3.fromHex(palette.trim),
	Track = Color3.fromHex(palette.track),
}

-- Character skins always come from their own loadout. Theme art is decorative.
function WorldTheme.FindProp(key: string): Model?
	if
		not (
			string.match(key, "^prop_")
			or string.match(key, "^arena_")
			or string.match(key, "^building_")
			or string.match(key, "^decor_")
		)
	then
		return nil
	end
	local root = ServerStorage:FindFirstChild("SeasonAssets")
	local folder = root and root:FindFirstChild(WorldTheme.Id)
	local model = folder and folder:FindFirstChild(key)
	if not model or not model:IsA("Model") or not model.Archivable then
		return nil
	end
	local parts = 0
	local visible = false
	local limit = limits[key] or 256
	for _, child in model:GetDescendants() do
		if
			not child.Archivable
			or child:IsA("LuaSourceContainer")
			or child:IsA("SpawnLocation")
			or child:IsA("ProximityPrompt")
			or child:IsA("ClickDetector")
		then
			return nil
		end
		if child:IsA("BasePart") then
			parts += 1
			if parts > limit then
				return nil
			end
			visible = visible or child.Transparency < 1
		end
	end
	return if visible then model else nil
end

return WorldTheme
