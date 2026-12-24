--!strict
-- Lobby-Only Shop & Loadout Drawer UI (`CoreUISafeInsets`)
-- Auto-hides during COUNTDOWN / GO_LAUNCH / ACTIVE / BRAKE_COAST so race HUD stays 100% uncluttered.
-- Respects PolicyGuardService flags (hides any paid random item when ArePaidRandomItemsRestricted == true).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local PolicyRules = require(ReplicatedStorage.Shared.MathCore.PolicyRules)

export type ProfileSyncState = {
	coins: number,
	medals: number,
	unlockedArchetypes: { [string]: boolean },
	equippedArchetype: string,
	unlockedCosmetics: { [string]: boolean },
	equippedAura: string,
	equippedFinishVfx: string,
}

export type PurchaseCallback = (action: string, category: string, itemId: string) -> ()

local COLOR_DARK = Color3.fromRGB(16, 22, 34)
local COLOR_CARD = Color3.fromRGB(26, 35, 52)
local COLOR_COBALT = Color3.fromRGB(0, 102, 255)
local COLOR_GOLD = Color3.fromRGB(255, 208, 0)
local COLOR_GREEN = Color3.fromRGB(0, 230, 118)
local COLOR_MUTED = Color3.fromRGB(148, 163, 184)

local ShopAndLoadoutUI = {}
ShopAndLoadoutUI.__index = ShopAndLoadoutUI

export type ShopAndLoadoutUIInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_gui: ScreenGui?,
		_toggleButton: TextButton?,
		_walletLabel: TextLabel?,
		_drawer: Frame?,
		_listScroll: ScrollingFrame?,
		_tabArchBtn: TextButton?,
		_tabCosmBtn: TextButton?,
		_policyBadge: TextLabel?,
		_activeTab: "archetypes" | "cosmetics",
		_isOpen: boolean,
		_lobbyAllowed: boolean,
		_profile: ProfileSyncState,
		_policyFlags: PolicyRules.PolicyFlags,
		_onPurchaseAction: PurchaseCallback?,
		_onDrawerOpened: (() -> ())?,
	},
	ShopAndLoadoutUI
))

local function parseHex(hex: string): Color3
	local clean = string.gsub(hex, "#", "")
	if #clean == 6 then
		local r = tonumber(string.sub(clean, 1, 2), 16)
		local g = tonumber(string.sub(clean, 3, 4), 16)
		local b = tonumber(string.sub(clean, 5, 6), 16)
		if r and g and b then
			return Color3.fromRGB(r, g, b)
		end
	end
	return COLOR_COBALT
end

function ShopAndLoadoutUI.new(): ShopAndLoadoutUIInstance
	return setmetatable({
		_janitor = Janitor.new(),
		_gui = nil :: ScreenGui?,
		_toggleButton = nil :: TextButton?,
		_walletLabel = nil :: TextLabel?,
		_drawer = nil :: Frame?,
		_listScroll = nil :: ScrollingFrame?,
		_tabArchBtn = nil :: TextButton?,
		_tabCosmBtn = nil :: TextButton?,
		_policyBadge = nil :: TextLabel?,
		_activeTab = "archetypes" :: "archetypes" | "cosmetics",
		_isOpen = false,
		_lobbyAllowed = true,
		_profile = {
			coins = 0,
			medals = 0,
			unlockedArchetypes = { archetype_allrounder = true },
			equippedArchetype = "archetype_allrounder",
			unlockedCosmetics = { aura_cobalt_pulse = true, finish_classic_spark = true },
			equippedAura = "aura_cobalt_pulse",
			equippedFinishVfx = "finish_classic_spark",
		},
		_policyFlags = PolicyRules.ConservativeFallback(),
		_onPurchaseAction = nil :: PurchaseCallback?,
		_onDrawerOpened = nil :: (() -> ())?,
	}, ShopAndLoadoutUI)
end

