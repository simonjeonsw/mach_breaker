--!strict
-- Pure 300-Byte Compressed Ghost Replay Binary Codec & Linear Interpolator
-- 10 Hz sampling up to 15.0s = 150 samples x u16 progressNorm = 300 bytes exact binary buffer.
-- Zero Roblox Instance dependencies; 100% testable headlessly in Lune.

local SAMPLE_HZ = 10
local SAMPLE_DT_SEC = 1 / SAMPLE_HZ
local MAX_SAMPLES = 150
local GHOST_BYTES = MAX_SAMPLES * 2 -- 300 bytes exact

local GhostCodec = {
	SAMPLE_HZ = SAMPLE_HZ,
	SAMPLE_DT_SEC = SAMPLE_DT_SEC,
	MAX_SAMPLES = MAX_SAMPLES,
	GHOST_BYTES = GHOST_BYTES,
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

function GhostCodec.Encode(samples: { number }): buffer
	local buf = buffer.create(GHOST_BYTES)
	local count = #samples
	local lastVal = if count > 0 then clamp01(samples[count]) else 0

	for i = 1, MAX_SAMPLES do
		local rawVal = if i <= count then clamp01(samples[i]) else lastVal
		local q16 = math.floor(rawVal * 65535 + 0.5)
		buffer.writeu16(buf, (i - 1) * 2, q16)
	end

	return buf
end

function GhostCodec.Decode(buf: buffer): { number }
	assert(buffer.len(buf) == GHOST_BYTES, "Ghost buffer must be exactly 300 bytes")
	local out: { number } = table.create(MAX_SAMPLES)
	for i = 1, MAX_SAMPLES do
		out[i] = buffer.readu16(buf, (i - 1) * 2) / 65535
	end
	return out
end

-- Evaluates smooth linear-interpolated progressNorm in [0, 1] for any elapsedSec >= 0.
-- Sample index 1 corresponds to t = 0.0s, index 2 -> t = 0.1s, ..., index 150 -> t = 14.9s.
function GhostCodec.EvaluateAt(buf: buffer, elapsedSec: number): number
	assert(buffer.len(buf) == GHOST_BYTES, "Ghost buffer must be exactly 300 bytes")
	if elapsedSec ~= elapsedSec or elapsedSec <= 0 then
		return buffer.readu16(buf, 0) / 65535
	end

	local floatIdx = elapsedSec * SAMPLE_HZ -- 0-based sample position
	local idx0 = math.floor(floatIdx)
	if idx0 >= MAX_SAMPLES - 1 then
		return buffer.readu16(buf, (MAX_SAMPLES - 1) * 2) / 65535
	end

	local alpha = floatIdx - idx0
	local v0 = buffer.readu16(buf, idx0 * 2) / 65535
	local v1 = buffer.readu16(buf, (idx0 + 1) * 2) / 65535
	return v0 + (v1 - v0) * alpha
end

-- ASCII hex serialization for 100% DataStore / ProfileStore JSON-safe persistence (600 ASCII chars)
function GhostCodec.EncodeToHex(buf: buffer): string
	assert(buffer.len(buf) == GHOST_BYTES, "Ghost buffer must be exactly 300 bytes")
	local parts: { string } = table.create(GHOST_BYTES)
	for i = 0, GHOST_BYTES - 1 do
		parts[i + 1] = string.format("%02x", buffer.readu8(buf, i))
	end
	return table.concat(parts)
end

function GhostCodec.DecodeFromHex(hexStr: string): buffer?
	if type(hexStr) ~= "string" or #hexStr ~= GHOST_BYTES * 2 then
		return nil
	end
	local buf = buffer.create(GHOST_BYTES)
	for i = 0, GHOST_BYTES - 1 do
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
