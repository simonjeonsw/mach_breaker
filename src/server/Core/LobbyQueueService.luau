--!strict
-- Server-Authoritative Walk-In Queue Gate, Opt-In Matchmaking & Party/Room Coordinator
-- Wraps pure QueueManager with physical HeliosLobbyHub Queue Gates, Rem_QueueAction,
-- Rem_PartyAction, Rem_QueueSync, configurable autoQueueSoloAfterSec, and Party +15% Coin Bonus.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Catalog = require(ReplicatedStorage.Shared.Events.EventCatalog)
local RunService = game:GetService("RunService")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local Remotes = require(ReplicatedStorage.Shared.Network.Remotes)
local QueueManager = require(ReplicatedStorage.Shared.MathCore.QueueManager)
local PodZoneMath = require(ReplicatedStorage.Shared.MathCore.PodZoneMath)
local SanityValidator = require(script.Parent.Parent.Security.SanityValidator)
local EnvironmentService = require(script.Parent.EnvironmentService)

export type ReadyHeatRequest = {
	modeId: GameTypes.GameModeId,
	participantUserIds: { number },
	selectedEventId: string?,
}

local LobbyQueueService = {}
LobbyQueueService.__index = LobbyQueueService

export type LobbyQueueServiceInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_remotes: Remotes.RemoteHandles?,
		_envService: EnvironmentService.EnvironmentServiceInstance?,
		_sanity: SanityValidator.SanityValidatorInstance,
		_state: QueueManager.QueueManagerState,
		_podZones: { PodZoneMath.PodZoneSpec },
		_playerPodMode: { [number]: GameTypes.GameModeId },
		_joinedViaPod: { [number]: boolean },
		_podPollAccumSec: number,
		_countdownModeId: GameTypes.GameModeId?,
		_countdownRemainingSec: number,
		_instantStartRequested: boolean,
		_selectedEventByMode: { [string]: string },
		_playerSelectedEvent: { [number]: string },
		_playerPreferredMode: { [number]: GameTypes.GameModeId },
		_optedOutAutoQueue: { [number]: boolean },
		_autoQueuePausedByUser: { [number]: boolean },
		_idleSinceByUser: { [number]: number },
		_noticeCooldownByUser: { [number]: number },
		_lastDisplaySec: number,
		_matchIsBusy: boolean,
	},
	LobbyQueueService
))

function LobbyQueueService.new(): LobbyQueueServiceInstance
	local sanity = SanityValidator.new(ActiveProfile.security.remoteRateLimitsPerSec, nil)
	return setmetatable({
		_janitor = Janitor.new(),
		_remotes = nil :: Remotes.RemoteHandles?,
		_envService = nil :: EnvironmentService.EnvironmentServiceInstance?,
		_sanity = sanity,
		_state = QueueManager.New(ActiveProfile.session.maxPlayersPerMatch),
		_podZones = {} :: { PodZoneMath.PodZoneSpec },
		_playerPodMode = {} :: { [number]: GameTypes.GameModeId },
		_joinedViaPod = {} :: { [number]: boolean },
		_podPollAccumSec = 0,
		_countdownModeId = nil :: GameTypes.GameModeId?,
		_countdownRemainingSec = 0,
		_instantStartRequested = false,
		_selectedEventByMode = {
			CASUAL_HEAT = Catalog.defaultId,
			RANKED_TIMETRIAL = Catalog.defaultId,
		},
		_playerSelectedEvent = {} :: { [number]: string },
		_playerPreferredMode = {} :: { [number]: GameTypes.GameModeId },
		_optedOutAutoQueue = {} :: { [number]: boolean },
		_autoQueuePausedByUser = {} :: { [number]: boolean },
		_idleSinceByUser = {} :: { [number]: number },
		_noticeCooldownByUser = {} :: { [number]: number },
		_lastDisplaySec = -1,
		_matchIsBusy = false,
	}, LobbyQueueService)
end

function LobbyQueueService.Init(
	self: LobbyQueueServiceInstance,
	remotes: Remotes.RemoteHandles,
	envService: EnvironmentService.EnvironmentServiceInstance
)
	self._remotes = remotes
	self._envService = envService
end

