--!strict
-- Dynamic Athletic Camera Director
-- Drives tight low behind-shoulder chase framing and speed-coupled FOV warp (70 -> 90 deg, scaled by VFX Quality).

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
		_bobClock: number,
		_smoothedOffset: Vector3?,
		_needsSnap: boolean,
		_spectating: boolean,
		_spectatorLanes: { number },
		_spectatorCursor: number,
		_eventId: string,
	},
	CameraDirector
))

local QUALITY_MAX_FOV_OFFSET: { [VfxQualityLevel]: number } = {
	High = 20, -- 70 -> 90 deg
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
		_bobClock = 0,
		_smoothedOffset = nil :: Vector3?,
		_needsSnap = true,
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
		self._needsSnap = true
		self._smoothedOffset = nil
		self._bobClock = 0
	else
		camera.CameraType = Enum.CameraType.Custom
		camera.FieldOfView = self._baseFov
		self._currentFov = self._baseFov
		self._smoothedOffset = nil
		self._needsSnap = true
	end
end

-- At JUDGING the avatar is still on the race deck. Only aim once back at spawn.
function CameraDirector.FaceLaunchPods(self: CameraDirectorInstance, character: Model?)
	local camera = workspace.CurrentCamera
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if self._active or not camera or not root or not root:IsA("BasePart") then
		return
	end
	local target = root.Position + Vector3.new(0, 1.5, 0)
	if camera.CameraType ~= Enum.CameraType.Custom then
		return
	end
	-- Reset the default camera's cached heading on this transition only.
	camera.CameraType = Enum.CameraType.Scriptable
	camera.Focus = CFrame.new(target)
	camera.CFrame = CFrame.lookAt(target + Vector3.new(0, 5, -12), target)
	camera.CameraType = Enum.CameraType.Custom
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
		return
	end

	self._bobClock += dt

	-- Dynamic FOV expansion coupled to normalized speed u and Overdrive state (70 -> 90 deg on High)
	local allowedSpan =
		math.min(self._maxFov - self._baseFov, QUALITY_MAX_FOV_OFFSET[self._quality] or 20)
	local boostFactor = if inOverdrive then 1.0 else math.clamp(speedNorm, 0, 1) * 0.72
	local targetFov = self._baseFov + allowedSpan * boostFactor
	local fovAlpha = 1 - math.exp(-dt * 8)
	self._currentFov += (targetFov - self._currentFov) * fovAlpha
	camera.FieldOfView = self._currentFov

	-- Event-adaptive Neo-Arcade camera framing
	local camOffset: Vector3
	local lookAhead: Vector3
	if self._eventId == "ev07_reflex_sniper" then
		camOffset = Vector3.new(0, 4, -8)
		lookAhead = runnerWorldPos + Vector3.new(0, 2, 15)
	elseif self._eventId == "ev08_hyper_hurdle" then
		camOffset = Vector3.new(2.8, 5, -12)
		lookAhead = runnerWorldPos + Vector3.new(0, -1, 10)
	elseif self._eventId == "ev01_aero_glider" then
		camOffset = Vector3.new(14, 9, -22)
		lookAhead = runnerWorldPos + Vector3.new(0, -1, 14)
	elseif self._eventId == "ev02_tower_breaker" then
		camOffset = Vector3.new(10, 6.5, -15)
		lookAhead = runnerWorldPos + Vector3.new(0, 10, 6)
	else
		-- TASK-045: Tight low behind-shoulder chase camera (zero Z trailing lag at 127 studs/s!)
		-- Smooths ONLY the relative offset so camera distance stays strictly 10.3..12.6 studs (< 14 studs).
		local speedFrac = math.clamp(speedNorm, 0, 1)
		local desiredOffset = Vector3.new(3.2, 4.2, -11.5)
			:Lerp(Vector3.new(2.2, 3.4, -9.5), speedFrac)
		local offAlpha = 1 - math.exp(-dt * 10)
		local prevOff = self._smoothedOffset or desiredOffset
		local smoothOff = prevOff:Lerp(desiredOffset, offAlpha)
		self._smoothedOffset = smoothOff
		camOffset = smoothOff
		if inOverdrive and (self._quality == "High" or self._quality == "Medium") then
			local bobAmp = if self._quality == "High" then 0.14 else 0.08
			camOffset += Vector3.new(
				math.sin(self._bobClock * 16.0) * bobAmp * 0.6,
				math.abs(math.sin(self._bobClock * 20.0)) * bobAmp,
				0
			)
		end
		lookAhead = Vector3.new(
			runnerWorldPos.X * 0.65 - 2.5,
			runnerWorldPos.Y + 2.0,
			runnerWorldPos.Z + 44
		)
	end
	local targetCf = CFrame.lookAt(runnerWorldPos + camOffset, lookAhead)
	if
		self._eventId == "slice_01_turbo_sprint"
		or self._needsSnap
		or (camera.CFrame.Position - targetCf.Position).Magnitude > 60
	then
		self._needsSnap = false
		camera.CFrame = targetCf
	else
		camera.CFrame = camera.CFrame:Lerp(targetCf, 1 - math.exp(-dt * 12))
	end
end

return CameraDirector
