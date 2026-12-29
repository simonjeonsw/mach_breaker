--!strict
-- Pure Ev01 Aero Glider Launch Kinematics (Zero Roblox Instance dependencies)
-- Phase 1: Runway Charge (high-drag RENDA quadDrag=3.7491 + Parabolic Response Curve 0x009420)
-- Phase 2: Timing Liftoff Gate (ACTION_CENTER / Space oscillating angle 15..65 deg, optimal 42 deg + mobile generosity)
-- Phase 3: Canyon Glide & Touchdown (higher_is_better meters, ROM Medium Lv1 410m..Lv8 510m, WR 600m)

-- selene: allow(incorrect_standard_library_use)
local GameTypes = require("../Types/GameTypes")
-- selene: allow(incorrect_standard_library_use)
local RendaPhysics = require("./RendaPhysics")

export type GliderPhase = "RUNWAY" | "GLIDING" | "LANDED"

export type AeroGliderConfig = {
	runwayDurationSec: number,
	canyonMaxMeters: number,
	quadDragRatePerSec: number,
	linearDragPerSec: number,
	impulseAlternating: number,
	impulseSimultaneous: number,
	impulseSingle: number,
	minAlternatingSeparationMs: number,
	parabolicCurveK: number,
	angleMinDeg: number,
	angleMaxDeg: number,
	optimalAngleDeg: number,
	optimalToleranceDeg: number,
	playerHitboxGenerosityPct: number,
	angleSweepFreqHz: number,
	baseGlideMeters: number,
	glideSpanMeters: number,
	referenceCurvePeak: number,
	glideDurationSec: number,
	casualLiftMult: number, -- 1.08 for Aero in Casual; 1.00 in Ranked
	minRunwayLaunchFrac: number?, -- defaults to 0.35 (prevents accidental instant liftoff at 0 speed)
}

export type AeroGliderState = {
	phase: GliderPhase,
	renda: RendaPhysics.RendaState,
	runwayElapsedSec: number,
	runwayProgressNorm: number, -- [0, 1] along runway
	currentAngleDeg: number,
	lockedAngleDeg: number?,
	launchCurvedSpeed: number,
	targetDistanceMeters: number,
	currentDistanceMeters: number,
	glideElapsedSec: number,
	altitudeNorm: number, -- [0, 1] visual soar arc
	progressNorm: number, -- [0, 1] total visual progress (0..0.25 runway, 0.25..1.0 canyon)
	hasUserLaunch: boolean,
	finished: boolean,
	lockedOnTimeout: boolean,
	triggeredOverdrive: boolean,
}

export type GliderStepEvents = {
	launched: boolean,
	triggeredOverdrive: boolean,
	touchedDown: boolean,
}

local AeroGliderKinematics = {}

-- Applies archetype-specific Casual modifiers (Aero +8% lift, Ironclad +10% timing generosity);
-- returns exact normalized 1.00x clone in RANKED_TIMETRIAL.
function AeroGliderKinematics.ApplyArchetypeModifiers(
	baseCfg: AeroGliderConfig,
	archetypeId: string,
	isRanked: boolean,
	aeroCasualLiftBonusPct: number?
): AeroGliderConfig
	local cfg = table.clone(baseCfg)
	cfg.casualLiftMult = 1.0
	if isRanked then
		return cfg
	end
	if archetypeId == "archetype_precision_dash" then
		local liftBonus = aeroCasualLiftBonusPct or 8
		cfg.casualLiftMult = 1 + liftBonus / 100
	elseif archetypeId == "archetype_martial_power" then
		-- Fix #10 (TASK-040): Ironclad +10% timing-window generosity in Casual / Knockout
		cfg.optimalToleranceDeg *= 1.10
	end
	return cfg
end

function AeroGliderKinematics.NewState(): AeroGliderState
	return {
		phase = "RUNWAY",
		renda = RendaPhysics.NewState(0.2),
		runwayElapsedSec = 0,
		runwayProgressNorm = 0,
		currentAngleDeg = 42.0,
		lockedAngleDeg = nil,
		launchCurvedSpeed = 0,
		targetDistanceMeters = 0,
		currentDistanceMeters = 0,
		glideElapsedSec = 0,
		altitudeNorm = 0,
		progressNorm = 0,
		hasUserLaunch = false,
		finished = false,
		lockedOnTimeout = false,
		triggeredOverdrive = false,
	}
