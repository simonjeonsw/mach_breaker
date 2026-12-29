--!strict
-- Client VFX Manager with 4-Level Quality Toggle (High | Medium | Low | Off)
-- Deliverable 10: Smooth TweenService scale-out & fade-out for Overdrive shockwaves, finish bursts,
-- and afterimages + VFX-quality-aware peripheral Overdrive speed-line GUI bars.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local AssetRegistry = require(ReplicatedStorage.Shared.AssetRegistry)
local EntityVisualAdapter = require(ReplicatedStorage.Shared.Visuals.EntityVisualAdapter)

export type VfxQualityLevel = "High" | "Medium" | "Low" | "Off"

local QUALITY_CYCLE: { VfxQualityLevel } = { "High", "Medium", "Low", "Off" }

local COLOR_COBALT = Color3.fromRGB(0, 102, 255)
local COLOR_GOLD = Color3.fromRGB(255, 208, 0)
local COLOR_CRIMSON = Color3.fromRGB(255, 46, 76)

local VfxManager = {}
VfxManager.__index = VfxManager

export type VfxManagerInstance = typeof(setmetatable(
	{} :: {
		_quality: VfxQualityLevel,
		_afterimageAccumSec: number,
		_overdriveTriggered: boolean,
		_auraPrimaryColor: Color3,
		_auraSecondaryColor: Color3,
		_finishVfxColor: Color3,
		_speedLinesGui: ScreenGui?,
		_speedLinesBars: { Frame },
		_speedLinesPhase: number,
		_lastCoreEntity: Instance?,
		_lastCoreColor: Color3?,
	},
	VfxManager
))

local function parseHexColor(hex: string, fallback: Color3): Color3
	local clean = string.gsub(hex, "#", "")
	if #clean == 6 then
		local r = tonumber(string.sub(clean, 1, 2), 16)
		local g = tonumber(string.sub(clean, 3, 4), 16)
		local b = tonumber(string.sub(clean, 5, 6), 16)
		if r and g and b then
			return Color3.fromRGB(r, g, b)
		end
	end
	return fallback
end

function VfxManager.new(): VfxManagerInstance
	local self = setmetatable({
		_quality = "High" :: VfxQualityLevel,
		_afterimageAccumSec = 0,
		_overdriveTriggered = false,
		_auraPrimaryColor = COLOR_GOLD,
		_auraSecondaryColor = COLOR_CRIMSON,
		_finishVfxColor = COLOR_GOLD,
		_speedLinesGui = nil :: ScreenGui?,
		_speedLinesBars = {} :: { Frame },
		_speedLinesPhase = 0,
		_lastCoreEntity = nil :: Instance?,
		_lastCoreColor = nil :: Color3?,
	}, VfxManager)
	self:_ensureSpeedLinesGui()
	return self
end

function VfxManager._ensureSpeedLinesGui(self: VfxManagerInstance)
	if self._speedLinesGui and self._speedLinesGui.Parent then
		return
	end
	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return
	end
	local playerGui = localPlayer:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		return
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "HyperStrideSpeedLines"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 1
	gui.Enabled = false
	gui.Parent = playerGui
	self._speedLinesGui = gui
	self._speedLinesBars = {}

	-- Left & Right peripheral speed-line bars (unobtrusive, purely along outer edges)
	local yAnchors = { 0.18, 0.32, 0.48, 0.64, 0.80 }
	for idx, yFrac in ipairs(yAnchors) do
		for _, isRight in ipairs({ false, true }) do
			local bar = Instance.new("Frame")
			bar.Name = string.format("SpeedLine_%s_%d", if isRight then "R" else "L", idx)
			bar.AnchorPoint = Vector2.new(if isRight then 1 else 0, 0.5)
			bar.Position = UDim2.new(if isRight then 1 else 0, 0, yFrac, 0)
			bar.Size = UDim2.new(0, 72 + (idx % 2) * 34, 0, 4)
			bar.BackgroundColor3 = self._auraPrimaryColor
			bar.BackgroundTransparency = 0.55
			bar.BorderSizePixel = 0
			bar.Parent = gui

			local grad = Instance.new("UIGradient")
			grad.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, if isRight then 1 else 0.1),
				NumberSequenceKeypoint.new(1, if isRight then 0.1 else 1),
			})
			grad.Parent = bar

			table.insert(self._speedLinesBars, bar)
		end
	end
