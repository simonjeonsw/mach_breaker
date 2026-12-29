--!strict
local tr = require(script.Parent.Language)
local timingHud = require(script.Parent.TimingHud)
-- SafeArea HUD Controller (`CoreUISafeInsets`)
-- Fix #3: TopBar constrained safely clear of top-left CoreGui/Chat region; zero hardcoded event constants.
-- Deliverable 9: Unmistakable Visual Rhythm/Cadence Guide for BOTH PC keyboard & mobile touch:
--   - OnPadPulse() illuminates the NEXT target pad in bright Solar Gold (#FFD000)
--   - Live Cadence Sweet-Spot Meter (0-9 Hz Cobalt | 10-15.5 Hz Gold OPTIMAL! | >16 Hz Red OVERHEAT/CAP)
--   - "ALTERNATE STREAK xN (KEEP <0.35s)" label
--   - ProgressTrack with clear YOU, MAGLEV, and 70% OD tick labels.

local Players = game:GetService("Players")
local touch = game:GetService("UserInputService").TouchEnabled
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local UIStateResolver = require(ReplicatedStorage.Shared.MathCore.UIStateResolver)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local ResponsiveUIScaler = require(script.Parent.ResponsiveUIScaler)
local UITheme = require(script.Parent.UITheme)

local COLOR_COBALT = UITheme.Colors.PrimaryCobalt
local COLOR_GOLD = UITheme.Colors.AccentGold
local COLOR_CRIMSON = UITheme.Colors.AlertCrimson
local COLOR_GREEN = UITheme.Colors.PositiveGreen
local COLOR_DARK_BG = UITheme.Colors.SurfaceDark
local COLOR_WHITE = UITheme.Colors.TextPrimary

local ANTI_MACRO_CAP_HZ = ActiveProfile.security.antiMacroMaxInputsPerSec
local MAX_CADENCE_HZ = ANTI_MACRO_CAP_HZ + 2.0

local HudController = {}
HudController.__index = HudController

export type HudControllerInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_gui: ScreenGui?,
		_topBar: Frame?,
		_utilityStrip: Frame?,
		_dock: Frame?,
		_timerLabel: TextLabel?,
		_phaseLabel: TextLabel?,
		_comboLabel: TextLabel?,
		_cadenceBg: Frame?,
		_cadenceNeedle: Frame?,
		_cadenceLabel: TextLabel?,
		_gaugeBg: Frame?,
		_gaugeFill: Frame?,
		_playerTag: TextLabel?,
		_playerDot: Frame?,
		_maglevDot: Frame?,
		_maglevTag: TextLabel?,
		_overdriveTick: Frame?,
		_vfxButton: TextButton?,
		_audioMuteButton: TextButton?,
		_audioMuted: boolean,
		_leftPad: TextButton?,
		_rightPad: TextButton?,
		_centerPad: TextButton?,
		_leftStroke: UIStroke?,
		_rightStroke: UIStroke?,
		_centerStroke: UIStroke?,
		_activeEventId: string,
		_gliderPhase: string,
		_ev00OverdriveNorm: number,
		_ev01AngleMin: number,
		_ev01AngleMax: number,
		_ev01AngleOptimal: number,
		_ev01AngleTol: number,
		_ev01CanyonMaxMeters: number,
		_ev01WorldRecordMeters: number,
		_ev01RunwayDurationSec: number,
		_ev01MinRunwayLaunchFrac: number,
		_ev02TotalSlabs: number,
		_tapTimestamps: { number },
		_displayHz: number,
		_cadenceKey: number,
		_mistimeFlashUntil: number,
		_leftFlashUntil: number,
		_rightFlashUntil: number,
		_lastReceipt: string,
		_centerFlashUntil: number,
		_expectedNextMask: number,
	},
	HudController
))

local function readProfileEventParams(): (
	number,
	number,
	number,
	number,
	number,
	number,
	number,
	number,
	number,
	number
)
	local odNorm = 0.6953
	local angleMin = 15.0
	local angleMax = 65.0
	local angleOpt = 42.0
	local angleTol = 8.5
	local canyonMax = 680.0
	local gliderWr = 600.0
	local runwayDurationSec = 7.0
	local minRunwayLaunchFrac = 0.35
	local totalSlabs = 24

	for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
		if ev.id == "slice_01_turbo_sprint" then
			odNorm = (ev.parameters.overdriveTriggerNorm :: number?) or odNorm
		elseif ev.id == "ev01_aero_glider" then
			angleMin = (ev.parameters.angleMinDeg :: number?) or angleMin
			angleMax = (ev.parameters.angleMaxDeg :: number?) or angleMax
			angleOpt = (ev.parameters.optimalAngleDeg :: number?) or angleOpt
			angleTol = (ev.parameters.optimalToleranceDeg :: number?) or angleTol
			canyonMax = (ev.parameters.canyonMaxMeters :: number?) or canyonMax
			gliderWr = ev.defaultWorldRecord or gliderWr
			runwayDurationSec = (ev.parameters.runwayDurationSec :: number?) or runwayDurationSec
			minRunwayLaunchFrac = ev.parameters.minRunwayLaunchFrac :: number?
				or minRunwayLaunchFrac
		elseif ev.id == "ev02_tower_breaker" then
			totalSlabs = (ev.parameters.totalSlabs :: number?) or totalSlabs
		end
	end
	return odNorm,
		angleMin,
		angleMax,
		angleOpt,
		angleTol,
		canyonMax,
		gliderWr,
		runwayDurationSec,
		minRunwayLaunchFrac,
		totalSlabs
end

