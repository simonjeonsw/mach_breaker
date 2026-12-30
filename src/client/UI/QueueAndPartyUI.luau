--!strict
local tr = require(script.Parent.Language)
-- Lobby Queue Controls, DOORS-Style Pod Boarding Dock & Same-Server Party Widget
-- DisplayOrder = 20 (above RetentionUI=15, below VerdictUI=25 & ShopUI=30).
-- Idle Lobby: Sleek minimal Bottom-Right Action Dock (Party + Quick Join + Invite).
-- Boarded / Queued: Crisp Bottom-Center DOORS-Style Boarding Dock (LAUNCH NOW! + EXIT POD).

local Players = game:GetService("Players")
local touch = game:GetService("UserInputService").TouchEnabled
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Catalog = require(ReplicatedStorage.Shared.Events.EventCatalog)
local SocialService = game:GetService("SocialService")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local ResponsiveUIScaler = require(script.Parent.ResponsiveUIScaler)
local UITheme = require(script.Parent.UITheme)

export type QueueAndPartyCallbacks = {
	onFriendlyJoin: () -> (),
	onGrandPrixJoin: () -> (),
	onQuickJoin: () -> (),
	onStartNow: () -> (),
	onLeaveQueue: () -> (),
	onCreateParty: () -> (),
	onJoinParty: (roomCode: string) -> (),
	onLeaveParty: () -> (),
}

local COLOR_DARK = UITheme.Colors.SurfaceDark
local COLOR_CARD = UITheme.Colors.SurfaceCard
local COLOR_COBALT = UITheme.Colors.PrimaryCobalt
local COLOR_GOLD = UITheme.Colors.AccentGold
local COLOR_GREEN = UITheme.Colors.PositiveGreen
local COLOR_CRIMSON = UITheme.Colors.AlertCrimson
local COLOR_SLATE_MUTED = Color3.fromRGB(88, 102, 126)
local COLOR_WHITE = UITheme.Colors.TextPrimary

local POD_DISPLAY_NAMES: { [string]: string } = {
	FRIENDLY_SERIES = tr("FRIENDLY CUP"),
	GRAND_PRIX = tr("GRAND PRIX"),
	CASUAL_HEAT = tr("CASUAL 8P SHUTTLE"),
	KNOCKOUT_TOURNAMENT = tr("KNOCKOUT CUP SHUTTLE"),
	RANKED_TIMETRIAL = tr("RANKED GHOST POD"),
}

local QueueAndPartyUI = {}
QueueAndPartyUI.__index = QueueAndPartyUI

export type QueueAndPartyUIInstance = typeof(setmetatable(
	{} :: {
		_firstRun: boolean,
		_janitor: any,
		_gui: ScreenGui?,
		_panel: Frame?,
		_boardingDock: Frame?,
		_boardingTitleLabel: TextLabel?,
		_boardingLaunchBtn: TextButton?,
		_boardingExitBtn: TextButton?,
		_primaryBtn: TextButton?,
		_partyStatusLabel: TextLabel?,
		_partyActionBtn: TextButton?,
		_joinRowFrame: Frame?,
		_roomCodeInput: TextBox?,
		_joinPartyBtn: TextButton?,
		_quickJoinRoomBtn: TextButton?,
		_inviteBtn: TextButton?,
		_firstOpenRoomCode: string?,
		_isQueued: boolean,
		_canStartNow: boolean,
		_inParty: boolean,
		_friendly: TextButton?,
		_grandPrix: TextButton?,
		_lobbyAllowed: boolean,
	},
	QueueAndPartyUI
))

local function trimString(raw: string): string
	local trimmed = string.gsub(raw, "^%s*(.-)%s*$", "%1")
	return trimmed
end