function ShopAndLoadoutUI._renderItems(self: ShopAndLoadoutUIInstance)
	local scroll = self._listScroll
	if not scroll then
		return
	end

	for _, child in ipairs(scroll:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	if self._tabArchBtn and self._tabCosmBtn then
		self._tabArchBtn.BackgroundColor3 = if self._activeTab == "archetypes"
			then COLOR_COBALT
			else COLOR_CARD
		self._tabCosmBtn.BackgroundColor3 = if self._activeTab == "cosmetics"
			then COLOR_COBALT
			else COLOR_CARD
	end

	if self._walletLabel then
		self._walletLabel.Text = string.format(
			"%d Apex Coins  |  %d Apex Medals",
			self._profile.coins,
			self._profile.medals
		)
	end

	if self._policyBadge then
		local allowedPasses = PolicyRules.FilterOffers(
			ActiveProfile.monetizationCatalog.gamePasses,
			self._policyFlags
		)
		self._policyBadge.Text = if self._policyFlags.ArePaidRandomItemsRestricted
			then string.format(
				"Direct Unlock Store (Policy Guard Active | %d Direct Passes)",
				#allowedPasses
			)
			else string.format("Direct Unlock Store (%d Passes)", #allowedPasses)
	end

	local order = 1
	if self._activeTab == "archetypes" then
		for _, arch in ipairs(ActiveProfile.archetypes) do
			local card = Instance.new("Frame")
			card.Name = "Card_" .. arch.id
			card.Size = UDim2.new(1, -12, 0, 82)
			card.BackgroundColor3 = COLOR_CARD
			card.LayoutOrder = order
			card.Parent = scroll
			order += 1

			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0, 10)
			corner.Parent = card

			local swatch = Instance.new("Frame")
			swatch.Size = UDim2.new(0, 8, 1, -12)
			swatch.Position = UDim2.fromOffset(6, 6)
			swatch.BackgroundColor3 = parseHex(arch.accentHex)
			swatch.BorderSizePixel = 0
			swatch.Parent = card

			local title = Instance.new("TextLabel")
			title.BackgroundTransparency = 1
			title.Position = UDim2.fromOffset(22, 4)
			title.Size = UDim2.new(0.68, 0, 0, 22)
			title.Font = Enum.Font.GothamBlack
			title.TextSize = 15
			title.TextXAlignment = Enum.TextXAlignment.Left
			title.TextColor3 = Color3.fromRGB(255, 255, 255)
			title.Text = string.format("%s — %s", arch.displayName, arch.roleTitle)
			title.Parent = card

			local passive = Instance.new("TextLabel")
			passive.BackgroundTransparency = 1
			passive.Position = UDim2.fromOffset(22, 26)
			passive.Size = UDim2.new(0.68, 0, 0, 32)
			passive.Font = Enum.Font.Gotham
			passive.TextSize = 11
			passive.TextWrapped = true
			passive.TextXAlignment = Enum.TextXAlignment.Left
			passive.TextYAlignment = Enum.TextYAlignment.Top
			passive.TextColor3 = Color3.fromRGB(210, 224, 242)
			passive.Text = string.format(
				"Casual (%s): %s",
				arch.casualPassive.displayName,
				arch.casualPassive.bonus
			)
			passive.Parent = card

			local rankedNote = Instance.new("TextLabel")
			rankedNote.BackgroundTransparency = 1
			rankedNote.Position = UDim2.fromOffset(22, 60)
			rankedNote.Size = UDim2.new(0.68, 0, 0, 18)
			rankedNote.Font = Enum.Font.GothamBold
			rankedNote.TextSize = 11
			rankedNote.TextXAlignment = Enum.TextXAlignment.Left
			rankedNote.TextColor3 = COLOR_GOLD
			rankedNote.Text = "Ranked: Normalized 1.00x (Zero P2W)"
			rankedNote.Parent = card

			local isOwned = self._profile.unlockedArchetypes[arch.id] == true
			local isEquipped = self._profile.equippedArchetype == arch.id

			local btn = Instance.new("TextButton")
			btn.AnchorPoint = Vector2.new(1, 0.5)
			btn.Position = UDim2.new(1, -10, 0.5, 0)
			btn.Size = UDim2.fromOffset(118, 36)
			btn.Font = Enum.Font.GothamBlack
			btn.TextSize = 12
			btn.TextColor3 = Color3.fromRGB(255, 255, 255)
			btn.Parent = card

			local btnCorner = Instance.new("UICorner")
			btnCorner.CornerRadius = UDim.new(0, 8)
			btnCorner.Parent = btn

			if isEquipped then
				btn.Text = "EQUIPPED"
				btn.BackgroundColor3 = COLOR_GREEN
			elseif isOwned then
				btn.Text = "EQUIP"
				btn.BackgroundColor3 = COLOR_COBALT
				btn.Activated:Connect(function()
					if self._onPurchaseAction then
						self._onPurchaseAction("equip", "archetype", arch.id)
					end
				end)
			else
				btn.Text = string.format("UNLOCK %d", arch.unlockCostCoins)
				btn.BackgroundColor3 = if self._profile.coins >= arch.unlockCostCoins
					then COLOR_GOLD
					else COLOR_MUTED
				btn.TextColor3 = Color3.fromRGB(16, 22, 34)
				btn.Activated:Connect(function()
					if self._onPurchaseAction then
						self._onPurchaseAction("unlock", "archetype", arch.id)
					end
				end)
			end
		end
	else
		-- Mach Auras + Finish Explosions
		local function addCosmeticCard(
			category: "aura" | "finishVfx",
			id: string,
			titleText: string,
			subtitleText: string,
			hexColor: string,
			cost: number,
			isEquipped: boolean
		)
			local card = Instance.new("Frame")
			card.Name = "Card_" .. id
			card.Size = UDim2.new(1, -12, 0, 58)
			card.BackgroundColor3 = COLOR_CARD
			card.LayoutOrder = order
			card.Parent = scroll
			order += 1

			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0, 10)
			corner.Parent = card

			local swatch = Instance.new("Frame")
			swatch.Size = UDim2.fromOffset(22, 22)
			swatch.AnchorPoint = Vector2.new(0, 0.5)
			swatch.Position = UDim2.new(0, 10, 0.5, 0)
			swatch.BackgroundColor3 = parseHex(hexColor)
			swatch.BorderSizePixel = 0
			swatch.Parent = card

			local swCorner = Instance.new("UICorner")
			swCorner.CornerRadius = UDim.new(1, 0)
			swCorner.Parent = swatch

			local title = Instance.new("TextLabel")
			title.BackgroundTransparency = 1
			title.Position = UDim2.fromOffset(42, 8)
			title.Size = UDim2.new(0.58, 0, 0, 22)
			title.Font = Enum.Font.GothamBlack
			title.TextSize = 14
			title.TextXAlignment = Enum.TextXAlignment.Left
			title.TextColor3 = Color3.fromRGB(255, 255, 255)
			title.Text = titleText
			title.Parent = card

			local sub = Instance.new("TextLabel")
			sub.BackgroundTransparency = 1
			sub.Position = UDim2.fromOffset(42, 30)
			sub.Size = UDim2.new(0.58, 0, 0, 18)
			sub.Font = Enum.Font.Gotham
			sub.TextSize = 11
			sub.TextXAlignment = Enum.TextXAlignment.Left
			sub.TextColor3 = COLOR_MUTED
			sub.Text = subtitleText
			sub.Parent = card

			local isOwned = self._profile.unlockedCosmetics[id] == true
			local btn = Instance.new("TextButton")
			btn.AnchorPoint = Vector2.new(1, 0.5)
			btn.Position = UDim2.new(1, -10, 0.5, 0)
			btn.Size = UDim2.fromOffset(118, 34)
			btn.Font = Enum.Font.GothamBlack
			btn.TextSize = 12
			btn.TextColor3 = Color3.fromRGB(255, 255, 255)
			btn.Parent = card

			local btnCorner = Instance.new("UICorner")
			btnCorner.CornerRadius = UDim.new(0, 8)
			btnCorner.Parent = btn

			if isEquipped then
				btn.Text = "EQUIPPED"
				btn.BackgroundColor3 = COLOR_GREEN
			elseif isOwned then
				btn.Text = "EQUIP"
				btn.BackgroundColor3 = COLOR_COBALT
				btn.Activated:Connect(function()
					if self._onPurchaseAction then
						self._onPurchaseAction("equip", category, id)
					end
				end)
			else
				btn.Text = string.format("UNLOCK %d", cost)
				btn.BackgroundColor3 = if self._profile.coins >= cost
					then COLOR_GOLD
					else COLOR_MUTED
				btn.TextColor3 = Color3.fromRGB(16, 22, 34)
				btn.Activated:Connect(function()
					if self._onPurchaseAction then
						self._onPurchaseAction("unlock", category, id)
					end
				end)
			end
		end

		for _, aura in ipairs(ActiveProfile.cosmeticAuras) do
			addCosmeticCard(
				"aura",
				aura.id,
				aura.displayName,
				"Mach Overdrive Trail & Shockwave Aura",
				aura.primaryHex,
				aura.costCoins,
				self._profile.equippedAura == aura.id
			)
		end

		for _, fx in ipairs(ActiveProfile.finishExplosions) do
			addCosmeticCard(
				"finishVfx",
				fx.id,
				fx.displayName,
				"Finish Line Burst VFX Preset",
				fx.primaryHex,
				fx.costCoins,
				self._profile.equippedFinishVfx == fx.id
			)
		end
	end