function HudController.new(): HudControllerInstance
	local odNorm, angleMin, angleMax, angleOpt, angleTol, canyonMax, gliderWr, runwayDur, minLaunchFrac, totalSlabs =
		readProfileEventParams()
	return setmetatable({
		_janitor = Janitor.new(),
		_gui = nil :: ScreenGui?,
		_topBar = nil :: Frame?,
		_utilityStrip = nil :: Frame?,
		_dock = nil :: Frame?,
		_timerLabel = nil :: TextLabel?,
		_phaseLabel = nil :: TextLabel?,
		_comboLabel = nil :: TextLabel?,
		_cadenceBg = nil :: Frame?,
		_cadenceNeedle = nil :: Frame?,
		_cadenceLabel = nil :: TextLabel?,
		_gaugeBg = nil :: Frame?,
		_gaugeFill = nil :: Frame?,
		_playerTag = nil :: TextLabel?,
		_playerDot = nil :: Frame?,
		_maglevDot = nil :: Frame?,
		_maglevTag = nil :: TextLabel?,
		_overdriveTick = nil :: Frame?,
		_vfxButton = nil :: TextButton?,
		_audioMuteButton = nil :: TextButton?,
		_audioMuted = false,
		_leftPad = nil :: TextButton?,
		_rightPad = nil :: TextButton?,
		_centerPad = nil :: TextButton?,
		_leftStroke = nil :: UIStroke?,
		_rightStroke = nil :: UIStroke?,
		_centerStroke = nil :: UIStroke?,
		_activeEventId = "slice_01_turbo_sprint",
		_gliderPhase = "RUNWAY",
		_ev00OverdriveNorm = odNorm,
		_ev01AngleMin = angleMin,
		_ev01AngleMax = angleMax,
		_ev01AngleOptimal = angleOpt,
		_ev01AngleTol = angleTol,
		_ev01CanyonMaxMeters = canyonMax,
		_ev01WorldRecordMeters = gliderWr,
		_ev01RunwayDurationSec = runwayDur,
		_ev01MinRunwayLaunchFrac = minLaunchFrac,
		_ev02TotalSlabs = totalSlabs,
		_tapTimestamps = {} :: { number },
		_displayHz = 0,
		_cadenceKey = -1,
		_mistimeFlashUntil = 0,
		_leftFlashUntil = 0,
		_rightFlashUntil = 0,
		_lastReceipt = "",
		_centerFlashUntil = 0,
		_expectedNextMask = GameTypes.ACTION_LEFT,
	}, HudController)
end

local function makeThumbPad(
	name: string,
	text: string,
	anchor: Vector2,
	pos: UDim2,
	parent: Instance
): (TextButton, UIStroke)
	local btn = Instance.new("TextButton")
	btn.Visible = false
	btn.Name = name
	btn.AnchorPoint = anchor
	btn.Position = pos
	btn.Size = UDim2.fromOffset(136, 136)
	btn.BackgroundColor3 = COLOR_DARK_BG
	btn.BackgroundTransparency = 0.2
	btn.Text = text
	btn.TextColor3 = COLOR_WHITE
	btn.Font = Enum.Font.GothamBlack
	btn.TextSize = 24
	btn.AutoButtonColor = true
	btn.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 20)
	corner.Parent = btn

	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Thickness = 4
	stroke.Color = COLOR_COBALT
	stroke.Parent = btn

	return btn, stroke
end

