--!strict
-- Client VFX Manager with 4-Level Quality Toggle (High | Medium | Low | Off)
-- Handles 70% Overdrive sonic cone shockwave, Kinetic Core color shifts, and afterimage trails.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AssetRegistry = require(ReplicatedStorage.Shared.AssetRegistry)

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
	},
	VfxManager
))

local function parseHexColor(hex: string, fallback: Color3): Color3
	local clean = string.gsub(hex, "#", "")
	if #clean ~= 6 then
		return fallback
	end
	local r = tonumber(string.sub(clean, 1, 2), 16)
	local g = tonumber(string.sub(clean, 3, 4), 16)
	local b = tonumber(string.sub(clean, 5, 6), 16)
	if r and g and b then
		return Color3.fromRGB(r, g, b)
	end
	return fallback
end

function VfxManager.new(): VfxManagerInstance
	return setmetatable({
		_quality = "High" :: VfxQualityLevel,
		_afterimageAccumSec = 0,
		_overdriveTriggered = false,
		_auraPrimaryColor = COLOR_GOLD,
		_auraSecondaryColor = COLOR_CRIMSON,
		_finishVfxColor = COLOR_GOLD,
	}, VfxManager)
end

function VfxManager.SetQuality(self: VfxManagerInstance, quality: VfxQualityLevel)
	self._quality = quality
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
	if self._quality == "Off" then
		return
	end
	local arena = workspace:FindFirstChild("ActiveArena")
	if not arena then
		return
	end
	local runnerPart = arena:FindFirstChild(string.format("LaneRunner_%d", localLaneIndex))
	if not (runnerPart and runnerPart:IsA("BasePart")) then
		return
	end

	local burst = Instance.new("Part")
	burst.Name = "FinishExplosionBurst"
	burst.Shape = Enum.PartType.Ball
	burst.Anchored = true
	burst.CanCollide = false
	burst.Material = Enum.Material.Neon
	burst.Color = self._finishVfxColor
	burst.Transparency = 0.3
	burst.Size = Vector3.new(10, 10, 10)
	burst.CFrame = runnerPart.CFrame
	burst.Parent = arena

	task.delay(0.55, function()
		if burst.Parent then
			burst:Destroy()
		end
	end)
end

function VfxManager.GetQuality(self: VfxManagerInstance): VfxQualityLevel
	return self._quality
end

function VfxManager.CycleQuality(self: VfxManagerInstance): VfxQualityLevel
	local idx = table.find(QUALITY_CYCLE, self._quality) or 1
	local nextIdx = (idx % #QUALITY_CYCLE) + 1
	self._quality = QUALITY_CYCLE[nextIdx]
	return self._quality
end

function VfxManager.ResetHeat(self: VfxManagerInstance)
	self._overdriveTriggered = false
	self._afterimageAccumSec = 0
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
	ring.Transparency = 0.25
	ring.Size = Vector3.new(1.2, spec.sizeStuds.x, spec.sizeStuds.y)
	ring.CFrame = CFrame.new(worldPos) * CFrame.Angles(0, math.rad(90), 0)
	ring.Parent = arena

	task.delay(0.45, function()
		if ring.Parent then
			ring:Destroy()
		end
	end)
end

function VfxManager.Step(
	self: VfxManagerInstance,
	dt: number,
	localLaneIndex: number,
	speedNorm: number,
	inOverdrive: boolean
)
	local arena = workspace:FindFirstChild("ActiveArena")
	if not arena then
		return
	end

	local runnerPart = arena:FindFirstChild(string.format("LaneRunner_%d", localLaneIndex))
	if not (runnerPart and runnerPart:IsA("BasePart")) then
		return
	end

	-- Diegetic Kinetic Core Color Language (incorporates equipped Mach Aura colorway in Overdrive)
	if inOverdrive then
		runnerPart.Color = self._auraSecondaryColor
		self:TriggerOverdriveShockwave(runnerPart.Position)
	elseif speedNorm >= 0.45 then
		runnerPart.Color = self._auraPrimaryColor
	else
		runnerPart.Color = COLOR_COBALT
	end

	-- Afterimage trail clones (High: 0.08s interval, Medium: 0.16s interval, Low/Off: disabled)
	if not inOverdrive or self._quality == "Low" or self._quality == "Off" then
		return
	end
	local interval = if self._quality == "High" then 0.08 else 0.16
	self._afterimageAccumSec += dt
	if self._afterimageAccumSec >= interval then
		self._afterimageAccumSec = 0
		local ghost = Instance.new("Part")
		ghost.Name = "AfterimageClone"
		ghost.Anchored = true
		ghost.CanCollide = false
		ghost.Material = Enum.Material.Neon
		ghost.Color = self._auraPrimaryColor
		ghost.Transparency = 0.65
		ghost.Size = runnerPart.Size
		ghost.CFrame = runnerPart.CFrame
		ghost.Parent = arena

		task.delay(0.25, function()
			if ghost.Parent then
				ghost:Destroy()
			end
		end)
	end
end

return VfxManager
