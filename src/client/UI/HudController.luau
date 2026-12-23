--!strict
-- SafeArea HUD Controller (`CoreUISafeInsets`)
-- Renders 0.01s race timer, Kinetic Core speed gauge, Rhythm Combo badge, 100m + Maglev progress bar,
-- 4-level VFX Quality toggle pill, and Mobile 136x136pt Left/Right Thumb Pads with cadence glow.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)

local COLOR_COBALT = Color3.fromRGB(0, 102, 255)
local COLOR_GOLD = Color3.fromRGB(255, 208, 0)
local COLOR_CRIMSON = Color3.fromRGB(255, 46, 76)
local COLOR_DARK_BG = Color3.fromRGB(16, 22, 34)

local HudController = {}
HudController.__index = HudController

export type HudControllerInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_gui: ScreenGui?,
		_timerLabel: TextLabel?,
		_phaseLabel: TextLabel?,
		_comboLabel: TextLabel?,
		_gaugeFill: Frame?,
		_playerDot: Frame?,
		_maglevDot: Frame?,
		_vfxButton: TextButton?,
		_leftPad: TextButton?,
		_rightPad: TextButton?,
		_centerPad: TextButton?,
		_leftStroke: UIStroke?,
		_rightStroke: UIStroke?,
		_activeEventId: string,
	},
	HudController
))