function HudController.Init(
	self: HudControllerInstance,
	onThumbPulse: (actionMask: number) -> (),
	onCycleVfx: () -> string,
	onToggleAudioMute: (() -> boolean)?
)
	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return
	end
	local playerGui = localPlayer:WaitForChild("PlayerGui", 10)
	if not playerGui then
		return
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "HyperStrideHUD"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.IgnoreGuiInset = false
	gui.DisplayOrder = 10
	gui.Parent = playerGui
	self._janitor:Add(gui, "Destroy")
	self._gui = gui
	local chat = game:GetService("TextChatService"):FindFirstChildOfClass("ChatWindowConfiguration")
	if chat then
		local oldWidth, oldHeight = chat.WidthScale, chat.HeightScale
		local function resizeChat()
			local compact = touch or gui.AbsoluteSize.X < ActiveProfile.uiTheme.referenceWidthPx
			chat.WidthScale = if compact
				then math.min(oldWidth, ActiveProfile.uiTheme.compactChatWidthScale)
				else oldWidth
			chat.HeightScale = if touch
				then math.min(oldHeight, ActiveProfile.uiTheme.touchChatHeightScale)
				else oldHeight
		end
		self._janitor:Add(gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(resizeChat))
		self._janitor:Add(function()
			chat.WidthScale = oldWidth
			chat.HeightScale = oldHeight
		end)
		resizeChat()
	end

	-- Top Status Bar (hidden in Lobby; shown ONLY during active races & spectating!)
	local topBar = Instance.new("Frame")
	topBar.Name = "TopBar"
	topBar.AnchorPoint = Vector2.new(0.5, 0)
	topBar.Position = UDim2.new(0.5, 0, 0, 6)
	topBar.Size = UDim2.new(0.50, 0, 0, 66)
	topBar.BackgroundColor3 = COLOR_DARK_BG
	topBar.BackgroundTransparency = 0.22
	topBar.Visible = false
	topBar.Parent = gui
	self._topBar = topBar

	local topConstraint = Instance.new("UISizeConstraint")
	topConstraint.MinSize = Vector2.new(430, 66)
	topConstraint.MaxSize = Vector2.new(600, 66)
	topConstraint.Parent = topBar

	local topCorner = Instance.new("UICorner")
	topCorner.CornerRadius = UDim.new(0, 12)
	topCorner.Parent = topBar

	local timerLabel = Instance.new("TextLabel")
	timerLabel.Name = "TimerLabel"
	timerLabel.Position = UDim2.new(0, 14, 0, 4)
	timerLabel.Size = UDim2.new(0.28, 0, 0, 26)
	timerLabel.BackgroundTransparency = 1
	timerLabel.Font = Enum.Font.RobotoMono
	timerLabel.TextSize = 21
	timerLabel.TextColor3 = COLOR_GOLD
	timerLabel.TextXAlignment = Enum.TextXAlignment.Left
	timerLabel.Text = "00.00s"
	timerLabel.Parent = topBar
	self._timerLabel = timerLabel

	local phaseLabel = Instance.new("TextLabel")
	phaseLabel.Name = "PhaseLabel"
	phaseLabel.AnchorPoint = Vector2.new(0.5, 0)
	phaseLabel.Position = UDim2.new(0.56, 0, 0, 4)
	phaseLabel.Size = UDim2.new(0.58, 0, 0, 26)
	phaseLabel.BackgroundTransparency = 1
	phaseLabel.Font = Enum.Font.GothamBlack
	phaseLabel.TextSize = 14
	phaseLabel.TextTruncate = Enum.TextTruncate.AtEnd
	phaseLabel.TextColor3 = COLOR_WHITE
	phaseLabel.Text = "LOBBY"
	phaseLabel.Parent = topBar
	self._phaseLabel = phaseLabel

	-- Bottom-Left Compact Utility Strip (SFX + VFX toggles, clear of Chat, PlayerList & Shop button!)
	local utilityStrip = Instance.new("Frame")
	utilityStrip.Name = "BottomLeftUtilityStrip"
	local dock = Instance.new("Frame")
	dock.Name = "ChromeDock"
	dock.Visible = false
	dock.BackgroundTransparency = 1
	dock.AnchorPoint = Vector2.new(0, 1)
	dock.Size = UDim2.fromOffset(162, 144)
	dock.Position = UDim2.new(0, 14, 1, -18)
	dock.Parent = gui
	self._dock = dock
	local stack = Instance.new("UIListLayout")
	stack.SortOrder = Enum.SortOrder.LayoutOrder
	stack.VerticalAlignment = Enum.VerticalAlignment.Bottom
	stack.Padding = UDim.new(0, 6)
	stack.Parent = dock
	utilityStrip.LayoutOrder = 1
	utilityStrip.Size = UDim2.fromOffset(162, 26)
	utilityStrip.BackgroundTransparency = 1
	utilityStrip.Parent = dock
	self._utilityStrip = utilityStrip

	local utilLayout = Instance.new("UIListLayout")
	utilLayout.SortOrder = Enum.SortOrder.LayoutOrder
	utilLayout.FillDirection = Enum.FillDirection.Horizontal
	utilLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	utilLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	utilLayout.Padding = UDim.new(0, 6)
	utilLayout.Parent = utilityStrip

	-- Audio Mute Toggle Pill (TASK-041 [P1-6])
	local muteBtn = Instance.new("TextButton")
	muteBtn.LayoutOrder = 1
	muteBtn.Name = "AudioMutePill"
	muteBtn.Size = UDim2.fromOffset(72, 24)
	muteBtn.BackgroundColor3 = COLOR_GREEN
	muteBtn.Font = Enum.Font.GothamBlack
	muteBtn.TextSize = 11
	muteBtn.TextColor3 = COLOR_DARK_BG
	muteBtn.Text = tr("SFX: ON")
	muteBtn.Selectable = true
	muteBtn.Parent = utilityStrip
	local muteCorner = Instance.new("UICorner")
	muteCorner.CornerRadius = UDim.new(0, 8)
	muteCorner.Parent = muteBtn
	self._audioMuteButton = muteBtn

	self._janitor:Add(muteBtn.Activated:Connect(function()
		if onToggleAudioMute then
			local nextMuted = onToggleAudioMute()
			self:SetAudioMuted(nextMuted)
		end
	end))

	-- 4-Level VFX Quality Toggle Pill
	local vfxBtn = Instance.new("TextButton")
	vfxBtn.LayoutOrder = 2
	vfxBtn.Name = "VfxQualityPill"
	vfxBtn.Size = UDim2.fromOffset(78, 24)
	vfxBtn.BackgroundColor3 = COLOR_COBALT
	vfxBtn.Font = Enum.Font.GothamBold
	vfxBtn.TextSize = 11
	vfxBtn.TextColor3 = COLOR_WHITE
	vfxBtn.Text = "VFX: High"
	vfxBtn.Selectable = true
	vfxBtn.Parent = utilityStrip
	local vfxCorner = Instance.new("UICorner")
	vfxCorner.CornerRadius = UDim.new(0, 8)
	vfxCorner.Parent = vfxBtn
	self._vfxButton = vfxBtn

	self._janitor:Add(vfxBtn.Activated:Connect(function()
		local nextQuality = onCycleVfx()
		vfxBtn.Text = "VFX: " .. nextQuality
	end))

	-- Upgraded 100m Mini Progress Bar + YOU / MAGLEV / 70% Overdrive Tick Labels
	local progBg = Instance.new("Frame")
	progBg.Name = "ProgressTrack"
	progBg.AnchorPoint = Vector2.new(0.5, 1)
	progBg.Position = UDim2.new(0.5, 0, 1, -14)
	progBg.Size = UDim2.new(0.90, 0, 0, 8)
	progBg.BackgroundColor3 = Color3.fromRGB(50, 60, 80)
	progBg.Parent = topBar
	local progCorner = Instance.new("UICorner")
	progCorner.CornerRadius = UDim.new(1, 0)
	progCorner.Parent = progBg

	-- 70% Overdrive tick marker
	local odTick = Instance.new("Frame")
	odTick.Name = "OverdriveTick"
	odTick.AnchorPoint = Vector2.new(0.5, 0.5)
	odTick.Position = UDim2.new(self._ev00OverdriveNorm, 0, 0.5, 0)
	odTick.Size = UDim2.fromOffset(3, 14)
	odTick.BackgroundColor3 = COLOR_GOLD
	odTick.BorderSizePixel = 0
	odTick.Parent = progBg
	self._overdriveTick = odTick

	local odLbl = Instance.new("TextLabel")
	odLbl.Name = "OverdriveTickLabel"
	odLbl.AnchorPoint = Vector2.new(0.5, 0)
	odLbl.Position = UDim2.new(0.5, 0, 1, 1)
	odLbl.Size = UDim2.fromOffset(48, 12)
	odLbl.BackgroundTransparency = 1
	odLbl.Font = Enum.Font.GothamBlack
	odLbl.TextSize = 9
	odLbl.TextColor3 = COLOR_GOLD
	odLbl.Text = "70% OD"
	odLbl.Parent = odTick

	local maglevDot = Instance.new("Frame")
	maglevDot.Name = "MaglevMarker"
	maglevDot.AnchorPoint = Vector2.new(0.5, 0.5)
	maglevDot.Position = UDim2.new(0, 0, 0.5, 0)
	maglevDot.Size = UDim2.fromOffset(10, 10)
	maglevDot.BackgroundColor3 = Color3.fromRGB(0, 212, 255)
	maglevDot.Parent = progBg
	local mCorner = Instance.new("UICorner")
	mCorner.CornerRadius = UDim.new(1, 0)
	mCorner.Parent = maglevDot
	self._maglevDot = maglevDot

	local maglevTag = Instance.new("TextLabel")
	maglevTag.Name = "MaglevTag"
	maglevTag.AnchorPoint = Vector2.new(0.5, 0)
	maglevTag.Position = UDim2.new(0.5, 0, 1, 1)
	maglevTag.Size = UDim2.fromOffset(46, 11)
	maglevTag.BackgroundTransparency = 1
	maglevTag.Font = Enum.Font.GothamBold
	maglevTag.TextSize = 9
	maglevTag.TextColor3 = Color3.fromRGB(0, 212, 255)
	maglevTag.Text = tr("MAGLEV")
	maglevTag.Parent = maglevDot
	self._maglevTag = maglevTag

	local playerDot = Instance.new("Frame")
	playerDot.Name = "PlayerMarker"
	playerDot.AnchorPoint = Vector2.new(0.5, 0.5)
	playerDot.Position = UDim2.new(0, 0, 0.5, 0)
	playerDot.Size = UDim2.fromOffset(13, 13)
	playerDot.BackgroundColor3 = COLOR_GOLD
	playerDot.ZIndex = 3
	playerDot.Parent = progBg
	local pCorner = Instance.new("UICorner")
	pCorner.CornerRadius = UDim.new(1, 0)
	pCorner.Parent = playerDot
	self._playerDot = playerDot

	local youTag = Instance.new("TextLabel")
	youTag.Name = "YouTag"
	youTag.AnchorPoint = Vector2.new(0.5, 1)
	youTag.Position = UDim2.new(0.5, 0, 0, -1)
	youTag.Size = UDim2.fromOffset(32, 11)
	youTag.BackgroundTransparency = 1
	youTag.Font = Enum.Font.GothamBlack
	youTag.TextSize = 9
	youTag.TextColor3 = COLOR_GOLD
	youTag.Text = tr("YOU")
	youTag.ZIndex = 3
	youTag.Parent = playerDot
	self._playerTag = youTag

	-- Bottom Center Kinetic Gauge
	local gaugeBg = Instance.new("Frame")
	gaugeBg.Name = "KineticGaugeBg"
	gaugeBg.AnchorPoint = Vector2.new(0.5, 1)
	gaugeBg.Position = UDim2.new(0.5, 0, 1, -20)
	gaugeBg.Size = UDim2.new(0.36, 0, 0, 22)
	gaugeBg.BackgroundColor3 = COLOR_DARK_BG
	gaugeBg.BackgroundTransparency = 0.18
	gaugeBg.Visible = false
	gaugeBg.Parent = gui
	local gCorner = Instance.new("UICorner")
	gCorner.CornerRadius = UDim.new(0, 8)
	gCorner.Parent = gaugeBg
	self._gaugeBg = gaugeBg

	local gaugeFill = Instance.new("Frame")
	gaugeFill.Name = "GaugeFill"
	gaugeFill.Size = UDim2.new(0, 0, 1, 0)
	gaugeFill.BackgroundColor3 = COLOR_COBALT
	gaugeFill.Parent = gaugeBg
	local gfCorner = Instance.new("UICorner")
	gfCorner.CornerRadius = UDim.new(0, 8)
	gfCorner.Parent = gaugeFill
	self._gaugeFill = gaugeFill

	-- Deliverable 9: Compact Live Cadence Sweet-Spot Meter right above the Kinetic Gauge
	local cadenceBg = Instance.new("Frame")
	cadenceBg.Name = "CadenceSweetSpotMeter"
	cadenceBg.AnchorPoint = Vector2.new(0.5, 1)
	cadenceBg.Position = UDim2.new(0.5, 0, 1, -48)
	cadenceBg.Size = UDim2.new(0.36, 0, 0, 16)
	cadenceBg.BackgroundColor3 = COLOR_DARK_BG
	cadenceBg.BackgroundTransparency = 0.15
	cadenceBg.Visible = false
	cadenceBg.Parent = gui
	local cCorner = Instance.new("UICorner")
	cCorner.CornerRadius = UDim.new(0, 6)
	cCorner.Parent = cadenceBg
	self._cadenceBg = cadenceBg

	-- Zone 1: 0 - 9 Hz Cobalt Ramp (0.00 .. 0.50)
	local zRamp = Instance.new("Frame")
	zRamp.Name = "ZoneRamp"
	zRamp.Position = UDim2.fromScale(0, 0)
	zRamp.Size = UDim2.fromScale(9 / MAX_CADENCE_HZ, 1)
	zRamp.BackgroundColor3 = COLOR_COBALT
	zRamp.BackgroundTransparency = 0.45
	zRamp.BorderSizePixel = 0
	zRamp.Parent = cadenceBg

	-- Zone 2: 10 - (cap-0.5) Hz Bright Gold OPTIMAL!
	local optMaxHz = math.max(10.5, ANTI_MACRO_CAP_HZ - 0.5)
	local zOpt = Instance.new("Frame")
	zOpt.Name = "ZoneOptimal"
	zOpt.Position = UDim2.fromScale(10 / MAX_CADENCE_HZ, 0)
	zOpt.Size = UDim2.fromScale((optMaxHz - 10) / MAX_CADENCE_HZ, 1)
	zOpt.BackgroundColor3 = COLOR_GOLD
	zOpt.BackgroundTransparency = 0.2
	zOpt.BorderSizePixel = 0
	zOpt.Parent = cadenceBg

	-- Zone 3: > cap Hz Red OVERHEAT / CAP
	local zCap = Instance.new("Frame")
	zCap.Name = "ZoneOverheat"
	zCap.Position = UDim2.fromScale(ANTI_MACRO_CAP_HZ / MAX_CADENCE_HZ, 0)
	zCap.Size = UDim2.fromScale((MAX_CADENCE_HZ - ANTI_MACRO_CAP_HZ) / MAX_CADENCE_HZ, 1)
	zCap.BackgroundColor3 = COLOR_CRIMSON
	zCap.BackgroundTransparency = 0.22
	zCap.BorderSizePixel = 0
	zCap.Parent = cadenceBg

	-- Moving cadence needle
	local needle = Instance.new("Frame")
	needle.Name = "CadenceNeedle"
	needle.AnchorPoint = Vector2.new(0.5, 0.5)
	needle.Position = UDim2.fromScale(0, 0.5)
	needle.Size = UDim2.fromOffset(5, 20)
	needle.BackgroundColor3 = COLOR_WHITE
	needle.BorderSizePixel = 0
	needle.ZIndex = 4
	needle.Parent = cadenceBg
	local nCorner = Instance.new("UICorner")
	nCorner.CornerRadius = UDim.new(1, 0)
	nCorner.Parent = needle
	self._cadenceNeedle = needle

	local cadenceLbl = Instance.new("TextLabel")
	cadenceLbl.Name = "CadenceReadout"
	cadenceLbl.Size = UDim2.fromScale(1, 1)
	cadenceLbl.BackgroundTransparency = 1
	cadenceLbl.Font = Enum.Font.GothamBlack
	cadenceLbl.TextSize = 11
	cadenceLbl.TextColor3 = COLOR_WHITE
	cadenceLbl.TextStrokeTransparency = 0.3
	cadenceLbl.Text = "CADENCE: 0.0 Hz  (TARGET 10-15.5 Hz)"
	cadenceLbl.ZIndex = 5
	cadenceLbl.Parent = cadenceBg
	self._cadenceLabel = cadenceLbl

	local comboLabel = Instance.new("TextLabel")
	comboLabel.Name = "ComboLabel"
	comboLabel.AnchorPoint = Vector2.new(0.5, 1)
	comboLabel.Position = UDim2.new(0.5, 0, 1, -70)
	comboLabel.Size = UDim2.new(0.46, 0, 0, 24)
	comboLabel.BackgroundTransparency = 1
	comboLabel.Font = Enum.Font.GothamBlack
	comboLabel.TextSize = 17
	comboLabel.TextColor3 = COLOR_GOLD
	comboLabel.Text = "ALTERNATE [A / D] OR [L / R]"
	comboLabel.Visible = false
	comboLabel.Parent = gui
	self._comboLabel = comboLabel

	-- Mobile 136x136pt Left & Right Thumb Pads (also echo PC keyboard A/D, J/L, Arrows!)
	local leftPad, leftStroke = makeThumbPad(
		"LeftThumbPad",
		if touch then tr("LEFT") else tr("LEFT\n[A]"),
		Vector2.new(0, 1),
		UDim2.new(0, 16, 1, -16),
		gui
	)
	local rightPad, rightStroke = makeThumbPad(
		"RightThumbPad",
		if touch then tr("RIGHT") else tr("RIGHT\n[D]"),
		Vector2.new(1, 1),
		UDim2.new(1, -16, 1, -16),
		gui
	)
	local centerPad, centerStroke = makeThumbPad(
		"CenterTimingPad",
		"ACTION\n[SPACE]",
		Vector2.new(1, 1),
		UDim2.new(1, -16, 1, -168),
		gui
	)
	centerPad.Size = UDim2.fromOffset(136, 92)
	centerPad.BackgroundColor3 = COLOR_GOLD
	centerPad.TextColor3 = COLOR_DARK_BG
	centerPad.Visible = false
	centerStroke.Color = COLOR_WHITE

	self._leftPad = leftPad
	self._rightPad = rightPad
	self._centerPad = centerPad
	self._leftStroke = leftStroke
	self._rightStroke = rightStroke
	self._centerStroke = centerStroke

	-- TASK-041 [P1-6]: Multi-touch InputBegan bindings so rapid alternating two-thumb mobile tapping never drops inputs
	local function bindThumbInput(btn: TextButton, mask: number)
		self._janitor:Add(btn.InputBegan:Connect(function(input: InputObject)
			if
				input.UserInputType == Enum.UserInputType.Touch
				or input.UserInputType == Enum.UserInputType.MouseButton1
			then
				onThumbPulse(mask)
			end
		end))
	end

	bindThumbInput(leftPad, GameTypes.ACTION_LEFT)
	bindThumbInput(rightPad, GameTypes.ACTION_RIGHT)
	bindThumbInput(centerPad, GameTypes.ACTION_CENTER)
	-- Studio exercises the same callback, prediction and sequence counter as touch.
	if game:GetService("RunService"):IsStudio() then
		local probe = Instance.new("BindableEvent")
		probe.Name = "StudioThumbQA"
		self._janitor:Add(probe, "Destroy")
		self._janitor:Add(probe.Event:Connect(onThumbPulse))
		probe.Parent = gui
	end

	self._janitor:Add(ResponsiveUIScaler.Attach(gui))
