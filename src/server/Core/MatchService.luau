--!strict
-- Server-Authoritative Match Orchestrator FSM (Phase 3E Opt-In Lobby Hub & Audit Seal)
-- Drives LOBBY -> COUNTDOWN -> GO_LAUNCH -> ACTIVE -> BRAKE_COAST -> JUDGING -> RESET
-- Opt-in participation via LobbyQueueService (non-queued players browse HeliosLobbyHub freely),
-- safe avatar parking on StadiumViewingDeck & Lobby return via EnvironmentService,
-- persistent _sessionWorldRecordByEvent (Fix #3), podium AFK guard (Fix #3), and hardened ActionCommit (Fix #7).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Catalog = require(ReplicatedStorage.Shared.Events.EventCatalog)
local RunService = game:GetService("RunService")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local Playlist = require(ReplicatedStorage.Shared.MathCore.EventPlaylist)
local rng = Random.new()
local function draw(max: number): number
	return rng:NextInteger(1, max)
end
local FriendlySeries = require(ReplicatedStorage.Shared.MathCore.FriendlySeries)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local IEventModule = require(ReplicatedStorage.Shared.Events.IEventModule)
local NetworkSchema = require(ReplicatedStorage.Shared.Types.NetworkSchema)
local Remotes = require(ReplicatedStorage.Shared.Network.Remotes)
local VerdictEngine = require(ReplicatedStorage.Shared.MathCore.VerdictEngine)
local QueueManager = require(ReplicatedStorage.Shared.MathCore.QueueManager)
local Policy = require(ReplicatedStorage.Shared.MathCore.ModePolicy)
local GrandPrix = require(ReplicatedStorage.Shared.MathCore.GrandPrix)
local SanityValidator = require(script.Parent.Parent.Security.SanityValidator)
local AntiMacroDetector = require(script.Parent.Parent.Security.AntiMacroDetector)
local EventRegistry = require(script.Parent.Parent.Events.EventRegistry)
local DailyRetention = require(ReplicatedStorage.Shared.MathCore.DailyRetention)
local DataService = require(script.Parent.Parent.Persistence.DataService)
local EconomyService = require(script.Parent.Parent.Economy.EconomyService)
local MonetizationService = require(script.Parent.Parent.Economy.MonetizationService)
local FunnelTelemetryService = require(script.Parent.Parent.Analytics.FunnelTelemetryService)
local GhostReplayService = require(script.Parent.GhostReplayService)
local TournamentService = require(script.Parent.TournamentService)
local RetentionService = require(script.Parent.RetentionService)
local EnvironmentService = require(script.Parent.EnvironmentService)
local LobbyQueueService = require(script.Parent.LobbyQueueService)

export type MatchServiceDeps = {
	dataService: DataService.DataServiceInstance?,
	economyService: EconomyService.EconomyServiceInstance?,
	monetizationService: MonetizationService.MonetizationServiceInstance?,
	funnelService: FunnelTelemetryService.FunnelTelemetryServiceInstance?,
	ghostService: GhostReplayService.GhostReplayServiceInstance?,
	tournamentService: TournamentService.TournamentServiceInstance?,
	retentionService: RetentionService.RetentionServiceInstance?,
	environmentService: EnvironmentService.EnvironmentServiceInstance?,
	lobbyQueueService: LobbyQueueService.LobbyQueueServiceInstance?,
}

local BOT_NAMES = {
	"ApexBot_Vanguard",
	"ApexBot_Zephyr",
	"ApexBot_Pulse",
	"ApexBot_Aero",
	"ApexBot_Colossus",
	"ApexBot_Flashpoint",
	"ApexBot_Ironclad",
	"ApexBot_Pace",
}

local SNAPSHOT_INTERVAL_SEC = 0.05 -- 20 Hz 32-byte UnreliableRemoteEvent

local MatchService = {}
MatchService.__index = MatchService

export type MatchServiceInstance = typeof(setmetatable(
	{} :: {
		_remotes: Remotes.RemoteHandles?,
		_janitor: any,
		_roundJanitor: any,
		_sanity: SanityValidator.SanityValidatorInstance,
		_antiMacro: AntiMacroDetector.AntiMacroDetectorInstance,
		_event: IEventModule.IEventModule,
		_selectedEventId: string,
		_phase: GameTypes.MatchPhase,
		_roundNumber: number,
		_phaseElapsedSec: number,
		_phaseDurationSec: number,
		_raceElapsedSec: number,
		_snapshotAccumSec: number,
		_brakeFinalSnapshotResent: boolean,
		_brakeFinalSnapshotElapsedSec: number,
		_snapshotBuf: buffer,
		_playerLanes: { [number]: number },
		_lastPulse: { [number]: number },
		_activeHeatUserIds: { number },
		_parkedHeatUserIds: { number },
		_playerArchetypes: { [number]: string },
		_playerCoinHistory: { [number]: { SanityValidator.CurrencyGrantRecord } },
		_playerCoins: { [number]: number },
		_playerRaceCount: { [number]: number },
		_activeMode: GameTypes.GameModeId,
		_queuedModeId: GameTypes.GameModeId?,
		_queuedEventId: string?,
		_pendingRetryUsers: { [number]: { modeId: GameTypes.GameModeId, eventId: string } },
		_playerPreferredMode: { [number]: GameTypes.GameModeId },
		_playerPreferredEvent: { [number]: string },
		_series: FriendlySeries.State?,
		_competitionId: number,
		_revision: number,
		_latestResult: any,
		_previousFriendly: { string },
		_playlist: { string },
		_roster: { GameTypes.LaneRosterEntry },
		_sessionWorldRecordByEvent: { [string]: number },
		_sessionWorldRecordHolderByEvent: { [string]: string },
		_latestChampionText: string?,
		_dataService: DataService.DataServiceInstance?,
		_economyService: EconomyService.EconomyServiceInstance?,
		_monetizationService: MonetizationService.MonetizationServiceInstance?,
		_funnelService: FunnelTelemetryService.FunnelTelemetryServiceInstance?,
		_ghostService: GhostReplayService.GhostReplayServiceInstance?,
		_tournamentService: TournamentService.TournamentServiceInstance?,
		_retentionService: RetentionService.RetentionServiceInstance?,
		_environmentService: EnvironmentService.EnvironmentServiceInstance?,
		_lobbyQueueService: LobbyQueueService.LobbyQueueServiceInstance?,
	},
	MatchService
))

function MatchService.new(): MatchServiceInstance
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

	local antiMacro = AntiMacroDetector.new({
		slidingWindowSec = ActiveProfile.security.antiMacroSlidingWindowSec,
		maxInputsPerSec = ActiveProfile.security.antiMacroMaxInputsPerSec,
		minIntervalStdDevMs = ActiveProfile.security.antiMacroMinIntervalStdDevMs,
		entropySampleSize = ActiveProfile.security.antiMacroEntropySampleSize,
		penaltyMult = ActiveProfile.security.antiMacroPenaltyMult,
		entropyMinCheckHz = 9.0,
		jitterGracePulses = ActiveProfile.security.antiMacroJitterGracePulses,
	})

	-- Fix #3 (TASK-040): Persist session World Records per event so switching IEventModule NEVER resets WRs!
	local sessionWr: { [string]: number } = {}
	local sessionHolder: { [string]: string } = {}
	for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
		sessionWr[ev.id] = ev.defaultWorldRecord
		sessionHolder[ev.id] = "ApexPace_WR"
	end

	return setmetatable({
		_remotes = nil :: Remotes.RemoteHandles?,
		_janitor = Janitor.new(),
		_roundJanitor = Janitor.new(),
		_sanity = sanity,
		_antiMacro = antiMacro,
		_event = EventRegistry.CreateEvent(Catalog.defaultId),
		_selectedEventId = Catalog.defaultId,
		_phase = "LOBBY" :: GameTypes.MatchPhase,
		_roundNumber = 0,
		_phaseElapsedSec = 0,
		_phaseDurationSec = ActiveProfile.session.lobbyWaitSec,
		_raceElapsedSec = 0,
		_snapshotAccumSec = 0,
		_brakeFinalSnapshotResent = false,
		_brakeFinalSnapshotElapsedSec = 0,
		_snapshotBuf = buffer.create(NetworkSchema.RACE_SNAPSHOT_BYTES),
		_playerLanes = {} :: { [number]: number },
		_lastPulse = {} :: { [number]: number },
		_activeHeatUserIds = {} :: { number },
		_parkedHeatUserIds = {} :: { number },
		_playerArchetypes = {} :: { [number]: string },
		_playerCoinHistory = {} :: { [number]: { SanityValidator.CurrencyGrantRecord } },
		_playerCoins = {} :: { [number]: number },
		_playerRaceCount = {} :: { [number]: number },
		_activeMode = "CASUAL_HEAT" :: GameTypes.GameModeId,
		_queuedModeId = nil :: GameTypes.GameModeId?,
		_queuedEventId = nil :: string?,
		_pendingRetryUsers = {} :: { [number]: { modeId: GameTypes.GameModeId, eventId: string } },
		_playerPreferredMode = {} :: { [number]: GameTypes.GameModeId },
		_playerPreferredEvent = {} :: { [number]: string },
		_series = nil :: FriendlySeries.State?,
		_competitionId = 0,
		_revision = 0,
		_latestResult = nil :: any,
		_previousFriendly = {} :: { string },
		_playlist = {} :: { string },
		_roster = {} :: { GameTypes.LaneRosterEntry },
		_sessionWorldRecordByEvent = sessionWr,
		_sessionWorldRecordHolderByEvent = sessionHolder,
		_latestChampionText = nil :: string?,
		_dataService = nil :: DataService.DataServiceInstance?,
		_economyService = nil :: EconomyService.EconomyServiceInstance?,
		_monetizationService = nil :: MonetizationService.MonetizationServiceInstance?,
		_funnelService = nil :: FunnelTelemetryService.FunnelTelemetryServiceInstance?,
		_ghostService = nil :: GhostReplayService.GhostReplayServiceInstance?,
		_tournamentService = nil :: TournamentService.TournamentServiceInstance?,
		_retentionService = nil :: RetentionService.RetentionServiceInstance?,
		_environmentService = nil :: EnvironmentService.EnvironmentServiceInstance?,
		_lobbyQueueService = nil :: LobbyQueueService.LobbyQueueServiceInstance?,
	}, MatchService)
end

function MatchService.NotifyChampionCrowned(
	self: MatchServiceInstance,
	championName: string,
	formattedScore: string
)
	self._latestChampionText = string.format(
		"LATEST KNOCKOUT CHAMPION: %s (%s)!",
		string.upper(championName),
		formattedScore
	)
	self:_refreshJumbotron()
end

function MatchService.NotifyGlobalRankedBestLoaded(
	self: MatchServiceInstance,
	eventId: string,
	holderName: string,
	scoreValue: number
)
	local direction: GameTypes.ScoreDirection = "lower_is_better"
	for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
		if ev.id == eventId then
			direction = ev.scoreDirection :: GameTypes.ScoreDirection
			break
		end
	end
	local currentBest = self._sessionWorldRecordByEvent[eventId]
	if
		currentBest == nil
		or VerdictEngine.IsStrictlyBetterScore(scoreValue, currentBest, direction)
	then
		self._sessionWorldRecordByEvent[eventId] = scoreValue
		self._sessionWorldRecordHolderByEvent[eventId] = holderName
		self:_refreshJumbotron()
	end
end

function MatchService._areAllParticipantsReadyForRetry(self: MatchServiceInstance): boolean
	if
		not Policy.retryAction(
			self._activeMode,
			not self._series or self._series.index == #self._playlist
		)
	then
		return false
	end
	if self._phaseElapsedSec < 2 or next(self._pendingRetryUsers) == nil then
		return false
	end
	local connectedIds: { number } = {}
	for _, uid in ipairs(self._activeHeatUserIds) do
		if self._playerLanes[uid] ~= nil and Players:GetPlayerByUserId(uid) ~= nil then
			table.insert(connectedIds, uid)
		end
	end
	-- TASK-041B [FIX-4]: Pass self._phaseElapsedSec directly into pure QueueManager.IsRetryTransitionReady
	return QueueManager.IsRetryTransitionReady(
		self._phaseElapsedSec,
		2.0,
		connectedIds,
		self._pendingRetryUsers
	)
end

function MatchService._refreshJumbotron(self: MatchServiceInstance)
	if not self._environmentService then
		return
	end
	local records: { EnvironmentService.JumbotronRecord } = {}
	for _, ev in ActiveProfile.stagesOrEvents do
		local pack = Catalog.packs[ev.id]
		if not pack then
			continue
		end
		local wr = self._sessionWorldRecordByEvent[ev.id] or ev.defaultWorldRecord
		local holder = self._sessionWorldRecordHolderByEvent[ev.id] or "ApexPace_WR"
		table.insert(records, {
			eventId = ev.id,
			displayName = pack.label,
			holderName = holder,
			scoreValue = wr,
			scoreUnit = ev.scoreUnit,
		})
	end
	self._environmentService:UpdateJumbotron(records, self._latestChampionText)
end

local function sendState(self: MatchServiceInstance, player: Player?)
	if not self._remotes then
		return
	end
	local target: number? = nil
	if self._event.EventId == "slice_01_turbo_sprint" then
		for _, ev in ActiveProfile.stagesOrEvents do
			if ev.id == self._event.EventId then
				target = VerdictEngine.GetQualifyingThreshold({
					scoreDirection = self._event.ScoreDirection,
					defaultWorldRecord = ev.defaultWorldRecord,
					qualifyingByDifficulty = ev.qualifyingByDifficulty,
					qualifyingMediumByLevel = ev.qualifyingMediumByLevel,
				}, "MEDIUM", Policy.level(self._activeMode, self._roundNumber))
				break
			end
		end
	end
	local finishedLanes: { [string]: boolean }? = nil
	if self._phase == "BRAKE_COAST" then
		local flags: { [string]: boolean } = {}
		for _, lane in self._event:GetSnapshot(self._raceElapsedSec).lanes do
			flags[tostring(lane.laneIndex)] = lane.isFinished
		end
		finishedLanes = flags
	end
	local retry = if self._phase == "JUDGING"
			and Policy.retryAction(
					self._activeMode,
					not self._series or self._series.index == #self._playlist
				)
				~= nil
		then QueueManager.RetryStatus(self._playerLanes, self._pendingRetryUsers)
		else nil
	self._revision += 1
	local packet = {
		competitionId = self._competitionId,
		revision = self._revision,
		rulesVersion = if self._activeMode == "GRAND_PRIX"
			then ActiveProfile.session.grandPrix.version
			else nil,
		retry = retry,
		finishedLanes = finishedLanes,
		qualifyingTarget = target,
		phase = self._phase,
		roundNumber = self._roundNumber,
		modeId = self._activeMode,
		queuedModeId = self._queuedModeId,
		queuedEventId = self._queuedEventId,
		eventId = self._event.EventId,
		eventDisplayName = self._event.DisplayName,
		scoreUnit = self._event.ScoreUnit,
		scoreDirection = self._event.ScoreDirection,
		selectedEventId = self._selectedEventId,
		serverTime = os.clock(),
		phaseDurationSec = self._phaseDurationSec,
		phaseElapsedSec = self._phaseElapsedSec,
		laneRoster = self._roster,
		seriesIndex = if self._series then self._series.index else nil,
		seriesTotal = if self._series then #self._playlist else nil,
		seriesEvents = if self._series then self._playlist else nil,
	}
	if player then
		self._remotes.StateSync:FireClient(player, packet)
		if self._phase == "JUDGING" and self._latestResult and self._activeMode == "GRAND_PRIX" then
			self._remotes.VerdictSync:FireClient(player, self._latestResult)
		end
	else
		self._remotes.StateSync:FireAllClients(packet)
	end
end

function MatchService._broadcastState(self: MatchServiceInstance, durationSec: number)
	self._phaseDurationSec = durationSec
	sendState(self, nil)
end

function MatchService._wireEventCallbacks(self: MatchServiceInstance)
	self._event:SetTelemetryCallbacks(function(userId: number)
		if not self._playerLanes[userId] then
			return
		end
		if self._funnelService then
			self._funnelService:RecordStepByUserId(userId, 3)
		end
		if self._retentionService and Policy.grantsRewards(self._activeMode) then
			self._retentionService:OnOverdriveTriggered(userId)
		end
	end, function(userId: number, _scoreValue: number)
		if not self._playerLanes[userId] then
			return
		end
		if self._funnelService then
			self._funnelService:RecordStepByUserId(userId, 4)
		end
	end)
end

function MatchService._switchActiveEvent(self: MatchServiceInstance, targetEventId: string)
	if self._event.EventId == targetEventId then
		return
	end
	self._event:Cleanup()
	self._event = EventRegistry.CreateEvent(targetEventId)
	self:_wireEventCallbacks()
	print(
		string.format(
			"[MatchService] Active IEventModule switched -> %s (%s)",
			self._event.EventId,
			self._event.DisplayName
		)
	)
end

function MatchService._resolveParticipantPlayers(
	_self: MatchServiceInstance,
	participantUserIds: { number }?
): { Player }
	local out: { Player } = {}
	if participantUserIds and #participantUserIds > 0 then
		for _, uid in ipairs(participantUserIds) do
			local p = Players:GetPlayerByUserId(uid)
			if p then
				table.insert(out, p)
			end
		end
	else
		for _, p in ipairs(Players:GetPlayers()) do
			table.insert(out, p)
		end
	end
	return out
end

function MatchService._buildRoster(
	self: MatchServiceInstance,
	participantUserIds: { number }?
): { GameTypes.LaneRosterEntry }
	local selectedPlayers = self:_resolveParticipantPlayers(participantUserIds)
	self._playerLanes = {}
	self._activeHeatUserIds = {}

	if self._activeMode == "KNOCKOUT_TOURNAMENT" and self._tournamentService then
		local tRoster = self._tournamentService:PrepareRoundRoster(selectedPlayers)
		for _, entry in ipairs(tRoster) do
			if not entry.isBot and entry.userId then
				self._playerLanes[entry.userId] = entry.laneIndex
				table.insert(self._activeHeatUserIds, entry.userId)
				self._antiMacro:ResetPlayer(entry.userId)
			end
		end
		return tRoster
	end

	local roster: { GameTypes.LaneRosterEntry } = {}
	local maxLanes = ActiveProfile.session.maxPlayersPerMatch
	local laneIdx = 1
	local useFtueBotMix = false

	for _, player in ipairs(selectedPlayers) do
		if laneIdx > maxLanes then
			break
		end
		local persistedArch: string? = nil
		local avatarDisplayMode: "NATIVE_AVATAR" | "CHARACTER_SKIN" = "NATIVE_AVATAR"
		local equippedCompanionId: string? = nil
		if self._dataService then
			local prof = self._dataService:GetProfileData(player)
			if prof then
				persistedArch = prof.equippedArchetype
				avatarDisplayMode = prof.avatarDisplayMode
				equippedCompanionId = prof.equippedCompanionId
				if prof.racesCompleted < 2 then
					useFtueBotMix = true
				end
			end
		end
		local archId = persistedArch
			or self._playerArchetypes[player.UserId]
			or "archetype_allrounder"
		self._playerLanes[player.UserId] = laneIdx
		table.insert(self._activeHeatUserIds, player.UserId)
		self._antiMacro:ResetPlayer(player.UserId)
		table.insert(roster, {
			laneIndex = laneIdx,
			userId = player.UserId,
			displayName = player.Name,
			archetypeId = archId,
			isBot = false,
			botSkillTier = nil,
			avatarDisplayMode = avatarDisplayMode,
			equippedCompanionId = equippedCompanionId,
		})
		laneIdx += 1
	end

	if not Policy.needsBots(self._activeMode, #roster) then
		return roster
	end

	-- Automatic AI Bot Backfill up to 8 lanes using parameterized modeBotMix
	if ActiveProfile.session.aiBotBackfill then
		local mixName = if useFtueBotMix then "ftueFirstTwoHeats" else "casualHeat"
		local tierMix = if useFtueBotMix
			then ActiveProfile.aiBotController.modeBotMix.ftueFirstTwoHeats
			else ActiveProfile.aiBotController.modeBotMix.casualHeat
		print(string.format("[MatchService] Mode=%s | BotMix=%s", self._activeMode, mixName))

		local botCounter = 1
		while laneIdx <= maxLanes do
			local archSpec =
				ActiveProfile.archetypes[((botCounter - 1) % #ActiveProfile.archetypes) + 1]
			local botTier = tierMix[((botCounter - 1) % #tierMix) + 1]
			table.insert(roster, {
				laneIndex = laneIdx,
				userId = nil,
				displayName = BOT_NAMES[((botCounter - 1) % #BOT_NAMES) + 1],
				archetypeId = archSpec.id,
				isBot = true,
				botSkillTier = botTier,
			})
			laneIdx += 1
			botCounter += 1
		end
	end

	return roster
end

function MatchService._grantSafeCoins(
	self: MatchServiceInstance,
	userId: number,
	sourceId: string,
	amount: number
): number
	local mult = 1.0
	local player = Players:GetPlayerByUserId(userId)
	if self._monetizationService and player then
		mult *= self._monetizationService:GetCoinEarnMultiplier(player)
	end
	if self._lobbyQueueService then
		mult *= self._lobbyQueueService:GetPartyCoinMultiplier(userId, self._activeHeatUserIds)
	end
	local finalAmount = math.floor(amount * mult + 0.5)

	if self._economyService then
		return self._economyService:GrantCurrencyByUserId(
			userId,
			"soft_coin",
			sourceId,
			finalAmount
		)
	end

	local nowSec = os.clock()
	local history = self._playerCoinHistory[userId]
	if not history then
		history = {}
		self._playerCoinHistory[userId] = history
	end
	while #history > 0 and (nowSec - history[1].timestampSec) > 60 do
		table.remove(history, 1)
	end
	local balance = self._playerCoins[userId] or 0
	local check = self._sanity:ValidateCurrencyGrant(
		sourceId,
		finalAmount,
		history,
		nowSec,
		"soft_coin",
		balance
	)
	if not check.allowed then
		warn(
			string.format(
				"[MatchService] Blocked coin grant (%s) for %d: %s",
				sourceId,
				userId,
				check.reason
			)
		)
		return 0
	end
	table.insert(history, { timestampSec = nowSec, amount = finalAmount })
	self._playerCoins[userId] = balance + finalAmount
	return finalAmount
end

function MatchService._parkParticipatingPlayersForRace(self: MatchServiceInstance)
	if not self._environmentService then
		return
	end
	table.clear(self._parkedHeatUserIds)
	local parkedSet: { [number]: boolean } = {}
	for _, entry in ipairs(self._roster) do
		if not entry.isBot and entry.userId then
			local p = Players:GetPlayerByUserId(entry.userId)
			if p then
				self._environmentService:TeleportPlayerToRaceDeck(p, entry.laneIndex)
				parkedSet[entry.userId] = true
				table.insert(self._parkedHeatUserIds, entry.userId)
			end
		end
	end
	-- [P0-3]: Also safely park connected eliminated Knockout spectators on StadiumViewingDeck
	-- so blind WASD movement while watching Spectator Cam can NEVER walk into Lobby pods!
	if self._activeMode == "KNOCKOUT_TOURNAMENT" and self._tournamentService then
		for _, specUid in ipairs(self._tournamentService:GetEliminatedUserIds()) do
			if not parkedSet[specUid] then
				local p = Players:GetPlayerByUserId(specUid)
				if p then
					local slotIdx = (#self._parkedHeatUserIds % GameTypes.MAX_LANES) + 1
					self._environmentService:TeleportPlayerToRaceDeck(p, slotIdx)
					parkedSet[specUid] = true
					table.insert(self._parkedHeatUserIds, specUid)
				end
			end
		end
	end
end

function MatchService._returnParticipatingPlayersToLobby(self: MatchServiceInstance)
	if not self._environmentService then
		return
	end
	local returnedSet: { [number]: boolean } = {}
	for _, uid in ipairs(self._parkedHeatUserIds) do
		returnedSet[uid] = true
		local p = Players:GetPlayerByUserId(uid)
		if p and self._playerLanes[uid] then
			self._environmentService:TeleportPlayerToLobby(p)
		end
	end
	for _, uid in ipairs(self._activeHeatUserIds) do
		if not returnedSet[uid] and self._playerLanes[uid] ~= nil then
			returnedSet[uid] = true
			local p = Players:GetPlayerByUserId(uid)
			if p then
				self._environmentService:TeleportPlayerToLobby(p)
			end
		end
	end
	table.clear(self._parkedHeatUserIds)
end

function MatchService._transition(
	self: MatchServiceInstance,
	nextPhase: GameTypes.MatchPhase,
	participantUserIds: { number }?
)
	local prevPhase = self._phase
	self._phase = nextPhase
	if self._tournamentService then
		self._tournamentService:SetCheerWindow(nextPhase)
	end
	self._phaseElapsedSec = 0
	print(
		string.format(
			"[MatchService] Round %d -> Phase %s",
			if nextPhase == "COUNTDOWN" then self._roundNumber + 1 else self._roundNumber,
			nextPhase
		)
	)

	local isMidKnockout = self._activeMode == "KNOCKOUT_TOURNAMENT"
		and self._tournamentService ~= nil
		and self._tournamentService:IsActive()
	if nextPhase == "LOBBY" then
		if self._lobbyQueueService then
			self._lobbyQueueService:SetMatchBusy(isMidKnockout)
		end
		if not isMidKnockout and self._queuedModeId then
			local prevMode = self._activeMode
			self._activeMode = self._queuedModeId
			self._queuedModeId = nil
			if
				prevMode == "KNOCKOUT_TOURNAMENT"
				and self._activeMode ~= "KNOCKOUT_TOURNAMENT"
				and self._tournamentService
			then
				self._tournamentService:Reset()
			end
		end
		if self._queuedEventId then
			self._selectedEventId = self._queuedEventId
			self._queuedEventId = nil
		end
		self._series = nil
		self._latestResult = nil
		self._roster = {}
		self._playerLanes = {}
		self._activeHeatUserIds = {}
		self:_broadcastState(ActiveProfile.session.lobbyWaitSec)

		if not isMidKnockout and self._lobbyQueueService then
			local retries = table.clone(self._pendingRetryUsers)
			table.clear(self._pendingRetryUsers)
			for uid, info in pairs(retries) do
				local p = Players:GetPlayerByUserId(uid)
				if p and Policy.retryAction(info.modeId, true) then
					self._lobbyQueueService:EnqueuePlayerForRetry(p, info.modeId, info.eventId)
				end
			end
		else
			table.clear(self._pendingRetryUsers)
		end
	elseif nextPhase == "COUNTDOWN" then
		-- TASK-041 [P1-3]: Zero-Human Ghost Heat Guard for opt-in queue batches
		if participantUserIds ~= nil then
			local connectedBatch = self:_resolveParticipantPlayers(participantUserIds)
			if
				#connectedBatch == 0
				or (not self._series and #connectedBatch < Policy.minimum(self._activeMode))
			then
				print(
					"[MatchService] Aborting COUNTDOWN: 0 connected human participants in opt-in batch -> LOBBY"
				)
				self:_transition("LOBBY")
				return
			end
		end

		table.clear(self._pendingRetryUsers)
		if self._lobbyQueueService then
			self._lobbyQueueService:SetMatchBusy(true)
		end
		if not isMidKnockout and self._queuedModeId and not Policy.isSeries(self._activeMode) then
			local prevMode = self._activeMode
			self._activeMode = self._queuedModeId
			self._queuedModeId = nil
			if
				prevMode == "KNOCKOUT_TOURNAMENT"
				and self._activeMode ~= "KNOCKOUT_TOURNAMENT"
				and self._tournamentService
			then
				self._tournamentService:Reset()
			end
		end
		if self._queuedEventId then
			self._selectedEventId = self._queuedEventId
			self._queuedEventId = nil
		end

		self._roundNumber += 1
		if not self._series and not isMidKnockout then
			self._competitionId = self._roundNumber
		end
		self._latestResult = nil
		table.clear(self._lastPulse)
		local series = self._series
		if series then
			local remaining: { GameTypes.LaneRosterEntry } = {}
			self._activeHeatUserIds = {}
			self._playerLanes = {}
			for _, entry in self._roster do
				local uid = entry.userId
				if uid and series.withdrawn[tostring(uid)] then
					continue
				end
				local copy = table.clone(entry)
				copy.laneIndex = #remaining + 1
				table.insert(remaining, copy)
				if uid then
					self._playerLanes[uid] = copy.laneIndex
					table.insert(self._activeHeatUserIds, uid)
					self._antiMacro:ResetPlayer(uid)
				end
			end
			self._roster = remaining
		else
			self._roster = self:_buildRoster(participantUserIds)
			if Policy.isSeries(self._activeMode) then
				if self._activeMode == "GRAND_PRIX" then
					self._playlist = table.clone(ActiveProfile.session.grandPrix.rotation)
				else
					self._playlist = Playlist.Build(
						Catalog.friendly,
						Catalog.enabled,
						self._previousFriendly,
						draw
					)
					self._previousFriendly = self._playlist
				end
				series = FriendlySeries.New(self._roster)
				self._series = series
			end
		end
		local targetEventId = if series
			then self._playlist[series.index]
			elseif
				self._activeMode == "KNOCKOUT_TOURNAMENT" and self._tournamentService
			then self._tournamentService:GetActiveRoundEventId()
			else self._selectedEventId
		self:_switchActiveEvent(targetEventId)
		self._event:Prepare({
			eventId = self._event.EventId,
			modeId = self._activeMode,
			difficulty = "MEDIUM",
			levelIndex = Policy.level(self._activeMode, self._roundNumber),
		}, self._roster)

		self:_parkParticipatingPlayersForRace()

		if self._ghostService then
			local humanIds: { number } = {}
			local rankedPlayers: { Player } = {}
			for _, entry in ipairs(self._roster) do
				if not entry.isBot and entry.userId then
					table.insert(humanIds, entry.userId)
					local p = Players:GetPlayerByUserId(entry.userId)
					if p then
						table.insert(rankedPlayers, p)
					end
				end
			end
			self._ghostService:BeginRecording(
				if Policy.officialRecords(self._activeMode) then humanIds else {}
			)
			if Policy.officialRecords(self._activeMode) then
				self._ghostService:StreamGhostsForRanked(self._event.EventId, rankedPlayers)
			else
				self._ghostService:ClearClientGhosts()
			end
		end

		self:_broadcastState(ActiveProfile.session.countdownSec)
	elseif nextPhase == "GO_LAUNCH" then
		self._raceElapsedSec = 0
		self._snapshotAccumSec = 0
		if self._funnelService then
			for _, entry in ipairs(self._roster) do
				if not entry.isBot and entry.userId then
					local nextCount = (self._playerRaceCount[entry.userId] or 0) + 1
					self._playerRaceCount[entry.userId] = nextCount
					if nextCount == 1 then
						self._funnelService:RecordStepByUserId(entry.userId, 2)
					elseif nextCount >= 2 then
						self._funnelService:RecordStepByUserId(entry.userId, 5)
					end
				end
			end
		end
		self:_broadcastState(ActiveProfile.session.goLaunchBurstSec)
	elseif nextPhase == "ACTIVE" then
		if prevPhase ~= "GO_LAUNCH" then
			self._raceElapsedSec = 0
			self._snapshotAccumSec = 0
		end
		self:_broadcastState(self._event.DurationSec)
	elseif nextPhase == "BRAKE_COAST" then
		self._event:LockUnfinishedOnTimeout()
		self._brakeFinalSnapshotResent = false
		self._brakeFinalSnapshotElapsedSec = self._raceElapsedSec
		-- TASK-041 [P1-2] & TASK-041B [FIX-4]: Emit final authoritative RaceSnapshot immediately (+ redundant confirmation at +0.15s)
		if self._remotes then
			self._event:WriteSnapshot(self._raceElapsedSec, self._snapshotBuf)
			self._remotes.RaceSnapshot:FireAllClients(self._snapshotBuf, self._roundNumber)
		end
		self:_broadcastState(ActiveProfile.session.finishCoastHoldSec)
	elseif nextPhase == "JUDGING" then
		self:_broadcastState(ActiveProfile.session.resultScreenSec)
		-- Fix #3 (TASK-040): Pass persistent session World Record so switching events NEVER resets WR!
		local currentSessionWr = self._sessionWorldRecordByEvent[self._event.EventId]
		local verdicts = self._event:EvaluateVerdicts(
			"MEDIUM",
			Policy.level(self._activeMode, self._roundNumber),
			currentSessionWr
		)
		local rewardMap: { [number]: number } = {}
		local medalsMap: { [number]: number } = {}
		local pbMap: { [number]: boolean } = {}
		local previousByUser: { [number]: number } = {}
		local rewards = ActiveProfile.economy.matchRewards
		local unitSuffix = self._event.ScoreUnit
		local series = self._series
		-- A departing runner must not occupy a podium slot or inflate bonus eligibility.
		for i = #verdicts, 1, -1 do
			local v = verdicts[i]
			local uid = v.userId
			if uid and self._playerLanes[uid] ~= v.laneIndex then
				table.remove(verdicts, i)
			end
		end
		local standings: any = if series and self._activeMode == "GRAND_PRIX"
			then GrandPrix.finish(
				series,
				self._event.ScoreDirection == "higher_is_better",
				verdicts,
				self._playlist
			)
			elseif series then FriendlySeries.Finish(
				series,
				self._event.ScoreDirection == "higher_is_better",
				verdicts,
				self._playlist
			)
			else nil

		for index, v in ipairs(verdicts) do
			if not Policy.grantsRewards(self._activeMode) then
				rewardMap[v.laneIndex] = 0
				continue
			end
			local rank, podiumBonus = VerdictEngine.PodiumAward(
				self._activeMode,
				verdicts,
				index,
				rewards.podiumBonusCoins
			)
			if v.userId ~= nil or v.laneIndex == 1 then
				print(
					string.format(
						"[MatchService] Round %d (%s) Lane %d VERDICT=%s | Score=%.2f%s | Rank=#%d",
						self._roundNumber,
						self._event.EventId,
						v.laneIndex,
						v.verdict,
						v.scoreValue,
						unitSuffix,
						rank
					)
				)
			end
			if v.userId ~= nil and v.incompleteReason then
				rewardMap[v.laneIndex] = 0
				continue
			end
			if v.userId ~= nil then
				if self._funnelService then
					self._funnelService:RecordStepByUserId(v.userId, 4)
				end
				if self._retentionService then
					self._retentionService:OnHeatFinished(
						v.userId,
						v.scoreValue,
						self._event.EventId,
						unitSuffix
					)
				end

				local isQualified = (v.verdict == "QUALIFIED" or v.verdict == "NEW_WORLD_RECORD")
				local earned =
					self:_grantSafeCoins(v.userId, "match_completion", rewards.participationCoins)
				if isQualified then
					earned += self:_grantSafeCoins(
						v.userId,
						"event_qualify_bonus",
						rewards.qualifyBonusCoins
					)
				end
				if
					v.verdict == "NEW_WORLD_RECORD"
					and VerdictEngine.CanClaimOfficialWorldRecord(self._activeMode, v.rankedValid)
				then
					local wrPlayer = Players:GetPlayerByUserId(v.userId)
					local wrName = if wrPlayer then wrPlayer.Name else tostring(v.userId)
					-- Persist new session WR cleanly across event switches; guard multi-WR ties in same heat
					local prevBest = self._sessionWorldRecordByEvent[self._event.EventId]
					if
						prevBest == nil
						or VerdictEngine.IsStrictlyBetterScore(
							v.scoreValue,
							prevBest,
							self._event.ScoreDirection
						)
					then
						self._sessionWorldRecordByEvent[self._event.EventId] = v.scoreValue
						self._sessionWorldRecordHolderByEvent[self._event.EventId] = wrName
					end

					if self._economyService then
						local grantedMedals = self._economyService:GrantCurrencyByUserId(
							v.userId,
							"prestige_token",
							"world_record_bonus",
							rewards.serverRecordBonusMedals
						)
						if grantedMedals > 0 then
							medalsMap[v.laneIndex] = grantedMedals
						end
					end
					if self._retentionService then
						self._retentionService:BroadcastBanner(
							"NEW_WORLD_RECORD",
							if unitSuffix == "pts"
								then string.format("NEW WORLD RECORD! %d pts", v.scoreValue)
								else string.format(
									"NEW WORLD RECORD! %.2f%s",
									v.scoreValue,
									unitSuffix
								),
							string.format(
								"%s shattered the %s record!",
								wrName,
								self._event.DisplayName
							)
						)
					end
				end

				if podiumBonus > 0 then
					earned += self:_grantSafeCoins(v.userId, "match_completion", podiumBonus)
				end

				local isPersonalBest = false
				if self._dataService then
					local prof = self._dataService:GetProfileDataByUserId(v.userId)
					if prof then
						prof.racesCompleted += 1
						local pbOutcome = DailyRetention.EvaluatePersonalBest(
							prof,
							self._event.EventId,
							v.scoreValue,
							nil,
							v.verdict,
							self._event.ScoreDirection
						)
						if pbOutcome.previousBestSec then
							previousByUser[v.userId] = pbOutcome.previousBestSec
						end
						local pbPaid = 0
						if pbOutcome.isPersonalBest then
							isPersonalBest = true
							pbMap[v.laneIndex] = true
							pbPaid = self:_grantSafeCoins(
								v.userId,
								"personal_best_bonus",
								pbOutcome.bonusCoins
							)
							earned += pbPaid
							print(
								string.format(
									"[MatchService] NEW PERSONAL BEST for User %d (%s): %.2f%s (+%d Apex Coins)",
									v.userId,
									self._event.EventId,
									pbOutcome.newBestSec,
									unitSuffix,
									pbPaid
								)
							)
						end
						if pbPaid == 0 then
							local connected = Players:GetPlayerByUserId(v.userId)
							if connected then
								self._dataService:SyncPlayer(connected)
							end
						end
					end
				end

				if self._ghostService and Policy.officialRecords(self._activeMode) then
					local pObj = Players:GetPlayerByUserId(v.userId)
					local pName = if pObj then pObj.Name else tostring(v.userId)
					self._ghostService:FinalizeLaneGhost(
						v.userId,
						pName,
						self._event.EventId,
						v.scoreValue,
						isPersonalBest,
						self._event.ScoreDirection,
						isQualified,
						self._activeMode,
						v.rankedValid
					)
				end

				rewardMap[v.laneIndex] = earned
			end
		end

		if self._activeMode == "KNOCKOUT_TOURNAMENT" and self._tournamentService then
			self._tournamentService:ResolveRoundVerdicts(
				verdicts,
				self._event.ScoreDirection,
				unitSuffix
			)
		end

		self:_refreshJumbotron()

		if self._remotes then
			for _, player in Players:GetPlayers() do
				local result = {
					competitionId = self._competitionId,
					revision = self._revision,
					series = standings,
					previousBest = previousByUser[player.UserId],
					roundNumber = self._roundNumber,
					modeId = self._activeMode,
					eventId = self._event.EventId,
					eventDisplayName = self._event.DisplayName,
					scoreUnit = unitSuffix,
					verdicts = verdicts,
					coinsAwardedByLane = rewardMap,
					medalsAwardedByLane = medalsMap,
					personalBestByLane = pbMap,
				}
				if self._activeMode == "GRAND_PRIX" then
					self._latestResult = result
				end
				self._remotes.VerdictSync:FireClient(player, result)
			end
		end
	elseif nextPhase == "RESET" then
		self._event:Cleanup()
		self._roundJanitor:Cleanup()
		self:_returnParticipatingPlayersToLobby()
		local leftover = workspace:FindFirstChild("ActiveArena")
		local hubPresent = workspace:FindFirstChild("HeliosLobbyHub") ~= nil
		print(
			string.format(
				"[MatchService] Round %d RESET complete | ActiveArenaPresent=%s | HeliosLobbyHubPresent=%s",
				self._roundNumber,
				tostring(leftover ~= nil),
				tostring(hubPresent)
			)
		)
		self:_broadcastState(0.5)
	end
end

function MatchService.Init(
	self: MatchServiceInstance,
	remotes: Remotes.RemoteHandles,
	deps: MatchServiceDeps?
)
	self._remotes = remotes
	if deps then
		self._dataService = deps.dataService
		self._economyService = deps.economyService
		self._monetizationService = deps.monetizationService
		self._funnelService = deps.funnelService
		self._ghostService = deps.ghostService
		self._tournamentService = deps.tournamentService
		self._retentionService = deps.retentionService
		self._environmentService = deps.environmentService
		self._lobbyQueueService = deps.lobbyQueueService
	end

	self:_wireEventCallbacks()

	if self._economyService then
		self._economyService:SetLoadoutChangedCallback(function(player: Player, archetypeId: string)
			self._playerArchetypes[player.UserId] = archetypeId
		end)
	end

	if self._tournamentService then
		self._tournamentService:SetOnTournamentAbortedCallback(function()
			if
				self._phase == "LOBBY"
				and self._activeMode == "KNOCKOUT_TOURNAMENT"
				and self._lobbyQueueService
			then
				self._lobbyQueueService:SetMatchBusy(false)
			end
			if
				self._activeMode == "KNOCKOUT_TOURNAMENT"
				and self._phase ~= "LOBBY"
				and self._phase ~= "RESET"
			then
				print(
					"[MatchService] Knockout Tournament aborted (0 remaining humans/spectators) -> RESET"
				)
				self:_transition("RESET")
			end
		end)
	end

	self._janitor:Add(
		remotes.MashPulse.OnServerEvent:Connect(function(player: Player, rawBuf: any, round: any)
			if self._phase ~= "ACTIVE" and self._phase ~= "GO_LAUNCH" then
				return
			end
			local nowSec = os.clock()
			if not self._sanity:ConsumeRateLimit(player.UserId, "MashPulse", nowSec) then
				return
			end
			if type(rawBuf) ~= "buffer" or buffer.len(rawBuf) ~= NetworkSchema.MASH_PULSE_BYTES then
				return
			end
			local packet = NetworkSchema.UnpackMashPulse(rawBuf)
			if not SanityValidator.IsFiniteNumber(packet.clientElapsedSec) then
				return
			end
			local laneIdx = self._playerLanes[player.UserId]
			if not laneIdx then
				return
			end

			local uid = player.UserId
			if
				not NetworkSchema.AcceptPulse(
					packet.actionMask,
					packet.seqId,
					self._lastPulse[uid],
					round,
					self._roundNumber
				)
			then
				return
			end
			self._lastPulse[uid] = packet.seqId
			local antiMacroVerdict =
				self._antiMacro:EvaluatePulse(player.UserId, nowSec, packet.actionMask)
			self._event:OnInputPulse({
				laneIndex = laneIdx,
				actionMask = packet.actionMask,
				serverTime = nowSec,
				effectiveMult = antiMacroVerdict.effectiveMult,
				rhythmDragRelief = 0,
			})
		end)
	)

	-- Fix #7 (TASK-040): Removed legacy unverified SELECT_ARCHETYPE & SELECT_MODE branches from ActionCommit!
	-- Archetype equips route strictly through EconomyService -> ShopLedger.TryEquipItem; mode changes via ModeSelect/QueueAction.
	self._janitor:Add(
		remotes.ActionCommit.OnServerEvent:Connect(function(player: Player, payload: any)
			local nowSec = os.clock()
			if not self._sanity:ConsumeRateLimit(player.UserId, "ActionCommit", nowSec) then
				return
			end
			if type(payload) ~= "table" or type(payload.actionId) ~= "string" then
				return
			end

			if payload.actionId == "SYNC_STATE" then
				if self._lobbyQueueService then
					self._lobbyQueueService:SyncPlayer(player)
				end
				sendState(self, player)
				if self._tournamentService then
					self._tournamentService:SyncPlayer(player)
				end
				if self._dataService then
					self._dataService:SyncPlayer(player)
				end
				return
			end
			-- TASK-041 [P0-4]: Accept RETRY_HEAT at any elapsed time (>=0s) during JUDGING so 0-2s clicks are never dropped;
			-- transition early to RESET only once >= 2.0s readability window has elapsed AND all participants are ready.
			if
				payload.actionId == "RETRY_HEAT"
				and (payload.competitionId == nil or payload.competitionId == self._competitionId)
				and QueueManager.CanRetry(
					self._phase,
					self._activeMode,
					self._roundNumber,
					payload.roundNumber,
					not self._series or #self._series.rounds == #self._playlist,
					self._playerLanes[player.UserId],
					self._pendingRetryUsers[player.UserId] ~= nil
				)
			then
				self._pendingRetryUsers[player.UserId] = {
					modeId = self._activeMode,
					eventId = self._event.EventId,
				}
				sendState(self, nil)
				if self:_areAllParticipantsReadyForRetry() then
					self:_transition("RESET")
				end
			end
		end)
	)

	self._janitor:Add(
		remotes.ModeSelect.OnServerEvent:Connect(function(player: Player, payload: any)
			local nowSec = os.clock()
			if not self._sanity:ConsumeRateLimit(player.UserId, "ModeSelect", nowSec) then
				return
			end
			if self._playerLanes[player.UserId] then
				return
			end
			if type(payload) ~= "table" or type(payload.modeId) ~= "string" then
				return
			end
			local requestedMode: GameTypes.GameModeId? = nil
			if payload.modeId == "CASUAL_HEAT" then
				requestedMode = "CASUAL_HEAT"
			elseif payload.modeId == "RANKED_TIMETRIAL" then
				requestedMode = "RANKED_TIMETRIAL"
			elseif payload.modeId == "KNOCKOUT_TOURNAMENT" then
				requestedMode = "KNOCKOUT_TOURNAMENT"
			end
			if requestedMode then
				self._playerPreferredMode[player.UserId] = requestedMode
				if self._dataService then
					local prof = self._dataService:GetProfileData(player)
					if prof then
						prof.modePreference = requestedMode
						self._dataService:SyncPlayer(player)
					end
				end

				-- TASK-040B Fix #5 & TASK-041 [P0-2]: Per-player Lobby mode isolation + preferred mode & activity touch
				if self._lobbyQueueService ~= nil then
					self._lobbyQueueService:SetPlayerPreferredMode(player.UserId, requestedMode)
					print(
						string.format(
							"[MatchService] %s updated personal mode preference -> %s",
							player.Name,
							requestedMode
						)
					)
					return
				end

				if
					self._phase == "LOBBY"
					and not (
						self._activeMode == "KNOCKOUT_TOURNAMENT"
						and self._tournamentService
						and self._tournamentService:IsActive()
					)
				then
					local prevMode = self._activeMode
					self._activeMode = requestedMode
					self._queuedModeId = nil
					if
						prevMode == "KNOCKOUT_TOURNAMENT"
						and self._activeMode ~= "KNOCKOUT_TOURNAMENT"
						and self._tournamentService
					then
						self._tournamentService:Reset()
					end
					print(
						string.format(
							"[MatchService] %s selected mode -> %s",
							player.Name,
							self._activeMode
						)
					)
					self:_broadcastState(ActiveProfile.session.lobbyWaitSec)
				else
					self._queuedModeId = requestedMode
					print(
						string.format(
							"[MatchService] %s queued NEXT HEAT mode -> %s (active phase=%s)",
							player.Name,
							requestedMode,
							self._phase
						)
					)
					self:_broadcastState(0)
				end
			end
		end)
	)

	self._janitor:Add(
		remotes.EventSelect.OnServerEvent:Connect(function(player: Player, payload: any)
			local nowSec = os.clock()
			if not self._sanity:ConsumeRateLimit(player.UserId, "EventSelect", nowSec) then
				return
			end
			if self._playerLanes[player.UserId] then
				return
			end
			if type(payload) ~= "table" or type(payload.eventId) ~= "string" then
				return
			end
			if EventRegistry.IsSupported(payload.eventId) then
				self._playerPreferredEvent[player.UserId] = payload.eventId
				-- TASK-040B Fix #5: Per-player Lobby event isolation when opt-in LobbyQueueService is active
				if self._lobbyQueueService ~= nil then
					self._lobbyQueueService:SetPlayerSelectedEvent(player.UserId, payload.eventId)
					print(
						string.format(
							"[MatchService] %s updated personal event preference -> %s",
							player.Name,
							payload.eventId
						)
					)
					return
				end
				if self._phase == "LOBBY" then
					self._selectedEventId = payload.eventId
					self._queuedEventId = nil
					print(
						string.format(
							"[MatchService] %s selected event -> %s",
							player.Name,
							self._selectedEventId
						)
					)
					self:_broadcastState(ActiveProfile.session.lobbyWaitSec)
				else
					self._queuedEventId = payload.eventId
					print(
						string.format(
							"[MatchService] %s queued NEXT HEAT event -> %s (active phase=%s)",
							player.Name,
							payload.eventId,
							self._phase
						)
					)
					self:_broadcastState(0)
				end
			end
		end)
	)

	self._janitor:Add(Players.PlayerRemoving:Connect(function(player: Player)
		local uid = player.UserId
		local hadLane = self._playerLanes[uid] ~= nil
		if hadLane then
			if self._series then
				FriendlySeries.Withdraw(self._series, uid)
			end
			-- Keep the event simulation's lane array intact until RESET.
			local remaining: { GameTypes.LaneRosterEntry } = {}
			for _, entry in self._roster do
				if entry.userId ~= uid then
					table.insert(remaining, entry)
				end
			end
			self._roster = remaining
		end
		local parked = table.find(self._parkedHeatUserIds, uid)
		if parked then
			table.remove(self._parkedHeatUserIds, parked)
		end
		self._sanity:ClearPlayer(uid)
		self._antiMacro:ClearPlayer(uid)
		self._playerLanes[uid] = nil
		self._playerArchetypes[uid] = nil
		self._playerCoinHistory[uid] = nil
		self._playerCoins[uid] = nil
		self._playerRaceCount[uid] = nil
		self._pendingRetryUsers[uid] = nil
		self._playerPreferredMode[uid] = nil
		self._playerPreferredEvent[uid] = nil
		if hadLane then
			sendState(self, nil)
		end
	end))
end

function MatchService.Start(self: MatchServiceInstance)
	self:_refreshJumbotron()
	self._janitor:Add(Players.PlayerAdded:Connect(function(player: Player)
		sendState(self, player)
	end))
	-- The lobby broadcast also covers players already present.
	self:_transition("LOBBY")

	self._janitor:Add(RunService.Heartbeat:Connect(function(dt: number)
		local safeDt = math.min(dt, 0.1)
		self._phaseElapsedSec += safeDt
		local phase = self._phase

		if
			self._activeMode == "GRAND_PRIX"
			and self._series
			and GrandPrix.active(self._series) < ActiveProfile.session.grandPrix.minRemaining
			and phase ~= "RESET"
			and phase ~= "JUDGING"
		then
			self:_transition("JUDGING")
			return
		end
		if self._phase == "LOBBY" then
			-- If a multi-round Knockout Cup bracket is mid-tournament, advance to the next round cleanly after brief breather
			if
				self._activeMode == "KNOCKOUT_TOURNAMENT"
				and self._tournamentService
				and self._tournamentService:IsActive()
			then
				if self._phaseElapsedSec >= 3.0 then
					self:_transition("COUNTDOWN")
				end
			elseif self._lobbyQueueService then
				-- Opt-in walk-in Queue Gates / Quick-Join / Party Room matchmaking (zero forced hijacking!)
				local readyHeat = self._lobbyQueueService:ConsumeReadyHeat()
				if readyHeat then
					self._activeMode = readyHeat.modeId
					if
						readyHeat.selectedEventId
						and EventRegistry.IsSupported(readyHeat.selectedEventId)
					then
						self._selectedEventId = readyHeat.selectedEventId
					end
					self:_transition("COUNTDOWN", readyHeat.participantUserIds)
				end
			else
				local minPlayers = ActiveProfile.session.minPlayersToStart
				local lobbyWait = if #Players:GetPlayers() >= minPlayers
					then math.min(ActiveProfile.session.lobbyWaitSec, 4.0)
					else ActiveProfile.session.lobbyWaitSec
				if self._phaseElapsedSec >= lobbyWait then
					self:_transition("COUNTDOWN")
				end
			end
		elseif self._phase == "COUNTDOWN" then
			if self._phaseElapsedSec >= ActiveProfile.session.countdownSec then
				self:_transition("GO_LAUNCH")
			end
		elseif self._phase == "GO_LAUNCH" then
			self._raceElapsedSec += safeDt
			self._event:Step(safeDt, self._raceElapsedSec)
			if self._ghostService and Policy.officialRecords(self._activeMode) then
				self._ghostService:StepEvent(safeDt, self._event, false)
			end
			if self._phaseElapsedSec >= ActiveProfile.session.goLaunchBurstSec then
				self:_transition("ACTIVE")
			end
		elseif self._phase == "ACTIVE" then
			-- TASK-041 [P1-3] & TASK-046 [P0-3]: Abort bot-only ghost heat immediately if all human
			-- participants AND all eliminated Knockout spectators have disconnected.
			if
				self._lobbyQueueService ~= nil
				and (#self._activeHeatUserIds > 0 or self._activeMode == "KNOCKOUT_TOURNAMENT")
			then
				local anyHumanConnected = false
				for _, uid in ipairs(self._activeHeatUserIds) do
					if self._playerLanes[uid] ~= nil and Players:GetPlayerByUserId(uid) ~= nil then
						anyHumanConnected = true
						break
					end
				end
				if
					not anyHumanConnected
					and self._activeMode == "KNOCKOUT_TOURNAMENT"
					and self._tournamentService ~= nil
					and self._tournamentService:IsActive()
				then
					for _, specUid in ipairs(self._tournamentService:GetEliminatedUserIds()) do
						if Players:GetPlayerByUserId(specUid) ~= nil then
							anyHumanConnected = true
							break
						end
					end
				end
				if not anyHumanConnected then
					print(
						"[MatchService] All human participants/spectators disconnected during ACTIVE -> aborting to RESET"
					)
					self:_transition("RESET")
					return
				end
			end

			self._raceElapsedSec += safeDt
			local done = self._event:Step(safeDt, self._raceElapsedSec)
			if self._ghostService and Policy.officialRecords(self._activeMode) then
				self._ghostService:StepEvent(safeDt, self._event, done)
			end
			self._snapshotAccumSec += safeDt
			if self._snapshotAccumSec >= SNAPSHOT_INTERVAL_SEC and self._remotes then
				self._snapshotAccumSec -= SNAPSHOT_INTERVAL_SEC
				self._event:WriteSnapshot(self._raceElapsedSec, self._snapshotBuf)
				self._remotes.RaceSnapshot:FireAllClients(self._snapshotBuf, self._roundNumber)
			end
			if done then
				self:_transition("BRAKE_COAST")
			end
		elseif self._phase == "BRAKE_COAST" then
			self._event:Step(safeDt, self._phaseElapsedSec)
			if
				not self._brakeFinalSnapshotResent
				and self._phaseElapsedSec >= 0.15
				and self._remotes
			then
				self._brakeFinalSnapshotResent = true
				self._event:WriteSnapshot(self._brakeFinalSnapshotElapsedSec, self._snapshotBuf)
				self._remotes.RaceSnapshot:FireAllClients(self._snapshotBuf, self._roundNumber)
			end
			if self._phaseElapsedSec >= ActiveProfile.session.finishCoastHoldSec then
				self:_transition("JUDGING")
			end
		elseif self._phase == "JUDGING" then
			if
				self._phaseElapsedSec >= ActiveProfile.session.resultScreenSec
				or self:_areAllParticipantsReadyForRetry()
			then
				self:_transition("RESET")
			end
		elseif self._phase == "RESET" then
			if self._phaseElapsedSec >= 0.5 then
				local series = self._series
				if
					series
					and self._activeMode == "GRAND_PRIX"
					and (
						GrandPrix.active(series) < ActiveProfile.session.grandPrix.minRemaining
						or (self._latestResult and self._latestResult.series.void)
					)
				then
					self:_transition("LOBBY")
					return
				end
				if series then
					local remaining = {}
					for _, uid in self._activeHeatUserIds do
						if
							not series.withdrawn[tostring(uid)] and Players:GetPlayerByUserId(uid)
						then
							table.insert(remaining, uid)
						end
					end
					if #remaining > 0 and FriendlySeries.Advance(series, #self._playlist) then
						self:_transition("COUNTDOWN", remaining)
						return
					end
				end
				self:_transition("LOBBY")
			end
		end
	end))
end

return MatchService
