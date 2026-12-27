--!strict
-- Pure Sprint Kinematics Engine for Event 00 (slice_01_turbo_sprint)
-- 100m (357.14 studs), GO! 62.5% launch burst, 70% Overdrive, 91.82% Homestretch,
-- Casual Lag-Assist LUT vs Ranked 1.00x lock, and distance-driven stride cadence.

export type SprintConfig = {
	trackLengthMeters: number,
	trackLengthStuds: number,
	overdriveTriggerNorm: number,
	homestretchTriggerNorm: number,
	launchBurstNorm: number,
	minSpeedFloorNorm: number,
	maxSpeedNormPerSec: number,
	lagAssistEnabled: boolean,
	lagAssistMultipliers: { number },
	strideCycleTriggerStuds: number,
	archetypeSpeedMult: number?, -- 1.0 in RANKED_TIMETRIAL
}

export type SprintRunnerState = {
	posNorm: number, -- [0, 1+]
	elapsedSec: number,
	launchKickRemainingSec: number,
	inOverdrive: boolean,
	inHomestretch: boolean,
	finished: boolean,
	finishTimeSec: number?,
	strideAccumulatorStuds: number,
	strideStepCount: number,
	animationPlaybackSpeed: number,
}

export type SprintStepEvents = {
	triggeredOverdrive: boolean,
	triggeredHomestretch: boolean,
	crossedFinish: boolean,
	strideStepsAdvanced: number,
}

local SprintKinematics = {}

-- Exact ROM bucket size: 64 / 13456 = 0.00475624...
local LAG_ASSIST_BUCKET_NORM = 64 / 13456
-- Exact ROM GO! 3-frame launch kick: (3 * 32) / 13456 over 0.05s
local GO_LAUNCH_KICK_DURATION_SEC = 0.05
local GO_LAUNCH_KICK_RATE_NORM_PER_SEC = (96 / 13456) / GO_LAUNCH_KICK_DURATION_SEC

function SprintKinematics.NewRunnerState(): SprintRunnerState
	return {
		posNorm = 0,
		elapsedSec = 0,
		launchKickRemainingSec = GO_LAUNCH_KICK_DURATION_SEC,
		inOverdrive = false,
		inHomestretch = false,
		finished = false,
		finishTimeSec = nil,
		strideAccumulatorStuds = 0,
		strideStepCount = 0,
		animationPlaybackSpeed = 1.0,
	}
end

function SprintKinematics.GetLagAssistMultiplier(
	leaderPosNorm: number,
	runnerPosNorm: number,
	config: SprintConfig
): number
	if not config.lagAssistEnabled then
		return 1.0
	end
	local mults = config.lagAssistMultipliers
	if #mults == 0 then
		return 1.0
	end
	local gap = math.max(0, leaderPosNorm - runnerPosNorm)
	local bucketIndex = math.floor(gap / LAG_ASSIST_BUCKET_NORM) + 1
	local clampedIndex = math.clamp(bucketIndex, 1, #mults)
	return mults[clampedIndex]
end

function SprintKinematics.ComputeStridePlaybackSpeed(
	effectiveSpeedNorm: number,
	config: SprintConfig,
	baseCycleDurationSec: number?
): number
	local studsPerSec = effectiveSpeedNorm * config.maxSpeedNormPerSec * config.trackLengthStuds
	local cycleDuration = baseCycleDurationSec or 0.45
	-- One full L+R run cycle spans 2 stride triggers (scaled for stylized R15 readability)
	local nominalStudsPerCycle = math.max(0.1, config.strideCycleTriggerStuds * 24)
	local cyclesPerSec = studsPerSec / nominalStudsPerCycle
	return math.clamp(cyclesPerSec * cycleDuration, 0.5, 3.2)
end

function SprintKinematics.StepRunner(
	runner: SprintRunnerState,
	speedStartNorm: number,
	speedEndNorm: number,
	leaderPosNorm: number,
	dt: number,
	config: SprintConfig,
	hasStarted: boolean?
): SprintStepEvents
	local events: SprintStepEvents = {
		triggeredOverdrive = false,
		triggeredHomestretch = false,
		crossedFinish = false,
		strideStepsAdvanced = 0,
	}

	if dt <= 0 then
		return events
	end

	local prevPos = runner.posNorm
	local prevElapsed = runner.elapsedSec
	runner.elapsedSec += dt

	if runner.finished then
		runner.animationPlaybackSpeed = 0.6
		return events
	end

	-- The race clock runs while a player waits. Do not let the speed floor
	-- carry an untouched lane into overdrive or across the line.
	if hasStarted == false then
		runner.animationPlaybackSpeed = 0
		return events
	end

	-- Trapezoidal velocity integration for dt framerate invariance across 30/60/144 FPS
	local effStart = math.max(speedStartNorm, config.minSpeedFloorNorm)
	local effEnd = math.max(speedEndNorm, config.minSpeedFloorNorm)
	local effAvg = 0.5 * (effStart + effEnd)

	local lagMult = SprintKinematics.GetLagAssistMultiplier(leaderPosNorm, prevPos, config)
	local archMult = config.archetypeSpeedMult or 1.0
	local deltaPos = effAvg * config.maxSpeedNormPerSec * lagMult * archMult * dt

	-- Apply GO! launch kick over first 50ms (matches ROM State 7)
	if runner.launchKickRemainingSec > 0 then
		local kickDt = math.min(dt, runner.launchKickRemainingSec)
		deltaPos += GO_LAUNCH_KICK_RATE_NORM_PER_SEC * kickDt
		runner.launchKickRemainingSec -= kickDt
	end

	runner.posNorm = prevPos + deltaPos

	-- Distance-driven stride cadence (matches ROM 16-unit stride counter)
	local deltaStuds = deltaPos * config.trackLengthStuds
	runner.strideAccumulatorStuds += deltaStuds
	local triggerStuds = math.max(0.05, config.strideCycleTriggerStuds)
	if runner.strideAccumulatorStuds >= triggerStuds then
		local steps = math.floor(runner.strideAccumulatorStuds / triggerStuds)
		runner.strideAccumulatorStuds -= steps * triggerStuds
		runner.strideStepCount += steps
		events.strideStepsAdvanced = steps
	end

	runner.animationPlaybackSpeed = SprintKinematics.ComputeStridePlaybackSpeed(effAvg, config)

	-- Milestone transitions
	if not runner.inOverdrive and runner.posNorm >= config.overdriveTriggerNorm then
		runner.inOverdrive = true
		events.triggeredOverdrive = true
	end

	if not runner.inHomestretch and runner.posNorm >= config.homestretchTriggerNorm then
		runner.inHomestretch = true
		events.triggeredHomestretch = true
	end

	-- Exact sub-frame interpolated finish time lock for 0.01s photo-finish precision
	if runner.posNorm >= 1.0 then
		local frac = if deltaPos > 0 then math.clamp((1.0 - prevPos) / deltaPos, 0, 1) else 1
		runner.finishTimeSec = prevElapsed + frac * dt
		runner.finished = true
		events.crossedFinish = true
	end

	return events
end

function SprintKinematics.NormToStuds(posNorm: number, config: SprintConfig): number
	return posNorm * config.trackLengthStuds
end

function SprintKinematics.NormToMeters(posNorm: number, config: SprintConfig): number
	return posNorm * config.trackLengthMeters
end

return SprintKinematics