end

function HudController.SetAudioMuted(self: HudControllerInstance, muted: boolean)
	self._audioMuted = muted
	local btn = self._audioMuteButton
	if btn then
		if muted then
			btn.Text = tr("SFX: OFF")
			btn.BackgroundColor3 = COLOR_CRIMSON
			btn.TextColor3 = COLOR_WHITE
		else
			btn.Text = tr("SFX: ON")
			btn.BackgroundColor3 = COLOR_GREEN
			btn.TextColor3 = COLOR_DARK_BG
		end
	end
end

function HudController.SetVfxQualityLabel(self: HudControllerInstance, quality: string)
	if self._vfxButton then
		self._vfxButton.Text = "VFX: " .. quality
	end
end

function HudController.SetGliderPhase(self: HudControllerInstance, phase: string)
	self._gliderPhase = phase
end

function HudController.ResetCadence(self: HudControllerInstance)
	table.clear(self._tapTimestamps)
	self._displayHz = 0
	self._mistimeFlashUntil = 0
	self._leftFlashUntil = 0
	self._rightFlashUntil = 0
	self._lastReceipt = ""
	self._centerFlashUntil = 0
	self._expectedNextMask = GameTypes.ACTION_LEFT
	self._gliderPhase = "RUNWAY"
	-- Clear all previous heat values before showing this heat's instructions.
	self:UpdateTelemetry(0, 0, 0, 0, 0, false)
	if self._cadenceLabel then
		self._cadenceKey = -1
		self._cadenceLabel.Text = tr("WAIT FOR GO")
		self._cadenceLabel.TextColor3 = COLOR_WHITE
	end
	if self._comboLabel then
		self._comboLabel.TextColor3 = COLOR_GOLD
		self._comboLabel.Text = if self._activeEventId == "ev08_hyper_hurdle"
			then (if touch then tr("Jump on gold") else tr("Gold: SPACE to jump"))
			elseif self._activeEventId == "ev07_reflex_sniper" then (if touch
				then tr("Match the side. Hold on X")
				else tr("A / D to shoot. Skip X"))
			elseif self._activeEventId == "ev01_aero_glider" then tr(
				"Build speed, then launch at the sweet spot."
			)
			elseif self._activeEventId == "ev02_tower_breaker" then tr(
				"Build power, then smash!"
			)
			elseif touch then tr("After GO: tap L and R in turn")
			else tr("After GO: alternate A and D")
	end
