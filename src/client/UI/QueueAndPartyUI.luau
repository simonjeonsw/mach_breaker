--!strict
-- Lobby Queue Controls, Same-Server Party Room & SocialService Friend Invite Widget
-- DisplayOrder = 20 (above RetentionUI=15, below VerdictUI=25 & ShopUI=30).
-- Anchored cleanly in Bottom-Right during Lobby (auto-hides during active races).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SocialService = game:GetService("SocialService")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)

export type QueueAndPartyCallbacks = {
	onQuickJoin: () -> (),
	onStartNow: () -> (),
	onLeaveQueue: () -> (),
	onCreateParty: () -> (),
	onJoinParty: (roomCode: string) -> (),
	onLeaveParty: () -> (),
}

local COLOR_DARK = Color3.fromRGB(16, 22, 34)
local COLOR_CARD = Color3.fromRGB(26, 35, 52)
local COLOR_COBALT = Color3.fromRGB(0, 102, 255)
local COLOR_GOLD = Color3.fromRGB(255, 208, 0)
local COLOR_GREEN = Color3.fromRGB(0, 230, 118)
local COLOR_CRIMSON = Color3.fromRGB(255, 46, 76)
local COLOR_WHITE = Color3.fromRGB(255, 255, 255)

local QueueAndPartyUI = {}
QueueAndPartyUI.__index = QueueAndPartyUI

export type QueueAndPartyUIInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_gui: ScreenGui?,
		_panel: Frame?,
		_queueStatusLabel: TextLabel?,
		_primaryBtn: TextButton?,
		_leaveQueueBtn: TextButton?,
		_partyStatusLabel: TextLabel?,
		_partyActionBtn: TextButton?,
		_inviteBtn: TextButton?,
		_isQueued: boolean,
		_inParty: boolean,
		_lobbyAllowed: boolean,
	},
	QueueAndPartyUI
))

