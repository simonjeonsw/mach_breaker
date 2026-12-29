--!strict
-- Persistent Neo-Arcade Orbital Environment & 3D Helios Lobby Hub Builder
-- Owns persistent daytime Lighting / Atmosphere / BloomEffect across Lobby, Ev00, Ev01, Ev02,
-- and builds Workspace.HeliosLobbyHub (Z = -220, spatially isolated from ActiveArena Z = 0..+850)
-- with 3 physical walk-in Queue Gates, Warmup Speed Pad, Shop ProximityPrompt Booth,
-- 3D Champion Podium, Live Server Record Jumbotron (SurfaceGui), and safe Race Viewing Deck.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Catalog = require(ReplicatedStorage.Shared.Events.EventCatalog)
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local applyLobbyDecor = require(script.Parent.Parent.Visuals.LobbyDecor)
local WorldTheme = require(script.Parent.Parent.Visuals.WorldTheme)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local Remotes = require(ReplicatedStorage.Shared.Network.Remotes)
local AssetTemplateResolver = require(script.Parent.Parent.Visuals.AssetTemplateResolver)

export type JumbotronRecord = {
	eventId: string,
	displayName: string,
	holderName: string,
	scoreValue: number,
	scoreUnit: string,
}

export type PodZone = {
	modeId: GameTypes.GameModeId,
	center: Vector3,
	halfSize: Vector3,
}

local HUB_CENTER_Z = ActiveProfile.arenaLayout.lobbyHubCenterZ
local PLAZA_SIZE_X = 140.0
local PLAZA_SIZE_Z = 140.0
local PLAZA_THICKNESS = 4.0

local LOBBY_WALK_SPEED = ActiveProfile.arenaLayout.lobbyWalkSpeed
local LOBBY_JUMP_POWER = 50
local LOBBY_JUMP_HEIGHT = 7.2
local WARMUP_WALK_SPEED = ActiveProfile.arenaLayout.warmupWalkSpeed
local HUB_SAFE_RADIUS_STUDS = 85.0

local POD_WIDTH = 18.0
local POD_HEIGHT = 13.0
local POD_DEPTH = 15.0

local POD_SPECS: {
	{
		modeId: GameTypes.GameModeId,
		name: string,
		xOffset: number,
		color: Color3,
		title: string,
		subtitle: string,
	}
} =
	{
		{
			modeId = "CASUAL_HEAT",
			name = "Pod_CASUAL_HEAT",
			xOffset = -34.0,
			color = Color3.fromRGB(0, 102, 255),
			title = "CASUAL  •  8P",
			subtitle = "WALK IN TO BOARD",
		},
		{
			modeId = "KNOCKOUT_TOURNAMENT",
			name = "Pod_KNOCKOUT_TOURNAMENT",
			xOffset = 0.0,
			color = Color3.fromRGB(255, 208, 0),
			title = "KNOCKOUT CUP",
			subtitle = "WALK IN  •  8 → 4 → 2",
		},
		{
			modeId = "RANKED_TIMETRIAL",
			name = "Pod_RANKED_TIMETRIAL",
			xOffset = 34.0,
			color = Color3.fromRGB(255, 46, 76),
			title = "RANKED GHOST",
			subtitle = "SOLO / PB — 1.00x",
		},
	}

local EnvironmentService = {}
EnvironmentService.__index = EnvironmentService

export type EnvironmentServiceInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_remotes: Remotes.RemoteHandles?,
		_hubFolder: Folder?,
		_gateTouchParts: { [GameTypes.GameModeId]: BasePart },
		_podZones: { PodZone },
		_gateCountLabels: { [GameTypes.GameModeId]: TextLabel },
		_jumbotronLines: { [string]: TextLabel },
		_championLabel: TextLabel?,
		_warmupCooldown: { [number]: number },
		_trainingCooldown: { [number]: number },
		_trainingRewardCooldown: { [number]: number },
		_parkedUserIds: { [number]: number },
		_warmupTokenByUser: { [number]: number },
		_charConnections: { [number]: RBXScriptConnection },
		_onShopBoothTriggered: ((player: Player) -> ())?,
		_onTrainingWarmupReward: ((player: Player, stationName: string) -> number?)?,
		_voidCheckAccumSec: number,
	},
	EnvironmentService
))