end

-- Deliverable 9: Called on EVERY PC keyboard AND mobile touch pulse so next target pad pulses Solar Gold!
function HudController.OnPadPulse(
	self: HudControllerInstance,
	actionMask: number,
	isCleanAlt: boolean
)
	local now = os.clock()

	if actionMask == GameTypes.ACTION_CENTER then
		self._centerFlashUntil = now + 0.14
		self:_applyPadHighlights(now)
		return
	end

	if self._activeEventId == "ev07_reflex_sniper" then
		return
	end
	-- Record tap timestamp in rolling 1.0s cadence window
	if isCleanAlt or self._activeEventId ~= "slice_01_turbo_sprint" then
		table.insert(self._tapTimestamps, now)
	end
	while #self._tapTimestamps > 0 and (now - self._tapTimestamps[1]) > 1.0 do
		table.remove(self._tapTimestamps, 1)
	end

	if actionMask == GameTypes.ACTION_LEFT then
		self._leftFlashUntil = now + 0.09
		self._expectedNextMask = GameTypes.ACTION_RIGHT
	elseif actionMask == GameTypes.ACTION_RIGHT then
		self._rightFlashUntil = now + 0.09
		self._expectedNextMask = GameTypes.ACTION_LEFT
	else
		self._mistimeFlashUntil = now + 0.22
	end

	if isCleanAlt then
		self._mistimeFlashUntil = 0
	else
		self._mistimeFlashUntil = now + 0.32
	end

	self:_applyPadHighlights(now)
