--!strict
-- Parameterized Studio Edit-Mode Instant Visual Preview Baker (`lune run tools/bake_studio_preview`)
-- Injects static preview geometry tagged `StudioEditPreviewOnly = true` into dist/build.rbxl so
-- opening the dev place in Roblox Studio Edit Mode immediately displays HeliosLobbyHub, Turbo Sprint
-- Track, and DP_Showcase (zero blank blue sky). Stripped automatically on Play boot so Play mode has
-- zero duplicate parts; production release builds (`dist/release.rbxl`) never invoke this baker.

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

-- selene: allow(incorrect_standard_library_use)
local ActiveProfile = require("../src/shared/Profiles/ActiveProfile")
-- selene: allow(incorrect_standard_library_use)
local AssetRegistry = require("../src/shared/AssetRegistry")
-- selene: allow(incorrect_standard_library_use)
local DpShowcaseLayout = require("../src/shared/MathCore/DpShowcaseLayout")

local PLACE_PATH = if #process.args >= 1 then process.args[1] else "dist/build.rbxl"
assert(fs.isFile(PLACE_PATH), "[bake_studio_preview] Target .rbxl not found: " .. PLACE_PATH)

local Instance = roblox.Instance
local Vector3 = roblox.Vector3
local CFrame = roblox.CFrame
local Color3 = roblox.Color3
local palette = ActiveProfile.worldThemes.presets[ActiveProfile.worldThemes.active]
local Enum = roblox.Enum

local function makePreviewPart(
	name: string,
	size: any,
	cframe: any,
	color: any,
	material: any,
	parent: any,
	canCollide: boolean,
	transparency: number?
): any
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = canCollide
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material
	p.Transparency = transparency or 0
	p.Parent = parent
	return p
end

local function countParts(root: any): number
	local n = 0
	for _, desc in ipairs(root:GetDescendants()) do
		if desc.ClassName == "Part" then
			n += 1
		end
	end
	return n
end