end

function VfxManager._setSpeedLinesVisible(self: VfxManagerInstance, visible: boolean, dt: number)
	self:_ensureSpeedLinesGui()
	local gui = self._speedLinesGui
	if not gui then
		return
	end

	local allowed = (self._quality == "High" or self._quality == "Medium")
	if not visible or not allowed then
		gui.Enabled = false
		return
	end

	gui.Enabled = true
	self._speedLinesPhase += dt * 16
	local vt = ActiveProfile.visualsAndTraining
	local baseTrans = if self._quality == "High"
		then vt.speedLineTransHigh
		else vt.speedLineTransMedium
	for idx, bar in ipairs(self._speedLinesBars) do
		local pulse = 0.5 + 0.5 * math.sin(self._speedLinesPhase + idx * 1.3)
		bar.BackgroundColor3 = if idx % 2 == 0
			then self._auraPrimaryColor
			else self._auraSecondaryColor
		bar.BackgroundTransparency = math.clamp(baseTrans + (1 - pulse) * 0.28, 0.45, 0.96)
		local len = 58 + pulse * 52
		bar.Size = UDim2.fromOffset(len, 4)
	end
end

function VfxManager.SetQuality(self: VfxManagerInstance, quality: VfxQualityLevel)
	self._quality = quality
	if quality == "Low" or quality == "Off" then
		self:_setSpeedLinesVisible(false, 0)
	end
end

function VfxManager.SetAuraColors(
	self: VfxManagerInstance,
	primaryHex: string,
	secondaryHex: string
)
	self._auraPrimaryColor = parseHexColor(primaryHex, COLOR_GOLD)
	self._auraSecondaryColor = parseHexColor(secondaryHex, COLOR_CRIMSON)
end

function VfxManager.SetFinishVfxColor(self: VfxManagerInstance, primaryHex: string)
	self._finishVfxColor = parseHexColor(primaryHex, COLOR_GOLD)
end

function VfxManager.TriggerFinishExplosion(self: VfxManagerInstance, localLaneIndex: number)
	self:_setSpeedLinesVisible(false, 0)
	if self._quality == "Off" then
		return
	end
	local arena = workspace:FindFirstChild("ActiveArena")
	if not arena then
		return
	end
	local runnerEntity = arena:FindFirstChild(string.format("LaneRunner_%d", localLaneIndex))
	if not (runnerEntity and EntityVisualAdapter.IsVisualEntity(runnerEntity)) then
		return
	end

	local burst = Instance.new("Part")
	burst.Name = "FinishExplosionBurst"
	burst.Shape = Enum.PartType.Ball
	burst.Anchored = true
	burst.CanCollide = false
	burst.Material = Enum.Material.Neon
	burst.Color = self._finishVfxColor
	burst.Transparency = 0.15
	burst.Size = Vector3.new(3, 3, 3)
	burst.CFrame = EntityVisualAdapter.GetWorldCFrame(runnerEntity)
	burst.Parent = arena

	local tw = TweenService:Create(
		burst,
		TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(18, 18, 18),
			Transparency = 1,
		}
	)
	tw.Completed:Connect(function()
		if burst.Parent then
			burst:Destroy()
		end
	end)
	tw:Play()
end

function VfxManager.GetQuality(self: VfxManagerInstance): VfxQualityLevel
	return self._quality
end

