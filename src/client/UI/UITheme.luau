--!strict
-- Centralized Neo-Arcade UI Theme & Responsive Reference Helper (Zero Hardcoding SSOT)
-- Loads palette tokens and 2D virtual-canvas scale parameters directly from ActiveProfile.uiTheme.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)

local rawTheme = ActiveProfile.uiTheme

local function parseHex(hex: string, fallback: Color3?): Color3
	local defaultCol = fallback or Color3.fromRGB(0, 102, 255)
	if type(hex) ~= "string" then
		return defaultCol
	end
	local clean = string.gsub(hex, "#", "")
	if #clean == 6 then
		local r = tonumber(string.sub(clean, 1, 2), 16)
		local g = tonumber(string.sub(clean, 3, 4), 16)
		local b = tonumber(string.sub(clean, 5, 6), 16)
		if r and g and b then
			return Color3.fromRGB(r, g, b)
		end
	end
	return defaultCol
end

local UITheme = {
	ParseHex = parseHex,
	TouchTarget = math.ceil(rawTheme.touchTargetPx / rawTheme.minUiScale),
	Scale = {
		ReferenceWidth = rawTheme.referenceWidthPx,
		ReferenceHeight = rawTheme.referenceHeightPx,
		MinScale = rawTheme.minUiScale,
		MaxScale = rawTheme.maxUiScale,
	},
	Colors = {
		SurfaceDark = parseHex(rawTheme.surfaceDarkHex, Color3.fromRGB(16, 22, 34)),
		SurfaceCard = parseHex(rawTheme.surfaceCardHex, Color3.fromRGB(26, 35, 52)),
		PrimaryCobalt = parseHex(rawTheme.primaryCobaltHex, Color3.fromRGB(0, 102, 255)),
		AccentCyan = parseHex(rawTheme.accentCyanHex, Color3.fromRGB(0, 212, 255)),
		AccentGold = parseHex(rawTheme.accentGoldHex, Color3.fromRGB(255, 208, 0)),
		PositiveGreen = parseHex(rawTheme.positiveGreenHex, Color3.fromRGB(0, 230, 118)),
		AlertCrimson = parseHex(rawTheme.alertCrimsonHex, Color3.fromRGB(255, 46, 76)),
		MutedSlate = parseHex(rawTheme.mutedSlateHex, Color3.fromRGB(148, 163, 184)),
		TextPrimary = parseHex(rawTheme.textPrimaryHex, Color3.fromRGB(248, 250, 252)),
	},
}

return UITheme
