--!strict
-- Headless Lune Unit & Fuzz Test Suite (`lune run tests/lune/runner`)
-- Proves: (1) ROM Reference Parity, (2) dt Invariance, (3) 30Hz/45Hz/Robotic Anti-Macro,
--         (4) 32-byte RaceSnapshot Buffer Roundtrip, (5) Security & Economy Sanity Fuzzing.

-- selene: allow(incorrect_standard_library_use)
local fs = require("@lune/fs")
-- selene: allow(incorrect_standard_library_use)
local process = require("@lune/process")
-- selene: allow(incorrect_standard_library_use)
local serde = require("@lune/serde")

-- selene: allow(incorrect_standard_library_use)
local SprintStanding = require("../../src/shared/MathCore/SprintStanding")
-- selene: allow(incorrect_standard_library_use)
local ActiveProfile = require("../../src/shared/Profiles/ActiveProfile")
-- selene: allow(incorrect_standard_library_use)
local AssetRegistry = require("../../src/shared/AssetRegistry")
-- selene: allow(incorrect_standard_library_use)
local ArchetypePassives = require("../../src/shared/MathCore/ArchetypePassives")
-- selene: allow(incorrect_standard_library_use)
local DpShowcaseLayout = require("../../src/shared/MathCore/DpShowcaseLayout")
-- selene: allow(incorrect_standard_library_use)
local ResponsiveScaleMath = require("../../src/shared/MathCore/ResponsiveScaleMath")
-- selene: allow(incorrect_standard_library_use)
local RunnerAnimPolicy = require("../../src/shared/MathCore/RunnerAnimPolicy")
-- selene: allow(incorrect_standard_library_use)
local PodZoneMath = require("../../src/shared/MathCore/PodZoneMath")
-- selene: allow(incorrect_standard_library_use)
local InputChordPolicy = require("../../src/shared/MathCore/InputChordPolicy")
-- selene: allow(incorrect_standard_library_use)
local GhostLaneAllocator = require("../../src/shared/MathCore/GhostLaneAllocator")
-- selene: allow(incorrect_standard_library_use)
local GameTypes = require("../../src/shared/Types/GameTypes")
-- selene: allow(incorrect_standard_library_use)
local NetworkSchema = require("../../src/shared/Types/NetworkSchema")
-- selene: allow(incorrect_standard_library_use)
local RendaPhysics = require("../../src/shared/MathCore/RendaPhysics")
-- selene: allow(incorrect_standard_library_use)
local RhythmCombo = require("../../src/shared/MathCore/RhythmCombo")
-- selene: allow(incorrect_standard_library_use)
local SprintKinematics = require("../../src/shared/MathCore/SprintKinematics")
-- selene: allow(incorrect_standard_library_use)
local BotController = require("../../src/shared/MathCore/BotController")
-- selene: allow(incorrect_standard_library_use)
local VerdictEngine = require("../../src/shared/MathCore/VerdictEngine")
-- selene: allow(incorrect_standard_library_use)
local ProfileMigration = require("../../src/shared/MathCore/ProfileMigration")
-- selene: allow(incorrect_standard_library_use)
local ShopLedger = require("../../src/shared/MathCore/ShopLedger")
-- selene: allow(incorrect_standard_library_use)
local PolicyRules = require("../../src/shared/MathCore/PolicyRules")
-- selene: allow(incorrect_standard_library_use)
local GhostCodec = require("../../src/shared/MathCore/GhostCodec")
-- selene: allow(incorrect_standard_library_use)
local TournamentBracket = require("../../src/shared/MathCore/TournamentBracket")
-- selene: allow(incorrect_standard_library_use)
local QueueManager = require("../../src/shared/MathCore/QueueManager")
-- selene: allow(incorrect_standard_library_use)
local DailyRetention = require("../../src/shared/MathCore/DailyRetention")
-- selene: allow(incorrect_standard_library_use)
local AeroGliderKinematics = require("../../src/shared/MathCore/AeroGliderKinematics")
-- selene: allow(incorrect_standard_library_use)
local TowerBreakerKinematics = require("../../src/shared/MathCore/TowerBreakerKinematics")
-- selene: allow(incorrect_standard_library_use)
local SanityValidator = require("../../src/server/Security/SanityValidator")
-- selene: allow(incorrect_standard_library_use)
local AntiMacroDetector = require("../../src/server/Security/AntiMacroDetector")

-- Helper: locate Event 00 (slice_01_turbo_sprint) strictly from compiled ActiveProfile
local function getEv00Spec()
	for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
		if ev.id == "slice_01_turbo_sprint" then
			return ev
		end
	end
	error("slice_01_turbo_sprint missing from ActiveProfile")
end

local ev00 = getEv00Spec()
local ev00Params = ev00.parameters

local function buildEv00RendaConfig(): RendaPhysics.RendaConfig
	return {
		quadDragRatePerSec = ev00Params.quadDragRatePerSec :: number,
		linearDragPerSec = ev00Params.linearDragPerSec :: number,
		impulseAlternating = ev00Params.impulseAlternating :: number,
		impulseSimultaneous = ev00Params.impulseSimultaneous :: number,
		impulseSingle = ev00Params.impulseSingle :: number,
		minAlternatingSeparationMs = ActiveProfile.controlsAndFeel.minAlternatingSeparationMs,
		uncappedZeroDragMode = false,
	}
end

local function buildEv00SprintConfig(lagAssistEnabled: boolean): SprintKinematics.SprintConfig
	return {
		trackLengthMeters = ev00Params.trackLengthMeters :: number,
		trackLengthStuds = ev00Params.trackLengthStuds :: number,
		overdriveTriggerNorm = ev00Params.overdriveTriggerNorm :: number,
		homestretchTriggerNorm = ev00Params.homestretchTriggerNorm :: number,
		launchBurstNorm = ev00Params.launchBurstNorm :: number,
		minSpeedFloorNorm = ev00Params.minSpeedFloorNorm :: number,
		maxSpeedNormPerSec = ev00Params.maxSpeedNormPerSec :: number,
		lagAssistEnabled = lagAssistEnabled,
		lagAssistMultipliers = ev00Params.lagAssistMultipliers :: { number },
		strideCycleTriggerStuds = ActiveProfile.controlsAndFeel.strideCycleTriggerStuds,
		archetypeSpeedMult = 1.0,
	}
end

local function buildAntiMacroConfig(): AntiMacroDetector.AntiMacroConfig
	return {
		slidingWindowSec = ActiveProfile.security.antiMacroSlidingWindowSec,
		maxInputsPerSec = ActiveProfile.security.antiMacroMaxInputsPerSec,
		minIntervalStdDevMs = ActiveProfile.security.antiMacroMinIntervalStdDevMs,
		entropySampleSize = ActiveProfile.security.antiMacroEntropySampleSize,
		penaltyMult = ActiveProfile.security.antiMacroPenaltyMult,
		entropyMinCheckHz = 9.0,
		jitterGracePulses = ActiveProfile.security.antiMacroJitterGracePulses,
	}
end

-- Helper: deterministic pulse schedule generator (with optional realistic human jitter)
type ScheduledPulse = {
	timeSec: number,
	mask: number,
}

