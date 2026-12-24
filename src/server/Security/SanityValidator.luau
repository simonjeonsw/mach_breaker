--!strict
-- Parameterized Server-Authoritative Rate Limiter, Payload Sanity & Economy Guard
-- Zero Roblox Instance dependencies; 100% testable headlessly in Lune.

export type BucketState = {
	tokens: number,
	lastRefill: number,
}

export type CurrencyGrantRecord = {
	timestampSec: number,
	amount: number,
}

export type EconomyPolicy = {
	rewardWhitelists: { string },
	maxGainPerMinuteByCurrency: { [string]: number },
	maxSoftCapByCurrency: { [string]: number }?,
}

export type CurrencyGrantValidation = {
	allowed: boolean,
	reason: string,
}

local SanityValidator = {}
SanityValidator.__index = SanityValidator

export type SanityValidatorInstance = typeof(setmetatable(
	{} :: {
		_limits: { [string]: number },
		_buckets: { [string]: BucketState },
		_whitelistSet: { [string]: boolean },
		_maxGainPerMin: { [string]: number },
		_maxSoftCap: { [string]: number },
	},
	SanityValidator
))

function SanityValidator.new(
	rateLimitsPerSec: { [string]: number },
	economyPolicy: EconomyPolicy?
): SanityValidatorInstance
	local whitelistSet: { [string]: boolean } = {}
	local maxGainPerMin: { [string]: number } = {}
	local maxSoftCap: { [string]: number } = {}

	if economyPolicy then
		for _, sourceId in ipairs(economyPolicy.rewardWhitelists) do
			whitelistSet[sourceId] = true
		end
		for currencyId, cap in pairs(economyPolicy.maxGainPerMinuteByCurrency) do
			maxGainPerMin[currencyId] = cap
		end
		if economyPolicy.maxSoftCapByCurrency then
			for currencyId, cap in pairs(economyPolicy.maxSoftCapByCurrency) do
				maxSoftCap[currencyId] = cap
			end
		end
	end

	local self = setmetatable({
		_limits = rateLimitsPerSec,
		_buckets = {} :: { [string]: BucketState },
		_whitelistSet = whitelistSet,
		_maxGainPerMin = maxGainPerMin,
		_maxSoftCap = maxSoftCap,
	}, SanityValidator)
	return self
end

function SanityValidator.IsFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

function SanityValidator:ConsumeRateLimit(
	playerId: number,
	remoteName: string,
	nowSec: number
): boolean
	if not SanityValidator.IsFiniteNumber(nowSec) then
		return false
	end

	local maxPerSec = self._limits[remoteName] or 10
	local key = tostring(playerId) .. ":" .. remoteName
	local bucket = self._buckets[key]

	if not bucket then
		self._buckets[key] = { tokens = maxPerSec - 1, lastRefill = nowSec }
		return true
	end

	local elapsed = math.max(0, nowSec - bucket.lastRefill)
	bucket.tokens = math.min(maxPerSec, bucket.tokens + elapsed * maxPerSec)
	bucket.lastRefill = nowSec

	if bucket.tokens >= 1 then
		bucket.tokens -= 1
		return true
	end
	return false
end

function SanityValidator:ValidateCurrencyGrant(
	sourceId: string,
	delta: any,
	playerHistory: { CurrencyGrantRecord },
	nowSec: number?,
	currencyId: string?,
	currentBalance: number?
): CurrencyGrantValidation
	if type(sourceId) ~= "string" or not self._whitelistSet[sourceId] then
		return { allowed = false, reason = "UNWHITELISTED_REWARD_SOURCE" }
	end

	if not SanityValidator.IsFiniteNumber(delta) then
		return { allowed = false, reason = "NON_FINITE_DELTA" }
	end

	local numericDelta = delta :: number
	if numericDelta <= 0 or math.floor(numericDelta) ~= numericDelta then
		return { allowed = false, reason = "NON_POSITIVE_OR_NON_INTEGER_DELTA" }
	end

	local targetCurrency = currencyId or "soft_coin"
	local perMinCap = self._maxGainPerMin[targetCurrency]
	local currentTime = nowSec or 0
	if not SanityValidator.IsFiniteNumber(currentTime) then
		return { allowed = false, reason = "NON_FINITE_TIMESTAMP" }
	end

	-- Fix #2 (TASK-040): Paid Robux DevProduct grants bypass the 60s gameplay per-minute cap
	-- (still strictly enforcing whitelist, finite positive integer, and maxSoftCap!)
	if perMinCap ~= nil and sourceId ~= "dev_product_purchase" then
		local windowStart = currentTime - 60.0
		local rollingTotal = 0
		for _, rec in ipairs(playerHistory) do
			if
				SanityValidator.IsFiniteNumber(rec.timestampSec)
				and SanityValidator.IsFiniteNumber(rec.amount)
				and rec.timestampSec >= windowStart
				and rec.timestampSec <= currentTime
				and rec.amount > 0
			then
				rollingTotal += rec.amount
			end
		end
		if rollingTotal + numericDelta > perMinCap then
			return { allowed = false, reason = "EXCEEDS_PER_MINUTE_SANITY_CAP" }
		end
	end

	local softCap = self._maxSoftCap[targetCurrency]
	if softCap ~= nil and currentBalance ~= nil then
		if not SanityValidator.IsFiniteNumber(currentBalance) then
			return { allowed = false, reason = "NON_FINITE_BALANCE" }
		end
		if currentBalance + numericDelta > softCap then
			return { allowed = false, reason = "EXCEEDS_SOFT_CAP" }
		end
	end

	return { allowed = true, reason = "OK" }
end

function SanityValidator:ClearPlayer(playerId: number)
	local prefix = tostring(playerId) .. ":"
	for key in pairs(self._buckets) do
		if string.sub(key, 1, #prefix) == prefix then
			self._buckets[key] = nil
		end
	end
end

return SanityValidator