end

function AeroGliderKinematics.HasParticipated(state: AeroGliderState): boolean
	return state.renda.hasInput or state.hasUserLaunch
end

function AeroGliderKinematics.ComputeAngleQuality(angleDeg: number, cfg: AeroGliderConfig): number
	local halfSpan = math.max(1, (cfg.angleMaxDeg - cfg.angleMinDeg) * 0.5)
	local effectiveTol = cfg.optimalToleranceDeg * (1 + cfg.playerHitboxGenerosityPct / 100)
	local errDeg = math.abs(angleDeg - cfg.optimalAngleDeg)
	if errDeg <= effectiveTol * 0.35 then
		return 1.0
	end
	local adjustedErr = math.max(0, errDeg - effectiveTol * 0.35)
	local normErr = math.clamp(adjustedErr / halfSpan, 0, 1)
	-- Smooth cosine falloff down to 0.28 minimum quality for extreme bad launch angles
	return math.clamp(0.28 + 0.72 * math.cos(normErr * math.pi * 0.5), 0.28, 1.0)
end

function AeroGliderKinematics.ComputeGlideDistanceMeters(
	rawSpeedNorm: number,
	launchAngleDeg: number,
	cfg: AeroGliderConfig
): (number, number)
	local curvedSpeed = RendaPhysics.ApplyParabolicCurve(rawSpeedNorm, cfg.parabolicCurveK)
	local speedFactor = math.clamp(curvedSpeed / math.max(0.05, cfg.referenceCurvePeak), 0, 1.15)
	local angleQuality = AeroGliderKinematics.ComputeAngleQuality(launchAngleDeg, cfg)
	local rawDist = cfg.baseGlideMeters
		+ cfg.glideSpanMeters * speedFactor * (0.30 + 0.70 * angleQuality) * cfg.casualLiftMult
	local clampedDist = math.clamp(rawDist, 100, cfg.canyonMaxMeters)
	return clampedDist, curvedSpeed
end

function AeroGliderKinematics.TriggerLaunch(
	state: AeroGliderState,
	cfg: AeroGliderConfig,
	forcedAngleDeg: number?
): boolean
	if state.phase ~= "RUNWAY" or state.lockedOnTimeout then
		return false
	end
	local angle = if forcedAngleDeg ~= nil then forcedAngleDeg else state.currentAngleDeg
	state.lockedAngleDeg = angle
	local dist, curved =
		AeroGliderKinematics.ComputeGlideDistanceMeters(state.renda.speedNorm, angle, cfg)
	state.launchCurvedSpeed = curved
	state.targetDistanceMeters = dist
	state.phase = "GLIDING"
	state.glideElapsedSec = 0
	return true
end

function AeroGliderKinematics.ApplyInputPulse(
	state: AeroGliderState,
	actionMask: GameTypes.ActionMask,
	cfg: AeroGliderConfig,
	externalMult: number
): { wasCleanAlternating: boolean, launched: boolean }
	if state.finished or state.lockedOnTimeout then
		return { wasCleanAlternating = false, launched = false }
	end

	if actionMask == GameTypes.ACTION_CENTER then
		local minFrac = math.clamp(cfg.minRunwayLaunchFrac or 0.35, 0, 0.95)
		if
			state.phase == "RUNWAY"
			and state.runwayElapsedSec >= cfg.runwayDurationSec * minFrac
		then
			local didLaunch = AeroGliderKinematics.TriggerLaunch(state, cfg, nil)
			if didLaunch then
				state.hasUserLaunch = true
			end
			return { wasCleanAlternating = false, launched = didLaunch }
		end
		return { wasCleanAlternating = false, launched = false }
	end

	if state.phase ~= "RUNWAY" then
		return { wasCleanAlternating = false, launched = false }
	end

	local rendaCfg: RendaPhysics.RendaConfig = {
		quadDragRatePerSec = cfg.quadDragRatePerSec,
		linearDragPerSec = cfg.linearDragPerSec,
		impulseAlternating = cfg.impulseAlternating,
		impulseSimultaneous = cfg.impulseSimultaneous,
		impulseSingle = cfg.impulseSingle,
		minAlternatingSeparationMs = cfg.minAlternatingSeparationMs,
		uncappedZeroDragMode = false,
	}
	local outcome = RendaPhysics.ApplyInputPulse(state.renda, actionMask, rendaCfg, externalMult)
	return { wasCleanAlternating = outcome.wasCleanAlternating, launched = false }
