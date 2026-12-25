--!strict
-- Pure Virtual-Canvas Responsive UI Scale Mathematics (Zero Roblox Instance dependencies)
-- Maps logical UDim2.fromScale(1, 1) to 100% of the viewport via inverse-scaled ResponsiveCanvas
-- so pixel offsets scale uniformly without double-shrinking Scale-sized modals on mobile viewports.

local DEFAULT_REFERENCE_HEIGHT = 720
local DEFAULT_MIN_SCALE = 0.55
local DEFAULT_MAX_SCALE = 1.0

local ResponsiveScaleMath = {
	DEFAULT_REFERENCE_HEIGHT = DEFAULT_REFERENCE_HEIGHT,
	DEFAULT_MIN_SCALE = DEFAULT_MIN_SCALE,
	DEFAULT_MAX_SCALE = DEFAULT_MAX_SCALE,
}

function ResponsiveScaleMath.ComputeScale(
	viewportY: number,
	referenceHeight: number?,
	minScale: number?,
	maxScale: number?
): number
	local refH = math.max(1, referenceHeight or DEFAULT_REFERENCE_HEIGHT)
	local minS = math.max(0.05, minScale or DEFAULT_MIN_SCALE)
	local maxS = math.max(minS, maxScale or DEFAULT_MAX_SCALE)
	if viewportY <= 0 or viewportY ~= viewportY then
		return maxS
	end
	return math.clamp(viewportY / refH, minS, maxS)
end

-- Returns (uiScaleValue, inverseCanvasScale) where uiScaleValue * inverseCanvasScale == 1.0.
function ResponsiveScaleMath.ComputeCanvasScaleFactor(
	viewportY: number,
	referenceHeight: number?,
	minScale: number?,
	maxScale: number?
): (number, number)
	local scaleVal =
		ResponsiveScaleMath.ComputeScale(viewportY, referenceHeight, minScale, maxScale)
	return scaleVal, 1.0 / scaleVal
end

return ResponsiveScaleMath