function QueueAndPartyUI.new(): QueueAndPartyUIInstance
	return setmetatable({
		_firstRun = false,
		_janitor = Janitor.new(),
		_gui = nil :: ScreenGui?,
		_panel = nil :: Frame?,
		_boardingDock = nil :: Frame?,
		_boardingTitleLabel = nil :: TextLabel?,
		_boardingLaunchBtn = nil :: TextButton?,
		_boardingExitBtn = nil :: TextButton?,
		_primaryBtn = nil :: TextButton?,
		_partyStatusLabel = nil :: TextLabel?,
		_partyActionBtn = nil :: TextButton?,
		_joinRowFrame = nil :: Frame?,
		_roomCodeInput = nil :: TextBox?,
		_joinPartyBtn = nil :: TextButton?,
		_quickJoinRoomBtn = nil :: TextButton?,
		_inviteBtn = nil :: TextButton?,
		_firstOpenRoomCode = nil :: string?,
		_isQueued = false,
		_canStartNow = true,
		_inParty = false,
		_friendly = nil :: TextButton?,
		_grandPrix = nil :: TextButton?,
		_lobbyAllowed = false,
	}, QueueAndPartyUI)
end

function QueueAndPartyUI._syncVisibility(self: QueueAndPartyUIInstance)
	if self._panel then
		self._panel.Visible = self._lobbyAllowed
	end
	if self._boardingDock then
		self._boardingDock.Visible = self._lobbyAllowed and self._isQueued
	end
end

