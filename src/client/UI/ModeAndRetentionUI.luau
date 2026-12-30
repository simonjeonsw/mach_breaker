--!strict
local tr = require(script.Parent.Language)
-- Lobby Mode Switcher, Daily 3-Quest / 7-Day Streak Drawer, Spectator Cheer-Pick & Server Broadcast Banner
-- Uses CoreUISafeInsets and auto-hides non-essential drawers during active racing.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Catalog = require(ReplicatedStorage.Shared.Events.EventCatalog)
local UserInputService = game:GetService("UserInputService")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local ResponsiveUIScaler = require(script.Parent.ResponsiveUIScaler)
local TournamentBracket = require(ReplicatedStorage.Shared.MathCore.TournamentBracket)
local UITheme = require(script.Parent.UITheme)

export type ModeAndRetentionCallbacks = {
	onSelectMode: (modeId: string) -> (),
	onSelectEvent: (eventId: string) -> (),
	onClaimQuest: (questId: string) -> (),
	onCheerPick: (contestantId: string) -> (),
	onCycleSpectator: (delta: number) -> (),
	onDailyDrawerOpened: (() -> ())?,
}

local COLOR_DARK = UITheme.Colors.SurfaceDark
local COLOR_CARD = UITheme.Colors.SurfaceCard
local COLOR_COBALT = UITheme.Colors.PrimaryCobalt
local COLOR_GOLD = UITheme.Colors.AccentGold
local COLOR_GREEN = UITheme.Colors.PositiveGreen
local COLOR_CRIMSON = UITheme.Colors.AlertCrimson
local COLOR_MUTED = UITheme.Colors.MutedSlate
local COLOR_WHITE = UITheme.Colors.TextPrimary

local MODE_SPECS = {
	{ id = "CASUAL_HEAT", label = tr("CASUAL 8P") },
	{ id = "KNOCKOUT_TOURNAMENT", label = tr("KNOCKOUT CUP") },
	{ id = "RANKED_TIMETRIAL", label = tr("RANKED GHOST") },
}

local EVENT_SPECS: { { id: string, label: string } } = {}
for _, id in Catalog.enabled do
	table.insert(EVENT_SPECS, {
		id = id,
		label = tr(
			if #Catalog.enabled > 3 then Catalog.packs[id].short else Catalog.packs[id].label
		),
	})
end

local ModeAndRetentionUI = {}
ModeAndRetentionUI.__index = ModeAndRetentionUI

export type ModeAndRetentionUIInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_gui: ScreenGui?,
		_modeBar: Frame?,
		_modeButtons: { [string]: TextButton },
		_eventBar: ScrollingFrame?,
		_eventButtons: { [string]: TextButton },
		_cupLabel: TextLabel?,
		_queuedBadge: TextLabel?,
		_walletPill: Frame?,
		_walletText: TextLabel?,
		_dailyBackdrop: TextButton?,
		_dailyToggleBtn: TextButton?,
		_dailyCloseBtn: TextButton?,
		_dailyDrawer: Frame?,
		_streakLabel: TextLabel?,
		_questList: Frame?,
		_spectatorPanel: Frame?,
		_spectatorTargetLabel: TextLabel?,
		_cheerHeader: TextLabel?,
		_cheerKey: string,
		_cheerList: Frame?,
		_broadcastBanner: Frame?,
		_broadcastTitle: TextLabel?,
		_broadcastSub: TextLabel?,
		_broadcastToken: number,
		_lobbyAllowed: boolean,
		_isQueueBoarded: boolean,
		_verdictOpen: boolean,
		_dailyOpen: boolean,
		_dailyDirty: boolean,
		_activeMode: string,
		_selectedEventId: string,
		_coins: number,
		_medals: number,
		_dailyStreak: number,
		_dailyQuests: { [string]: { progress: number, claimed: boolean } },
		_callbacks: ModeAndRetentionCallbacks?,
	},
	ModeAndRetentionUI
))

function ModeAndRetentionUI.new(): ModeAndRetentionUIInstance
	return setmetatable({
		_janitor = Janitor.new(),
		_gui = nil :: ScreenGui?,
		_modeBar = nil :: Frame?,
		_modeButtons = {} :: { [string]: TextButton },
		_eventBar = nil :: ScrollingFrame?,
		_eventButtons = {} :: { [string]: TextButton },
		_cupLabel = nil :: TextLabel?,
		_queuedBadge = nil :: TextLabel?,
		_walletPill = nil :: Frame?,
		_walletText = nil :: TextLabel?,
		_dailyBackdrop = nil :: TextButton?,
		_dailyToggleBtn = nil :: TextButton?,
		_dailyCloseBtn = nil :: TextButton?,
		_dailyDrawer = nil :: Frame?,
		_streakLabel = nil :: TextLabel?,
		_questList = nil :: Frame?,
		_spectatorPanel = nil :: Frame?,
		_spectatorTargetLabel = nil :: TextLabel?,
		_cheerHeader = nil :: TextLabel?,
		_cheerKey = "",
		_cheerList = nil :: Frame?,
		_broadcastBanner = nil :: Frame?,
		_broadcastTitle = nil :: TextLabel?,
		_broadcastSub = nil :: TextLabel?,
		_broadcastToken = 0,
		_lobbyAllowed = false,
		_isQueueBoarded = false,
		_verdictOpen = false,
		_dailyOpen = false,
		_dailyDirty = true,
		_activeMode = "CASUAL_HEAT",
		_selectedEventId = Catalog.defaultId,
		_coins = 0,
		_medals = 0,
		_dailyStreak = 1,
		_dailyQuests = {} :: { [string]: { progress: number, claimed: boolean } },
		_callbacks = nil :: ModeAndRetentionCallbacks?,
	}, ModeAndRetentionUI)