local function bakeHeliosLobbyPreview(ws: any): any
	local folder = Instance.new("Folder")
	folder.Name = "StudioPreview_HeliosLobby"
	folder:SetAttribute("StudioEditPreviewOnly", true)
	folder.Parent = ws

	local hubZ = ActiveProfile.arenaLayout.lobbyHubCenterZ
	local plazaX = 140.0
	local plazaZ = 140.0
	local halfX = plazaX * 0.5
	local halfZ = plazaZ * 0.5

	-- Orbital Plaza Deck + Center Ring Trim + Spawn Pad
	makePreviewPart(
		"OrbitalPlazaDeck",
		Vector3.new(plazaX, 4, plazaZ),
		CFrame.new(0, -2, hubZ),
		Color3.fromHex(palette.deck),
		Enum.Material.SmoothPlastic,
		folder,
		true
	)
	makePreviewPart(
		"PlazaCenterTrim",
		Vector3.new(44, 0.12, 44),
		CFrame.new(0, 0.06, hubZ),
		Color3.fromHex(palette.trim),
		Enum.Material.Neon,
		folder,
		false,
		0.45
	)
	makePreviewPart(
		"HeliosSpawnPad",
		Vector3.new(12, 1, 12),
		CFrame.new(0, 0.5, hubZ),
		Color3.fromRGB(0, 145, 255),
		Enum.Material.SmoothPlastic,
		folder,
		true
	)

	-- 4 Perimeter Guardrails + Cyan Neon Tops
	local railH = 5.0
	local rails = {
		{
			name = "NorthRail",
			size = Vector3.new(plazaX, railH, 1.5),
			cf = CFrame.new(0, railH * 0.5, hubZ + halfZ),
		},
		{
			name = "SouthRail",
			size = Vector3.new(plazaX, railH, 1.5),
			cf = CFrame.new(0, railH * 0.5, hubZ - halfZ),
		},
		{
			name = "WestRail",
			size = Vector3.new(1.5, railH, plazaZ),
			cf = CFrame.new(-halfX, railH * 0.5, hubZ),
		},
		{
			name = "EastRail",
			size = Vector3.new(1.5, railH, plazaZ),
			cf = CFrame.new(halfX, railH * 0.5, hubZ),
		},
	}
	for _, r in ipairs(rails) do
		makePreviewPart(
			r.name,
			r.size,
			r.cf,
			Color3.fromRGB(48, 60, 84),
			Enum.Material.Metal,
			folder,
			true,
			0.35
		)
		makePreviewPart(
			r.name .. "_NeonTop",
			Vector3.new(r.size.X, 0.4, r.size.Z),
			r.cf * CFrame.new(0, railH * 0.5 + 0.2, 0),
			Color3.fromRGB(0, 212, 255),
			Enum.Material.Neon,
			folder,
			false
		)
	end

	-- 3 DOORS-Style Hyperloop Launch Pods + North Terminal Canopy along Z = -168 (synced with EnvironmentService)
	local podZ = hubZ + 52.0
	local podW = 18.0
	local podH = 13.0
	local podD = 15.0
	local halfW = podW * 0.5
	local halfD = podD * 0.5

	makePreviewPart(
		"NorthTerminalCanopyRoof",
		Vector3.new(114, 1.8, 22),
		CFrame.new(0, 16.5, podZ),
		Color3.fromRGB(228, 236, 246),
		Enum.Material.SmoothPlastic,
		folder,
		false
	)
	makePreviewPart(
		"NorthTerminalCanopyUnderside",
		Vector3.new(112, 0.5, 20),
		CFrame.new(0, 15.4, podZ),
		Color3.fromRGB(26, 36, 52),
		Enum.Material.Metal,
		folder,
		false
	)
	local pods = {
		{ name = "Pod_CASUAL_HEAT", x = -34.0, color = Color3.fromRGB(0, 102, 255) },
		{ name = "Pod_KNOCKOUT_TOURNAMENT", x = 0.0, color = Color3.fromRGB(255, 208, 0) },
		{ name = "Pod_RANKED_TIMETRIAL", x = 34.0, color = Color3.fromRGB(255, 46, 76) },
	}
	for _, g in ipairs(pods) do
		makePreviewPart(
			g.name .. "_Floor",
			Vector3.new(podW - 0.6, 0.4, podD - 0.6),
			CFrame.new(g.x, 0.2, podZ),
			Color3.fromRGB(26, 36, 54),
			Enum.Material.SmoothPlastic,
			folder,
			true
		)
		makePreviewPart(
			g.name .. "_FloorGlow",
			Vector3.new(podW - 2.6, 0.12, podD - 2.6),
			CFrame.new(g.x, 0.42, podZ),
			g.color,
			Enum.Material.Neon,
			folder,
			false,
			0.42
		)
		makePreviewPart(
			g.name .. "_LeftGlass",
			Vector3.new(0.45, podH - 1.6, podD - 1.4),
			CFrame.new(g.x - halfW + 0.35, podH * 0.5, podZ),
			Color3.fromRGB(170, 212, 245),
			Enum.Material.Glass,
			folder,
			true,
			0.65
		)
		makePreviewPart(
			g.name .. "_RightGlass",
			Vector3.new(0.45, podH - 1.6, podD - 1.4),
			CFrame.new(g.x + halfW - 0.35, podH * 0.5, podZ),
			Color3.fromRGB(170, 212, 245),
			Enum.Material.Glass,
			folder,
			true,
			0.65
		)
		makePreviewPart(
			g.name .. "_BackGlass",
			Vector3.new(podW - 1.4, podH - 1.6, 0.45),
			CFrame.new(g.x, podH * 0.5, podZ + halfD - 0.35),
			Color3.fromRGB(170, 212, 245),
			Enum.Material.Glass,
			folder,
			true,
			0.65
		)
		makePreviewPart(
			g.name .. "_RoofCap",
			Vector3.new(podW + 0.4, 1.1, podD + 0.4),
			CFrame.new(g.x, podH + 0.25, podZ),
			Color3.fromRGB(232, 238, 248),
			Enum.Material.SmoothPlastic,
			folder,
			true
		)
		makePreviewPart(
			g.name .. "_HeaderBar",
			Vector3.new(podW, 1.5, 1.4),
			CFrame.new(g.x, podH - 0.4, podZ - halfD + 0.5),
			g.color,
			Enum.Material.Neon,
			folder,
			false,
			0.22
		)
	end

	-- Warmup Speed Pad (West X=-46) & Shop Booth + Totems (East X=+46)
	makePreviewPart(
		"LobbyWarmupPad",
		Vector3.new(14, 0.5, 36),
		CFrame.new(-46, 0.25, hubZ),
		Color3.fromRGB(0, 230, 118),
		Enum.Material.Neon,
		folder,
		false,
		0.3
	)
	makePreviewPart(
		"ShopShowcaseBooth",
		Vector3.new(16, 2.0, 24),
		CFrame.new(46, 1.0, hubZ),
		Color3.fromRGB(28, 38, 58),
		Enum.Material.SmoothPlastic,
		folder,
		true
	)
	local totems = {
		{ name = "Totem_Vanguard", zOff = -7, color = Color3.fromRGB(0, 102, 255), h = 6.2 },
		{ name = "Totem_Zephyr", zOff = 0, color = Color3.fromRGB(0, 212, 255), h = 5.85 },
		{ name = "Totem_Colossus", zOff = 7, color = Color3.fromRGB(255, 46, 76), h = 6.8 },
	}
	for _, t in ipairs(totems) do
		makePreviewPart(
			t.name,
			Vector3.new(2.6, t.h, 2.0),
			CFrame.new(46, 2.0 + t.h * 0.5, hubZ + t.zOff),
			t.color,
			Enum.Material.Neon,
			folder,
			false,
			0.15
		)
	end

	-- Champion Podium & Jumbotron Backdrop (South Edge Z=-266)
	local podiumZ = hubZ - 46.0
	makePreviewPart(
		"ChampionPodium_1st",
		Vector3.new(10, 4.5, 10),
		CFrame.new(0, 2.25, podiumZ + 8),
		Color3.fromRGB(255, 208, 0),
		Enum.Material.SmoothPlastic,
		folder,
		true
	)
	makePreviewPart(
		"ChampionPodium_2nd",
		Vector3.new(9, 3.0, 9),
		CFrame.new(-10.5, 1.5, podiumZ + 8),
		Color3.fromRGB(203, 213, 225),
		Enum.Material.SmoothPlastic,
		folder,
		true
	)
	makePreviewPart(
		"ChampionPodium_3rd",
		Vector3.new(9, 2.0, 9),
		CFrame.new(10.5, 1.0, podiumZ + 8),
		Color3.fromRGB(205, 127, 50),
		Enum.Material.SmoothPlastic,
		folder,
		true
	)
	makePreviewPart(
		"ServerRecordJumbotron",
		Vector3.new(48, 22, 2.4),
		CFrame.new(0, 17, podiumZ - 4),
		Color3.fromRGB(16, 22, 34),
		Enum.Material.SmoothPlastic,
		folder,
		true
	)

	-- Shared Apex Training Corner Preview (South-West Corner, synced 1:1 with EnvironmentService)
	local vt = ActiveProfile.visualsAndTraining
	local tcX = vt.trainingCornerOriginX
	local tcZ = vt.trainingCornerOriginZ
	local tcFolder = Instance.new("Folder")
	tcFolder.Name = "ApexTrainingCorner"
	tcFolder.Parent = folder

	makePreviewPart(
		"TrainingCornerDeck",
		Vector3.new(34, 0.3, 22),
		CFrame.new(tcX, 0.15, tcZ),
		Color3.fromRGB(36, 46, 66),
		Enum.Material.SmoothPlastic,
		tcFolder,
		true
	)
	makePreviewPart(
		"TrainingPad_Sprint",
		Vector3.new(8.5, 0.45, 12.0),
		CFrame.new(tcX - 11.0, 0.4, tcZ),
		Color3.fromRGB(0, 145, 255),
		Enum.Material.SmoothPlastic,
		tcFolder,
		false
	)
	makePreviewPart(
		"TrainingPad_Smash",
		Vector3.new(7.5, 0.45, 7.5),
		CFrame.new(tcX, 0.4, tcZ),
		Color3.fromRGB(235, 48, 76),
		Enum.Material.SmoothPlastic,
		tcFolder,
		false
	)
	makePreviewPart(
		"KineticPowerBag",
		Vector3.new(2.8, 6.2, 2.8),
		CFrame.new(tcX, 3.7, tcZ),
		Color3.fromRGB(48, 58, 76),
		Enum.Material.Metal,
		tcFolder,
		true
	)
	makePreviewPart(
		"TrainingPad_Glide",
		Vector3.new(8.0, 0.45, 8.0),
		CFrame.new(tcX + 11.0, 0.4, tcZ),
		Color3.fromRGB(0, 210, 125),
		Enum.Material.SmoothPlastic,
		tcFolder,
		false
	)

	return folder
