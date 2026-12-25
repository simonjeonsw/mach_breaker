--!strict
-- Parameterized Live DP Asset Showcase Hall & Studio-Only Dev Inspector Server Coordinator
-- Builds persistent Workspace.DP_Showcase at isolated coordinates (X=220, Y=0, Z=-220)
-- derived 100% from AssetRegistry.luau & ActiveProfile.luau via DpShowcaseLayout.
-- Studio DevInspect teleport & auto-queue pause endpoints are strictly guarded by RunService:IsStudio().

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local AssetRegistry = require(ReplicatedStorage.Shared.AssetRegistry)
local Remotes = require(ReplicatedStorage.Shared.Network.Remotes)
local EntityVisualAdapter = require(ReplicatedStorage.Shared.Visuals.EntityVisualAdapter)
local DpShowcaseLayout = require(ReplicatedStorage.Shared.MathCore.DpShowcaseLayout)
local SanityValidator = require(script.Parent.Parent.Security.SanityValidator)
local AssetTemplateResolver = require(script.Parent.Parent.Visuals.AssetTemplateResolver)
local EnvironmentService = require(script.Parent.EnvironmentService)
local LobbyQueueService = require(script.Parent.LobbyQueueService)

local DECK_THICKNESS = 4.0
local COLOR_DECK = Color3.fromRGB(16, 22, 34) -- Dark Slate #101622
local COLOR_CYAN = Color3.fromRGB(0, 212, 255) -- Electric Cyan #00D4FF
local COLOR_PLINTH = Color3.fromRGB(28, 38, 56)
local COLOR_FORWARD_GREEN = Color3.fromRGB(0, 230, 118)
local COLOR_GOLD = Color3.fromRGB(255, 208, 0)
local COLOR_WHITE = Color3.fromRGB(240, 246, 255)

local INSPECTOR_WALK_SPEED = 24
local INSPECTOR_JUMP_POWER = 50
local INSPECTOR_JUMP_HEIGHT = 7.2

local DpShowcaseService = {}
DpShowcaseService.__index = DpShowcaseService

export type DpShowcaseServiceInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_remotes: Remotes.RemoteHandles?,
		_envService: EnvironmentService.EnvironmentServiceInstance?,
		_lobbyQueueService: LobbyQueueService.LobbyQueueServiceInstance?,
		_sanity: SanityValidator.SanityValidatorInstance,
		_showcaseFolder: Folder?,
		_pedestalCount: number,
	},
	DpShowcaseService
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

function DpShowcaseService.new(): DpShowcaseServiceInstance
	local sanity = SanityValidator.new(ActiveProfile.security.remoteRateLimitsPerSec, nil)
	return setmetatable({
		_janitor = Janitor.new(),
		_remotes = nil :: Remotes.RemoteHandles?,
		_envService = nil :: EnvironmentService.EnvironmentServiceInstance?,
		_lobbyQueueService = nil :: LobbyQueueService.LobbyQueueServiceInstance?,
		_sanity = sanity,
		_showcaseFolder = nil :: Folder?,
		_pedestalCount = 0,
	}, DpShowcaseService)
end

function DpShowcaseService.Init(
	self: DpShowcaseServiceInstance,
	remotes: Remotes.RemoteHandles,
	envService: EnvironmentService.EnvironmentServiceInstance,
	lobbyQueueService: LobbyQueueService.LobbyQueueServiceInstance
)
	self._remotes = remotes
	self._envService = envService
	self._lobbyQueueService = lobbyQueueService
end

function DpShowcaseService.GetShowcaseSpawnCFrame(_self: DpShowcaseServiceInstance): CFrame
	-- Front walkway at (220, 5, -258) looking +Z toward Character Row 1 & Prop Row 2
	return CFrame.new(DpShowcaseLayout.ORIGIN_X, 5.0, DpShowcaseLayout.WALKWAY_Z)
		* CFrame.Angles(0, math.pi, 0)
end

function DpShowcaseService.GetArenaOverlookCFrame(_self: DpShowcaseServiceInstance): CFrame
	-- Elevated overlook at (0, 18, -25) facing +Z down the ActiveArena track
	return CFrame.new(0, 18.0, -25.0) * CFrame.Angles(0, math.pi, 0)
end

function DpShowcaseService._teleportPlayerToCFrame(
	_self: DpShowcaseServiceInstance,
	player: Player,
	targetCf: CFrame
)
	local char = player.Character
	if not char then
		return
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.WalkSpeed = INSPECTOR_WALK_SPEED
		hum.JumpPower = INSPECTOR_JUMP_POWER
		hum.JumpHeight = INSPECTOR_JUMP_HEIGHT
	end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.CFrame = targetCf
	end
end