local function makePart(
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material,
	parent: Instance,
	canCollide: boolean,
	transparency: number?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = canCollide
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material
	p.Transparency = transparency or 0
	p.Parent = parent
	return p
end

function EnvironmentService.new(): EnvironmentServiceInstance
	return setmetatable({
		_janitor = Janitor.new(),
		_remotes = nil :: Remotes.RemoteHandles?,
		_hubFolder = nil :: Folder?,
		_gateTouchParts = {} :: { [GameTypes.GameModeId]: BasePart },
		_podZones = {} :: { PodZone },
		_gateCountLabels = {} :: { [GameTypes.GameModeId]: TextLabel },
		_jumbotronLines = {} :: { [string]: TextLabel },
		_championLabel = nil :: TextLabel?,
		_warmupCooldown = {} :: { [number]: number },
		_trainingCooldown = {} :: { [number]: number },
		_trainingRewardCooldown = {} :: { [number]: number },
		_parkedUserIds = {} :: { [number]: number },
		_warmupTokenByUser = {} :: { [number]: number },
		_charConnections = {} :: { [number]: RBXScriptConnection },
		_onShopBoothTriggered = nil :: ((player: Player) -> ())?,
		_onTrainingWarmupReward = nil :: ((player: Player, stationName: string) -> number?)?,
		_voidCheckAccumSec = 0,
	}, EnvironmentService)
end

function EnvironmentService.SetShopBoothTriggeredCallback(
	self: EnvironmentServiceInstance,
	cb: (player: Player) -> ()
)
	self._onShopBoothTriggered = cb
end

function EnvironmentService.SetTrainingWarmupRewardCallback(
	self: EnvironmentServiceInstance,
	cb: (
		player: Player,
		stationName: string
	) -> number?
)
	self._onTrainingWarmupReward = cb
end

function EnvironmentService._tryAwardTrainingWarmup(
	self: EnvironmentServiceInstance,
	player: Player,
	stationName: string
): boolean
	local now = os.clock()
	if (self._trainingRewardCooldown[player.UserId] or 0) > now then
		return false
	end
	local granted = ActiveProfile.visualsAndTraining.trainingWarmupRewardCoins
	if self._onTrainingWarmupReward then
		local res = self._onTrainingWarmupReward(player, stationName)
		if type(res) == "number" then
			granted = res
		end
	end
	if granted <= 0 then
		return false
	end
	self._trainingRewardCooldown[player.UserId] = now
		+ ActiveProfile.visualsAndTraining.trainingWarmupRewardCooldownSec
	if self._remotes then
		self._remotes.ClientNotice:FireClient(player, {
			kind = "COINS",
			message = string.format("+%d Apex Coins — Warmup Bonus!", granted),
			durationSec = 2.4,
		})
	end
	return true
end

function EnvironmentService.Init(self: EnvironmentServiceInstance, remotes: Remotes.RemoteHandles)
	self._remotes = remotes
end

function EnvironmentService._setupPersistentLighting(self: EnvironmentServiceInstance)
	local vt = ActiveProfile.visualsAndTraining
	Lighting.ClockTime = vt.lightingClockTime
	Lighting.Brightness = vt.lightingBrightness
	Lighting.Ambient = Color3.fromRGB(115, 132, 160)
	Lighting.OutdoorAmbient = Color3.fromRGB(145, 165, 195)
	Lighting.GlobalShadows = true

	local prevAtmo = Lighting:FindFirstChild("HyperStrideAtmosphere")
	if prevAtmo then
		prevAtmo:Destroy()
	end
	local atmo = Instance.new("Atmosphere")
	atmo.Name = "HyperStrideAtmosphere"
	atmo.Density = vt.atmosphereDensity
	atmo.Offset = 0.1
	atmo.Color = Color3.fromRGB(190, 220, 255)
	atmo.Decay = Color3.fromRGB(92, 128, 192)
	atmo.Glare = vt.atmosphereGlare
	atmo.Haze = 1.0
	atmo.Parent = Lighting
	self._janitor:Add(atmo, "Destroy")

	local prevBloom = Lighting:FindFirstChild("HyperStrideBloom")
	if prevBloom then
		prevBloom:Destroy()
	end
	local bloom = Instance.new("BloomEffect")
	bloom.Name = "HyperStrideBloom"
	bloom.Intensity = vt.bloomIntensity
	bloom.Size = vt.bloomSize
	bloom.Threshold = vt.bloomThreshold
	bloom.Parent = Lighting
	self._janitor:Add(bloom, "Destroy")
end

function EnvironmentService._buildHeliosLobbyHub(self: EnvironmentServiceInstance)
	local existing = workspace:FindFirstChild("HeliosLobbyHub")
	if existing then
		existing:Destroy()
	end

	-- Remove default Baseplate/SpawnLocation if present at origin so players ALWAYS spawn on HeliosLobbyHub
	local defaultSpawn = workspace:FindFirstChild("SpawnLocation")
	if defaultSpawn and defaultSpawn:IsA("SpawnLocation") then
		defaultSpawn:Destroy()
	end

	local hub = Instance.new("Folder")
	hub.Name = "HeliosLobbyHub"
	hub:SetAttribute("WorldTheme", WorldTheme.Id)
	hub.Parent = workspace
	self._janitor:Add(hub, "Destroy")
	self._hubFolder = hub

	-- 1. Solid Orbital Plaza Deck (140 x 4 x 140 centered at (0, -2, -220))
	makePart(
		"OrbitalPlazaDeck",
		Vector3.new(PLAZA_SIZE_X, PLAZA_THICKNESS, PLAZA_SIZE_Z),
		CFrame.new(0, -PLAZA_THICKNESS * 0.5, HUB_CENTER_Z),
		WorldTheme.Deck,
		Enum.Material.SmoothPlastic,
		hub,
		true
	)

	-- Center inlaid orbital ring trim
	makePart(
		"PlazaCenterTrim",
		Vector3.new(44, 0.12, 44),
		CFrame.new(0, 0.06, HUB_CENTER_Z),
		WorldTheme.Trim,
		Enum.Material.Neon,
		hub,
		false,
		0.45
	)

	-- Safe SpawnLocation right in the heart of HeliosLobbyHub (0, 0.5, -220) facing +Z toward Queue Gates
	local spawnLoc = Instance.new("SpawnLocation")
	spawnLoc.Name = "HeliosSpawnLocation"
	spawnLoc.Anchored = true
	spawnLoc.CanCollide = true
	spawnLoc.Neutral = true
	spawnLoc.Duration = 0
	spawnLoc.Size = Vector3.new(12, 1, 12)
	spawnLoc.Color = Color3.fromRGB(0, 145, 255)
	spawnLoc.Material = Enum.Material.SmoothPlastic
	spawnLoc.CFrame = CFrame.new(0, 0.5, HUB_CENTER_Z) * CFrame.Angles(0, math.pi, 0)
	spawnLoc.Parent = hub

	-- 4 Perimeter Safety Guardrails + 14-stud Invisible Void-Guard Walls above them (TASK-041 [P1-6])
	local halfX = PLAZA_SIZE_X * 0.5
	local halfZ = PLAZA_SIZE_Z * 0.5
	local railHeight = 5.0
	local barrierHeight = 14.0
	local rails: { { name: string, size: Vector3, cf: CFrame } } = {
		{
			name = "NorthRail",
			size = Vector3.new(PLAZA_SIZE_X, railHeight, 1.5),
			cf = CFrame.new(0, railHeight * 0.5, HUB_CENTER_Z + halfZ),
		},
		{
			name = "SouthRail",
			size = Vector3.new(PLAZA_SIZE_X, railHeight, 1.5),
			cf = CFrame.new(0, railHeight * 0.5, HUB_CENTER_Z - halfZ),
		},
		{
			name = "WestRail",
			size = Vector3.new(1.5, railHeight, PLAZA_SIZE_Z),
			cf = CFrame.new(-halfX, railHeight * 0.5, HUB_CENTER_Z),
		},
		{
			name = "EastRail",
			size = Vector3.new(1.5, railHeight, PLAZA_SIZE_Z),
			cf = CFrame.new(halfX, railHeight * 0.5, HUB_CENTER_Z),
		},
	}
	for _, r in ipairs(rails) do
		makePart(
			r.name,
			r.size,
			r.cf,
			Color3.fromRGB(48, 60, 84),
			Enum.Material.Metal,
			hub,
			true,
			0.35
		)
		makePart(
			r.name .. "_NeonTop",
			Vector3.new(r.size.X, 0.4, r.size.Z),
			r.cf * CFrame.new(0, railHeight * 0.5 + 0.2, 0),
			Color3.fromRGB(0, 212, 255),
			Enum.Material.Neon,
			hub,
			false
		)
		-- Invisible 14-stud collision barrier above visual guardrail so jumping (7.2 studs) cannot escape into the void
		makePart(
			r.name .. "_VoidBarrier",
			Vector3.new(r.size.X, barrierHeight, r.size.Z),
			r.cf * CFrame.new(0, railHeight * 0.5 + barrierHeight * 0.5, 0),
			Color3.fromRGB(255, 255, 255),
			Enum.Material.SmoothPlastic,
			hub,
			true,
			1.0
		)
	end

	-- 2. Three DOORS-Style Walk-In / Walk-Out Hyperloop Launch Pods along North Edge (Z = -168)
	table.clear(self._podZones)
	local podZ = HUB_CENTER_Z + 52.0
	local halfW = POD_WIDTH * 0.5
	local halfD = POD_DEPTH * 0.5

	-- Cantilevered North Terminal Concourse Canopy spanning all 3 Pods (eye-comfortable framing)
	local canopyFolder = Instance.new("Folder")
	canopyFolder.Name = "NorthTerminalConcourse"
	canopyFolder.Parent = hub

	makePart(
		"NorthTerminalCanopyRoof",
		Vector3.new(114, 1.8, 22),
		CFrame.new(0, 16.5, podZ),
		Color3.fromRGB(228, 236, 246),
		Enum.Material.SmoothPlastic,
		canopyFolder,
		false
	)
	makePart(
		"NorthTerminalCanopyUnderside",
		Vector3.new(112, 0.5, 20),
		CFrame.new(0, 15.4, podZ),
		Color3.fromRGB(26, 36, 52),
		Enum.Material.Metal,
		canopyFolder,
		false
	)
	makePart(
		"NorthTerminalCanopyAccent",
		Vector3.new(112, 0.4, 0.7),
		CFrame.new(0, 15.6, podZ - 10.6),
		Color3.fromRGB(0, 192, 240),
		Enum.Material.Neon,
		canopyFolder,
		false,
		0.35
	)
	for idx, colX in ipairs({ -54.0, -17.0, 17.0, 54.0 }) do
		makePart(
			string.format("ConcourseColumn_%d", idx),
			Vector3.new(2.2, 16.0, 2.2),
			CFrame.new(colX, 8.0, podZ + 8.5),
			Color3.fromRGB(36, 48, 68),
			Enum.Material.Metal,
			canopyFolder,
			true
		)
	end

	-- 3 Floor Guide Strips leading smoothly from HeliosSpawnLocation (Z=-220) to the 3 Launch Pods
	local guideFolder = Instance.new("Folder")
	guideFolder.Name = "ConcourseFloorGuides"
	guideFolder.Parent = hub

	for _, spec in ipairs(POD_SPECS) do
		local startPt = Vector3.new(0, 0.08, HUB_CENTER_Z + 8.0)
		local endPt = Vector3.new(spec.xOffset, 0.08, podZ - halfD - 1.5)
		local delta = endPt - startPt
		local len = delta.Magnitude
		local mid = (startPt + endPt) * 0.5
		makePart(
			"GuideStrip_" .. spec.modeId,
			Vector3.new(1.5, 0.1, len),
			CFrame.lookAt(mid, endPt),
			spec.color,
			Enum.Material.Neon,
			guideFolder,
			false,
			0.45
		)
	end

	-- 4 Orbital Concourse Perimeter Arches (East/West/South decorative landmarks, CanCollide = false)
	local archSpecs = {
		{ name = "OrbitalArch_West", pos = Vector3.new(-62, 0, HUB_CENTER_Z), yaw = math.rad(90) },
		{ name = "OrbitalArch_East", pos = Vector3.new(62, 0, HUB_CENTER_Z), yaw = math.rad(90) },
		{ name = "OrbitalArch_SW", pos = Vector3.new(-36, 0, HUB_CENTER_Z - 58), yaw = 0 },
		{ name = "OrbitalArch_SE", pos = Vector3.new(36, 0, HUB_CENTER_Z - 58), yaw = 0 },
	}
	for _, a in ipairs(archSpecs) do
		local baseCf = CFrame.new(a.pos) * CFrame.Angles(0, a.yaw, 0)
		makePart(
			a.name .. "_PillarL",
			Vector3.new(1.8, 15.0, 2.0),
			baseCf * CFrame.new(-12, 7.5, 0),
			Color3.fromRGB(36, 48, 68),
			Enum.Material.Metal,
			canopyFolder,
			false
		)
		makePart(
			a.name .. "_PillarR",
			Vector3.new(1.8, 15.0, 2.0),
			baseCf * CFrame.new(12, 7.5, 0),
			Color3.fromRGB(36, 48, 68),
			Enum.Material.Metal,
			canopyFolder,
			false
		)
		makePart(
			a.name .. "_Span",
			Vector3.new(26.0, 1.5, 2.2),
			baseCf * CFrame.new(0, 15.5, 0),
			Color3.fromRGB(224, 232, 245),
			Enum.Material.SmoothPlastic,
			canopyFolder,
			false
		)
		makePart(
			a.name .. "_Trim",
			Vector3.new(23.5, 0.35, 0.6),
			baseCf * CFrame.new(0, 14.55, 0),
			Color3.fromRGB(0, 192, 240),
			Enum.Material.Neon,
			canopyFolder,
			false,
			0.4
		)
	end

	for _, spec in ipairs(POD_SPECS) do
		local podModel = Instance.new("Model")
		podModel.Name = spec.name
		podModel.Parent = hub

		-- Elevated eye-comfortable boarding deck + soft glowing inner trim
		local floorBase = makePart(
			"PodFloor",
			Vector3.new(POD_WIDTH - 0.6, 0.4, POD_DEPTH - 0.6),
			CFrame.new(spec.xOffset, 0.2, podZ),
			Color3.fromRGB(26, 36, 54),
			Enum.Material.SmoothPlastic,
			podModel,
			true,
			0
		)
		floorBase:SetAttribute("QueueModeId", spec.modeId)
		self._gateTouchParts[spec.modeId] = floorBase

		makePart(
			"PodFloorGlow",
			Vector3.new(POD_WIDTH - 2.6, 0.12, POD_DEPTH - 2.6),
			CFrame.new(spec.xOffset, 0.42, podZ),
			spec.color,
			Enum.Material.Neon,
			podModel,
			false,
			0.42
		)

		-- 4 Corner Structural Frame Ribs (Dark Slate Metal)
		for _, sx in ipairs({ -1, 1 }) do
			for _, sz in ipairs({ -1, 1 }) do
				local tag = (if sx < 0 then "L" else "R") .. (if sz < 0 then "F" else "B")
				makePart(
					"FramePillar_" .. tag,
					Vector3.new(1.2, POD_HEIGHT, 1.2),
					CFrame.new(
						spec.xOffset + sx * (halfW - 0.6),
						POD_HEIGHT * 0.5,
						podZ + sz * (halfD - 0.6)
					),
					Color3.fromRGB(28, 38, 56),
					Enum.Material.Metal,
					podModel,
					true
				)
			end
		end

		-- Translucent Glass Side & Rear Walls (CanCollide = true, wide open -Z front entrance!)
		makePart(
			"LeftGlassWall",
			Vector3.new(0.45, POD_HEIGHT - 1.6, POD_DEPTH - 1.4),
			CFrame.new(spec.xOffset - halfW + 0.35, POD_HEIGHT * 0.5, podZ),
			Color3.fromRGB(170, 212, 245),
			Enum.Material.Glass,
			podModel,
			true,
			0.65
		)
		makePart(
			"RightGlassWall",
			Vector3.new(0.45, POD_HEIGHT - 1.6, POD_DEPTH - 1.4),
			CFrame.new(spec.xOffset + halfW - 0.35, POD_HEIGHT * 0.5, podZ),
			Color3.fromRGB(170, 212, 245),
			Enum.Material.Glass,
			podModel,
			true,
			0.65
		)
		makePart(
			"BackGlassWall",
			Vector3.new(POD_WIDTH - 1.4, POD_HEIGHT - 1.6, 0.45),
			CFrame.new(spec.xOffset, POD_HEIGHT * 0.5, podZ + halfD - 0.35),
			Color3.fromRGB(170, 212, 245),
			Enum.Material.Glass,
			podModel,
			true,
			0.65
		)

		-- Orbital White Roof Shell + Front Boarding Header Bar
		makePart(
			"PodRoofCap",
			Vector3.new(POD_WIDTH + 0.4, 1.1, POD_DEPTH + 0.4),
			CFrame.new(spec.xOffset, POD_HEIGHT + 0.25, podZ),
			Color3.fromRGB(232, 238, 248),
			Enum.Material.SmoothPlastic,
			podModel,
			true
		)
		local archBar = makePart(
			"PodHeaderBar",
			Vector3.new(POD_WIDTH, 1.5, 1.4),
			CFrame.new(spec.xOffset, POD_HEIGHT - 0.4, podZ - halfD + 0.5),
			spec.color,
			Enum.Material.Neon,
			podModel,
			false,
			0.22
		)

		table.insert(self._podZones, {
			modeId = spec.modeId,
			center = Vector3.new(spec.xOffset, 0, podZ),
			halfSize = Vector3.new(halfW - 0.4, POD_HEIGHT, halfD - 0.3),
		})

		local bill = Instance.new("BillboardGui")
		bill.Name = "PodBoardingBillboard"
		bill.Size = UDim2.fromScale(17.5, 6.0)
		-- Keep the sign on the entry side of the shared canopy regardless of camera yaw.
		bill.StudsOffsetWorldSpace =
			Vector3.new(0, 1.6, -ActiveProfile.arenaLayout.podSignForwardStuds)
		bill.MaxDistance = 160
		bill.AlwaysOnTop = false
		bill.Parent = archBar

		local bg = Instance.new("Frame")
		bg.Size = UDim2.fromScale(1, 1)
		bg.BackgroundColor3 = Color3.fromRGB(16, 22, 34)
		bg.BackgroundTransparency = 0.12
		bg.Parent = bill
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 12)
		corner.Parent = bg
		local stroke = Instance.new("UIStroke")
		stroke.Color = spec.color
		stroke.Thickness = 3
		stroke.Parent = bg

		local titleLbl = Instance.new("TextLabel")
		titleLbl.Size = UDim2.new(1, -8, 0.42, 0)
		titleLbl.Position = UDim2.fromScale(0, 0.04)
		titleLbl.BackgroundTransparency = 1
		titleLbl.Font = Enum.Font.GothamBlack
		titleLbl.TextScaled = true
		titleLbl.TextColor3 = spec.color
		titleLbl.Text = spec.title
		titleLbl.Parent = bg

		local subLbl = Instance.new("TextLabel")
		subLbl.Size = UDim2.new(1, -8, 0.24, 0)
		subLbl.Position = UDim2.fromScale(0, 0.46)
		subLbl.BackgroundTransparency = 1
		subLbl.Font = Enum.Font.GothamBold
		subLbl.TextScaled = true
		subLbl.TextColor3 = Color3.fromRGB(235, 240, 250)
		subLbl.Text = spec.subtitle
		subLbl.Parent = bg

		local countLbl = Instance.new("TextLabel")
		countLbl.Name = "QueueCountLabel"
		countLbl.Size = UDim2.new(1, -8, 0.26, 0)
		countLbl.Position = UDim2.fromScale(0, 0.72)
		countLbl.BackgroundTransparency = 1
		countLbl.Font = Enum.Font.RobotoMono
		countLbl.TextScaled = true
		countLbl.TextColor3 = Color3.fromRGB(0, 230, 118)
		countLbl.Text = string.format("0 / %d BOARDED", ActiveProfile.session.maxPlayersPerMatch)
		countLbl.Parent = bg
		self._gateCountLabels[spec.modeId] = countLbl
	end

	-- 3. Warmup Speed Pad (West Side, X = -46, Z = -220)
	local warmupPad = makePart(
		"LobbyWarmupPad",
		Vector3.new(14, 0.5, 36),
		CFrame.new(-46, 0.25, HUB_CENTER_Z),
		Color3.fromRGB(0, 230, 118),
		Enum.Material.Neon,
		hub,
		false,
		0.3
	)
	local wBill = Instance.new("BillboardGui")
	wBill.Size = UDim2.fromScale(14, 3.2)
	wBill.StudsOffset = Vector3.new(0, 4.5, 0)
	wBill.MaxDistance = 120
	wBill.Parent = warmupPad
	local wLbl = Instance.new("TextLabel")
	wLbl.Size = UDim2.fromScale(1, 1)
	wLbl.BackgroundColor3 = Color3.fromRGB(16, 22, 34)
	wLbl.BackgroundTransparency = 0.2
	wLbl.Font = Enum.Font.GothamBlack
	wLbl.TextScaled = true
	wLbl.TextColor3 = Color3.fromRGB(0, 230, 118)
	wLbl.Text = "WARMUP SPEED PAD — SPRINT TEST!"
	wLbl.Parent = wBill

	self._janitor:Add(warmupPad.Touched:Connect(function(hit: BasePart)
		local char = hit.Parent
		if not char then
			return
		end
		local player = Players:GetPlayerFromCharacter(char)
		if not player then
			return
		end
		if self._parkedUserIds[player.UserId] ~= nil then
			return
		end
		local now = os.clock()
		if (self._warmupCooldown[player.UserId] or 0) > now then
			return
		end
		self._warmupCooldown[player.UserId] = now + 2.5
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum then
			local token = (self._warmupTokenByUser[player.UserId] or 0) + 1
			self._warmupTokenByUser[player.UserId] = token
			hum.WalkSpeed = WARMUP_WALK_SPEED
			task.delay(2.2, function()
				if
					self._warmupTokenByUser[player.UserId] == token
					and not self._parkedUserIds[player.UserId]
					and hum.Parent ~= nil
				then
					hum.WalkSpeed = LOBBY_WALK_SPEED
				end
			end)
		end
	end))

	-- 4. Shop / Wardrobe Showcase Booth with ProximityPrompt (East Side, X = +46, Z = -220)
	local boothBase = makePart(
		"ShopShowcaseBooth",
		Vector3.new(16, 2.0, 24),
		CFrame.new(46, 1.0, HUB_CENTER_Z),
		Color3.fromRGB(28, 38, 58),
		Enum.Material.SmoothPlastic,
		hub,
		true
	)
	local showcaseColors = {
		{ name = "Totem_Vanguard", zOff = -7, color = Color3.fromRGB(0, 102, 255), height = 6.2 },
		{ name = "Totem_Zephyr", zOff = 0, color = Color3.fromRGB(0, 212, 255), height = 5.85 },
		{ name = "Totem_Colossus", zOff = 7, color = Color3.fromRGB(255, 46, 76), height = 6.8 },
	}
	for _, t in ipairs(showcaseColors) do
		makePart(
			t.name,
			Vector3.new(2.6, t.height, 2.0),
			CFrame.new(46, 2.0 + t.height * 0.5, HUB_CENTER_Z + t.zOff),
			t.color,
			Enum.Material.Neon,
			hub,
			false,
			0.15
		)
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ShopBoothPrompt"
	prompt.ActionText = "Open Loadout & Shop"
	prompt.ObjectText = "Apex Wardrobe Booth"
	prompt.MaxActivationDistance = 16
	prompt.HoldDuration = 0
	prompt.RequiresLineOfSight = false
	prompt.Parent = boothBase

	self._janitor:Add(prompt.Triggered:Connect(function(player: Player)
		if self._onShopBoothTriggered then
			self._onShopBoothTriggered(player)
		end
		if self._remotes then
			self._remotes.OpenShop:FireClient(player)
		end
	end))

	local sBill = Instance.new("BillboardGui")
	sBill.Size = UDim2.fromScale(14, 3.2)
	sBill.StudsOffset = Vector3.new(0, 8.5, 0)
	sBill.MaxDistance = 120
	sBill.Parent = boothBase
	local sLbl = Instance.new("TextLabel")
	sLbl.Size = UDim2.fromScale(1, 1)
	sLbl.BackgroundColor3 = Color3.fromRGB(16, 22, 34)
	sLbl.BackgroundTransparency = 0.2
	sLbl.Font = Enum.Font.GothamBlack
	sLbl.TextScaled = true
	sLbl.TextColor3 = Color3.fromRGB(255, 208, 0)
	sLbl.Text = "APEX WARDROBE & LOADOUT [E]"
	sLbl.Parent = sBill

	-- 5. 3D Champion Podium & Live Server Record Jumbotron (South Edge, Z = -266, facing +Z)
	local podiumZ = HUB_CENTER_Z - 46.0
	makePart(
		"ChampionPodium_1st",
		Vector3.new(10, 4.5, 10),
		CFrame.new(0, 2.25, podiumZ + 8),
		Color3.fromRGB(255, 208, 0),
		Enum.Material.SmoothPlastic,
		hub,
		true
	)
	makePart(
		"ChampionPodium_2nd",
		Vector3.new(9, 3.0, 9),
		CFrame.new(-10.5, 1.5, podiumZ + 8),
		Color3.fromRGB(203, 213, 225),
		Enum.Material.SmoothPlastic,
		hub,
		true
	)
	makePart(
		"ChampionPodium_3rd",
		Vector3.new(9, 2.0, 9),
		CFrame.new(10.5, 1.0, podiumZ + 8),
		Color3.fromRGB(205, 127, 50),
		Enum.Material.SmoothPlastic,
		hub,
		true
	)

	applyLobbyDecor(hub, CFrame.new(0, 0, HUB_CENTER_Z))
	local jumbotron = makePart(
		"ServerRecordJumbotron",
		Vector3.new(48, 22, 2.4),
		CFrame.new(0, 17, podiumZ - 4),
		Color3.fromRGB(16, 22, 34),
		Enum.Material.SmoothPlastic,
		hub,
		true
	)

	local surf = Instance.new("SurfaceGui")
	surf.Name = "JumbotronSurface"
	surf.Face = Enum.NormalId.Back -- Faces +Z toward the center of the Lobby Plaza
	surf.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	surf.PixelsPerStud = 24
	surf.Parent = jumbotron

	local jBg = Instance.new("Frame")
	jBg.Size = UDim2.fromScale(1, 1)
	jBg.BackgroundColor3 = Color3.fromRGB(14, 20, 32)
	jBg.BorderSizePixel = 0
	jBg.Parent = surf

	local jTitle = Instance.new("TextLabel")
	jTitle.Size = UDim2.new(1, -24, 0.20, 0)
	jTitle.Position = UDim2.fromOffset(12, 10)
	jTitle.BackgroundTransparency = 1
	jTitle.Font = Enum.Font.GothamBlack
	jTitle.TextScaled = true
	jTitle.TextColor3 = Color3.fromRGB(255, 208, 0)
	jTitle.Text = "HELIOS ORBITAL RING — LIVE SERVER RECORDS"
	jTitle.Parent = jBg

	local idx = 0
	for _, stage in ActiveProfile.stagesOrEvents do
		local pack = Catalog.packs[stage.id]
		if not pack then
			continue
		end
		idx += 1
		if idx > 5 then
			break
		end
		local ev = {
			id = stage.id,
			name = pack.label,
			unit = stage.scoreUnit,
			wr = stage.defaultWorldRecord,
		}
		local line = Instance.new("TextLabel")
		line.Name = "Record_" .. ev.id
		local rowHeight = 0.54 / math.min(5, #Catalog.enabled)
		line.Size = UDim2.new(1, -40, rowHeight - 0.01, 0)
		line.Position = UDim2.new(0, 20, 0.24 + (idx - 1) * rowHeight, 0)
		line.BackgroundColor3 = Color3.fromRGB(24, 34, 52)
		line.BackgroundTransparency = 0.2
		line.Font = Enum.Font.RobotoMono
		line.TextScaled = true
		line.TextColor3 = Color3.fromRGB(235, 244, 255)
		local scoreStr = if ev.unit == "pts"
			then string.format("%d PTS", ev.wr)
			elseif ev.unit == "m" then string.format("%.1fm", ev.wr)
			else string.format("%.2fs", ev.wr)
		line.Text = string.format("  #1 %-24s  |  %s  (ApexPace_WR)", ev.name, scoreStr)
		line.Parent = jBg
		self._jumbotronLines[ev.id] = line
	end

	local champLbl = Instance.new("TextLabel")
	champLbl.Name = "LatestChampionLabel"
	champLbl.Size = UDim2.new(1, -40, 0.15, 0)
	champLbl.Position = UDim2.new(0, 20, 0.81, 0)
	champLbl.BackgroundTransparency = 1
	champLbl.Font = Enum.Font.GothamBlack
	champLbl.TextScaled = true
	champLbl.TextColor3 = Color3.fromRGB(0, 230, 118)
	champLbl.Text = "WALK INTO A QUEUE GATE TO RACE — OR BUILD A PARTY WITH FRIENDS!"
	champLbl.Parent = jBg
	self._championLabel = champLbl

	-- 5B. Shared Apex Training Corner (South-West Corner, clear of Queue Gates & Warmup Pad)
	local vt = ActiveProfile.visualsAndTraining
	local tcX = vt.trainingCornerOriginX
	local tcZ = vt.trainingCornerOriginZ
	local trainingFolder = Instance.new("Folder")
	trainingFolder.Name = "ApexTrainingCorner"
	trainingFolder.Parent = hub

	-- Clean athletic zone deck pad
	makePart(
		"TrainingCornerDeck",
		Vector3.new(34, 0.3, 22),
		CFrame.new(tcX, 0.15, tcZ),
		Color3.fromRGB(36, 46, 66),
		Enum.Material.SmoothPlastic,
		trainingFolder,
		true
	)

	-- Station 1: Hyper Treadmill Pad (TrainingPad_Sprint)
	local sprintPad = makePart(
		"TrainingPad_Sprint",
		Vector3.new(8.5, 0.45, 12.0),
		CFrame.new(tcX - 11.0, 0.4, tcZ),
		Color3.fromRGB(0, 145, 255),
		Enum.Material.SmoothPlastic,
		trainingFolder,
		false
	)
	makePart(
		"TrainingPad_Sprint_Trim",
		Vector3.new(7.2, 0.14, 10.6),
		CFrame.new(tcX - 11.0, 0.65, tcZ),
		Color3.fromRGB(0, 212, 255),
		Enum.Material.Neon,
		trainingFolder,
		false,
		0.45
	)
	local sprintBill = Instance.new("BillboardGui")
	sprintBill.Size = UDim2.fromScale(10, 2.8)
	sprintBill.StudsOffset = Vector3.new(0, 4.2, 0)
	sprintBill.MaxDistance = 95
	sprintBill.Parent = sprintPad
	local sprintLbl = Instance.new("TextLabel")
	sprintLbl.Size = UDim2.fromScale(1, 1)
	sprintLbl.BackgroundColor3 = Color3.fromRGB(16, 22, 34)
	sprintLbl.BackgroundTransparency = 0.2
	sprintLbl.Font = Enum.Font.GothamBlack
	sprintLbl.TextScaled = true
	sprintLbl.TextColor3 = Color3.fromRGB(0, 212, 255)
	sprintLbl.Text = "HYPER TREADMILL"
	sprintLbl.Parent = sprintBill

	local sprintLabelToken = 0
	self._janitor:Add(sprintPad.Touched:Connect(function(hit: BasePart)
		local char = hit.Parent
		if not char then
			return
		end
		local player = Players:GetPlayerFromCharacter(char)
		if not player or self._parkedUserIds[player.UserId] ~= nil then
			return
		end
		local now = os.clock()
		if (self._trainingCooldown[player.UserId] or 0) > now then
			return
		end
		self._trainingCooldown[player.UserId] = now + 2.2
		local awarded = self:_tryAwardTrainingWarmup(player, "TrainingPad_Sprint")
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum then
			local token = (self._warmupTokenByUser[player.UserId] or 0) + 1
			self._warmupTokenByUser[player.UserId] = token
			sprintLabelToken += 1
			local myLblToken = sprintLabelToken
			hum.WalkSpeed = vt.trainingSprintWalkSpeed
			sprintLbl.Text = if awarded
				then string.format("WARMUP READY! +%d COINS", vt.trainingWarmupRewardCoins)
				else "WARMUP: SPRINT RHYTHM READY!"
			sprintLbl.TextColor3 = Color3.fromRGB(255, 208, 0)
			task.delay(vt.trainingSprintDurationSec, function()
				if
					self._warmupTokenByUser[player.UserId] == token
					and not self._parkedUserIds[player.UserId]
					and hum.Parent ~= nil
				then
					hum.WalkSpeed = LOBBY_WALK_SPEED
				end
				if sprintLabelToken == myLblToken and sprintLbl.Parent ~= nil then
					sprintLbl.Text = "HYPER TREADMILL"
					sprintLbl.TextColor3 = Color3.fromRGB(0, 212, 255)
				end
			end)
		end
	end))

	-- Station 2: Kinetic Power Bag (TrainingPad_Smash) with ProximityPrompt
	makePart(
		"TrainingPad_Smash",
		Vector3.new(7.5, 0.45, 7.5),
		CFrame.new(tcX, 0.4, tcZ),
		Color3.fromRGB(235, 48, 76),
		Enum.Material.SmoothPlastic,
		trainingFolder,
		false
	)
	local smashBag = makePart(
		"KineticPowerBag",
		Vector3.new(2.8, 6.2, 2.8),
		CFrame.new(tcX, 3.7, tcZ),
		Color3.fromRGB(48, 58, 76),
		Enum.Material.Metal,
		trainingFolder,
		true
	)
	local smashBand = makePart(
		"KineticPowerBag_Ring",
		Vector3.new(3.0, 0.9, 3.0),
		CFrame.new(tcX, 4.2, tcZ),
		Color3.fromRGB(240, 196, 24),
		Enum.Material.Neon,
		trainingFolder,
		false,
		0.35
	)
	local smashPrompt = Instance.new("ProximityPrompt")
	smashPrompt.Name = "PowerSmashPrompt"
	smashPrompt.ActionText = "Practice Power Smash [E]"
	smashPrompt.ObjectText = "Kinetic Power Bag"
	smashPrompt.MaxActivationDistance = 12
	smashPrompt.HoldDuration = 0
	smashPrompt.RequiresLineOfSight = false
	smashPrompt.Parent = smashBag

	local smashBill = Instance.new("BillboardGui")
	smashBill.Size = UDim2.fromScale(10, 2.8)
	smashBill.StudsOffset = Vector3.new(0, 4.5, 0)
	smashBill.MaxDistance = 95
	smashBill.Parent = smashBag
	local smashLbl = Instance.new("TextLabel")
	smashLbl.Size = UDim2.fromScale(1, 1)
	smashLbl.BackgroundColor3 = Color3.fromRGB(16, 22, 34)
	smashLbl.BackgroundTransparency = 0.2
	smashLbl.Font = Enum.Font.GothamBlack
	smashLbl.TextScaled = true
	smashLbl.TextColor3 = Color3.fromRGB(255, 208, 0)
	smashLbl.Text = "KINETIC POWER BAG [E]"
	smashLbl.Parent = smashBill

	local smashLabelToken = 0
	self._janitor:Add(smashPrompt.Triggered:Connect(function(player: Player)
		if self:IsPlayerParked(player.UserId) then
			return
		end
		local awarded = self:_tryAwardTrainingWarmup(player, "TrainingPad_Smash")
		smashLabelToken += 1
		local mySmashToken = smashLabelToken
		local ring = Instance.new("Part")
		ring.Name = "TrainingSmashPulse"
		ring.Shape = Enum.PartType.Cylinder
		ring.Anchored = true
		ring.CanCollide = false
		ring.Material = Enum.Material.Neon
		ring.Color = Color3.fromRGB(240, 196, 24)
		ring.Transparency = 0.42
		ring.Size = Vector3.new(0.4, 3.0, 3.0)
		ring.CFrame = smashBand.CFrame * CFrame.Angles(0, 0, math.rad(90))
		ring.Parent = trainingFolder

		smashLbl.Text = if awarded
			then string.format("POWER SMASH! +%d COINS", vt.trainingWarmupRewardCoins)
			else "POWER SMASH HIT!"
		local tw = TweenService:Create(
			ring,
			TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Size = Vector3.new(0.6, 11.0, 11.0), Transparency = 1 }
		)
		tw.Completed:Connect(function()
			if ring.Parent then
				ring:Destroy()
			end
		end)
		tw:Play()
		task.delay(0.8, function()
			if smashLabelToken == mySmashToken and smashLbl.Parent then
				smashLbl.Text = "KINETIC POWER BAG [E]"
			end
		end)
	end))

	-- Station 3: Aero Leap Pad (TrainingPad_Glide) — clean vertical bounce bounded inside 14-stud void walls
	local glidePad = makePart(
		"TrainingPad_Glide",
		Vector3.new(8.0, 0.45, 8.0),
		CFrame.new(tcX + 11.0, 0.4, tcZ),
		Color3.fromRGB(0, 210, 125),
		Enum.Material.SmoothPlastic,
		trainingFolder,
		false
	)
	glidePad:SetAttribute("TrainingLeapVelocityY", vt.trainingLeapVelocityY)
	makePart(
		"TrainingPad_Glide_Ring",
		Vector3.new(6.4, 0.14, 6.4),
		CFrame.new(tcX + 11.0, 0.65, tcZ),
		Color3.fromRGB(0, 230, 118),
		Enum.Material.Neon,
		trainingFolder,
		false,
		0.45
	)
	local glideBill = Instance.new("BillboardGui")
	glideBill.Size = UDim2.fromScale(10, 2.8)
	glideBill.StudsOffset = Vector3.new(0, 4.2, 0)
	glideBill.MaxDistance = 95
	glideBill.Parent = glidePad
	local glideLbl = Instance.new("TextLabel")
	glideLbl.Size = UDim2.fromScale(1, 1)
	glideLbl.BackgroundColor3 = Color3.fromRGB(16, 22, 34)
	glideLbl.BackgroundTransparency = 0.2
	glideLbl.Font = Enum.Font.GothamBlack
	glideLbl.TextScaled = true
	glideLbl.TextColor3 = Color3.fromRGB(0, 230, 118)
	glideLbl.Text = "AERO LEAP PAD"
	glideLbl.Parent = glideBill

	local glideLabelToken = 0
	self._janitor:Add(glidePad.Touched:Connect(function(hit: BasePart)
		local char = hit.Parent
		if not char then
			return
		end
		local player = Players:GetPlayerFromCharacter(char)
		if not player or self._parkedUserIds[player.UserId] ~= nil then
			return
		end
		local now = os.clock()
		if (self._trainingCooldown[player.UserId] or 0) > now then
			return
		end
		self._trainingCooldown[player.UserId] = now + 1.2
		local awarded = self:_tryAwardTrainingWarmup(player, "TrainingPad_Glide")
		glideLabelToken += 1
		local myGlideToken = glideLabelToken
		glideLbl.Text = if awarded
			then string.format("AERO LEAP! +%d COINS", vt.trainingWarmupRewardCoins)
			else "AERO LEAP BOOST!"
		glideLbl.TextColor3 = Color3.fromRGB(255, 208, 0)
		task.delay(1.2, function()
			if glideLabelToken == myGlideToken and glideLbl.Parent ~= nil then
				glideLbl.Text = "AERO LEAP PAD"
				glideLbl.TextColor3 = Color3.fromRGB(0, 230, 118)
			end
		end)
		local hrp = char:FindFirstChild("HumanoidRootPart")
		if hrp and hrp:IsA("BasePart") then
			local curVel = hrp.AssemblyLinearVelocity
			hrp.AssemblyLinearVelocity = Vector3.new(curVel.X, vt.trainingLeapVelocityY, curVel.Z)
		end
	end))

	-- 6. Safe Stadium Viewing Deck / Race Parking Platform (Y = 42, Z = -90)
	-- Keeps active racers' real Roblox characters safely supported during heats (zero void falls!)
	makePart(
		"StadiumViewingDeck",
		Vector3.new(44, 2, 24),
		CFrame.new(0, 42, -90),
		Color3.fromRGB(26, 34, 50),
		Enum.Material.SmoothPlastic,
		hub,
		true
	)
	local deckRails: { { name: string, size: Vector3, cf: CFrame } } = {
		{ name = "DeckRailN", size = Vector3.new(44, 4, 1), cf = CFrame.new(0, 45, -78) },
		{ name = "DeckRailS", size = Vector3.new(44, 4, 1), cf = CFrame.new(0, 45, -102) },
		{ name = "DeckRailW", size = Vector3.new(1, 4, 24), cf = CFrame.new(-22, 45, -90) },
		{ name = "DeckRailE", size = Vector3.new(1, 4, 24), cf = CFrame.new(22, 45, -90) },
	}
	for _, dr in ipairs(deckRails) do
		makePart(
			dr.name,
			dr.size,
			dr.cf,
			Color3.fromRGB(0, 175, 255),
			Enum.Material.ForceField,
			hub,
			true,
			0.65
		)
	end

	print(
		"[EnvironmentService] Persistent Workspace.HeliosLobbyHub built at Z=-220 (3 Hyperloop Launch Pods, Concourse Canopy, Jumbotron, Shop Booth, Apex Training Corner)"
	)