function QueueAndPartyUI.Init(self: QueueAndPartyUIInstance, callbacks: QueueAndPartyCallbacks)
	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return
	end
	local playerGui = localPlayer:WaitForChild("PlayerGui", 10)
	if not playerGui then
		return
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "HyperStrideQueuePartyUI"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 20
	gui.Parent = playerGui
	self._janitor:Add(gui, "Destroy")
	self._gui = gui

	-- 1. Bottom-Center DOORS-Style Boarding Dock (visible ONLY when inside a Launch Pod / queued!)
	local target = UITheme.TouchTarget
	local dock = Instance.new("Frame")
	dock.Name = "PodBoardingDock"
	dock.AnchorPoint = Vector2.new(0.5, 1)
	dock.Position = UDim2.new(0.5, 0, 1, -16)
	dock.Size = UDim2.fromOffset(396, if touch then target + 46 else 78)
	dock.BackgroundColor3 = COLOR_DARK
	dock.BackgroundTransparency = 0.1
	dock.Visible = false
	dock.Parent = gui
	self._boardingDock = dock

	local dCorner = Instance.new("UICorner")
	dCorner.CornerRadius = UDim.new(0, 12)
	dCorner.Parent = dock

	local dStroke = Instance.new("UIStroke")
	dStroke.Color = COLOR_GOLD
	dStroke.Thickness = 2.2
	dStroke.Parent = dock

	local dockTitle = Instance.new("TextLabel")
	dockTitle.Name = "BoardingStatusLabel"
	dockTitle.BackgroundTransparency = 1
	dockTitle.Position = UDim2.fromOffset(12, 8)
	dockTitle.Size = UDim2.new(1, -24, 0, 22)
	dockTitle.Font = Enum.Font.GothamBlack
	dockTitle.TextSize = 13
	dockTitle.TextColor3 = COLOR_GOLD
	dockTitle.Text = "BOARDED: CASUAL 8P SHUTTLE (1/8) — LAUNCH IN 5s"
	dockTitle.Parent = dock
	self._boardingTitleLabel = dockTitle

	local launchBtn = Instance.new("TextButton")
	launchBtn.Name = "LaunchNowButton"
	launchBtn.Position = UDim2.fromOffset(12, 36)
	launchBtn.Size = UDim2.fromOffset(182, if touch then target else 32)
	launchBtn.BackgroundColor3 = COLOR_GOLD
	launchBtn.Font = Enum.Font.GothamBlack
	launchBtn.TextSize = if touch then 16 else 13
	launchBtn.TextWrapped = touch
	launchBtn.TextColor3 = COLOR_DARK
	launchBtn.Text = tr("LAUNCH NOW!")
	launchBtn.Selectable = true
	launchBtn.Parent = dock
	local lnCorner = Instance.new("UICorner")
	lnCorner.CornerRadius = UDim.new(0, 8)
	lnCorner.Parent = launchBtn
	self._boardingLaunchBtn = launchBtn

	local exitBtn = Instance.new("TextButton")
	exitBtn.Name = "ExitPodButton"
	exitBtn.AnchorPoint = Vector2.new(1, 0)
	exitBtn.Position = UDim2.new(1, -12, 0, 36)
	exitBtn.Size = UDim2.fromOffset(182, if touch then target else 32)
	exitBtn.BackgroundColor3 = COLOR_CRIMSON
	exitBtn.Font = Enum.Font.GothamBlack
	exitBtn.TextSize = if touch then 16 else 13
	exitBtn.TextWrapped = touch
	exitBtn.TextColor3 = COLOR_WHITE
	exitBtn.Text = tr("EXIT POD")
	exitBtn.Selectable = true
	exitBtn.Parent = dock
	local exCorner = Instance.new("UICorner")
	exCorner.CornerRadius = UDim.new(0, 8)
	exCorner.Parent = exitBtn
	self._boardingExitBtn = exitBtn

	-- 2. Sleek Minimal Bottom-Right Action Dock (Party + Quick Join + Invite)
	local panel = Instance.new("Frame")
	panel.Name = "LobbyQueuePartyPanel"
	panel.AnchorPoint = Vector2.new(1, 1)
	-- Keep Roblox touch controls available while walking around the lobby.
	panel.Position = if touch then UDim2.new(1, -14, 0.48, 0) else UDim2.new(1, -14, 1, -16)
	panel.Size = UDim2.fromOffset(266, if touch then 2 * target + 90 else 144)
	panel.BackgroundColor3 = COLOR_DARK
	panel.BackgroundTransparency = 0.14
	panel.Visible = false
	panel.Parent = gui
	self._panel = panel

	local pCorner = Instance.new("UICorner")
	pCorner.CornerRadius = UDim.new(0, 12)
	pCorner.Parent = panel

	local pStroke = Instance.new("UIStroke")
	pStroke.Color = COLOR_COBALT
	pStroke.Thickness = 1.8
	pStroke.Parent = panel

	local partyStatus = Instance.new("TextLabel")
	partyStatus.Name = "PartyStatusLabel"
	partyStatus.BackgroundTransparency = 1
	partyStatus.Position = UDim2.fromOffset(10, 8)
	partyStatus.Size = UDim2.new(0.54, 0, 0, 26)
	partyStatus.Font = Enum.Font.GothamBold
	partyStatus.TextSize = 11
	partyStatus.TextXAlignment = Enum.TextXAlignment.Left
	partyStatus.TextTruncate = Enum.TextTruncate.AtEnd
	partyStatus.TextColor3 = Color3.fromRGB(220, 232, 248)
	partyStatus.Text = tr("PARTY: SOLO")
	partyStatus.Parent = panel
	self._partyStatusLabel = partyStatus

	local partyBtn = Instance.new("TextButton")
	partyBtn.Name = "PartyActionButton"
	partyBtn.AnchorPoint = Vector2.new(1, 0)
	partyBtn.Position = UDim2.new(1, -10, 0, 8)
	partyBtn.Size = UDim2.fromOffset(104, 26)
	partyBtn.BackgroundColor3 = COLOR_COBALT
	partyBtn.Font = Enum.Font.GothamBlack
	partyBtn.TextSize = 10
	partyBtn.TextColor3 = COLOR_WHITE
	partyBtn.Text = tr("CREATE PARTY")
	partyBtn.Selectable = true
	partyBtn.Parent = panel
	local pbCorner = Instance.new("UICorner")
	pbCorner.CornerRadius = UDim.new(0, 7)
	pbCorner.Parent = partyBtn
	self._partyActionBtn = partyBtn

	-- Party Join Row (visible when not self._inParty)
	local joinRow = Instance.new("Frame")
	joinRow.Name = "JoinRowFrame"
	joinRow.BackgroundTransparency = 1
	joinRow.Position = UDim2.fromOffset(10, 40)
	joinRow.Size = UDim2.new(1, -20, 0, 28)
	joinRow.Visible = true
	joinRow.Parent = panel
	self._joinRowFrame = joinRow

	local codeInput = Instance.new("TextBox")
	codeInput.Name = "RoomCodeInput"
	codeInput.Position = UDim2.fromOffset(0, 0)
	codeInput.Size = UDim2.fromOffset(172, 28)
	codeInput.BackgroundColor3 = COLOR_CARD
	codeInput.ClearTextOnFocus = false
	codeInput.Font = Enum.Font.RobotoMono
	codeInput.TextSize = 12
	codeInput.TextColor3 = COLOR_WHITE
	codeInput.PlaceholderColor3 = Color3.fromRGB(140, 156, 180)
	codeInput.PlaceholderText = tr("ROOM CODE")
	codeInput.Text = ""
	codeInput.Parent = joinRow
	local ciCorner = Instance.new("UICorner")
	ciCorner.CornerRadius = UDim.new(0, 7)
	ciCorner.Parent = codeInput
	local ciStroke = Instance.new("UIStroke")
	ciStroke.Color = Color3.fromRGB(58, 76, 108)
	ciStroke.Thickness = 1
	ciStroke.Parent = codeInput
	self._roomCodeInput = codeInput

	local joinBtn = Instance.new("TextButton")
	joinBtn.Name = "JoinPartyButton"
	joinBtn.Position = UDim2.fromOffset(178, 0)
	joinBtn.Size = UDim2.fromOffset(68, 28)
	joinBtn.BackgroundColor3 = COLOR_COBALT
	joinBtn.Font = Enum.Font.GothamBlack
	joinBtn.TextSize = 11
	joinBtn.TextColor3 = COLOR_WHITE
	joinBtn.Text = tr("JOIN")
	joinBtn.Selectable = true
	joinBtn.Parent = joinRow
	local jbCorner = Instance.new("UICorner")
	jbCorner.CornerRadius = UDim.new(0, 7)
	jbCorner.Parent = joinBtn
	self._joinPartyBtn = joinBtn

	local quickJoinRoomBtn = Instance.new("TextButton")
	quickJoinRoomBtn.Name = "QuickJoinRoomButton"
	quickJoinRoomBtn.Position = UDim2.fromOffset(140, 0)
	quickJoinRoomBtn.Size = UDim2.fromOffset(106, 28)
	quickJoinRoomBtn.BackgroundColor3 = COLOR_GREEN
	quickJoinRoomBtn.Font = Enum.Font.GothamBlack
	quickJoinRoomBtn.TextSize = 10
	quickJoinRoomBtn.TextColor3 = COLOR_DARK
	quickJoinRoomBtn.Text = tr("JOIN OPEN")
	quickJoinRoomBtn.Visible = false
	quickJoinRoomBtn.Selectable = true
	quickJoinRoomBtn.Parent = joinRow
	local qjrCorner = Instance.new("UICorner")
	qjrCorner.CornerRadius = UDim.new(0, 7)
	qjrCorner.Parent = quickJoinRoomBtn
	self._quickJoinRoomBtn = quickJoinRoomBtn

	local primaryBtn = Instance.new("TextButton")
	primaryBtn.Name = "QueuePrimaryButton"
	primaryBtn.Position = UDim2.fromOffset(10, 74)
	primaryBtn.Size = UDim2.fromOffset(120, if touch then target else 28)
	primaryBtn.BackgroundColor3 = COLOR_GREEN
	primaryBtn.Font = Enum.Font.GothamBlack
	primaryBtn.TextSize = if touch then 16 else 11
	primaryBtn.TextWrapped = touch
	primaryBtn.TextColor3 = COLOR_DARK
	primaryBtn.Text = tr("QUICK JOIN")
	primaryBtn.Selectable = true
	primaryBtn.Parent = panel
	local prCorner = Instance.new("UICorner")
	prCorner.CornerRadius = UDim.new(0, 8)
	prCorner.Parent = primaryBtn
	self._primaryBtn = primaryBtn

	local inviteBtn = Instance.new("TextButton")
	inviteBtn.Name = "InviteFriendsButton"
	inviteBtn.AnchorPoint = Vector2.new(1, 0)
	inviteBtn.Position = UDim2.new(1, -10, 0, 74)
	inviteBtn.Size = UDim2.fromOffset(120, if touch then target else 28)
	inviteBtn.BackgroundColor3 = COLOR_GOLD
	inviteBtn.Font = Enum.Font.GothamBlack
	inviteBtn.TextSize = if touch then 16 else 10
	inviteBtn.TextWrapped = touch
	inviteBtn.TextColor3 = COLOR_DARK
	inviteBtn.Text = string.format(tr("INVITE +%d%%"), ActiveProfile.session.partyCoinBonusPct)
	inviteBtn.Selectable = true
	inviteBtn.Parent = panel
	local invCorner = Instance.new("UICorner")
	invCorner.CornerRadius = UDim.new(0, 8)
	invCorner.Parent = inviteBtn
	self._inviteBtn = inviteBtn

	local friendly = Instance.new("TextButton")
	friendly.Name = "FriendlyCup"
	friendly.Visible = false
	friendly.AnchorPoint = Vector2.new(0, 1)
	friendly.Position = UDim2.new(0, 10, 1, -8)
	friendly.Size = UDim2.fromOffset(120, if touch then target else 28)
	friendly.BackgroundColor3 = COLOR_GOLD
	friendly.TextColor3 = COLOR_DARK
	friendly.Font = Enum.Font.GothamBlack
	friendly.TextSize = if touch then 13 else 11
	friendly.Text = string.format(tr("FRIENDLY • %d EVENTS"), Catalog.friendlyCount)
	friendly.Parent = panel
	local fc = Instance.new("UICorner")
	fc.CornerRadius = UDim.new(0, 7)
	fc.Parent = friendly
	self._friendly = friendly
	self._janitor:Add(friendly.Activated:Connect(callbacks.onFriendlyJoin))
	local grand = friendly:Clone()
	grand.Name = "GrandPrix"
	grand.AnchorPoint = Vector2.new(1, 1)
	grand.Position = UDim2.new(1, -10, 1, -8)
	grand.BackgroundColor3 = COLOR_COBALT
	grand.TextColor3 = COLOR_WHITE
	grand.TextSize = if touch then 12 else 10
	grand.Text = string.format(
		tr("GRAND PRIX • %d–%d\n3 MIN • POINTS ONLY"),
		ActiveProfile.session.grandPrix.minStart,
		ActiveProfile.session.maxPlayersPerMatch
	)
	grand.Parent = panel
	self._grandPrix = grand
	self._janitor:Add(grand.Activated:Connect(callbacks.onGrandPrixJoin))

	local function submitTypedRoomCode()
		if not self._roomCodeInput then
			return
		end
		local cleaned = trimString(self._roomCodeInput.Text)
		if #cleaned > 0 then
			callbacks.onJoinParty(cleaned)
		end
	end

	self._janitor:Add(launchBtn.Activated:Connect(function()
		if self._isQueued and self._canStartNow then
			callbacks.onStartNow()
		end
	end))

	self._janitor:Add(exitBtn.Activated:Connect(function()
		callbacks.onLeaveQueue()
	end))

	self._janitor:Add(primaryBtn.Activated:Connect(function()
		if self._isQueued then
			if self._canStartNow then
				callbacks.onStartNow()
			end
		else
			callbacks.onQuickJoin()
		end
	end))

	self._janitor:Add(partyBtn.Activated:Connect(function()
		if self._inParty then
			callbacks.onLeaveParty()
		else
			callbacks.onCreateParty()
		end
	end))

	self._janitor:Add(joinBtn.Activated:Connect(submitTypedRoomCode))

	self._janitor:Add(codeInput.FocusLost:Connect(function(enterPressed: boolean)
		if enterPressed then
			submitTypedRoomCode()
		end
	end))

	self._janitor:Add(quickJoinRoomBtn.Activated:Connect(function()
		if not self._inParty and self._firstOpenRoomCode then
			callbacks.onJoinParty(self._firstOpenRoomCode)
		end
	end))

	self._janitor:Add(inviteBtn.Activated:Connect(function()
		if localPlayer then
			pcall(function()
				SocialService:PromptGameInvite(localPlayer)
			end)
		end
	end))

	self._janitor:Add(ResponsiveUIScaler.Attach(gui))
