--!strict
-- Reusable 2D Viewport-Adaptive Virtual-Canvas Responsive UI Scaler
-- Generic utility suitable for any Roblox Game Factory title.
-- Creates ONE transparent ResponsiveCanvas container (Size = 1/s, 1/s) with a single UIScale (Scale = s)
-- driven by ComputeCanvasScaleFactor2D (min of width/1280 and height/720) so narrow 4:3, split-screen,
-- and portrait mobile viewports never horizontally collide while keeping s * invS == 1.0.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local ResponsiveScaleMath = require(ReplicatedStorage.Shared.MathCore.ResponsiveScaleMath)

export type ResponsiveScalerConfig = {
	referenceWidth: number?,
	referenceHeight: number?,
	minScale: number?,
	maxScale: number?,
}

local ResponsiveUIScaler = {}

function ResponsiveUIScaler.ComputeScale(
	viewportY: number,
	referenceHeight: number?,
	minScale: number?,
	maxScale: number?
): number
	return ResponsiveScaleMath.ComputeScale(viewportY, referenceHeight, minScale, maxScale)
end

function ResponsiveUIScaler.ComputeCanvasScaleFactor(
	viewportY: number,
	referenceHeight: number?,
	minScale: number?,
	maxScale: number?
): (number, number)
	return ResponsiveScaleMath.ComputeCanvasScaleFactor(
		viewportY,
		referenceHeight,
		minScale,
		maxScale
	)
end

function ResponsiveUIScaler.ComputeScale2D(
	viewportX: number,
	viewportY: number,
	refWidth: number?,
	refHeight: number?,
	minScale: number?,
	maxScale: number?
): number
	return ResponsiveScaleMath.ComputeScale2D(
		viewportX,
		viewportY,
		refWidth,
		refHeight,
		minScale,
		maxScale
	)
end

function ResponsiveUIScaler.ComputeCanvasScaleFactor2D(
	viewportX: number,
	viewportY: number,
	refWidth: number?,
	refHeight: number?,
	minScale: number?,
	maxScale: number?
): (number, number)
	return ResponsiveScaleMath.ComputeCanvasScaleFactor2D(
		viewportX,
		viewportY,
		refWidth,
		refHeight,
		minScale,
		maxScale
	)
end

function ResponsiveUIScaler.Attach(gui: ScreenGui, config: ResponsiveScalerConfig?): any
	local uiTheme = ActiveProfile.uiTheme
	local refWidth = if config and config.referenceWidth
		then config.referenceWidth
		else uiTheme.referenceWidthPx
	local refHeight = if config and config.referenceHeight
		then config.referenceHeight
		else uiTheme.referenceHeightPx
	local minScale = if config and config.minScale then config.minScale else uiTheme.minUiScale
	local maxScale = if config and config.maxScale then config.maxScale else uiTheme.maxUiScale

	local janitor = Janitor.new()
	local camJanitor = Janitor.new()
	janitor:Add(camJanitor, "Destroy")

	local existingCanvas = gui:FindFirstChild("ResponsiveCanvas")
	local canvas: Frame
	if existingCanvas and existingCanvas:IsA("Frame") then
		canvas = existingCanvas
	else
		local created = Instance.new("Frame")
		created.Name = "ResponsiveCanvas"
		created.AnchorPoint = Vector2.new(0.5, 0.5)
		created.Position = UDim2.fromScale(0.5, 0.5)
		created.Size = UDim2.fromScale(1, 1)
		created.BackgroundTransparency = 1
		created.BorderSizePixel = 0
		created.ClipsDescendants = false
		created.Parent = gui
		canvas = created
	end

	local existingScale = canvas:FindFirstChild("ResponsiveUIScale")
	local uiScale: UIScale
	if existingScale and existingScale:IsA("UIScale") then
		uiScale = existingScale
	else
		local createdScale = Instance.new("UIScale")
		createdScale.Name = "ResponsiveUIScale"
		createdScale.Scale = maxScale
		createdScale.Parent = canvas
		uiScale = createdScale
	end

	-- Reparent all existing top-level GuiObject children of gui into ResponsiveCanvas
	for _, child in ipairs(gui:GetChildren()) do
		if child ~= canvas and child:IsA("GuiObject") then
			child.Parent = canvas
		end
	end

	local function applyScale()
		local cam = workspace.CurrentCamera
		local vpX = if cam then cam.ViewportSize.X else refWidth
		local vpY = if cam then cam.ViewportSize.Y else refHeight
		local s, invS = ResponsiveScaleMath.ComputeCanvasScaleFactor2D(
			vpX,
			vpY,
			refWidth,
			refHeight,
			minScale,
			maxScale
		)
		uiScale.Scale = s
		canvas.Size = UDim2.fromScale(invS, invS)
	end

	local function bindCamera(cam: Camera?)
		camJanitor:Cleanup()
		if cam then
			camJanitor:Add(cam:GetPropertyChangedSignal("ViewportSize"):Connect(applyScale))
		end
		applyScale()
	end

	janitor:Add(gui.ChildAdded:Connect(function(child: Instance)
		if child ~= canvas and child:IsA("GuiObject") then
			task.defer(function()
				if child.Parent == gui and canvas.Parent == gui then
					child.Parent = canvas
				end
			end)
		end
	end))

	janitor:Add(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		bindCamera(workspace.CurrentCamera)
	end))

	janitor:Add(gui.Destroying:Connect(function()
		janitor:Cleanup()
	end))

	bindCamera(workspace.CurrentCamera)
	return janitor
end

return ResponsiveUIScaler
