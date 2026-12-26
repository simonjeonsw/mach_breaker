--!strict
-- Non-Blocking Animated Toast Notification Stack (`DisplayOrder = 32`, `CoreUISafeInsets`)
-- Anchored top-center cleanly below DevInspector in Lobby (Y = 48px) and below TopBar when racing (Y = 82px).
-- Capped at 3 stacked toasts with TweenService slide/fade-in and auto-dismiss.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ResponsiveUIScaler = require(script.Parent.ResponsiveUIScaler)
local UITheme = require(script.Parent.UITheme)

export type ToastKind = "INFO" | "SUCCESS" | "WARN" | "COINS"

type ActiveToastEntry = {
	wrapper: Frame,
	dismissed: boolean,
}

local MAX_STACKED_TOASTS = 3
local LOBBY_TOP_OFFSET_Y = 48
local RACE_TOP_OFFSET_Y = 82
local DEFAULT_DURATION_SEC = 2.6

local ToastNotificationUI = {}
ToastNotificationUI.__index = ToastNotificationUI

export type ToastNotificationUIInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_gui: ScreenGui?,
		_stackFrame: Frame?,
		_activeToasts: { ActiveToastEntry },
		_seq: number,
		_raceHudVisible: boolean,
	},
	ToastNotificationUI
))

local function styleForKind(kind: string): (Color3, string)
	if kind == "COINS" then
		return UITheme.Colors.AccentGold, "COINS"
	elseif kind == "SUCCESS" then
		return UITheme.Colors.PositiveGreen, "OK"
	elseif kind == "WARN" then
		return UITheme.Colors.AlertCrimson, "NOTICE"
	end
	return UITheme.Colors.AccentCyan, "INFO"
end

function ToastNotificationUI.new(): ToastNotificationUIInstance
	return setmetatable({
		_janitor = Janitor.new(),
		_gui = nil :: ScreenGui?,
		_stackFrame = nil :: Frame?,
		_activeToasts = {} :: { ActiveToastEntry },
		_seq = 0,
		_raceHudVisible = false,
	}, ToastNotificationUI)
end

function ToastNotificationUI.Init(self: ToastNotificationUIInstance)
	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return
	end
	local playerGui = localPlayer:WaitForChild("PlayerGui", 10)
	if not playerGui then
		return
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "HyperStrideToastUI"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 32
	gui.Parent = playerGui
	self._janitor:Add(gui, "Destroy")
	self._gui = gui

	local stack = Instance.new("Frame")
	stack.Name = "ToastStack"
	stack.AnchorPoint = Vector2.new(0.5, 0)
	stack.Position = UDim2.new(0.5, 0, 0, LOBBY_TOP_OFFSET_Y)
	stack.Size = UDim2.fromOffset(420, 128)
	stack.BackgroundTransparency = 1
	stack.Active = false
	stack.Parent = gui
	self._stackFrame = stack

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Top
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 6)
	layout.Parent = stack

	self._janitor:Add(ResponsiveUIScaler.Attach(gui))
end

function ToastNotificationUI.SetRaceHudVisible(
	self: ToastNotificationUIInstance,
	raceHudVisible: boolean
)
	self._raceHudVisible = raceHudVisible
	local stack = self._stackFrame
	if stack then
		local targetY = if raceHudVisible then RACE_TOP_OFFSET_Y else LOBBY_TOP_OFFSET_Y
		stack.Position = UDim2.new(0.5, 0, 0, targetY)
	end
end

function ToastNotificationUI._removeEntry(
	self: ToastNotificationUIInstance,
	entry: ActiveToastEntry
)
	if entry.dismissed then
		return
	end
	entry.dismissed = true
	for i, existing in ipairs(self._activeToasts) do
		if existing == entry then
			table.remove(self._activeToasts, i)
			break
		end
	end
	if entry.wrapper.Parent then
		entry.wrapper:Destroy()
	end
end

