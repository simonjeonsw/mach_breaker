--!strict
-- Pure Full-Duration Compressed Ghost Replay Binary Codec & Linear Interpolator
-- Parameterized from ActiveProfile.ghostConfig (default 10 Hz x 25.0s = 250 samples = 500 bytes).
-- Backward-compatible decoding for legacy 300-byte (150-sample) Ghost buffers.
-- Zero Roblox Instance dependencies; 100% testable headlessly in Lune.

-- selene: allow(incorrect_standard_library_use)
local ActiveProfile = require("../Profiles/ActiveProfile")

local SAMPLE_HZ = ActiveProfile.ghostConfig.ghostSampleHz
local MAX_DURATION_SEC = ActiveProfile.ghostConfig.ghostMaxDurationSec
local SAMPLE_DT_SEC = 1 / SAMPLE_HZ
local MAX_SAMPLES = math.floor(SAMPLE_HZ * MAX_DURATION_SEC + 0.5) -- 250 samples
local GHOST_BYTES = MAX_SAMPLES * 2 -- 500 bytes exact
local LEGACY_GHOST_BYTES = 300 -- Backward-compatible 150-sample v1 buffer

local GhostCodec = {
	SAMPLE_HZ = SAMPLE_HZ,
	MAX_DURATION_SEC = MAX_DURATION_SEC,
	SAMPLE_DT_SEC = SAMPLE_DT_SEC,
	MAX_SAMPLES = MAX_SAMPLES,
	GHOST_BYTES = GHOST_BYTES,
	LEGACY_GHOST_BYTES = LEGACY_GHOST_BYTES,
}

local function clamp01(x: number): number
	if x ~= x then
		return 0
	end
	if x < 0 then
		return 0
	elseif x > 1 then
		return 1
	end
	return x
end

function GhostCodec.IsSupportedByteLength(byteLen: number): boolean
	return byteLen == GHOST_BYTES or byteLen == LEGACY_GHOST_BYTES
end

function GhostCodec.Encode(samples: { number }, overrideSampleCount: number?): buffer
	local sampleCount = overrideSampleCount or MAX_SAMPLES
	local byteLen = sampleCount * 2
	local buf = buffer.create(byteLen)
	local count = #samples
	local lastVal = if count > 0 then clamp01(samples[count]) else 0

	for i = 1, sampleCount do
		local rawVal = if i <= count then clamp01(samples[i]) else lastVal
		local q16 = math.floor(rawVal * 65535 + 0.5)
		buffer.writeu16(buf, (i - 1) * 2, q16)
	end

	return buf
end

function GhostCodec.Decode(buf: buffer): { number }
	local byteLen = buffer.len(buf)
	assert(
		GhostCodec.IsSupportedByteLength(byteLen),
		string.format(
			"Ghost buffer must be %d bytes (or legacy %d bytes), got %d",
			GHOST_BYTES,
			LEGACY_GHOST_BYTES,
			byteLen
		)
	)
	local sampleCount = byteLen // 2
	local out: { number } = table.create(sampleCount)
	for i = 1, sampleCount do
		out[i] = buffer.readu16(buf, (i - 1) * 2) / 65535
	end
	return out
end

-- Evaluates smooth linear-interpolated progressNorm in [0, 1] for any elapsedSec >= 0.
-- Supports both 500-byte (25s) and legacy 300-byte (15s) ghost buffers transparently.
function GhostCodec.EvaluateAt(buf: buffer, elapsedSec: number): number
	local byteLen = buffer.len(buf)
	assert(
		GhostCodec.IsSupportedByteLength(byteLen),
		string.format("Unsupported ghost buffer byte length: %d", byteLen)
	)
	local sampleCount = byteLen // 2
	if elapsedSec ~= elapsedSec or elapsedSec <= 0 then
		return buffer.readu16(buf, 0) / 65535
	end

	local floatIdx = elapsedSec * SAMPLE_HZ
	local idx0 = math.floor(floatIdx)
	if idx0 >= sampleCount - 1 then
		return buffer.readu16(buf, (sampleCount - 1) * 2) / 65535
	end

	local alpha = floatIdx - idx0
	local v0 = buffer.readu16(buf, idx0 * 2) / 65535
	local v1 = buffer.readu16(buf, (idx0 + 1) * 2) / 65535
	return v0 + (v1 - v0) * alpha
end

-- ASCII hex serialization for 100% DataStore / ProfileStore JSON-safe persistence
function GhostCodec.EncodeToHex(buf: buffer): string
	local byteLen = buffer.len(buf)
	assert(
		GhostCodec.IsSupportedByteLength(byteLen),
		string.format("Unsupported ghost buffer byte length: %d", byteLen)
	)
	local parts: { string } = table.create(byteLen)
	for i = 0, byteLen - 1 do
		parts[i + 1] = string.format("%02x", buffer.readu8(buf, i))
	end
	return table.concat(parts)
end

function GhostCodec.DecodeFromHex(hexStr: string): buffer?
	if type(hexStr) ~= "string" then
		return nil
	end
	local byteLen = #hexStr // 2
	if #hexStr % 2 ~= 0 or not GhostCodec.IsSupportedByteLength(byteLen) then
		return nil
	end
	local buf = buffer.create(byteLen)
	for i = 0, byteLen - 1 do
		local byteHex = string.sub(hexStr, i * 2 + 1, i * 2 + 2)
		local byteVal = tonumber(byteHex, 16)
		if byteVal == nil then
			return nil
		end
		buffer.writeu8(buf, i, byteVal)
	end
	return buf
end

return GhostCodec