function VfxManager.CycleQuality(self: VfxManagerInstance): VfxQualityLevel
	local idx = table.find(QUALITY_CYCLE, self._quality) or 1
	local nextIdx = (idx % #QUALITY_CYCLE) + 1
	self._quality = QUALITY_CYCLE[nextIdx]
	if self._quality == "Low" or self._quality == "Off" then
		self:_setSpeedLinesVisible(false, 0)
	end
	return self._quality
end

function VfxManager.ResetHeat(self: VfxManagerInstance)
	self._overdriveTriggered = false
	self._afterimageAccumSec = 0
	self._lastCoreEntity = nil
	self._lastCoreColor = nil
	self:_setSpeedLinesVisible(false, 0)
end

function VfxManager.TriggerOverdriveShockwave(self: VfxManagerInstance, worldPos: Vector3)
	if self._overdriveTriggered or self._quality == "Off" then
		return
	end
	self._overdriveTriggered = true

	local arena = workspace:FindFirstChild("ActiveArena")
	if not arena then
		return
	end

	local spec = AssetRegistry.GetModelSpec("prop_overdrive_sonic_cone_vfx")
	local ring = Instance.new("Part")
	ring.Name = "OverdriveShockwave"
	ring.Shape = Enum.PartType.Cylinder
	ring.Anchored = true
	ring.CanCollide = false
	ring.Material = Enum.Material.Neon
	ring.Color = self._auraPrimaryColor
	ring.Transparency = ActiveProfile.visualsAndTraining.shockwaveInitialTransparency
	ring.Size = Vector3.new(0.8, 3.0, 3.0)
	ring.CFrame = CFrame.new(worldPos) * CFrame.Angles(0, math.rad(90), 0)
	ring.Parent = arena

	local tw = TweenService:Create(
		ring,
		TweenInfo.new(0.45, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(1.8, spec.sizeStuds.x * 2.2, spec.sizeStuds.y * 2.2),
			Transparency = 1,
		}
	)
	tw.Completed:Connect(function()
		if ring.Parent then
			ring:Destroy()
		end
	end)
	tw:Play()
end

function VfxManager.Step(
	self: VfxManagerInstance,
	dt: number,
	localLaneIndex: number,
	speedNorm: number,
	inOverdrive: boolean
)
	self:_setSpeedLinesVisible(inOverdrive, dt)

	-- TASK-041 [P1-5]: True rising-edge shockwave trigger so Ev02 multi-Power-Smash triggers fresh rings!
	if not inOverdrive then
		self._overdriveTriggered = false
	end

	local arena = workspace:FindFirstChild("ActiveArena")
	if not arena then
		return
	end

	local runnerEntity = arena:FindFirstChild(string.format("LaneRunner_%d", localLaneIndex))
	if not (runnerEntity and EntityVisualAdapter.IsVisualEntity(runnerEntity)) then
		return
	end

	-- Diegetic Kinetic Core Color Language (polymorphic via EntityVisualAdapter; preserves Model PBR skins!)
	local accentAttr = runnerEntity:GetAttribute("ArchetypeAccentHex")
	local baseAccentColor = if type(accentAttr) == "string"
		then parseHexColor(accentAttr, COLOR_COBALT)
		else COLOR_COBALT

	local targetColor = if inOverdrive
		then self._auraSecondaryColor
		elseif speedNorm >= 0.45 then self._auraPrimaryColor
		else baseAccentColor
	if self._lastCoreEntity ~= runnerEntity or self._lastCoreColor ~= targetColor then
		EntityVisualAdapter.SetVisualColor(runnerEntity, targetColor)
		self._lastCoreEntity = runnerEntity
		self._lastCoreColor = targetColor
	end
	if inOverdrive then
		self:TriggerOverdriveShockwave(EntityVisualAdapter.GetWorldPosition(runnerEntity))
	end

	-- Smooth TweenService fading Afterimage trail clones (High: 0.08s, Medium: 0.16s, Low/Off: off)
	if not inOverdrive or self._quality == "Low" or self._quality == "Off" then
		return
	end
	local interval = if self._quality == "High" then 0.08 else 0.16
	self._afterimageAccumSec += dt
	if self._afterimageAccumSec >= interval then
		self._afterimageAccumSec = 0
		local ghost = EntityVisualAdapter.CreateAfterimageProxy(
			runnerEntity,
			self._auraPrimaryColor,
			0.55,
			arena
		)
		local targetSize = EntityVisualAdapter.GetBoundingSize(runnerEntity) * 1.12

		local tw = TweenService:Create(
			ghost,
			TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{
				Transparency = 1,
				Size = targetSize,
			}
		)
		tw.Completed:Connect(function()
			if ghost.Parent then
				ghost:Destroy()
			end
		end)
		tw:Play()
	end
end

return VfxManager
