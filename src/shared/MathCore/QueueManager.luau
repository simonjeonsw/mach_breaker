--!strict
-- Pure Opt-In Mode Queue & Same-Server Party/Room Matchmaking Manager
-- Zero Roblox Instance dependencies; 100% testable headlessly in Lune.
-- Supports independent mode queues (CASUAL_HEAT, KNOCKOUT_TOURNAMENT, RANKED_TIMETRIAL),
-- same-server Party/Rooms (up to maxPlayersPerMatch = 8), and deterministic dequeue without cross-mode hijacking.

-- selene: allow(incorrect_standard_library_use)
local GameTypes = require("../Types/GameTypes")

export type PartyRoom = {
	roomCode: string,
	leaderUserId: number,
	memberUserIds: { number },
}

export type QueueManagerState = {
	maxPlayersPerMatch: number,
	queues: { [string]: { number } },
	individualRetryByUser: { [number]: boolean },
	locked: { [number]: boolean },
	arrival: { [number]: number },
	nextArrival: number,
	playerQueuedMode: { [number]: GameTypes.GameModeId },
	rooms: { [string]: PartyRoom },
	playerRoomCode: { [number]: string },
	nextRoomSeq: number,
}

export type PartyActionResult = {
	success: boolean,
	reason: string,
	roomCode: string?,
}

-- selene: allow(incorrect_standard_library_use)
local Policy = require("./ModePolicy")
-- selene: allow(incorrect_standard_library_use)
local profile = require("../Profiles/ActiveProfile")

local QueueManager = {}

function QueueManager.IsValidMode(modeId: any): boolean
	return type(modeId) == "string" and Policy.enabled(modeId)
end

function QueueManager.New(maxPlayersPerMatch: number?): QueueManagerState
	local queues: { [string]: { number } } = {}
	for _, id in profile.session.gameModes do
		queues[id] = {}
	end
	return {
		maxPlayersPerMatch = maxPlayersPerMatch or GameTypes.MAX_LANES,
		queues = queues,
		locked = {},
		arrival = {},
		nextArrival = 0,
		individualRetryByUser = {},
		playerQueuedMode = {},
		rooms = {},
		playerRoomCode = {},
		nextRoomSeq = 101,
	}
end

local function removeFromArray(arr: { number }, value: number): boolean
	for i, v in ipairs(arr) do
		if v == value then
			table.remove(arr, i)
			return true
		end
	end
	return false
end

local function containsValue(arr: { number }, value: number): boolean
	for _, v in ipairs(arr) do
		if v == value then
			return true
		end
	end
	return false
end

function QueueManager.LeaveQueueSingle(state: QueueManagerState, userId: number): boolean
	local prevMode = state.playerQueuedMode[userId]
	if not prevMode then
		return false
	end
	local q = state.queues[prevMode]
	if q then
		removeFromArray(q, userId)
	end
	state.playerQueuedMode[userId] = nil
	state.individualRetryByUser[userId] = nil
	state.arrival[userId] = nil
	return true
end

-- Queue removal and physical pod cleanup must use the same membership snapshot.
function QueueManager.GetLeaveTargets(state: QueueManagerState, userId: number): { number }
	local targets = { userId }
	local mode = state.playerQueuedMode[userId]
	if not mode or state.individualRetryByUser[userId] then
		return targets
	end
	local room = state.rooms[state.playerRoomCode[userId]]
	if room and room.leaderUserId == userId then
		for _, uid in ipairs(room.memberUserIds) do
			if
				uid ~= userId
				and state.playerQueuedMode[uid] == mode
				and not state.individualRetryByUser[uid]
			then
				table.insert(targets, uid)
			end
		end
	end
	return targets
end

function QueueManager.LeaveQueue(state: QueueManagerState, userId: number): boolean
	local removed = false
	for _, uid in ipairs(QueueManager.GetLeaveTargets(state, userId)) do
		if QueueManager.LeaveQueueSingle(state, uid) then
			removed = true
		end
	end
	return removed
end

