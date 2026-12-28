--!strict
local tr = require(script.Parent.Language)
-- Lobby-Only Shop & Loadout Drawer UI (`CoreUISafeInsets`)
-- Auto-hides during COUNTDOWN / GO_LAUNCH / ACTIVE / BRAKE_COAST so race HUD stays 100% uncluttered.
-- Respects PolicyGuardService flags (hides any paid random item when ArePaidRandomItemsRestricted == true).

local GuiService = game:GetService("GuiService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local PolicyRules = require(ReplicatedStorage.Shared.MathCore.PolicyRules)
local ResponsiveUIScaler = require(script.Parent.ResponsiveUIScaler)
local UITheme = require(script.Parent.UITheme)

export type ProfileSyncState = {
	coins: number,
	medals: number,
	unlockedArchetypes: { [string]: boolean },
	equippedArchetype: string,
	unlockedCosmetics: { [string]: boolean },
	equippedAura: string,
	equippedFinishVfx: string,
	ownedGamePasses: { [string]: boolean },
	avatarDisplayMode: "NATIVE_AVATAR" | "CHARACTER_SKIN",
	equippedCompanionId: string?,
}

export type PurchaseCallback = (action: string, category: string, itemId: string) -> ()

local COLOR_DARK = UITheme.Colors.SurfaceDark
local COLOR_CARD = UITheme.Colors.SurfaceCard
local COLOR_COBALT = UITheme.Colors.PrimaryCobalt
local COLOR_GOLD = UITheme.Colors.AccentGold
local COLOR_GREEN = UITheme.Colors.PositiveGreen
local COLOR_CRIMSON = UITheme.Colors.AlertCrimson
local COLOR_MUTED = UITheme.Colors.MutedSlate
local COLOR_WHITE = UITheme.Colors.TextPrimary

local ShopAndLoadoutUI = {}
ShopAndLoadoutUI.__index = ShopAndLoadoutUI

export type ShopAndLoadoutUIInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_gui: ScreenGui?,
		_backdrop: TextButton?,
		_toggleButton: TextButton?,
		_closeButton: TextButton?,
		_walletLabel: TextLabel?,
		_drawer: Frame?,
		_listScroll: ScrollingFrame?,
		_tabArchBtn: TextButton?,
		_tabCosmBtn: TextButton?,
		_tabPassesBtn: TextButton?,
		_policyBadge: TextLabel?,
		_activeTab: "archetypes" | "cosmetics" | "passes",
		_statusMessage: string?,
		_statusToken: number,
		_isOpen: boolean,
		_dirty: boolean,
		_lobbyAllowed: boolean,
		_profile: ProfileSyncState,
		_policyFlags: PolicyRules.PolicyFlags,
		_onPurchaseAction: PurchaseCallback?,
		_onDrawerOpened: (() -> ())?,
	},
	ShopAndLoadoutUI
))

local function parseHex(hex: string): Color3
	return UITheme.ParseHex(hex, COLOR_COBALT)
end

function ShopAndLoadoutUI.new(): ShopAndLoadoutUIInstance
	return setmetatable({
		_janitor = Janitor.new(),
		_gui = nil :: ScreenGui?,
		_backdrop = nil :: TextButton?,
		_toggleButton = nil :: TextButton?,
		_closeButton = nil :: TextButton?,
		_walletLabel = nil :: TextLabel?,
		_drawer = nil :: Frame?,
		_listScroll = nil :: ScrollingFrame?,
		_tabArchBtn = nil :: TextButton?,
		_tabCosmBtn = nil :: TextButton?,
		_tabPassesBtn = nil :: TextButton?,
		_policyBadge = nil :: TextLabel?,
		_activeTab = "archetypes" :: "archetypes" | "cosmetics" | "passes",
		_statusMessage = nil :: string?,
		_statusToken = 0,
		_isOpen = false,
		_dirty = true,
		_lobbyAllowed = false,
		_profile = {
			coins = 0,
			medals = 0,
			unlockedArchetypes = { archetype_allrounder = true },
			equippedArchetype = "archetype_allrounder",
			unlockedCosmetics = { aura_cobalt_pulse = true, finish_classic_spark = true },
			equippedAura = "aura_cobalt_pulse",
			equippedFinishVfx = "finish_classic_spark",
			ownedGamePasses = {},
			avatarDisplayMode = "NATIVE_AVATAR" :: "NATIVE_AVATAR" | "CHARACTER_SKIN",
			equippedCompanionId = nil :: string?,
		},
		_policyFlags = PolicyRules.ConservativeFallback(),
		_onPurchaseAction = nil :: PurchaseCallback?,
		_onDrawerOpened = nil :: (() -> ())?,
	}, ShopAndLoadoutUI)