function QueueAndPartyUI.new(): QueueAndPartyUIInstance
	return setmetatable({
		_janitor = Janitor.new(),
		_gui = nil :: ScreenGui?,
		_panel = nil :: Frame?,
		_queueStatusLabel = nil :: TextLabel?,
		_primaryBtn = nil :: TextButton?,
		_leaveQueueBtn = nil :: TextButton?,
		_partyStatusLabel = nil :: TextLabel?,
		_partyActionBtn = nil :: TextButton?,
		_inviteBtn = nil :: TextButton?,
		_isQueued = false,
		_inParty = false,
		_lobbyAllowed = true,
	}, QueueAndPartyUI)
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

	local panel = Instance.new("Frame")
	panel.Name = "LobbyQueuePartyPanel"
	panel.AnchorPoint = Vector2.new(1, 1)
	panel.Position = UDim2.new(1, -14, 1, -16)
	panel.Size = UDim2.fromOffset(274, 146)
	panel.BackgroundColor3 = COLOR_DARK
	panel.BackgroundTransparency = 0.14
	panel.Parent = gui
	self._panel = panel

	local pCorner = Instance.new("UICorner")
	pCorner.CornerRadius = UDim.new(0, 12)
	pCorner.Parent = panel

	local pStroke = Instance.new("UIStroke")
	pStroke.Color = COLOR_COBALT
	pStroke.Thickness = 2
	pStroke.Parent = panel

	local qStatus = Instance.new("TextLabel")
	qStatus.Name = "QueueStatusLabel"
	qStatus.BackgroundTransparency = 1
	qStatus.Position = UDim2.fromOffset(10, 8)
	qStatus.Size = UDim2.new(1, -20, 0, 22)
	qStatus.Font = Enum.Font.GothamBlack
	qStatus.TextSize = 12
	qStatus.TextXAlignment = Enum.TextXAlignment.Left
	qStatus.TextColor3 = COLOR_GOLD
	qStatus.Text = "WALK TO A GATE OR QUICK JOIN"
	qStatus.Parent = panel
	self._queueStatusLabel = qStatus

	local primaryBtn = Instance.new("TextButton")
	primaryBtn.Name = "QueuePrimaryButton"
	primaryBtn.Position = UDim2.fromOffset(10, 34)
	primaryBtn.Size = UDim2.fromOffset(146, 32)
	primaryBtn.BackgroundColor3 = COLOR_GREEN
	primaryBtn.Font = Enum.Font.GothamBlack
	primaryBtn.TextSize = 12
	primaryBtn.TextColor3 = COLOR_DARK
	primaryBtn.Text = "QUICK JOIN"
	primaryBtn.Parent = panel
	local prCorner = Instance.new("UICorner")
	prCorner.CornerRadius = UDim.new(0, 8)
	prCorner.Parent = primaryBtn
	self._primaryBtn = primaryBtn

	local leaveQBtn = Instance.new("TextButton")
	leaveQBtn.Name = "LeaveQueueButton"
	leaveQBtn.Position = UDim2.fromOffset(162, 34)
	leaveQBtn.Size = UDim2.fromOffset(102, 32)
	leaveQBtn.BackgroundColor3 = COLOR_CARD
	leaveQBtn.Font = Enum.Font.GothamBold
	leaveQBtn.TextSize = 11
	leaveQBtn.TextColor3 = COLOR_WHITE
	leaveQBtn.Text = "LEAVE QUEUE"
	leaveQBtn.Visible = false
	leaveQBtn.Parent = panel
	local lqCorner = Instance.new("UICorner")
	lqCorner.CornerRadius = UDim.new(0, 8)
	lqCorner.Parent = leaveQBtn
	self._leaveQueueBtn = leaveQBtn

	local partyStatus = Instance.new("TextLabel")
	partyStatus.Name = "PartyStatusLabel"
	partyStatus.BackgroundTransparency = 1
	partyStatus.Position = UDim2.fromOffset(10, 72)
	partyStatus.Size = UDim2.new(0.56, 0, 0, 26)
	partyStatus.Font = Enum.Font.GothamBold
	partyStatus.TextSize = 11
	partyStatus.TextXAlignment = Enum.TextXAlignment.Left
	partyStatus.TextTruncate = Enum.TextTruncate.AtEnd
	partyStatus.TextColor3 = Color3.fromRGB(220, 232, 248)
	partyStatus.Text = "PARTY: SOLO"
	partyStatus.Parent = panel
	self._partyStatusLabel = partyStatus

	local partyBtn = Instance.new("TextButton")
	partyBtn.Name = "PartyActionButton"
	partyBtn.AnchorPoint = Vector2.new(1, 0)
	partyBtn.Position = UDim2.new(1, -10, 0, 72)
	partyBtn.Size = UDim2.fromOffset(102, 26)
	partyBtn.BackgroundColor3 = COLOR_COBALT
	partyBtn.Font = Enum.Font.GothamBlack
	partyBtn.TextSize = 11
	partyBtn.TextColor3 = COLOR_WHITE
	partyBtn.Text = "CREATE PARTY"
	partyBtn.Parent = panel
	local pbCorner = Instance.new("UICorner")
	pbCorner.CornerRadius = UDim.new(0, 7)
	pbCorner.Parent = partyBtn
	self._partyActionBtn = partyBtn

	local inviteBtn = Instance.new("TextButton")
	inviteBtn.Name = "InviteFriendsButton"
	inviteBtn.AnchorPoint = Vector2.new(0.5, 1)
	inviteBtn.Position = UDim2.new(0.5, 0, 1, -10)
	inviteBtn.Size = UDim2.new(1, -20, 0, 30)
	inviteBtn.BackgroundColor3 = COLOR_GOLD
	inviteBtn.Font = Enum.Font.GothamBlack
	inviteBtn.TextSize = 11
	inviteBtn.TextColor3 = COLOR_DARK
	inviteBtn.Text =
		string.format("INVITE FRIENDS (+%d%% PARTY COINS)", ActiveProfile.session.partyCoinBonusPct)
	inviteBtn.Parent = panel
	local invCorner = Instance.new("UICorner")
	invCorner.CornerRadius = UDim.new(0, 8)
	invCorner.Parent = inviteBtn
	self._inviteBtn = inviteBtn

	self._janitor:Add(primaryBtn.Activated:Connect(function()
		if self._isQueued then
			callbacks.onStartNow()
		else
			callbacks.onQuickJoin()
		end
	end))

	self._janitor:Add(leaveQBtn.Activated:Connect(function()
		callbacks.onLeaveQueue()
	end))

	self._janitor:Add(partyBtn.Activated:Connect(function()
		if self._inParty then
			callbacks.onLeaveParty()
		else
			callbacks.onCreateParty()
		end
	end))

	self._janitor:Add(inviteBtn.Activated:Connect(function()
		if localPlayer then
			pcall(function()
				SocialService:PromptGameInvite(localPlayer)
			end)
		end
	end))