-- Enqueues a solo player, OR if the player is a Party Room leader, enqueues the whole party cleanly together.
-- Automatically leaves any previously joined mode queue so no player can be double-queued across modes.
function QueueManager.JoinQueue(
	state: QueueManagerState,
	userId: number,
	modeId: GameTypes.GameModeId,
	individualRetry: boolean?
): (boolean, string)
	if not QueueManager.IsValidMode(modeId) then
		return false, "INVALID_MODE"
	end

	if individualRetry and not Policy.retryAction(modeId, true) then
		return false, "RETRY_DISABLED"
	end
	local groupIds: { number } = { userId }
	local solo = individualRetry or modeId == "GRAND_PRIX"
	local roomCode = if solo then nil else state.playerRoomCode[userId]
	if roomCode then
		local room = state.rooms[roomCode]
		if room then
			if room.leaderUserId ~= userId then
				return false, "ONLY_PARTY_LEADER_CAN_QUEUE"
			end
			groupIds = table.clone(room.memberUserIds)
		end
	end

	local targetQueue = state.queues[modeId]
	-- Count how many of groupIds are NOT already in targetQueue
	local neededSlots = 0
	for _, uid in ipairs(groupIds) do
		if state.locked[uid] then
			return false, "IN_MATCH"
		end
		if not solo and state.playerQueuedMode[uid] == "GRAND_PRIX" and uid ~= userId then
			return false, "IN_MATCH"
		end
		if state.playerQueuedMode[uid] ~= modeId then
			neededSlots += 1
		end
	end
	if #targetQueue + neededSlots > state.maxPlayersPerMatch then
		return false, "QUEUE_FULL"
	end

	for _, uid in ipairs(groupIds) do
		local existingMode = state.playerQueuedMode[uid]
		if existingMode and existingMode ~= modeId then
			QueueManager.LeaveQueueSingle(state, uid)
		end
		if not containsValue(targetQueue, uid) then
			table.insert(targetQueue, uid)
			state.nextArrival += 1
			state.arrival[uid] = state.nextArrival
		end
		state.playerQueuedMode[uid] = modeId
		if solo then
			state.individualRetryByUser[uid] = true
		else
			state.individualRetryByUser[uid] = nil
		end
	end

	return true, "OK"
end

function QueueManager.CreateRoom(state: QueueManagerState, leaderUserId: number): PartyActionResult
	-- Leave any existing room first
	QueueManager.LeaveRoom(state, leaderUserId)

	local code = string.format("APX-%03d", state.nextRoomSeq)
	state.nextRoomSeq += 1

	state.rooms[code] = {
		roomCode = code,
		leaderUserId = leaderUserId,
		memberUserIds = { leaderUserId },
	}
	state.playerRoomCode[leaderUserId] = code

	return {
		success = true,
		reason = "OK",
		roomCode = code,
	}
end

function QueueManager.JoinRoom(
	state: QueueManagerState,
	userId: number,
	roomCode: string
): PartyActionResult
	if type(roomCode) ~= "string" or #roomCode == 0 then
		return { success = false, reason = "INVALID_ROOM_CODE", roomCode = nil }
	end
	local cleaned = string.gsub(roomCode, "%s+", "")
	local normalized = string.upper(cleaned)
	local targetRoom = state.rooms[normalized]
	if not targetRoom then
		return { success = false, reason = "ROOM_NOT_FOUND", roomCode = nil }
	end
	if containsValue(targetRoom.memberUserIds, userId) then
		return { success = true, reason = "ALREADY_IN_ROOM", roomCode = normalized }
	end
	if #targetRoom.memberUserIds >= state.maxPlayersPerMatch then
		return { success = false, reason = "ROOM_FULL", roomCode = nil }
	end

	-- Check capacity before discarding the previous room or queue ticket.
	local leader = targetRoom.leaderUserId
	if state.locked[userId] or state.locked[leader] then
		return { success = false, reason = "IN_MATCH" }
	end
	local leaderMode: GameTypes.GameModeId? = if state.individualRetryByUser[leader]
		then nil
		else state.playerQueuedMode[leader]
	if
		leaderMode
		and state.playerQueuedMode[userId] ~= leaderMode
		and #state.queues[leaderMode] >= state.maxPlayersPerMatch
	then
		return { success = false, reason = "QUEUE_FULL", roomCode = nil }
	end
	QueueManager.LeaveRoom(state, userId)
	QueueManager.LeaveQueueSingle(state, userId)
	table.insert(targetRoom.memberUserIds, userId)
	state.playerRoomCode[userId] = normalized
	if leaderMode then
		table.insert(state.queues[leaderMode], userId)
		state.nextArrival += 1
		state.arrival[userId] = state.nextArrival
		state.playerQueuedMode[userId] = leaderMode
	end

	return {
		success = true,
		reason = "OK",
		roomCode = normalized,
	}