function DpShowcaseService._buildShowcaseHall(self: DpShowcaseServiceInstance)
	-- Strip any residual StudioEditPreviewOnly folders so Play mode has zero duplicates
	for _, child in ipairs(workspace:GetChildren()) do
		if child:GetAttribute("StudioEditPreviewOnly") == true then
			child:Destroy()
		end
	end

	local existing = workspace:FindFirstChild("DP_Showcase")
	if existing then
		existing:Destroy()
	end

	local folder = Instance.new("Folder")
	folder.Name = "DP_Showcase"
	folder.Parent = workspace
	self._janitor:Add(folder, "Destroy")
	self._showcaseFolder = folder

	local layout = DpShowcaseLayout.ComputeLayout(AssetRegistry.Models)
	local deck = layout.deck

	-- 1. Solid Exhibition Deck + Electric Cyan Perimeter Trim & Safety Rails
	makePart(
		"OrbitalShowcaseDeck",
		Vector3.new(deck.sizeX, DECK_THICKNESS, deck.sizeZ),
		CFrame.new(deck.centerX, -DECK_THICKNESS * 0.5, deck.centerZ),
		COLOR_DECK,
		Enum.Material.SmoothPlastic,
		folder,
		true
	)

	-- Glowing front viewing walkway strip along Z = -258
	makePart(
		"ShowcaseWalkwayStrip",
		Vector3.new(deck.sizeX - 16, 0.14, 6.0),
		CFrame.new(deck.centerX, 0.07, deck.walkwayZ),
		COLOR_CYAN,
		Enum.Material.Neon,
		folder,
		false,
		0.4
	)

	local railH = 4.0
	local rails: { { name: string, size: Vector3, cf: CFrame } } = {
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
		makePart(
			r.name,
			r.size,
			r.cf,
			Color3.fromRGB(36, 48, 70),
			Enum.Material.Metal,
			folder,
			true,
			0.35
		)
		makePart(
			r.name .. "_NeonTrim",
			Vector3.new(r.size.X, 0.35, r.size.Z),
			r.cf * CFrame.new(0, railH * 0.5 + 0.18, 0),
			COLOR_CYAN,
			Enum.Material.Neon,
			folder,
			false
		)
	end

	-- Overhead Hall Signboard above Walkway
	local hallSign = makePart(
		"ShowcaseHallBanner",
		Vector3.new(36, 5.0, 1.2),
		CFrame.new(DpShowcaseLayout.ORIGIN_X, 15.0, deck.walkwayZ - 6.0),
		COLOR_DECK,
		Enum.Material.SmoothPlastic,
		folder,
		false
	)
	local hallBill = Instance.new("BillboardGui")
	hallBill.Name = "HallBannerGui"
	hallBill.Size = UDim2.fromScale(32, 6)
	hallBill.StudsOffset = Vector3.new(0, 0, 0)
	hallBill.MaxDistance = 320
	hallBill.Parent = hallSign
	local hallLbl = Instance.new("TextLabel")
	hallLbl.Size = UDim2.fromScale(1, 1)
	hallLbl.BackgroundColor3 = COLOR_DECK
	hallLbl.BackgroundTransparency = 0.12
	hallLbl.Font = Enum.Font.GothamBlack
	hallLbl.TextScaled = true
	hallLbl.TextColor3 = COLOR_CYAN
	hallLbl.Text = string.format(
		"DP ASSET SHOWCASE HALL — %d ASSETS (%s)",
		#layout.pedestals,
		string.upper(ActiveProfile.assetMode)
	)
	hallLbl.Parent = hallBill

	-- 2. Parameterized Asset Pedestals (Row 1 Characters + Row 2 Track/Maglev/Stadium Props)
	local modeBadge = if ActiveProfile.assetMode == "production"
		then "MODE: PRODUCTION"
		else "MODE: GREYBOX"

	for _, p in ipairs(layout.pedestals) do
		local assetColor = Color3.fromRGB(p.colorRgb[1], p.colorRgb[2], p.colorRgb[3])

		local pedestalModel = Instance.new("Model")
		pedestalModel.Name = "Pedestal_" .. p.logicalKey
		pedestalModel:SetAttribute("LogicalKey", p.logicalKey)
		pedestalModel:SetAttribute("AssetMode", p.mode)
		pedestalModel:SetAttribute("RowIndex", p.rowIndex)
		pedestalModel.Parent = folder

		-- Solid raised plinth (height = 1.5 studs)
		local plinth = makePart(
			"Plinth",
			Vector3.new(p.pedestalWidth, p.pedestalHeight, p.pedestalDepth),
			CFrame.new(p.centerX, p.pedestalHeight * 0.5, p.centerZ),
			COLOR_PLINTH,
			Enum.Material.SmoothPlastic,
			pedestalModel,
			true
		)
		pedestalModel.PrimaryPart = plinth

		-- Glowing accent collar around plinth top edge matching asset RGB
		makePart(
			"AccentTrim",
			Vector3.new(p.pedestalWidth + 0.3, 0.25, p.pedestalDepth + 0.3),
			CFrame.new(p.centerX, p.pedestalHeight - 0.12, p.centerZ),
			assetColor,
			Enum.Material.Neon,
			pedestalModel,
			false
		)

		-- Hot-swappable multi-part stylized prototype (or imported ServerStorage.AssetTemplates model!)
		local assetCenterY = p.pedestalHeight + p.assetSizeY * 0.5
		local assetModel = AssetTemplateResolver.SpawnModel(p.logicalKey, {
			colorOverride = assetColor,
			canCollide = false,
		})
		assetModel.Name = "ShowcaseAsset_" .. p.logicalKey
		assetModel:SetAttribute("LogicalKey", p.logicalKey)
		assetModel:SetAttribute("AssetMode", p.mode)
		assetModel.Parent = pedestalModel
		EntityVisualAdapter.SetWorldPose(
			assetModel,
			Vector3.new(p.centerX, p.pedestalHeight, p.centerZ),
			0
		)

		-- Translucent wireframe bounding-box reference shell (SelectionBox + ultra-faint shell)
		local bboxShell = makePart(
			"BoundingBoxShell",
			Vector3.new(p.assetSizeX + 0.15, p.assetSizeY + 0.15, p.assetSizeZ + 0.15),
			CFrame.new(p.centerX, assetCenterY, p.centerZ),
			COLOR_CYAN,
			Enum.Material.ForceField,
			pedestalModel,
			false,
			0.92
		)
		local selBox = Instance.new("SelectionBox")
		selBox.Name = "BoundingWireframe"
		selBox.Adornee = bboxShell
		selBox.Color3 = COLOR_CYAN
		selBox.LineThickness = 0.06
		selBox.SurfaceTransparency = 1
		selBox.Parent = bboxShell

		-- Bright green -Y / FORWARD orientation arrow on pedestal floor pointing toward -Z (viewer walkway)
		local arrowZ = p.centerZ - p.pedestalDepth * 0.5 - 1.6
		makePart(
			"ForwardArrow_Shaft",
			Vector3.new(0.45, 0.16, 2.4),
			CFrame.new(p.centerX, 0.08, arrowZ),
			COLOR_FORWARD_GREEN,
			Enum.Material.Neon,
			pedestalModel,
			false
		)
		makePart(
			"ForwardArrow_HeadL",
			Vector3.new(0.45, 0.16, 1.3),
			CFrame.new(p.centerX - 0.42, 0.08, arrowZ - 1.1) * CFrame.Angles(0, math.rad(38), 0),
			COLOR_FORWARD_GREEN,
			Enum.Material.Neon,
			pedestalModel,
			false
		)
		makePart(
			"ForwardArrow_HeadR",
			Vector3.new(0.45, 0.16, 1.3),
			CFrame.new(p.centerX + 0.42, 0.08, arrowZ - 1.1) * CFrame.Angles(0, math.rad(-38), 0),
			COLOR_FORWARD_GREEN,
			Enum.Material.Neon,
			pedestalModel,
			false
		)

		-- Readable overhead BillboardGui spec placard anchored cleanly above asset height
		local bill = Instance.new("BillboardGui")
		bill.Name = "SpecPlacard"
		bill.Size = UDim2.fromScale(math.clamp(p.pedestalWidth * 0.75, 11, 24), 4.6)
		bill.StudsOffset = Vector3.new(0, p.pedestalHeight * 0.5 + p.assetSizeY + 3.6, 0)
		bill.MaxDistance = 280
		bill.AlwaysOnTop = false
		bill.Parent = plinth

		local bg = Instance.new("Frame")
		bg.Size = UDim2.fromScale(1, 1)
		bg.BackgroundColor3 = COLOR_DECK
		bg.BackgroundTransparency = 0.12
		bg.Parent = bill
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 10)
		corner.Parent = bg
		local stroke = Instance.new("UIStroke")
		stroke.Color = assetColor
		stroke.Thickness = 2.5
		stroke.Parent = bg

		local keyLbl = Instance.new("TextLabel")
		keyLbl.Name = "KeyLabel"
		keyLbl.Size = UDim2.new(1, -8, 0.38, 0)
		keyLbl.Position = UDim2.fromScale(0, 0.04)
		keyLbl.BackgroundTransparency = 1
		keyLbl.Font = Enum.Font.GothamBlack
		keyLbl.TextScaled = true
		keyLbl.TextColor3 = COLOR_WHITE
		keyLbl.Text = p.logicalKey
		keyLbl.Parent = bg

		local dimLbl = Instance.new("TextLabel")
		dimLbl.Name = "DimensionLabel"
		dimLbl.Size = UDim2.new(1, -8, 0.30, 0)
		dimLbl.Position = UDim2.fromScale(0, 0.42)
		dimLbl.BackgroundTransparency = 1
		dimLbl.Font = Enum.Font.RobotoMono
		dimLbl.TextScaled = true
		dimLbl.TextColor3 = COLOR_CYAN
		dimLbl.Text =
			DpShowcaseLayout.FormatDimensionLabel(p.assetSizeX, p.assetSizeY, p.assetSizeZ)
		dimLbl.Parent = bg

		local modeLbl = Instance.new("TextLabel")
		modeLbl.Name = "ModeBadge"
		modeLbl.Size = UDim2.new(1, -8, 0.24, 0)
		modeLbl.Position = UDim2.fromScale(0, 0.73)
		modeLbl.BackgroundTransparency = 1
		modeLbl.Font = Enum.Font.GothamBold
		modeLbl.TextScaled = true
		modeLbl.TextColor3 = if ActiveProfile.assetMode == "production"
			then COLOR_FORWARD_GREEN
			else COLOR_GOLD
		modeLbl.Text = modeBadge .. "  |  FWD: -Y"
		modeLbl.Parent = bg
	end

	self._pedestalCount = #layout.pedestals
	print(
		string.format(
			"[DpShowcaseService] Persistent Workspace.DP_Showcase built at X=%d, Z=%d (%d pedestals, mode=%s)",
			DpShowcaseLayout.ORIGIN_X,
			DpShowcaseLayout.ORIGIN_Z,
			self._pedestalCount,
			ActiveProfile.assetMode
		)
	)