function LobbyQueueService.SetMatchBusy(self: LobbyQueueServiceInstance, busy: boolean)
	self._matchIsBusy = busy
	if not busy then
		-- Refresh idle timers for players currently in Lobby so auto-queue counts cleanly from Lobby entry
		local now = os.clock()
		for _, p in ipairs(Players:GetPlayers()) do
			self._idleSinceByUser[p.UserId] = now
		end
	end
end

function LobbyQueueService.SetSelectedEventForMode(
	self: LobbyQueueServiceInstance,
	modeId: string,
	eventId: string
)
	self._selectedEventByMode[modeId] = eventId
	self:_broadcastQueueSync()
end

function LobbyQueueService.SetPlayerSelectedEvent(
	self: LobbyQueueServiceInstance,
	userId: number,
	eventId: string
)
	self._playerSelectedEvent[userId] = eventId
	self:TouchPlayerActivity(userId)
end

function LobbyQueueService.TouchPlayerActivity(self: LobbyQueueServiceInstance, userId: number)
	self._idleSinceByUser[userId] = os.clock()
end

function LobbyQueueService.SetPlayerPreferredMode(
	self: LobbyQueueServiceInstance,
	userId: number,
	modeId: GameTypes.GameModeId
)
	if QueueManager.IsValidMode(modeId) then
		self._playerPreferredMode[userId] = modeId
	end
	self:TouchPlayerActivity(userId)
end

function LobbyQueueService.SetAutoQueuePaused(
	self: LobbyQueueServiceInstance,
	userId: number,
	paused: boolean
)
	if paused then
		self._autoQueuePausedByUser[userId] = true
	else
		self._autoQueuePausedByUser[userId] = nil
		self._idleSinceByUser[userId] = os.clock()
	end
end

function LobbyQueueService.IsAutoQueuePaused(
	self: LobbyQueueServiceInstance,
	userId: number
): boolean
	return self._autoQueuePausedByUser[userId] == true
end

function LobbyQueueService.EnqueuePlayerForRetry(
	self: LobbyQueueServiceInstance,
	player: Player,
	modeId: GameTypes.GameModeId,
	eventId: string?
)
	if type(eventId) == "string" and Catalog.packs[eventId] then
		self._playerSelectedEvent[player.UserId] = eventId
	end
	local ok, reason = self:_joinPlayerToMode(player, modeId, true)
	if not ok then
		self:_notifyQueueRejection(player, reason, 2)
		return
	end
	if ok then
		self._joinedViaPod[player.UserId] = false
	end
end

function LobbyQueueService._sendClientNotice(
	self: LobbyQueueServiceInstance,
	player: Player,
	kind: "INFO" | "SUCCESS" | "WARN" | "COINS",
	message: string,
	durationSec: number?,
	throttleSec: number?
)
	local remotes = self._remotes
	if not remotes then
		return
	end
	local uid = player.UserId
	if throttleSec ~= nil and throttleSec > 0 then
		local now = os.clock()
		local nextAllowed = self._noticeCooldownByUser[uid] or 0
		if now < nextAllowed then
			return
		end
		self._noticeCooldownByUser[uid] = now + throttleSec
	end
	remotes.ClientNotice:FireClient(player, {
		kind = kind,
		message = message,
		durationSec = durationSec,
	})
end

function LobbyQueueService._notifyQueueRejection(
	self: LobbyQueueServiceInstance,
	player: Player,
	reason: string,
	throttleSec: number?
)
	local msg = if reason == "ONLY_PARTY_LEADER_CAN_QUEUE"
		then "Only your Party Leader can board a Launch Pod!"
		elseif reason == "QUEUE_FULL" then "This Launch Pod is full (8/8)!"
		else "Cannot board Launch Pod (" .. tostring(reason) .. ")"
	self:_sendClientNotice(player, "WARN", msg, 2.8, throttleSec)
end