local function generateAlternatingSchedule(
	hz: number,
	durationSec: number,
	jitterAmplitudeMs: number?
): { ScheduledPulse }
	local pulses: { ScheduledPulse } = {}
	local basePeriod = 1.0 / hz
	local jitterSec = (jitterAmplitudeMs or 0) / 1000
	-- Deterministic jitter pattern (mean ~0, realistic human stdDev ~0.68 * jitterAmplitudeMs)
	local jitterPattern = { -0.9, 0.7, -0.4, 1.0, -0.8, 0.5, 0.9, -0.6, 0.3, -1.0, 0.8, -0.2 }

	local t = 0.0
	local idx = 0
	while t <= durationSec do
		idx += 1
		local offset = if jitterSec > 0
			then jitterPattern[((idx - 1) % #jitterPattern) + 1] * jitterSec
			else 0
		local pulseTime = math.max(0.0, t + offset)
		-- Ensure strictly non-decreasing schedule timestamps
		if #pulses > 0 and pulseTime <= pulses[#pulses].timeSec then
			pulseTime = pulses[#pulses].timeSec + 0.001
		end
		local mask = if idx % 2 == 1 then GameTypes.ACTION_LEFT else GameTypes.ACTION_RIGHT
		table.insert(pulses, { timeSec = pulseTime, mask = mask })
		t += basePeriod
	end
	return pulses
end

-- Simulates a full 100m Ev00 sprint with configurable FPS, pulse schedule, and optional AntiMacro/Combo
local function simulateEv00Sprint(
	fps: number,
	schedule: { ScheduledPulse },
	useAntiMacro: boolean,
	useRhythmCombo: boolean
): {
	finishTimeSec: number,
	overdriveTriggered: boolean,
	homestretchTriggered: boolean,
	anyAntiMacroFlag: boolean,
	rankedValid: boolean,
	strideSteps: number,
}
	local dt = 1.0 / fps
	local rendaCfg = buildEv00RendaConfig()
	local sprintCfg = buildEv00SprintConfig(false)
	local rendaState = RendaPhysics.NewState(sprintCfg.launchBurstNorm)
	local runner = SprintKinematics.NewRunnerState()
	local detector = AntiMacroDetector.new(buildAntiMacroConfig())
	local comboState = RhythmCombo.NewState()
	local comboCfg: RhythmCombo.RhythmComboConfig = {
		maxDragReliefPct = ActiveProfile.controlsAndFeel.rhythmComboDragReliefMaxPct,
	}

	local pulseCursor = 1
	local currentTime = 0.0
	local overdriveTriggered = false
	local homestretchTriggered = false
	local anyFlag = false

	-- Advance frame-by-frame, splitting sub-steps cleanly at exact pulse timestamps for dt invariance
	while not runner.finished and currentTime < ev00.durationSec do
		local frameEnd = currentTime + dt
		local segStart = currentTime

		while pulseCursor <= #schedule and schedule[pulseCursor].timeSec <= frameEnd do
			local p = schedule[pulseCursor]
			local subDt = math.max(0, p.timeSec - segStart)
			if subDt > 0 then
				local relief = if useRhythmCombo
					then RhythmCombo.Step(comboState, subDt, comboCfg)
					else 0
				local v0 = rendaState.speedNorm
				local v1 = RendaPhysics.Step(rendaState, subDt, rendaCfg, relief)
				local evs =
					SprintKinematics.StepRunner(runner, v0, v1, runner.posNorm, subDt, sprintCfg)
				if evs.triggeredOverdrive then
					overdriveTriggered = true
				end
				if evs.triggeredHomestretch then
					homestretchTriggered = true
				end
				if runner.finished then
					break
				end
			end

			segStart = p.timeSec
			local extMult = 1.0
			local antiMacroClean = true
			if useAntiMacro then
				local verdict = detector:EvaluatePulse(1, p.timeSec)
				extMult = verdict.effectiveMult
				if verdict.isFlagged then
					anyFlag = true
					antiMacroClean = false
				end
			end

			local outcome = RendaPhysics.ApplyInputPulse(rendaState, p.mask, rendaCfg, extMult)
			if useRhythmCombo then
				RhythmCombo.RecordPulse(
					comboState,
					outcome.wasCleanAlternating,
					antiMacroClean,
					comboCfg
				)
			end
			pulseCursor += 1
		end

		if not runner.finished then
			local remDt = math.max(0, frameEnd - segStart)
			if remDt > 0 then
				local relief = if useRhythmCombo
					then RhythmCombo.Step(comboState, remDt, comboCfg)
					else 0
				local v0 = rendaState.speedNorm
				local v1 = RendaPhysics.Step(rendaState, remDt, rendaCfg, relief)
				local evs =
					SprintKinematics.StepRunner(runner, v0, v1, runner.posNorm, remDt, sprintCfg)
				if evs.triggeredOverdrive then
					overdriveTriggered = true
				end
				if evs.triggeredHomestretch then
					homestretchTriggered = true
				end
			end
		end

		currentTime = frameEnd
	end

	local pState = detector:GetPlayerState(1)
	return {
		finishTimeSec = runner.finishTimeSec or ev00.durationSec,
		overdriveTriggered = overdriveTriggered,
		homestretchTriggered = homestretchTriggered,
		anyAntiMacroFlag = anyFlag,
		rankedValid = pState.rankedValid,
		strideSteps = runner.strideStepCount,
	}
end

-- ============================================================================
-- TEST SUITES (5 MANDATORY SUITES)
-- ============================================================================
local tests: { { name: string, fn: () -> string } } = {}

-- Test 1: Reference Parity + MathCore Subsystems (Parabolic Curve, Zero-Drag Ev02, BotController, VerdictEngine)
table.insert(tests, {
	name = "Test_1_Reference_Parity_And_MathCore",
	fn = function()
		local sched12 = generateAlternatingSchedule(12.0, 20.0, 0)
		local sched14 = generateAlternatingSchedule(14.0, 20.0, 0)

		local run12 = simulateEv00Sprint(60, sched12, false, false)
		local run14 = simulateEv00Sprint(60, sched14, false, false)

		local diff12 = math.abs(run12.finishTimeSec - 9.58)
		local diff14 = math.abs(run14.finishTimeSec - 8.90)
		assert(
			diff12 <= 0.15,
			string.format(
				"12Hz parity mismatch: got %.4fs vs 9.58s (diff %.4fs)",
				run12.finishTimeSec,
				diff12
			)
		)
		assert(
			diff14 <= 0.15,
			string.format(
				"14Hz parity mismatch: got %.4fs vs 8.90s (diff %.4fs)",
				run14.finishTimeSec,
				diff14
			)
		)
		assert(run12.overdriveTriggered and run12.homestretchTriggered, "Milestones must trigger")
		assert(run12.strideSteps > 800, "Distance-driven stride steps expected ~841")

		-- Verify parabolic response curve (0x009420): f(0.5; 0) == 0.5, f(0.5; -128) == 0.625, f(0.5; 128) == 0.375
		assert(
			math.abs(RendaPhysics.ApplyParabolicCurve(0.5, 0) - 0.5) < 1e-6,
			"Parabolic curve k=0 failed"
		)
		assert(
			math.abs(RendaPhysics.ApplyParabolicCurve(0.5, -128) - 0.625) < 1e-6,
			"Parabolic curve k=-128 failed"
		)
		assert(
			math.abs(RendaPhysics.ApplyParabolicCurve(0.5, 128) - 0.375) < 1e-6,
			"Parabolic curve k=128 failed"
		)

		-- Verify uncapped zero-drag mode (Ev02 Tower Breaker)
		local ev02State = RendaPhysics.NewState(0)
		local ev02Cfg: RendaPhysics.RendaConfig = {
			quadDragRatePerSec = 0,
			linearDragPerSec = 0,
			impulseAlternating = 0.5,
			impulseSimultaneous = 0.125,
			impulseSingle = 0.0625,
			minAlternatingSeparationMs = 33.33,
			uncappedZeroDragMode = true,
		}
		RendaPhysics.ApplyInputPulse(ev02State, GameTypes.ACTION_LEFT, ev02Cfg, 1.0)
		RendaPhysics.Step(ev02State, 0.1, ev02Cfg, 0)
		RendaPhysics.ApplyInputPulse(ev02State, GameTypes.ACTION_RIGHT, ev02Cfg, 1.0)
		RendaPhysics.Step(ev02State, 0.1, ev02Cfg, 0)
		RendaPhysics.ApplyInputPulse(ev02State, GameTypes.ACTION_LEFT, ev02Cfg, 1.0)
		assert(ev02State.speedNorm == 1.5, "Uncapped zero-drag mode must exceed 1.0 without decay")

		-- Verify BotController rubber-band convergence (Kp=1.125, tau=0.2667s)
		local botState = BotController.NewState(0.5, 12345)
		local botCfg: BotController.BotConfig = {
			rubberBandProportionalGainKp = ActiveProfile.aiBotController.rubberBandProportionalGainKp,
			velocitySmoothingTauSec = ActiveProfile.aiBotController.velocitySmoothingTauSec,
			minSpeedFloorNorm = ActiveProfile.aiBotController.minSpeedFloorNorm,
			skillTier = ActiveProfile.aiBotController.botSkillTiers.pro,
			enableRubberBand = true,
		}
		local boosted = BotController.StepRubberBandSpeed(botState, 0.60, 0.40, 0.70, 0.1, botCfg)
		assert(boosted > 0.5 and boosted <= 1.0, "Bot rubber-band should accelerate when trailing")

		-- Verify VerdictEngine across difficulties & normalized HARD Lv8 (11.8s)
		local verdictRule: VerdictEngine.EventVerdictRule = {
			scoreDirection = ev00.scoreDirection :: GameTypes.ScoreDirection,
			defaultWorldRecord = ev00.defaultWorldRecord,
			qualifyingByDifficulty = ev00.qualifyingByDifficulty,
			qualifyingMediumByLevel = ev00.qualifyingMediumByLevel,
		}
		local vWr = VerdictEngine.Evaluate(run14.finishTimeSec, verdictRule, "MEDIUM", 1)
		local vQual = VerdictEngine.Evaluate(12.50, verdictRule, "MEDIUM", 5)
		local vDq = VerdictEngine.Evaluate(12.00, verdictRule, "HARD", 8)
		assert(vWr.verdict == "NEW_WORLD_RECORD", "14Hz run must earn NEW_WORLD_RECORD")
		assert(vQual.verdict == "QUALIFIED", "12.50s must qualify Medium Lv5 (12.80s)")
		assert(
			vDq.verdict == "DISQUALIFIED" and vDq.qualifyingThreshold == 11.8,
			"12.00s must fail normalized HARD Lv8 (11.80s)"
		)

		return string.format(
			"12Hz=%.3fs (ref 9.58s, Δ=%.3fs) | 14Hz=%.3fs (ref 8.90s, Δ=%.3fs) | strides=%d",
			run12.finishTimeSec,
			diff12,
			run14.finishTimeSec,
			diff14,
			run12.strideSteps
		)
	end,
})

-- Test 2: dt Framerate Invariance (30 FPS vs 60 FPS vs 144 FPS < 0.05s spread)
table.insert(tests, {
	name = "Test_2_DeltaTime_Framerate_Invariance",
	fn = function()
		local sched12 = generateAlternatingSchedule(12.0, 20.0, 0)
		local t30 = simulateEv00Sprint(30, sched12, false, false).finishTimeSec
		local t60 = simulateEv00Sprint(60, sched12, false, false).finishTimeSec
		local t144 = simulateEv00Sprint(144, sched12, false, false).finishTimeSec

		local minT = math.min(t30, t60, t144)
		local maxT = math.max(t30, t60, t144)
		local spread = maxT - minT

		assert(
			spread < 0.05,
			string.format(
				"dt spread %.5fs exceeds 0.05s (30fps=%.4fs, 60fps=%.4fs, 144fps=%.4fs)",
				spread,
				t30,
				t60,
				t144
			)
		)

		return string.format(
			"30fps=%.4fs | 60fps=%.4fs | 144fps=%.4fs | spread=%.5fs (< 0.05s)",
			t30,
			t60,
			t144,
			spread
		)
	end,
})

-- Test 3: Anti-Macro Fuzz (30Hz, 45Hz Aliasing, 15.5Hz Robotic vs Organic 14Hz Human)
table.insert(tests, {
	name = "Test_3_AntiMacro_30Hz_45Hz_Robotic_Fuzz",
	fn = function()
		local wr = ev00.defaultWorldRecord -- 9.20s

		local sched30 = generateAlternatingSchedule(30.0, 25.0, 0)
		local sched45 = generateAlternatingSchedule(45.0, 25.0, 0)
		local sched155Robotic = generateAlternatingSchedule(15.5, 25.0, 0)
		-- Calibrated natural human jitter (~8.0ms interval stdDev at 14Hz: jitterAmplitudeMs=6.2 -> stdDev ~8.06ms)
		local sched14Human = generateAlternatingSchedule(14.0, 25.0, 6.2)

		-- Direct AntiMacroDetector assertion: natural human jitter (stdDev ~8ms at 14Hz) MUST NEVER false-positive
		local directDetector = AntiMacroDetector.new(buildAntiMacroConfig())
		local observedStdDev: number = 0
		for idx = 1, math.min(60, #sched14Human) do
			local v = directDetector:EvaluatePulse(777, sched14Human[idx].timeSec)
			assert(
				not v.isFlagged and v.rankedValid,
				string.format("False positive on organic 14Hz human at pulse %d: %s", idx, v.reason)
			)
			if v.intervalStdDevMs ~= nil then
				observedStdDev = v.intervalStdDevMs
			end
		end
		assert(
			observedStdDev >= 6.0 and observedStdDev <= 11.0,
			string.format("Expected human stdDev ~8ms, got %.2fms", observedStdDev)
		)

		-- Verify Ranked mode config disables RhythmCombo drag relief (0%) preserving exact 14Hz ~8.90s WR parity
		assert(
			ActiveProfile.controlsAndFeel.rankedRhythmComboDragReliefMaxPct == 0,
			"Ranked rhythmComboDragReliefMaxPct must be 0"
		)
		local resHumanRanked = simulateEv00Sprint(60, sched14Human, true, false)
		assert(
			not resHumanRanked.anyAntiMacroFlag and resHumanRanked.rankedValid,
			"Organic 14Hz human in Ranked must remain clean"
		)
		assert(
			math.abs(resHumanRanked.finishTimeSec - 8.90) <= 0.15,
			string.format(
				"Ranked 14Hz parity mismatch: %.3fs vs 8.90s",
				resHumanRanked.finishTimeSec
			)
		)

		local res30 = simulateEv00Sprint(60, sched30, true, true)
		local res45 = simulateEv00Sprint(60, sched45, true, true)
		local res155 = simulateEv00Sprint(60, sched155Robotic, true, true)
		local resHuman = simulateEv00Sprint(60, sched14Human, true, true)

		-- All 3 macros MUST be flagged, marked rankedValid=false, and blocked from beating 9.20s WR
		assert(res30.anyAntiMacroFlag and not res30.rankedValid, "30Hz macro must be flagged")
		assert(
			res30.finishTimeSec > wr,
			string.format("30Hz macro beat WR: %.3fs <= %.2fs", res30.finishTimeSec, wr)
		)

		assert(
			res45.anyAntiMacroFlag and not res45.rankedValid,
			"45Hz aliasing macro must be flagged"
		)
		assert(
			res45.finishTimeSec > wr,
			string.format("45Hz macro beat WR: %.3fs <= %.2fs", res45.finishTimeSec, wr)
		)

		assert(
			res155.anyAntiMacroFlag and not res155.rankedValid,
			"15.5Hz robotic macro must be flagged"
		)
		assert(
			res155.finishTimeSec > wr,
			string.format("15.5Hz robotic macro beat WR: %.3fs <= %.2fs", res155.finishTimeSec, wr)
		)

		-- Legitimate organic 14Hz human must NOT be falsely flagged and SHOULD beat WR
		assert(
			not resHuman.anyAntiMacroFlag and resHuman.rankedValid,
			"Organic 14Hz human must NOT be falsely flagged"
		)
		assert(
			resHuman.finishTimeSec < wr,
			string.format("Organic 14Hz human should beat WR: %.3fs", resHuman.finishTimeSec)
		)

		return string.format(
			"30Hz=%.2fs(FLAG) | 45Hz=%.2fs(FLAG) | 15.5Hz_0ms=%.2fs(FLAG) | Human14Hz(stdDev=%.1fms): Ranked=%.2fs Casual=%.2fs(CLEAN)",
			res30.finishTimeSec,
			res45.finishTimeSec,
			res155.finishTimeSec,
			observedStdDev,
			resHumanRanked.finishTimeSec,
			resHuman.finishTimeSec
		)
	end,
})

-- Test 4: 32-Byte Rem_RaceSnapshot Buffer Pack/Unpack Roundtrip (< 0.005 error)
table.insert(tests, {
	name = "Test_4_Network_Buffer_32Byte_Roundtrip",
	fn = function()
		local lanes: { GameTypes.LaneSnapshot } = {}
		for i = 1, 8 do
			lanes[i] = {
				laneIndex = i,
				posNorm = (i - 1) / 7.5 + 0.031,
				speedNorm = math.clamp(0.15 + i * 0.105, 0, 1),
				isOverdrive = (i % 2 == 0),
				isFinished = (i == 1 or i == 8),
			}
		end

		local original: GameTypes.RaceSnapshot = {
			serverTickMs = 8420,
			maglevPosNorm = 0.7845,
			overdriveBitmask = 0,
			finishedBitmask = 0,
			reservedFlags = 0x0003,
			lanes = lanes,
		}

		local packed = NetworkSchema.PackRaceSnapshot(original)
		assert(
			buffer.len(packed) == 32,
			string.format("Expected 32 bytes, got %d", buffer.len(packed))
		)

		local unpacked = NetworkSchema.UnpackRaceSnapshot(packed)
		assert(unpacked.serverTickMs == original.serverTickMs, "serverTickMs mismatch")
		assert(unpacked.reservedFlags == original.reservedFlags, "reservedFlags mismatch")

		local maxErr = math.abs(unpacked.maglevPosNorm - original.maglevPosNorm)
		for i = 1, 8 do
			local a = original.lanes[i]
			local b = unpacked.lanes[i]
			assert(a.isOverdrive == b.isOverdrive, "isOverdrive mismatch lane " .. i)
			assert(a.isFinished == b.isFinished, "isFinished mismatch lane " .. i)
			maxErr = math.max(maxErr, math.abs(a.posNorm - b.posNorm))
			maxErr = math.max(maxErr, math.abs(a.speedNorm - b.speedNorm))
		end

		assert(maxErr < 0.005, string.format("Quantization error %.6f >= 0.005", maxErr))

		-- Also validate 6-byte MashPulse roundtrip
		local pulseBuf = NetworkSchema.PackMashPulse({
			actionMask = GameTypes.ACTION_LEFT,
			seqId = 42,
			clientElapsedSec = 5.125,
		})
		assert(buffer.len(pulseBuf) == 6, "MashPulse must be 6 bytes")
		local pulseOut = NetworkSchema.UnpackMashPulse(pulseBuf)
		assert(
			pulseOut.actionMask == GameTypes.ACTION_LEFT and pulseOut.seqId == 42,
			"MashPulse header unpack mismatch"
		)
		assert(
			math.abs(pulseOut.clientElapsedSec - 5.125) < 1e-5,
			"MashPulse clientElapsedSec unpack mismatch"
		)

		return string.format(
			"RaceSnapshot=%d bytes | MashPulse=%d bytes | maxQuantErr=%.6f (< 0.005)",
			buffer.len(packed),
			buffer.len(pulseBuf),
			maxErr
		)
	end,
})

-- Test 5: Security & Economy Fuzzing (NaN, inf, -inf, negative, unwhitelisted, over-cap)
table.insert(tests, {
	name = "Test_5_Security_And_Economy_Fuzz",
	fn = function()
		local maxPerMin: { [string]: number } = {}
		local maxSoftCap: { [string]: number } = {}
		for _, cur in ipairs(ActiveProfile.economy.currencies) do
			maxPerMin[cur.id] = cur.maxGainPerMinuteSanityCap
			maxSoftCap[cur.id] = cur.maxSoftCap
		end

		local validator = SanityValidator.new(ActiveProfile.security.remoteRateLimitsPerSec, {
			rewardWhitelists = ActiveProfile.economy.rewardWhitelists,
			maxGainPerMinuteByCurrency = maxPerMin,
			maxSoftCapByCurrency = maxSoftCap,
		})

		local nanVal = 0 / 0
		local posInf = math.huge
		local negInf = -math.huge

		-- 1. Finite number guard
		assert(not SanityValidator.IsFiniteNumber(nanVal), "NaN must fail")
		assert(not SanityValidator.IsFiniteNumber(posInf), "+inf must fail")
		assert(not SanityValidator.IsFiniteNumber(negInf), "-inf must fail")
		assert(not SanityValidator.IsFiniteNumber("100"), "string must fail")
		assert(SanityValidator.IsFiniteNumber(123.45), "finite number must pass")

		-- 2. Malicious currency grants (100% rejected)
		local history: { SanityValidator.CurrencyGrantRecord } = {
			{ timestampSec = 100, amount = 4500 },
		}
		local badCases: { { src: string, amt: any, bal: number? } } = {
			{ src = "match_completion", amt = nanVal, bal = 0 },
			{ src = "match_completion", amt = posInf, bal = 0 },
			{ src = "match_completion", amt = negInf, bal = 0 },
			{ src = "match_completion", amt = -250, bal = 0 },
			{ src = "match_completion", amt = 0, bal = 0 },
			{ src = "exploit_admin_grant", amt = 100, bal = 0 },
			{ src = "match_completion", amt = 600, bal = 0 }, -- 4500 + 600 > 5000/min cap
			{ src = "match_completion", amt = 200, bal = 9999900 }, -- exceeds 10,000,000 soft cap
		}
		for idx, c in ipairs(badCases) do
			local res =
				validator:ValidateCurrencyGrant(c.src, c.amt, history, 110, "soft_coin", c.bal)
			assert(not res.allowed, string.format("Malicious case #%d was NOT rejected!", idx))
		end

		-- 3. Legitimate whitelisted grant within cap MUST succeed
		local okRes = validator:ValidateCurrencyGrant(
			"match_completion",
			250,
			history,
			110,
			"soft_coin",
			1000
		)
		assert(okRes.allowed, "Valid grant rejected: " .. okRes.reason)

		-- 4. Token bucket rate limit guard (PurchaseRequest = 2/sec)
		assert(
			validator:ConsumeRateLimit(99, "PurchaseRequest", 10.0) == true,
			"1st rate limit call should pass"
		)
		assert(
			validator:ConsumeRateLimit(99, "PurchaseRequest", 10.01) == true,
			"2nd rate limit call should pass"
		)
		assert(
			validator:ConsumeRateLimit(99, "PurchaseRequest", 10.02) == false,
			"3rd rapid call must be rate-limited"
		)

		return string.format(
			"Rejected %d/%d malicious fuzz payloads | Valid grant & rate-limit PASS",
			#badCases,
			#badCases
		)
	end,
})

-- Test 6: Economy, Shop Unlock/Equip & Idempotent ProcessReceipt Guard
table.insert(tests, {
	name = "Test_6_Economy_Shop_And_Receipt_Idempotency",
	fn = function()
		local profile = ProfileMigration.CreateTemplate()
		profile.coins = 400

		-- 1. Valid unlock deducts exact cost (Zephyr = 250 Apex Coins)
		local unlockOk = ShopLedger.TryUnlockItem(profile, "archetype", "archetype_agile_sprinter")
		assert(unlockOk.success, "Valid archetype unlock must succeed: " .. unlockOk.reason)
		assert(unlockOk.costDeducted == 250, "Exact cost 250 must be deducted")
		assert(profile.coins == 150, "Remaining balance must be 150")
		assert(
			profile.unlockedArchetypes["archetype_agile_sprinter"] == true
				and profile.equippedArchetype == "archetype_agile_sprinter",
			"Unlocked archetype must be owned and equipped"
		)

		-- 2. Insufficient funds rejected (Ironclad = 1000 > 150)
		local poorRes = ShopLedger.TryUnlockItem(profile, "archetype", "archetype_martial_power")
		assert(
			not poorRes.success and poorRes.reason == "INSUFFICIENT_FUNDS",
			"Insufficient funds unlock must be rejected"
		)
		assert(profile.coins == 150, "Balance must not change on rejected unlock")

		-- 3. Double-unlock rejected / idempotent
		local dupUnlock = ShopLedger.TryUnlockItem(profile, "archetype", "archetype_agile_sprinter")
		assert(
			not dupUnlock.success and dupUnlock.reason == "ALREADY_OWNED",
			"Double-unlock must be rejected as ALREADY_OWNED"
		)
		assert(profile.coins == 150, "Balance must not change on double-unlock")

		-- 4. Unwhitelisted item ID rejected
		local badItem = ShopLedger.TryUnlockItem(profile, "aura", "exploit_rainbow_god_aura")
		assert(
			not badItem.success and badItem.reason == "UNWHITELISTED_ITEM_ID",
			"Unwhitelisted item ID must be rejected"
		)

		-- 5. Valid cosmetic aura unlock (Solar Gold = 150)
		local auraOk = ShopLedger.TryUnlockItem(profile, "aura", "aura_solar_gold")
		assert(auraOk.success and profile.coins == 0, "Solar Gold aura unlock must leave 0 coins")
		assert(profile.equippedAura == "aura_solar_gold", "Solar Gold aura must equip cleanly")

		-- 6. ProcessReceipt duplicate PurchaseId idempotency (zero double-crediting)
		local maxPerMin: { [string]: number } = {}
		local maxSoftCap: { [string]: number } = {}
		for _, cur in ipairs(ActiveProfile.economy.currencies) do
			maxPerMin[cur.id] = cur.maxGainPerMinuteSanityCap
			maxSoftCap[cur.id] = cur.maxSoftCap
		end
		local validator = SanityValidator.new(ActiveProfile.security.remoteRateLimitsPerSec, {
			rewardWhitelists = ActiveProfile.economy.rewardWhitelists,
			maxGainPerMinuteByCurrency = maxPerMin,
			maxSoftCapByCurrency = maxSoftCap,
		})
		local grantHistory: { SanityValidator.CurrencyGrantRecord } = {}

		local r1 = ShopLedger.ProcessReceiptPure(
			profile,
			"rcpt_unit_001",
			"dp_coins_small",
			validator,
			grantHistory,
			1000
		)
		assert(
			r1.decision == "PurchaseGranted"
				and r1.alreadyProcessed == false
				and r1.coinsGranted == 1000
				and profile.coins == 1000,
			"First ProcessReceipt must grant +1000 coins"
		)

		local r2 = ShopLedger.ProcessReceiptPure(
			profile,
			"rcpt_unit_001",
			"dp_coins_small",
			validator,
			grantHistory,
			1005
		)
		assert(
			r2.decision == "PurchaseGranted"
				and r2.alreadyProcessed == true
				and r2.coinsGranted == 0
				and profile.coins == 1000,
			"Duplicate PurchaseId must return PurchaseGranted with 0 extra coins"
		)

		return "Unlock/Insufficient/Dup/Unwhitelisted PASS | ProcessReceipt idempotent (+1000 once, dup=0)"
	end,
})

-- Test 7: PolicyGuard Restricted-Region Filter & ProfileStore SchemaVersion 0 -> 1 Migration
table.insert(tests, {
	name = "Test_7_PolicyGuard_And_Schema_Migration",
	fn = function()
		-- 1. Legacy SchemaVersion 0 -> 1 migration integrity
		local legacyV0: { [string]: any } = {
			SchemaVersion = 0,
			softCoins = 320,
			prestigeMedals = 2,
			unlockedArchetypes = { "archetype_allrounder", "archetype_power_hybrid" },
			equippedArchetype = "archetype_power_hybrid",
			vfxQuality = "InvalidLegacyPreset",
		}
		local migrated = ProfileMigration.Migrate(legacyV0)
		assert(
			migrated.SchemaVersion == ProfileMigration.CURRENT_SCHEMA_VERSION,
			"SchemaVersion must upgrade 0 -> 2"
		)
		assert(
			migrated.coins == 320 and migrated.medals == 2,
			"Legacy currency balances must persist"
		)
		assert(
			migrated.unlockedArchetypes["archetype_power_hybrid"] == true
				and migrated.equippedArchetype == "archetype_power_hybrid",
			"Legacy unlocked array & equipped archetype must migrate cleanly"
		)
		assert(
			migrated.unlockedCosmetics["aura_cobalt_pulse"] == true
				and migrated.equippedAura == "aura_cobalt_pulse",
			"Default starter cosmetics must be reconciled"
		)
		assert(migrated.vfxQuality == "High", "Invalid legacy vfxQuality must normalize to High")
		assert(migrated.ftueStep == 0, "Missing ftueStep must default to 0")

		-- Idempotent second migration call
		local migratedAgain = ProfileMigration.Migrate(legacyV0)
		assert(
			migratedAgain.SchemaVersion == ProfileMigration.CURRENT_SCHEMA_VERSION
				and migratedAgain.coins == 320,
			"Repeated migration must be idempotent"
		)

		-- 2. PolicyGuard restricted-region filtering
		local fallbackPolicy = PolicyRules.ConservativeFallback()
		assert(
			fallbackPolicy.ArePaidRandomItemsRestricted == true,
			"Conservative fallback MUST restrict paid random items"
		)
		assert(
			PolicyRules.CanOfferPaidRandomItem(fallbackPolicy) == false,
			"Restricted policy must forbid paid random item offers"
		)

		local mockOffers = {
			{ id = "gp_apex_vip", displayName = "Apex VIP", isPaidRandomItem = false },
			{ id = "crate_mystery_rng", displayName = "Mystery Crate", isPaidRandomItem = true },
			{ id = "dp_coins_small", displayName = "Coin Pouch", isPaidRandomItem = false },
		}
		local restrictedOffers = PolicyRules.FilterOffers(mockOffers, fallbackPolicy)
		assert(
			#restrictedOffers == 2,
			"Restricted policy must strip paid random item offers (2 direct offers remain)"
		)
		for _, item in ipairs(restrictedOffers) do
			assert(not item.isPaidRandomItem, "No paid random item may survive restricted filter")
		end

		local openPolicy = PolicyRules.NormalizeRawPolicy({
			ArePaidRandomItemsRestricted = false,
			IsPaidItemTradingAllowed = true,
			AllowedExternalLinkReferences = { "Discord" },
		})
		local openOffers = PolicyRules.FilterOffers(mockOffers, openPolicy)
		assert(#openOffers == 3, "Unrestricted policy keeps all 3 offers")

		return "Migration v0->v2 PASS (coins=320, idempotent) | PolicyGuard filtered 1/1 paid RNG offer"
	end,
})

-- Test 8: GhostCodec 500-Byte (25s) Roundtrip, Backward-Compat 300B Decode & Interpolation
table.insert(tests, {
	name = "Test_8_GhostCodec_500B_And_300B_Compat",
	fn = function()
		local samples: { number } = table.create(GhostCodec.MAX_SAMPLES)
		for i = 1, GhostCodec.MAX_SAMPLES do
			samples[i] = math.min(1.0, (i - 1) / 200.0) -- reaches 1.0 at t=20.0s (sample 201)
		end

		local buf = GhostCodec.Encode(samples)
		assert(buffer.len(buf) == 500, "Full-duration ghost buffer MUST be exactly 500 bytes")

		-- Hex serialization roundtrip for DataStore/ProfileStore safety (1000 ASCII chars)
		local hex = GhostCodec.EncodeToHex(buf)
		assert(#hex == 1000, "Hex ghost string must be 1000 ASCII chars")
		local restored = GhostCodec.DecodeFromHex(hex)
		assert(restored ~= nil and buffer.len(restored :: buffer) == 500, "Hex decode failed")

		local decoded = GhostCodec.Decode(restored :: buffer)
		local maxErr = 0.0
		for i = 1, GhostCodec.MAX_SAMPLES do
			local err = math.abs(decoded[i] - samples[i])
			if err > maxErr then
				maxErr = err
			end
		end
		assert(
			maxErr < 0.0001,
			string.format("Ghost roundtrip quantization error %.6f >= 0.0001", maxErr)
		)

		-- Mid-frame linear interpolation at t = 18.25s (past legacy 15s cutoff -> 0.9125)
		local midVal = GhostCodec.EvaluateAt(restored :: buffer, 18.25)
		local midErr = math.abs(midVal - 0.9125)
		assert(
			midErr < 0.0001,
			string.format("Mid-frame interpolation mismatch: got %.6f vs 0.9125", midVal)
		)

		-- Backward-compatible decode of legacy 300-byte (150-sample) ghost buffer
		local legacyBuf = GhostCodec.Encode(samples, 150)
		assert(buffer.len(legacyBuf) == 300, "Legacy 150-sample buffer must be 300 bytes")
		local legacyHex = GhostCodec.EncodeToHex(legacyBuf)
		local legacyRestored = GhostCodec.DecodeFromHex(legacyHex)
		assert(
			legacyRestored ~= nil and buffer.len(legacyRestored :: buffer) == 300,
			"Legacy 300B hex decode must remain backward-compatible"
		)
		local legacyMid = GhostCodec.EvaluateAt(legacyRestored :: buffer, 10.0)
		assert(math.abs(legacyMid - 0.5) < 0.0001, "Legacy 300B evaluation failed")

		return string.format(
			"bytes=%d(hex=%d) | legacy300B=OK | maxErr=%.6f | interp(18.25s)=%.5f",
			buffer.len(buf),
			#hex,
			maxErr,
			midVal
		)
	end,
})

-- Test 9: TournamentBracket 8->4->2->1 Survival Knockout & Zero-Risk Cheer Prediction
table.insert(tests, {
	name = "Test_9_TournamentBracket_And_CheerPick",
	fn = function()
		local contestants: { TournamentBracket.Contestant } = {}
		for i = 1, 8 do
			table.insert(contestants, {
				id = "u:" .. tostring(i),
				userId = i,
				displayName = "Runner_" .. tostring(i),
				archetypeId = "archetype_allrounder",
				isBot = false,
				botSkillTier = nil,
			})
		end

		local bracket = TournamentBracket.New(contestants, ActiveProfile.tournamentConfig.rounds)

		-- Round 1 (8 -> Top 4) with deterministic tie-breaking on Lanes 4 & 5 (both 10.50s -> Lane 4 wins)
		local r1Results: { TournamentBracket.RoundResultEntry } = {
			{ contestantId = "u:1", laneIndex = 1, scoreValue = 9.80 },
			{ contestantId = "u:2", laneIndex = 2, scoreValue = 10.10 },
			{ contestantId = "u:3", laneIndex = 3, scoreValue = 10.20 },
			{ contestantId = "u:4", laneIndex = 4, scoreValue = 10.50 },
			{ contestantId = "u:5", laneIndex = 5, scoreValue = 10.50 }, -- tied with lane 4, loses tiebreak
			{ contestantId = "u:6", laneIndex = 6, scoreValue = 11.00 },
			{ contestantId = "u:7", laneIndex = 7, scoreValue = 11.40 },
			{ contestantId = "u:8", laneIndex = 8, scoreValue = 12.00 },
		}
		local out1 = TournamentBracket.ResolveRound(bracket, r1Results, 40)
		assert(#out1.advancing == 4 and #out1.eliminated == 4, "R1 must cut 8 -> 4")
		assert(out1.advancing[4].id == "u:4", "Tiebreak must favor lower laneIndex (u:4 over u:5)")
		assert(bracket.eliminatedUserIds[5] == true, "u:5 must be marked eliminated")
		assert(
			not out1.isTournamentComplete and out1.nextRoundIndex == 2,
			"Must advance to Round 2"
		)

		-- Round 2 (4 -> Top 2)
		local r2Results: { TournamentBracket.RoundResultEntry } = {
			{ contestantId = "u:1", laneIndex = 1, scoreValue = 9.50 },
			{ contestantId = "u:2", laneIndex = 2, scoreValue = 9.70 },
			{ contestantId = "u:3", laneIndex = 3, scoreValue = 10.00 },
			{ contestantId = "u:4", laneIndex = 4, scoreValue = 10.30 },
		}
		local out2 = TournamentBracket.ResolveRound(bracket, r2Results, 40)
		assert(#out2.advancing == 2 and #out2.eliminated == 2, "R2 must cut 4 -> 2")
		assert(TournamentBracket.IsFinalRound(bracket), "Round 3 must be Final")

		-- Active finalist cannot cheer-pick; eliminated spectators CAN cheer-pick for free
		assert(
			TournamentBracket.SetCheerPick(bracket, 1, "u:1") == false,
			"Active finalist must not cheer-pick"
		)
		assert(
			TournamentBracket.SetCheerPick(bracket, 5, "u:1") == true,
			"Eliminated spectator u:5 pick u:1 must succeed"
		)
		assert(
			TournamentBracket.SetCheerPick(bracket, 6, "u:2") == true,
			"Eliminated spectator u:6 pick u:2 must succeed"
		)

		-- Final (2 -> Champion u:1)
		local r3Results: { TournamentBracket.RoundResultEntry } = {
			{ contestantId = "u:1", laneIndex = 1, scoreValue = 9.15 },
			{ contestantId = "u:2", laneIndex = 2, scoreValue = 9.45 },
		}
		local out3 = TournamentBracket.ResolveRound(
			bracket,
			r3Results,
			ActiveProfile.tournamentConfig.cheerPredictionBonusCoins
		)
		assert(out3.isTournamentComplete, "Final must complete tournament")
		assert(out3.champion ~= nil and out3.champion.id == "u:1", "u:1 must be Champion")
		assert(#out3.cheerRewards == 2, "Must resolve both cheer predictions")
		assert(
			out3.cheerRewards[1].userId == 5
				and out3.cheerRewards[1].won == true
				and out3.cheerRewards[1].bonusCoins == 40,
			"Correct cheer pick must award +40 free coins"
		)
		assert(
			out3.cheerRewards[2].userId == 6
				and out3.cheerRewards[2].won == false
				and out3.cheerRewards[2].bonusCoins == 0,
			"Wrong cheer pick must lose 0 coins (zero-risk PolicyService compliant)"
		)

		return "8->4->2->Champion(u:1) tiebreak PASS | Cheer: winner=+40, miss=0 (zero-risk)"
	end,
})

-- Test 10: ProfileMigration v1->v2, UTC 7-Day Streak, Daily Quests & Personal Best (+75)
table.insert(tests, {
	name = "Test_10_MigrationV2_DailyRetention_PB",
	fn = function()
		-- 1. Lossless v1 -> v2 migration
		local v1Profile: { [string]: any } = {
			SchemaVersion = 1,
			coins = 170,
			medals = 1,
			unlockedArchetypes = { archetype_allrounder = true },
			equippedArchetype = "archetype_allrounder",
			unlockedCosmetics = { aura_cobalt_pulse = true, finish_classic_spark = true },
			equippedAura = "aura_cobalt_pulse",
			equippedFinishVfx = "finish_classic_spark",
			personalBests = { slice_01_turbo_sprint = 12.70 },
			dailyStreak = 0,
			processedReceipts = { rcpt_old = 100 },
			ftueStep = 5,
			vfxQuality = "High",
		}
		local migrated = ProfileMigration.Migrate(v1Profile)
		assert(
			migrated.SchemaVersion == ProfileMigration.CURRENT_SCHEMA_VERSION,
			"Must migrate v1 -> CURRENT_SCHEMA_VERSION"
		)
		assert(migrated.coins == 170 and migrated.ftueStep == 5, "Existing v1 fields must persist")
		assert(
			migrated.racesCompleted == 0 and migrated.modePreference == "CASUAL_HEAT",
			"New v2 fields must initialize cleanly"
		)
		local migratedTwice = ProfileMigration.Migrate(v1Profile)
		assert(
			migratedTwice.SchemaVersion == ProfileMigration.CURRENT_SCHEMA_VERSION
				and migratedTwice.coins == 170,
			"v1->current idempotent"
		)

		-- 2. UTC 7-day login streak rollover & same-day idempotency
		local day100 = DailyRetention.EvaluateLoginStreak(migrated, 100)
		assert(
			day100.claimed and day100.newStreakDay == 1 and day100.coinsAwarded == 100,
			"Day 1 streak must grant +100"
		)
		local day100Dup = DailyRetention.EvaluateLoginStreak(migrated, 100)
		assert(not day100Dup.claimed and day100Dup.coinsAwarded == 0, "Same-day streak idempotent")

		local day101 = DailyRetention.EvaluateLoginStreak(migrated, 101)
		assert(
			day101.claimed and day101.newStreakDay == 2 and day101.coinsAwarded == 150,
			"Consecutive Day 2 must grant +150"
		)

		local day105Gap = DailyRetention.EvaluateLoginStreak(migrated, 105)
		assert(
			day105Gap.claimed and day105Gap.newStreakDay == 1 and day105Gap.coinsAwarded == 100,
			"Missed day must gracefully reset streak to Day 1 (+100)"
		)

		-- 3. Daily Quest progress, claim & double-claim rejection
		local incomplete = DailyRetention.TryClaimQuest(migrated, "finish_heats_3")
		assert(
			not incomplete.success and incomplete.reason == "INCOMPLETE_QUEST",
			"Incomplete rejected"
		)
		DailyRetention.IncrementQuestProgress(migrated, "finish_heats_3", 3, 105)
		local claimOk = DailyRetention.TryClaimQuest(migrated, "finish_heats_3")
		assert(claimOk.success and claimOk.coinsAwarded == 125, "Completed quest must pay +125")
		local claimDup = DailyRetention.TryClaimQuest(migrated, "finish_heats_3")
		assert(
			not claimDup.success and claimDup.reason == "ALREADY_CLAIMED",
			"Double-claim rejected"
		)

		-- 4. Personal Best AFK/DQ guard + improvement (+75 bonus)
		local freshProfile = ProfileMigration.CreateTemplate()
		local dqRes = DailyRetention.EvaluatePersonalBest(
			freshProfile,
			"slice_01_turbo_sprint",
			22.64,
			nil,
			"DISQUALIFIED",
			"lower_is_better"
		)
		assert(
			not dqRes.isPersonalBest
				and dqRes.bonusCoins == 0
				and freshProfile.personalBests["slice_01_turbo_sprint"] == nil,
			"DISQUALIFIED/AFK run must NEVER earn PB +75 bonus or store PB"
		)

		local slower = DailyRetention.EvaluatePersonalBest(
			migrated,
			"slice_01_turbo_sprint",
			13.10,
			nil,
			"QUALIFIED",
			"lower_is_better"
		)
		assert(not slower.isPersonalBest and slower.bonusCoins == 0, "Slower run gives 0 PB bonus")
		local faster = DailyRetention.EvaluatePersonalBest(
			migrated,
			"slice_01_turbo_sprint",
			11.95,
			nil,
			"QUALIFIED",
			"lower_is_better"
		)
		assert(
			faster.isPersonalBest
				and faster.bonusCoins == 75
				and migrated.personalBests["slice_01_turbo_sprint"] == 11.95,
			"Qualified faster run must trigger PB +75 bonus and update personalBests"
		)

		return "Migration v1->v2 PASS | Streak(100->150->reset) | Quest(+125) | DQ PB blocked & Qualified PB(+75) PASS"
	end,
})

-- Test 11: Ev01 AeroGliderKinematics Parabolic Curve, Launch Angle & 45Hz Anti-Macro Guard
local function auditGliderConfig(): AeroGliderKinematics.AeroGliderConfig
	local ev01: ActiveProfile.EventStageSpec? = nil
	for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
		if ev.id == "ev01_aero_glider" then
			ev01 = ev
			break
		end
	end
	assert(ev01 ~= nil, "ev01_aero_glider missing from ActiveProfile")
	local p = (ev01 :: ActiveProfile.EventStageSpec).parameters

	local cfg: AeroGliderKinematics.AeroGliderConfig = {
		runwayDurationSec = p.runwayDurationSec :: number,
		canyonMaxMeters = p.canyonMaxMeters :: number,
		quadDragRatePerSec = p.quadDragRatePerSec :: number,
		linearDragPerSec = p.linearDragPerSec :: number,
		impulseAlternating = p.impulseAlternating :: number,
		impulseSimultaneous = p.impulseSimultaneous :: number,
		impulseSingle = p.impulseSingle :: number,
		minAlternatingSeparationMs = ActiveProfile.controlsAndFeel.minAlternatingSeparationMs,
		parabolicCurveK = p.parabolicCurveK :: number,
		angleMinDeg = p.angleMinDeg :: number,
		angleMaxDeg = p.angleMaxDeg :: number,
		optimalAngleDeg = p.optimalAngleDeg :: number,
		optimalToleranceDeg = p.optimalToleranceDeg :: number,
		playerHitboxGenerosityPct = ActiveProfile.controlsAndFeel.playerHitboxGenerosityPct,
		angleSweepFreqHz = p.angleSweepFreqHz :: number,
		baseGlideMeters = p.baseGlideMeters :: number,
		glideSpanMeters = p.glideSpanMeters :: number,
		referenceCurvePeak = p.referenceCurvePeak :: number,
		glideDurationSec = p.glideDurationSec :: number,
		casualLiftMult = 1.0,
	}
	cfg.minRunwayLaunchFrac = p.minRunwayLaunchFrac :: number
	return cfg
end

table.insert(tests, {
	name = "Audit_F001_F002_GliderSpaceLaunch_And_PartyRetry",
	fn = function()
		local g = AeroGliderKinematics
		local cfg = auditGliderConfig()
		local t = cfg.runwayDurationSec * (cfg.minRunwayLaunchFrac or 0.35)
		local st = g.NewState()
		g.Step(st, t - 0.001, cfg, 0)
		assert(
			not g.ApplyInputPulse(st, GameTypes.ACTION_CENTER, cfg, 1).launched,
			"premature launch"
		)
		assert(not g.HasParticipated(st), "early input counted as participation")
		st.runwayElapsedSec = t
		assert(
			g.ApplyInputPulse(st, GameTypes.ACTION_CENTER, cfg, 1).launched,
			"launch threshold rejected"
		)
		assert(
			not st.renda.hasInput and g.HasParticipated(st),
			"manual launch must count without acceleration"
		)
		g.Step(st, cfg.glideDurationSec + 0.1, cfg, 0)
		assert(st.finished and g.HasParticipated(st), "landing lost manual participation")
		local idle = g.NewState()
		g.Step(idle, cfg.runwayDurationSec + 0.1, cfg, 0)
		g.Step(idle, cfg.glideDurationSec + 0.1, cfg, 0)
		assert(
			idle.finished and not g.HasParticipated(idle),
			"idle landing counted as participation"
		)
		local function checkMode(mode: GameTypes.GameModeId)
			local q = QueueManager.New(8)
			local room = QueueManager.CreateRoom(q, 10)
			assert(
				QueueManager.JoinRoom(q, 11, room.roomCode :: string).success,
				"retry party setup"
			)
			assert(not QueueManager.JoinQueue(q, 11, mode), "non-leader started a party queue")
			for _, voter in { 11, 10 } do
				if mode == "RANKED_TIMETRIAL" then
					assert(not QueueManager.JoinQueue(q, voter, mode, true), "ranked retry allowed")
					continue
				end
				assert(QueueManager.JoinQueue(q, voter, mode, true))
				assert(QueueManager.JoinQueue(q, voter, mode, true))
				local batch = QueueManager.DequeueMatchBatch(q, mode, 8)
				assert(#batch == 1 and batch[1] == voter, "retry must enqueue only the voter")
			end
			assert(QueueManager.JoinQueue(q, 10, mode))
			assert(
				#QueueManager.DequeueMatchBatch(q, mode, 8) == 2,
				"regular party entry lost a member"
			)
		end
		checkMode("CASUAL_HEAT")
		checkMode("RANKED_TIMETRIAL")
		checkMode("FRIENDLY_SERIES")
		return "center launch, idle and individual consent"
	end,
})

table.insert(tests, {
	name = "Test_11_Ev01_AeroGlider_Parabolic_Macro",
	fn = function()
		local cfg = auditGliderConfig()

		local function simGlider(hz: number, launchAngleDeg: number, useAntiMacro: boolean): number
			local st = AeroGliderKinematics.NewState()
			local det = AntiMacroDetector.new({
				slidingWindowSec = ActiveProfile.security.antiMacroSlidingWindowSec,
				maxInputsPerSec = ActiveProfile.security.antiMacroMaxInputsPerSec,
				minIntervalStdDevMs = ActiveProfile.security.antiMacroMinIntervalStdDevMs,
				entropySampleSize = ActiveProfile.security.antiMacroEntropySampleSize,
				penaltyMult = ActiveProfile.security.antiMacroPenaltyMult,
				entropyMinCheckHz = 9.0,
			})
			local sched =
				generateAlternatingSchedule(hz, cfg.runwayDurationSec, if hz <= 16 then 12.0 else 0)
			local cursor = 1
			local dt = 1 / 60
			local t = 0
			while t < cfg.runwayDurationSec - 0.5 do
				local frameEnd = t + dt
				while cursor <= #sched and sched[cursor].timeSec <= frameEnd do
					local mult = 1.0
					if useAntiMacro then
						mult = det:EvaluatePulse(1, sched[cursor].timeSec).effectiveMult
					end
					AeroGliderKinematics.ApplyInputPulse(st, sched[cursor].mask, cfg, mult)
					cursor += 1
				end
				AeroGliderKinematics.Step(st, dt, cfg, 0)
				t = frameEnd
			end
			AeroGliderKinematics.TriggerLaunch(st, cfg, launchAngleDeg)
			for _ = 1, 500 do
				if st.finished then
					break
				end
				AeroGliderKinematics.Step(st, dt, cfg, 0)
			end
			return st.targetDistanceMeters
		end

		local d12Opt = simGlider(12.0, 42.0, true)
		local d14Opt = simGlider(14.0, 42.0, true)
		local d12Poor = simGlider(12.0, 15.0, true)
		local d45Macro = simGlider(45.0, 42.0, true)

		assert(
			d12Opt >= 410 and d12Opt <= 620,
			string.format("12Hz optimal glide %.1fm outside [410, 620]m", d12Opt)
		)
		assert(
			d14Opt >= 580 and d14Opt <= 640,
			string.format("14Hz optimal glide %.1fm outside [580, 640]m", d14Opt)
		)
		assert(
			d12Opt - d12Poor >= 120,
			string.format("Poor launch angle reduction too small: %.1fm vs %.1fm", d12Opt, d12Poor)
		)
		assert(
			d45Macro < 600.0 and d45Macro < d12Opt - 100,
			string.format("45Hz macro was NOT penalized properly: %.1fm", d45Macro)
		)

		return string.format(
			"12Hz@42deg=%.1fm | 14Hz@42deg=%.1fm | 12Hz@15deg=%.1fm | 45HzMacro=%.1fm (<600m WR)",
			d12Opt,
			d14Opt,
			d12Poor,
			d45Macro
		)
	end,
})

-- Test 12: Ev02 TowerBreakerKinematics Zero-Drag Mash, Anti-Macro & Post-Timeout DNF Guard
table.insert(tests, {
	name = "Test_12_Ev02_TowerBreaker_And_DNF_Guard",
	fn = function()
		local ev02: ActiveProfile.EventStageSpec? = nil
		for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
			if ev.id == "ev02_tower_breaker" then
				ev02 = ev
				break
			end
		end
		assert(ev02 ~= nil, "ev02_tower_breaker missing from ActiveProfile")
		local p = (ev02 :: ActiveProfile.EventStageSpec).parameters

		local cfg: TowerBreakerKinematics.TowerBreakerConfig = {
			totalSlabs = p.totalSlabs :: number,
			energyPerSlab = p.energyPerSlab :: number,
			hitEnergyAlternating = p.hitEnergyAlternating :: number,
			hitEnergySimultaneous = p.hitEnergySimultaneous :: number,
			hitEnergySingle = p.hitEnergySingle :: number,
			minAlternatingSeparationMs = ActiveProfile.controlsAndFeel.minAlternatingSeparationMs,
			powerSmashGaugeMax = p.powerSmashGaugeMax :: number,
			powerSmashBonusEnergy = p.powerSmashBonusEnergy :: number,
			casualPowerMult = 1.0,
		}

		local function simBreaker(
			hz: number,
			jitterSec: number,
			usePowerSmash: boolean
		): (boolean, number)
			local st = TowerBreakerKinematics.NewState(cfg)
			local det = AntiMacroDetector.new({
				slidingWindowSec = ActiveProfile.security.antiMacroSlidingWindowSec,
				maxInputsPerSec = ActiveProfile.security.antiMacroMaxInputsPerSec,
				minIntervalStdDevMs = ActiveProfile.security.antiMacroMinIntervalStdDevMs,
				entropySampleSize = ActiveProfile.security.antiMacroEntropySampleSize,
				penaltyMult = ActiveProfile.security.antiMacroPenaltyMult,
				entropyMinCheckHz = 9.0,
			})
			local sched = generateAlternatingSchedule(hz, 25.0, jitterSec)
			local cursor = 1
			local dt = 1 / 60
			local t = 0
			while t < 25.0 and not st.finished do
				local frameEnd = t + dt
				while cursor <= #sched and sched[cursor].timeSec <= frameEnd and not st.finished do
					local mult = det:EvaluatePulse(1, sched[cursor].timeSec).effectiveMult
					TowerBreakerKinematics.ApplyInputPulse(st, sched[cursor].mask, cfg, mult)
					if usePowerSmash and st.powerSmashReady then
						TowerBreakerKinematics.ApplyInputPulse(
							st,
							GameTypes.ACTION_CENTER,
							cfg,
							1.0
						)
					end
					cursor += 1
				end
				TowerBreakerKinematics.Step(st, dt)
				t = frameEnd
			end
			return st.finished, st.finishTimeSec or 25.0
		end

		local ok12, t12 = simBreaker(12.0, 12.0, true)
		local ok14, t14 = simBreaker(14.0, 12.0, true)
		local ok45, t45 = simBreaker(45.0, 0, true)
		local okBot, tBot = simBreaker(15.5, 0, true)

		assert(
			ok12 and t12 >= 12.0 and t12 <= 19.8,
			string.format("12Hz breaker time %.2fs outside ROM [12.0, 19.8]s", t12)
		)
		assert(
			ok14 and t14 >= 10.5 and t14 <= 15.0,
			string.format("14Hz breaker time %.2fs outside expected fast clear band", t14)
		)
		assert(
			not ok45 and t45 >= 25.0,
			string.format("45Hz macro must NOT clear tower (got %.2fs)", t45)
		)
		assert(
			not okBot and tBot >= 25.0,
			string.format("15.5Hz 0ms robotic macro must NOT clear tower (got %.2fs)", tBot)
		)

		-- Verify Brain Audit Fix #1: Timeout DNF lock rejects any post-timeout FINISH during BRAKE_COAST
		local dnfState = TowerBreakerKinematics.NewState(cfg)
		dnfState.cumulativeEnergy = dnfState.totalRequiredEnergy - 0.5
		TowerBreakerKinematics.LockOnTimeout(dnfState)
		local blocked =
			TowerBreakerKinematics.ApplyInputPulse(dnfState, GameTypes.ACTION_LEFT, cfg, 1.0)
		assert(
			not blocked.crossedFinish and not dnfState.finished and dnfState.finishTimeSec == nil,
			"Timeout DNF lock must block post-timeout FINISH writes"
		)

		return string.format(
			"12Hz=%.2fs | 14Hz=%.2fs | 45Hz=DNF(%.1fs) | 15.5Hz_0ms=DNF(%.1fs) | DNF_Lock=PASS",
			t12,
			t14,
			t45,
			tBot
		)
	end,
})

-- Test 13: White-Box Audit Remediation (All 7 Casual Passives, Ev01 Overdrive >= 0.70, ACTION_CENTER Anti-Macro Exemption)
table.insert(tests, {
	name = "Test_13_All_7_Passives_Ev01OD_CenterExempt",
	fn = function()
		local baseRenda = buildEv00RendaConfig()
		local baseSprint = buildEv00SprintConfig(true)
		local baseCombo: RhythmCombo.RhythmComboConfig = {
			maxDragReliefPct = ActiveProfile.controlsAndFeel.rhythmComboDragReliefMaxPct,
		}

		local origQuadDrag = baseRenda.quadDragRatePerSec
		local origOverdrive = baseSprint.overdriveTriggerNorm
		local origMaxRelief = baseCombo.maxDragReliefPct

		-- 1. Verify ALL 7 Casual Passives apply distinct, accurate modifiers & Ranked normalizes 1.00x
		local bVanguard = ArchetypePassives.BuildLaneBundle(
			"archetype_allrounder",
			false,
			baseRenda,
			baseSprint,
			baseCombo
		)
		assert(bVanguard.comboCfg.comboBuildMult == 1.2, "Vanguard must set comboBuildMult=1.2")

		local bZephyr = ArchetypePassives.BuildLaneBundle(
			"archetype_agile_sprinter",
			false,
			baseRenda,
			baseSprint,
			baseCombo
		)
		assert(
			bZephyr.runtime.initialLaunchNorm > baseSprint.launchBurstNorm,
			"Zephyr must boost initial launch burst"
		)
		local zRenda = RendaPhysics.NewState(0.92)
		zRenda.timeSinceLastPressSec = 0.20 -- cadence dropped above 85% speed
		ArchetypePassives.PrepareStepModifiers(
			bZephyr.runtime,
			zRenda,
			0.5,
			1 / 60,
			bZephyr.rendaCfg,
			bZephyr.sprintCfg
		)
		assert(
			bZephyr.rendaCfg.quadDragRatePerSec > origQuadDrag * 1.05,
			"Zephyr must apply +6% high-speed quad drag penalty on cadence drop"
		)

		local bPulse = ArchetypePassives.BuildLaneBundle(
			"archetype_power_hybrid",
			false,
			baseRenda,
			baseSprint,
			baseCombo
		)
		assert(
			bPulse.runtime.initialLaunchNorm < baseSprint.launchBurstNorm,
			"Pulse must apply -3% initial launch penalty"
		)
		ArchetypePassives.OnOverdriveTriggered(bPulse.runtime)
		local pRenda = RendaPhysics.NewState(0.8)
		ArchetypePassives.PrepareStepModifiers(
			bPulse.runtime,
			pRenda,
			0.72,
			1 / 60,
			bPulse.rendaCfg,
			bPulse.sprintCfg
		)
		assert(
			(bPulse.sprintCfg.archetypeSpeedMult or 1.0)
				> bPulse.runtime.baseArchetypeSpeedMult * 1.09,
			"Pulse must apply +10% Overdrive surge speed boost for 2.0s"
		)

		local bAero = ArchetypePassives.BuildLaneBundle(
			"archetype_precision_dash",
			false,
			baseRenda,
			baseSprint,
			baseCombo
		)
		assert(
			bAero.comboCfg.dragReliefEfficiencyMult == 1.15
				and bAero.comboCfg.hardResetOnMistime == true,
			"Aero must set dragReliefEfficiencyMult=1.15 and hardResetOnMistime=true"
		)
		local aeroCombo = RhythmCombo.NewState()
		for _ = 1, 8 do
			RhythmCombo.RecordPulse(aeroCombo, true, true, bAero.comboCfg)
		end
		local aeroRelief = RhythmCombo.GetDragReliefFraction(aeroCombo, bAero.comboCfg)
		local stdCombo = RhythmCombo.NewState()
		for _ = 1, 8 do
			RhythmCombo.RecordPulse(stdCombo, true, true, baseCombo)
		end
		local stdRelief = RhythmCombo.GetDragReliefFraction(stdCombo, baseCombo)
		assert(
			aeroRelief > stdRelief * 1.10,
			"Aero must receive +15% drag relief efficiency at >= 8 stacks"
		)
		RhythmCombo.RecordPulse(aeroCombo, false, true, bAero.comboCfg)
		assert(aeroCombo.stacks == 0, "Aero mistime must hard-reset combo stacks to 0")

		local bColossus = ArchetypePassives.BuildLaneBundle(
			"archetype_heavy_titan",
			false,
			baseRenda,
			baseSprint,
			baseCombo
		)
		assert(
			bColossus.rendaCfg.quadDragRatePerSec < origQuadDrag * 0.87,
			"Colossus must reduce quad drag by 14%"
		)
		local earlyMult = ArchetypePassives.ComputePulseMultiplier(bColossus.runtime, 0.25, 1.0)
		local lateMult = ArchetypePassives.ComputePulseMultiplier(bColossus.runtime, 0.55, 1.0)
		assert(
			earlyMult < 0.93 and math.abs(lateMult - 1.0) < 1e-6,
			"Colossus must apply -8% impulse penalty during 0-40% track only"
		)

		local bFlash = ArchetypePassives.BuildLaneBundle(
			"archetype_ultra_speed",
			false,
			baseRenda,
			baseSprint,
			baseCombo
		)
		assert(
			math.abs(bFlash.sprintCfg.overdriveTriggerNorm - 0.65) < 1e-4
				and bFlash.rendaCfg.quadDragRatePerSec > origQuadDrag * 1.11,
			"Flashpoint must trigger Overdrive at 0.65 and incur +12% quad drag"
		)

		local bIronclad = ArchetypePassives.BuildLaneBundle(
			"archetype_martial_power",
			false,
			baseRenda,
			baseSprint,
			baseCombo
		)
		local iRenda = RendaPhysics.NewState(0.8)
		ArchetypePassives.PrepareStepModifiers(
			bIronclad.runtime,
			iRenda,
			0.50,
			1 / 60,
			bIronclad.rendaCfg,
			bIronclad.sprintCfg
		)
		local midSpeed = bIronclad.sprintCfg.archetypeSpeedMult or 1.0
		ArchetypePassives.PrepareStepModifiers(
			bIronclad.runtime,
			iRenda,
			0.85,
			1 / 60,
			bIronclad.rendaCfg,
			bIronclad.sprintCfg
		)
		local homeSpeed = bIronclad.sprintCfg.archetypeSpeedMult or 1.0
		assert(
			midSpeed < bIronclad.runtime.baseArchetypeSpeedMult * 0.97
				and homeSpeed > bIronclad.runtime.baseArchetypeSpeedMult * 1.06,
			"Ironclad must apply -4% mid-track penalty and +7% homestretch boost"
		)

		-- Verify shared base configs were NEVER mutated and Ranked normalizes all to 1.00x
		assert(
			baseRenda.quadDragRatePerSec == origQuadDrag
				and baseSprint.overdriveTriggerNorm == origOverdrive
				and baseCombo.maxDragReliefPct == origMaxRelief,
			"Shared base configs must NEVER be mutated"
		)
		local bRanked = ArchetypePassives.BuildLaneBundle(
			"archetype_ultra_speed",
			true,
			baseRenda,
			baseSprint,
			baseCombo
		)
		assert(
			bRanked.sprintCfg.archetypeSpeedMult == 1.0
				and bRanked.sprintCfg.lagAssistEnabled == false
				and bRanked.comboCfg.maxDragReliefPct == 0,
			"RANKED_TIMETRIAL must normalize all archetypes to 1.00x with lag-assist & relief OFF"
		)

		-- 2. Verify Ev01 AeroGlider Overdrive triggers >= 0.70 (NOT at 0.45..0.69)
		local ev01Spec: ActiveProfile.EventStageSpec? = nil
		for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
			if ev.id == "ev01_aero_glider" then
				ev01Spec = ev
				break
			end
		end
		assert(ev01Spec ~= nil, "ev01_aero_glider missing")
		local ep = (ev01Spec :: ActiveProfile.EventStageSpec).parameters
		local gCfg: AeroGliderKinematics.AeroGliderConfig = {
			runwayDurationSec = ep.runwayDurationSec :: number,
			canyonMaxMeters = ep.canyonMaxMeters :: number,
			quadDragRatePerSec = ep.quadDragRatePerSec :: number,
			linearDragPerSec = ep.linearDragPerSec :: number,
			impulseAlternating = ep.impulseAlternating :: number,
			impulseSimultaneous = ep.impulseSimultaneous :: number,
			impulseSingle = ep.impulseSingle :: number,
			minAlternatingSeparationMs = ActiveProfile.controlsAndFeel.minAlternatingSeparationMs,
			parabolicCurveK = ep.parabolicCurveK :: number,
			angleMinDeg = ep.angleMinDeg :: number,
			angleMaxDeg = ep.angleMaxDeg :: number,
			optimalAngleDeg = ep.optimalAngleDeg :: number,
			optimalToleranceDeg = ep.optimalToleranceDeg :: number,
			playerHitboxGenerosityPct = ActiveProfile.controlsAndFeel.playerHitboxGenerosityPct,
			angleSweepFreqHz = ep.angleSweepFreqHz :: number,
			baseGlideMeters = ep.baseGlideMeters :: number,
			glideSpanMeters = ep.glideSpanMeters :: number,
			referenceCurvePeak = ep.referenceCurvePeak :: number,
			glideDurationSec = ep.glideDurationSec :: number,
			casualLiftMult = 1.0,
		}
		local gState = AeroGliderKinematics.NewState()
		gState.renda.speedNorm = 0.65
		local evMid = AeroGliderKinematics.Step(gState, 1 / 60, gCfg, 0)
		assert(
			not evMid.triggeredOverdrive and not gState.triggeredOverdrive,
			"Ev01 Overdrive must NOT trigger below 0.70 speedNorm"
		)
		gState.renda.speedNorm = 0.78
		local evHigh = AeroGliderKinematics.Step(gState, 1 / 60, gCfg, 0)
		assert(
			evHigh.triggeredOverdrive and gState.triggeredOverdrive,
			"Ev01 Overdrive MUST trigger at >= 0.70 speedNorm"
		)

		-- 3. Verify ACTION_CENTER (Space) does NOT pollute AntiMacroDetector rate window or entropy
		local det = AntiMacroDetector.new(buildAntiMacroConfig())
		local tNow = 1.0
		-- Send 15 clean L/R pulses with human jitter in 1.0s (right under 16/s cap) + 5 ACTION_CENTER presses
		for i = 1, 15 do
			local jitter = if i % 2 == 0 then 0.006 else -0.005
			tNow += (1.0 / 15.0) + jitter
			local vLr = det:EvaluatePulse(42, tNow, GameTypes.ACTION_LEFT)
			assert(
				not vLr.isFlagged and vLr.effectiveMult == 1.0,
				string.format("Clean 15Hz L/R pulse %d should not be flagged", i)
			)
			if i % 3 == 0 then
				local vCenter = det:EvaluatePulse(42, tNow + 0.002, GameTypes.ACTION_CENTER)
				assert(
					not vCenter.isFlagged and vCenter.effectiveMult == 1.0 and vCenter.rankedValid,
					"ACTION_CENTER must NEVER trigger or pollute AntiMacroDetector!"
				)
			end
		end

		return "7/7 Passives=DISTINCT | Ranked=1.00x | Ev01_OD>=0.70 | ACTION_CENTER_Exempt=PASS"
	end,
})

-- Test 14: QueueManager Walk-In Gates, Party/Room Matchmaking & No Cross-Mode Hijacking
table.insert(tests, {
	name = "Test_14_QueueManager_Gates_And_PartyRoom",
	fn = function()
		local qm = QueueManager.New(8)

		-- Independent mode queues & switching gates never double-queues a player
		local ok1 = QueueManager.JoinQueue(qm, 101, "CASUAL_HEAT")
		local ok2 = QueueManager.JoinQueue(qm, 102, "RANKED_TIMETRIAL")
		assert(ok1 and ok2, "Solo gate joins must succeed")
		assert(
			qm.playerQueuedMode[101] == "CASUAL_HEAT"
				and qm.playerQueuedMode[102] == "RANKED_TIMETRIAL",
			"Independent mode queues must isolate players cleanly"
		)

		-- Switching player 101 to KNOCKOUT_TOURNAMENT must leave CASUAL_HEAT automatically
		local okSwitch = QueueManager.JoinQueue(qm, 101, "KNOCKOUT_TOURNAMENT")
		assert(okSwitch, "Mode switch must succeed")
		local cAfterSwitch = QueueManager.GetQueueCounts(qm)
		assert(
			cAfterSwitch.CASUAL_HEAT == 0
				and cAfterSwitch.KNOCKOUT_TOURNAMENT == 1
				and cAfterSwitch.RANKED_TIMETRIAL == 1,
			"Switching gate must cleanly leave previous mode without hijacking other modes"
		)

		-- Party Room create + join (up to max 8) + reject 9th member
		local createRes = QueueManager.CreateRoom(qm, 201)
		assert(createRes.success and createRes.roomCode ~= nil, "Party creation must succeed")
		local code = createRes.roomCode :: string
		for uid = 202, 208 do
			local jr = QueueManager.JoinRoom(qm, uid, code)
			assert(jr.success, string.format("Member %d should join room %s", uid, code))
		end
		local overflow = QueueManager.JoinRoom(qm, 209, code)
		assert(
			not overflow.success and overflow.reason == "ROOM_FULL",
			"9th member must be rejected"
		)

		-- Non-leader cannot queue party; leader queues entire party into CASUAL_HEAT together
		local nonLeaderOk, nonLeaderReason = QueueManager.JoinQueue(qm, 202, "CASUAL_HEAT")
		assert(
			not nonLeaderOk and nonLeaderReason == "ONLY_PARTY_LEADER_CAN_QUEUE",
			"Non-leader must not hijack party queue"
		)
		local partyQueueOk = QueueManager.JoinQueue(qm, 201, "CASUAL_HEAT")
		assert(partyQueueOk, "Party leader must enqueue all 8 members together")
		assert(
			QueueManager.GetQueueCounts(qm).CASUAL_HEAT == 8,
			"All 8 party members must be queued in CASUAL_HEAT"
		)

		-- Dequeue CASUAL_HEAT batch: leaves RANKED_TIMETRIAL (102) and KNOCKOUT_TOURNAMENT (101) untouched!
		local batch = QueueManager.DequeueMatchBatch(qm, "CASUAL_HEAT", 8)
		assert(#batch == 8, "CASUAL_HEAT dequeue must return all 8 party members")
		assert(
			QueueManager.HasPartyBonusInHeat(qm, 201, batch),
			"Party members racing together must qualify for +15% party coin bonus"
		)
		assert(
			qm.playerQueuedMode[102] == "RANKED_TIMETRIAL"
				and qm.playerQueuedMode[101] == "KNOCKOUT_TOURNAMENT",
			"Dequeuing CASUAL_HEAT must NOT hijack other mode queues"
		)

		-- LeaveRoom promotes next leader cleanly
		QueueManager.LeaveRoom(qm, 201)
		assert(qm.rooms[code].leaderUserId == 202, "Leader leave must promote next member")
		QueueManager.RemovePlayer(qm, 102)
		assert(qm.playerQueuedMode[102] == nil, "RemovePlayer must clear queue state")

		return string.format(
			"Room=%s(8/8,9th=ROOM_FULL) | Batch=%d | PartyBonus=true | CrossModeIsolated=PASS",
			code,
			#batch
		)
	end,
})

-- Test 15: Paid Robux Cap Bypass, AFK/Ranked Podium Block & Ironclad +10% Glider Timing Generosity
table.insert(tests, {
	name = "Test_15_MonetizationBypass_Podium_Ironclad",
	fn = function()
		local maxPerMin: { [string]: number } = {}
		local maxSoftCap: { [string]: number } = {}
		for _, cur in ipairs(ActiveProfile.economy.currencies) do
			maxPerMin[cur.id] = cur.maxGainPerMinuteSanityCap
			maxSoftCap[cur.id] = cur.maxSoftCap
		end
		local sanity = SanityValidator.new(ActiveProfile.security.remoteRateLimitsPerSec, {
			rewardWhitelists = ActiveProfile.economy.rewardWhitelists,
			maxGainPerMinuteByCurrency = maxPerMin,
			maxSoftCapByCurrency = maxSoftCap,
		})

		-- 1. Paid DevProduct dp_coins_mega (5,000 Apex Coins) MUST succeed even right after earning +100 match coins!
		local prof = ProfileMigration.CreateTemplate()
		prof.coins = 100
		local history: { SanityValidator.CurrencyGrantRecord } = {
			{ timestampSec = 10.0, amount = 100 },
		}
		local receiptRes = ShopLedger.ProcessReceiptPure(
			prof,
			"rcpt_mega_after_race",
			"dp_coins_mega",
			sanity,
			history,
			12.0
		)
		assert(
			receiptRes.decision == "PurchaseGranted"
				and receiptRes.coinsGranted == 5000
				and prof.coins == 5100,
			string.format(
				"dp_coins_mega must bypass 60s gameplay cap (got %s, reason=%s, coins=%d)",
				receiptRes.decision,
				receiptRes.reason,
				prof.coins
			)
		)

		-- Still enforce soft cap (10,000,000) for dev_product_purchase!
		local softCapProf = ProfileMigration.CreateTemplate()
		softCapProf.coins = 9998000
		local softCheck = ShopLedger.ProcessReceiptPure(
			softCapProf,
			"rcpt_over_softcap",
			"dp_coins_mega",
			sanity,
			{},
			20.0
		)
		assert(
			softCheck.decision == "NotProcessedYet" and softCheck.reason == "EXCEEDS_SOFT_CAP",
			"Paid DevProduct must still respect 10,000,000 maxSoftCap"
		)

		-- Gameplay grant exceeding 5,000/min must STILL be blocked!
		local gameplayBlocked =
			sanity:ValidateCurrencyGrant("match_completion", 4950, history, 15.0, "soft_coin", 100)
		assert(
			not gameplayBlocked.allowed
				and gameplayBlocked.reason == "EXCEEDS_PER_MINUTE_SANITY_CAP",
			"Non-purchase gameplay grant must still enforce 5,000/min cap"
		)

		-- 2. Verify Fix #3: Ranked Time Trial / Solo / Disqualified NEVER receive podium bonus coins
		assert(
			not VerdictEngine.IsPodiumBonusEligible("RANKED_TIMETRIAL", "QUALIFIED", 1),
			"Solo RANKED_TIMETRIAL must NOT receive podium bonus"
		)
		assert(
			not VerdictEngine.IsPodiumBonusEligible("RANKED_TIMETRIAL", "NEW_WORLD_RECORD", 8),
			"RANKED_TIMETRIAL must NOT receive podium bonus"
		)
		assert(
			not VerdictEngine.IsPodiumBonusEligible("CASUAL_HEAT", "DISQUALIFIED", 8),
			"DISQUALIFIED runner must NOT receive podium bonus"
		)
		assert(
			not VerdictEngine.IsPodiumBonusEligible("CASUAL_HEAT", "QUALIFIED", 1),
			"1-lane heat must NOT receive podium bonus"
		)
		assert(
			VerdictEngine.IsPodiumBonusEligible("CASUAL_HEAT", "QUALIFIED", 8),
			"Qualified runner in 8-lane CASUAL_HEAT MUST receive podium bonus"
		)

		-- 3. Verify Fix #10: Ironclad +10% glider timing-window generosity in Casual ONLY (1.00x in Ranked)
		local ev01: ActiveProfile.EventStageSpec? = nil
		for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
			if ev.id == "ev01_aero_glider" then
				ev01 = ev
				break
			end
		end
		assert(ev01 ~= nil, "ev01_aero_glider missing")
		local p = (ev01 :: ActiveProfile.EventStageSpec).parameters
		local baseGlider: AeroGliderKinematics.AeroGliderConfig = {
			runwayDurationSec = p.runwayDurationSec :: number,
			canyonMaxMeters = p.canyonMaxMeters :: number,
			quadDragRatePerSec = p.quadDragRatePerSec :: number,
			linearDragPerSec = p.linearDragPerSec :: number,
			impulseAlternating = p.impulseAlternating :: number,
			impulseSimultaneous = p.impulseSimultaneous :: number,
			impulseSingle = p.impulseSingle :: number,
			minAlternatingSeparationMs = ActiveProfile.controlsAndFeel.minAlternatingSeparationMs,
			parabolicCurveK = p.parabolicCurveK :: number,
			angleMinDeg = p.angleMinDeg :: number,
			angleMaxDeg = p.angleMaxDeg :: number,
			optimalAngleDeg = p.optimalAngleDeg :: number,
			optimalToleranceDeg = p.optimalToleranceDeg :: number,
			playerHitboxGenerosityPct = ActiveProfile.controlsAndFeel.playerHitboxGenerosityPct,
			angleSweepFreqHz = p.angleSweepFreqHz :: number,
			baseGlideMeters = p.baseGlideMeters :: number,
			glideSpanMeters = p.glideSpanMeters :: number,
			referenceCurvePeak = p.referenceCurvePeak :: number,
			glideDurationSec = p.glideDurationSec :: number,
			casualLiftMult = 1.0,
		}
		local ironCasual = AeroGliderKinematics.ApplyArchetypeModifiers(
			baseGlider,
			"archetype_martial_power",
			false,
			8
		)
		local ironRanked = AeroGliderKinematics.ApplyArchetypeModifiers(
			baseGlider,
			"archetype_martial_power",
			true,
			8
		)
		assert(
			math.abs(ironCasual.optimalToleranceDeg - baseGlider.optimalToleranceDeg * 1.10) < 1e-4,
			"Ironclad Casual optimalToleranceDeg must be +10%"
		)
		assert(
			math.abs(ironRanked.optimalToleranceDeg - baseGlider.optimalToleranceDeg) < 1e-4,
			"Ironclad Ranked optimalToleranceDeg must be normalized 1.00x"
		)

		return string.format(
			"Mega5000=GRANTED(bal=%d) | SoftCapGuard=PASS | AFKPodium=BLOCKED | IroncladTol=%.2f->%.2fdeg(Ranked=%.2f)",
			prof.coins,
			baseGlider.optimalToleranceDeg,
			ironCasual.optimalToleranceDeg,
			ironRanked.optimalToleranceDeg
		)
	end,
})

-- Test 16: Phase 3E Closure Guards (Start-Now Authority, Room Code Normalization, Ranked-Only WR & Multi-WR Comparator)
table.insert(tests, {
	name = "Test_16_Phase3E_Closure_Guards",
	fn = function()
		-- 1. QueueManager.CanTriggerInstantStart & JoinRoom whitespace/lowercase normalization
		local qm = QueueManager.New(8)

		local unqOk, unqReason = QueueManager.CanTriggerInstantStart(qm, 501, nil)
		assert(not unqOk and unqReason == "NOT_QUEUED", "Unqueued user must fail instant start")

		-- Solo queued user -> true, "OK_SOLO"
		QueueManager.JoinQueue(qm, 501, "CASUAL_HEAT")
		local soloOk, soloReason, soloMode =
			QueueManager.CanTriggerInstantStart(qm, 501, "CASUAL_HEAT")
		assert(
			soloOk and soloReason == "OK_SOLO" and soloMode == "CASUAL_HEAT",
			string.format(
				"Solo user must be allowed OK_SOLO (got %s, %s)",
				tostring(soloOk),
				soloReason
			)
		)

		-- Cross-mode countdown hijacking block: Solo player in RANKED_TIMETRIAL while activeCountdownModeId == "CASUAL_HEAT"
		QueueManager.JoinQueue(qm, 502, "RANKED_TIMETRIAL")
		local crossOk, crossReason = QueueManager.CanTriggerInstantStart(qm, 502, "CASUAL_HEAT")
		assert(
			not crossOk and crossReason == "OTHER_MODE_COUNTDOWN_ACTIVE",
			string.format("Cross-mode instant start must be blocked (got %s)", crossReason)
		)

		-- 2 unrelated solo players in same queue -> false, "REQUIRES_SOLO_OR_SOLE_PARTY_LEADER"
		QueueManager.JoinQueue(qm, 503, "CASUAL_HEAT")
		local twoSoloOk, twoSoloReason = QueueManager.CanTriggerInstantStart(qm, 501, "CASUAL_HEAT")
		assert(
			not twoSoloOk and twoSoloReason == "REQUIRES_SOLO_OR_SOLE_PARTY_LEADER",
			string.format("2 unrelated solos must not hijack countdown (got %s)", twoSoloReason)
		)

		-- Party Room create + JoinRoom(" apx-101 ") whitespace & lowercase normalization
		local qmParty = QueueManager.New(8)
		local created = QueueManager.CreateRoom(qmParty, 601)
		assert(created.success and created.roomCode == "APX-101", "First room code must be APX-101")
		local joinedNorm = QueueManager.JoinRoom(qmParty, 602, " apx-101 ")
		assert(
			joinedNorm.success and joinedNorm.roomCode == "APX-101",
			string.format(
				"Lowercase + padded ' apx-101 ' must join APX-101 (got %s)",
				joinedNorm.reason
			)
		)

		-- Party leader when entire queue belongs to their party -> true, "OK_PARTY_LEADER"
		QueueManager.JoinQueue(qmParty, 601, "CASUAL_HEAT")
		local leaderOk, leaderReason, leaderMode =
			QueueManager.CanTriggerInstantStart(qmParty, 601, "CASUAL_HEAT")
		assert(
			leaderOk and leaderReason == "OK_PARTY_LEADER" and leaderMode == "CASUAL_HEAT",
			string.format("Party leader must get OK_PARTY_LEADER (got %s)", leaderReason)
		)

		-- Non-leader party member -> false, "REQUIRES_SOLO_OR_SOLE_PARTY_LEADER"
		local memberOk, memberReason =
			QueueManager.CanTriggerInstantStart(qmParty, 602, "CASUAL_HEAT")
		assert(
			not memberOk and memberReason == "REQUIRES_SOLO_OR_SOLE_PARTY_LEADER",
			string.format("Non-leader party member must be rejected (got %s)", memberReason)
		)

		-- 2. VerdictEngine.CanClaimOfficialWorldRecord + Evaluate (Ranked-Only Official WR)
		local rule: VerdictEngine.EventVerdictRule = {
			scoreDirection = ev00.scoreDirection :: GameTypes.ScoreDirection,
			defaultWorldRecord = ev00.defaultWorldRecord,
			qualifyingByDifficulty = ev00.qualifyingByDifficulty,
			qualifyingMediumByLevel = ev00.qualifyingMediumByLevel,
		}

		local canRankedClean = VerdictEngine.CanClaimOfficialWorldRecord("RANKED_TIMETRIAL", true)
		local evalRankedClean =
			VerdictEngine.Evaluate(8.90, rule, "MEDIUM", 1, 9.20, canRankedClean)
		assert(
			canRankedClean and evalRankedClean.verdict == "NEW_WORLD_RECORD",
			"RANKED_TIMETRIAL + rankedValid=true @ 8.90s must be NEW_WORLD_RECORD"
		)

		local canRankedFlagged =
			VerdictEngine.CanClaimOfficialWorldRecord("RANKED_TIMETRIAL", false)
		local evalRankedFlagged =
			VerdictEngine.Evaluate(8.90, rule, "MEDIUM", 1, 9.20, canRankedFlagged)
		assert(
			not canRankedFlagged and evalRankedFlagged.verdict == "QUALIFIED",
			"RANKED_TIMETRIAL + rankedValid=false @ 8.90s must drop to QUALIFIED"
		)

		local canCasual = VerdictEngine.CanClaimOfficialWorldRecord("CASUAL_HEAT", true)
		local evalCasual = VerdictEngine.Evaluate(8.50, rule, "MEDIUM", 1, 9.20, canCasual)
		assert(
			not canCasual and evalCasual.verdict == "QUALIFIED",
			"CASUAL_HEAT @ 8.50s must be QUALIFIED and NEVER claim official NEW_WORLD_RECORD"
		)

		local canKnockout = VerdictEngine.CanClaimOfficialWorldRecord("KNOCKOUT_TOURNAMENT", true)
		local evalKnockout = VerdictEngine.Evaluate(8.50, rule, "MEDIUM", 1, 9.20, canKnockout)
		assert(
			not canKnockout and evalKnockout.verdict == "QUALIFIED",
			"KNOCKOUT_TOURNAMENT must NEVER claim official NEW_WORLD_RECORD"
		)

		-- 3. VerdictEngine.IsStrictlyBetterScore (multi-WR tie & ordering guard)
		assert(
			VerdictEngine.IsStrictlyBetterScore(8.85, 8.95, "lower_is_better")
				and not VerdictEngine.IsStrictlyBetterScore(8.95, 8.95, "lower_is_better")
				and not VerdictEngine.IsStrictlyBetterScore(9.05, 8.95, "lower_is_better"),
			"IsStrictlyBetterScore lower_is_better failed"
		)
		assert(
			VerdictEngine.IsStrictlyBetterScore(620.0, 610.0, "higher_is_better")
				and not VerdictEngine.IsStrictlyBetterScore(610.0, 610.0, "higher_is_better")
				and not VerdictEngine.IsStrictlyBetterScore(600.0, 610.0, "higher_is_better"),
			"IsStrictlyBetterScore higher_is_better failed"
		)

		return "StartNowGuard(5/5)=PASS | RoomNorm(' apx-101 ')=APX-101 | RankedOnlyWR(4/4)=PASS | StrictBetter=PASS"
	end,
})

-- Test 17: Auto-Queue Party Non-Leader, Multi-Member Party & Already-Queued Guard [P0-2]
table.insert(tests, {
	name = "Test_17_AutoQueue_PartyNonLeader_Guard",
	fn = function()
		local qm = QueueManager.New(8)

		-- 1. Idle solo player -> allowed ("OK")
		local okSolo, rSolo = QueueManager.CanAutoQueuePlayer(qm, 701)
		assert(okSolo and rSolo == "OK", "Idle solo player must be auto-queue eligible")

		-- 2. Already queued player -> blocked ("ALREADY_QUEUED")
		QueueManager.JoinQueue(qm, 701, "CASUAL_HEAT")
		local okQueued, rQueued = QueueManager.CanAutoQueuePlayer(qm, 701)
		assert(
			not okQueued and rQueued == "ALREADY_QUEUED",
			"Already queued player must be blocked from auto-queue"
		)

		-- 3. Solo player who created an empty 1-person party -> allowed ("OK")
		local roomRes = QueueManager.CreateRoom(qm, 702)
		assert(roomRes.success and roomRes.roomCode ~= nil, "Party creation must succeed")
		local okSoloParty, rSoloParty = QueueManager.CanAutoQueuePlayer(qm, 702)
		assert(okSoloParty and rSoloParty == "OK", "1-member party leader may auto-queue")

		-- 4. Second player joins party -> non-leader blocked ("IN_PARTY_NON_LEADER") AND leader blocked ("IN_MULTI_MEMBER_PARTY")
		local joinRes = QueueManager.JoinRoom(qm, 703, roomRes.roomCode :: string)
		assert(joinRes.success, "Member join must succeed")

		local okMember, rMember = QueueManager.CanAutoQueuePlayer(qm, 703)
		assert(
			not okMember and rMember == "IN_PARTY_NON_LEADER",
			string.format("Non-leader party member must be blocked (got %s)", rMember)
		)

		local okLeaderMulti, rLeaderMulti = QueueManager.CanAutoQueuePlayer(qm, 702)
		assert(
			not okLeaderMulti and rLeaderMulti == "IN_MULTI_MEMBER_PARTY",
			string.format(
				"Multi-member party leader must not be auto-hijacked (got %s)",
				rLeaderMulti
			)
		)

		return "Solo=OK | Queued=BLOCK | NonLeader=IN_PARTY_NON_LEADER | MultiParty=IN_MULTI_MEMBER_PARTY"
	end,
})

-- Test 18: Legacy Migration Pre-Reconciled v0, v1, v2 -> CURRENT_SCHEMA_VERSION (`audioMuted`) & Idempotency [P0-3]
table.insert(tests, {
	name = "Test_18_LegacyMigration_PreReconciled_And_V3",
	fn = function()
		local curVer = ProfileMigration.CURRENT_SCHEMA_VERSION
		assert(curVer >= 3, "CURRENT_SCHEMA_VERSION must be >= 3")

		-- 1. Pre-reconciled v0 table (coins=0 & medals=0 injected before Migrate, legacy softCoins=320 / prestigeMedals=4)
		local preReconciledV0: { [string]: any } = {
			SchemaVersion = 0,
			coins = 0,
			medals = 0,
			softCoins = 320,
			prestigeMedals = 4,
			unlockedArchetypes = { "archetype_allrounder", "archetype_agile_sprinter" },
			equippedArchetype = "archetype_agile_sprinter",
		}
		local m0 = ProfileMigration.Migrate(preReconciledV0)
		assert(
			m0.SchemaVersion == curVer
				and m0.coins == 320
				and m0.medals == 4
				and m0.audioMuted == false,
			string.format(
				"Pre-reconciled v0 must preserve softCoins=320/prestigeMedals=4 -> v%d (got coins=%d, medals=%d, v=%d)",
				curVer,
				m0.coins,
				m0.medals,
				m0.SchemaVersion
			)
		)
		local m0Repeat = ProfileMigration.Migrate(preReconciledV0)
		assert(
			m0Repeat.SchemaVersion == curVer and m0Repeat.coins == 320 and m0Repeat.medals == 4,
			"v0 -> current repeated migration must be idempotent"
		)

		-- 2. v1 -> current lossless upgrade
		local v1Data: { [string]: any } = {
			SchemaVersion = 1,
			coins = 500,
			medals = 2,
			vfxQuality = "Low",
		}
		local m1 = ProfileMigration.Migrate(v1Data)
		assert(
			m1.SchemaVersion == curVer
				and m1.coins == 500
				and m1.medals == 2
				and m1.vfxQuality == "Low"
				and m1.audioMuted == false,
			"v1 -> current must preserve fields and default audioMuted=false"
		)

		-- 3. v2 -> current preserving explicit audioMuted = true
		local v2Data: { [string]: any } = {
			SchemaVersion = 2,
			coins = 999,
			medals = 7,
			racesCompleted = 12,
			audioMuted = true,
		}
		local m2 = ProfileMigration.Migrate(v2Data)
		assert(
			m2.SchemaVersion == curVer
				and m2.coins == 999
				and m2.racesCompleted == 12
				and m2.audioMuted == true,
			"v2 -> current must preserve audioMuted=true and existing fields"
		)
		local m2Repeat = ProfileMigration.Migrate(v2Data)
		assert(
			m2Repeat.SchemaVersion == curVer
				and m2Repeat.audioMuted == true
				and m2Repeat.coins == 999,
			"v2 -> current repeated migration must be idempotent"
		)

		return string.format(
			"PreReconciledV0(softCoins=320)->v%d PASS | v1->v%d PASS | v2(muted=true)->v%d PASS",
			curVer,
			curVer,
			curVer
		)
	end,
})

-- Test 19: Tournament Disconnect Resilience (Active Finalist + Eliminated Spectator + Cheer Cleanup) [P1-3]
table.insert(tests, {
	name = "Test_19_TournamentDisconnect_Resilience",
	fn = function()
		local contestants: { TournamentBracket.Contestant } = {
			{
				id = "u:101",
				userId = 101,
				displayName = "Alice",
				archetypeId = "archetype_allrounder",
				isBot = false,
				botSkillTier = nil,
			},
			{
				id = "u:102",
				userId = 102,
				displayName = "Bob",
				archetypeId = "archetype_allrounder",
				isBot = false,
				botSkillTier = nil,
			},
			{
				id = "b:1",
				userId = nil,
				displayName = "Bot1",
				archetypeId = "archetype_allrounder",
				isBot = true,
				botSkillTier = "pro",
			},
			{
				id = "b:2",
				userId = nil,
				displayName = "Bot2",
				archetypeId = "archetype_allrounder",
				isBot = true,
				botSkillTier = "pro",
			},
		}
		local state = TournamentBracket.New(contestants, { 4, 2 })
		-- Resolve Round 1: u:101 and b:1 advance; u:102 and b:2 eliminated
		TournamentBracket.ResolveRound(state, {
			{ contestantId = "u:101", laneIndex = 1, scoreValue = 10.1 },
			{ contestantId = "b:1", laneIndex = 3, scoreValue = 10.4 },
			{ contestantId = "u:102", laneIndex = 2, scoreValue = 11.2 },
			{ contestantId = "b:2", laneIndex = 4, scoreValue = 11.9 },
		}, 100, "lower_is_better")

		-- Eliminated human u:102 places a cheer pick on u:101
		assert(
			TournamentBracket.SetCheerPick(state, 102, "u:101"),
			"Eliminated spectator cheer must succeed"
		)

		-- Disconnect eliminated spectator u:102 -> cheer pick & eliminated entry cleaned; 1 active human remains
		local d1 = TournamentBracket.HandlePlayerDisconnect(state, 102)
		assert(
			not d1.wasActive
				and d1.remainingActiveHumans == 1
				and d1.remainingTotalHumans == 1
				and state.cheerPicks[102] == nil
				and state.eliminatedUserIds[102] == nil,
			"Spectator disconnect must clear cheer pick and report 1 remaining human"
		)

		-- Disconnect active finalist u:101 -> removed from activeContestants; 0 humans remain -> triggers Reset()
		local d2 = TournamentBracket.HandlePlayerDisconnect(state, 101)
		assert(
			d2.wasActive
				and d2.remainingActiveHumans == 0
				and d2.remainingTotalHumans == 0
				and #state.activeContestants == 1
				and state.activeContestants[1].id == "b:1",
			"Finalist disconnect must remove human cleanly and report 0 remainingTotalHumans"
		)

		return "SpectatorDisconnect(cheerCleared,rem=1) PASS | FinalistDisconnect(rem=0) PASS"
	end,
})

-- Test 20: Symmetric Multi-Lane WR Adjudication (Lane-Order Independence) [P1-4]
table.insert(tests, {
	name = "Test_20_Symmetric_MultiLane_WR_Adjudication",
	fn = function()
		local rule: VerdictEngine.EventVerdictRule = {
			scoreDirection = ev00.scoreDirection :: GameTypes.ScoreDirection,
			defaultWorldRecord = ev00.defaultWorldRecord,
			qualifyingByDifficulty = ev00.qualifyingByDifficulty,
			qualifyingMediumByLevel = ev00.qualifyingMediumByLevel,
		}
		local baselineWr = 9.20

		-- Order A: Lane 1 = 8.90s, Lane 2 = 9.10s
		local verdictsA, nextWrA = VerdictEngine.EvaluateSymmetricBatch({
			{ laneIndex = 1, userId = 1001, scoreValue = 8.90, rankedValid = true },
			{ laneIndex = 2, userId = 1002, scoreValue = 9.10, rankedValid = true },
		}, rule, "MEDIUM", 1, baselineWr, "RANKED_TIMETRIAL")

		-- Order B (reversed lanes): Lane 1 = 9.10s, Lane 2 = 8.90s
		local verdictsB, nextWrB = VerdictEngine.EvaluateSymmetricBatch({
			{ laneIndex = 1, userId = 1002, scoreValue = 9.10, rankedValid = true },
			{ laneIndex = 2, userId = 1001, scoreValue = 8.90, rankedValid = true },
		}, rule, "MEDIUM", 1, baselineWr, "RANKED_TIMETRIAL")

		assert(
			#verdictsA == 2
				and verdictsA[1].verdict == "NEW_WORLD_RECORD"
				and verdictsA[2].verdict == "NEW_WORLD_RECORD"
				and verdictsA[1].scoreValue == 8.90
				and verdictsA[2].scoreValue == 9.10
				and nextWrA == 8.90,
			"Order A must grant both racers NEW_WORLD_RECORD against 9.20s baseline and update WR=8.90"
		)
		assert(
			#verdictsB == 2
				and verdictsB[1].verdict == "NEW_WORLD_RECORD"
				and verdictsB[2].verdict == "NEW_WORLD_RECORD"
				and verdictsB[1].scoreValue == 8.90
				and verdictsB[2].scoreValue == 9.10
				and nextWrB == 8.90,
			"Order B must produce identical lane-order-independent verdicts and update WR=8.90"
		)

		return "OrderA(8.90,9.10)->both WR,next=8.90 | OrderB(9.10,8.90)->identical symmetric PASS"
	end,
})

-- Test 21: Monetization PASSES & HYPE Policy Filter [P1-1]
table.insert(tests, {
	name = "Test_21_Monetization_PolicyFilter_PassesTab",
	fn = function()
		local conservative = PolicyRules.ConservativeFallback()
		local passes =
			PolicyRules.FilterOffers(ActiveProfile.monetizationCatalog.gamePasses, conservative)
		local products =
			PolicyRules.FilterOffers(ActiveProfile.monetizationCatalog.devProducts, conservative)

		assert(
			#passes == #ActiveProfile.monetizationCatalog.gamePasses and #passes >= 3,
			"All direct GamePasses must pass conservative PolicyRules filter"
		)
		assert(
			#products == #ActiveProfile.monetizationCatalog.devProducts and #products >= 3,
			"All direct DevProducts must pass conservative PolicyRules filter"
		)

		-- Inject a paid RNG item and prove it is stripped under conservative policy
		local mixed: { { id: string, displayName: string, isPaidRandomItem: boolean } } = {}
		for _, gp in ipairs(ActiveProfile.monetizationCatalog.gamePasses) do
			table.insert(mixed, {
				id = gp.id,
				displayName = gp.displayName,
				isPaidRandomItem = gp.isPaidRandomItem,
			})
		end
		table.insert(mixed, {
			id = "injected_rng_box",
			displayName = "Injected Loot Box",
			isPaidRandomItem = true,
		})
		local filteredMixed = PolicyRules.FilterOffers(mixed, conservative)
		assert(
			#filteredMixed == #ActiveProfile.monetizationCatalog.gamePasses,
			"Injected isPaidRandomItem=true catalog item MUST be stripped"
		)
		for _, item in ipairs(filteredMixed) do
			assert(
				item.id ~= "injected_rng_box",
				"Paid RNG item leaked past PolicyRules.FilterOffers"
			)
		end

		return string.format(
			"Passes=%d/%d | DevProducts=%d/%d | InjectedPaidRNG=STRIPPED",
			#passes,
			#ActiveProfile.monetizationCatalog.gamePasses,
			#products,
			#ActiveProfile.monetizationCatalog.devProducts
		)
	end,
})

-- Test 22: Rising-Edge Overdrive Trigger & RETRY_HEAT Early-Acceptance Readiness Logic [P0-4 & P1-5]
table.insert(tests, {
	name = "Test_22_RisingEdge_And_RetryReadiness_Logic",
	fn = function()
		-- 1. Pure rising-edge overdrive trigger behavior (Ev02 multi-Power-Smash)
		local wasInOverdrive = false
		local triggerCount = 0
		local function stepRisingEdge(inOverdrive: boolean)
			if not inOverdrive then
				wasInOverdrive = false
			elseif not wasInOverdrive then
				wasInOverdrive = true
				triggerCount += 1
			end
		end

		stepRisingEdge(false)
		assert(triggerCount == 0, "Idle state must not trigger")
		stepRisingEdge(true) -- 1st charge
		assert(triggerCount == 1, "1st charge must trigger once")
		stepRisingEdge(true) -- Held while charged
		stepRisingEdge(true)
		assert(triggerCount == 1, "Held charge must suppress duplicate triggers")
		stepRisingEdge(false) -- Consumed Power Smash
		assert(wasInOverdrive == false and triggerCount == 1, "Reset on falling edge")
		stepRisingEdge(true) -- 2nd charge
		assert(triggerCount == 2, "2nd charge after reset MUST re-fire")

		-- 2. RETRY_HEAT early-acceptance (t < 2.0s recorded, transitions only at t >= 2.0s when all ready)
		local participants = { 901, 902 }
		local pending: { [number]: { modeId: string, eventId: string } } = {}
		-- Both players click early at t = 0.4s -> accepted into pending, NOT transitioned yet (< 2.0s)
		pending[901] = { modeId = "CASUAL_HEAT", eventId = "slice_01_turbo_sprint" }
		assert(
			not QueueManager.IsRetryTransitionReady(0.4, 2.0, participants, pending),
			"Partial click at 0.4s must not transition"
		)
		pending[902] = { modeId = "CASUAL_HEAT", eventId = "slice_01_turbo_sprint" }
		assert(
			not QueueManager.IsRetryTransitionReady(0.4, 2.0, participants, pending),
			"All clicked at 0.4s must hold until 2.0s minimum verdict readability window"
		)
		assert(
			not QueueManager.IsRetryTransitionReady(1.99, 2.0, participants, pending),
			"At 1.99s must still hold"
		)
		-- Once Heartbeat crosses 2.0s with both early clicks already queued -> immediately ready!
		assert(
			QueueManager.IsRetryTransitionReady(2.0, 2.0, participants, pending),
			"At >= 2.0s with all early clicks queued, transition MUST trigger"
		)
		-- If one player hasn't clicked even after 2.5s -> must NOT prematurely transition
		pending[902] = nil
		assert(
			not QueueManager.IsRetryTransitionReady(2.5, 2.0, participants, pending),
			"Missing participant click must hold until full resultScreenSec"
		)

		return "RisingEdge(1st=1,held=1,reset+2nd=2) PASS | RetryReadiness(0.4s=HOLD,2.0s=GO) PASS"
	end,
})

-- Test 23: Virtual-Canvas ResponsiveUIScaler Math (Zero Double-Shrink Invariant) [TASK-041B FIX-1]
table.insert(tests, {
	name = "Test_23_ResponsiveUIScaler_VirtualCanvas_Math",
	fn = function()
		local cases: { { label: string, vpY: number, refH: number?, minS: number?, maxS: number?, expS: number } } =
			{
				{ label = "1080p", vpY = 1080, refH = nil, minS = nil, maxS = nil, expS = 1.0 },
				{ label = "720p", vpY = 720, refH = nil, minS = nil, maxS = nil, expS = 1.0 },
				{ label = "640x360", vpY = 360, refH = nil, minS = nil, maxS = nil, expS = 0.55 },
				{ label = "240p", vpY = 240, refH = nil, minS = nil, maxS = nil, expS = 0.55 },
				{
					label = "540p_custom",
					vpY = 540,
					refH = 1080,
					minS = 0.5,
					maxS = 1.25,
					expS = 0.5,
				},
			}

		for _, c in ipairs(cases) do
			local s, invS =
				ResponsiveScaleMath.ComputeCanvasScaleFactor(c.vpY, c.refH, c.minS, c.maxS)
			assert(
				math.abs(s - c.expS) < 1e-6,
				string.format("%s scale mismatch: got %.6f, expected %.6f", c.label, s, c.expS)
			)
			local product = s * invS
			assert(
				math.abs(product - 1.0) < 1e-6,
				string.format("%s s*invS must equal 1.0 (got %.9f)", c.label, product)
			)
		end

		local s360, inv360 = ResponsiveScaleMath.ComputeCanvasScaleFactor(360)
		return string.format(
			"1080p=1.0 | 720p=1.0 | 360p=(%.2f, inv=%.4f, prod=%.6f) | 240p=clamp(0.55) PASS",
			s360,
			inv360,
			s360 * inv360
		)
	end,
})

-- Test 24: DP Showcase AssetRegistry 9/9 Coverage, Non-Overlap Layout & Auto-Queue Pause [TASK-041B DP-1/DP-2]
table.insert(tests, {
	name = "Test_24_DpShowcase_AssetRegistry_Coverage",
	fn = function()
		local expectedCount = 0
		for key, spec in pairs(AssetRegistry.Models) do
			expectedCount += 1
			assert(
				spec.sizeStuds.x > 0 and spec.sizeStuds.y > 0 and spec.sizeStuds.z > 0,
				"Invalid non-positive sizeStuds for " .. key
			)
			assert(#spec.colorRgb == 3, "Invalid colorRgb tuple length for " .. key)
			for _, ch in ipairs(spec.colorRgb) do
				assert(ch >= 0 and ch <= 255, "Out-of-range color channel for " .. key)
			end
		end
		assert(
			expectedCount == 9,
			string.format("Expected 9 AssetRegistry.Models, got %d", expectedCount)
		)

		local layout = DpShowcaseLayout.ComputeLayout(AssetRegistry.Models)
		assert(
			#layout.pedestals == expectedCount,
			string.format("Expected %d pedestals, got %d", expectedCount, #layout.pedestals)
		)

		-- Pairwise XZ overlap check across all 9 pedestals (must be 0 overlaps!)
		for i = 1, #layout.pedestals do
			for j = i + 1, #layout.pedestals do
				local a = layout.pedestals[i]
				local b = layout.pedestals[j]
				assert(
					not DpShowcaseLayout.PedestalsOverlapXZ(a, b),
					string.format("Pedestal overlap between %s and %s!", a.logicalKey, b.logicalKey)
				)
			end
		end

		-- Deck must be strictly clear of HeliosLobbyHub (X=-70..+70)
		assert(
			layout.deck.minX >= 96.0,
			string.format(
				"DP_Showcase deck minX=%.1f too close to HeliosLobbyHub (+70)",
				layout.deck.minX
			)
		)

		-- Verify QueueManager auto-queue pause guard leaves non-paused behavior intact
		local qm = QueueManager.New(8)
		local pausedOk, pausedReason = QueueManager.CanAutoQueuePlayer(qm, 801, true)
		assert(
			not pausedOk and pausedReason == "AUTO_QUEUE_PAUSED",
			"Auto-queue pause must block auto-queue with AUTO_QUEUE_PAUSED"
		)
		local resumedOk, resumedReason = QueueManager.CanAutoQueuePlayer(qm, 801, false)
		assert(resumedOk and resumedReason == "OK", "Unpaused solo player must remain eligible")

		return string.format(
			"Models=%d/%d | PedestalOverlaps=0 | DeckMinX=%.1f(>70) | AutoQueuePause=PASS",
			#layout.pedestals,
			expectedCount,
			layout.deck.minX
		)
	end,
})

-- Test 25: ProfileMigration SchemaVersion 4 (`avatarDisplayMode` & `equippedCompanionId`) [TASK-043]
table.insert(tests, {
	name = "Test_25_ProfileMigration_V4_AvatarAndCompanion",
	fn = function()
		assert(ProfileMigration.CURRENT_SCHEMA_VERSION == 4, "CURRENT_SCHEMA_VERSION must be 4")
		local tmpl = ProfileMigration.CreateTemplate()
		assert(
			tmpl.SchemaVersion == 4
				and tmpl.avatarDisplayMode == "NATIVE_AVATAR"
				and tmpl.equippedCompanionId == nil,
			"CreateTemplate must default to SchemaVersion=4, NATIVE_AVATAR, nil companion"
		)

		-- Lossless idempotent migration from v0, v1, v2, v3 -> v4
		for _, ver in ipairs({ 0, 1, 2, 3 }) do
			local raw: { [string]: any } = {
				SchemaVersion = ver,
				coins = 150 + ver * 10,
				medals = ver,
				audioMuted = (ver == 3),
			}
			local m = ProfileMigration.Migrate(raw)
			assert(
				m.SchemaVersion == 4
					and m.avatarDisplayMode == "NATIVE_AVATAR"
					and m.equippedCompanionId == nil
					and m.coins == (150 + ver * 10),
				string.format("v%d -> v4 migration failed defaults or coins", ver)
			)
			local m2 = ProfileMigration.Migrate(raw)
			assert(
				m2.SchemaVersion == 4
					and m2.avatarDisplayMode == "NATIVE_AVATAR"
					and m2.equippedCompanionId == nil,
				string.format("v%d -> v4 repeated migration must be idempotent", ver)
			)
		end

		-- Preserve valid CHARACTER_SKIN & companion ID
		local customRaw: { [string]: any } = {
			SchemaVersion = 4,
			coins = 777,
			avatarDisplayMode = "CHARACTER_SKIN",
			equippedCompanionId = "mini_vanguard_drone",
		}
		local mc = ProfileMigration.Migrate(customRaw)
		assert(
			mc.avatarDisplayMode == "CHARACTER_SKIN"
				and mc.equippedCompanionId == "mini_vanguard_drone",
			"Must preserve valid CHARACTER_SKIN and equippedCompanionId"
		)

		-- Reject invalid avatarDisplayMode strings & empty companion IDs safely back to NATIVE_AVATAR / nil
		local badRaw: { [string]: any } = {
			SchemaVersion = 3,
			avatarDisplayMode = "HACKED_MESH_MODE",
			equippedCompanionId = "",
		}
		local mb = ProfileMigration.Migrate(badRaw)
		assert(
			mb.SchemaVersion == 4
				and mb.avatarDisplayMode == "NATIVE_AVATAR"
				and mb.equippedCompanionId == nil,
			"Invalid avatarDisplayMode must reset to NATIVE_AVATAR and empty companion to nil"
		)

		return "v0/v1/v2/v3->v4 Idempotent=PASS | CHARACTER_SKIN+Companion=PRESERVED | InvalidMode=SANITIZED"
	end,
})

-- Test 26: Blueprint & SSOT Registry Consistency (06_ASSET_HANDOFF, 07_CONCEPT_REGISTRY, 09/10 Docs) [TASK-043]
table.insert(tests, {
	name = "Test_26_Blueprint_SSOT_Consistency",
	fn = function()
		local handoffPath = "docs/10_project_blueprints/06_ASSET_HANDOFF.json"
		local conceptPath = "docs/10_project_blueprints/07_CONCEPT_ART_AND_PROMPT_REGISTRY.json"
		local uiMatrixPath = "docs/10_project_blueprints/09_UI_UX_STATE_MATRIX.md"
		local roadmapPath =
			"docs/10_project_blueprints/10_AVATAR_COMPANION_AND_TRAINING_HUB_ROADMAP.md"

		assert(fs.isFile(handoffPath), "Missing " .. handoffPath)
		assert(fs.isFile(conceptPath), "Missing " .. conceptPath)
		assert(fs.isFile(uiMatrixPath), "Missing " .. uiMatrixPath)
		assert(fs.isFile(roadmapPath), "Missing " .. roadmapPath)

		local uiMatrixTxt = fs.readFile(uiMatrixPath)
		local roadmapTxt = fs.readFile(roadmapPath)
		assert(#uiMatrixTxt > 200, "09_UI_UX_STATE_MATRIX.md must be non-empty")
		assert(
			#roadmapTxt > 200,
			"10_AVATAR_COMPANION_AND_TRAINING_HUB_ROADMAP.md must be non-empty"
		)

		local handoff = serde.decode("json", fs.readFile(handoffPath))
		local concept = serde.decode("json", fs.readFile(conceptPath))

		local handoffSet: { [string]: boolean } = {}
		for _, m in ipairs(handoff.models) do
			if type(m.logicalKey) == "string" then
				handoffSet[m.logicalKey] = true
			end
		end

		local conceptSet: { [string]: boolean } = {}
		for _, a in ipairs(concept.assets) do
			if type(a.assetKey) == "string" then
				conceptSet[a.assetKey] = true
			end
		end

		local checked = 0
		for modelKey in pairs(AssetRegistry.Models) do
			checked += 1
			assert(
				handoffSet[modelKey] == true,
				"AssetRegistry model missing from 06_ASSET_HANDOFF.json: " .. modelKey
			)
			assert(
				conceptSet[modelKey] == true,
				"AssetRegistry model missing from 07_CONCEPT_ART_AND_PROMPT_REGISTRY.json: "
					.. modelKey
			)
		end
		assert(checked == 9, string.format("Expected 9 AssetRegistry.Models, checked %d", checked))

		return string.format(
			"9/9 Models in Handoff & ConceptRegistry | ConceptAssets=%d | Docs(09,10)=NON_EMPTY PASS",
			#concept.assets
		)
	end,
})

-- Test 27: RunnerAnimPolicy Event-Aware Animation Guard (No Idle Slide, No Ev02 In-Place Sprint) [TASK-044 AUDIT-1]
table.insert(tests, {
	name = "Test_27_RunnerAnimPolicy_NoIdleSlide_NoEv02Run",
	fn = function()
		local floor = ActiveProfile.rendaPhysicsDefaults.minSpeedFloorNorm
		local sprintZero =
			RunnerAnimPolicy.Evaluate("ACTIVE", "slice_01_turbo_sprint", 0.0, nil, floor)
		assert(
			sprintZero.mode == "IDLE",
			string.format(
				"Sprint ACTIVE at 0.0 speedNorm must idle (got %s, %.2f)",
				sprintZero.mode,
				sprintZero.playbackSpeed
			)
		)

		local moving =
			RunnerAnimPolicy.Evaluate("ACTIVE", "slice_01_turbo_sprint", 0.05, nil, floor)
		assert(moving.mode == "RUN" and moving.playbackSpeed >= 1.2, "moving floor")
		local sprintFull =
			RunnerAnimPolicy.Evaluate("ACTIVE", "slice_01_turbo_sprint", 1.0, nil, floor)
		assert(
			sprintFull.mode == "RUN" and sprintFull.playbackSpeed > sprintZero.playbackSpeed,
			"Sprint ACTIVE at 1.0 speedNorm must run faster than floor speed"
		)

		local ev02Max = RunnerAnimPolicy.Evaluate("ACTIVE", "ev02_tower_breaker", 1.0, nil, floor)
		assert(
			ev02Max.mode == "IDLE",
			"Tower Breaker must NEVER play RUN cycle even when smash gauge == 1.0"
		)

		local ev01Runway =
			RunnerAnimPolicy.Evaluate("ACTIVE", "ev01_aero_glider", 0.0, "RUNWAY", floor)
		assert(ev01Runway.mode == "RUN", "Ev01 RUNWAY must play RUN cycle")

		local ev01Gliding =
			RunnerAnimPolicy.Evaluate("ACTIVE", "ev01_aero_glider", 0.9, "GLIDING", floor)
		assert(ev01Gliding.mode == "IDLE", "Ev01 GLIDING must play IDLE (never sprint mid-air)")

		local countdown =
			RunnerAnimPolicy.Evaluate("COUNTDOWN", "slice_01_turbo_sprint", 1.0, nil, floor)
		assert(countdown.mode == "IDLE", "COUNTDOWN must stay IDLE")

		return string.format(
			"SprintFloor=RUN(%.2fx) | SprintFull=RUN(%.2fx) | Ev02=IDLE | Ev01Runway=RUN | Ev01Glide=IDLE PASS",
			sprintZero.playbackSpeed,
			sprintFull.playbackSpeed
		)
	end,
})

-- Test 28: ShopLedger Avatar Display Mode Toggle & Mini-Avatar Companion Ownership Rules [TASK-044 FEAT-2]
table.insert(tests, {
	name = "Test_28_ShopLedger_AvatarMode_And_MiniCompanion",
	fn = function()
		local prof = ProfileMigration.CreateTemplate()
		assert(
			prof.avatarDisplayMode == "NATIVE_AVATAR" and prof.equippedCompanionId == nil,
			"Fresh profile must start NATIVE_AVATAR with nil companion"
		)

		local rSkin = ShopLedger.TrySetAvatarDisplayMode(prof, "CHARACTER_SKIN")
		assert(
			rSkin.success and (prof.avatarDisplayMode :: string) == "CHARACTER_SKIN",
			"Must switch cleanly to CHARACTER_SKIN"
		)
		local rNative = ShopLedger.TrySetAvatarDisplayMode(prof, "NATIVE_AVATAR")
		assert(
			rNative.success and (prof.avatarDisplayMode :: string) == "NATIVE_AVATAR",
			"Must switch cleanly back to NATIVE_AVATAR"
		)
		local rBadMode = ShopLedger.TrySetAvatarDisplayMode(prof, "INVALID_MESH_MODE")
		assert(
			not rBadMode.success
				and rBadMode.reason == "INVALID_AVATAR_MODE"
				and (prof.avatarDisplayMode :: string) == "NATIVE_AVATAR",
			"Invalid mode must be rejected without mutating profile"
		)

		-- Equip starter owned archetype as Mini-Companion
		local rOwn = ShopLedger.TrySetEquippedCompanion(prof, "archetype_allrounder")
		assert(
			rOwn.success and prof.equippedCompanionId == "archetype_allrounder",
			"Owned starter archetype must equip cleanly as Mini-Companion"
		)

		-- Reject unowned archetype
		local rUnowned = ShopLedger.TrySetEquippedCompanion(prof, "archetype_heavy_titan")
		assert(
			not rUnowned.success
				and rUnowned.reason == "ITEM_NOT_OWNED"
				and prof.equippedCompanionId == "archetype_allrounder",
			"Unowned archetype must reject with ITEM_NOT_OWNED"
		)

		-- Reject bogus unwhitelisted archetype
		local rBogus = ShopLedger.TrySetEquippedCompanion(prof, "archetype_fake_999")
		assert(
			not rBogus.success and rBogus.reason == "UNWHITELISTED_ITEM_ID",
			"Unknown companion ID must reject with UNWHITELISTED_ITEM_ID"
		)

		-- Unequip via "" and nil
		local rUnequipEmpty = ShopLedger.TrySetEquippedCompanion(prof, "")
		assert(
			rUnequipEmpty.success and prof.equippedCompanionId == nil,
			"Empty string must unequip Mini-Companion to nil"
		)
		local rUnequipNil = ShopLedger.TrySetEquippedCompanion(prof, nil)
		assert(
			rUnequipNil.success and prof.equippedCompanionId == nil,
			"nil must unequip Mini-Companion cleanly"
		)

		return "AvatarMode(NATIVE<->SKIN,Invalid=REJECT) | Companion(Owned=OK,Unowned=ITEM_NOT_OWNED,Unequip=OK)"
	end,
})

-- Test 29: Training Warmup Reward Whitelist & Anti-Exploit Sanity Cap [TASK-044 FEAT-5]
table.insert(tests, {
	name = "Test_29_TrainingWarmup_Whitelist_And_SanityCap",
	fn = function()
		local found = false
		for _, src in ipairs(ActiveProfile.economy.rewardWhitelists) do
			if src == "training_warmup" then
				found = true
				break
			end
		end
		assert(
			found,
			"training_warmup must be whitelisted in ActiveProfile.economy.rewardWhitelists"
		)

		local maxPerMin: { [string]: number } = {}
		local maxSoftCap: { [string]: number } = {}
		for _, cur in ipairs(ActiveProfile.economy.currencies) do
			maxPerMin[cur.id] = cur.maxGainPerMinuteSanityCap
			maxSoftCap[cur.id] = cur.maxSoftCap
		end
		local validator = SanityValidator.new(ActiveProfile.security.remoteRateLimitsPerSec, {
			rewardWhitelists = ActiveProfile.economy.rewardWhitelists,
			maxGainPerMinuteByCurrency = maxPerMin,
			maxSoftCapByCurrency = maxSoftCap,
		})

		local rewardAmt = ActiveProfile.visualsAndTraining.trainingWarmupRewardCoins
		assert(
			rewardAmt > 0 and rewardAmt <= 25,
			"trainingWarmupRewardCoins must be small positive"
		)

		local okGrant =
			validator:ValidateCurrencyGrant("training_warmup", rewardAmt, {}, 10, "soft_coin", 0)
		assert(okGrant.allowed, "Valid training_warmup grant must pass SanityValidator")

		local negGrant =
			validator:ValidateCurrencyGrant("training_warmup", -5, {}, 10, "soft_coin", 0)
		assert(not negGrant.allowed, "Negative training_warmup grant must be blocked")

		local overCap =
			validator:ValidateCurrencyGrant("training_warmup", 999999, {}, 10, "soft_coin", 0)
		assert(not overCap.allowed, "Over-cap training_warmup grant must be blocked")

		return string.format(
			"Whitelist=OK | Reward=%dCoins(PASS) | Negative=BLOCKED | OverCap=BLOCKED",
			rewardAmt
		)
	end,
})

-- Test 30: DOORS-Style PodZoneMath Walk-In/Walk-Out & Zero Forced Auto-Start [TASK-045 POD-1/POD-3]
table.insert(tests, {
	name = "Test_30_PodZoneMath_WalkIn_WalkOut_And_ZeroAutoStart",
	fn = function()
		assert(
			ActiveProfile.session.autoQueueSoloAfterSec == 0,
			string.format(
				"autoQueueSoloAfterSec must be 0 (OFF) to eliminate forced hijack, got %s",
				tostring(ActiveProfile.session.autoQueueSoloAfterSec)
			)
		)

		local zones: { PodZoneMath.PodZoneSpec } = {
			{
				modeId = "CASUAL_HEAT",
				centerX = -34.0,
				centerY = 0.0,
				centerZ = -168.0,
				halfSizeX = 8.6,
				halfSizeY = 13.0,
				halfSizeZ = 7.2,
			},
			{
				modeId = "KNOCKOUT_TOURNAMENT",
				centerX = 0.0,
				centerY = 0.0,
				centerZ = -168.0,
				halfSizeX = 8.6,
				halfSizeY = 13.0,
				halfSizeZ = 7.2,
			},
			{
				modeId = "RANKED_TIMETRIAL",
				centerX = 34.0,
				centerY = 0.0,
				centerZ = -168.0,
				halfSizeX = 8.6,
				halfSizeY = 13.0,
				halfSizeZ = 7.2,
			},
		}

		-- Walk into each of the 3 Hyperloop Launch Pods
		assert(
			PodZoneMath.FindOccupyingMode(-34.0, 3.0, -168.0, zones) == "CASUAL_HEAT",
			"Player inside Casual Pod must resolve CASUAL_HEAT"
		)
		assert(
			PodZoneMath.FindOccupyingMode(0.0, 3.0, -168.0, zones) == "KNOCKOUT_TOURNAMENT",
			"Player inside Knockout Pod must resolve KNOCKOUT_TOURNAMENT"
		)
		assert(
			PodZoneMath.FindOccupyingMode(34.0, 3.0, -168.0, zones) == "RANKED_TIMETRIAL",
			"Player inside Ranked Pod must resolve RANKED_TIMETRIAL"
		)

		-- Walk out of Pod in front of entrance (Z=-190) -> nil
		assert(
			PodZoneMath.FindOccupyingMode(-34.0, 3.0, -190.0, zones) == nil,
			"Walking out of Casual Pod must return nil"
		)
		-- Standing between Casual and Knockout pods (X=-17) -> nil
		assert(
			PodZoneMath.FindOccupyingMode(-17.0, 3.0, -168.0, zones) == nil,
			"Gap between pods must return nil"
		)
		-- Parked high up on StadiumViewingDeck (Y=46) -> nil
		assert(
			PodZoneMath.FindOccupyingMode(0.0, 46.0, -168.0, zones) == nil,
			"High Y above pod roof must return nil"
		)

		return "autoQueueSoloAfterSec=0 | 3PodsWalkIn=PASS | WalkOut/Gap/HighY=nil"
	end,
})

-- Test 31: 900-Stud High-Speed Track Parity & Proportional Stride Scale [TASK-045 SPEED-1]
table.insert(tests, {
	name = "Test_31_Expanded900Stud_Track_Parity_And_StrideScale",
	fn = function()
		local ev00 = getEv00Spec()
		local trackLen = ev00.parameters.trackLengthStuds :: number
		local strideTrigger = ActiveProfile.controlsAndFeel.strideCycleTriggerStuds
		assert(
			math.abs(trackLen - 900.0) < 1e-6,
			string.format("Expected trackLengthStuds == 900.0, got %.4f", trackLen)
		)
		local expectedStrides = trackLen / strideTrigger
		assert(
			expectedStrides >= 830 and expectedStrides <= 855,
			string.format(
				"Expected 900 / strideCycleTriggerStuds in [830, 855], got %.2f",
				expectedStrides
			)
		)
		assert(
			ActiveProfile.controlsAndFeel.cameraFovOverdriveMaxDeg == 90,
			"Expected cameraFovOverdriveMaxDeg == 90"
		)

		local sched12 = generateAlternatingSchedule(12.0, 20.0, 0)
		local sched14 = generateAlternatingSchedule(14.0, 20.0, 0)
		local run12 = simulateEv00Sprint(60, sched12, false, false)
		local run14 = simulateEv00Sprint(60, sched14, false, false)
		local err12 = math.abs(run12.finishTimeSec - 9.58)
		local err14 = math.abs(run14.finishTimeSec - 8.90)
		assert(
			err12 <= 0.15 and err14 <= 0.15,
			string.format(
				"900-stud ROM parity drifted! 12Hz=%.3fs (err=%.3fs), 14Hz=%.3fs (err=%.3fs)",
				run12.finishTimeSec,
				err12,
				run14.finishTimeSec,
				err14
			)
		)

		return string.format(
			"track=%.1f | strides=%.1f | 12Hz=%.3fs(Δ%.3fs) | 14Hz=%.3fs(Δ%.3fs) | maxFov=90",
			trackLen,
			expectedStrides,
			run12.finishTimeSec,
			err12,
			run14.finishTimeSec,
			err14
		)
	end,
})

-- Test 32: InputChordPolicy 14Hz Keyboard Rollover vs True Simultaneous Chord (< 15ms) [TASK-046 P0-1]
table.insert(tests, {
	name = "Test_32_InputChordPolicy_Rollover_And_Simultaneous",
	fn = function()
		local chordWindowMs = ActiveProfile.controlsAndFeel.simultaneousChordWindowMs
		assert(
			chordWindowMs == 15.0,
			string.format(
				"Expected simultaneousChordWindowMs == 15.0, got %s",
				tostring(chordWindowMs)
			)
		)

		-- 1. Simulate 14Hz alternating PC keyboard mashing (~71.4ms gap) where physical key dwell (85ms)
		-- keeps the previous key held down across every press (2-key rollover).
		local chordState = InputChordPolicy.NewState()
		local rolloverSchedule: { ScheduledPulse } = {}
		local period = 1.0 / 14.0
		local t = 0.0
		local stepIdx = 0
		while t <= 12.0 do
			stepIdx += 1
			local side: InputChordPolicy.ChordSide = if stepIdx % 2 == 1 then "LEFT" else "RIGHT"
			local resolvedMask =
				InputChordPolicy.ResolveDirectionalPulse(chordState, side, t, chordWindowMs)
			local expectedMask = if side == "LEFT"
				then GameTypes.ACTION_LEFT
				else GameTypes.ACTION_RIGHT
			assert(
				resolvedMask == expectedMask,
				string.format(
					"14Hz rollover step %d falsely resolved to 0x%02x instead of 0x%02x",
					stepIdx,
					resolvedMask,
					expectedMask
				)
			)
			table.insert(rolloverSchedule, { timeSec = t, mask = resolvedMask })
			t += period
		end

		local rolloverRun = simulateEv00Sprint(60, rolloverSchedule, false, true)
		assert(
			rolloverRun.finishTimeSec < 9.05,
			string.format(
				"14Hz rollover runner must achieve sub-9.05s WR pace, got %.3fs",
				rolloverRun.finishTimeSec
			)
		)

		-- 2. True simultaneous two-key / two-thumb chord (< 15ms) MUST resolve to ACTION_BOTH on both PC & Mobile
		local simState = InputChordPolicy.NewState()
		local m1 = InputChordPolicy.ResolveDirectionalPulse(simState, "LEFT", 2.000, chordWindowMs)
		local m2 = InputChordPolicy.ResolveDirectionalPulse(simState, "RIGHT", 2.008, chordWindowMs) -- 8ms < 15ms
		assert(m1 == GameTypes.ACTION_LEFT, "First press of chord must be ACTION_LEFT")
		assert(m2 == GameTypes.ACTION_BOTH, "Opposite press within 8ms (<15ms) MUST be ACTION_BOTH")

		local m3 = InputChordPolicy.ResolveDirectionalPulse(simState, "LEFT", 2.050, chordWindowMs) -- 42ms >= 15ms
		local m4 = InputChordPolicy.ResolveDirectionalPulse(simState, "RIGHT", 2.050, chordWindowMs) -- 0ms < 15ms
		assert(m3 == GameTypes.ACTION_LEFT, "42ms separation must be ACTION_LEFT")
		assert(m4 == GameTypes.ACTION_BOTH, "0ms exact chord must be ACTION_BOTH")

		return string.format(
			"14HzRollover(%d pulses)=0_FALSE_BOTH(%.3fs) | Chord(0ms,8ms)=ACTION_BOTH PASS",
			#rolloverSchedule,
			rolloverRun.finishTimeSec
		)
	end,
})

-- Test 33: ResponsiveScaleMath 2D Narrow/Portrait Viewport Protection (s * invS == 1.0) [TASK-046 P1-2]
table.insert(tests, {
	name = "Test_33_ResponsiveScaleMath_2D_NarrowViewport",
	fn = function()
		local uiTheme = ActiveProfile.uiTheme
		local refW = uiTheme.referenceWidthPx
		local refH = uiTheme.referenceHeightPx
		local minS = uiTheme.minUiScale
		local maxS = uiTheme.maxUiScale

		local viewports = {
			{ w = 1920, h = 1080, expMin = 1.0, expMax = 1.0 },
			{ w = 1280, h = 720, expMin = 1.0, expMax = 1.0 },
			{ w = 640, h = 360, expMin = 0.55, expMax = 0.55 },
			{ w = 800, h = 600, expMin = 0.624, expMax = 0.626 }, -- 800/1280 = 0.625 < 600/720 (0.833)
			{ w = 480, h = 800, expMin = 0.55, expMax = 0.55 }, -- narrow portrait clamps safely to minScale 0.55
			{ w = 600, h = 720, expMin = 0.55, expMax = 0.55 }, -- narrow split-window scales down instead of 1.0!
		}

		for _, vp in ipairs(viewports) do
			local s, invS =
				ResponsiveScaleMath.ComputeCanvasScaleFactor2D(vp.w, vp.h, refW, refH, minS, maxS)
			assert(
				math.abs(s * invS - 1.0) < 1e-9,
				string.format("s * invS invariant failed for %dx%d: %.12f", vp.w, vp.h, s * invS)
			)
			assert(
				s >= vp.expMin - 1e-6 and s <= vp.expMax + 1e-6,
				string.format(
					"Unexpected 2D scale for %dx%d: got %.4f, expected [%.3f, %.3f]",
					vp.w,
					vp.h,
					s,
					vp.expMin,
					vp.expMax
				)
			)
		end

		-- Prove 800x600 2D scale is strictly smaller than height-only 1D scale (prevents 852px dock overlap!)
		local s1D = ResponsiveScaleMath.ComputeScale(600, refH, minS, maxS)
		local s2D = ResponsiveScaleMath.ComputeScale2D(800, 600, refW, refH, minS, maxS)
		assert(s2D < s1D, "2D scale on 4:3 800x600 must shrink below 1D height-only scale")

		return string.format(
			"1080p/720p=1.00 | 800x600=%.3f(<1D %.3f) | 480x800/640x360=%.2f | s*invS==1.0",
			s2D,
			s1D,
			minS
		)
	end,
})

-- Test 34: AntiMacro Sub-Second Network Jitter Burst Grace vs 30Hz/45Hz/15.5Hz Robotic [TASK-046 P1-1]
table.insert(tests, {
	name = "Test_34_AntiMacro_JitterBurst_Vs_30Hz_Robotic",
	fn = function()
		local cfg = buildAntiMacroConfig()
		assert(
			cfg.jitterGracePulses == 2,
			string.format(
				"Expected jitterGracePulses == 2, got %s",
				tostring(cfg.jitterGracePulses)
			)
		)

		-- 1. Simulate organic 13Hz human whose Wi-Fi jitter coalesces +2 delayed packets into a 0.5s window
		-- (e.g. 9 pulses arriving within 0.48s, while total pulses over every 1.0s window stay == 13 <= 16!)
		local detector = AntiMacroDetector.new(cfg)
		local humanTimestamps = {
			0.000,
			0.082,
			0.155,
			-- Packet stall around 0.23..0.38s followed by Wi-Fi micro-burst delivering coalesced packets:
			0.390,
			0.407,
			0.425,
			0.495,
			0.562,
			0.638,
			0.715,
			0.784,
			0.848, -- 9 pulses inside [0.390 .. 0.848] (0.458s < 0.5s window, > old cap 8, <= 8+2=10!)
			0.935,
			1.022,
			1.094,
			1.178,
		}
		for idx, ts in ipairs(humanTimestamps) do
			local mask = if idx % 2 == 1 then GameTypes.ACTION_LEFT else GameTypes.ACTION_RIGHT
			local verdict = detector:EvaluatePulse(101, ts, mask)
			assert(
				not verdict.isFlagged and verdict.rankedValid and verdict.effectiveMult == 1.0,
				string.format(
					"13Hz human with Wi-Fi burst falsely flagged at pulse %d (t=%.3fs): %s",
					idx,
					ts,
					verdict.reason
				)
			)
		end

		-- 2. Verify 30Hz, 45Hz aliasing, and 15.5Hz 0ms robotic macros remain 100% flagged and cannot beat 9.20s WR
		local wr = ev00.defaultWorldRecord
		local r30 = simulateEv00Sprint(60, generateAlternatingSchedule(30.0, 25.0, 0), true, true)
		local r45 = simulateEv00Sprint(60, generateAlternatingSchedule(45.0, 25.0, 0), true, true)
		local r155 = simulateEv00Sprint(60, generateAlternatingSchedule(15.5, 25.0, 0), true, true)

		assert(
			r30.anyAntiMacroFlag and not r30.rankedValid and r30.finishTimeSec > wr,
			"30Hz must block"
		)
		assert(
			r45.anyAntiMacroFlag and not r45.rankedValid and r45.finishTimeSec > wr,
			"45Hz must block"
		)
		assert(
			r155.anyAntiMacroFlag and not r155.rankedValid and r155.finishTimeSec > wr,
			"15.5Hz robotic must block"
		)

		return string.format(
			"Human13Hz+2Burst=CLEAN(rankedValid) | 30Hz=%.2fs(FLAG) | 45Hz=%.2fs(FLAG) | 15.5Hz=%.2fs(FLAG)",
			r30.finishTimeSec,
			r45.finishTimeSec,
			r155.finishTimeSec
		)
	end,
})

-- Test 35: Ev02 Flashpoint -10% Casual Power Tradeoff & ArenaLayout/UITheme SSOT [TASK-046 P1-9/P2-4]
table.insert(tests, {
	name = "Test_35_Ev02_Flashpoint_Tradeoff_And_ArenaLayout_SSOT",
	fn = function()
		local layout = ActiveProfile.arenaLayout
		assert(7 + layout.podSignForwardStuds - 11 >= 2, "pod header intersects canopy")
		local theme = ActiveProfile.uiTheme

		assert(layout.sprintLaneSpacingStuds == 6.5, "sprintLaneSpacingStuds must be 6.5")
		assert(layout.towerLaneSpacingStuds == 7.5, "towerLaneSpacingStuds must be 7.5")
		assert(layout.maglevXOffsetStuds == -34.0, "maglevXOffsetStuds must be -34.0")
		assert(layout.maglevTargetFinishSec == 9.4, "maglevTargetFinishSec must be 9.4")
		assert(layout.towerInitialHeightStuds == 36.0, "towerInitialHeightStuds must be 36.0")
		assert(
			layout.lobbyHubCenterZ + layout.podExitOffsetZ == -184.0,
			"Pod exit Z must compute to -184.0"
		)
		assert(
			ActiveProfile.visualsAndTraining.trainingLeapVelocityY == 70.0,
			"trainingLeapVelocityY must be 70.0 (~12.5 studs < 19-stud void wall)"
		)
		assert(
			theme.referenceWidthPx == 1280
				and theme.referenceHeightPx == 720
				and theme.minUiScale == 0.55
				and theme.maxUiScale == 1.0,
			"uiTheme responsive reference bounds invalid"
		)
		assert(string.match(theme.primaryCobaltHex, "^#%x%x%x%x%x%x$") ~= nil, "Invalid cobalt hex")

		local ev02Spec: ActiveProfile.EventStageSpec? = nil
		for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
			if ev.id == "ev02_tower_breaker" then
				ev02Spec = ev
				break
			end
		end
		assert(ev02Spec ~= nil, "Missing ev02_tower_breaker")
		local p = (ev02Spec :: ActiveProfile.EventStageSpec).parameters
		local bonusPct = p.casualPowerArchetypeBonusPct :: number
		local weakPct = p.casualWeakPowerPenaltyPct :: number
		assert(
			bonusPct == 12 and weakPct == 10,
			"Expected Ev02 +12% power bonus and -10% weak penalty"
		)

		local baseCfg: TowerBreakerKinematics.TowerBreakerConfig = {
			totalSlabs = p.totalSlabs :: number,
			energyPerSlab = p.energyPerSlab :: number,
			hitEnergyAlternating = p.hitEnergyAlternating :: number,
			hitEnergySimultaneous = p.hitEnergySimultaneous :: number,
			hitEnergySingle = p.hitEnergySingle :: number,
			minAlternatingSeparationMs = ActiveProfile.controlsAndFeel.minAlternatingSeparationMs,
			powerSmashGaugeMax = p.powerSmashGaugeMax :: number,
			powerSmashBonusEnergy = p.powerSmashBonusEnergy :: number,
			casualPowerMult = 1.0,
		}

		local flashCasual = TowerBreakerKinematics.ApplyArchetypeModifiers(
			baseCfg,
			"archetype_ultra_speed",
			false,
			bonusPct,
			weakPct
		)
		local colossusCasual = TowerBreakerKinematics.ApplyArchetypeModifiers(
			baseCfg,
			"archetype_heavy_titan",
			false,
			bonusPct,
			weakPct
		)
		local flashRanked = TowerBreakerKinematics.ApplyArchetypeModifiers(
			baseCfg,
			"archetype_ultra_speed",
			true,
			bonusPct,
			weakPct
		)

		assert(
			math.abs(flashCasual.casualPowerMult - 0.90) < 1e-6,
			string.format(
				"Flashpoint Casual Ev02 mult must be 0.90, got %.4f",
				flashCasual.casualPowerMult
			)
		)
		assert(
			math.abs(colossusCasual.casualPowerMult - 1.12) < 1e-6,
			string.format(
				"Colossus Casual Ev02 mult must be 1.12, got %.4f",
				colossusCasual.casualPowerMult
			)
		)
		assert(
			math.abs(flashRanked.casualPowerMult - 1.00) < 1e-6,
			"Flashpoint Ranked Ev02 mult must normalize to 1.00"
		)

		return "ArenaLayout/UITheme=VALID | FlashpointCasual=0.90x | ColossusCasual=1.12x | Ranked=1.00x"
	end,
})

-- Test 36: GhostLaneAllocator Dynamic Non-Colliding Ghost Lanes for Multi-Human Ranked [TASK-046 P1-8]
table.insert(tests, {
	name = "Test_36_GhostLaneAllocator_NoHumanCollision",
	fn = function()
		local cases: { { localLane: number, occupied: { number } } } = {
			{ localLane = 1, occupied = { 1 } },
			{ localLane = 1, occupied = { 1, 2 } },
			{ localLane = 2, occupied = { 1, 2 } },
			{ localLane = 1, occupied = { 1, 2, 3 } },
			{ localLane = 3, occupied = { 1, 2, 3 } },
		}

		for _, c in ipairs(cases) do
			local pbLane, serverLane =
				GhostLaneAllocator.PickNonCollidingLanes(c.localLane, c.occupied, 8)
			assert(
				pbLane >= 1 and pbLane <= 8 and serverLane >= 1 and serverLane <= 8,
				"Ghost lanes out of [1..8] bounds"
			)
			assert(
				pbLane ~= serverLane,
				"PB and Server #1 ghosts must use distinct lanes when >=2 free"
			)
			for _, humanLane in ipairs(c.occupied) do
				assert(
					pbLane ~= humanLane and serverLane ~= humanLane,
					string.format(
						"Ghost lane (%d or %d) collided with human lane %d!",
						pbLane,
						serverLane,
						humanLane
					)
				)
			end
		end

		-- 7 humans occupying lanes 1..7 -> both ghosts safely share sole unoccupied lane 8
		local pb7, srv7 = GhostLaneAllocator.PickNonCollidingLanes(1, { 1, 2, 3, 4, 5, 6, 7 }, 8)
		assert(pb7 == 8 and srv7 == 8, "With 7 occupied lanes, ghosts must use sole free lane 8")

		-- Full 8-human Ranked heat fallback -> deterministic valid lanes distinct from localLane
		local pb8, srv8 = GhostLaneAllocator.PickNonCollidingLanes(1, { 1, 2, 3, 4, 5, 6, 7, 8 }, 8)
		assert(
			pb8 >= 1 and pb8 <= 8 and srv8 >= 1 and srv8 <= 8 and pb8 ~= 1 and srv8 ~= 1,
			"Full 8-lane fallback must stay in bounds and avoid localLane"
		)

		return "1P/2P/3P(Lanes 1..3)->Ghosts(8,7) ZERO_COLLISION | 7P->Lane8 | 8P_Fallback=SAFE"
	end,
})

-- selene: allow(incorrect_standard_library_use)
local Visibility = require("../../src/shared/MathCore/UIStateResolver")
-- selene: allow(incorrect_standard_library_use)
local Rotation = require("../../src/shared/MathCore/EventRotation")
table.insert(tests, {
	name = "Test_37_UIStateResolver",
	fn = function()
		local c: Visibility.UIContext = {
			phase = "LOBBY",
			isInHeat = false,
			isEliminatedInKnockout = false,
			isTournamentActive = false,
			hasActiveLanes = true,
			modeId = "CASUAL_HEAT",
			isQueued = false,
			activeDrawer = "NONE",
			eventId = "slice_01_turbo_sprint",
			gliderPhase = nil,
		}
		for _, phase in
			{ "LOBBY", "COUNTDOWN", "GO_LAUNCH", "ACTIVE", "BRAKE_COAST", "JUDGING", "RESET" }
		do
			c.phase = phase
			local v = Visibility.Resolve(c)
			assert(
				v.lobbyChromeDock
					and not v.raceCameraActive
					and not v.raceInputPads
					and not v.raceProgressSecondaryMarker
					and not v.verdictModal,
				"bystander " .. phase
			)
		end
		c.isQueued = true
		assert(Visibility.Resolve(c).podBoardingDock, "boarding")
		c.isInHeat = true
		for _, phase in { "COUNTDOWN", "GO_LAUNCH", "ACTIVE" } do
			c.phase = phase
			local v = Visibility.Resolve(c)
			assert(
				v.raceInputPads
					and v.suppressMobileTouchGui
					and not v.podBoardingDock
					and not v.raceCenterPad,
				"runner " .. phase
			)
		end
		c.eventId = "ev01_aero_glider"
		assert(Visibility.Resolve(c).raceCenterPad, "launch")
		for _, g in { "GLIDING", "LANDED" } do
			c.gliderPhase = g
			local v = Visibility.Resolve(c)
			assert(
				not v.raceInputPads
					and not v.raceCenterPad
					and v.raceGaugesAndCombo
					and not v.raceProgressSecondaryMarker,
				"glider " .. g
			)
		end
		c.eventId = "ev02_tower_breaker"
		assert(Visibility.Resolve(c).raceCenterPad, "smash")
		c.phase = "BRAKE_COAST"
		local coast = Visibility.Resolve(c)
		assert(
			coast.suppressMobileTouchGui and not coast.raceInputPads and coast.raceTopBar,
			"coast"
		)
		c.phase = "JUDGING"
		c.activeDrawer = "SHOP"
		local result = Visibility.Resolve(c)
		assert(
			result.verdictModal
				and not result.shopDrawer
				and not result.lobbyChromeDock
				and not result.lobbyQueuePartyPanel
				and not result.suppressMobileTouchGui,
			"verdict"
		)
		c.modeId = "FRIENDLY_SERIES"
		local mid = Visibility.Resolve(c)
		assert(mid.verdictCupStatus and not mid.verdictRetry, "cup intermission")
		c.seriesFinal = true
		assert(
			Visibility.Resolve(c).verdictRetry and not Visibility.Resolve(c).verdictCupStatus,
			"cup rematch"
		)
		c.modeId = "KNOCKOUT_TOURNAMENT"
		c.isInHeat = false
		c.isEliminatedInKnockout = true
		assert(Visibility.Resolve(c).verdictReadOnlySpectator, "final verdict")
		c.phase = "ACTIVE"
		c.isTournamentActive = true
		local spectator = Visibility.Resolve(c)
		assert(
			spectator.spectatorCheerPanel
				and not spectator.raceInputPads
				and not spectator.suppressMobileTouchGui,
			"spectator"
		)
		c.hasActiveLanes = false
		assert(Visibility.Resolve(c).lobbyChromeDock, "empty roster")
		return "Lobby, bystander, sprint, glide, smash, coast, verdict, spectator"
	end,
})
table.insert(tests, {
	name = "Test_38_RotationAndThemes",
	fn = function()
		local slots = Rotation.Build({ "glide", "off", "run", "run" }, { "run", "glide" })
		assert(
			table.concat(slots, ",") == "glide,run,run" and Rotation.ForRound(slots, 4) == "glide",
			"filtered playlist"
		)
		assert(Rotation.ForRound(Rotation.Build({}, { "run" }), 1) == "run", "fallback")
		assert(not pcall(Rotation.Build, {}, {}), "empty registry")
		assert(not pcall(Rotation.ForRound, slots, 0), "round zero")
		local themes = ActiveProfile.worldThemes
		assert(themes.presets[themes.active], "active theme")
		for _, palette in themes.presets do
			for _, color in { palette.deck, palette.trim, palette.track } do
				assert(color:match("^#%x%x%x%x%x%x$"), "theme color")
			end
		end
		return "Repeat, filter, wrap, fallback, invalid inputs, palettes"
	end,
})

table.insert(tests, {
	name = "Test_39_SprintNoStart",
	fn = function()
		local cfg = buildEv00SprintConfig(false)
		local input = buildEv00RendaConfig()
		local runner = SprintKinematics.NewRunnerState()
		local taps = RendaPhysics.NewState(cfg.launchBurstNorm)
		RendaPhysics.ApplyInputPulse(taps, GameTypes.ACTION_CENTER, input, 1)
		RendaPhysics.ApplyInputPulse(taps, GameTypes.ACTION_LEFT, input, 0)
		assert(not taps.hasInput, "non-running or zero-impulse pulse counted")
		for _ = 1, 1500 do
			local ev = SprintKinematics.StepRunner(runner, 1, 1, 1, 1 / 60, cfg, taps.hasInput)
			assert(not ev.triggeredOverdrive and not ev.crossedFinish, "idle milestone")
		end
		assert(
			runner.posNorm == 0 and runner.elapsedSec > 24.99 and not runner.inOverdrive,
			"idle clock or position"
		)
		local late = SprintKinematics.NewRunnerState()
		SprintKinematics.StepRunner(late, 1, 1, 0, 0.25, cfg, false)
		RendaPhysics.ApplyInputPulse(taps, GameTypes.ACTION_LEFT, input, 1)
		SprintKinematics.StepRunner(late, 1, 1, 0, 0.05, cfg, taps.hasInput)
		assert(
			taps.hasInput and late.posNorm > 0 and late.elapsedSec >= 0.29,
			"late start must retain elapsed time"
		)
		local entries: { VerdictEngine.SymmetricLaneInput } = {
			{
				laneIndex = 1,
				userId = 12,
				scoreValue = 1,
				rankedValid = true,
				incompleteReason = "NO_START",
			},
			{ laneIndex = 2, userId = 14, scoreValue = 14, rankedValid = true },
		}
		local rule: VerdictEngine.EventVerdictRule = {
			scoreDirection = "lower_is_better",
			defaultWorldRecord = 9,
			qualifyingMediumByLevel = { 15 },
		}
		local verdicts, wr =
			VerdictEngine.EvaluateSymmetricBatch(entries, rule, "MEDIUM", 1, 9, "RANKED_TIMETRIAL")
		assert(
			verdicts[1].userId == 14
				and verdicts[2].incompleteReason
				and not verdicts[2].rankedValid
				and verdicts[2].verdict == "DISQUALIFIED"
				and wr == 9,
			"idle lane ranked"
		)
		local contestant: TournamentBracket.Contestant =
			{ id = "u:12", userId = 12, displayName = "Test", archetypeId = "test", isBot = false }
		local b = TournamentBracket.New({ contestant }, { 2 })
		local out = TournamentBracket.ResolveRound(b, {
			{
				contestantId = "u:12",
				laneIndex = 1,
				scoreValue = 25,
				incompleteReason = "NO_START",
			},
		}, 0, "lower_is_better")
		assert(
			out.champion == nil and #out.advancing == 0 and b.eliminatedUserIds[12],
			"idle champion"
		)
		return "No start: clock only, no OD, rank or tournament win; late start valid"
	end,
})

table.insert(tests, {
	name = "Test_40_KnockoutJoinAndSpectatorHydration",
	fn = function()
		local c: Visibility.UIContext = {
			phase = "ACTIVE",
			modeId = "KNOCKOUT_TOURNAMENT",
			isInHeat = false,
			isEliminatedInKnockout = false,
			isTournamentActive = true,
			hasActiveLanes = true,
			isQueued = false,
			activeDrawer = "NONE",
			eventId = "slice_01_turbo_sprint",
			gliderPhase = nil,
		}
		for _, phase in { "COUNTDOWN", "GO_LAUNCH", "ACTIVE", "BRAKE_COAST", "JUDGING", "RESET" } do
			c.phase = phase
			for mask = 0, 7 do
				c.isEliminatedInKnockout = bit32.btest(mask, 1)
				c.hasActiveLanes = bit32.btest(mask, 2)
				c.isTournamentActive = bit32.btest(mask, 4)
				local v = Visibility.Resolve(c)
				local watching = mask == 7 and phase ~= "JUDGING" and phase ~= "RESET"
				-- A completed final can arrive before its read-only verdict.
				local verdict = (mask == 3 or mask == 7) and phase == "JUDGING"
				local label = phase .. " snapshot " .. tostring(mask)
				assert(
					not v.raceInputPads and not v.raceCenterPad and not v.suppressMobileTouchGui,
					label
				)
				assert(
					v.raceCameraActive == watching and v.spectatorCameraActive == watching,
					label
				)
				assert(v.spectatorCheerPanel == watching and v.hideRaceCoreGui == watching, label)
				assert(v.verdictModal == verdict and v.verdictReadOnlySpectator == verdict, label)
				assert(v.lobbyQueuePartyPanel == (not watching and not verdict), label)
				assert(not v.verdictRetry and v.verdictCupStatus == verdict, label)
				c.isInHeat = true
				local racing = Visibility.Resolve(c)
				assert(
					not racing.verdictRetry and racing.verdictCupStatus == (phase == "JUDGING"),
					label
				)
				c.modeId = "CASUAL_HEAT"
				local normal = Visibility.Resolve(c)
				assert(
					normal.verdictRetry == (phase == "JUDGING") and not normal.verdictCupStatus,
					label
				)
				c.modeId = "KNOCKOUT_TOURNAMENT"
				c.isInHeat = false
			end
		end
		return "48 knockout snapshot combinations"
	end,
})

table.insert(tests, {
	name = "Test_41_SprintCoastAndTimeout",
	fn = function()
		local cfg = buildEv00SprintConfig(true)
		local input = buildEv00RendaConfig()
		local coast = ActiveProfile.controlsAndFeel.sprintCoastSec
		for _, hz in { 30, 60, 144 } do
			local runner = SprintKinematics.NewRunnerState()
			local taps = RendaPhysics.NewState(cfg.launchBurstNorm)
			RendaPhysics.ApplyInputPulse(taps, GameTypes.ACTION_LEFT, input, 1)
			for tick = 1, 25 * hz do
				if tick % hz == 0 then
					RendaPhysics.ApplyInputPulse(taps, GameTypes.ACTION_RIGHT, input, 0)
				end
				local v0 = taps.speedNorm
				local v1 = RendaPhysics.Step(taps, 1 / hz, input, 0)
				SprintKinematics.StepRunner(
					runner,
					v0,
					v1,
					1,
					1 / hz,
					cfg,
					RendaPhysics.CanAdvanceSprint(taps, coast)
				)
			end
			assert(
				runner.posNorm > 0
					and not runner.inOverdrive
					and not runner.finished
					and runner.elapsedSec > 24.99,
				"coast advanced too far or stopped the clock"
			)
			assert(not RendaPhysics.CanAdvanceSprint(taps, coast), "zero impulse prolonged coast")
			RendaPhysics.ApplyInputPulse(taps, GameTypes.ACTION_LEFT, input, 1)
			assert(RendaPhysics.CanAdvanceSprint(taps, coast), "failed to resume")
		end
		local b = TournamentBracket.New({
			{
				id = "u:1",
				userId = 1,
				displayName = "Test",
				archetypeId = "test",
				isBot = false,
			},
		}, { 2 })
		local out = TournamentBracket.ResolveRound(b, {
			{
				contestantId = "u:1",
				laneIndex = 1,
				scoreValue = 25,
				incompleteReason = "TIMEOUT",
			},
		}, 0, "lower_is_better")
		assert(not out.champion and #out.advancing == 0, "timeout champion")
		return "Single tap stalls at 30/60/144 Hz, resume and timeout elimination"
	end,
})
table.insert(tests, {
	name = "Test_42_CheerWindow",
	fn = function()
		for _, phase in
			{ "LOBBY", "COUNTDOWN", "GO_LAUNCH", "ACTIVE", "BRAKE_COAST", "JUDGING", "RESET" }
		do
			assert(TournamentBracket.CanPick(phase) == (phase == "COUNTDOWN"), phase)
		end
		return "Picks lock before GO through result and reset"
	end,
})
table.insert(tests, {
	name = "Test_43_TouchChatClearance",
	fn = function()
		local t = ActiveProfile.uiTheme
		local dockBottom = 316 * t.touchDockBottomScale
		local dockTop = dockBottom - 144 * t.minUiScale
		assert(dockTop >= 12 + 79 * t.touchChatHeightScale + 45 + 4, "chat input overlaps menu")
		assert(dockBottom + 4 < 223, "thumbstick overlaps menu")
		assert(
			8 + 266.4 * t.compactChatWidthScale + 4 < 333 - 238 * t.minUiScale,
			"chat overlaps verdict"
		)
		return "Landscape 666x374 measured chat, verdict and stick bounds"
	end,
})
table.insert(tests, {
	name = "Test_44_ResultNeighbors",
	fn = function()
		for count = 1, 8 do
			for me = 0, count do
				local rows = 0
				for rank = 1, count do
					local shown = VerdictEngine.ShowStanding(rank, me, count)
					if shown then
						rows += 1
					end
					if rank <= 3 or math.abs(me - rank) <= 1 then
						assert(shown, "missing podium or neighbor")
					end
				end
				assert(rows == math.min(6, count), "standings overflow or blank row")
			end
		end
		return "All lanes and spectator views keep podium and adjacent ranks"
	end,
})
table.insert(tests, {
	name = "Test_45_PlayerRival",
	fn = function()
		local rule: VerdictEngine.EventVerdictRule = {
			scoreDirection = "lower_is_better",
			defaultWorldRecord = 9,
			qualifyingMediumByLevel = { 15 },
		}
		local rows = VerdictEngine.EvaluateSymmetricBatch({
			{ laneIndex = 1, userId = 1, scoreValue = 11.6, rankedValid = true },
			{ laneIndex = 2, scoreValue = 11.61, rankedValid = true },
			{ laneIndex = 3, userId = 2, scoreValue = 12.23, rankedValid = true },
			{ laneIndex = 4, userId = 3, scoreValue = 12.86, rankedValid = true },
			{
				laneIndex = 5,
				userId = 4,
				scoreValue = 25,
				rankedValid = false,
				incompleteReason = "TIMEOUT",
			},
		}, rule, "MEDIUM", 1, 9, "CASUAL_HEAT")
		assert(VerdictEngine.ClosestPlayer(rows, 1) == 3, "bot obscured opponent")
		assert(VerdictEngine.ClosestPlayer(rows, 3) == 1, "equal gaps must prefer higher rank")
		assert(
			VerdictEngine.ClosestPlayer(rows, 2) == nil
				and VerdictEngine.ClosestPlayer(rows, 5) == nil,
			"ineligible rivals"
		)
		return "Human rematch gaps, bot separation, ties and timeouts"
	end,
})
table.insert(tests, {
	name = "FriendlyCup_SharedPodium",
	fn = function()
		local bonuses = { 120, 80, 50 }
		local function check(scores: { number }, expected: { number }, places: { number })
			local entries: { VerdictEngine.SymmetricLaneInput } = {}
			for lane, score in scores do
				table.insert(entries, {
					laneIndex = lane,
					userId = lane,
					scoreValue = score,
					rankedValid = true,
				})
			end
			local rows = VerdictEngine.EvaluateSymmetricBatch(entries, {
				scoreDirection = "lower_is_better",
				defaultWorldRecord = 9,
				qualifyingMediumByLevel = { 16 },
			}, "MEDIUM", 1, 9, "FRIENDLY_SERIES")
			for index, row in rows do
				local place, coins =
					VerdictEngine.PodiumAward("FRIENDLY_SERIES", rows, index, bonuses)
				assert(place == places[index], "wrong shared place")
				assert(coins == expected[index], "wrong share at index " .. index)
				local _, ranked =
					VerdictEngine.PodiumAward("RANKED_TIMETRIAL", rows, index, bonuses)
				assert(ranked == 0, "ranked bonus")
				local casualRank, casual =
					VerdictEngine.PodiumAward("CASUAL_HEAT", rows, index, bonuses)
				local eligible = row.verdict == "QUALIFIED" and #rows >= 2
				assert(
					casualRank == index and casual == (if eligible then bonuses[index] or 0 else 0),
					"casual changed"
				)
			end
			return rows
		end
		check({ 15.38, 14.68, 14.68 }, { 100, 100, 50 }, { 1, 1, 3 })
		check({ 11.65, 11.16, 11.65 }, { 120, 65, 65 }, { 1, 2, 2 })
		check({ 11, 11, 11 }, { 83, 83, 83 }, { 1, 1, 1 })
		check({ 10, 11, 12, 12 }, { 120, 80, 25, 25 }, { 1, 2, 3, 3 })
		check({ 10, 11, 17, 17 }, { 120, 80, 0, 0 }, { 1, 2, 3, 3 })
		check({ 11 }, { 0 }, { 1 })
		local rows = check({ 11, 11 }, { 100, 100 }, { 1, 1 })
		rows[2].incompleteReason = "TIMEOUT"
		local _, finisher = VerdictEngine.PodiumAward("FRIENDLY_SERIES", rows, 1, bonuses)
		local _, dnf = VerdictEngine.PodiumAward("FRIENDLY_SERIES", rows, 2, bonuses)
		assert(finisher == 120 and dnf == 0, "timeout shared a podium slot")
		return "shared places, integer shares, cutoff, eligibility and mode isolation"
	end,
})
table.insert(tests, {
	name = "Test_46_SprintBotPace",
	fn = function()
		local ai = ActiveProfile.aiBotController
		local cfg: BotController.BotConfig = {
			skillTier = ai.botSkillTiers.rookie,
			enableRubberBand = true,
			minSpeedFloorNorm = ai.minSpeedFloorNorm,
			velocitySmoothingTauSec = ai.velocitySmoothingTauSec,
			rubberBandProportionalGainKp = ai.rubberBandProportionalGainKp,
		}
		local st = BotController.NewState(1, 123)
		assert(
			BotController.AssistSprint(st, 0.4, -0.1, 1, 0.1, cfg) == 0.4,
			"leader got free speed"
		)
		local assisted = BotController.AssistSprint(st, 0.4, 0.05, 1, 0.1, cfg)
		assert(assisted > 0.4 and assisted < 0.41, "catch-up copied rival speed")
		cfg.enableRubberBand = false
		assert(BotController.AssistSprint(st, 0.4, 0.2, 1, 0.1, cfg) == 0.4, "ranked assist")
		cfg.enableRubberBand = true
		local report: { string } = {}
		local baseline: { number } = {}
		for _, fps in { 30, 60, 144 } do
			local prev = math.huge
			for idx, tier in { "rookie", "pro", "champion" } do
				cfg.skillTier = ai.botSkillTiers[tier]
				local track = buildEv00SprintConfig(false)
				local input = buildEv00RendaConfig()
				local r = RendaPhysics.NewState(track.launchBurstNorm)
				local bot = BotController.NewState(r.speedNorm, 0x1634FAD7)
				local runner = SprintKinematics.NewRunnerState()
				local dt = 1 / fps
				for tick = 1, 25 * fps do
					local pulse = BotController.StepSkillPulse(bot, dt, cfg, true)
					if pulse ~= GameTypes.ACTION_NONE then
						RendaPhysics.ApplyInputPulse(r, pulse, input, 1)
					end
					local leader = math.min(1, tick * dt / 10)
					local gap = if leader < 1 then leader - runner.posNorm else 0
					local v = BotController.AssistSprint(bot, r.speedNorm, gap, 0.7, dt, cfg)
					r.speedNorm = v
					local endSpeed = RendaPhysics.Step(r, dt, input, 0)
					SprintKinematics.StepRunner(runner, v, endSpeed, leader, dt, track, true)
					if runner.finished then
						break
					end
				end
				local finish = runner.finishTimeSec or 25
				assert(finish < prev and finish < 25, tier .. " tier order")
				if fps == 30 then
					baseline[idx] = finish
				end
				assert(
					math.abs(finish - baseline[idx]) < 0.15,
					"frame drift " .. finish .. " vs " .. baseline[idx]
				)
				prev = finish
				table.insert(report, string.format("%.2f", finish))
			end
		end
		return table.concat(report, " / ")
	end,
})
-- selene: allow(incorrect_standard_library_use)
local Trial = require("../../src/shared/MathCore/TimingTrial")
local function timingSpec(id: string): Trial.Params
	for _, ev in ActiveProfile.stagesOrEvents do
		if ev.id == id then
			return ev.parameters :: Trial.Params
		end
	end
	error("Missing timing pack")
end
table.insert(tests, {
	name = "TrialFeedback_Authoritative",
	fn = function()
		local hParams = timingSpec("ev08_hyper_hurdle")
		for _, offset in { -0.341, -0.34, -0.105, 0.105, 0.34, 0.341 } do
			local lane = Trial.New(hParams, {})
			local at = 1.17 + offset
			assert((Trial.Cue(lane, at) == "JUMP") == (math.abs(offset) <= 0.34), "jump cue window")
			assert(Trial.Press(lane, at, GameTypes.ACTION_CENTER))
			assert(
				(lane.feedback == "PERFECT") == (math.abs(offset) <= 0.105),
				"perfect timing boundary"
			)
			assert(lane.hits == (if math.abs(offset) <= 0.34 then 1 else 0), "hurdle hit window")
		end
		local p = timingSpec("ev07_reflex_sniper")
		local hold = Trial.New(p, { "HOLD", "LEFT" })
		Trial.Step(hold, hold.at + p.window + 0.001)
		assert(
			hold.feedback == "SAFE" and hold.combo == 0 and not hold.spent,
			"hold should remain safe at zero combo"
		)
		assert(Trial.Cue(hold, hold.at - 0.1) == "READY", "missing ready cue after hold")
		local early = Trial.New(p, { "LEFT" })
		assert(not Trial.Press(early, early.at - 0.1, GameTypes.ACTION_LEFT), "accepted early shot")
		assert(
			not Trial.Press(early, early.at + 0.1, GameTypes.ACTION_LEFT),
			"accepted shot before reload"
		)
		assert(Trial.Press(early, early.at + 0.42, GameTypes.ACTION_LEFT))
		local s = Trial.New(p, { "LEFT", "HOLD", "RIGHT", "RIGHT" })
		assert(Trial.Receipt(s) == "", "no result before play")
		Trial.Press(s, s.at + 0.2, GameTypes.ACTION_LEFT)
		local first = Trial.Receipt(s)
		assert(first == "1:PERFECT:1300:1", "first shot points")
		Trial.Step(s, s.at + p.window + 0.01)
		assert(Trial.Receipt(s) == first, "no replay on target change")
		Trial.Press(s, s.at + 0.3, GameTypes.ACTION_RIGHT)
		assert(Trial.Receipt(s) == "2:TRAP:-600:0" and s.points == 700, "actual penalty")
		Trial.Step(s, 3 * p.interval + p.window + 0.02)
		assert(Trial.Receipt(s) == "3:MISS:0:0", "timeout")
		Trial.Step(s, 4 * p.interval + p.window + 0.02)
		assert(Trial.Receipt(s) == "4:MISS:0:0", "distinct consecutive misses")
		local h = Trial.New(timingSpec("ev08_hyper_hurdle"), {})
		Trial.Press(h, 0.1, GameTypes.ACTION_CENTER)
		assert(Trial.Receipt(h) == "1:EARLY:65:0", "early jump feedback")
		Trial.Step(h, h.at)
		assert(Trial.Receipt(h) == "1:EARLY:65:0" and h.penalty == h.p.missPenalty, "penalty once")
		return "timing, misses, score deltas, no duplicate feedback"
	end,
})
table.insert(tests, {
	name = "Rematch_EligibleVotes",
	fn = function()
		local can = QueueManager.CanRetry
		local mode = "FRIENDLY_SERIES"
		assert(can("JUDGING", mode, 5, 5, true, 1, false), "final click")
		assert(not can("JUDGING", mode, 5, 4, true, 1, false), "old round")
		assert(not can("JUDGING", mode, 5, 5, true, 1, true), "duplicate")
		assert(not can("JUDGING", mode, 5, 5, true, nil, false), "bystander")
		assert(not can("JUDGING", mode, 4, 4, false, 1, false), "mid cup")
		assert(not can("ACTIVE", mode, 5, 5, true, 1, false), "too early")
		assert(not can("JUDGING", "KNOCKOUT_TOURNAMENT", 5, 5, true, 1, false), "knockout")
		local eligible: { [number]: number } = { [10] = 1, [20] = 2 }
		local pending: { [number]: any } = { [10] = true, [30] = true }
		local status = QueueManager.RetryStatus(eligible, pending)
		assert(
			status.total == 2
				and status.ready == 1
				and status.votes["10"]
				and not status.votes["30"],
			"connected votes"
		)
		eligible[10] = nil
		status = QueueManager.RetryStatus(eligible, pending)
		assert(status.total == 1 and status.ready == 0, "departures")
		return "stale, duplicate, spectator, knockout and disconnected"
	end,
})
table.insert(tests, {
	name = "FriendlyCup_PersonalResults",
	fn = function()
		-- selene: allow(incorrect_standard_library_use)
		local cup = require("../../src/shared/MathCore/FriendlySeries")
		-- selene: allow(incorrect_standard_library_use)
		local summary = require("../../src/shared/MathCore/CupSummary")
		-- selene: allow(incorrect_standard_library_use)
		local translator = require("../../src/shared/MathCore/LocaleText")
		local ko = translator("ko-KR")
		local en = translator("en")
		local state = cup.New({
			{ userId = 1, displayName = "A" },
			{ userId = 2, displayName = "B" },
			{ userId = 3, displayName = "C" },
		})
		local route = { "A", "B" }
		local first = cup.Finish(state, false, {
			{ laneIndex = 1, scoreValue = 1 },
			{ laneIndex = 2, scoreValue = 2 },
			{
				laneIndex = 3,
				scoreValue = 2,
			},
		}, route)
		assert(
			first.rows[2].eventPlace == 2
				and first.rows[3].eventPlace == 2
				and first.rows[3].gained == 1.5,
			"shared event place"
		)
		local hint = summary.Render(first, "3", "2s", ko).hint
		assert(
			hint:find("1.5점", 1, true) and hint:find("이번 종목 2위", 1, true),
			"fractional gap"
		)
		assert(cup.Advance(state, 2), "next")
		local last = cup.Finish(state, true, {
			{ laneIndex = 1, scoreValue = 1 },
			{ laneIndex = 2, scoreValue = 2 },
			{
				laneIndex = 3,
				scoreValue = 3,
			},
		}, route)
		local winner = summary.Render(last, "3", "3", ko)
		assert(
			winner.winner
				and winner.title == "역전 우승!"
				and winner.hint:find("1단계 상승", 1, true),
			"come from behind"
		)
		assert(summary.Render(last, "1", "1", en).hint:find("DOWN 1", 1, true), "lost lead")
		local tie = cup.Finish(
			cup.New({ { userId = 1, displayName = "A" }, { userId = 2, displayName = "B" } }),
			true,
			{ { laneIndex = 1, scoreValue = 1 }, { laneIndex = 2, scoreValue = 1 } },
			{ "A" }
		)
		assert(summary.Render(tie, "2", "1", en).title == "SHARED VICTORY", "shared win")
		local empty = cup.Finish(cup.New({ { userId = 1, displayName = "A" } }), false, {}, { "A" })
		assert(summary.Render(empty, "1", nil, en).title == "NO FINISHERS", "no finishers")
		return "event ties, half-points, rank changes and final win"
	end,
})

table.insert(tests, {
	name = "TimingTrials_Hurdles",
	fn = function()
		local p = timingSpec("ev08_hyper_hurdle")
		local function run(offset: number)
			local s = Trial.New(p, {})
			for i = 1, p.count do
				local t = s.at - p.jumpLead + offset
				local before = Trial.Progress(s, t)
				assert(not Trial.Press(s, t, GameTypes.ACTION_LEFT), "direction cannot jump")
				assert(Trial.Press(s, t, GameTypes.ACTION_CENTER), "first jump")
				assert(not Trial.Press(s, t + 0.01, GameTypes.ACTION_CENTER), "one attempt")
				local crossing = s.at
				Trial.Step(s, crossing)
				assert(
					Trial.Progress(s, crossing) >= before and s.index == i + 1,
					"continuous gate crossing"
				)
			end
			Trial.Step(s, s.at + 0.01)
			return s
		end
		local perfect = run(0)
		local ok = run(p.window * 0.85)
		local early = run(-p.window - 0.05)
		local late = run(p.window + 0.01)
		assert(
			Trial.Complete(perfect) and Trial.Complete(ok) and perfect.score < ok.score,
			"jump precision"
		)
		assert(
			early.score > ok.score and late.score == early.score and not Trial.Complete(early),
			"miss penalty"
		)
		local idle = Trial.New(p, {})
		Trial.Step(idle, 100)
		assert(idle.done and idle.hits == 0 and not Trial.Complete(idle), "no AFK hurdle payout")
		return string.format(
			"best %.2f, clears %.2f, DNF %.2f",
			perfect.score,
			ok.score,
			early.score
		)
	end,
})
table.insert(tests, {
	name = "TimingTrials_ReflexRange",
	fn = function()
		local p = timingSpec("ev07_reflex_sniper")
		local seed = 870
		local function draw(n: number): number
			seed = seed * 48271 % 2147483647
			return seed % n + 1
		end
		for _ = 1, 100 do
			local deck = Trial.Deck(p.count, draw)
			local s = Trial.New(p, deck)
			local one = Trial.New(p, deck)
			local traps = Trial.New(p, deck)
			local shots = 0
			assert(deck[1] ~= "HOLD" and deck[p.count] ~= "HOLD", "open and close on targets")
			for i, cue in deck do
				local t = i * p.interval + 0.25
				local mask = if cue == "LEFT" then GameTypes.ACTION_LEFT else GameTypes.ACTION_RIGHT
				for _, lane in { s, one, traps } do
					Trial.Step(lane, t)
				end
				assert(Trial.Cue(s, t) == cue, "shared cue")
				if cue ~= "HOLD" then
					shots += 1
					assert(
						Trial.Press(s, t, mask) and not Trial.Press(s, t + 0.1, mask),
						"single shot"
					)
				end
				Trial.Press(one, t, GameTypes.ACTION_LEFT)
				Trial.Press(traps, t, mask)
			end
			for _, lane in { s, one, traps } do
				Trial.Step(lane, 100)
			end
			assert(
				shots == p.count - 2 and Trial.Complete(s) and s.score == Trial.MaxPoints(p),
				"perfect deck"
			)
			assert(not Trial.Complete(one) and traps.score < s.score, "one side & trap penalties")
			assert(not Trial.Press(s, 100, GameTypes.ACTION_LEFT), "locked result")
		end
		local spam = Trial.New(p, Trial.Deck(p.count, draw))
		for i = 1, 400 do
			local t = i * 0.05
			Trial.Step(spam, t)
			Trial.Press(
				spam,
				t,
				if i % 2 == 0 then GameTypes.ACTION_LEFT else GameTypes.ACTION_RIGHT
			)
		end
		assert(not Trial.Complete(spam) and spam.hits == 0, "spray cannot score")
		return "100 decks, traps, duplicates and spam"
	end,
})
table.insert(tests, {
	name = "TimingTrials_Controls",
	fn = function()
		local c: Visibility.UIContext = {
			phase = "ACTIVE",
			isInHeat = true,
			isEliminatedInKnockout = false,
			isTournamentActive = false,
			hasActiveLanes = true,
			modeId = "FRIENDLY_SERIES",
			isQueued = false,
			activeDrawer = "NONE",
			eventId = "ev08_hyper_hurdle",
			gliderPhase = nil,
		}
		local h = Visibility.Resolve(c)
		assert(h.raceCenterPad and not h.raceInputPads and not h.raceCadenceMeter, "jump only")
		c.eventId = "ev07_reflex_sniper"
		local r = Visibility.Resolve(c)
		assert(
			not r.raceCenterPad and r.raceInputPads and not r.raceCadenceMeter,
			"shoot left or right"
		)
		c.isInHeat = false
		local other = Visibility.Resolve(c)
		assert(not other.raceCenterPad and not other.raceInputPads, "no spectator control")
		return "hurdles, range and bystander controls"
	end,
})

table.insert(tests, {
	name = "EventPlaylist_SelectionAndProgression",
	fn = function()
		-- selene: allow(incorrect_standard_library_use)
		local playlists = require("../../src/shared/MathCore/EventPlaylist")
		-- selene: allow(incorrect_standard_library_use)
		local cup = require("../../src/shared/MathCore/FriendlySeries")
		local ids: { string } = {}
		for i = 1, 15 do
			table.insert(ids, "event" .. i)
		end
		local spec: playlists.Spec = {
			selection = "RANDOM",
			pool = {},
			exclude = { "event3" },
			eventCount = 5,
			avoidRecent = true,
		}
		local previous: { string } = {}
		local seed = 314
		local function draw(max: number): number
			seed = seed * 48271 % 2147483647
			return 1 + seed % max
		end
		for _ = 1, 100 do
			local route = playlists.Build(spec, ids, previous, draw)
			assert(#route == 5 and not table.find(route, "event3"), "five eligible events")
			local state =
				cup.New({ { userId = 1, displayName = "A" }, { userId = 2, displayName = "B" } })
			for i, id in route do
				assert(
					table.find(route, id) == i and not table.find(previous, id),
					"unique and fresh"
				)
				local result = cup.Finish(
					state,
					i % 2 == 0,
					{ { laneIndex = 1, scoreValue = 1 }, { laneIndex = 2, scoreValue = 2 } },
					route
				)
				assert(
					result.nextEvent == route[i + 1] and result.total == 5 and result.index == i,
					"round metadata"
				)
				assert(cup.Advance(state, #route) == (i < 5), "advance exactly five")
				if i == 5 then
					assert(
						result.rows[1].id == "1" and result.rows[1].points == 8,
						"mixed score directions"
					)
				end
			end
			previous = route
		end
		spec.pool = { "event2", "event2", "event3", "disabled", "event1" }
		spec.selection = "FIXED"
		local short = playlists.Build(spec, ids, previous, draw)
		assert(
			table.concat(short, ",") == "event2,event1",
			"deduplicate, filter disabled, preserve order"
		)
		spec.selection = "RANDOM"
		assert(playlists.Build(spec, ids, short, draw)[1] ~= short[1], "change opener on rematch")
		spec.pool = { "event3" }
		assert(
			not pcall(playlists.Build, spec, ids, previous, draw),
			"no fallback into excluded events"
		)
		return "100 rematches, 500 scored rounds"
	end,
})

table.insert(tests, {
	name = "Test_47_FriendlySeries",
	fn = function()
		-- selene: allow(incorrect_standard_library_use)
		local cup = require("../../src/shared/MathCore/FriendlySeries")
		local live = SprintStanding
		-- selene: allow(incorrect_standard_library_use)
		local translator = require("../../src/shared/MathCore/LocaleText")
		local ko = translator("ko-KR")
		assert(
			ko("FIRST RUN") == "첫 달리기"
				and translator("KO_kr")("Next: A") == "다음은 왼쪽 A",
			"Korean locale"
		)
		assert(
			translator("en-us")("FIRST RUN") == "FIRST RUN"
				and translator("fr")("GO!") == "GO!"
				and ko("unknown") == "unknown",
			"fallback"
		)
		assert(
			live.update(live.new(), { 1, 2 }, { 0.25, 0.5 }, 1, 100, 1, ko)
				== "#2/2   25.0m 앞에 1위",
			"translated standings"
		)
		local st = live.new()
		local lanes = { 1, 2 }
		assert(live.update(st, lanes, { 0.2, 0.3 }, 1, 100, 0) == "#2/2   10.0m TO #1", "gap")
		live.update(st, lanes, { 0.4, 0.35 }, 1, 100, 1)
		assert(
			live.update(st, lanes, { 0.5, 0.4 }, 1, 100, 1.2) == "#1/2   OVERTAKE!",
			"stable pass"
		)
		assert(live.update(st, { 1 }, { 0.7 }, 1, 100, 2) == "SOLO RUN", "clear departed rival")
		assert(live.update(live.new(), { 1 }, { 0.7 }, 1, 100, 2) == nil, "solo")
		assert(live.update(st, lanes, { 1, 1 }, 1, 100, 3) == "FINISH", "await verdict")
		local q = QueueManager.New(8)
		assert(QueueManager.JoinQueue(q, 1, "FRIENDLY_SERIES"))
		assert(QueueManager.JoinQueue(q, 2, "CASUAL_HEAT"))
		assert(
			#QueueManager.DequeueMatchBatch(q, "FRIENDLY_SERIES", 8) == 1
				and QueueManager.GetQueueCounts(q).CASUAL_HEAT == 1,
			"queue isolation"
		)
		local party = QueueManager.New(8)
		local room = QueueManager.CreateRoom(party, 10)
		assert(QueueManager.JoinRoom(party, 11, room.roomCode :: string).success, "party setup")
		assert(QueueManager.JoinQueue(party, 10, "FRIENDLY_SERIES"))
		assert(
			#QueueManager.DequeueMatchBatch(party, "FRIENDLY_SERIES", 8) == 2,
			"party enters together"
		)
		assert(QueueManager.JoinQueue(party, 11, "FRIENDLY_SERIES", true))
		assert(
			not party.playerQueuedMode[10] and party.playerQueuedMode[11] == "FRIENDLY_SERIES",
			"only the rematch voter enters"
		)
		local state = cup.New({
			{ userId = 1, displayName = "A" },
			{ userId = 2, displayName = "B" },
			{ userId = 3, displayName = "C" },
		})
		local rotation = { "sprint", "glide", "tower" }
		assert(not cup.Advance(state, 3), "premature advance")
		local scores = {
			{ laneIndex = 1, scoreValue = 11 },
			{ laneIndex = 2, scoreValue = 12 },
			{ laneIndex = 3, scoreValue = 13 },
		}
		assert(cup.Finish(state, false, scores, rotation).rows[1].id == "1", "sprint leader")
		assert(not pcall(cup.Finish, state, false, scores, rotation), "duplicate round")
		cup.Withdraw(state, 2)
		assert(
			not cup.IsActive(state, 2) and not cup.IsActive(state, 99) and cup.IsActive(state, 3),
			"rejoin cannot reclaim live lane"
		)
		local fresh = cup.New({ { userId = 2, displayName = "B" } })
		assert(cup.IsActive(fresh, 2), "rejoin can enter new cup")
		assert(cup.Advance(state, 3))
		assert(
			cup.Finish(
				state,
				true,
				{ { laneIndex = 1, scoreValue = 91 }, { laneIndex = 2, scoreValue = 98 } },
				rotation
			).rows[2].id == "3",
			"lane reassignment"
		)
		assert(cup.Advance(state, 3))
		local finalScores: { any } = {
			{ laneIndex = 1, scoreValue = 13, incompleteReason = "TIMEOUT" },
			{ laneIndex = 2, scoreValue = 10 },
		}
		local result = cup.Finish(state, false, finalScores, rotation)
		assert(
			result.rows[1].id == "3"
				and result.rows[1].climb == 1
				and result.rows[2].gained == 0
				and not cup.Advance(state, 3),
			"final comeback"
		)
		local roster = { "A", "B", "C", "D" }
		local sprint: cup.Round = {
			higherWins = false,
			results = {
				{ id = "A", score = 11 },
				{ id = "B", score = 12 },
				{ id = "C", score = 13 },
				{
					id = "D",
					score = 10,
				},
			},
		}
		local glide: cup.Round = {
			higherWins = true,
			results = { { id = "A", score = 90 }, { id = "B", score = 100 }, { id = "C" } },
		}
		local smash: cup.Round = {
			higherWins = false,
			results = {
				{ id = "B", score = 17 },
				{ id = "A", score = 17 },
				{ id = "C", score = 18 },
			},
		}
		local events = { sprint, glide, smash }
		for i = 1, 3 do
			for j = 1, 3 do
				if i == j then
					continue
				end
				local board = cup.Score(
					roster,
					{ events[i], events[j], events[6 - i - j] },
					{ D = true }
				)
				assert(
					#board == 3 and board[1].points == 9.5 and board[2].points == 9.5,
					"order or tie bias"
				)
				assert(
					board[1].place == 1
						and board[2].place == 1
						and board[3].place == 3
						and board[3].points == 3,
					"withdrawal or DNF"
				)
			end
		end
		assert(#cup.Score(roster, {}, {}) == 0, "no winner without finish")
		for _, id in { "A", "late" } do
			local bad: cup.Round = {
				higherWins = false,
				results = {
					{ id = "A", score = 1 },
					{ id = id, score = 2 },
				},
			}
			assert(not pcall(cup.Score, roster, { bad }, {}), "invalid roster accepted")
		end
		return "Queue isolation, rematch consent, comeback, DNF, ties, withdrawals, 6 orders"
	end,
})
table.insert(tests, {
	name = "Audit_F002_RetryConsent_PreExistingAPI",
	fn = function()
		local q = QueueManager.New(8)
		local room = QueueManager.CreateRoom(q, 1)
		assert(QueueManager.JoinRoom(q, 2, room.roomCode :: string).success, "retry room setup")
		assert(QueueManager.JoinQueue(q, 2, "CASUAL_HEAT", true), "member retry rejected")
		assert(q.playerQueuedMode[1] == nil, "member retry enrolled the leader")
		return "non-leader opt in"
	end,
})

-- Execute all test suites in deterministic order
table.insert(tests, {
	name = "Review_DisconnectedLeader",
	fn = function()
		local entrants: { TournamentBracket.Contestant } = {}
		local results: { TournamentBracket.RoundResultEntry } = {}
		for i = 1, 4 do
			local id = tostring(i)
			table.insert(entrants, {
				id = id,
				userId = i,
				displayName = id,
				archetypeId = "archetype_allrounder",
				isBot = false,
			})
			table.insert(results, { contestantId = id, laneIndex = i, scoreValue = 10 + i })
		end
		local bracket = TournamentBracket.New(entrants, { 4, 2 })
		TournamentBracket.HandlePlayerDisconnect(bracket, 1)
		local result = TournamentBracket.ResolveRound(bracket, results, 40, "lower_is_better")
		assert(
			#result.advancing == 2 and result.advancing[2].id == "3",
			"disconnected leader consumed an advancing slot"
		)
		return "stale lane cannot consume cutoff"
	end,
})
table.insert(tests, {
	name = "Review_GrantBeforeClaim",
	fn = function()
		local p = ProfileMigration.CreateTemplate()
		local function reject(_: number): number
			return 0
		end
		local calls = 0
		local function pay(amount: number): number
			calls += 1
			return amount
		end
		local q = "finish_heats_3"
		DailyRetention.IncrementQuestProgress(p, q, 3, 20)
		assert(
			not DailyRetention.TryClaimQuest(p, q, nil, reject).success,
			"rejected payout succeeded"
		)
		assert(not p.dailyQuests[q].claimed, "unpaid quest marked claimed")
		assert(DailyRetention.TryClaimQuest(p, q, nil, pay).success, "retry payout failed")
		assert(
			not DailyRetention.TryClaimQuest(p, q, nil, pay).success and calls == 1,
			"duplicate quest payout"
		)
		assert(
			not DailyRetention.EvaluateLoginStreak(p, 20, nil, reject).claimed,
			"unpaid streak marked claimed"
		)
		assert(p.lastLoginUtcDay ~= 20, "denied payout advanced login day")
		assert(
			DailyRetention.EvaluateLoginStreak(p, 20, nil, pay).claimed and calls == 2,
			"login retry did not pay exactly once"
		)
		DailyRetention.EnsureDailyQuestsForDay(p, 21)
		assert(
			not DailyRetention.TryClaimQuest(p, q, nil, pay).success and calls == 2,
			"prior quest survived daily reset"
		)
		return "denial, retry, duplicate, UTC rollover"
	end,
})
table.insert(tests, {
	name = "Review_FriendlyParity",
	fn = function()
		for _, a in ActiveProfile.archetypes do
			local b = ArchetypePassives.BuildLaneBundle(
				a.id,
				false,
				buildEv00RendaConfig(),
				buildEv00SprintConfig(true),
				{ maxDragReliefPct = 12 },
				"FRIENDLY_SERIES"
			)
			assert(
				not b.runtime.isCasualActive and b.sprintCfg.archetypeSpeedMult == 1,
				"friendly speed bonus"
			)
			assert(
				b.sprintCfg.lagAssistEnabled and b.comboCfg.maxDragReliefPct == 12,
				"friendly catch-up or drag changed"
			)
		end
		assert(ArchetypePassives.AllowsPassives("CASUAL_HEAT"))
		assert(ArchetypePassives.AllowsPassives("KNOCKOUT_TOURNAMENT"))
		assert(not ArchetypePassives.AllowsPassives("RANKED_TIMETRIAL"), "ranked passives enabled")
		return "per-mode policy"
	end,
})
table.insert(tests, {
	name = "Review_ReceiptAndInput",
	fn = function()
		local s = Trial.New(timingSpec("ev07_reflex_sniper"), { "LEFT", "RIGHT" })
		assert(Trial.Press(s, s.at + 0.2, GameTypes.ACTION_RIGHT))
		assert(Trial.Receipt(s) == "1:WRONG:0:0", "wrong direction receipt")
		Trial.Step(s, 2 * s.p.interval + s.p.window + 0.01)
		assert(Trial.Receipt(s) == "2:MISS:0:0", "timeout receipt")
		local accept = NetworkSchema.AcceptPulse
		assert(accept(GameTypes.ACTION_LEFT, 0, 255, 5, 5))
		assert(not accept(GameTypes.ACTION_LEFT, 0, 0, 5, 5), "accepted duplicate sequence")
		assert(not accept(GameTypes.ACTION_LEFT, 1, nil, 4, 5), "accepted previous round")
		assert(not accept(255, 1, nil, 5, 5), "accepted unknown action")
		assert(ProfileMigration.CanMigrate({ SchemaVersion = 3 }))
		assert(not ProfileMigration.CanMigrate({ SchemaVersion = 999 }), "accepted future profile")
		return "typed receipts, rollover, stale round, future data"
	end,
})

table.insert(tests, {
	name = "Review_IndependentTickets",
	fn = function()
		local q = QueueManager.New(8)
		local code = QueueManager.CreateRoom(q, 10).roomCode :: string
		assert(QueueManager.JoinRoom(q, 11, code).success, "individual ticket party setup")
		assert(QueueManager.JoinQueue(q, 10, "CASUAL_HEAT", true))
		assert(QueueManager.JoinQueue(q, 11, "CASUAL_HEAT", true))
		assert(QueueManager.LeaveQueue(q, 10))
		assert(q.playerQueuedMode[11] == "CASUAL_HEAT", "lost independent retry")
		assert(QueueManager.JoinQueue(q, 10, "CASUAL_HEAT", true))
		assert(QueueManager.JoinRoom(q, 12, code).success, "late party join rejected")
		assert(q.playerQueuedMode[12] == nil, "auto-joined private retry")
		assert(
			#QueueManager.DequeueMatchBatch(q, "CASUAL_HEAT", 8) == 2,
			"independent ticket count"
		)
		assert(next(q.individualRetryByUser) == nil, "stale retry after dequeue")
		assert(QueueManager.JoinQueue(q, 10, "CASUAL_HEAT"))
		assert(#q.queues.CASUAL_HEAT == 3, "party entry omitted member")
		assert(QueueManager.LeaveQueue(q, 10))
		assert(#q.queues.CASUAL_HEAT == 0, "party withdrawal left tickets")
		return "independent retries, late join, dequeue, normal party leave"
	end,
})
table.insert(tests, {
	name = "Review_FullQueueRoomSwitch",
	fn = function()
		local q = QueueManager.New(2)
		local goal = QueueManager.CreateRoom(q, 1).roomCode :: string
		local old = QueueManager.CreateRoom(q, 3).roomCode :: string
		assert(QueueManager.JoinQueue(q, 1, "CASUAL_HEAT"))
		assert(QueueManager.JoinQueue(q, 2, "CASUAL_HEAT"))
		assert(QueueManager.JoinQueue(q, 3, "RANKED_TIMETRIAL"))
		local res = QueueManager.JoinRoom(q, 3, goal)
		assert(not res.success and res.reason == "QUEUE_FULL", "accepted split party")
		assert(
			q.playerRoomCode[3] == old and q.playerQueuedMode[3] == "RANKED_TIMETRIAL",
			"failed switch changed original room or ticket"
		)
		assert(QueueManager.JoinRoom(q, 2, goal).success, "failed to reuse existing ticket")
		assert(#q.queues.CASUAL_HEAT == 2, "queue size changed on ticket reuse")
		return "atomic full-queue rejection and existing ticket reuse"
	end,
})
table.insert(tests, {
	name = "Review_PaidThenPlay",
	fn = function()
		local caps: { [string]: number } = {}
		local balances: { [string]: number } = {}
		for _, cur in ipairs(ActiveProfile.economy.currencies) do
			caps[cur.id] = cur.maxGainPerMinuteSanityCap
			balances[cur.id] = cur.maxSoftCap
		end
		local sanity = SanityValidator.new(ActiveProfile.security.remoteRateLimitsPerSec, {
			rewardWhitelists = ActiveProfile.economy.rewardWhitelists,
			maxGainPerMinuteByCurrency = caps,
			maxSoftCapByCurrency = balances,
		})
		local prof = ProfileMigration.CreateTemplate()
		local history: { SanityValidator.CurrencyGrantRecord } =
			{ { timestampSec = 10, amount = 100 } }
		local function receipt()
			return ShopLedger.ProcessReceiptPure(
				prof,
				"paid_then_play",
				"dp_coins_mega",
				sanity,
				history,
				12
			)
		end
		assert(
			receipt().coinsGranted == 5000 and receipt().alreadyProcessed,
			"receipt amount or duplicate detection failed"
		)
		local after = sanity:ValidateCurrencyGrant(
			"match_completion",
			25,
			history,
			15,
			"soft_coin",
			prof.coins
		)
		assert(after.allowed, after.reason)
		assert(#history == 1 and history[1].amount == 100, "paid purchase changed gameplay history")
		assert(
			not sanity:ValidateCurrencyGrant(
				"match_completion",
				4950,
				history,
				15,
				"soft_coin",
				prof.coins
			).allowed,
			"gameplay cap bypassed after purchase"
		)
		return "receipt idempotent, normal payout allowed, gameplay cap retained"
	end,
})

table.insert(tests, {
	name = "Review_ChampionUnit",
	fn = function()
		local fmt = TournamentBracket.FormatChampionScore
		assert(fmt(14300, "pts") == "14300 PTS", "champion points")
		assert(fmt(20.25, "sec") == "20.25s", "champion seconds")
		assert(fmt(250, "m") == "250.0m", "champion meters")
		assert(fmt(75, "tons") == "75.00 tons", "champion fallback unit")
		return "final banner and server log units"
	end,
})

table.insert(tests, {
	name = "Review_FrameBudgetAndFinish",
	fn = function()
		for _, hz in { 30, 60, 120, 144 } do
			local steps = 0
			for frame = 1, hz * 10 do
				steps += BotController.CountSteps(frame / hz, 1 / hz)
			end
			assert(steps == 600, "bot ticks over ten seconds")
		end
		assert(BotController.CountSteps(1, 0.1) == 6, "maximum bot catch-up")
		local live = SprintStanding
		local active = { 1, 2 }
		local pos = { 1, 0.8 }
		local state = live.new()
		assert(
			live.update(state, active, pos, 1, 100, 1, nil, false) ~= "FINISH",
			"rounded position finished early"
		)
		assert(
			live.update(state, active, pos, 1, 100, 2, nil, true) == "FINISH",
			"missing confirmed finish"
		)
		assert(live.update(state, active, pos, 1, 100, 3) == "FINISH", "finish did not persist")
		return "60 bot ticks per second and authoritative finish even at rounded 1.0"
	end,
})

-- selene: allow(incorrect_standard_library_use)
local Policy = require("../../src/shared/MathCore/ModePolicy")
-- selene: allow(incorrect_standard_library_use)
local GP = require("../../src/shared/MathCore/GrandPrix")
-- selene: allow(incorrect_standard_library_use)
local SeriesGP = require("../../src/shared/MathCore/FriendlySeries")
table.insert(tests, {
	name = "ModePolicy_AllowList",
	fn = function()
		for _, mode in
			{
				"CASUAL_HEAT",
				"FRIENDLY_SERIES",
				"KNOCKOUT_TOURNAMENT",
				"GRAND_PRIX",
				"RANKED_TIMETRIAL",
				"UNKNOWN",
			}
		do
			local approved = mode == "FRIENDLY_SERIES" or mode == "CASUAL_HEAT"
			for _, final in { true, false } do
				local view = Visibility.Resolve({
					phase = "JUDGING",
					isInHeat = true,
					isEliminatedInKnockout = false,
					isTournamentActive = false,
					hasActiveLanes = true,
					modeId = mode,
					seriesFinal = final,
					isQueued = false,
					activeDrawer = "NONE",
					eventId = "slice_01_turbo_sprint",
				})
				assert(
					view.verdictRetry == (approved and (final or mode == "CASUAL_HEAT")),
					"retry UI " .. mode
				)
				assert(
					QueueManager.CanRetry("JUDGING", mode, 5, 5, final, 2, false)
						== (approved and final),
					"retry permission " .. mode
				)
			end
		end
		assert(
			not Policy.grantsRewards("GRAND_PRIX")
				and not Policy.needsBots("GRAND_PRIX", 1)
				and Policy.normalized("GRAND_PRIX"),
			"GP parity"
		)
		assert(
			not VerdictEngine.IsPodiumBonusEligible("GRAND_PRIX", "QUALIFIED", 4)
				and not VerdictEngine.CanClaimOfficialWorldRecord("GRAND_PRIX", true),
			"GP reward leak"
		)
		assert(
			Policy.level("GRAND_PRIX", 99) == ActiveProfile.session.grandPrix.level
				and not Policy.validRotation({}, {}),
			"GP rules"
		)
		return "UI, guards, records and economy"
	end,
})
table.insert(tests, {
	name = "GP_FieldLock",
	fn = function()
		local q = QueueManager.New(8)
		local room = QueueManager.CreateRoom(q, 1)
		assert(QueueManager.JoinRoom(q, 2, room.roomCode :: string).success, "party")
		for i = 1, 3 do
			assert(QueueManager.JoinQueue(q, i, "GRAND_PRIX"))
			assert(
				#q.queues.GRAND_PRIX == i and not QueueManager.CanTriggerInstantStart(q, i, nil),
				"automatic party or instant start"
			)
		end
		assert(
			not QueueManager.NextReady(q, nil)
				and #QueueManager.DequeueMatchBatch(q, "GRAND_PRIX") == 0,
			"underfilled"
		)
		assert(QueueManager.JoinQueue(q, 4, "GRAND_PRIX"))
		assert(QueueManager.NextReady(q, nil) == "GRAND_PRIX", "start")
		QueueManager.LeaveQueue(q, 2)
		assert(not QueueManager.NextReady(q, "GRAND_PRIX"), "stale countdown")
		assert(QueueManager.JoinQueue(q, 2, "GRAND_PRIX"))
		assert(#QueueManager.DequeueMatchBatch(q, "GRAND_PRIX") == 4, "dequeue")
		q.locked[2] = true
		assert(
			not QueueManager.JoinQueue(q, 1, "CASUAL_HEAT")
				and not QueueManager.JoinQueue(q, 2, "GRAND_PRIX"),
			"locked party"
		)
		return "minimum, manual entries, cancellation, lock"
	end,
})
table.insert(tests, {
	name = "GP_Settlement",
	fn = function()
		local rotation = ActiveProfile.session.grandPrix.rotation
		local participants, results = {}, {}
		for i = 1, 4 do
			participants[i] = { userId = i, displayName = "P" .. i }
			results[i] = { laneIndex = i, userId = i, scoreValue = 14.68, rankedValid = true }
		end
		local s = SeriesGP.New(participants)
		assert(
			GP.finish(s, false, { results[1] }, rotation).void and #s.rounds == 0,
			"partial batch"
		)
		results[4].rankedValid = false
		local first = GP.finish(s, false, results, rotation)
		assert(
			first.rows[1].points == 3 and #first.rows == 3 and first.disqualified["4"],
			"DQ and ties"
		)
		assert(GP.finish(s, false, results, rotation).void and #s.rounds == 1, "duplicate")
		SeriesGP.Withdraw(s, 3)
		assert(SeriesGP.Advance(s, #rotation), "withdrawal")
		local valid = { results[1], results[2] }
		for i = 2, #rotation do
			local board = GP.finish(s, false, valid, rotation)
			assert(
				board.rows[2].points == 3 + (i - 1) * 3.5
					and board.rows[2].place == 1
					and #board.unplaced == 2,
				"stable field"
			)
			if i == #rotation then
				assert(board.status == "FINAL" and #board.rows[1].history == 5, "final")
			else
				assert(SeriesGP.Advance(s, #rotation), "advance")
			end
		end
		return "adjudication, shared podium, departures and idempotence"
	end,
})

table.insert(tests, {
	name = "GP_QueuePriorityAndReview",
	fn = function()
		local q = QueueManager.New(8)
		assert(QueueManager.JoinQueue(q, 1, "GRAND_PRIX"))
		assert(QueueManager.JoinQueue(q, 2, "RANKED_TIMETRIAL"))
		assert(QueueManager.NextReady(q, nil) == "RANKED_TIMETRIAL", "GP blocked another queue")
		for i = 3, 5 do
			assert(QueueManager.JoinQueue(q, i, "GRAND_PRIX"))
		end
		assert(
			QueueManager.NextReady(q, "RANKED_TIMETRIAL") == "RANKED_TIMETRIAL",
			"countdown stolen"
		)
		assert(QueueManager.NextReady(q, nil) == "GRAND_PRIX", "lost oldest entrant priority")
		local view = Visibility.Resolve({
			phase = "LOBBY",
			isInHeat = false,
			isEliminatedInKnockout = false,
			isTournamentActive = false,
			hasActiveLanes = false,
			modeId = "GRAND_PRIX",
			seriesFinal = false,
			isQueued = false,
			activeDrawer = "NONE",
			eventId = "slice_01_turbo_sprint",
		})
		assert(
			not Visibility.Review(view, false, true).button
				and Visibility.Review(view, true, true).card,
			"review availability"
		)
		view.grandPrixJoin = false
		assert(not Visibility.Review(view, true, true).card, "review should close on queue")
		return "first ready queue, countdown preservation and read-only review"
	end,
})

local passed = 0
local failed = 0
for _, tc in ipairs(tests) do
	local ok, result = pcall(tc.fn)
	if ok then
		print(string.format("[PASS] %-42s -> %s", tc.name, tostring(result)))
		passed += 1
	else
		print(string.format("[FAIL] %-42s -> %s", tc.name, tostring(result)))
		failed += 1
	end
end

print(string.format("\nLune Test Summary: %d passed, %d failed.", passed, failed))
if failed > 0 then
	process.exit(1)
end