end

local function bakeSprintTrackPreview(ws: any): any
	local folder = Instance.new("Folder")
	folder.Name = "StudioPreview_SprintTrack"
	folder:SetAttribute("StudioEditPreviewOnly", true)
	folder.Parent = ws

	local trackLen = 357.14
	local overdriveNorm = 0.6953
	for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
		if ev.id == "slice_01_turbo_sprint" then
			trackLen = (ev.parameters.trackLengthStuds :: number?) or trackLen
			overdriveNorm = (ev.parameters.overdriveTriggerNorm :: number?) or overdriveNorm
			break
		end
	end

	local segSpec = AssetRegistry.GetModelSpec("arena_sprint_track_segment")
	local segLen = segSpec.sizeStuds.z
	local segColor = Color3.fromRGB(segSpec.colorRgb[1], segSpec.colorRgb[2], segSpec.colorRgb[3])
	local segCount = math.ceil((trackLen + 128) / segLen)
	local totalDeckLen = segLen * segCount
	local totalDeckCenterZ = (segCount - 1) * segLen * 0.5

	for i = 0, segCount - 1 do
		makePreviewPart(
			string.format("TrackSegment_%02d", i + 1),
			Vector3.new(segSpec.sizeStuds.x, segSpec.sizeStuds.y, segSpec.sizeStuds.z),
			CFrame.new(0, -segSpec.sizeStuds.y * 0.5, i * segLen),
			segColor,
			Enum.Material.SmoothPlastic,
			folder,
			true
		)
	end

	-- 9 White Lane Divider Stripes + Start/Distance/Overdrive Bars
	local laneSpacing = ActiveProfile.arenaLayout.sprintLaneSpacingStuds
	for divIdx = 0, 8 do
		local xDiv = (divIdx - 4) * laneSpacing
		makePreviewPart(
			string.format("LaneStripe_%d", divIdx),
			Vector3.new(0.28, 0.08, trackLen + 36),
			CFrame.new(xDiv, 0.05, trackLen * 0.5 + 8),
			Color3.fromRGB(245, 248, 255),
			Enum.Material.SmoothPlastic,
			folder,
			false
		)
	end

	makePreviewPart(
		"StartLineBar",
		Vector3.new(54, 0.1, 1.0),
		CFrame.new(0, 0.06, 0),
		Color3.fromRGB(255, 255, 255),
		Enum.Material.Neon,
		folder,
		false
	)
	for distM = 10, 90, 10 do
		makePreviewPart(
			string.format("DistanceBar_%dm", distM),
			Vector3.new(54, 0.12, 0.65),
			CFrame.new(0, 0.07, trackLen * (distM / 100)),
			Color3.fromRGB(220, 238, 255),
			Enum.Material.Neon,
			folder,
			false,
			0.2
		)
	end
	makePreviewPart(
		"OverdriveLineMarker",
		Vector3.new(54, 0.2, 1.4),
		CFrame.new(0, 0.12, trackLen * overdriveNorm),
		Color3.fromRGB(255, 208, 0),
		Enum.Material.Neon,
		folder,
		false
	)

	-- Stadium Guardrails
	for _, railX in ipairs({ -27.4, 27.4 }) do
		local tag = if railX < 0 then "Left" else "Right"
		makePreviewPart(
			"StadiumGuardrail_" .. tag,
			Vector3.new(1.2, 2.6, totalDeckLen),
			CFrame.new(railX, 1.3, totalDeckCenterZ),
			Color3.fromRGB(36, 46, 66),
			Enum.Material.Metal,
			folder,
			false
		)
		makePreviewPart(
			"GuardrailNeonTrim_" .. tag,
			Vector3.new(0.35, 0.35, totalDeckLen),
			CFrame.new(railX + (if railX < 0 then 0.55 else -0.55), 2.35, totalDeckCenterZ),
			Color3.fromHex(palette.track),
			Enum.Material.Neon,
			folder,
			false,
			0.25
		)
	end

	-- High-Density Hyperloop Speed Arches every 36 studs across full trackLen
	local archIdx = 1
	local archZ = 24.0
	while archZ <= trackLen - 20.0 do
		local isOd = (archZ >= trackLen * overdriveNorm)
		local accent = if isOd then Color3.fromRGB(255, 208, 0) else Color3.fromHex(palette.track)
		makePreviewPart(
			string.format("HyperloopArch_%02d_L", archIdx),
			Vector3.new(1.8, 19.0, 2.2),
			CFrame.new(-29.2, 9.5, archZ),
			Color3.fromRGB(32, 42, 60),
			Enum.Material.Metal,
			folder,
			false
		)
		makePreviewPart(
			string.format("HyperloopArch_%02d_R", archIdx),
			Vector3.new(1.8, 19.0, 2.2),
			CFrame.new(29.2, 9.5, archZ),
			Color3.fromRGB(32, 42, 60),
			Enum.Material.Metal,
			folder,
			false
		)
		makePreviewPart(
			string.format("HyperloopArch_%02d_Top", archIdx),
			Vector3.new(43.0, 1.8, 2.2),
			CFrame.new(0, 24.8, archZ),
			Color3.fromRGB(36, 48, 68),
			Enum.Material.Metal,
			folder,
			false
		)
		makePreviewPart(
			string.format("HyperloopArch_%02d_NeonRib", archIdx),
			Vector3.new(41.0, 0.55, 0.9),
			CFrame.new(0, 23.6, archZ),
			accent,
			Enum.Material.Neon,
			folder,
			false,
			0.22
		)
		archIdx += 1
		archZ += 36.0
	end

	-- 8 Starting Blocks
	local blockSpec = AssetRegistry.GetModelSpec("prop_starting_block")
	local blockCol =
		Color3.fromRGB(blockSpec.colorRgb[1], blockSpec.colorRgb[2], blockSpec.colorRgb[3])
	for laneIdx = 1, 8 do
		local lx = (laneIdx - 4.5) * laneSpacing
		makePreviewPart(
			string.format("StartingBlock_%d", laneIdx),
			Vector3.new(blockSpec.sizeStuds.x, blockSpec.sizeStuds.y, blockSpec.sizeStuds.z),
			CFrame.new(lx, blockSpec.sizeStuds.y * 0.5, -2.0),
			blockCol,
			Enum.Material.SmoothPlastic,
			folder,
			false
		)
	end

	-- Hollow Solar Gold Finish Gate Arch at Z = 357.14
	makePreviewPart(
		"FinishGatePillar_L",
		Vector3.new(3.2, 26.0, 4.0),
		CFrame.new(-30.5, 13.0, trackLen),
		Color3.fromRGB(255, 208, 0),
		Enum.Material.SmoothPlastic,
		folder,
		false
	)
	makePreviewPart(
		"FinishGatePillar_R",
		Vector3.new(3.2, 26.0, 4.0),
		CFrame.new(30.5, 13.0, trackLen),
		Color3.fromRGB(255, 208, 0),
		Enum.Material.SmoothPlastic,
		folder,
		false
	)
	makePreviewPart(
		"FinishGateArch",
		Vector3.new(64.2, 3.6, 4.2),
		CFrame.new(0, 25.5, trackLen),
		Color3.fromRGB(255, 208, 0),
		Enum.Material.Neon,
		folder,
		false
	)
	makePreviewPart(
		"FinishTapeRibbon",
		Vector3.new(54.0, 0.8, 0.25),
		CFrame.new(0, 4.0, trackLen),
		Color3.fromRGB(255, 208, 0),
		Enum.Material.Neon,
		folder,
		false,
		0.45
	)

	-- Parallel Left Rail + 3-Car Maglev Express
	local maglevX = ActiveProfile.arenaLayout.maglevXOffsetStuds
	local maglevCarSpacing = ActiveProfile.arenaLayout.maglevCarSpacingStuds
	local maglevSpec = AssetRegistry.GetModelSpec("prop_maglev_express_head")
	makePreviewPart(
		"MaglevRailDeck",
		Vector3.new(15, 1.6, totalDeckLen),
		CFrame.new(maglevX, -0.8, totalDeckCenterZ),
		Color3.fromRGB(58, 68, 86),
		Enum.Material.Metal,
		folder,
		false
	)
	makePreviewPart(
		"MaglevCobaltGuideStrip",
		Vector3.new(1.6, 0.3, totalDeckLen),
		CFrame.new(maglevX, 0.15, totalDeckCenterZ),
		Color3.fromRGB(0, 212, 255),
		Enum.Material.Neon,
		folder,
		false
	)
	makePreviewPart(
		"MaglevExpressHead",
		Vector3.new(maglevSpec.sizeStuds.x, maglevSpec.sizeStuds.y, maglevSpec.sizeStuds.z),
		CFrame.new(maglevX, maglevSpec.sizeStuds.y * 0.5, 0),
		Color3.fromRGB(238, 244, 252),
		Enum.Material.SmoothPlastic,
		folder,
		false
	)
	for carIdx = 1, 2 do
		makePreviewPart(
			string.format("MaglevExpressCar_%d", carIdx),
			Vector3.new(maglevSpec.sizeStuds.x, maglevSpec.sizeStuds.y - 0.6, 62.0),
			CFrame.new(maglevX, (maglevSpec.sizeStuds.y - 0.6) * 0.5, -carIdx * maglevCarSpacing),
			Color3.fromRGB(224, 232, 245),
			Enum.Material.SmoothPlastic,
			folder,
			false
		)
	end

	return folder
