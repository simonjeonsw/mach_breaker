--!strict
-- Server-Authoritative Anti-Macro Detector (Pure Luau — Headless Lune Testable)
-- Defeats 30Hz, 45Hz aliasing, and robotic constant-interval macros using:
--   1. Dual sliding-window frequency ceilings ([0.5s, 1.0s] <= 16 Hz)
--   2. Rolling 12-sample inter-press interval standard deviation entropy guard (< 4.0 ms)

export type AntiMacroConfig = {
	slidingWindowSec: { number },
	maxInputsPerSec: number,
	minIntervalStdDevMs: number,
	entropySampleSize: number,
	penaltyMult: number,
	entropyMinCheckHz: number?, -- defaults to 9.0 Hz
	jitterGracePulses: number?, -- sub-second 60Hz tick-coalescing / Wi-Fi burst allowance (default 0)
}

export type AntiMacroPlayerState = {
	timestamps: { number },
	intervalsMs: { number },
	lastPressSec: number?,
	violationsCount: number,
	rankedValid: boolean,
}

export type AntiMacroVerdict = {
	effectiveMult: number,
	isFlagged: boolean,
	reason: "OK" | "RATE_WINDOW_EXCEEDED" | "ROBOTIC_CADENCE_ENTROPY" | "NON_MONOTONIC_TIMESTAMP",
	rankedValid: boolean,
	observedRate1s: number,
	intervalStdDevMs: number?,
}

local AntiMacroDetector = {}
AntiMacroDetector.__index = AntiMacroDetector

export type AntiMacroDetectorInstance = typeof(setmetatable(
	{} :: {
		_config: AntiMacroConfig,
		_maxWindowSec: number,
		_players: { [number]: AntiMacroPlayerState },
	},
	AntiMacroDetector
))

function AntiMacroDetector.new(config: AntiMacroConfig): AntiMacroDetectorInstance
	local maxWin = 1.0
	for _, w in ipairs(config.slidingWindowSec) do
		if w > maxWin then
			maxWin = w
		end
	end

	return setmetatable({
		_config = config,
		_maxWindowSec = maxWin,
		_players = {} :: { [number]: AntiMacroPlayerState },
	}, AntiMacroDetector)
end

local function computeStdDev(samples: { number }): number
	local n = #samples
	if n < 2 then
		return 0
	end
	local sum = 0
	for _, v in ipairs(samples) do
		sum += v
	end
	local mean = sum / n
	local sqDiffSum = 0
	for _, v in ipairs(samples) do
		local d = v - mean
		sqDiffSum += d * d
	end
	return math.sqrt(sqDiffSum / n)
end

function AntiMacroDetector.ResetPlayer(self: AntiMacroDetectorInstance, playerId: number)
	self._players[playerId] = {
		timestamps = {},
		intervalsMs = {},
		lastPressSec = nil,
		violationsCount = 0,
		rankedValid = true,
	}
end

function AntiMacroDetector.ClearPlayer(self: AntiMacroDetectorInstance, playerId: number)
	self._players[playerId] = nil
end

function AntiMacroDetector.GetPlayerState(
	self: AntiMacroDetectorInstance,
	playerId: number
): AntiMacroPlayerState
	local state = self._players[playerId]
	if not state then
		self:ResetPlayer(playerId)
		state = self._players[playerId]
	end
	return state
end