end

function EnvironmentService.GetGateTouchParts(
	self: EnvironmentServiceInstance
): { [GameTypes.GameModeId]: BasePart }
	return self._gateTouchParts
end

function EnvironmentService.GetPodZones(self: EnvironmentServiceInstance): { PodZone }
	return self._podZones
end

function EnvironmentService.IsPlayerParked(
	self: EnvironmentServiceInstance,
	userId: number
): boolean
	return self._parkedUserIds[userId] ~= nil
end

function EnvironmentService.GetLobbySpawnCFrame(_self: EnvironmentServiceInstance): CFrame
	return CFrame.new(0, 4.5, HUB_CENTER_Z + 12.0) * CFrame.Angles(0, math.pi, 0)
end

function EnvironmentService.GetRaceParkingCFrame(
	_self: EnvironmentServiceInstance,
	laneIndex: number
): CFrame
	local xOff = (laneIndex - 4.5) * 4.0
	return CFrame.new(xOff, 46.0, -90.0)
end

function EnvironmentService.TeleportPlayerToLobby(self: EnvironmentServiceInstance, player: Player)
	self._parkedUserIds[player.UserId] = nil
	local char = player.Character
	if not char then
		return
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.WalkSpeed = LOBBY_WALK_SPEED
		hum.JumpPower = LOBBY_JUMP_POWER
		hum.JumpHeight = LOBBY_JUMP_HEIGHT
	end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.CFrame = self:GetLobbySpawnCFrame()
	end