end

function HudController._applyPadHighlights(self: HudControllerInstance, now: number)
	local leftPad = self._leftPad
	local rightPad = self._rightPad
	local centerPad = self._centerPad
	local leftStroke = self._leftStroke
	local rightStroke = self._rightStroke
	local centerStroke = self._centerStroke

	if leftPad and leftStroke and rightPad and rightStroke then
		local isMistime = now < self._mistimeFlashUntil
		local leftIsTarget = (self._expectedNextMask == GameTypes.ACTION_LEFT)
		local rightIsTarget = (self._expectedNextMask == GameTypes.ACTION_RIGHT)

		-- Active press flash vs NEXT target Solar Gold glow!
		if now < self._leftFlashUntil then
			leftPad.BackgroundColor3 = Color3.fromRGB(40, 145, 255)
		elseif leftIsTarget then
			leftPad.BackgroundColor3 = Color3.fromRGB(48, 44, 20)
		else
			leftPad.BackgroundColor3 = COLOR_DARK_BG
		end

		if now < self._rightFlashUntil then
			rightPad.BackgroundColor3 = Color3.fromRGB(40, 145, 255)
		elseif rightIsTarget then
			rightPad.BackgroundColor3 = Color3.fromRGB(48, 44, 20)
		else
			rightPad.BackgroundColor3 = COLOR_DARK_BG
		end

		if isMistime then
			leftStroke.Color = COLOR_CRIMSON
			rightStroke.Color = COLOR_CRIMSON
			leftStroke.Thickness = 5
			rightStroke.Thickness = 5
		else
			leftStroke.Color = if leftIsTarget then COLOR_GOLD else COLOR_COBALT
			rightStroke.Color = if rightIsTarget then COLOR_GOLD else COLOR_COBALT
			leftStroke.Thickness = if leftIsTarget then 6 else 3
			rightStroke.Thickness = if rightIsTarget then 6 else 3
		end
	end

	if centerPad and centerStroke then
		if now < self._centerFlashUntil then
			centerPad.BackgroundColor3 = COLOR_WHITE
			centerStroke.Color = COLOR_GOLD
		else
			centerPad.BackgroundColor3 = COLOR_GOLD
			centerStroke.Color = COLOR_WHITE
		end
	end