end

local function bakeDpShowcasePreview(ws: any): any
	local folder = Instance.new("Folder")
	folder.Name = "StudioPreview_DP_Showcase"
	folder:SetAttribute("StudioEditPreviewOnly", true)
	folder.Parent = ws

	local layout = DpShowcaseLayout.ComputeLayout(AssetRegistry.Models)
	local deck = layout.deck
	local colorDeck = Color3.fromRGB(16, 22, 34)
	local colorCyan = Color3.fromRGB(0, 212, 255)
	local colorPlinth = Color3.fromRGB(28, 38, 56)
	local colorGreen = Color3.fromRGB(0, 230, 118)

	makePreviewPart(
		"OrbitalShowcaseDeck",
		Vector3.new(deck.sizeX, 4.0, deck.sizeZ),
		CFrame.new(deck.centerX, -2.0, deck.centerZ),
		colorDeck,
		Enum.Material.SmoothPlastic,
		folder,
		true
	)
	makePreviewPart(
		"ShowcaseWalkwayStrip",
		Vector3.new(deck.sizeX - 16, 0.14, 6.0),
		CFrame.new(deck.centerX, 0.07, deck.walkwayZ),
		colorCyan,
		Enum.Material.Neon,
		folder,
		false,
		0.4
	)

	local railH = 4.0
	local rails = {
		{
			name = "ShowcaseRail_North",
			size = Vector3.new(deck.sizeX, railH, 1.4),
			cf = CFrame.new(deck.centerX, railH * 0.5, deck.maxZ),
		},
		{
			name = "ShowcaseRail_South",
			size = Vector3.new(deck.sizeX, railH, 1.4),
			cf = CFrame.new(deck.centerX, railH * 0.5, deck.minZ),
		},
		{
			name = "ShowcaseRail_West",
			size = Vector3.new(1.4, railH, deck.sizeZ),
			cf = CFrame.new(deck.minX, railH * 0.5, deck.centerZ),
		},
		{
			name = "ShowcaseRail_East",
			size = Vector3.new(1.4, railH, deck.sizeZ),
			cf = CFrame.new(deck.maxX, railH * 0.5, deck.centerZ),
		},
	}
	for _, r in ipairs(rails) do
		makePreviewPart(
			r.name,
			r.size,
			r.cf,
			Color3.fromRGB(36, 48, 70),
			Enum.Material.Metal,
			folder,
			true,
			0.35
		)
		makePreviewPart(
			r.name .. "_NeonTrim",
			Vector3.new(r.size.X, 0.35, r.size.Z),
			r.cf * CFrame.new(0, railH * 0.5 + 0.18, 0),
			colorCyan,
			Enum.Material.Neon,
			folder,
			false
		)
	end

	for _, p in ipairs(layout.pedestals) do
		local assetColor = Color3.fromRGB(p.colorRgb[1], p.colorRgb[2], p.colorRgb[3])
		local ped = Instance.new("Model")
		ped.Name = "Pedestal_" .. p.logicalKey
		ped.Parent = folder

		makePreviewPart(
			"Plinth",
			Vector3.new(p.pedestalWidth, p.pedestalHeight, p.pedestalDepth),
			CFrame.new(p.centerX, p.pedestalHeight * 0.5, p.centerZ),
			colorPlinth,
			Enum.Material.SmoothPlastic,
			ped,
			true
		)
		makePreviewPart(
			"AccentTrim",
			Vector3.new(p.pedestalWidth + 0.3, 0.25, p.pedestalDepth + 0.3),
			CFrame.new(p.centerX, p.pedestalHeight - 0.12, p.centerZ),
			assetColor,
			Enum.Material.Neon,
			ped,
			false
		)

		local assetCenterY = p.pedestalHeight + p.assetSizeY * 0.5
		makePreviewPart(
			"ShowcaseAsset_" .. p.logicalKey,
			Vector3.new(p.assetSizeX, p.assetSizeY, p.assetSizeZ),
			CFrame.new(p.centerX, assetCenterY, p.centerZ),
			assetColor,
			Enum.Material.SmoothPlastic,
			ped,
			false
		)
		makePreviewPart(
			"BoundingBoxShell",
			Vector3.new(p.assetSizeX + 0.15, p.assetSizeY + 0.15, p.assetSizeZ + 0.15),
			CFrame.new(p.centerX, assetCenterY, p.centerZ),
			colorCyan,
			Enum.Material.ForceField,
			ped,
			false,
			0.92
		)

		local arrowZ = p.centerZ - p.pedestalDepth * 0.5 - 1.6
		makePreviewPart(
			"ForwardArrow_Shaft",
			Vector3.new(0.45, 0.16, 2.4),
			CFrame.new(p.centerX, 0.08, arrowZ),
			colorGreen,
			Enum.Material.Neon,
			ped,
			false
		)
		makePreviewPart(
			"ForwardArrow_HeadL",
			Vector3.new(0.45, 0.16, 1.3),
			CFrame.new(p.centerX - 0.42, 0.08, arrowZ - 1.1) * CFrame.Angles(0, math.rad(38), 0),
			colorGreen,
			Enum.Material.Neon,
			ped,
			false
		)
		makePreviewPart(
			"ForwardArrow_HeadR",
			Vector3.new(0.45, 0.16, 1.3),
			CFrame.new(p.centerX + 0.42, 0.08, arrowZ - 1.1) * CFrame.Angles(0, math.rad(-38), 0),
			colorGreen,
			Enum.Material.Neon,
			ped,
			false
		)
	end

	return folder