end

function ShopAndLoadoutUI.Init(
	self: ShopAndLoadoutUIInstance,
	onPurchaseAction: PurchaseCallback,
	onDrawerOpened: (() -> ())?
)
	self._onPurchaseAction = onPurchaseAction
	self._onDrawerOpened = onDrawerOpened

	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return
	end
	local playerGui = localPlayer:WaitForChild("PlayerGui", 10)
	if not playerGui then
		return
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "HyperStrideShopUI"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.IgnoreGuiInset = false
	gui.DisplayOrder = 30
	gui.Parent = playerGui
	self._janitor:Add(gui, "Destroy")
	self._gui = gui

	-- Compact Lobby Toggle Button (Bottom-Left Safe Area, 100% clear of top-left CoreGui/Chat!)
	local toggleBtn = Instance.new("TextButton")
	toggleBtn.Name = "ShopToggleButton"
	toggleBtn.AnchorPoint = Vector2.new(0, 1)
	toggleBtn.Position = UDim2.new(0, 14, 1, -60)
	toggleBtn.Size = UDim2.fromOffset(152, 38)
	toggleBtn.BackgroundColor3 = COLOR_COBALT
	toggleBtn.Font = Enum.Font.GothamBlack
	toggleBtn.TextSize = 13
	toggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	toggleBtn.Text = "LOADOUT & SHOP"
	toggleBtn.Parent = gui
	self._toggleButton = toggleBtn

	local tCorner = Instance.new("UICorner")
	tCorner.CornerRadius = UDim.new(0, 10)
	tCorner.Parent = toggleBtn

	-- Main Drawer Panel
	local drawer = Instance.new("Frame")
	drawer.Name = "ShopDrawer"
	drawer.AnchorPoint = Vector2.new(0.5, 0.5)
	drawer.Position = UDim2.fromScale(0.5, 0.54)
	drawer.Size = UDim2.new(0.76, 0, 0.72, 0)
	drawer.BackgroundColor3 = COLOR_DARK
	drawer.BackgroundTransparency = 0.06
	drawer.Visible = false
	drawer.Parent = gui
	self._drawer = drawer

	local dCorner = Instance.new("UICorner")
	dCorner.CornerRadius = UDim.new(0, 14)
	dCorner.Parent = drawer

	local dStroke = Instance.new("UIStroke")
	dStroke.Color = COLOR_COBALT
	dStroke.Thickness = 2
	dStroke.Parent = drawer

	local header = Instance.new("TextLabel")
	header.BackgroundTransparency = 1
	header.Position = UDim2.fromOffset(16, 10)
	header.Size = UDim2.new(0.5, 0, 0, 26)
	header.Font = Enum.Font.GothamBlack
	header.TextSize = 18
	header.TextXAlignment = Enum.TextXAlignment.Left
	header.TextColor3 = Color3.fromRGB(255, 255, 255)
	header.Text = "APEX LOADOUT & COSMETICS"
	header.Parent = drawer

	local wallet = Instance.new("TextLabel")
	wallet.Name = "WalletLabel"
	wallet.BackgroundTransparency = 1
	wallet.AnchorPoint = Vector2.new(1, 0)
	wallet.Position = UDim2.new(1, -16, 0, 12)
	wallet.Size = UDim2.new(0.45, 0, 0, 22)
	wallet.Font = Enum.Font.GothamBold
	wallet.TextSize = 14
	wallet.TextXAlignment = Enum.TextXAlignment.Right
	wallet.TextColor3 = COLOR_GOLD
	wallet.Text = "0 Apex Coins  |  0 Apex Medals"
	wallet.Parent = drawer
	self._walletLabel = wallet

	-- Tabs
	local tabArch = Instance.new("TextButton")
	tabArch.Position = UDim2.fromOffset(16, 44)
	tabArch.Size = UDim2.fromOffset(140, 32)
	tabArch.BackgroundColor3 = COLOR_COBALT
	tabArch.Font = Enum.Font.GothamBlack
	tabArch.TextSize = 13
	tabArch.TextColor3 = Color3.fromRGB(255, 255, 255)
	tabArch.Text = "ARCHETYPES (7)"
	tabArch.Parent = drawer
	self._tabArchBtn = tabArch

	local taCorner = Instance.new("UICorner")
	taCorner.CornerRadius = UDim.new(0, 8)
	taCorner.Parent = tabArch

	local tabCosm = Instance.new("TextButton")
	tabCosm.Position = UDim2.fromOffset(164, 44)
	tabCosm.Size = UDim2.fromOffset(156, 32)
	tabCosm.BackgroundColor3 = COLOR_CARD
	tabCosm.Font = Enum.Font.GothamBlack
	tabCosm.TextSize = 13
	tabCosm.TextColor3 = Color3.fromRGB(255, 255, 255)
	tabCosm.Text = "AURAS & FINISH"
	tabCosm.Parent = drawer
	self._tabCosmBtn = tabCosm

	local tcCorner = Instance.new("UICorner")
	tcCorner.CornerRadius = UDim.new(0, 8)
	tcCorner.Parent = tabCosm

	local policyBadge = Instance.new("TextLabel")
	policyBadge.BackgroundTransparency = 1
	policyBadge.AnchorPoint = Vector2.new(1, 0)
	policyBadge.Position = UDim2.new(1, -16, 0, 48)
	policyBadge.Size = UDim2.new(0.42, 0, 0, 22)
	policyBadge.Font = Enum.Font.Gotham
	policyBadge.TextSize = 11
	policyBadge.TextXAlignment = Enum.TextXAlignment.Right
	policyBadge.TextColor3 = COLOR_MUTED
	policyBadge.Text = "Direct Unlock Store"
	policyBadge.Parent = drawer
	self._policyBadge = policyBadge

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "ItemList"
	scroll.Position = UDim2.fromOffset(16, 86)
	scroll.Size = UDim2.new(1, -32, 1, -100)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.CanvasSize = UDim2.fromScale(0, 0)
	scroll.ScrollBarThickness = 6
	scroll.Parent = drawer
	self._listScroll = scroll

	local listLayout = Instance.new("UIListLayout")
	listLayout.Padding = UDim.new(0, 8)
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Parent = scroll

	self._janitor:Add(toggleBtn.Activated:Connect(function()
		if not self._lobbyAllowed then
			return
		end
		if self._isOpen then
			self:CloseDrawer()
		else
			self:OpenDrawer()
		end
	end))

	self._janitor:Add(tabArch.Activated:Connect(function()
		self._activeTab = "archetypes"
		self:_renderItems()
	end))

	self._janitor:Add(tabCosm.Activated:Connect(function()
		self._activeTab = "cosmetics"
		self:_renderItems()
	end))

	self:_renderItems()