end

function HudController.SetEventId(self: HudControllerInstance, eventId: string)
	if eventId ~= self._activeEventId then
		self._gliderPhase = "RUNWAY"
	end
	self._activeEventId = eventId
	if self._centerPad then
		if eventId ~= "ev08_hyper_hurdle" then
			self._centerPad.TextColor3 = COLOR_DARK_BG
		end
		self._centerPad.Position =
			UDim2.new(1, -16, 1, if eventId == "ev08_hyper_hurdle" then -16 else -168)
		if eventId == "ev08_hyper_hurdle" then
			self._centerPad.Text = if touch then tr("JUMP") else tr("JUMP [SPACE]")
		elseif eventId == "ev01_aero_glider" then
			self._centerPad.Text = if touch then tr("LIFTOFF!") else tr("LIFTOFF!\n[SPACE]")
		elseif eventId == "ev02_tower_breaker" then
			self._centerPad.Text = if touch then tr("SMASH!") else tr("SMASH!\n[SPACE]")
		end
	end
	if self._overdriveTick then
		self._overdriveTick.Visible = (eventId == "slice_01_turbo_sprint")
	end
	if self._maglevTag then
		if eventId == "slice_01_turbo_sprint" then
			self._maglevTag.Text = tr("MAGLEV")
		elseif eventId == "ev01_aero_glider" then
			self._maglevTag.Text = tr("ANGLE")
		else
			self._maglevTag.Text = tr("SMASH")
		end
	end
end

function HudController.UpdateTrial(
	self: HudControllerInstance,
	lane: number,
	elapsed: number,
	pos: number
): (string?, number)
	return timingHud(self, lane, elapsed, pos)
end

function HudController.GetChromeDock(self: HudControllerInstance): Frame
	return assert(self._dock, "Initialize HUD before lobby controls")
end

function HudController.ApplyVisibility(
	self: HudControllerInstance,
	v: UIStateResolver.UIVisibilityMap
)
	if self._dock then
		self._dock.Position = if v.raceTopBar
			then UDim2.new(0, 14, 1, -162)
			elseif touch then UDim2.new(0, 14, ActiveProfile.uiTheme.touchDockBottomScale, 0)
			else UDim2.new(0, 14, 1, -18)
		self._dock.Visible = v.lobbyChromeDock or v.raceTopBar or v.verdictModal
	end
	if self._topBar then
		self._topBar.Visible = v.raceTopBar
	end
	if self._playerTag then
		self._playerTag.Text = if v.spectatorCameraActive then "CAM" else tr("YOU")
	end
	if self._leftPad then
		self._leftPad.Visible = v.raceInputPads
	end
	if self._rightPad then
		self._rightPad.Visible = v.raceInputPads
	end
	if self._centerPad then
		self._centerPad.Visible = v.raceCenterPad
	end
	if self._cadenceBg then
		self._cadenceBg.Visible = v.raceCadenceMeter
	end
	if self._gaugeBg then
		self._gaugeBg.Visible = v.raceGaugesAndCombo
	end
	if self._comboLabel then
		self._comboLabel.Visible = v.raceGaugesAndCombo
	end
	if self._maglevDot then
		self._maglevDot.Visible = v.raceProgressSecondaryMarker
	end
	if self._maglevTag then
		self._maglevTag.Visible = v.raceProgressSecondaryMarker
	end
	if v.raceInputPads then
		self:_applyPadHighlights(os.clock())
	end
end

function HudController.SetPhaseBanner(self: HudControllerInstance, text: string)
	if self._phaseLabel then
		self._phaseLabel.Text = text
	end
end

