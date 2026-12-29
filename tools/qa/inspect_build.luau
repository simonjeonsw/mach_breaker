--!strict
-- Deserialize the actual Rojo artifact. Compile scripts without executing Roblox code.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local profile = require("../../src/shared/Profiles/ActiveProfile")
local start = os.clock()
local bytes = fs.readFile("dist/build.rbxl")
local place = roblox.deserializePlace(bytes)
local loadMs = math.round(1000 * (os.clock() - start))
local themes = profile.worldThemes
local limits: { [string]: number } = { arena_range_backdrop = 160, arena_hurdles_backdrop = 160 }
for _, slot in themes.lobbySlots do
	limits[slot.key] = slot.maxParts
end
local checked = 0
local season = place.ServerStorage.SeasonAssets
for _, folder in season:GetChildren() do
	assert(
		folder:IsA("Folder") and themes.presets[folder.Name],
		"Unknown season folder: " .. folder.Name
	)
	local keys = {}
	for _, model in folder:GetChildren() do
		local key = model.Name
		assert(
			not keys[key] and model:IsA("Model") and model.Archivable,
			"Invalid seasonal model: " .. key
		)
		keys[key] = true
		assert(
			limits[key]
				or require("../../src/shared/AssetRegistry").Models[key]
					and (key:match("^prop_") or key:match("^arena_")),
			"Unknown seasonal key: " .. key
		)
		local parts = 0
		local visible = false
		for _, child in model:GetDescendants() do
			assert(child.Archivable, "Non-clonable descendant in " .. key)
			assert(
				not (
						child:IsA("LuaSourceContainer")
						or child:IsA("SpawnLocation")
						or child:IsA("ProximityPrompt")
						or child:IsA("ClickDetector")
					),
				"Interactive content in " .. key
			)
			if child:IsA("BasePart") then
				parts += 1
				visible = visible or child.Transparency < 1
			end
		end
		assert(
			visible and parts <= (limits[key] or 256),
			"Empty or over-budget season model: " .. key
		)
		checked += 1
	end
end
print(string.format("THEME %s, %d optional models inspected", themes.active, checked))
local count = 0
for _, object in place:GetDescendants() do
	if object:IsA("LuaSourceContainer") then
		assert(object.Name ~= "GameQA", "Unexpected temporary fixture")
		local ok, reason = pcall(luau.compile, object.Source)
		assert(ok, object:GetFullName() .. " " .. tostring(reason))
		count += 1
	end
end
local server = place.ServerScriptService.Server
local client = place.StarterPlayer.StarterPlayerScripts.Client
local shared = place.ReplicatedStorage.Shared
assert(
	server.Bootstrap:IsA("Script") and not server.Bootstrap.Disabled,
	"Missing or disabled server entry"
)
assert(
	client.Bootstrap:IsA("LocalScript") and not client.Bootstrap.Disabled,
	"Missing or disabled client entry"
)
assert(
	shared.Events.EventCatalog:IsA("ModuleScript")
		and shared.MathCore.EventPlaylist:IsA("ModuleScript"),
	"Missing shared playlist code"
)
local factories = server.Events.EventFactories.Source
local loaded = 0
for _, ev in profile.stagesOrEvents do
	if ev.enabledInVerticalSlice then
		local name = ev.pack.module
		assert(server.Events[name]:IsA("ModuleScript"), "Missing " .. name)
		assert(
			factories:find(
				'factories["' .. ev.id .. '"] = require(script.Parent.' .. name .. ")",
				1,
				true
			),
			"Unregistered " .. ev.id
		)
		loaded += 1
	end
end
assert(count > 0 and loaded > 0, "Empty build")
print(
	string.format(
		"BUILD %d bytes, %d scripts compiled, %d registered packs, Lune deserialize %d ms",
		#bytes,
		count,
		loaded,
		loadMs
	)
)
