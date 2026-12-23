--!strict
-- Dynamic Athletic Camera Director
-- Drives dramatic track-side chase framing and speed-coupled FOV warp (70 -> 88 deg, scaled by VFX Quality).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)

export type VfxQualityLevel = "High" | "Medium" | "Low" | "Off"

local CameraDirector = {}
CameraDirector.__index = CameraDirector

export type CameraDirectorInstance = typeof(setmetatable(
	{} :: {
		_active: boolean,
		_baseFov: number,
		_maxFov: number,
		_quality: VfxQualityLevel,
		_currentFov: number,
	},
	CameraDirector
))

local QUALITY_MAX_FOV_OFFSET: { [VfxQualityLevel]: number } = {
	High = 18, -- 70 -> 88 deg
	Medium = 14, -- 70 -> 84 deg
	Low = 8, -- 70 -> 78 deg
	Off = 0, -- Locked 70 deg (zero motion sickness)
}

function CameraDirector.new(): CameraDirectorInstance
	local baseFov = ActiveProfile.controlsAndFeel.cameraFovBaseDeg
	local maxFov = ActiveProfile.controlsAndFeel.cameraFovOverdriveMaxDeg
	return setmetatable({
		_active = false,
		_baseFov = baseFov,
		_maxFov = maxFov,
		_quality = "High" :: VfxQualityLevel,
		_currentFov = baseFov,
	}, CameraDirector)
end

function CameraDirector.SetVfxQuality(self: CameraDirectorInstance, quality: VfxQualityLevel)
	self._quality = quality
end

function CameraDirector.SetRaceCameraActive(self: CameraDirectorInstance, active: boolean)
	self._active = active
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	if active then
		camera.CameraType = Enum.CameraType.Scriptable
	else
		camera.CameraType = Enum.CameraType.Custom
		camera.FieldOfView = self._baseFov
		self._currentFov = self._baseFov
	end
end

function CameraDirector.Step(
	self: CameraDirectorInstance,
	dt: number,
	runnerWorldPos: Vector3,
	speedNorm: number,
	inOverdrive: boolean
)
	if not self._active then
		return
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end

	-- Dynamic FOV expansion coupled to normalized speed u and Overdrive state
	local allowedSpan =
		math.min(self._maxFov - self._baseFov, QUALITY_MAX_FOV_OFFSET[self._quality] or 18)
	local boostFactor = if inOverdrive then 1.0 else math.clamp(speedNorm, 0, 1) * 0.72
	local targetFov = self._baseFov + allowedSpan * boostFactor
	local fovAlpha = 1 - math.exp(-dt * 8)
	self._currentFov += (targetFov - self._currentFov) * fovAlpha
	camera.FieldOfView = self._currentFov

	-- Neo-Arcade angled chase-side framing showing both player lane and parallel Maglev Express
	local camOffset = Vector3.new(12, 8.5, -16)
	local lookAhead = runnerWorldPos + Vector3.new(-3.5, 1.5, 18)
	local targetCf = CFrame.lookAt(runnerWorldPos + camOffset, lookAhead)
	camera.CFrame = camera.CFrame:Lerp(targetCf, 1 - math.exp(-dt * 12))
end

return CameraDirector