end

function DpShowcaseService.Start(self: DpShowcaseServiceInstance)
	self:_buildShowcaseHall()

	-- Strictly Studio-only Dev Inspector remote handler (100% inert in live published servers!)
	if not RunService:IsStudio() then
		return
	end
	local remotes = self._remotes
	if not remotes then
		return
	end

	self._janitor:Add(
		remotes.DevInspect.OnServerEvent:Connect(function(player: Player, payload: any)
			if not self._sanity:ConsumeRateLimit(player.UserId, "DevInspect", os.clock()) then
				return
			end
			if type(payload) ~= "table" or type(payload.action) ~= "string" then
				return
			end

			if payload.action == "teleport" and type(payload.target) == "string" then
				if payload.target == "LOBBY" then
					if self._envService then
						self._envService:TeleportPlayerToLobby(player)
					end
					local isPaused = if self._lobbyQueueService
						then self._lobbyQueueService:IsAutoQueuePaused(player.UserId)
						else false
					remotes.DevInspect:FireClient(player, {
						location = "LOBBY",
						autoQueuePaused = isPaused,
					})
					print(
						string.format(
							"[DpShowcaseService] Studio Dev Teleport %s -> LOBBY",
							player.Name
						)
					)
				elseif payload.target == "DP_SHOWCASE" then
					if self._lobbyQueueService then
						self._lobbyQueueService:SetAutoQueuePaused(player.UserId, true)
					end
					self:_teleportPlayerToCFrame(player, self:GetShowcaseSpawnCFrame())
					remotes.DevInspect:FireClient(player, {
						location = "DP_SHOWCASE",
						autoQueuePaused = true,
					})
					print(
						string.format(
							"[DpShowcaseService] Studio Dev Teleport %s -> DP_SHOWCASE (autoQueuePaused=true)",
							player.Name
						)
					)
				elseif payload.target == "ARENA" then
					if self._lobbyQueueService then
						self._lobbyQueueService:SetAutoQueuePaused(player.UserId, true)
					end
					self:_teleportPlayerToCFrame(player, self:GetArenaOverlookCFrame())
					remotes.DevInspect:FireClient(player, {
						location = "ARENA",
						autoQueuePaused = true,
					})
					print(
						string.format(
							"[DpShowcaseService] Studio Dev Teleport %s -> ARENA (autoQueuePaused=true)",
							player.Name
						)
					)
				end
			elseif
				payload.action == "set_auto_queue_paused" and type(payload.paused) == "boolean"
			then
				if self._lobbyQueueService then
					self._lobbyQueueService:SetAutoQueuePaused(player.UserId, payload.paused)
				end
				remotes.DevInspect:FireClient(player, {
					autoQueuePaused = payload.paused,
				})
				print(
					string.format(
						"[DpShowcaseService] Studio Dev Auto-Queue for %s -> %s",
						player.Name,
						if payload.paused then "PAUSED" else "ON"
					)
				)
			end
		end)
	)

	self._janitor:Add(Players.PlayerRemoving:Connect(function(player: Player)
		self._sanity:ClearPlayer(player.UserId)
	end))
end

return DpShowcaseService