function LobbyQueueService._pickNextCountdownMode(
	self: LobbyQueueServiceInstance
): GameTypes.GameModeId?
	local counts = QueueManager.GetQueueCounts(self._state)
	local friendly = counts.FRIENDLY_SERIES or 0
	if self._countdownModeId == "FRIENDLY_SERIES" and friendly > 0 then
		return "FRIENDLY_SERIES"
	end
	local cCasual = counts["CASUAL_HEAT"] or 0
	local cCup = counts["KNOCKOUT_TOURNAMENT"] or 0
	local cRanked = counts["RANKED_TIMETRIAL"] or 0

	if self._countdownModeId == "CASUAL_HEAT" and cCasual > 0 then
		return "CASUAL_HEAT"
	elseif self._countdownModeId == "KNOCKOUT_TOURNAMENT" and cCup > 0 then
		return "KNOCKOUT_TOURNAMENT"
	elseif self._countdownModeId == "RANKED_TIMETRIAL" and cRanked > 0 then
		return "RANKED_TIMETRIAL"
	end

	local bestMode: GameTypes.GameModeId? = nil
	local bestCount = 0
	if cCasual > bestCount then
		bestCount = cCasual
		bestMode = "CASUAL_HEAT"
	end
	if cCup > bestCount then
		bestCount = cCup
		bestMode = "KNOCKOUT_TOURNAMENT"
	end
	if friendly > bestCount then
		bestMode = "FRIENDLY_SERIES"
		bestCount = friendly
	end
	if cRanked > bestCount then
		bestMode = "RANKED_TIMETRIAL"
	end
	return bestMode
end

function LobbyQueueService._syncGateDisplays(self: LobbyQueueServiceInstance)
	local counts = QueueManager.GetQueueCounts(self._state)
	if self._envService then
		self._envService:UpdateGateDisplays(
			counts,
			self._countdownModeId,
			if self._countdownModeId then self._countdownRemainingSec else nil
		)
	end
end

function LobbyQueueService._broadcastQueueSync(self: LobbyQueueServiceInstance, target: Player?)
	local remotes = self._remotes
	if not remotes then
		return
	end
	local counts = QueueManager.GetQueueCounts(self._state)
	self:_syncGateDisplays()

	-- Serialize queued modes, start-now eligibility, and party rooms with string keys for safe RemoteEvent delivery
	local queuedByUserStr: { [string]: string } = {}
	local canStartNowByUser: { [string]: boolean } = {}
	for uid, modeId in pairs(self._state.playerQueuedMode) do
		local uidStr = tostring(uid)
		queuedByUserStr[uidStr] = modeId
		local canStart =
			QueueManager.CanTriggerInstantStart(self._state, uid, self._countdownModeId)
		canStartNowByUser[uidStr] = canStart
	end

	local roomsPayload: {
		[string]: {
			roomCode: string,
			leaderUserId: number,
			memberNames: { string },
			memberCount: number,
		},
	} =
		{}
	for code, room in pairs(self._state.rooms) do
		local names: { string } = {}
		for _, memberUid in ipairs(room.memberUserIds) do
			local p = Players:GetPlayerByUserId(memberUid)
			table.insert(names, if p then p.Name else ("User_" .. tostring(memberUid)))
		end
		roomsPayload[code] = {
			roomCode = room.roomCode,
			leaderUserId = room.leaderUserId,
			memberNames = names,
			memberCount = #room.memberUserIds,
		}
	end

	local playerRoomStr: { [string]: string } = {}
	for uid, code in pairs(self._state.playerRoomCode) do
		playerRoomStr[tostring(uid)] = code
	end

	local boardedPodStr: { [string]: string } = {}
	for uid, podMode in pairs(self._playerPodMode) do
		boardedPodStr[tostring(uid)] = podMode
	end

	local packet = {
		counts = counts,
		countdownModeId = self._countdownModeId,
		countdownRemainingSec = if self._countdownModeId
			then math.max(0, self._countdownRemainingSec)
			else nil,
		queuedByUser = queuedByUserStr,
		boardedPodByUser = boardedPodStr,
		canStartNowByUser = canStartNowByUser,
		rooms = roomsPayload,
		playerRoom = playerRoomStr,
		partyCoinBonusPct = ActiveProfile.session.partyCoinBonusPct,
		maxPlayers = ActiveProfile.session.maxPlayersPerMatch,
	}
	if target then
		remotes.QueueSync:FireClient(target, packet)
	else
		remotes.QueueSync:FireAllClients(packet)
	end