function AntiMacroDetector.EvaluatePulse(
	self: AntiMacroDetectorInstance,
	playerId: number,
	serverNowSec: number,
	actionMask: number?
): AntiMacroVerdict
	local cfg = self._config
	local state = self:GetPlayerState(playerId)

	-- Fix #8: Skip rate-window & interval-entropy counting for ACTION_CENTER (0x20 / Space timing presses in Ev01/Ev02)
	-- so rapid L/R runners pressing Space never receive false-positive macro flags.
	if actionMask == 0x20 then
		return {
			effectiveMult = 1.0,
			isFlagged = false,
			reason = "OK",
			rankedValid = state.rankedValid,
			observedRate1s = #state.timestamps,
			intervalStdDevMs = nil,
		}
	end

	if state.lastPressSec ~= nil and serverNowSec < state.lastPressSec then
		state.violationsCount += 1
		state.rankedValid = false
		return {
			effectiveMult = cfg.penaltyMult,
			isFlagged = true,
			reason = "NON_MONOTONIC_TIMESTAMP",
			rankedValid = false,
			observedRate1s = 0,
			intervalStdDevMs = nil,
		}
	end

	if state.lastPressSec ~= nil then
		local intervalMs = (serverNowSec - state.lastPressSec) * 1000
		table.insert(state.intervalsMs, intervalMs)
		while #state.intervalsMs > cfg.entropySampleSize do
			table.remove(state.intervalsMs, 1)
		end
	end
	state.lastPressSec = serverNowSec

	-- Append timestamp and prune outside maximum window
	table.insert(state.timestamps, serverNowSec)
	local pruneBefore = serverNowSec - self._maxWindowSec - 1e-6
	while #state.timestamps > 0 and state.timestamps[1] < pruneBefore do
		table.remove(state.timestamps, 1)
	end

	-- 1. Evaluate all configured sliding windows (e.g. 0.5s & 1.0s)
	local rateViolation = false
	local observed1s = 0
	for _, winSec in ipairs(cfg.slidingWindowSec) do
		local cutoff = serverNowSec - winSec + 1e-6
		local count = 0
		for i = #state.timestamps, 1, -1 do
			if state.timestamps[i] >= cutoff then
				count += 1
			else
				break
			end
		end
		if math.abs(winSec - 1.0) < 0.01 then
			observed1s = count
		end
		local grace = if winSec < 0.99
			then math.max(0, math.floor(cfg.jitterGracePulses or 0))
			else 0
		local maxAllowed = math.floor(cfg.maxInputsPerSec * winSec + 1e-6) + grace
		if count > maxAllowed then
			rateViolation = true
		end
	end

	if observed1s == 0 then
		observed1s = #state.timestamps
	end

	-- 2. Evaluate rolling inter-press interval standard deviation entropy guard
	local stdDevMs: number? = nil
	local entropyViolation = false
	local minCheckHz = cfg.entropyMinCheckHz or 9.0
	if #state.intervalsMs >= cfg.entropySampleSize then
		local sd = computeStdDev(state.intervalsMs)
		stdDevMs = sd
		-- Compute mean rate over the sampled interval window
		local totalMs = 0
		for _, dtMs in ipairs(state.intervalsMs) do
			totalMs += dtMs
		end
		local sampleHz = if totalMs > 0 then (#state.intervalsMs * 1000) / totalMs else 999
		if sampleHz >= minCheckHz and sd < cfg.minIntervalStdDevMs then
			entropyViolation = true
		end
	end

	if rateViolation then
		state.violationsCount += 1
		state.rankedValid = false
		return {
			effectiveMult = cfg.penaltyMult,
			isFlagged = true,
			reason = "RATE_WINDOW_EXCEEDED",
			rankedValid = false,
			observedRate1s = observed1s,
			intervalStdDevMs = stdDevMs,
		}
	end

	if entropyViolation then
		state.violationsCount += 1
		state.rankedValid = false
		return {
			effectiveMult = cfg.penaltyMult,
			isFlagged = true,
			reason = "ROBOTIC_CADENCE_ENTROPY",
			rankedValid = false,
			observedRate1s = observed1s,
			intervalStdDevMs = stdDevMs,
		}
	end

	return {
		effectiveMult = 1.0,
		isFlagged = false,
		reason = "OK",
		rankedValid = state.rankedValid,
		observedRate1s = observed1s,
		intervalStdDevMs = stdDevMs,
	}
end

return AntiMacroDetector