function HudController.UpdateTelemetry(
	self: HudControllerInstance,
	elapsedSec: number,
	posNorm: number,
	maglevNorm: number,
	speedNorm: number,
	comboStacks: number,
	inOverdrive: boolean,
	dt: number?,
	confirmedFinish: boolean?
)
	local now = os.clock()
	self:_applyPadHighlights(now)

	-- Update live cadence Hz meter (prune > 1.0s) with framerate-independent exponential smoothing
	while #self._tapTimestamps > 0 and (now - self._tapTimestamps[1]) > 1.0 do
		table.remove(self._tapTimestamps, 1)
	end
	local rawHz = #self._tapTimestamps
	local stepDt = if type(dt) == "number" and dt > 0 then dt else (1 / 60)
	local smoothAlpha = 1 - math.exp(-stepDt * 14)
	self._displayHz += (rawHz - self._displayHz) * smoothAlpha

	if self._cadenceNeedle and self._cadenceLabel then
		local frac = math.clamp(self._displayHz / MAX_CADENCE_HZ, 0, 1)
		self._cadenceNeedle.Position = UDim2.fromScale(frac, 0.5)
		-- Keep needle interpolation smooth, format only when text or band changes.
		local band = if self._displayHz > ANTI_MACRO_CAP_HZ
			then 2
			elseif self._displayHz >= 10 then 1
			else 0
		if now < self._mistimeFlashUntil and self._activeEventId == "slice_01_turbo_sprint" then
			band = 0
		end
		local key = math.round(self._displayHz * 10) * 3 + band
		if self._cadenceKey ~= key then
			self._cadenceKey = key
			if band == 2 then
				self._cadenceLabel.Text =
					string.format(tr("%.1f Hz  OVERHEAT / CAP!"), self._displayHz)
				self._cadenceLabel.TextColor3 = COLOR_CRIMSON
			elseif band == 1 then
				self._cadenceLabel.Text = string.format(tr("%.1f Hz  OPTIMAL!"), self._displayHz)
				self._cadenceLabel.TextColor3 = COLOR_GOLD
			else
				self._cadenceLabel.Text = string.format(
					tr("CADENCE: %.1f Hz  (AIM 10-%.1f Hz)"),
					self._displayHz,
					math.max(10.5, ANTI_MACRO_CAP_HZ - 0.5)
				)
				self._cadenceLabel.TextColor3 = COLOR_WHITE
			end
		end
	end

	if self._timerLabel then
		self._timerLabel.Text = string.format("%05.2fs", elapsedSec)
	end
	if self._gaugeFill then
		self._gaugeFill.Size = UDim2.new(math.clamp(speedNorm, 0, 1), 0, 1, 0)
		self._gaugeFill.BackgroundColor3 = if inOverdrive
			then COLOR_CRIMSON
			elseif speedNorm >= 0.45 then COLOR_GOLD
			else COLOR_COBALT
	end
	if self._playerDot then
		self._playerDot.Position = UDim2.new(math.clamp(posNorm, 0, 1), 0, 0.5, 0)
	end
	local isGliderAirborne = (
		self._activeEventId == "ev01_aero_glider"
		and (self._gliderPhase == "GLIDING" or self._gliderPhase == "LANDED")
	)
	if self._maglevDot then
		self._maglevDot.Position = UDim2.new(math.clamp(maglevNorm, 0, 1), 0, 0.5, 0)
	end
	if self._comboLabel then
		if self._activeEventId == "ev01_aero_glider" then
			if isGliderAirborne then
				local glideFrac = math.clamp((posNorm - 0.25) / 0.75, 0, 1)
				local distM = glideFrac * self._ev01CanyonMaxMeters
				local tag = if self._gliderPhase == "LANDED" then tr("TOUCHDOWN") else tr("GLIDING")
				self._comboLabel.TextColor3 = if distM >= self._ev01WorldRecordMeters
					then COLOR_GOLD
					else COLOR_GREEN
				self._comboLabel.Text =
					string.format("%s: %.1fm  (WR: %.0fm)", tag, distM, self._ev01WorldRecordMeters)
			else
				local unlockSec = self._ev01RunwayDurationSec * self._ev01MinRunwayLaunchFrac
				if elapsedSec < unlockSec then
					self._comboLabel.TextColor3 = COLOR_GOLD
					self._comboLabel.Text = string.format(
						tr("BUILD SPEED! LIFTOFF UNLOCKS IN %.1fs"),
						math.max(0.1, unlockSec - elapsedSec)
					)
				else
					local angleSpan = self._ev01AngleMax - self._ev01AngleMin
					local angleDeg = self._ev01AngleMin + math.clamp(maglevNorm, 0, 1) * angleSpan
					local sweet = if math.abs(angleDeg - self._ev01AngleOptimal)
							<= self._ev01AngleTol
						then tr(" [SWEET SPOT!]")
						else ""
					self._comboLabel.TextColor3 = if sweet ~= "" then COLOR_GREEN else COLOR_GOLD
					self._comboLabel.Text = string.format(
						if touch
							then tr("ANGLE %d°%s — TAP LIFTOFF")
							else tr("LAUNCH ANGLE: %d°%s — [SPACE] TO GLIDE!"),
						math.floor(angleDeg + 0.5),
						sweet
					)
				end
			end
		elseif self._activeEventId == "ev02_tower_breaker" then
			local totalSlabs = self._ev02TotalSlabs
			local slabsLeft =
				math.max(0, math.floor((1 - math.clamp(posNorm, 0, 1)) * totalSlabs + 0.5))
			local smashReady = (inOverdrive or speedNorm >= 0.99)
			local smashTxt = if smashReady
				then (if touch then tr(" | TAP SMASH!") else tr(" | POWER SMASH READY [SPACE]!"))
				else ""
			self._comboLabel.TextColor3 = if smashReady then COLOR_GREEN else COLOR_GOLD
			self._comboLabel.Text =
				string.format(tr("SLABS LEFT: %d / %d%s"), slabsLeft, totalSlabs, smashTxt)
		elseif self._activeEventId == "slice_01_turbo_sprint" and confirmedFinish then
			self._comboLabel.TextColor3 = COLOR_GREEN
			self._comboLabel.Text = tr("FINISH")
		elseif now < self._mistimeFlashUntil and posNorm < 1 then
			self._comboLabel.TextColor3 = COLOR_GOLD
			self._comboLabel.Text = if self._expectedNextMask == GameTypes.ACTION_LEFT
				then (if touch then tr("Next: LEFT") else tr("Next: A"))
				else (if touch then tr("Next: RIGHT") else tr("Next: D"))
		elseif posNorm > 0 and posNorm < 1 and speedNorm == 0 then
			self._comboLabel.TextColor3 = COLOR_GOLD
			self._comboLabel.Text = tr("RESUME!  ALTERNATE LEFT / RIGHT")
		elseif inOverdrive then
			self._comboLabel.TextColor3 = COLOR_CRIMSON
			self._comboLabel.Text =
				string.format(tr("OVERDRIVE!!  ALTERNATE STREAK x%d"), math.floor(comboStacks))
		elseif comboStacks >= 2 then
			self._comboLabel.TextColor3 = COLOR_GOLD
			self._comboLabel.Text =
				string.format(tr("ALTERNATE STREAK x%d (KEEP <0.35s)"), math.floor(comboStacks))
		else
			self._comboLabel.TextColor3 = COLOR_GOLD
			self._comboLabel.Text = if touch
				then tr("Alternate L and R")
				else tr("Alternate A and D")
		end
	end
end

function HudController.Destroy(self: HudControllerInstance)
	self._janitor:Cleanup()
end

return HudController