end

function EnvironmentService.TeleportPlayerToRaceDeck(
	self: EnvironmentServiceInstance,
	player: Player,
	laneIndex: number
)
	self._parkedUserIds[player.UserId] = laneIndex
	self._warmupTokenByUser[player.UserId] = (self._warmupTokenByUser[player.UserId] or 0) + 1
	local char = player.Character
	if not char then
		return
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.WalkSpeed = 0
		hum.JumpPower = 0
		hum.JumpHeight = 0
	end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.CFrame = self:GetRaceParkingCFrame(laneIndex)
	end
end

function EnvironmentService.UpdateGateDisplays(
	self: EnvironmentServiceInstance,
	queueCounts: { [string]: number },
	countdownModeId: string?,
	countdownRemainingSec: number?
)
	local maxPlayers = ActiveProfile.session.maxPlayersPerMatch
	for modeId, lbl in pairs(self._gateCountLabels) do
		local cnt = queueCounts[modeId] or 0
		if countdownModeId == modeId and countdownRemainingSec ~= nil and cnt > 0 then
			lbl.Text = string.format(
				"%d / %d BOARDED  |  LAUNCH IN %ds!",
				cnt,
				maxPlayers,
				math.max(1, math.ceil(countdownRemainingSec))
			)
			lbl.TextColor3 = Color3.fromRGB(255, 208, 0)
		else
			lbl.Text = string.format("%d / %d BOARDED", cnt, maxPlayers)
			lbl.TextColor3 = Color3.fromRGB(0, 230, 118)
		end
	end