end

function QueueAndPartyUI.SetLobbyAllowed(
	self: QueueAndPartyUIInstance,
	allowed: boolean,
	friendlyJoin: boolean,
	grandPrixJoin: boolean
)
	if self._friendly then
		self._friendly.Visible = friendlyJoin
	end
	if self._grandPrix then
		self._grandPrix.Visible = grandPrixJoin
	end
	self._lobbyAllowed = allowed
	self:_syncVisibility()
end

function QueueAndPartyUI.UpdateQueueState(
	self: QueueAndPartyUIInstance,
	localUserId: number,
	payload: any
)
	if type(payload) ~= "table" then
		return
	end
	local uidStr = tostring(localUserId)
	local myQueuedMode: string? = if type(payload.queuedByUser) == "table"
		then payload.queuedByUser[uidStr]
		else nil
	local myBoardedPod: string? = if type(payload.boardedPodByUser) == "table"
		then payload.boardedPodByUser[uidStr]
		else nil

	self._isQueued = (myQueuedMode ~= nil)
	local counts = if type(payload.counts) == "table" then payload.counts else {}
	local maxPlayers = if type(payload.maxPlayers) == "number"
		then payload.maxPlayers
		else ActiveProfile.session.maxPlayersPerMatch

	local canStartNow = true
	if type(payload.canStartNowByUser) == "table" then
		canStartNow = (payload.canStartNowByUser[uidStr] == true)
	end
	self._canStartNow = canStartNow

	-- Update bottom-center DOORS-Style Boarding Dock
	if self._boardingTitleLabel and self._boardingLaunchBtn and self._boardingExitBtn then
		if myQueuedMode then
			local cnt = counts[myQueuedMode] or 1
			local podName = POD_DISPLAY_NAMES[myQueuedMode] or myQueuedMode
			local prefix = if myBoardedPod ~= nil then tr("BOARDED") else tr("QUEUED")
			local cdStr = ""
			if
				payload.countdownModeId == myQueuedMode
				and type(payload.countdownRemainingSec) == "number"
			then
				cdStr = string.format(
					tr(" — LAUNCH IN %ds"),
					math.max(1, math.ceil(payload.countdownRemainingSec))
				)
			elseif
				myQueuedMode == "GRAND_PRIX" and cnt < ActiveProfile.session.grandPrix.minStart
			then
				cdStr = string.format(
					tr(" • NEED %d • %ds"),
					ActiveProfile.session.grandPrix.minStart - cnt,
					payload.gpRemaining or 0
				)
			end
			self._boardingTitleLabel.Text =
				string.format("%s: %s (%d/%d)%s", prefix, podName, cnt, maxPlayers, cdStr)
			self._boardingTitleLabel.TextColor3 = if myBoardedPod ~= nil
				then COLOR_GOLD
				else COLOR_GREEN

			if canStartNow then
				self._boardingLaunchBtn.Text = tr("LAUNCH NOW!")
				self._boardingLaunchBtn.BackgroundColor3 = COLOR_GOLD
				self._boardingLaunchBtn.TextColor3 = COLOR_DARK
				self._boardingLaunchBtn.Active = true
			else
				self._boardingLaunchBtn.Text = tr("WAITING...")
				self._boardingLaunchBtn.BackgroundColor3 = COLOR_SLATE_MUTED
				self._boardingLaunchBtn.TextColor3 = COLOR_WHITE
				self._boardingLaunchBtn.Active = false
			end
			self._boardingExitBtn.Text = if myBoardedPod ~= nil
				then tr("EXIT POD")
				else tr("LEAVE QUEUE")
		end
	end

	-- Update compact bottom-right Quick Join pill
	if self._primaryBtn then
		if myQueuedMode then
			self._primaryBtn.Text = if canStartNow then tr("LAUNCH NOW!") else tr("BOARDED")
			self._primaryBtn.BackgroundColor3 = if canStartNow
				then COLOR_GOLD
				else COLOR_SLATE_MUTED
			self._primaryBtn.TextColor3 = if canStartNow then COLOR_DARK else COLOR_WHITE
			self._primaryBtn.Active = canStartNow
		else
			self._primaryBtn.Text = tr("QUICK JOIN")
			self._primaryBtn.BackgroundColor3 = COLOR_GREEN
			self._primaryBtn.TextColor3 = COLOR_DARK
			self._primaryBtn.Active = true
		end
	end

	self:_syncVisibility()

	local myRoomCode: string? = if type(payload.playerRoom) == "table"
		then payload.playerRoom[uidStr]
		else nil
	self._inParty = (myRoomCode ~= nil)

	-- Find first open room with available capacity when solo
	local firstOpenCode: string? = nil
	local firstOpenCount = 0
	if not self._inParty and type(payload.rooms) == "table" then
		local openCodes: { string } = {}
		for code, roomInfo in pairs(payload.rooms) do
			if type(roomInfo) == "table" and (roomInfo.memberCount or 0) < maxPlayers then
				table.insert(openCodes, tostring(code))
			end
		end
		table.sort(openCodes)
		if #openCodes > 0 then
			firstOpenCode = openCodes[1]
			local rInfo = payload.rooms[firstOpenCode]
			firstOpenCount = if type(rInfo) == "table" then (rInfo.memberCount or 1) else 1
		end
	end
	self._firstOpenRoomCode = firstOpenCode

	if self._joinRowFrame then
		self._joinRowFrame.Visible = not self._inParty
	end
	if self._roomCodeInput and self._joinPartyBtn and self._quickJoinRoomBtn then
		if self._inParty then
			self._roomCodeInput.Text = ""
			self._quickJoinRoomBtn.Visible = false
		elseif firstOpenCode ~= nil then
			self._roomCodeInput.Size = UDim2.fromOffset(84, 28)
			self._roomCodeInput.PlaceholderText = string.format("%s", firstOpenCode)
			self._joinPartyBtn.Position = UDim2.fromOffset(88, 0)
			self._joinPartyBtn.Size = UDim2.fromOffset(48, 28)
			self._quickJoinRoomBtn.Text =
				string.format(tr("TAP %s (%d/%d)"), firstOpenCode, firstOpenCount, maxPlayers)
			self._quickJoinRoomBtn.Visible = true
		else
			self._roomCodeInput.Size = UDim2.fromOffset(172, 28)
			self._roomCodeInput.PlaceholderText = tr("ROOM CODE")
			self._joinPartyBtn.Position = UDim2.fromOffset(178, 0)
			self._joinPartyBtn.Size = UDim2.fromOffset(68, 28)
			self._quickJoinRoomBtn.Visible = false
		end
	end

	if self._partyStatusLabel and self._partyActionBtn then
		if
			myRoomCode
			and type(payload.rooms) == "table"
			and type(payload.rooms[myRoomCode]) == "table"
		then
			local r = payload.rooms[myRoomCode]
			self._partyStatusLabel.Text =
				string.format(tr("PARTY %s (%d/%d)"), myRoomCode, r.memberCount or 1, maxPlayers)
			self._partyActionBtn.Text = tr("LEAVE PARTY")
			self._partyActionBtn.BackgroundColor3 = COLOR_CRIMSON
		else
			self._partyStatusLabel.Text = tr("PARTY: SOLO")
			self._partyActionBtn.Text = tr("CREATE PARTY")
			self._partyActionBtn.BackgroundColor3 = COLOR_COBALT
		end
	end
	self:SetFirstRun(self._firstRun)
end

function QueueAndPartyUI.SetFirstRun(self: QueueAndPartyUIInstance, first: boolean)
	self._firstRun = first
	if not self._isQueued and self._primaryBtn then
		local guide = first and not self._inParty
		self._primaryBtn.Text = if guide then tr("FIRST RUN") else tr("QUICK JOIN")
		if not self._inParty and self._partyStatusLabel then
			self._partyStatusLabel.Text = if guide then tr("Start here ↓") else tr("PARTY: SOLO")
		end
	end
end

function QueueAndPartyUI.Destroy(self: QueueAndPartyUIInstance)
	self._janitor:Cleanup()
end

return QueueAndPartyUI