end

function LobbyQueueService.SyncPlayer(self: LobbyQueueServiceInstance, player: Player)
	self:_broadcastQueueSync(player)
end

function LobbyQueueService._leavePlayerFromQueue(
	self: LobbyQueueServiceInstance,
	player: Player,
	optOutAutoQueue: boolean
)
	if optOutAutoQueue then
		self._optedOutAutoQueue[player.UserId] = true
	end
	self._joinedViaPod[player.UserId] = nil
	local roomCode = self._state.playerRoomCode[player.UserId]
	if roomCode then
		local room = self._state.rooms[roomCode]
		if room and room.leaderUserId == player.UserId then
			for _, memberUid in ipairs(room.memberUserIds) do
				self._joinedViaPod[memberUid] = nil
				self._playerPodMode[memberUid] = nil
			end
		end
	end
	QueueManager.LeaveQueue(self._state, player.UserId)
	local nextMode: GameTypes.GameModeId? = self:_pickNextCountdownMode()
	if nextMode ~= self._countdownModeId then
		self._instantStartRequested = false
	end
	self._countdownModeId = nextMode
	if not self._countdownModeId then
		self._countdownRemainingSec = 0
		self._instantStartRequested = false
	end
	print(string.format("[LobbyQueueService] %s left queue (browsing Lobby)", player.Name))
	self:_broadcastQueueSync()
end

function LobbyQueueService._joinPlayerToMode(
	self: LobbyQueueServiceInstance,
	player: Player,
	modeId: GameTypes.GameModeId,
	individualRetry: boolean?
): (boolean, string)
	self._idleSinceByUser[player.UserId] = os.clock()
	local ok, reason = QueueManager.JoinQueue(self._state, player.UserId, modeId, individualRetry)
	if not ok then
		print(
			string.format(
				"[LobbyQueueService] %s queue join (%s) rejected: %s",
				player.Name,
				modeId,
				reason
			)
		)
		return false, reason
	end
	self._optedOutAutoQueue[player.UserId] = nil
	if self._countdownModeId == nil then
		self._countdownModeId = modeId
		self._countdownRemainingSec = ActiveProfile.session.queueCountdownSec
	end
	print(
		string.format(
			"[LobbyQueueService] %s joined queue -> %s (count=%d/%d)",
			player.Name,
			modeId,
			#self._state.queues[modeId],
			ActiveProfile.session.maxPlayersPerMatch
		)
	)
	self:_broadcastQueueSync()
	return true, "OK"
end

-- Called by MatchService when in LOBBY phase to consume a ready opt-in queue batch
function LobbyQueueService.ConsumeReadyHeat(self: LobbyQueueServiceInstance): ReadyHeatRequest?
	local nextMode: GameTypes.GameModeId? = self:_pickNextCountdownMode()
	if nextMode == nil then
		self._countdownModeId = nil
		self._instantStartRequested = false
		return nil
	end
	local modeId: GameTypes.GameModeId = nextMode

	if self._countdownModeId ~= modeId then
		self._countdownModeId = modeId
		self._countdownRemainingSec = ActiveProfile.session.queueCountdownSec
		self._instantStartRequested = false
		self:_broadcastQueueSync()
	end

	if self._instantStartRequested or self._countdownRemainingSec <= 0 then
		local leadPartyLeaderUid: number? = nil
		local modeKey: string = modeId
		local currentQueue = self._state.queues[modeKey]
		if currentQueue and #currentQueue > 0 then
			local firstUid = currentQueue[1]
			local roomCode = self._state.playerRoomCode[firstUid]
			if roomCode and self._state.rooms[roomCode] then
				leadPartyLeaderUid = self._state.rooms[roomCode].leaderUserId
			end
		end

		local batch = QueueManager.DequeueMatchBatch(
			self._state,
			modeId,
			ActiveProfile.session.maxPlayersPerMatch
		)
		for _, uid in ipairs(batch) do
			self._playerPodMode[uid] = nil
			self._joinedViaPod[uid] = nil
		end
		self._instantStartRequested = false
		self._countdownModeId = self:_pickNextCountdownMode()
		if self._countdownModeId then
			self._countdownRemainingSec = ActiveProfile.session.queueCountdownSec
		else
			self._countdownRemainingSec = 0
		end
		self:_broadcastQueueSync()

		if #batch > 0 then
			local chosenEventId = self._playerSelectedEvent[batch[1]]
				or (if leadPartyLeaderUid
					then self._playerSelectedEvent[leadPartyLeaderUid]
					else nil)
				or self._selectedEventByMode[modeKey]
				or Catalog.defaultId
			if not Catalog.packs[chosenEventId] then
				chosenEventId = Catalog.defaultId
			end
			self._selectedEventByMode[modeKey] = chosenEventId
			local req: ReadyHeatRequest = {
				modeId = modeId,
				participantUserIds = batch,
				selectedEventId = chosenEventId,
			}
			return req
		end
	end

	return nil