end

function EnvironmentService.UpdateJumbotron(
	self: EnvironmentServiceInstance,
	records: { JumbotronRecord },
	latestChampionText: string?
)
	for _, rec in ipairs(records) do
		local lbl = self._jumbotronLines[rec.eventId]
		if lbl then
			local scoreStr = if rec.scoreUnit == "pts"
				then string.format("%d PTS", rec.scoreValue)
				elseif rec.scoreUnit == "m" then string.format("%.1fm", rec.scoreValue)
				else string.format("%.2fs", rec.scoreValue)
			lbl.Text = string.format(
				"  #1 %-24s  |  %s  (%s)",
				string.upper(rec.displayName),
				scoreStr,
				rec.holderName
			)
		end
	end
	if self._championLabel and type(latestChampionText) == "string" and #latestChampionText > 0 then
		self._championLabel.Text = latestChampionText
	end
end

function EnvironmentService._ensureCharacterInHub(
	self: EnvironmentServiceInstance,
	player: Player,
	char: Model
)
	local hrp = char:WaitForChild("HumanoidRootPart", 5)
	if not hrp or not hrp:IsA("BasePart") then
		return
	end
	if not player.Parent or player.Character ~= char then
		return
	end
	local lane = self._parkedUserIds[player.UserId]
	if lane then
		self:TeleportPlayerToRaceDeck(player, lane)
		return
	end
	if
		not self._parkedUserIds[player.UserId]
		and (hrp.Position - Vector3.new(0, 4.5, HUB_CENTER_Z)).Magnitude > HUB_SAFE_RADIUS_STUDS
	then
		self:TeleportPlayerToLobby(player)
	end
