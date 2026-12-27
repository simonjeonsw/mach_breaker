--!strict
-- Studio-Only Dev Inspector Toolbar (`RunService:IsStudio()` guarded)
-- DisplayOrder = 35, compact single-row Top-Center toolbar (34px tall) with `[DEV ▾]` collapse/expand
-- toggle so it NEVER overlaps Roblox's PlayerList (top-right) or Chat (top-left).
-- Completely inert and mounts ZERO UI in live published player servers.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local ResponsiveUIScaler = require(script.Parent.ResponsiveUIScaler)
local UITheme = require(script.Parent.UITheme)

export type DevInspectorCallbacks = {
	onTeleport: (target: "LOBBY" | "DP_SHOWCASE" | "ARENA") -> (),
	onToggleAutoQueue: (nextPaused: boolean) -> (),
}

local COLOR_DARK = UITheme.Colors.SurfaceDark
local COLOR_COBALT = UITheme.Colors.PrimaryCobalt
local COLOR_CYAN = UITheme.Colors.AccentCyan
local COLOR_GOLD = UITheme.Colors.AccentGold
local COLOR_GREEN = UITheme.Colors.PositiveGreen
local COLOR_CRIMSON = UITheme.Colors.AlertCrimson
local COLOR_WHITE = UITheme.Colors.TextPrimary

local EXPANDED_WIDTH = 472
local COLLAPSED_WIDTH = 96

local StudioDevInspectorUI = {}
StudioDevInspectorUI.__index = StudioDevInspectorUI

export type StudioDevInspectorUIInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_gui: ScreenGui?,
		_bar: Frame?,
		_collapseBtn: TextButton?,
		_contentGroup: Frame?,
		_telemetryLabel: TextLabel?,
		_autoQueueBtn: TextButton?,
		_phase: string,
		_queueCount: number,
		_autoQueuePaused: boolean,
		_collapsed: boolean,
		_savedLobbyCollapsed: boolean,
		_raceHudOverlap: boolean,
	},
	StudioDevInspectorUI
))

function StudioDevInspectorUI.new(): StudioDevInspectorUIInstance
	return setmetatable({
		_janitor = Janitor.new(),
		_gui = nil :: ScreenGui?,
		_bar = nil :: Frame?,
		_collapseBtn = nil :: TextButton?,
		_contentGroup = nil :: Frame?,
		_telemetryLabel = nil :: TextLabel?,
		_autoQueueBtn = nil :: TextButton?,
		_phase = "LOBBY",
		_queueCount = 0,
		_autoQueuePaused = (ActiveProfile.session.autoQueueSoloAfterSec <= 0),
		_collapsed = true,
		_savedLobbyCollapsed = true,
		_raceHudOverlap = false,
	}, StudioDevInspectorUI)
end

function StudioDevInspectorUI._render(self: StudioDevInspectorUIInstance)
	if self._bar then
		self._bar.Size =
			UDim2.fromOffset(if self._collapsed then COLLAPSED_WIDTH else EXPANDED_WIDTH, 34)
		if self._raceHudOverlap then
			self._bar.AnchorPoint = Vector2.new(1, 0)
			self._bar.Position = UDim2.new(1, -14, 0, 6)
		else
			self._bar.AnchorPoint = Vector2.new(0.5, 0)
			self._bar.Position = UDim2.new(0.5, 0, 0, 6)
		end
	end
	if self._contentGroup then
		self._contentGroup.Visible = not self._collapsed
	end
	if self._collapseBtn then
		self._collapseBtn.Text = if self._collapsed then "DEV ▸" else "DEV ▾"
	end
	if self._telemetryLabel then
		self._telemetryLabel.Text = string.format("%s | Q:%d", self._phase, self._queueCount)
	end
	local btn = self._autoQueueBtn
	if btn then
		if ActiveProfile.session.autoQueueSoloAfterSec <= 0 then
			btn.Text = "AUTO-Q: OFF"
			btn.BackgroundColor3 = Color3.fromRGB(70, 82, 102)
			btn.TextColor3 = COLOR_WHITE
		elseif self._autoQueuePaused then
			btn.Text = "AUTO-Q: PAUSED"
			btn.BackgroundColor3 = COLOR_CRIMSON
			btn.TextColor3 = COLOR_WHITE
		else
			btn.Text = "AUTO-Q: ON"
			btn.BackgroundColor3 = COLOR_GREEN
			btn.TextColor3 = COLOR_DARK
		end
	end
end

