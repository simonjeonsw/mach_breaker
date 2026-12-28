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