end

function ShopAndLoadoutUI._showInlineStatus(self: ShopAndLoadoutUIInstance, msg: string)
	self._statusToken += 1
	local token = self._statusToken
	self._statusMessage = msg
	self:_updatePolicyBadge()
	task.delay(4.0, function()
		if self._statusToken == token then
			self._statusMessage = nil
			self:_updatePolicyBadge()
		end
	end)
end

function ShopAndLoadoutUI._updatePolicyBadge(self: ShopAndLoadoutUIInstance)
	local badge = self._policyBadge
	if not badge then
		return
	end
	if self._statusMessage ~= nil then
		badge.Text = self._statusMessage
		badge.TextColor3 = COLOR_GOLD
		return
	end
	badge.TextColor3 = COLOR_MUTED
	local allowedPasses =
		PolicyRules.FilterOffers(ActiveProfile.monetizationCatalog.gamePasses, self._policyFlags)
	badge.Text = if self._policyFlags.ArePaidRandomItemsRestricted
		then string.format(
			"Direct Unlock Store (Policy Guard Active | %d Direct Passes)",
			#allowedPasses
		)
		else string.format("Direct Unlock Store (%d Passes)", #allowedPasses)
end

function ShopAndLoadoutUI._renderItems(self: ShopAndLoadoutUIInstance)
	local scroll = self._listScroll
	if not scroll then
		return
	end
	self._dirty = false

	for _, child in ipairs(scroll:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	if self._tabArchBtn and self._tabCosmBtn and self._tabPassesBtn then
		self._tabArchBtn.BackgroundColor3 = if self._activeTab == "archetypes"
			then COLOR_COBALT
			else COLOR_CARD
		self._tabCosmBtn.BackgroundColor3 = if self._activeTab == "cosmetics"
			then COLOR_COBALT
			else COLOR_CARD
		self._tabPassesBtn.BackgroundColor3 = if self._activeTab == "passes"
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

	self:_updatePolicyBadge()

	local order = 1
	if self._activeTab == "archetypes" then
		-- Compact Avatar Display Mode toggle strip (NATIVE_AVATAR <-> CHARACTER_SKIN)
		local modeBar = Instance.new("Frame")
		modeBar.Name = "AvatarModeBar"
		modeBar.Size = UDim2.new(1, -12, 0, 36)
		modeBar.BackgroundColor3 = COLOR_CARD
		modeBar.LayoutOrder = 0
		modeBar.Parent = scroll

		local mbCorner = Instance.new("UICorner")
		mbCorner.CornerRadius = UDim.new(0, 8)
		mbCorner.Parent = modeBar

		local modeHint = Instance.new("TextLabel")
		modeHint.BackgroundTransparency = 1
		modeHint.Position = UDim2.fromOffset(12, 0)
		modeHint.Size = UDim2.new(0.46, 0, 1, 0)
		modeHint.Font = Enum.Font.GothamBold
		modeHint.TextSize = 11
		modeHint.TextXAlignment = Enum.TextXAlignment.Left
		modeHint.TextColor3 = Color3.fromRGB(210, 224, 242)
		modeHint.Text = "RACE APPEARANCE (COSMETIC ONLY)"
		modeHint.Parent = modeBar

		local isNative = (self._profile.avatarDisplayMode ~= "CHARACTER_SKIN")
		local modeToggle = Instance.new("TextButton")
		modeToggle.Name = "AvatarModeToggleBtn"
		modeToggle.AnchorPoint = Vector2.new(1, 0.5)
		modeToggle.Position = UDim2.new(1, -8, 0.5, 0)
		modeToggle.Size = UDim2.fromOffset(214, 26)
		modeToggle.Font = Enum.Font.GothamBlack
		modeToggle.TextSize = 11
		modeToggle.Selectable = true
		modeToggle.Text = if isNative then "RACE AS: MY ROBLOX AVATAR" else "RACE AS: EXOSUIT SKIN"
		modeToggle.BackgroundColor3 = if isNative then COLOR_COBALT else COLOR_GOLD
		modeToggle.TextColor3 = if isNative
			then Color3.fromRGB(255, 255, 255)
			else Color3.fromRGB(16, 22, 34)
		modeToggle.Parent = modeBar

		local mtCorner = Instance.new("UICorner")
		mtCorner.CornerRadius = UDim.new(0, 6)
		mtCorner.Parent = modeToggle

		modeToggle.Activated:Connect(function()
			local nextMode = if isNative then "CHARACTER_SKIN" else "NATIVE_AVATAR"
			if self._onPurchaseAction then
				self._onPurchaseAction("set_avatar_mode", "avatar", nextMode)
			end
		end)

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
			local isMiniEquipped = self._profile.equippedCompanionId == arch.id

			local btn = Instance.new("TextButton")
			btn.Name = "EquipOrUnlockBtn"
			btn.AnchorPoint = Vector2.new(1, 0)
			btn.Position = if isOwned then UDim2.new(1, -10, 0, 8) else UDim2.new(1, -10, 0, 23)
			btn.Size = if isOwned then UDim2.fromOffset(118, 30) else UDim2.fromOffset(118, 36)
			btn.Font = Enum.Font.GothamBlack
			btn.TextSize = 12
			btn.TextColor3 = Color3.fromRGB(255, 255, 255)
			btn.Selectable = true
			btn.Parent = card

			local btnCorner = Instance.new("UICorner")
			btnCorner.CornerRadius = UDim.new(0, 8)
			btnCorner.Parent = btn

			if isEquipped then
				btn.Text = tr("EQUIPPED")
				btn.BackgroundColor3 = COLOR_GREEN
			elseif isOwned then
				btn.Text = tr("EQUIP")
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

			if isOwned then
				local miniBtn = Instance.new("TextButton")
				miniBtn.Name = "MiniCompanionBtn"
				miniBtn.AnchorPoint = Vector2.new(1, 1)
				miniBtn.Position = UDim2.new(1, -10, 1, -8)
				miniBtn.Size = UDim2.fromOffset(118, 26)
				miniBtn.Font = Enum.Font.GothamBlack
				miniBtn.TextSize = 11
				miniBtn.Selectable = true
				miniBtn.Text = if isMiniEquipped then "MINI: ON" else "MINI: OFF"
				miniBtn.BackgroundColor3 = if isMiniEquipped then COLOR_GREEN else COLOR_DARK
				miniBtn.TextColor3 = if isMiniEquipped
					then Color3.fromRGB(16, 22, 34)
					else Color3.fromRGB(210, 232, 255)
				miniBtn.Parent = card

				local mcCorner = Instance.new("UICorner")
				mcCorner.CornerRadius = UDim.new(0, 6)
				mcCorner.Parent = miniBtn

				local mcStroke = Instance.new("UIStroke")
				mcStroke.Color = if isMiniEquipped then COLOR_GREEN else COLOR_COBALT
				mcStroke.Thickness = 1.5
				mcStroke.Parent = miniBtn

				miniBtn.Activated:Connect(function()
					if self._onPurchaseAction then
						local nextTarget = if isMiniEquipped then "" else arch.id
						self._onPurchaseAction("set_companion", "companion", nextTarget)
					end
				end)
			end
		end
	elseif self._activeTab == "cosmetics" then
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
			btn.Selectable = true
			btn.Parent = card

			local btnCorner = Instance.new("UICorner")
			btnCorner.CornerRadius = UDim.new(0, 8)
			btnCorner.Parent = btn

			if isEquipped then
				btn.Text = tr("EQUIPPED")
				btn.BackgroundColor3 = COLOR_GREEN
			elseif isOwned then
				btn.Text = tr("EQUIP")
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
	else
		-- TASK-041 [P1-1]: PASSES & HYPE Monetization Tab (filtered through PolicyRules.FilterOffers)
		local filteredPasses = PolicyRules.FilterOffers(
			ActiveProfile.monetizationCatalog.gamePasses,
			self._policyFlags
		)
		local filteredProducts = PolicyRules.FilterOffers(
			ActiveProfile.monetizationCatalog.devProducts,
			self._policyFlags
		)

		for _, gp in ipairs(filteredPasses) do
			local card = Instance.new("Frame")
			card.Name = "Card_" .. gp.id
			card.Size = UDim2.new(1, -12, 0, 64)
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
			swatch.BackgroundColor3 = COLOR_GOLD
			swatch.BorderSizePixel = 0
			swatch.Parent = card

			local title = Instance.new("TextLabel")
			title.BackgroundTransparency = 1
			title.Position = UDim2.fromOffset(22, 8)
			title.Size = UDim2.new(0.64, 0, 0, 22)
			title.Font = Enum.Font.GothamBlack
			title.TextSize = 14
			title.TextXAlignment = Enum.TextXAlignment.Left
			title.TextColor3 = Color3.fromRGB(255, 255, 255)
			title.Text = gp.displayName
			title.Parent = card

			local sub = Instance.new("TextLabel")
			sub.BackgroundTransparency = 1
			sub.Position = UDim2.fromOffset(22, 32)
			sub.Size = UDim2.new(0.64, 0, 0, 20)
			sub.Font = Enum.Font.Gotham
			sub.TextSize = 11
			sub.TextXAlignment = Enum.TextXAlignment.Left
			sub.TextColor3 = COLOR_MUTED
			sub.Text = if gp.coinEarnBonusPct > 0
				then string.format(
					"GamePass — Permanent +%d%% Apex Coin Earn Bonus (Cosmetic/Progress Only)",
					gp.coinEarnBonusPct
				)
				else "GamePass — Permanent Direct Unlock (Zero P2W in Ranked)"
			sub.Parent = card

			local isOwned = self._profile.ownedGamePasses[gp.id] == true
			local btn = Instance.new("TextButton")
			btn.Name = "BuyPass_" .. gp.id
			btn.AnchorPoint = Vector2.new(1, 0.5)
			btn.Position = UDim2.new(1, -10, 0.5, 0)
			btn.Size = UDim2.fromOffset(118, 36)
			btn.Font = Enum.Font.GothamBlack
			btn.TextSize = 12
			btn.Selectable = true
			btn.Parent = card

			local btnCorner = Instance.new("UICorner")
			btnCorner.CornerRadius = UDim.new(0, 8)
			btnCorner.Parent = btn

			if isOwned then
				btn.Text = tr("OWNED")
				btn.BackgroundColor3 = COLOR_GREEN
				btn.TextColor3 = COLOR_DARK
				btn.Active = false
			else
				btn.Text = string.format("%d R$", gp.robuxPrice)
				btn.BackgroundColor3 = COLOR_GOLD
				btn.TextColor3 = COLOR_DARK
				btn.Active = true
				btn.Activated:Connect(function()
					local lp = Players.LocalPlayer
					if gp.robloxAssetId > 0 and lp then
						pcall(function()
							MarketplaceService:PromptGamePassPurchase(lp, gp.robloxAssetId)
						end)
					else
						self:_showInlineStatus("DEV CATALOG ITEM (ID NOT PUBLISHED YET)")
					end
				end)
			end
		end

		for _, dp in ipairs(filteredProducts) do
			local card = Instance.new("Frame")
			card.Name = "Card_" .. dp.id
			card.Size = UDim2.new(1, -12, 0, 64)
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
			swatch.BackgroundColor3 = COLOR_COBALT
			swatch.BorderSizePixel = 0
			swatch.Parent = card

			local title = Instance.new("TextLabel")
			title.BackgroundTransparency = 1
			title.Position = UDim2.fromOffset(22, 8)
			title.Size = UDim2.new(0.64, 0, 0, 22)
			title.Font = Enum.Font.GothamBlack
			title.TextSize = 14
			title.TextXAlignment = Enum.TextXAlignment.Left
			title.TextColor3 = Color3.fromRGB(255, 255, 255)
			title.Text = dp.displayName
			title.Parent = card

			local sub = Instance.new("TextLabel")
			sub.BackgroundTransparency = 1
			sub.Position = UDim2.fromOffset(22, 32)
			sub.Size = UDim2.new(0.64, 0, 0, 20)
			sub.Font = Enum.Font.Gotham
			sub.TextSize = 11
			sub.TextXAlignment = Enum.TextXAlignment.Left
			sub.TextColor3 = COLOR_MUTED
			sub.Text = if dp.rewardCoins > 0
				then string.format(
					"DevProduct — Instant +%d Apex Coins (Direct Purchase)",
					dp.rewardCoins
				)
				else string.format(
					"Server Hype — +%d%% Coins for Everyone in Server (15 Min)!",
					ActiveProfile.session.serverHypeCoinBonusPct
				)
			sub.Parent = card

			local btn = Instance.new("TextButton")
			btn.Name = "BuyProduct_" .. dp.id
			btn.AnchorPoint = Vector2.new(1, 0.5)
			btn.Position = UDim2.new(1, -10, 0.5, 0)
			btn.Size = UDim2.fromOffset(118, 36)
			btn.BackgroundColor3 = COLOR_COBALT
			btn.Font = Enum.Font.GothamBlack
			btn.TextSize = 12
			btn.TextColor3 = Color3.fromRGB(255, 255, 255)
			btn.Text = string.format("%d R$", dp.robuxPrice)
			btn.Selectable = true
			btn.Parent = card

			local btnCorner = Instance.new("UICorner")
			btnCorner.CornerRadius = UDim.new(0, 8)
			btnCorner.Parent = btn

			btn.Activated:Connect(function()
				local lp = Players.LocalPlayer
				if dp.robloxProductId > 0 and lp then
					pcall(function()
						MarketplaceService:PromptProductPurchase(lp, dp.robloxProductId)
					end)
				else
					self:_showInlineStatus("DEV CATALOG ITEM (ID NOT PUBLISHED YET)")
				end
			end)
		end
	end
end

function ShopAndLoadoutUI.Init(
	self: ShopAndLoadoutUIInstance,
	dock: Frame,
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
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 30
	gui.Parent = playerGui
	self._janitor:Add(gui, "Destroy")
	self._gui = gui

	-- Compact Lobby Toggle Button (Bottom-Left Safe Area, 100% clear of top-left CoreGui/Chat!)
	local toggleBtn = Instance.new("TextButton")
	toggleBtn.Name = "ShopToggleButton"
	toggleBtn.Visible = false
	toggleBtn.LayoutOrder = 3
	toggleBtn.Size = UDim2.fromOffset(152, 38)
	toggleBtn.BackgroundColor3 = COLOR_COBALT
	toggleBtn.Font = Enum.Font.GothamBlack
	toggleBtn.TextSize = 13
	toggleBtn.TextColor3 = COLOR_WHITE
	toggleBtn.Text = tr("LOADOUT & SHOP")
	toggleBtn.Selectable = true
	toggleBtn.ZIndex = 1
	toggleBtn.Parent = dock
	self._janitor:Add(toggleBtn, "Destroy")
	self._toggleButton = toggleBtn

	local tCorner = Instance.new("UICorner")
	tCorner.CornerRadius = UDim.new(0, 10)
	tCorner.Parent = toggleBtn

	-- Dimmed Click-Outside Scrim Backdrop (dismisses drawer on outside tap/click)
	local backdrop = Instance.new("TextButton")
	backdrop.Name = "ModalBackdrop"
	backdrop.AnchorPoint = Vector2.new(0.5, 0.5)
	backdrop.Position = UDim2.fromScale(0.5, 0.5)
	backdrop.Size = UDim2.fromScale(1.2, 1.2)
	backdrop.BackgroundColor3 = Color3.fromRGB(6, 10, 18)
	backdrop.BackgroundTransparency = 0.42
	backdrop.BorderSizePixel = 0
	backdrop.Text = ""
	backdrop.AutoButtonColor = false
	backdrop.Selectable = false
	backdrop.Visible = false
	backdrop.ZIndex = 5
	backdrop.Parent = gui
	self._backdrop = backdrop

	-- Main Drawer Panel
	local drawer = Instance.new("Frame")
	drawer.Name = "ShopDrawer"
	drawer.AnchorPoint = Vector2.new(0.5, 0.5)
	drawer.Position = UDim2.fromScale(0.5, 0.54)
	drawer.Size = UDim2.new(0.76, 0, 0.72, 0)
	drawer.BackgroundColor3 = COLOR_DARK
	drawer.BackgroundTransparency = 0.06
	drawer.Active = true
	drawer.Visible = false
	drawer.ZIndex = 10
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
	header.Size = UDim2.new(0.48, 0, 0, 26)
	header.Font = Enum.Font.GothamBlack
	header.TextSize = 18
	header.TextXAlignment = Enum.TextXAlignment.Left
	header.TextColor3 = COLOR_WHITE
	header.Text = tr("APEX LOADOUT & COSMETICS")
	header.Parent = drawer

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseButton"
	closeBtn.AnchorPoint = Vector2.new(1, 0)
	closeBtn.Position = UDim2.new(1, -12, 0, 10)
	closeBtn.Size = UDim2.fromOffset(30, 30)
	closeBtn.BackgroundColor3 = COLOR_CRIMSON
	closeBtn.Font = Enum.Font.GothamBlack
	closeBtn.TextSize = 14
	closeBtn.TextColor3 = COLOR_WHITE
	closeBtn.Text = "X"
	closeBtn.Selectable = true
	closeBtn.Parent = drawer
	self._closeButton = closeBtn

	local closeCorner = Instance.new("UICorner")
	closeCorner.CornerRadius = UDim.new(0, 8)
	closeCorner.Parent = closeBtn

	local wallet = Instance.new("TextLabel")
	wallet.Name = "WalletLabel"
	wallet.BackgroundTransparency = 1
	wallet.AnchorPoint = Vector2.new(1, 0)
	wallet.Position = UDim2.new(1, -50, 0, 13)
	wallet.Size = UDim2.new(0.42, 0, 0, 22)
	wallet.Font = Enum.Font.GothamBold
	wallet.TextSize = 14
	wallet.TextXAlignment = Enum.TextXAlignment.Right
	wallet.TextColor3 = COLOR_GOLD
	wallet.Text = "0 Apex Coins  |  0 Apex Medals"
	wallet.Parent = drawer
	self._walletLabel = wallet

	-- Tabs (ARCHETYPES (7) | AURAS & FINISH | PASSES & HYPE)
	local tabArch = Instance.new("TextButton")
	tabArch.Name = "TabArchetypes"
	tabArch.Position = UDim2.fromOffset(16, 44)
	tabArch.Size = UDim2.fromOffset(132, 30)
	tabArch.BackgroundColor3 = COLOR_COBALT
	tabArch.Font = Enum.Font.GothamBlack
	tabArch.TextSize = 12
	tabArch.TextColor3 = Color3.fromRGB(255, 255, 255)
	tabArch.Text = tr("ARCHETYPES (7)")
	tabArch.Selectable = true
	tabArch.Parent = drawer
	self._tabArchBtn = tabArch

	local taCorner = Instance.new("UICorner")
	taCorner.CornerRadius = UDim.new(0, 8)
	taCorner.Parent = tabArch

	local tabCosm = Instance.new("TextButton")
	tabCosm.Name = "TabCosmetics"
	tabCosm.Position = UDim2.fromOffset(154, 44)
	tabCosm.Size = UDim2.fromOffset(134, 30)
	tabCosm.BackgroundColor3 = COLOR_CARD
	tabCosm.Font = Enum.Font.GothamBlack
	tabCosm.TextSize = 12
	tabCosm.TextColor3 = Color3.fromRGB(255, 255, 255)
	tabCosm.Text = tr("AURAS & FINISH")
	tabCosm.Selectable = true
	tabCosm.Parent = drawer
	self._tabCosmBtn = tabCosm

	local tcCorner = Instance.new("UICorner")
	tcCorner.CornerRadius = UDim.new(0, 8)
	tcCorner.Parent = tabCosm

	local tabPasses = Instance.new("TextButton")
	tabPasses.Name = "TabPasses"
	tabPasses.Position = UDim2.fromOffset(294, 44)
	tabPasses.Size = UDim2.fromOffset(134, 30)
	tabPasses.BackgroundColor3 = COLOR_CARD
	tabPasses.Font = Enum.Font.GothamBlack
	tabPasses.TextSize = 12
	tabPasses.TextColor3 = Color3.fromRGB(255, 255, 255)
	tabPasses.Text = tr("PASSES & HYPE")
	tabPasses.Selectable = true
	tabPasses.Parent = drawer
	self._tabPassesBtn = tabPasses

	local tpCorner = Instance.new("UICorner")
	tpCorner.CornerRadius = UDim.new(0, 8)
	tpCorner.Parent = tabPasses

	local policyBadge = Instance.new("TextLabel")
	policyBadge.Name = "PolicyStatusLabel"
	policyBadge.BackgroundTransparency = 1
	policyBadge.Position = UDim2.fromOffset(16, 78)
	policyBadge.Size = UDim2.new(1, -32, 0, 18)
	policyBadge.Font = Enum.Font.GothamBold
	policyBadge.TextSize = 11
	policyBadge.TextXAlignment = Enum.TextXAlignment.Left
	policyBadge.TextColor3 = COLOR_MUTED
	policyBadge.Text = "Direct Unlock Store"
	policyBadge.Parent = drawer
	self._policyBadge = policyBadge

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "ItemList"
	scroll.Position = UDim2.fromOffset(16, 100)
	scroll.Size = UDim2.new(1, -32, 1, -112)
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

	self._janitor:Add(closeBtn.Activated:Connect(function()
		self:CloseDrawer()
	end))

	self._janitor:Add(backdrop.Activated:Connect(function()
		self:CloseDrawer()
	end))

	self._janitor:Add(
		UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
			if not self._isOpen then
				return
			end
			local kc = input.KeyCode
			if
				kc == Enum.KeyCode.Escape
				or (
					kc == Enum.KeyCode.ButtonB
					and not gameProcessed
					and UserInputService:GetFocusedTextBox() == nil
				)
			then
				self:CloseDrawer()
			end
		end)
	)

	self._janitor:Add(tabArch.Activated:Connect(function()
		self._activeTab = "archetypes"
		self:_renderItems()
	end))

	self._janitor:Add(tabCosm.Activated:Connect(function()
		self._activeTab = "cosmetics"
		self:_renderItems()
	end))

	self._janitor:Add(tabPasses.Activated:Connect(function()
		self._activeTab = "passes"
		self:_renderItems()
	end))

	self._janitor:Add(ResponsiveUIScaler.Attach(gui))
	self._dirty = true
	self:_updatePolicyBadge()
end

function ShopAndLoadoutUI.IsOpen(self: ShopAndLoadoutUIInstance): boolean
	return self._isOpen
end

function ShopAndLoadoutUI.OpenDrawer(self: ShopAndLoadoutUIInstance)
	if not self._lobbyAllowed then
		return
	end
	self._isOpen = true
	if self._onDrawerOpened then
		self._onDrawerOpened()
	end
	if self._backdrop then
		self._backdrop.Visible = true
	end
	if self._drawer then
		self._drawer.Visible = true
	end
	if self._dirty then
		self:_renderItems()
	end
	if UserInputService.GamepadEnabled and self._tabArchBtn then
		GuiService.SelectedObject = self._tabArchBtn
	end
end

function ShopAndLoadoutUI.CloseDrawer(self: ShopAndLoadoutUIInstance)
	self._isOpen = false
	if self._backdrop then
		self._backdrop.Visible = false
	end
	if self._drawer then
		self._drawer.Visible = false
		local sel = GuiService.SelectedObject
		if sel and sel:IsDescendantOf(self._drawer) then
			GuiService.SelectedObject = nil
		end
	end
end

function ShopAndLoadoutUI.SetLobbyAllowed(self: ShopAndLoadoutUIInstance, allowed: boolean)
	self._lobbyAllowed = allowed
	if not allowed then
		self:CloseDrawer()
	end
	if self._toggleButton then
		self._toggleButton.Visible = allowed
	end
	if self._backdrop then
		self._backdrop.Visible = allowed and self._isOpen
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
	if type(payload.ownedGamePasses) == "table" then
		self._profile.ownedGamePasses = payload.ownedGamePasses
	end
	if
		payload.avatarDisplayMode == "NATIVE_AVATAR"
		or payload.avatarDisplayMode == "CHARACTER_SKIN"
	then
		self._profile.avatarDisplayMode = payload.avatarDisplayMode
	end
	if type(payload.equippedCompanionId) == "string" and #payload.equippedCompanionId > 0 then
		self._profile.equippedCompanionId = payload.equippedCompanionId
	else
		self._profile.equippedCompanionId = nil
	end
	if self._walletLabel then
		self._walletLabel.Text = string.format(
			"%d Apex Coins  |  %d Apex Medals",
			self._profile.coins,
			self._profile.medals
		)
	end
	if self._isOpen then
		self:_renderItems()
	else
		self._dirty = true
	end
end

function ShopAndLoadoutUI.UpdatePolicyFlags(self: ShopAndLoadoutUIInstance, rawFlags: any)
	self._policyFlags = PolicyRules.NormalizeRawPolicy(rawFlags)
	self:_updatePolicyBadge()
	if self._isOpen then
		self:_renderItems()
	else
		self._dirty = true
	end
end

function ShopAndLoadoutUI.Destroy(self: ShopAndLoadoutUIInstance)
	self:CloseDrawer()
	self._janitor:Cleanup()
end

return ShopAndLoadoutUI