end

local game = roblox.deserializePlace(fs.readFile(PLACE_PATH))
local ws = game:GetService("Workspace")
local lighting = game:GetService("Lighting")

-- Remove any prior StudioPreview_* folders before baking fresh static preview
for _, child in ipairs(ws:GetChildren()) do
	if
		string.sub(child.Name, 1, 14) == "StudioPreview_"
		or child:GetAttribute("StudioEditPreviewOnly") == true
	then
		child:Destroy()
	end
end

local lobbyFolder = bakeHeliosLobbyPreview(ws)
local trackFolder = bakeSprintTrackPreview(ws)
local dpFolder = bakeDpShowcasePreview(ws)

-- Configure Studio Edit-mode eye-comfort daytime Lighting (synced 1:1 with ActiveProfile.visualsAndTraining)
lighting.ClockTime = ActiveProfile.visualsAndTraining.lightingClockTime
lighting.Brightness = ActiveProfile.visualsAndTraining.lightingBrightness
lighting.Ambient = Color3.fromRGB(115, 132, 160)
lighting.OutdoorAmbient = Color3.fromRGB(145, 165, 195)
lighting.GlobalShadows = true

local cam = ws:FindFirstChildOfClass("Camera")
if not cam then
	cam = Instance.new("Camera")
	cam.Name = "Camera"
	cam.Parent = ws
end
local camCf = CFrame.lookAt(Vector3.new(115, 78, -325), Vector3.new(90, 6, -215))
cam.CFrame = camCf
cam.Focus = CFrame.new(90, 6, -215)
ws.CurrentCamera = cam

fs.writeFile(PLACE_PATH, roblox.serializePlace(game))

print(
	string.format(
		"[OK] Baked Studio Edit previews into %s | StudioPreview_HeliosLobby=%d parts | StudioPreview_SprintTrack=%d parts | StudioPreview_DP_Showcase=%d parts",
		PLACE_PATH,
		countParts(lobbyFolder),
		countParts(trackFolder),
		countParts(dpFolder)
	)
)