end

function EnvironmentService.Start(self: EnvironmentServiceInstance)
	-- TASK-041B [DP-1]: Strip any Edit-mode static preview folders before spawning live geometry (zero duplicates!)
	for _, child in ipairs(workspace:GetChildren()) do
		if child:GetAttribute("StudioEditPreviewOnly") == true then
			child:Destroy()
		end
	end

	AssetTemplateResolver.EnsureTemplatesFolder()
	self:_setupPersistentLighting()
	self:_buildHeliosLobbyHub()

	local function bindPlayer(player: Player)
		local existingConn = self._charConnections[player.UserId]
		if existingConn then
			existingConn:Disconnect()
		end
		self._charConnections[player.UserId] = player.CharacterAdded:Connect(function(char: Model)
			self:_ensureCharacterInHub(player, char)
		end)
		if player.Character then
			local currentChar = player.Character
			task.spawn(function()
				self:_ensureCharacterInHub(player, currentChar)
			end)
		end
	end

	self._janitor:Add(Players.PlayerAdded:Connect(bindPlayer))
	for _, player in ipairs(Players:GetPlayers()) do
		bindPlayer(player)
	end

	self._janitor:Add(function()
		for uid, conn in pairs(self._charConnections) do
			conn:Disconnect()
			self._charConnections[uid] = nil
		end
	end)

	self._janitor:Add(Players.PlayerRemoving:Connect(function(player: Player)
		local uid = player.UserId
		local conn = self._charConnections[uid]
		if conn then
			conn:Disconnect()
			self._charConnections[uid] = nil
		end
		self._warmupCooldown[uid] = nil
		self._trainingCooldown[uid] = nil
		self._trainingRewardCooldown[uid] = nil
		self._warmupTokenByUser[uid] = nil
		self._parkedUserIds[uid] = nil
	end))

	-- TASK-041 [P1-6]: Lightweight 1Hz Lobby Void-Fall safety recovery for non-parked players (Y < -20)
	self._janitor:Add(RunService.Heartbeat:Connect(function(dt: number)
		self._voidCheckAccumSec += math.min(dt, 0.25)
		if self._voidCheckAccumSec < 1.0 then
			return
		end
		self._voidCheckAccumSec = 0
		for _, player in ipairs(Players:GetPlayers()) do
			if not self._parkedUserIds[player.UserId] then
				local char = player.Character
				local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
				if hrp and hrp:IsA("BasePart") and hrp.Position.Y < -20 then
					self:TeleportPlayerToLobby(player)
				end
			end
		end
	end))
end

return EnvironmentService
