--!strict
-- Reusable Viewport-Adaptive Virtual-Canvas Responsive UI Scaler
-- Generic utility suitable for any Roblox Game Factory title.
-- Creates ONE transparent ResponsiveCanvas container (Size = 1/s, 1/s) with a single UIScale (Scale = s)
-- so logical UDim2.fromScale(1, 1) always fills 100% of the viewport while scaling all pixel offsets
-- uniformly with zero double-shrink and zero position drift on compact mobile screens (e.g. 640x360).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ResponsiveScaleMath = require(ReplicatedStorage.Shared.MathCore.ResponsiveScaleMath)

export type ResponsiveScalerConfig = {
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

function ResponsiveUIScaler.Attach(gui: ScreenGui, config: ResponsiveScalerConfig?): any
	local refHeight = if config and config.referenceHeight
		then config.referenceHeight
		else ResponsiveScaleMath.DEFAULT_REFERENCE_HEIGHT
	local minScale = if config and config.minScale
		then config.minScale
		else ResponsiveScaleMath.DEFAULT_MIN_SCALE
	local maxScale = if config and config.maxScale
		then config.maxScale
		else ResponsiveScaleMath.DEFAULT_MAX_SCALE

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
		local vpY = if cam then cam.ViewportSize.Y else refHeight
		local s, invS =
			ResponsiveScaleMath.ComputeCanvasScaleFactor(vpY, refHeight, minScale, maxScale)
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