function HudController.new(): HudControllerInstance
	return setmetatable({
		_janitor = Janitor.new(),
		_gui = nil :: ScreenGui?,
		_timerLabel = nil :: TextLabel?,
		_phaseLabel = nil :: TextLabel?,
		_comboLabel = nil :: TextLabel?,
		_gaugeFill = nil :: Frame?,
		_playerDot = nil :: Frame?,
		_maglevDot = nil :: Frame?,
		_vfxButton = nil :: TextButton?,
		_leftPad = nil :: TextButton?,
		_rightPad = nil :: TextButton?,
		_centerPad = nil :: TextButton?,
		_leftStroke = nil :: UIStroke?,
		_rightStroke = nil :: UIStroke?,
		_activeEventId = "slice_01_turbo_sprint",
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
	btn.Name = name
	btn.AnchorPoint = anchor
	btn.Position = pos
	btn.Size = UDim2.fromOffset(136, 136)
	btn.BackgroundColor3 = COLOR_DARK_BG
	btn.BackgroundTransparency = 0.2
	btn.Text = text
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.Font = Enum.Font.GothamBlack
	btn.TextSize = 26
	btn.AutoButtonColor = true
	btn.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 20)
	corner.Parent = btn

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 4
	stroke.Color = COLOR_COBALT
	stroke.Parent = btn

	return btn, stroke
end

function HudController.Init(
	self: HudControllerInstance,
	onThumbPulse: (actionMask: number) -> (),
	onCycleVfx: () -> string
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
	gui.Parent = playerGui
	self._janitor:Add(gui, "Destroy")
	self._gui = gui

	-- Top Status Bar
	local topBar = Instance.new("Frame")
	topBar.Name = "TopBar"
	topBar.AnchorPoint = Vector2.new(0.5, 0)
	topBar.Position = UDim2.new(0.5, 0, 0, 8)
	topBar.Size = UDim2.new(0.68, 0, 0, 56)
	topBar.BackgroundColor3 = COLOR_DARK_BG
	topBar.BackgroundTransparency = 0.25
	topBar.Parent = gui
	local topCorner = Instance.new("UICorner")
	topCorner.CornerRadius = UDim.new(0, 12)
	topCorner.Parent = topBar

	local timerLabel = Instance.new("TextLabel")
	timerLabel.Name = "TimerLabel"
	timerLabel.Position = UDim2.new(0, 14, 0, 4)
	timerLabel.Size = UDim2.new(0.32, 0, 0, 28)
	timerLabel.BackgroundTransparency = 1
	timerLabel.Font = Enum.Font.RobotoMono
	timerLabel.TextSize = 24
	timerLabel.TextColor3 = COLOR_GOLD
	timerLabel.TextXAlignment = Enum.TextXAlignment.Left
	timerLabel.Text = "00.00s"
	timerLabel.Parent = topBar
	self._timerLabel = timerLabel

	local phaseLabel = Instance.new("TextLabel")
	phaseLabel.Name = "PhaseLabel"
	phaseLabel.AnchorPoint = Vector2.new(0.5, 0)
	phaseLabel.Position = UDim2.new(0.5, 0, 0, 4)
	phaseLabel.Size = UDim2.new(0.4, 0, 0, 28)
	phaseLabel.BackgroundTransparency = 1
	phaseLabel.Font = Enum.Font.GothamBlack
	phaseLabel.TextSize = 20
	phaseLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	phaseLabel.Text = "LOBBY"
	phaseLabel.Parent = topBar
	self._phaseLabel = phaseLabel

	-- 4-Level VFX Quality Toggle Pill
	local vfxBtn = Instance.new("TextButton")
	vfxBtn.Name = "VfxQualityPill"
	vfxBtn.AnchorPoint = Vector2.new(1, 0)
	vfxBtn.Position = UDim2.new(1, -10, 0, 6)
	vfxBtn.Size = UDim2.fromOffset(96, 26)
	vfxBtn.BackgroundColor3 = COLOR_COBALT
	vfxBtn.Font = Enum.Font.GothamBold
	vfxBtn.TextSize = 13
	vfxBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	vfxBtn.Text = "VFX: High"
	vfxBtn.Parent = topBar
	local vfxCorner = Instance.new("UICorner")
	vfxCorner.CornerRadius = UDim.new(0, 8)
	vfxCorner.Parent = vfxBtn
	self._vfxButton = vfxBtn

	self._janitor:Add(vfxBtn.Activated:Connect(function()
		local nextQuality = onCycleVfx()
		vfxBtn.Text = "VFX: " .. nextQuality
	end))

	-- 100m Mini Progress Bar + Maglev Marker
	local progBg = Instance.new("Frame")
	progBg.Name = "ProgressTrack"
	progBg.AnchorPoint = Vector2.new(0.5, 1)
	progBg.Position = UDim2.new(0.5, 0, 1, -8)
	progBg.Size = UDim2.new(0.92, 0, 0, 8)
	progBg.BackgroundColor3 = Color3.fromRGB(50, 60, 80)
	progBg.Parent = topBar
	local progCorner = Instance.new("UICorner")
	progCorner.CornerRadius = UDim.new(1, 0)
	progCorner.Parent = progBg

	local maglevDot = Instance.new("Frame")
	maglevDot.Name = "MaglevMarker"
	maglevDot.AnchorPoint = Vector2.new(0.5, 0.5)
	maglevDot.Position = UDim2.new(0, 0, 0.5, 0)
	maglevDot.Size = UDim2.fromOffset(12, 12)
	maglevDot.BackgroundColor3 = Color3.fromRGB(235, 240, 248)
	maglevDot.Parent = progBg
	self._maglevDot = maglevDot

	local playerDot = Instance.new("Frame")
	playerDot.Name = "PlayerMarker"
	playerDot.AnchorPoint = Vector2.new(0.5, 0.5)
	playerDot.Position = UDim2.new(0, 0, 0.5, 0)
	playerDot.Size = UDim2.fromOffset(14, 14)
	playerDot.BackgroundColor3 = COLOR_GOLD
	playerDot.Parent = progBg
	self._playerDot = playerDot

	-- Bottom Center Kinetic Gauge + Rhythm Combo Label
	local gaugeBg = Instance.new("Frame")
	gaugeBg.Name = "KineticGaugeBg"
	gaugeBg.AnchorPoint = Vector2.new(0.5, 1)
	gaugeBg.Position = UDim2.new(0.5, 0, 1, -24)
	gaugeBg.Size = UDim2.new(0.36, 0, 0, 24)
	gaugeBg.BackgroundColor3 = COLOR_DARK_BG
	gaugeBg.BackgroundTransparency = 0.2
	gaugeBg.Parent = gui
	local gCorner = Instance.new("UICorner")
	gCorner.CornerRadius = UDim.new(0, 8)
	gCorner.Parent = gaugeBg

	local gaugeFill = Instance.new("Frame")
	gaugeFill.Name = "GaugeFill"
	gaugeFill.Size = UDim2.new(0, 0, 1, 0)
	gaugeFill.BackgroundColor3 = COLOR_COBALT
	gaugeFill.Parent = gaugeBg
	local gfCorner = Instance.new("UICorner")
	gfCorner.CornerRadius = UDim.new(0, 8)
	gfCorner.Parent = gaugeFill
	self._gaugeFill = gaugeFill

	local comboLabel = Instance.new("TextLabel")
	comboLabel.Name = "ComboLabel"
	comboLabel.AnchorPoint = Vector2.new(0.5, 1)
	comboLabel.Position = UDim2.new(0.5, 0, 1, -54)
	comboLabel.Size = UDim2.new(0.36, 0, 0, 24)
	comboLabel.BackgroundTransparency = 1
	comboLabel.Font = Enum.Font.GothamBlack
	comboLabel.TextSize = 18
	comboLabel.TextColor3 = COLOR_GOLD
	comboLabel.Text = "ALTERNATE [A / D] OR [L / R]"
	comboLabel.Parent = gui
	self._comboLabel = comboLabel

	-- Mobile 136x136pt Left & Right Thumb Pads
	local leftPad, leftStroke =
		makeThumbPad("LeftThumbPad", "LEFT\n[A]", Vector2.new(0, 1), UDim2.new(0, 16, 1, -16), gui)
	local rightPad, rightStroke = makeThumbPad(
		"RightThumbPad",
		"RIGHT\n[D]",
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
	centerPad.BackgroundColor3 = Color3.fromRGB(255, 208, 0)
	centerPad.TextColor3 = COLOR_DARK_BG
	centerPad.Visible = false
	centerStroke.Color = Color3.fromRGB(255, 255, 255)

	self._leftPad = leftPad
	self._rightPad = rightPad
	self._centerPad = centerPad
	self._leftStroke = leftStroke
	self._rightStroke = rightStroke

	self._janitor:Add(leftPad.MouseButton1Down:Connect(function()
		-- Cadence Echo: pressing Left illuminates Right target pad in Solar Gold
		leftStroke.Color = COLOR_COBALT
		rightStroke.Color = COLOR_GOLD
		onThumbPulse(GameTypes.ACTION_LEFT)
	end))

	self._janitor:Add(rightPad.MouseButton1Down:Connect(function()
		rightStroke.Color = COLOR_COBALT
		leftStroke.Color = COLOR_GOLD
		onThumbPulse(GameTypes.ACTION_RIGHT)
	end))

	self._janitor:Add(centerPad.MouseButton1Down:Connect(function()
		onThumbPulse(GameTypes.ACTION_CENTER)
	end))
end

function HudController.SetEventId(self: HudControllerInstance, eventId: string)
	self._activeEventId = eventId
	if self._centerPad then
		if eventId == "ev01_aero_glider" then
			self._centerPad.Text = "LIFTOFF!\n[SPACE]"
		elseif eventId == "ev02_tower_breaker" then
			self._centerPad.Text = "SMASH!\n[SPACE]"
		end
	end
end

function HudController.SetPhaseBanner(self: HudControllerInstance, text: string, showPads: boolean)
	if self._phaseLabel then
		self._phaseLabel.Text = text
	end
	if self._leftPad then
		self._leftPad.Visible = showPads
	end
	if self._rightPad then
		self._rightPad.Visible = showPads
	end
	if self._centerPad then
		local needsCenter = (
			self._activeEventId == "ev01_aero_glider"
			or self._activeEventId == "ev02_tower_breaker"
		)
		self._centerPad.Visible = showPads and needsCenter
	end
end

function HudController.UpdateTelemetry(
	self: HudControllerInstance,
	elapsedSec: number,
	posNorm: number,
	maglevNorm: number,
	speedNorm: number,
	comboStacks: number,
	inOverdrive: boolean
)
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
	if self._maglevDot then
		self._maglevDot.Position = UDim2.new(math.clamp(maglevNorm, 0, 1), 0, 0.5, 0)
	end
	if self._comboLabel then
		if self._activeEventId == "ev01_aero_glider" then
			local angleDeg = 15 + math.clamp(maglevNorm, 0, 1) * 50
			local sweet = if math.abs(angleDeg - 42) <= 6 then " [SWEET SPOT!]" else ""
			self._comboLabel.Text = string.format(
				"LAUNCH ANGLE: %d°%s — [SPACE] TO GLIDE!",
				math.floor(angleDeg + 0.5),
				sweet
			)
		elseif self._activeEventId == "ev02_tower_breaker" then
			local slabsLeft = math.max(0, math.floor((1 - math.clamp(posNorm, 0, 1)) * 24 + 0.5))
			local smashTxt = if maglevNorm >= 0.99 then " | POWER SMASH READY [SPACE]!" else ""
			self._comboLabel.Text = string.format("SLABS LEFT: %d / 24%s", slabsLeft, smashTxt)
		elseif inOverdrive then
			self._comboLabel.Text =
				string.format("OVERDRIVE!!  RHYTHM x%d", math.floor(comboStacks))
		elseif comboStacks >= 2 then
			self._comboLabel.Text = string.format("RHYTHM COMBO x%d", math.floor(comboStacks))
		else
			self._comboLabel.Text = "ALTERNATE [A / D] OR [L / R]"
		end
	end
end

function HudController.Destroy(self: HudControllerInstance)
	self._janitor:Cleanup()
end

return HudController