end

function AeroGliderKinematics.LockOnTimeout(state: AeroGliderState)
	state.lockedOnTimeout = true
end

function AeroGliderKinematics.Step(
	state: AeroGliderState,
	dt: number,
	cfg: AeroGliderConfig,
	dragReliefFrac: number
): GliderStepEvents
	local ev: GliderStepEvents = {
		launched = false,
		triggeredOverdrive = false,
		touchedDown = false,
	}
	if state.finished or state.lockedOnTimeout then
		return ev
	end

	if state.phase == "RUNWAY" then
		local rendaCfg: RendaPhysics.RendaConfig = {
			quadDragRatePerSec = cfg.quadDragRatePerSec,
			linearDragPerSec = cfg.linearDragPerSec,
			impulseAlternating = cfg.impulseAlternating,
			impulseSimultaneous = cfg.impulseSimultaneous,
			impulseSingle = cfg.impulseSingle,
			minAlternatingSeparationMs = cfg.minAlternatingSeparationMs,
			uncappedZeroDragMode = false,
		}
		RendaPhysics.Step(state.renda, dt, rendaCfg, dragReliefFrac)
		state.runwayElapsedSec += dt
		state.runwayProgressNorm = math.clamp(state.runwayElapsedSec / cfg.runwayDurationSec, 0, 1)

		-- Oscillating sweet-spot launch angle needle (15..65 deg)
		local mid = (cfg.angleMinDeg + cfg.angleMaxDeg) * 0.5
		local amp = (cfg.angleMaxDeg - cfg.angleMinDeg) * 0.5
		state.currentAngleDeg = mid
			+ amp * math.sin(state.runwayElapsedSec * math.pi * 2 * cfg.angleSweepFreqHz)
		state.progressNorm = state.runwayProgressNorm * 0.25
		state.altitudeNorm = 0

		-- Fix #7: Raise runway Overdrive threshold from 0.45 to 0.70 so Overdrive triggers at high runway speed
		if not state.triggeredOverdrive and state.renda.speedNorm >= 0.70 then
			state.triggeredOverdrive = true
			ev.triggeredOverdrive = true
		end

		-- Cliff edge auto-launch with suboptimal angle if player missed ACTION_CENTER
		if state.runwayElapsedSec >= cfg.runwayDurationSec then
			local autoAngle = cfg.angleMinDeg + 5.0 -- Suboptimal shallow angle penalty
			if AeroGliderKinematics.TriggerLaunch(state, cfg, autoAngle) then
				ev.launched = true
			end
		end
	elseif state.phase == "GLIDING" then
		state.glideElapsedSec += dt
		local tNorm = math.clamp(state.glideElapsedSec / math.max(0.5, cfg.glideDurationSec), 0, 1)
		-- Smooth ease-out horizontal glide curve + parabolic soar altitude arc
		local horizEase = 1 - (1 - tNorm) * (1 - tNorm)
		state.currentDistanceMeters = state.targetDistanceMeters * horizEase
		state.altitudeNorm = 4 * tNorm * (1 - tNorm)
		state.progressNorm = 0.25
			+ 0.75 * math.clamp(state.currentDistanceMeters / cfg.canyonMaxMeters, 0, 1)

		if tNorm >= 1 then
			state.phase = "LANDED"
			state.currentDistanceMeters = state.targetDistanceMeters
			state.altitudeNorm = 0
			state.finished = true
			ev.touchedDown = true
		end
	end

	return ev
end

return AeroGliderKinematics