end

function ShopAndLoadoutUI.OpenDrawer(self: ShopAndLoadoutUIInstance)
	if not self._lobbyAllowed then
		return
	end
	self._isOpen = true
	if self._onDrawerOpened then
		self._onDrawerOpened()
	end
	if self._drawer then
		self._drawer.Visible = true
	end
	self:_renderItems()
end

function ShopAndLoadoutUI.CloseDrawer(self: ShopAndLoadoutUIInstance)
	self._isOpen = false
	if self._drawer then
		self._drawer.Visible = false
	end
end

function ShopAndLoadoutUI.SetLobbyAllowed(self: ShopAndLoadoutUIInstance, allowed: boolean)
	self._lobbyAllowed = allowed
	if not allowed then
		self._isOpen = false
	end
	if self._toggleButton then
		self._toggleButton.Visible = allowed
	end
	if self._drawer then
		self._drawer.Visible = allowed and self._isOpen
	end
end

function ShopAndLoadoutUI.UpdateProfile(self: ShopAndLoadoutUIInstance, payload: any)
	if type(payload) ~= "table" then
		return
	end
	if type(payload.coins) == "number" then
		self._profile.coins = payload.coins
	end
	if type(payload.medals) == "number" then
		self._profile.medals = payload.medals
	end
	if type(payload.unlockedArchetypes) == "table" then
		self._profile.unlockedArchetypes = payload.unlockedArchetypes
	end
	if type(payload.equippedArchetype) == "string" then
		self._profile.equippedArchetype = payload.equippedArchetype
	end
	if type(payload.unlockedCosmetics) == "table" then
		self._profile.unlockedCosmetics = payload.unlockedCosmetics
	end
	if type(payload.equippedAura) == "string" then
		self._profile.equippedAura = payload.equippedAura
	end
	if type(payload.equippedFinishVfx) == "string" then
		self._profile.equippedFinishVfx = payload.equippedFinishVfx
	end
	self:_renderItems()
end

function ShopAndLoadoutUI.UpdatePolicyFlags(self: ShopAndLoadoutUIInstance, rawFlags: any)
	self._policyFlags = PolicyRules.NormalizeRawPolicy(rawFlags)
	self:_renderItems()
end

return ShopAndLoadoutUI