end

function LobbyQueueService.HasPartyBonusInHeat(
	self: LobbyQueueServiceInstance,
	userId: number,
	heatUserIds: { number }
): boolean
	return QueueManager.HasPartyBonusInHeat(self._state, userId, heatUserIds)
end

function LobbyQueueService.GetPartyCoinMultiplier(
	self: LobbyQueueServiceInstance,
	userId: number,
	heatUserIds: { number }
): number
	if self:HasPartyBonusInHeat(userId, heatUserIds) then
		return 1.0 + (ActiveProfile.session.partyCoinBonusPct / 100.0)
	end
	return 1.0
end

function LobbyQueueService._refreshPodZones(self: LobbyQueueServiceInstance)
	table.clear(self._podZones)
	if not self._envService then
		return
	end
	for _, z in ipairs(self._envService:GetPodZones()) do
		if z.modeId == "FRIENDLY_SERIES" then
			continue
		end
		table.insert(self._podZones, {
			modeId = z.modeId,
			centerX = z.center.X,
			centerY = z.center.Y,
			centerZ = z.center.Z,
			halfSizeX = z.halfSize.X,
			halfSizeY = z.halfSize.Y,
			halfSizeZ = z.halfSize.Z,
		})
	end
end

function LobbyQueueService.Start(self: LobbyQueueServiceInstance)
	-- 1. Cache spatial AABB zones for DOORS-style Walk-In / Walk-Out Hyperloop Launch Pods
	self:_refreshPodZones()

	-- 2. Wire Rem_QueueAction & Rem_PartyAction
	local remotes = self._remotes
	if remotes then
		self._janitor:Add(
			remotes.QueueAction.OnServerEvent:Connect(function(player: Player, payload: any)
				if not self._sanity:ConsumeRateLimit(player.UserId, "QueueAction", os.clock()) then
					return
				end
				if type(payload) ~= "table" or type(payload.action) ~= "string" then
					return
				end
				self:TouchPlayerActivity(player.UserId)

				if payload.action == "join" then
					local targetMode: GameTypes.GameModeId? = nil
					if payload.modeId == "FRIENDLY_SERIES" then
						targetMode = "FRIENDLY_SERIES"
					elseif payload.modeId == "CASUAL_HEAT" then
						targetMode = "CASUAL_HEAT"
					elseif payload.modeId == "KNOCKOUT_TOURNAMENT" then
						targetMode = "KNOCKOUT_TOURNAMENT"
					elseif payload.modeId == "RANKED_TIMETRIAL" then
						targetMode = "RANKED_TIMETRIAL"
					end
					if targetMode then
						if type(payload.eventId) == "string" and Catalog.packs[payload.eventId] then
							self._playerSelectedEvent[player.UserId] = payload.eventId
						end
						local ok, reason = self:_joinPlayerToMode(player, targetMode)
						if ok then
							self._joinedViaPod[player.UserId] = (
								self._playerPodMode[player.UserId] == targetMode
							)
						else
							self:_notifyQueueRejection(player, reason, 1.5)
						end
					end
				elseif payload.action == "leave" then
					local exitZ = ActiveProfile.arenaLayout.lobbyHubCenterZ
						+ ActiveProfile.arenaLayout.podExitOffsetZ
					local targetUids: { number } = { player.UserId }
					local roomCode = self._state.playerRoomCode[player.UserId]
					if roomCode then
						local room = self._state.rooms[roomCode]
						if room and room.leaderUserId == player.UserId then
							targetUids = table.clone(room.memberUserIds)
						end
					end
					for _, targetUid in ipairs(targetUids) do
						local hadPod = (self._playerPodMode[targetUid] ~= nil)
						self._playerPodMode[targetUid] = nil
						self._joinedViaPod[targetUid] = nil
						local targetPlayer = Players:GetPlayerByUserId(targetUid)
						local char = if targetPlayer then targetPlayer.Character else nil
						local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
						if hrp and hrp:IsA("BasePart") then
							local p = hrp.Position
							local inPod = PodZoneMath.FindOccupyingMode(
								p.X,
								p.Y,
								p.Z,
								self._podZones
							) ~= nil
							if hadPod or inPod then
								hrp.AssemblyLinearVelocity = Vector3.zero
								hrp.CFrame = CFrame.new(p.X, 4.0, exitZ)
							end
						end
					end
					self:_leavePlayerFromQueue(player, true)
				elseif payload.action == "start_now" then
					local allowed: boolean, reason: string, qMode: GameTypes.GameModeId? =
						QueueManager.CanTriggerInstantStart(
							self._state,
							player.UserId,
							self._countdownModeId
						)
					if not allowed or qMode == nil then
						print(
							string.format(
								"[LobbyQueueService] %s START NOW rejected: %s",
								player.Name,
								reason
							)
						)
						return
					end
					local confirmedMode: GameTypes.GameModeId = qMode
					local modeLabel: string = confirmedMode
					self._countdownModeId = confirmedMode
					self._countdownRemainingSec = 0
					self._instantStartRequested = true
					print(
						string.format(
							"[LobbyQueueService] %s triggered START NOW for %s (%s)",
							player.Name,
							modeLabel,
							reason
						)
					)
					self:_broadcastQueueSync()
				end
			end)
		)

		self._janitor:Add(
			remotes.PartyAction.OnServerEvent:Connect(function(player: Player, payload: any)
				if not self._sanity:ConsumeRateLimit(player.UserId, "PartyAction", os.clock()) then
					return
				end
				if type(payload) ~= "table" or type(payload.action) ~= "string" then
					return
				end
				self:TouchPlayerActivity(player.UserId)

				if payload.action == "create" then
					local res = QueueManager.CreateRoom(self._state, player.UserId)
					if res.success and res.roomCode then
						print(
							string.format(
								"[LobbyQueueService] %s created Party Room %s",
								player.Name,
								res.roomCode
							)
						)
					end
					self:_broadcastQueueSync()
				elseif payload.action == "join" and type(payload.roomCode) == "string" then
					local res = QueueManager.JoinRoom(self._state, player.UserId, payload.roomCode)
					print(
						string.format(
							"[LobbyQueueService] %s join Party Room %s -> %s",
							player.Name,
							payload.roomCode,
							res.reason
						)
					)
					self:_broadcastQueueSync()
				elseif payload.action == "leave" then
					QueueManager.LeaveRoom(self._state, player.UserId)
					print(string.format("[LobbyQueueService] %s left Party Room", player.Name))
					self:_broadcastQueueSync()
				end
			end)
		)
	end

	-- 3. Player Lifecycle Tracking
	local function onPlayerAdded(player: Player)
		self._idleSinceByUser[player.UserId] = os.clock()
		task.defer(function()
			self:_broadcastQueueSync()
		end)
	end
	self._janitor:Add(Players.PlayerAdded:Connect(onPlayerAdded))
	for _, p in ipairs(Players:GetPlayers()) do
		onPlayerAdded(p)
	end

	self._janitor:Add(Players.PlayerRemoving:Connect(function(player: Player)
		QueueManager.RemovePlayer(self._state, player.UserId)
		self._sanity:ClearPlayer(player.UserId)
		self._playerPodMode[player.UserId] = nil
		self._joinedViaPod[player.UserId] = nil
		self._playerSelectedEvent[player.UserId] = nil
		self._playerPreferredMode[player.UserId] = nil
		self._optedOutAutoQueue[player.UserId] = nil
		self._autoQueuePausedByUser[player.UserId] = nil
		self._idleSinceByUser[player.UserId] = nil
		self._noticeCooldownByUser[player.UserId] = nil
		self._countdownModeId = self:_pickNextCountdownMode()
		self:_broadcastQueueSync()
	end))

	-- 4. 4Hz DOORS-Style Spatial Pod Occupancy Poll + Queue Countdown Heartbeat
	self._janitor:Add(RunService.Heartbeat:Connect(function(dt: number)
		local safeDt = math.min(dt, 0.1)

		-- 4Hz Spatial Occupancy Check (Walk IN -> Board Pod; Walk OUT -> Leave Queue Cleanly!)
		self._podPollAccumSec += safeDt
		if self._podPollAccumSec >= 0.25 then
			self._podPollAccumSec = 0
			if #self._podZones == 0 then
				self:_refreshPodZones()
			end
			if #self._podZones > 0 then
				for _, player in ipairs(Players:GetPlayers()) do
					local uid = player.UserId
					if self._envService and self._envService:IsPlayerParked(uid) then
						self._playerPodMode[uid] = nil
						continue
					end
					local char = player.Character
					local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
					local curPod: GameTypes.GameModeId? = nil
					if hrp and hrp:IsA("BasePart") then
						local p = hrp.Position
						curPod = PodZoneMath.FindOccupyingMode(p.X, p.Y, p.Z, self._podZones)
					end
					local prevPod = self._playerPodMode[uid]
					if curPod ~= prevPod then
						if curPod ~= nil then
							-- Skip re-joining if already queued in this mode (e.g. Party Leader boarded whole party);
							-- keep _joinedViaPod unset so non-leader stepping out never leaves party queue.
							if self._state.playerQueuedMode[uid] ~= curPod then
								local ok, reason = self:_joinPlayerToMode(player, curPod)
								if ok then
									self._playerPodMode[uid] = curPod
									self._joinedViaPod[uid] = true
								else
									self._playerPodMode[uid] = nil
									self._joinedViaPod[uid] = nil
									self:_notifyQueueRejection(player, reason, 3.0)
								end
							end
						else
							self._playerPodMode[uid] = nil
							if prevPod ~= nil then
								if self._joinedViaPod[uid] == true then
									self:_leavePlayerFromQueue(player, false)
								else
									self:_broadcastQueueSync()
								end
							end
						end
					end
				end
			end
		end

		local nextMode: GameTypes.GameModeId? = self:_pickNextCountdownMode()
		if nextMode ~= nil then
			local activeQMode: GameTypes.GameModeId = nextMode
			if self._countdownModeId ~= activeQMode then
				self._countdownModeId = activeQMode
				self._countdownRemainingSec = ActiveProfile.session.queueCountdownSec
			end
			if not self._matchIsBusy then
				self._countdownRemainingSec = math.max(0, self._countdownRemainingSec - safeDt)
				local wholeSec = math.ceil(self._countdownRemainingSec)
				if wholeSec ~= self._lastDisplaySec then
					self._lastDisplaySec = wholeSec
					self:_broadcastQueueSync()
				end
			end
		else
			self._countdownModeId = nil
			self._lastDisplaySec = -1

			-- Configurable autoQueueSoloAfterSec (zero-friction FTUE & Studio playtest flow)
			local autoAfter = ActiveProfile.session.autoQueueSoloAfterSec
			if not self._matchIsBusy and autoAfter > 0 then
				local now = os.clock()
				for _, player in ipairs(Players:GetPlayers()) do
					local uid = player.UserId
					local isPaused = self._autoQueuePausedByUser[uid] == true
					local canAuto = QueueManager.CanAutoQueuePlayer(self._state, uid, isPaused)
					if not self._optedOutAutoQueue[uid] and canAuto then
						local idleStart = self._idleSinceByUser[uid] or now
						if (now - idleStart) >= autoAfter then
							self._idleSinceByUser[uid] = now
							local targetMode: GameTypes.GameModeId = self._playerPreferredMode[uid]
								or "CASUAL_HEAT"
							self:_joinPlayerToMode(player, targetMode)
							break
						end
					end
				end
			end
		end
	end))
end

return LobbyQueueService