function StudioDevInspectorUI.Init(
	self: StudioDevInspectorUIInstance,
	callbacks: DevInspectorCallbacks
)
	-- Strictly Studio-only guard: never mounts in live production player servers!
	if not RunService:IsStudio() then
		return
	end
	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return
	end
	local playerGui = localPlayer:WaitForChild("PlayerGui", 10)
	if not playerGui then
		return
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "HyperStrideDevInspectorUI"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 35
	gui.Parent = playerGui
	self._janitor:Add(gui, "Destroy")
	self._gui = gui

	-- Compact single-row Top-Center bar (zero overlap with PlayerList or Chat!)
	local bar = Instance.new("Frame")
	bar.Name = "DevInspectorBar"
	bar.AnchorPoint = Vector2.new(0.5, 0)
	bar.Position = UDim2.new(0.5, 0, 0, 6)
	bar.Size = UDim2.fromOffset(EXPANDED_WIDTH, 34)
	bar.BackgroundColor3 = COLOR_DARK
	bar.BackgroundTransparency = 0.14
	bar.Parent = gui
	self._bar = bar

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = bar

	local stroke = Instance.new("UIStroke")
	stroke.Color = COLOR_CYAN
	stroke.Thickness = 1.6
	stroke.Parent = bar

	local collapseBtn = Instance.new("TextButton")
	collapseBtn.Name = "BtnCollapseDev"
	collapseBtn.Position = UDim2.fromOffset(6, 5)
	collapseBtn.Size = UDim2.fromOffset(82, 24)
	collapseBtn.BackgroundColor3 = Color3.fromRGB(32, 44, 66)
	collapseBtn.Font = Enum.Font.GothamBlack
	collapseBtn.TextSize = 10
	collapseBtn.TextColor3 = COLOR_CYAN
	collapseBtn.Text = "DEV ▾"
	collapseBtn.Selectable = true
	collapseBtn.Parent = bar
	local cCorner = Instance.new("UICorner")
	cCorner.CornerRadius = UDim.new(0, 6)
	cCorner.Parent = collapseBtn
	self._collapseBtn = collapseBtn

	local contentGroup = Instance.new("Frame")
	contentGroup.Name = "ButtonRow"
	contentGroup.BackgroundTransparency = 1
	contentGroup.Position = UDim2.fromOffset(94, 4)
	contentGroup.Size = UDim2.new(1, -100, 0, 26)
	contentGroup.Parent = bar
	self._contentGroup = contentGroup

	local rowLayout = Instance.new("UIListLayout")
	rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rowLayout.FillDirection = Enum.FillDirection.Horizontal
	rowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	rowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	rowLayout.Padding = UDim.new(0, 5)
	rowLayout.Parent = contentGroup

	local telemetry = Instance.new("TextLabel")
	telemetry.Name = "TelemetryPill"
	telemetry.Size = UDim2.fromOffset(102, 24)
	telemetry.BackgroundTransparency = 1
	telemetry.Font = Enum.Font.RobotoMono
	telemetry.TextSize = 10
	telemetry.TextTruncate = Enum.TextTruncate.AtEnd
	telemetry.TextXAlignment = Enum.TextXAlignment.Left
	telemetry.TextColor3 = COLOR_GOLD
	telemetry.Text = "LOBBY | Q:0"
	telemetry.LayoutOrder = 1
	telemetry.Parent = contentGroup
	self._telemetryLabel = telemetry

	local order = 1
	local function makeBtn(
		name: string,
		text: string,
		width: number,
		bgColor: Color3,
		txtColor: Color3
	): TextButton
		local b = Instance.new("TextButton")
		b.Name = name
		b.Size = UDim2.fromOffset(width, 24)
		b.BackgroundColor3 = bgColor
		b.Font = Enum.Font.GothamBlack
		b.TextSize = 10
		b.TextColor3 = txtColor
		b.Text = text
		b.Selectable = true
		order += 1
		b.LayoutOrder = order
		b.Parent = contentGroup
		local bc = Instance.new("UICorner")
		bc.CornerRadius = UDim.new(0, 6)
		bc.Parent = b
		return b
	end

	local btnLobby = makeBtn("BtnLobby", "LOBBY", 52, COLOR_COBALT, COLOR_WHITE)
	local btnDpHall = makeBtn("BtnDpHall", "DP HALL", 60, COLOR_CYAN, COLOR_DARK)
	local btnArena = makeBtn("BtnArena", "ARENA", 52, COLOR_GOLD, COLOR_DARK)
	local btnAutoQ = makeBtn("BtnAutoQueue", "AUTO-Q: OFF", 92, COLOR_GREEN, COLOR_DARK)
	self._autoQueueBtn = btnAutoQ

	self._janitor:Add(collapseBtn.Activated:Connect(function()
		self._collapsed = not self._collapsed
		if not self._raceHudOverlap then
			self._savedLobbyCollapsed = self._collapsed
		end
		self:_render()
	end))
	self._janitor:Add(btnLobby.Activated:Connect(function()
		callbacks.onTeleport("LOBBY")
	end))
	self._janitor:Add(btnDpHall.Activated:Connect(function()
		callbacks.onTeleport("DP_SHOWCASE")
	end))
	self._janitor:Add(btnArena.Activated:Connect(function()
		callbacks.onTeleport("ARENA")
	end))
	self._janitor:Add(btnAutoQ.Activated:Connect(function()
		local nextPaused = not self._autoQueuePaused
		self._autoQueuePaused = nextPaused
		self:_render()
		callbacks.onToggleAutoQueue(nextPaused)
	end))

	self._janitor:Add(ResponsiveUIScaler.Attach(gui))
	self:_render()
end

function StudioDevInspectorUI.UpdatePhase(self: StudioDevInspectorUIInstance, phase: string)
	self._phase = phase
	self:_render()
end

function StudioDevInspectorUI.UpdateQueueCount(self: StudioDevInspectorUIInstance, count: number)
	self._queueCount = count
	self:_render()
end

function StudioDevInspectorUI.SetAutoQueuePaused(
	self: StudioDevInspectorUIInstance,
	paused: boolean
)
	self._autoQueuePaused = paused
	self:_render()
end

function StudioDevInspectorUI.SetRaceHudOverlap(
	self: StudioDevInspectorUIInstance,
	raceHudVisible: boolean
)
	if self._raceHudOverlap == raceHudVisible then
		return
	end
	if raceHudVisible then
		self._savedLobbyCollapsed = self._collapsed
		self._raceHudOverlap = true
		self._collapsed = true
	else
		self._raceHudOverlap = false
		self._collapsed = self._savedLobbyCollapsed
	end
	self:_render()
end

function StudioDevInspectorUI.Destroy(self: StudioDevInspectorUIInstance)
	self._janitor:Cleanup()
end

return StudioDevInspectorUI
