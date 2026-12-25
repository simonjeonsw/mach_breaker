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
		_spectating: boolean,
		_spectatorLanes: { number },
		_spectatorCursor: number,
		_eventId: string,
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
		_spectating = false,
		_spectatorLanes = { 1, 2 },
		_spectatorCursor = 1,
		_eventId = "slice_01_turbo_sprint",
	}, CameraDirector)
end

function CameraDirector.SetEventId(self: CameraDirectorInstance, eventId: string)
	self._eventId = eventId
end

function CameraDirector.SetSpectatorMode(
	self: CameraDirectorInstance,
	enabled: boolean,
	activeLanes: { number }?
)
	self._spectating = enabled
	if activeLanes and #activeLanes > 0 then
		self._spectatorLanes = table.clone(activeLanes)
		self._spectatorCursor = math.clamp(self._spectatorCursor, 1, #self._spectatorLanes)
	end
end

function CameraDirector.IsSpectating(self: CameraDirectorInstance): boolean
	return self._spectating
end

function CameraDirector.GetSpectatorLane(self: CameraDirectorInstance): number
	if #self._spectatorLanes == 0 then
		return 1
	end
	return self._spectatorLanes[self._spectatorCursor] or 1
end

function CameraDirector.CycleSpectatorTarget(self: CameraDirectorInstance, delta: number): number
	local count = #self._spectatorLanes
	if count == 0 then
		return 1
	end
	self._spectatorCursor = ((self._spectatorCursor - 1 + delta) % count) + 1
	return self._spectatorLanes[self._spectatorCursor]
end

function CameraDirector.SetVfxQuality(self: CameraDirectorInstance, quality: VfxQualityLevel)
	self._quality = quality
end

function CameraDirector.IsRaceCameraActive(self: CameraDirectorInstance): boolean
	return self._active
end

function CameraDirector.SetRaceCameraActive(self: CameraDirectorInstance, active: boolean)
	-- TASK-041B [FIX-2]: Transition-only camera toggle so non-participant syncs never clobber Studio or Lobby preview cameras
	if self._active == active then
		return
	end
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
	if camera.CameraType ~= Enum.CameraType.Scriptable then
		camera.CameraType = Enum.CameraType.Scriptable
	end

	-- Dynamic FOV expansion coupled to normalized speed u and Overdrive state
	local allowedSpan =
		math.min(self._maxFov - self._baseFov, QUALITY_MAX_FOV_OFFSET[self._quality] or 18)
	local boostFactor = if inOverdrive then 1.0 else math.clamp(speedNorm, 0, 1) * 0.72
	local targetFov = self._baseFov + allowedSpan * boostFactor
	local fovAlpha = 1 - math.exp(-dt * 8)
	self._currentFov += (targetFov - self._currentFov) * fovAlpha
	camera.FieldOfView = self._currentFov

	-- Event-adaptive Neo-Arcade camera framing
	local camOffset: Vector3
	local lookAhead: Vector3
	if self._eventId == "ev01_aero_glider" then
		camOffset = Vector3.new(14, 9, -22)
		lookAhead = runnerWorldPos + Vector3.new(0, -1, 14)
	elseif self._eventId == "ev02_tower_breaker" then
		camOffset = Vector3.new(10, 6.5, -15)
		lookAhead = runnerWorldPos + Vector3.new(0, 10, 6)
	else
		-- Deliverable 10: Forward-diagonal Hyperloop chase framing keeping player runner,
		-- overhead speed arches, AND parallel 3-car Maglev Express rail dramatically in view!
		camOffset = Vector3.new(15, 9.5, -19)
		lookAhead = Vector3.new(
			runnerWorldPos.X * 0.55 - 8.5,
			runnerWorldPos.Y + 2.2,
			runnerWorldPos.Z + 28
		)
	end
	local targetCf = CFrame.lookAt(runnerWorldPos + camOffset, lookAhead)
	camera.CFrame = camera.CFrame:Lerp(targetCf, 1 - math.exp(-dt * 12))
end

return CameraDirector