end

function QueueManager.LeaveRoom(state: QueueManagerState, userId: number): boolean
	local code = state.playerRoomCode[userId]
	if not code then
		return false
	end
	state.playerRoomCode[userId] = nil

	local room = state.rooms[code]
	if not room then
		return true
	end

	removeFromArray(room.memberUserIds, userId)
	if #room.memberUserIds == 0 then
		state.rooms[code] = nil
	elseif room.leaderUserId == userId then
		room.leaderUserId = room.memberUserIds[1]
	end
	return true
end

-- Dequeues up to maxCount players from a specific mode queue cleanly (leaves other mode queues untouched!)
function QueueManager.DequeueMatchBatch(
	state: QueueManagerState,
	modeId: GameTypes.GameModeId,
	maxCount: number?
): { number }
	local q = state.queues[modeId]
	if not q or #q == 0 then
		return {}
	end
	local limit = math.min(#q, maxCount or state.maxPlayersPerMatch)
	if limit < Policy.minimum(modeId) or not Policy.enabled(modeId) then
		return {}
	end
	local batch: { number } = {}
	for _ = 1, limit do
		local uid = table.remove(q, 1)
		if uid ~= nil then
			state.playerQueuedMode[uid] = nil
			state.individualRetryByUser[uid] = nil
			state.arrival[uid] = nil
			table.insert(batch, uid)
		end
	end
	return batch
end

function QueueManager.HasPartyBonusInHeat(
	state: QueueManagerState,
	userId: number,
	heatUserIds: { number }
): boolean
	local code = state.playerRoomCode[userId]
	if not code then
		return false
	end
	local room = state.rooms[code]
	if not room or #room.memberUserIds < 2 then
		return false
	end
	local heatSet: { [number]: boolean } = {}
	for _, uid in ipairs(heatUserIds) do
		heatSet[uid] = true
	end
	local presentCount = 0
	for _, memberId in ipairs(room.memberUserIds) do
		if heatSet[memberId] then
			presentCount += 1
		end
	end
	return presentCount >= 2
end

function QueueManager.GetQueueCounts(state: QueueManagerState): { [string]: number }
	local counts: { [string]: number } = {}
	for id, q in state.queues do
		counts[id] = #q
	end
	return counts
end

function QueueManager.NextReady(
	state: QueueManagerState,
	current: GameTypes.GameModeId?
): GameTypes.GameModeId?
	local best: GameTypes.GameModeId? = nil
	local oldest = math.huge
	for id, q in state.queues do
		if #q >= Policy.minimum(id) and Policy.enabled(id) then
			if current == id then
				return current
			end
			local order = state.arrival[q[1]] or math.huge
			if order < oldest then
				best = id :: GameTypes.GameModeId
				oldest = order
			end
		end
	end
	return best
end

-- TASK-040B: Pure instant-start authority guard.
-- Prevents cross-mode countdown hijacking and ensures START NOW is only allowed when solo
-- in the mode queue OR when the caller is the PartyRoom leader and every queued player belongs to their party.
function QueueManager.CanTriggerInstantStart(
	state: QueueManagerState,
	userId: number,
	activeCountdownModeId: GameTypes.GameModeId?
): (boolean, string, GameTypes.GameModeId?)
	local rawMode: GameTypes.GameModeId? = state.playerQueuedMode[userId]
	if rawMode == nil then
		return false, "NOT_QUEUED", nil
	end
	local qMode: GameTypes.GameModeId = rawMode
	if qMode == "GRAND_PRIX" then
		return false, "PUBLIC_FIELD", nil
	end

	if activeCountdownModeId ~= nil and activeCountdownModeId ~= qMode then
		return false, "OTHER_MODE_COUNTDOWN_ACTIVE", nil
	end

	local modeKey: string = qMode
	local q = state.queues[modeKey]
	if not q or #q == 0 then
		return false, "EMPTY_QUEUE", nil
	end

	if #q == 1 and q[1] == userId then
		return true, "OK_SOLO", qMode
	end

	local roomCode = state.playerRoomCode[userId]
	if roomCode then
		local room = state.rooms[roomCode]
		if room and room.leaderUserId == userId then
			local allInParty = true
			for _, uid in ipairs(q) do
				if not containsValue(room.memberUserIds, uid) then
					allInParty = false
					break
				end
			end
			if allInParty then
				return true, "OK_PARTY_LEADER", qMode
			end
		end
	end

	return false, "REQUIRES_SOLO_OR_SOLE_PARTY_LEADER", nil
end

-- TASK-041 [P0-2] & TASK-041B [DP-2]: Pure auto-queue guard preventing 60Hz party non-leader rejection loops,
-- unwanted auto-queue hijacking of multi-member parties, and honoring Studio/Dev Inspector auto-queue pause.
function QueueManager.CanAutoQueuePlayer(
	state: QueueManagerState,
	userId: number,
	autoQueuePaused: boolean?
): (boolean, string)
	if autoQueuePaused == true then
		return false, "AUTO_QUEUE_PAUSED"
	end
	if state.playerQueuedMode[userId] ~= nil then
		return false, "ALREADY_QUEUED"
	end
	local roomCode = state.playerRoomCode[userId]
	if roomCode then
		local room = state.rooms[roomCode]
		if room then
			if room.leaderUserId ~= userId then
				return false, "IN_PARTY_NON_LEADER"
			end
			if #room.memberUserIds >= 2 then
				return false, "IN_MULTI_MEMBER_PARTY"
			end
		end
	end
	return true, "OK"
end

-- Human lanes are the source of eligibility. Ignore stale votes after a disconnect.
export type RetryStatus = { total: number, ready: number, votes: { [string]: boolean } }
function QueueManager.RetryStatus(
	lanes: { [number]: number },
	pending: { [number]: any }
): RetryStatus
	local result: RetryStatus = { total = 0, ready = 0, votes = {} }
	for uid in lanes do
		result.total += 1
		if pending[uid] then
			result.ready += 1
			result.votes[tostring(uid)] = true
		end
	end
	return result
end

function QueueManager.CanRetry(
	phase: string,
	mode: string,
	round: number,
	requestedRound: any,
	final: boolean,
	lane: number?,
	alreadyRequested: boolean
): boolean
	return phase == "JUDGING"
		and Policy.retryAction(mode, final) ~= nil
		and round == requestedRound
		and lane ~= nil
		and not alreadyRequested
end

-- TASK-041 [P0-4]: Pure RETRY_HEAT readiness evaluator (accepts early clicks at t>=0s,
-- transitions to RESET only once minReadSec has elapsed AND all connected participants clicked).
function QueueManager.IsRetryTransitionReady(
	phaseElapsedSec: number,
	minReadSec: number,
	connectedParticipantIds: { number },
	pendingRetryUsers: { [number]: any }
): boolean
	if phaseElapsedSec < minReadSec then
		return false
	end
	if #connectedParticipantIds == 0 then
		return false
	end
	for _, uid in ipairs(connectedParticipantIds) do
		if pendingRetryUsers[uid] == nil then
			return false
		end
	end
	return true
end

function QueueManager.RemovePlayer(state: QueueManagerState, userId: number)
	QueueManager.LeaveQueueSingle(state, userId)
	QueueManager.LeaveRoom(state, userId)
end

return QueueManager
