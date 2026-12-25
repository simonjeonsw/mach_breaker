--!strict
-- Reusable Viewport-Adaptive Responsive UI Scaler (`UIScale` per root GuiObject child)
-- Generic utility suitable for any Roblox Game Factory title. Dynamically rescales fixed-offset modals
-- and HUD panels on compact mobile viewports (e.g. 640x360) while cleanly handling camera swaps via Janitor.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)

export type ResponsiveScalerConfig = {
	referenceHeight: number?,
	minScale: number?,
	maxScale: number?,
}

local DEFAULT_REFERENCE_HEIGHT = 720
local DEFAULT_MIN_SCALE = 0.55
local DEFAULT_MAX_SCALE = 1.0

local ResponsiveUIScaler = {}

local function ensureScaleOnChild(child: Instance, scaleValue: number)
	if not child:IsA("GuiObject") then
		return
	end
	local existing = child:FindFirstChild("ResponsiveUIScale")
	if existing and existing:IsA("UIScale") then
		existing.Scale = scaleValue
		return
	end
	local uiScale = Instance.new("UIScale")
	uiScale.Name = "ResponsiveUIScale"
	uiScale.Scale = scaleValue
	uiScale.Parent = child
end

function ResponsiveUIScaler.ComputeScale(
	viewportY: number,
	referenceHeight: number?,
	minScale: number?,
	maxScale: number?
): number
	local refH = math.max(1, referenceHeight or DEFAULT_REFERENCE_HEIGHT)
	local minS = minScale or DEFAULT_MIN_SCALE
	local maxS = maxScale or DEFAULT_MAX_SCALE
	if viewportY <= 0 then
		return maxS
	end
	return math.clamp(viewportY / refH, minS, maxS)
end

function ResponsiveUIScaler.Attach(gui: ScreenGui, config: ResponsiveScalerConfig?): any
	local refHeight = if config and config.referenceHeight
		then config.referenceHeight
		else DEFAULT_REFERENCE_HEIGHT
	local minScale = if config and config.minScale then config.minScale else DEFAULT_MIN_SCALE
	local maxScale = if config and config.maxScale then config.maxScale else DEFAULT_MAX_SCALE

	local janitor = Janitor.new()
	local camJanitor = Janitor.new()
	janitor:Add(camJanitor, "Destroy")

	local currentScale = maxScale

	local function applyAll()
		local cam = workspace.CurrentCamera
		local vpY = if cam then cam.ViewportSize.Y else refHeight
		currentScale = ResponsiveUIScaler.ComputeScale(vpY, refHeight, minScale, maxScale)
		for _, child in ipairs(gui:GetChildren()) do
			ensureScaleOnChild(child, currentScale)
		end
	end

	local function bindCamera(cam: Camera?)
		camJanitor:Cleanup()
		if cam then
			camJanitor:Add(cam:GetPropertyChangedSignal("ViewportSize"):Connect(applyAll))
		end
		applyAll()
	end

	janitor:Add(gui.ChildAdded:Connect(function(child: Instance)
		ensureScaleOnChild(child, currentScale)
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