function ToastNotificationUI.ShowToast(
	self: ToastNotificationUIInstance,
	kind: string,
	message: string,
	durationSec: number?
)
	local stack = self._stackFrame
	if not stack or type(message) ~= "string" or #message == 0 then
		return
	end

	-- Evict oldest toast immediately when exceeding MAX_STACKED_TOASTS (3)
	while #self._activeToasts >= MAX_STACKED_TOASTS do
		local oldest = self._activeToasts[1]
		if oldest then
			self:_removeEntry(oldest)
		else
			break
		end
	end

	self._seq += 1
	local accentColor, badgeText = styleForKind(kind)
	local holdSec = math.clamp(durationSec or DEFAULT_DURATION_SEC, 1.2, 6.0)

	local wrapper = Instance.new("Frame")
	wrapper.Name = string.format("ToastSlot_%d", self._seq)
	wrapper.Size = UDim2.fromOffset(396, 34)
	wrapper.BackgroundTransparency = 1
	wrapper.Active = false
	wrapper.LayoutOrder = self._seq
	wrapper.Parent = stack

	local card = Instance.new("Frame")
	card.Name = "ToastCard"
	card.AnchorPoint = Vector2.new(0.5, 0)
	card.Position = UDim2.new(0.5, 0, 0, -10)
	card.Size = UDim2.fromScale(1, 1)
	card.BackgroundColor3 = UITheme.Colors.SurfaceDark
	card.BackgroundTransparency = 0.35
	card.Active = false
	card.Parent = wrapper

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = card

	local stroke = Instance.new("UIStroke")
	stroke.Color = accentColor
	stroke.Thickness = 1.8
	stroke.Transparency = 0.35
	stroke.Parent = card

	local badge = Instance.new("TextLabel")
	badge.Name = "KindBadge"
	badge.AnchorPoint = Vector2.new(0, 0.5)
	badge.Position = UDim2.new(0, 8, 0.5, 0)
	badge.Size = UDim2.fromOffset(56, 20)
	badge.BackgroundColor3 = accentColor
	badge.Font = Enum.Font.GothamBlack
	badge.TextSize = 10
	badge.TextColor3 = UITheme.Colors.SurfaceDark
	badge.Text = badgeText
	badge.Active = false
	badge.Parent = card

	local bCorner = Instance.new("UICorner")
	bCorner.CornerRadius = UDim.new(0, 6)
	bCorner.Parent = badge

	local msgLbl = Instance.new("TextLabel")
	msgLbl.Name = "ToastMessage"
	msgLbl.BackgroundTransparency = 1
	msgLbl.Position = UDim2.fromOffset(72, 0)
	msgLbl.Size = UDim2.new(1, -82, 1, 0)
	msgLbl.Font = Enum.Font.GothamBold
	msgLbl.TextSize = 12
	msgLbl.TextXAlignment = Enum.TextXAlignment.Left
	msgLbl.TextTruncate = Enum.TextTruncate.AtEnd
	msgLbl.TextColor3 = UITheme.Colors.TextPrimary
	msgLbl.TextTransparency = 0.3
	msgLbl.Text = message
	msgLbl.Active = false
	msgLbl.Parent = card

	local entry: ActiveToastEntry = {
		wrapper = wrapper,
		dismissed = false,
	}
	table.insert(self._activeToasts, entry)

	local inInfo = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(card, inInfo, {
		Position = UDim2.new(0.5, 0, 0, 0),
		BackgroundTransparency = 0.08,
	}):Play()
	TweenService:Create(stroke, inInfo, { Transparency = 0 }):Play()
	TweenService:Create(msgLbl, inInfo, { TextTransparency = 0 }):Play()

	task.delay(holdSec, function()
		if entry.dismissed or not card.Parent then
			return
		end
		local outInfo = TweenInfo.new(0.20, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		local fadeTw = TweenService:Create(card, outInfo, {
			Position = UDim2.new(0.5, 0, 0, -8),
			BackgroundTransparency = 1,
		})
		TweenService:Create(stroke, outInfo, { Transparency = 1 }):Play()
		TweenService:Create(badge, outInfo, { BackgroundTransparency = 1, TextTransparency = 1 })
			:Play()
		TweenService:Create(msgLbl, outInfo, { TextTransparency = 1 }):Play()
		fadeTw.Completed:Connect(function()
			self:_removeEntry(entry)
		end)
		fadeTw:Play()
	end)
end

function ToastNotificationUI.Destroy(self: ToastNotificationUIInstance)
	table.clear(self._activeToasts)
	self._janitor:Cleanup()
end

return ToastNotificationUI
