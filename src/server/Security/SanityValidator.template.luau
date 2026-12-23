-- Parameterized Server-Authoritative Rate Limiter & Payload Sanity Guard
export type BucketState = {
	tokens: number,
	lastRefill: number,
}

local SanityValidator = {}
SanityValidator.__index = SanityValidator

function SanityValidator.new(rateLimitsPerSec: { [string]: number })
	local self = setmetatable({}, SanityValidator)
	self._limits = rateLimitsPerSec
	self._buckets = {} :: { [string]: BucketState }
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

function SanityValidator:ClearPlayer(playerId: number)
	local prefix = tostring(playerId) .. ":"
	for key in pairs(self._buckets) do
		if string.sub(key, 1, #prefix) == prefix then
			self._buckets[key] = nil
		end
	end
end

return SanityValidator