end

function QueueAndPartyUI.SetLobbyAllowed(self: QueueAndPartyUIInstance, allowed: boolean)
	self._lobbyAllowed = allowed
	if self._panel then
		self._panel.Visible = allowed
	end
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

	self._isQueued = (myQueuedMode ~= nil)
	local counts = if type(payload.counts) == "table" then payload.counts else {}
	local maxPlayers = if type(payload.maxPlayers) == "number"
		then payload.maxPlayers
		else ActiveProfile.session.maxPlayersPerMatch

	if self._queueStatusLabel and self._primaryBtn and self._leaveQueueBtn then
		if myQueuedMode then
			local cnt = counts[myQueuedMode] or 1
			local cdStr = ""
			if
				payload.countdownModeId == myQueuedMode
				and type(payload.countdownRemainingSec) == "number"
			then
				cdStr =
					string.format(" (%ds)", math.max(1, math.ceil(payload.countdownRemainingSec)))
			end
			self._queueStatusLabel.Text =
				string.format("QUEUED: %s %d/%d%s", myQueuedMode, cnt, maxPlayers, cdStr)
			self._queueStatusLabel.TextColor3 = COLOR_GREEN
			self._primaryBtn.Text = "START NOW!"
			self._primaryBtn.BackgroundColor3 = COLOR_GOLD
			self._leaveQueueBtn.Visible = true
		else
			self._queueStatusLabel.Text = "WALK TO A GATE OR QUICK JOIN"
			self._queueStatusLabel.TextColor3 = COLOR_GOLD
			self._primaryBtn.Text = "QUICK JOIN"
			self._primaryBtn.BackgroundColor3 = COLOR_GREEN
			self._leaveQueueBtn.Visible = false
		end
	end

	local myRoomCode: string? = if type(payload.playerRoom) == "table"
		then payload.playerRoom[uidStr]
		else nil
	self._inParty = (myRoomCode ~= nil)

	if self._partyStatusLabel and self._partyActionBtn then
		if
			myRoomCode
			and type(payload.rooms) == "table"
			and type(payload.rooms[myRoomCode]) == "table"
		then
			local r = payload.rooms[myRoomCode]
			self._partyStatusLabel.Text =
				string.format("PARTY %s (%d/%d)", myRoomCode, r.memberCount or 1, maxPlayers)
			self._partyActionBtn.Text = "LEAVE PARTY"
			self._partyActionBtn.BackgroundColor3 = COLOR_CRIMSON
		else
			self._partyStatusLabel.Text = "PARTY: SOLO"
			self._partyActionBtn.Text = "CREATE PARTY"
			self._partyActionBtn.BackgroundColor3 = COLOR_COBALT
		end
	end
end

function QueueAndPartyUI.Destroy(self: QueueAndPartyUIInstance)
	self._janitor:Cleanup()
end

return QueueAndPartyUI