end

function ModeAndRetentionUI._renderModeButtons(self: ModeAndRetentionUIInstance)
	for modeId, btn in pairs(self._modeButtons) do
		btn.BackgroundColor3 = if modeId == self._activeMode then COLOR_GOLD else COLOR_CARD
		btn.TextColor3 = if modeId == self._activeMode
			then COLOR_DARK
			else Color3.fromRGB(235, 240, 250)
	end
	local isCup = self._activeMode == "FRIENDLY_SERIES"
		or self._activeMode == "GRAND_PRIX"
		or (self._activeMode == "KNOCKOUT_TOURNAMENT")
	for eventId, btn in pairs(self._eventButtons) do
		btn.Visible = not isCup
		btn.BackgroundColor3 = if eventId == self._selectedEventId then COLOR_COBALT else COLOR_CARD
		btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	end
	if self._eventBar and #EVENT_SPECS > 5 then
		self._eventBar.CanvasSize = UDim2.fromOffset(if isCup then 0 else #EVENT_SPECS * 79 - 6, 0)
		self._eventBar.ScrollingEnabled = not isCup
		if isCup then
			self._eventBar.CanvasPosition = Vector2.zero
		end
	end
	if self._cupLabel then
		self._cupLabel.Text = if self._activeMode == "GRAND_PRIX"
			then tr("5 EVENTS • EQUAL STATS • NO RETRIES")
			elseif self._activeMode == "FRIENDLY_SERIES" then string.format(
				tr("NO CUTS  •  %d EVENTS  •  TOTAL POINTS"),
				Catalog.friendlyCount
			)
			else string.format(
				tr("KNOCKOUT CUP  •  %d ROUNDS"),
				#ActiveProfile.tournamentConfig.rounds
			)
		self._cupLabel.Visible = isCup
	end
end

function ModeAndRetentionUI._renderDailyDrawer(self: ModeAndRetentionUIInstance)
	self._dailyDirty = false
	if self._streakLabel then
		local rewards = ActiveProfile.dailyRetentionConfig.streakRewardsCoins
		local dayIdx = math.clamp(self._dailyStreak, 1, #rewards)
		self._streakLabel.Text = string.format(
			tr("7-DAY STREAK: DAY %d / %d  (Today: +%d Apex Coins)"),
			dayIdx,
			#rewards,
			rewards[dayIdx] or 100
		)
	end

	local list = self._questList
	if not list then
		return
	end
	for _, child in ipairs(list:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	for idx, spec in ipairs(ActiveProfile.dailyRetentionConfig.dailyQuests) do
		local qState = self._dailyQuests[spec.id] or { progress = 0, claimed = false }
		local card = Instance.new("Frame")
		card.Name = "Quest_" .. spec.id
		card.Size = UDim2.new(1, 0, 0, 56)
		card.BackgroundColor3 = COLOR_CARD
		card.LayoutOrder = idx
		card.Parent = list

		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 8)
		corner.Parent = card

		local title = Instance.new("TextLabel")
		title.BackgroundTransparency = 1
		title.Position = UDim2.fromOffset(12, 6)
		title.Size = UDim2.new(0.62, 0, 0, 22)
		title.Font = Enum.Font.GothamBlack
		title.TextSize = 13
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.TextColor3 = Color3.fromRGB(255, 255, 255)
		title.Text = tr(spec.displayName)
		title.Parent = card

		local prog = Instance.new("TextLabel")
		prog.BackgroundTransparency = 1
		prog.Position = UDim2.fromOffset(12, 28)
		prog.Size = UDim2.new(0.62, 0, 0, 20)
		prog.Font = Enum.Font.Gotham
		prog.TextSize = 12
		prog.TextXAlignment = Enum.TextXAlignment.Left
		prog.TextColor3 = COLOR_GOLD
		prog.Text = string.format(
			tr("Progress: %d / %d  |  +%d Apex Coins"),
			math.min(qState.progress, spec.target),
			spec.target,
			spec.rewardCoins
		)
		prog.Parent = card

		local btn = Instance.new("TextButton")
		btn.AnchorPoint = Vector2.new(1, 0.5)
		btn.Position = UDim2.new(1, -10, 0.5, 0)
		btn.Size = UDim2.fromOffset(104, 34)
		btn.Font = Enum.Font.GothamBlack
		btn.TextSize = 12
		btn.Selectable = true
		btn.Parent = card

		local bCorner = Instance.new("UICorner")
		bCorner.CornerRadius = UDim.new(0, 8)
		bCorner.Parent = btn

		if qState.claimed then
			btn.Text = tr("CLAIMED")
			btn.BackgroundColor3 = COLOR_MUTED
			btn.TextColor3 = COLOR_DARK
		elseif qState.progress >= spec.target then
			btn.Text = string.format(tr("CLAIM +%d"), spec.rewardCoins)
			btn.BackgroundColor3 = COLOR_GREEN
			btn.TextColor3 = COLOR_DARK
			btn.Activated:Connect(function()
				if self._callbacks then
					self._callbacks.onClaimQuest(spec.id)
				end
			end)
		else
			btn.Text = tr("IN PROGRESS")
			btn.BackgroundColor3 = COLOR_DARK
			btn.TextColor3 = COLOR_MUTED
		end
	end
end

function ModeAndRetentionUI.Init(
	self: ModeAndRetentionUIInstance,
	dock: Frame,
	callbacks: ModeAndRetentionCallbacks
)
	self._callbacks = callbacks
	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return
	end
	local playerGui = localPlayer:WaitForChild("PlayerGui", 10)
	if not playerGui then
		return
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "HyperStrideRetentionUI"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 28
	gui.Parent = playerGui
	self._janitor:Add(gui, "Destroy")
	self._gui = gui

	-- 1. Lobby Mode Switcher Bar (hidden in Lobby — modes are chosen via physical Hyperloop Launch Pods!)
	local modeBar = Instance.new("Frame")
	modeBar.Name = "LobbyModeBar"
	modeBar.AnchorPoint = Vector2.new(0.5, 0)
	modeBar.Position = UDim2.new(0.5, 0, 0, 76)
	modeBar.Size = UDim2.fromOffset(396, 34)
	modeBar.BackgroundColor3 = COLOR_DARK
	modeBar.BackgroundTransparency = 0.2
	modeBar.Visible = false
	modeBar.Parent = gui
	self._modeBar = modeBar

	local mbCorner = Instance.new("UICorner")
	mbCorner.CornerRadius = UDim.new(0, 10)
	mbCorner.Parent = modeBar

	local mbLayout = Instance.new("UIListLayout")
	mbLayout.SortOrder = Enum.SortOrder.LayoutOrder
	mbLayout.FillDirection = Enum.FillDirection.Horizontal
	mbLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	mbLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	mbLayout.Padding = UDim.new(0, 6)
	mbLayout.Parent = modeBar

	for idx, spec in ipairs(MODE_SPECS) do
		local btn = Instance.new("TextButton")
		btn.Name = "Mode_" .. spec.id
		btn.Size = UDim2.fromOffset(124, 28)
		btn.Font = Enum.Font.GothamBlack
		btn.TextSize = 11
		btn.Text = spec.label
		btn.Selectable = true
		btn.LayoutOrder = idx
		btn.Parent = modeBar

		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 7)
		c.Parent = btn

		self._modeButtons[spec.id] = btn
		self._janitor:Add(btn.Activated:Connect(function()
			self._activeMode = spec.id
			self:_renderModeButtons()
			callbacks.onSelectMode(spec.id)
		end))
	end

	-- 1B. Compact Event Selector Bar (shown ONLY at bottom-center above Boarding Dock when boarded/queued!)
	local eventBar = Instance.new("ScrollingFrame")
	eventBar.ScrollingDirection = Enum.ScrollingDirection.X
	eventBar.CanvasSize = UDim2.fromOffset(if #EVENT_SPECS > 5 then #EVENT_SPECS * 79 - 6 else 0, 0)
	eventBar.ScrollBarThickness = if #EVENT_SPECS > 5 then 3 else 0
	eventBar.BorderSizePixel = 0
	local touch = UserInputService.TouchEnabled
	local target = UITheme.TouchTarget
	eventBar.Name = "LobbyEventBar"
	eventBar.AnchorPoint = Vector2.new(0.5, 1)
	eventBar.Position = UDim2.new(0.5, 0, 1, if touch then -68 - target else -100)
	eventBar.Size = UDim2.fromOffset(396, if touch then target + 10 else 34)
	eventBar.BackgroundColor3 = COLOR_DARK
	eventBar.BackgroundTransparency = 0.14
	eventBar.Visible = false
	eventBar.Parent = gui
	self._eventBar = eventBar

	local ebCorner = Instance.new("UICorner")
	ebCorner.CornerRadius = UDim.new(0, 8)
	ebCorner.Parent = eventBar

	local ebStroke = Instance.new("UIStroke")
	ebStroke.Color = COLOR_COBALT
	ebStroke.Thickness = 1.5
	ebStroke.Parent = eventBar

	local ebLayout = Instance.new("UIListLayout")
	ebLayout.SortOrder = Enum.SortOrder.LayoutOrder
	ebLayout.FillDirection = Enum.FillDirection.Horizontal
	ebLayout.HorizontalAlignment = if #EVENT_SPECS > 5
		then Enum.HorizontalAlignment.Left
		else Enum.HorizontalAlignment.Center
	ebLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	ebLayout.Padding = UDim.new(0, 6)
	ebLayout.Parent = eventBar

	for idx, evSpec in ipairs(EVENT_SPECS) do
		local eBtn = Instance.new("TextButton")
		eBtn.Name = "Event_" .. evSpec.id
		eBtn.Visible = false
		eBtn.Size =
			UDim2.fromOffset(if #EVENT_SPECS > 3 then 73 else 124, if touch then target else 24)
		eBtn.Font = Enum.Font.GothamBold
		eBtn.TextSize = if touch and #EVENT_SPECS <= 3 then 16 elseif touch then 12 else 10
		eBtn.TextWrapped = touch
		eBtn.Text = evSpec.label
		eBtn.Selectable = true
		eBtn.LayoutOrder = idx
		eBtn.Parent = eventBar

		local ec = Instance.new("UICorner")
		ec.CornerRadius = UDim.new(0, 6)
		ec.Parent = eBtn

		self._eventButtons[evSpec.id] = eBtn
		self._janitor:Add(eBtn.Activated:Connect(function()
			self._selectedEventId = evSpec.id
			self:_renderModeButtons()
			callbacks.onSelectEvent(evSpec.id)
		end))
	end

	local cupLabel = Instance.new("TextLabel")
	cupLabel.LayoutOrder = #EVENT_SPECS + 1
	cupLabel.Name = "CupRotationBadge"
	cupLabel.Size = UDim2.new(1, -12, 1, 0)
	cupLabel.BackgroundTransparency = 1
	cupLabel.Font = Enum.Font.GothamBlack
	cupLabel.TextSize = 11
	cupLabel.TextColor3 = COLOR_GOLD
	cupLabel.Text =
		string.format(tr("KNOCKOUT CUP  •  %d ROUNDS"), #ActiveProfile.tournamentConfig.rounds)
	cupLabel.Visible = false
	cupLabel.Parent = eventBar
	self._cupLabel = cupLabel

	-- Queued Mode / Event Badge (kept hidden during free roam to preserve 85% clear Lobby viewport)
	local queuedBadge = Instance.new("TextLabel")
	queuedBadge.Name = "QueuedNextHeatBadge"
	queuedBadge.AnchorPoint = Vector2.new(0.5, 1)
	queuedBadge.Position = UDim2.new(0.5, 0, 1, -138)
	queuedBadge.Size = UDim2.fromOffset(320, 22)
	queuedBadge.BackgroundColor3 = COLOR_DARK
	queuedBadge.BackgroundTransparency = 0.15
	queuedBadge.Font = Enum.Font.GothamBlack
	queuedBadge.TextSize = 11
	queuedBadge.TextColor3 = COLOR_GOLD
	queuedBadge.Text = ""
	queuedBadge.Visible = false
	queuedBadge.Parent = gui
	local qbCorner = Instance.new("UICorner")
	qbCorner.CornerRadius = UDim.new(0, 6)
	qbCorner.Parent = queuedBadge
	self._queuedBadge = queuedBadge

	-- 1C. Compact Lobby Wallet Pill (Bottom-Left cleanly above LOADOUT & SHOP button!)
	local walletPill = Instance.new("Frame")
	walletPill.Name = "LobbyWalletPill"
	walletPill.Visible = false
	walletPill.LayoutOrder = 2
	walletPill.Size = UDim2.fromOffset(162, 28)
	walletPill.BackgroundColor3 = COLOR_DARK
	walletPill.BackgroundTransparency = 0.14
	walletPill.Parent = dock
	self._janitor:Add(walletPill, "Destroy")
	self._walletPill = walletPill

	local wpCorner = Instance.new("UICorner")
	wpCorner.CornerRadius = UDim.new(0, 8)
	wpCorner.Parent = walletPill

	local wpStroke = Instance.new("UIStroke")
	wpStroke.Color = COLOR_GOLD
	wpStroke.Thickness = 1.5
	wpStroke.Parent = walletPill

	local walletText = Instance.new("TextLabel")
	walletText.Name = "WalletPillText"
	walletText.Size = UDim2.new(1, -12, 1, 0)
	walletText.Position = UDim2.fromOffset(6, 0)
	walletText.BackgroundTransparency = 1
	walletText.Font = Enum.Font.GothamBlack
	walletText.TextSize = 11
	walletText.TextColor3 = COLOR_GOLD
	walletText.TextXAlignment = Enum.TextXAlignment.Left
	walletText.Text = tr("0 COINS  |  0 MEDALS")
	walletText.Parent = walletPill
	self._walletText = walletText

	-- 2. Daily Quests & Streak Toggle Button (Bottom-Left Safe Area, 100% clear of top-left CoreGui/Chat!)
	local dailyBtn = Instance.new("TextButton")
	dailyBtn.Name = "DailyQuestsToggle"
	dailyBtn.Visible = false
	dailyBtn.LayoutOrder = 4
	dailyBtn.Size = UDim2.fromOffset(152, 34)
	dailyBtn.BackgroundColor3 = COLOR_GOLD
	dailyBtn.Font = Enum.Font.GothamBlack
	dailyBtn.TextSize = 12
	dailyBtn.TextColor3 = COLOR_DARK
	dailyBtn.Text = tr("DAILY QUESTS")
	dailyBtn.Selectable = true
	dailyBtn.Parent = dock
	self._janitor:Add(dailyBtn, "Destroy")
	self._dailyToggleBtn = dailyBtn

	local dbCorner = Instance.new("UICorner")
	dbCorner.CornerRadius = UDim.new(0, 10)
	dbCorner.Parent = dailyBtn

	-- Dimmed Click-Outside Scrim Backdrop for DailyRetentionDrawer
	local dailyBackdrop = Instance.new("TextButton")
	dailyBackdrop.Name = "ModalBackdrop"
	dailyBackdrop.AnchorPoint = Vector2.new(0.5, 0.5)
	dailyBackdrop.Position = UDim2.fromScale(0.5, 0.5)
	dailyBackdrop.Size = UDim2.fromScale(1.2, 1.2)
	dailyBackdrop.BackgroundColor3 = Color3.fromRGB(6, 10, 18)
	dailyBackdrop.BackgroundTransparency = 0.42
	dailyBackdrop.BorderSizePixel = 0
	dailyBackdrop.Text = ""
	dailyBackdrop.AutoButtonColor = false
	dailyBackdrop.Selectable = false
	dailyBackdrop.Visible = false
	dailyBackdrop.ZIndex = 5
	dailyBackdrop.Parent = gui
	self._dailyBackdrop = dailyBackdrop

	-- Daily Drawer
	local drawer = Instance.new("Frame")
	drawer.Name = "DailyRetentionDrawer"
	drawer.AnchorPoint = Vector2.new(0.5, 0.5)
	drawer.Position = UDim2.fromScale(0.5, 0.54)
	drawer.Size = UDim2.fromOffset(440, 290)
	drawer.BackgroundColor3 = COLOR_DARK
	drawer.BackgroundTransparency = 0.06
	drawer.Active = true
	drawer.Visible = false
	drawer.ZIndex = 10
	drawer.Parent = gui
	self._dailyDrawer = drawer

	local dCorner = Instance.new("UICorner")
	dCorner.CornerRadius = UDim.new(0, 14)
	dCorner.Parent = drawer

	local dStroke = Instance.new("UIStroke")
	dStroke.Color = COLOR_GOLD
	dStroke.Thickness = 2
	dStroke.Parent = drawer

	local streakLbl = Instance.new("TextLabel")
	streakLbl.BackgroundTransparency = 1
	streakLbl.Position = UDim2.fromOffset(14, 12)
	streakLbl.Size = UDim2.new(1, -52, 0, 26)
	streakLbl.Font = Enum.Font.GothamBlack
	streakLbl.TextSize = 14
	streakLbl.TextXAlignment = Enum.TextXAlignment.Left
	streakLbl.TextColor3 = COLOR_GOLD
	streakLbl.Text = tr("7-DAY STREAK: DAY 1 / 7")
	streakLbl.Parent = drawer
	self._streakLabel = streakLbl

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseButton"
	closeBtn.AnchorPoint = Vector2.new(1, 0)
	closeBtn.Position = UDim2.new(1, -10, 0, 10)
	closeBtn.Size = UDim2.fromOffset(28, 28)
	closeBtn.BackgroundColor3 = COLOR_CRIMSON
	closeBtn.Font = Enum.Font.GothamBlack
	closeBtn.TextSize = 13
	closeBtn.TextColor3 = COLOR_WHITE
	closeBtn.Text = "X"
	closeBtn.Selectable = true
	closeBtn.Parent = drawer
	self._dailyCloseBtn = closeBtn

	local closeCorner = Instance.new("UICorner")
	closeCorner.CornerRadius = UDim.new(0, 8)
	closeCorner.Parent = closeBtn

	local qList = Instance.new("Frame")
	qList.BackgroundTransparency = 1
	qList.Position = UDim2.fromOffset(14, 48)
	qList.Size = UDim2.new(1, -28, 1, -60)
	qList.Parent = drawer
	self._questList = qList

	local qLayout = Instance.new("UIListLayout")
	qLayout.Padding = UDim.new(0, 8)
	qLayout.SortOrder = Enum.SortOrder.LayoutOrder
	qLayout.Parent = qList

	self._janitor:Add(dailyBtn.Activated:Connect(function()
		if not self._lobbyAllowed then
			return
		end
		if self._dailyOpen then
			self:CloseDrawer()
		else
			self:OpenDrawer()
		end
	end))

	self._janitor:Add(closeBtn.Activated:Connect(function()
		self:CloseDrawer()
	end))

	self._janitor:Add(dailyBackdrop.Activated:Connect(function()
		self:CloseDrawer()
	end))

	self._janitor:Add(
		UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
			if not self._dailyOpen then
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

	-- 3. Eliminated Spectator Camera + Zero-Risk Finalist Cheer Prediction Widget
	local specPanel = Instance.new("Frame")
	specPanel.Name = "SpectatorCheerPanel"
	specPanel.AnchorPoint = Vector2.new(0.5, 1)
	specPanel.Position = UDim2.new(0.5, 0, 1, -18)
	local navHeight = if touch then target else 28
	local pickHeight = if touch then target else 34
	specPanel.Size = UDim2.fromOffset(420, navHeight + pickHeight + 56)
	specPanel.BackgroundColor3 = COLOR_DARK
	specPanel.BackgroundTransparency = 0.14
	specPanel.Visible = false
	specPanel.Parent = gui
	self._spectatorPanel = specPanel

	local spCorner = Instance.new("UICorner")
	spCorner.CornerRadius = UDim.new(0, 12)
	spCorner.Parent = specPanel

	local prevBtn = Instance.new("TextButton")
	prevBtn.Position = UDim2.fromOffset(10, 8)
	prevBtn.Size = UDim2.fromOffset(96, navHeight)
	prevBtn.BackgroundColor3 = COLOR_COBALT
	prevBtn.Font = Enum.Font.GothamBlack
	prevBtn.TextSize = if touch then 16 else 11
	prevBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	prevBtn.Text = tr("< PREV")
	prevBtn.Selectable = true
	prevBtn.Parent = specPanel

	local nextBtn = Instance.new("TextButton")
	nextBtn.AnchorPoint = Vector2.new(1, 0)
	nextBtn.Position = UDim2.new(1, -10, 0, 8)
	nextBtn.Size = UDim2.fromOffset(96, navHeight)
	nextBtn.BackgroundColor3 = COLOR_COBALT
	nextBtn.Font = Enum.Font.GothamBlack
	nextBtn.TextSize = if touch then 16 else 11
	nextBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	nextBtn.Text = tr("NEXT >")
	nextBtn.Selectable = true
	nextBtn.Parent = specPanel

	local specTarget = Instance.new("TextLabel")
	specTarget.BackgroundTransparency = 1
	specTarget.Position = UDim2.fromOffset(110, 8)
	specTarget.Size = UDim2.new(1, -220, 0, navHeight)
	specTarget.Font = Enum.Font.GothamBlack
	specTarget.TextSize = 12
	specTarget.TextColor3 = COLOR_GOLD
	specTarget.Text = "SPECTATING LANE 1"
	specTarget.Parent = specPanel
	self._spectatorTargetLabel = specTarget

	local cheerHeader = Instance.new("TextLabel")
	cheerHeader.BackgroundTransparency = 1
	cheerHeader.Position = UDim2.fromOffset(10, navHeight + 12)
	cheerHeader.Size = UDim2.new(1, -20, 0, 18)
	cheerHeader.Font = Enum.Font.GothamBold
	cheerHeader.TextSize = 11
	cheerHeader.TextColor3 = COLOR_GREEN
	cheerHeader.Text = string.format(
		tr("FREE CHEER PICK: Choose a Finalist for +%d Bonus Coins (Zero Risk!)"),
		ActiveProfile.tournamentConfig.cheerPredictionBonusCoins
	)
	cheerHeader.Parent = specPanel
	self._cheerHeader = cheerHeader

	local cheerList = Instance.new("Frame")
	cheerList.BackgroundTransparency = 1
	cheerList.Position = UDim2.fromOffset(10, navHeight + 34)
	cheerList.Size = UDim2.new(1, -20, 0, pickHeight)
	cheerList.Parent = specPanel
	self._cheerList = cheerList

	local chLayout = Instance.new("UIListLayout")
	chLayout.SortOrder = Enum.SortOrder.LayoutOrder
	chLayout.FillDirection = Enum.FillDirection.Horizontal
	chLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	chLayout.Padding = UDim.new(0, 8)
	chLayout.Parent = cheerList

	self._janitor:Add(prevBtn.Activated:Connect(function()
		callbacks.onCycleSpectator(-1)
	end))
	self._janitor:Add(nextBtn.Activated:Connect(function()
		callbacks.onCycleSpectator(1)
	end))

	-- 4. Server-Wide Broadcast Banner (cleanly below DevInspector / TopBar)
	local banner = Instance.new("Frame")
	banner.Name = "ServerBroadcastBanner"
	banner.AnchorPoint = Vector2.new(0.5, 0)
	banner.Position = UDim2.new(0.5, 0, 0, 78)
	banner.Size = UDim2.fromOffset(460, 56)
	banner.BackgroundColor3 = COLOR_DARK
	banner.BackgroundTransparency = 0.08
	banner.Visible = false
	banner.Parent = gui
	self._broadcastBanner = banner

	local bCorner = Instance.new("UICorner")
	bCorner.CornerRadius = UDim.new(0, 12)
	bCorner.Parent = banner

	local bStroke = Instance.new("UIStroke")
	bStroke.Color = COLOR_GOLD
	bStroke.Thickness = 2.5
	bStroke.Parent = banner

	local bTitle = Instance.new("TextLabel")
	bTitle.BackgroundTransparency = 1
	bTitle.Position = UDim2.fromOffset(12, 4)
	bTitle.Size = UDim2.new(1, -24, 0, 26)
	bTitle.Font = Enum.Font.GothamBlack
	bTitle.TextSize = 17
	bTitle.TextColor3 = COLOR_GOLD
	bTitle.Text = ""
	bTitle.Parent = banner
	self._broadcastTitle = bTitle

	local bSub = Instance.new("TextLabel")
	bSub.BackgroundTransparency = 1
	bSub.Position = UDim2.fromOffset(12, 30)
	bSub.Size = UDim2.new(1, -24, 0, 20)
	bSub.Font = Enum.Font.Gotham
	bSub.TextSize = 12
	bSub.TextColor3 = Color3.fromRGB(235, 240, 250)
	bSub.Text = ""
	bSub.Parent = banner
	self._broadcastSub = bSub

	self._janitor:Add(ResponsiveUIScaler.Attach(gui))
	self:_renderModeButtons()
	self._dailyDirty = true
end

function ModeAndRetentionUI.IsOpen(self: ModeAndRetentionUIInstance): boolean
	return self._dailyOpen
end

function ModeAndRetentionUI.OpenDrawer(self: ModeAndRetentionUIInstance)
	if not self._lobbyAllowed then
		return
	end
	self._dailyOpen = true
	if self._callbacks and self._callbacks.onDailyDrawerOpened then
		self._callbacks.onDailyDrawerOpened()
	end
	if self._dailyBackdrop then
		self._dailyBackdrop.Visible = true
	end
	if self._dailyDrawer then
		self._dailyDrawer.Visible = true
	end
	if self._dailyDirty then
		self:_renderDailyDrawer()
	end
	if UserInputService.GamepadEnabled then
		local firstBtn = if self._questList
			then self._questList:FindFirstChildWhichIsA("TextButton", true)
			else nil
		GuiService.SelectedObject = firstBtn or self._dailyCloseBtn or self._dailyToggleBtn
	end
end

function ModeAndRetentionUI.CloseDrawer(self: ModeAndRetentionUIInstance)
	self._dailyOpen = false
	if self._dailyBackdrop then
		self._dailyBackdrop.Visible = false
	end
	if self._dailyDrawer then
		self._dailyDrawer.Visible = false
		local sel = GuiService.SelectedObject
		if sel and sel:IsDescendantOf(self._dailyDrawer) then
			GuiService.SelectedObject = nil
		end
	end
end

function ModeAndRetentionUI._syncBarVisibility(self: ModeAndRetentionUIInstance)
	-- LobbyModeBar stays hidden in Lobby (modes are chosen by walking into physical Hyperloop Launch Pods).
	if self._modeBar then
		self._modeBar.Visible = false
	end
	-- Compact LobbyEventBar appears ONLY when boarded/queued in Lobby (clean bottom-center above Boarding Dock!).
	if self._eventBar then
		self._eventBar.Visible = self._lobbyAllowed
			and self._isQueueBoarded
			and not self._verdictOpen
	end
	if self._walletPill then
		self._walletPill.Visible = self._lobbyAllowed
	end
end

function ModeAndRetentionUI.SetQueueBoardedState(
	self: ModeAndRetentionUIInstance,
	isBoardedOrQueued: boolean,
	queuedModeId: string?
)
	self._isQueueBoarded = isBoardedOrQueued
	if type(queuedModeId) == "string" and #queuedModeId > 0 then
		self._activeMode = queuedModeId
		self:_renderModeButtons()
	end
	self:_syncBarVisibility()
end

function ModeAndRetentionUI.SetBarsHiddenForVerdict(
	self: ModeAndRetentionUIInstance,
	hidden: boolean
)
	self._verdictOpen = hidden
	self:_syncBarVisibility()
end

function ModeAndRetentionUI.SetLobbyAllowed(self: ModeAndRetentionUIInstance, allowed: boolean)
	self._lobbyAllowed = allowed
	if not allowed then
		self:CloseDrawer()
	end
	self:_syncBarVisibility()
	if self._dailyToggleBtn then
		self._dailyToggleBtn.Visible = allowed
	end
	if self._dailyBackdrop then
		self._dailyBackdrop.Visible = allowed and self._dailyOpen
	end
	if self._dailyDrawer then
		self._dailyDrawer.Visible = allowed and self._dailyOpen
	end
end

function ModeAndRetentionUI.SetActiveMode(
	self: ModeAndRetentionUIInstance,
	modeId: string,
	selectedEventId: string?
)
	if not self._isQueueBoarded then
		self._activeMode = modeId
	end
	if type(selectedEventId) == "string" then
		self._selectedEventId = selectedEventId
	end
	self:_renderModeButtons()
end

function ModeAndRetentionUI.SetQueuedSelection(
	self: ModeAndRetentionUIInstance,
	queuedModeId: string?,
	queuedEventId: string?
)
	local badge = self._queuedBadge
	if not badge then
		return
	end
	local labels: { string } = {}
	if type(queuedModeId) == "string" then
		for _, m in ipairs(MODE_SPECS) do
			if m.id == queuedModeId then
				table.insert(labels, m.label)
				break
			end
		end
	end
	if type(queuedEventId) == "string" then
		for _, e in ipairs(EVENT_SPECS) do
			if e.id == queuedEventId then
				table.insert(labels, e.label)
				break
			end
		end
	end
	if #labels > 0 then
		badge.Text = tr("NEXT HEAT: ") .. table.concat(labels, " / ")
		badge.Visible = true
	else
		badge.Visible = false
	end
end

function ModeAndRetentionUI.UpdateProfile(self: ModeAndRetentionUIInstance, payload: any)
	if type(payload) ~= "table" then
		return
	end
	if type(payload.coins) == "number" then
		self._coins = payload.coins
	end
	if type(payload.medals) == "number" then
		self._medals = payload.medals
	end
	if self._walletText then
		self._walletText.Text =
			string.format(tr("%d COINS  |  %d MEDALS"), self._coins, self._medals)
	end
	if type(payload.dailyStreak) == "number" then
		self._dailyStreak = payload.dailyStreak
	end
	if type(payload.dailyQuests) == "table" then
		self._dailyQuests = payload.dailyQuests
	end
	if not self._isQueueBoarded and type(payload.modePreference) == "string" then
		self._activeMode = payload.modePreference
		self:_renderModeButtons()
	end
	if self._dailyOpen then
		self:_renderDailyDrawer()
	else
		self._dailyDirty = true
	end
end

function ModeAndRetentionUI.UpdateSpectatorState(
	self: ModeAndRetentionUIInstance,
	isSpectating: boolean,
	watchingLane: number,
	finalists: { { id: string, displayName: string } }?,
	pickedId: string?,
	phase: string?
)
	if self._spectatorPanel then
		self._spectatorPanel.Visible = isSpectating
	end
	if self._spectatorTargetLabel then
		self._spectatorTargetLabel.Text = string.format(tr("SPECTATING LANE %d"), watchingLane)
	end

	local list = self._cheerList
	if not list or not isSpectating then
		return
	end
	local open = TournamentBracket.CanPick(phase or "")
	local key = { if open then "open" else "closed", pickedId or "" }
	if finalists then
		for _, f in finalists do
			table.insert(key, f.id .. "=" .. f.displayName)
		end
	end
	local nextKey = table.concat(key, "|")
	if nextKey == self._cheerKey then
		return
	end
	self._cheerKey = nextKey
	if self._cheerHeader then
		self._cheerHeader.Text = if open
			then string.format(
				tr("PICK THE CUP WINNER BEFORE GO  •  +%d COINS"),
				ActiveProfile.tournamentConfig.cheerPredictionBonusCoins
			)
			elseif pickedId then tr("YOUR PICK IS LOCKED")
			else tr("PICKS CLOSED  •  SWITCH LANES TO FOLLOW THE RACE")
	end
	for _, c in ipairs(list:GetChildren()) do
		if c:IsA("TextButton") then
			c:Destroy()
		end
	end

	if finalists then
		for idx, f in ipairs(finalists) do
			if idx > 4 then
				break
			end
			local btn = Instance.new("TextButton")
			btn.Size = UDim2.new(0, 92, 1, 0)
			btn.Font = Enum.Font.GothamBlack
			btn.TextSize = 11
			btn.TextTruncate = Enum.TextTruncate.AtEnd
			btn.BackgroundColor3 = if pickedId == f.id then COLOR_GREEN else COLOR_CARD
			btn.TextColor3 = if pickedId == f.id then COLOR_DARK else Color3.fromRGB(255, 255, 255)
			btn.Text = string.gsub(f.displayName, "^ApexBot_", "AI ")
			btn.Active = open
			btn.Selectable = open
			btn.AutoButtonColor = open
			btn.LayoutOrder = idx
			btn.Parent = list

			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0, 7)
			corner.Parent = btn

			btn.Activated:Connect(function()
				if self._callbacks then
					if open then
						self._callbacks.onCheerPick(f.id)
					end
				end
			end)
		end
	end
end

function ModeAndRetentionUI.ShowBroadcastBanner(
	self: ModeAndRetentionUIInstance,
	kind: string,
	title: string,
	subtitle: string
)
	if not (self._broadcastBanner and self._broadcastTitle and self._broadcastSub) then
		return
	end
	self._broadcastToken += 1
	local myToken = self._broadcastToken
	self._broadcastTitle.Text = title
	self._broadcastTitle.TextColor3 = if kind == "NEW_WORLD_RECORD"
		then COLOR_GOLD
		elseif kind == "SERVER_HYPE" then COLOR_GREEN
		else COLOR_CRIMSON
	self._broadcastSub.Text = subtitle
	self._broadcastBanner.Visible = true

	task.delay(5.0, function()
		if self._broadcastToken == myToken and self._broadcastBanner then
			self._broadcastBanner.Visible = false
		end
	end)
end

function ModeAndRetentionUI.Destroy(self: ModeAndRetentionUIInstance)
	self:CloseDrawer()
	self._janitor:Cleanup()
end

return ModeAndRetentionUI
