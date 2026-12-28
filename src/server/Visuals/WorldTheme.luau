--!strict
-- Server-selected art only. No player inventory, event physics or rewards here.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local themes = require(ReplicatedStorage.Shared.Profiles.ActiveProfile).worldThemes
local palette = assert(themes.presets[themes.active], "Unknown world theme")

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
	if
		not model
		or not model:IsA("Model")
		or not model.Archivable
		or not model:FindFirstChildWhichIsA("BasePart", true)
	then
		return nil
	end
	for _, child in model:GetDescendants() do
		if
			child:IsA("LuaSourceContainer")
			or child:IsA("SpawnLocation")
			or child:IsA("ProximityPrompt")
			or child:IsA("ClickDetector")
		then
			return nil
		end
	end
	return model
end

return WorldTheme
