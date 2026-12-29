--!strict
-- Pure binary buffer codecs and packet schemas for Hyper Stride: Apex Games
-- Matches docs/10_project_blueprints/04_NETWORK_AND_SECURITY_CONTRACT.md (32-byte RaceSnapshot)

-- selene: allow(incorrect_standard_library_use)
local GameTypes = require("./GameTypes")

export type MashPulsePacket = {
	actionMask: number,
	seqId: number,
	clientElapsedSec: number,
}

export type ClientNoticeKind = "INFO" | "SUCCESS" | "WARN" | "COINS"

export type ClientNoticePayload = {
	kind: ClientNoticeKind,
	message: string,
	durationSec: number?,
}

local NetworkSchema = {
	RACE_SNAPSHOT_BYTES = 32,
	MASH_PULSE_BYTES = 6,
	MAX_LANES = 8,
	Remotes = {
		MashPulse = "Rem_MashPulse",
		ActionCommit = "Rem_ActionCommit",
		PurchaseRequest = "Rem_PurchaseRequest",
		ModeSelect = "Rem_ModeSelect",
		EventSelect = "Rem_EventSelect",
		CheerPick = "Rem_CheerPick",
		QuestClaim = "Rem_QuestClaim",
		QueueAction = "Rem_QueueAction",
		PartyAction = "Rem_PartyAction",
		StateSync = "Rem_StateSync",
		VerdictSync = "Rem_VerdictSync",
		ProfileSync = "Rem_ProfileSync",
		PolicySync = "Rem_PolicySync",
		GhostSync = "Rem_GhostSync",
		TournamentSync = "Rem_TournamentSync",
		ServerBroadcast = "Rem_ServerBroadcast",
		QueueSync = "Rem_QueueSync",
		OpenShop = "Rem_OpenShop",
		ClientNotice = "Rem_ClientNotice",
		DevInspect = "Rem_DevInspect",
		RaceSnapshot = "Rem_RaceSnapshot",
	},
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

local function quantizeU16(norm: number): number
	return math.floor(clamp01(norm) * 65535 + 0.5)
end

local function quantizeU8(norm: number): number
	return math.floor(clamp01(norm) * 255 + 0.5)
end

function NetworkSchema.PackRaceSnapshot(snapshot: GameTypes.RaceSnapshot, outBuf: buffer?): buffer
	local buf = outBuf or buffer.create(NetworkSchema.RACE_SNAPSHOT_BYTES)
	assert(
		buffer.len(buf) == NetworkSchema.RACE_SNAPSHOT_BYTES,
		"RaceSnapshot buffer must be exactly 32 bytes"
	)

	local tickMs = math.floor(math.max(0, snapshot.serverTickMs)) % 65536
	local maglevQ16 = quantizeU16(snapshot.maglevPosNorm)

	local overdriveMask = 0
	local finishedMask = 0

	for laneIdx = 1, NetworkSchema.MAX_LANES do
		local lane = snapshot.lanes[laneIdx]
		local baseOffset = 8 + (laneIdx - 1) * 3
		if lane then
			local posQ16 = quantizeU16(lane.posNorm)
			local speedQ8 = quantizeU8(lane.speedNorm)
			buffer.writeu16(buf, baseOffset, posQ16)
			buffer.writeu8(buf, baseOffset + 2, speedQ8)
			local bitVal = bit32.lshift(1, laneIdx - 1)
			if lane.isOverdrive then
				overdriveMask = bit32.bor(overdriveMask, bitVal)
			end
			if lane.isFinished then
				finishedMask = bit32.bor(finishedMask, bitVal)
			end
		else
			buffer.writeu16(buf, baseOffset, 0)
			buffer.writeu8(buf, baseOffset + 2, 0)
		end
	end

	buffer.writeu16(buf, 0, tickMs)
	buffer.writeu16(buf, 2, maglevQ16)
	buffer.writeu8(buf, 4, overdriveMask)
	buffer.writeu8(buf, 5, finishedMask)
	buffer.writeu16(buf, 6, math.floor(math.max(0, snapshot.reservedFlags)) % 65536)

	return buf
end

function NetworkSchema.UnpackRaceSnapshot(buf: buffer): GameTypes.RaceSnapshot
	assert(
		buffer.len(buf) == NetworkSchema.RACE_SNAPSHOT_BYTES,
		"RaceSnapshot buffer must be exactly 32 bytes"
	)

	local serverTickMs = buffer.readu16(buf, 0)
	local maglevPosNorm = buffer.readu16(buf, 2) / 65535
	local overdriveMask = buffer.readu8(buf, 4)
	local finishedMask = buffer.readu8(buf, 5)
	local reservedFlags = buffer.readu16(buf, 6)

	local lanes: { GameTypes.LaneSnapshot } = table.create(NetworkSchema.MAX_LANES)
	for laneIdx = 1, NetworkSchema.MAX_LANES do
		local baseOffset = 8 + (laneIdx - 1) * 3
		local posNorm = buffer.readu16(buf, baseOffset) / 65535
		local speedNorm = buffer.readu8(buf, baseOffset + 2) / 255
		local bitVal = bit32.lshift(1, laneIdx - 1)
		lanes[laneIdx] = {
			laneIndex = laneIdx,
			posNorm = posNorm,
			speedNorm = speedNorm,
			isOverdrive = bit32.band(overdriveMask, bitVal) ~= 0,
			isFinished = bit32.band(finishedMask, bitVal) ~= 0,
		}
	end

	return {
		serverTickMs = serverTickMs,
		maglevPosNorm = maglevPosNorm,
		overdriveBitmask = overdriveMask,
		finishedBitmask = finishedMask,
		reservedFlags = reservedFlags,
		lanes = lanes,
	}
end

function NetworkSchema.AcceptPulse(
	mask: number,
	seq: number,
	last: number?,
	round: any,
	current: number
): boolean
	return round == current
		and seq ~= last
		and (
			mask == GameTypes.ACTION_LEFT
			or mask == GameTypes.ACTION_RIGHT
			or mask == GameTypes.ACTION_BOTH
			or mask == GameTypes.ACTION_CENTER
		)
end

function NetworkSchema.PackMashPulse(packet: MashPulsePacket): buffer
	local buf = buffer.create(NetworkSchema.MASH_PULSE_BYTES)
	buffer.writeu8(buf, 0, bit32.band(packet.actionMask, 0xFF))
	buffer.writeu8(buf, 1, math.floor(math.max(0, packet.seqId)) % 256)
	buffer.writef32(buf, 2, packet.clientElapsedSec)
	return buf
end

function NetworkSchema.UnpackMashPulse(buf: buffer): MashPulsePacket
	assert(
		buffer.len(buf) == NetworkSchema.MASH_PULSE_BYTES,
		"MashPulse buffer must be exactly 6 bytes"
	)
	return {
		actionMask = buffer.readu8(buf, 0),
		seqId = buffer.readu8(buf, 1),
		clientElapsedSec = buffer.readf32(buf, 2),
	}
end

return NetworkSchema
