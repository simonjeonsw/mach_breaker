--!strict
-- Studio-Only Dev Inspector Toolbar (`RunService:IsStudio()` guarded)
-- DisplayOrder = 35, compact top-right toolbar wrapped with ResponsiveUIScaler.
-- Completely inert and mounts ZERO UI in live published player servers.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local ResponsiveUIScaler = require(script.Parent.ResponsiveUIScaler)

export type DevInspectorCallbacks = {
	onTeleport: (target: "LOBBY" | "DP_SHOWCASE" | "ARENA") -> (),
	onToggleAutoQueue: (nextPaused: boolean) -> (),
}

local COLOR_DARK = Color3.fromRGB(16, 22, 34)
local COLOR_COBALT = Color3.fromRGB(0, 102, 255)
local COLOR_CYAN = Color3.fromRGB(0, 212, 255)
local COLOR_GOLD = Color3.fromRGB(255, 208, 0)
local COLOR_GREEN = Color3.fromRGB(0, 230, 118)
local COLOR_CRIMSON = Color3.fromRGB(255, 46, 76)
local COLOR_WHITE = Color3.fromRGB(255, 255, 255)

local StudioDevInspectorUI = {}
StudioDevInspectorUI.__index = StudioDevInspectorUI

export type StudioDevInspectorUIInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_gui: ScreenGui?,
		_telemetryLabel: TextLabel?,
		_autoQueueBtn: TextButton?,
		_phase: string,
		_queueCount: number,
		_autoQueuePaused: boolean,
	},
	StudioDevInspectorUI
))

function StudioDevInspectorUI.new(): StudioDevInspectorUIInstance
	return setmetatable({
		_janitor = Janitor.new(),
		_gui = nil :: ScreenGui?,
		_telemetryLabel = nil :: TextLabel?,
		_autoQueueBtn = nil :: TextButton?,
		_phase = "LOBBY",
		_queueCount = 0,
		_autoQueuePaused = false,
	}, StudioDevInspectorUI)
end

function StudioDevInspectorUI._render(self: StudioDevInspectorUIInstance)
	if self._telemetryLabel then
		self._telemetryLabel.Text = string.format(
			"PHASE: %s | MODE: %s | Q: %d",
			self._phase,
			string.upper(ActiveProfile.assetMode),
			self._queueCount
		)
	end
	local btn = self._autoQueueBtn
	if btn then
		if self._autoQueuePaused then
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

	local bar = Instance.new("Frame")
	bar.Name = "DevInspectorBar"
	bar.AnchorPoint = Vector2.new(1, 0)
	bar.Position = UDim2.new(1, -12, 0, 6)
	bar.Size = UDim2.fromOffset(336, 62)
	bar.BackgroundColor3 = COLOR_DARK
	bar.BackgroundTransparency = 0.14
	bar.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = bar

	local stroke = Instance.new("UIStroke")
	stroke.Color = COLOR_CYAN
	stroke.Thickness = 1.8
	stroke.Parent = bar

	local telemetry = Instance.new("TextLabel")
	telemetry.Name = "TelemetryPill"
	telemetry.Position = UDim2.fromOffset(8, 4)
	telemetry.Size = UDim2.new(1, -16, 0, 20)
	telemetry.BackgroundTransparency = 1
	telemetry.Font = Enum.Font.RobotoMono
	telemetry.TextSize = 11
	telemetry.TextXAlignment = Enum.TextXAlignment.Left
	telemetry.TextColor3 = COLOR_GOLD
	telemetry.Text = "PHASE: LOBBY | MODE: GREYBOX | Q: 0"
	telemetry.Parent = bar
	self._telemetryLabel = telemetry

	local btnRow = Instance.new("Frame")
	btnRow.Name = "ButtonRow"
	btnRow.BackgroundTransparency = 1
	btnRow.Position = UDim2.fromOffset(8, 28)
	btnRow.Size = UDim2.new(1, -16, 0, 28)
	btnRow.Parent = bar

	local rowLayout = Instance.new("UIListLayout")
	rowLayout.FillDirection = Enum.FillDirection.Horizontal
	rowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	rowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	rowLayout.Padding = UDim.new(0, 5)
	rowLayout.Parent = btnRow

	local function makeBtn(
		name: string,
		text: string,
		width: number,
		bgColor: Color3,
		txtColor: Color3
	): TextButton
		local b = Instance.new("TextButton")
		b.Name = name
		b.Size = UDim2.fromOffset(width, 26)
		b.BackgroundColor3 = bgColor
		b.Font = Enum.Font.GothamBlack
		b.TextSize = 10
		b.TextColor3 = txtColor
		b.Text = text
		b.Selectable = true
		b.Parent = btnRow
		local bc = Instance.new("UICorner")
		bc.CornerRadius = UDim.new(0, 6)
		bc.Parent = b
		return b
	end

	local btnLobby = makeBtn("BtnLobby", "LOBBY", 58, COLOR_COBALT, COLOR_WHITE)
	local btnDpHall = makeBtn("BtnDpHall", "DP HALL", 68, COLOR_CYAN, COLOR_DARK)
	local btnArena = makeBtn("BtnArena", "ARENA", 58, COLOR_GOLD, COLOR_DARK)
	local btnAutoQ = makeBtn("BtnAutoQueue", "AUTO-Q: ON", 120, COLOR_GREEN, COLOR_DARK)
	self._autoQueueBtn = btnAutoQ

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

function StudioDevInspectorUI.Destroy(self: StudioDevInspectorUIInstance)
	self._janitor:Cleanup()
end

return StudioDevInspectorUI
