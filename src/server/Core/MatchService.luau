--!strict
-- Server-Authoritative Match Orchestrator FSM
-- Drives LOBBY -> COUNTDOWN -> GO_LAUNCH -> ACTIVE -> FINISH_COAST -> JUDGING -> PODIUM -> RESET
-- Enforces AI Bot Backfill (8 lanes), SanityValidator, AntiMacroDetector, and Janitor cleanup.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local IEventModule = require(ReplicatedStorage.Shared.Events.IEventModule)
local NetworkSchema = require(ReplicatedStorage.Shared.Types.NetworkSchema)
local Remotes = require(ReplicatedStorage.Shared.Network.Remotes)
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

export type MatchServiceDeps = {
	dataService: DataService.DataServiceInstance?,
	economyService: EconomyService.EconomyServiceInstance?,
	monetizationService: MonetizationService.MonetizationServiceInstance?,
	funnelService: FunnelTelemetryService.FunnelTelemetryServiceInstance?,
	ghostService: GhostReplayService.GhostReplayServiceInstance?,
	tournamentService: TournamentService.TournamentServiceInstance?,
	retentionService: RetentionService.RetentionServiceInstance?,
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
		_snapshotAccumSec: number,
		_snapshotBuf: buffer,
		_playerLanes: { [number]: number },
		_playerArchetypes: { [number]: string },
		_playerCoinHistory: { [number]: { SanityValidator.CurrencyGrantRecord } },
		_playerCoins: { [number]: number },
		_playerRaceCount: { [number]: number },
		_activeMode: GameTypes.GameModeId,
		_queuedModeId: GameTypes.GameModeId?,
		_queuedEventId: string?,
		_roster: { GameTypes.LaneRosterEntry },
		_dataService: DataService.DataServiceInstance?,
		_economyService: EconomyService.EconomyServiceInstance?,
		_monetizationService: MonetizationService.MonetizationServiceInstance?,
		_funnelService: FunnelTelemetryService.FunnelTelemetryServiceInstance?,
		_ghostService: GhostReplayService.GhostReplayServiceInstance?,
		_tournamentService: TournamentService.TournamentServiceInstance?,
		_retentionService: RetentionService.RetentionServiceInstance?,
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
	})

	return setmetatable({
		_remotes = nil :: Remotes.RemoteHandles?,
		_janitor = Janitor.new(),
		_roundJanitor = Janitor.new(),
		_sanity = sanity,
		_antiMacro = antiMacro,
		_event = EventRegistry.CreateEvent("slice_01_turbo_sprint"),
		_selectedEventId = "slice_01_turbo_sprint",
		_phase = "LOBBY" :: GameTypes.MatchPhase,
		_roundNumber = 0,
		_phaseElapsedSec = 0,
		_snapshotAccumSec = 0,
		_snapshotBuf = buffer.create(NetworkSchema.RACE_SNAPSHOT_BYTES),
		_playerLanes = {} :: { [number]: number },
		_playerArchetypes = {} :: { [number]: string },
		_playerCoinHistory = {} :: { [number]: { SanityValidator.CurrencyGrantRecord } },
		_playerCoins = {} :: { [number]: number },
		_playerRaceCount = {} :: { [number]: number },
		_activeMode = "CASUAL_HEAT" :: GameTypes.GameModeId,
		_queuedModeId = nil :: GameTypes.GameModeId?,
		_queuedEventId = nil :: string?,
		_roster = {} :: { GameTypes.LaneRosterEntry },
		_dataService = nil :: DataService.DataServiceInstance?,
		_economyService = nil :: EconomyService.EconomyServiceInstance?,
		_monetizationService = nil :: MonetizationService.MonetizationServiceInstance?,
		_funnelService = nil :: FunnelTelemetryService.FunnelTelemetryServiceInstance?,
		_ghostService = nil :: GhostReplayService.GhostReplayServiceInstance?,
		_tournamentService = nil :: TournamentService.TournamentServiceInstance?,
		_retentionService = nil :: RetentionService.RetentionServiceInstance?,
	}, MatchService)
end

function MatchService._broadcastState(self: MatchServiceInstance, durationSec: number)
	if not self._remotes then
		return
	end
	self._remotes.StateSync:FireAllClients({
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
		phaseDurationSec = durationSec,
		laneRoster = self._roster,
	})
end

function MatchService._wireEventCallbacks(self: MatchServiceInstance)
	self._event:SetTelemetryCallbacks(function(userId: number)
		if self._funnelService then
			self._funnelService:RecordStepByUserId(userId, 3)
		end
		if self._retentionService then
			self._retentionService:OnOverdriveTriggered(userId)
		end
	end, function(userId: number, _scoreValue: number)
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

function MatchService._buildRoster(self: MatchServiceInstance): { GameTypes.LaneRosterEntry }
	local allPlayers = Players:GetPlayers()
	self._playerLanes = {}

	if self._activeMode == "KNOCKOUT_TOURNAMENT" and self._tournamentService then
		local tRoster = self._tournamentService:PrepareRoundRoster(allPlayers)
		for _, entry in ipairs(tRoster) do
			if not entry.isBot and entry.userId then
				self._playerLanes[entry.userId] = entry.laneIndex
				self._antiMacro:ResetPlayer(entry.userId)
			end
		end
		return tRoster
	end

	local roster: { GameTypes.LaneRosterEntry } = {}
	local maxLanes = ActiveProfile.session.maxPlayersPerMatch
	local laneIdx = 1
	local useFtueBotMix = false

	for _, player in ipairs(allPlayers) do
		if laneIdx > maxLanes then
			break
		end
		local persistedArch: string? = nil
		if self._dataService then
			local prof = self._dataService:GetProfileData(player)
			if prof then
				persistedArch = prof.equippedArchetype
				if prof.racesCompleted < 2 then
					useFtueBotMix = true
				end
			end
		end
		local archId = persistedArch
			or self._playerArchetypes[player.UserId]
			or "archetype_allrounder"
		self._playerLanes[player.UserId] = laneIdx
		self._antiMacro:ResetPlayer(player.UserId)
		table.insert(roster, {
			laneIndex = laneIdx,
			userId = player.UserId,
			displayName = player.Name,
			archetypeId = archId,
			isBot = false,
			botSkillTier = nil,
		})
		laneIdx += 1
	end

	-- RANKED_TIMETRIAL: Pure solo/human Ghost Time Trial (zero AI bots interfering)
	if self._activeMode == "RANKED_TIMETRIAL" then
		print("[MatchService] Mode=RANKED_TIMETRIAL | LagAssist=OFF | Archetypes=1.00x | Ghosts=ON")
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
	local finalAmount = amount
	if self._monetizationService then
		local player = Players:GetPlayerByUserId(userId)
		if player then
			local mult = self._monetizationService:GetCoinEarnMultiplier(player)
			finalAmount = math.floor(amount * mult + 0.5)
		end
	end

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

function MatchService._transition(self: MatchServiceInstance, nextPhase: GameTypes.MatchPhase)
	self._phase = nextPhase
	self._phaseElapsedSec = 0
	print(string.format("[MatchService] Round %d -> Phase %s", self._roundNumber, nextPhase))

	if nextPhase == "LOBBY" then
		-- Fix #6: Apply any mode/event queued during the previous active heat cleanly on LOBBY entry
		if self._queuedModeId then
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
		self:_broadcastState(ActiveProfile.session.lobbyWaitSec)
	elseif nextPhase == "COUNTDOWN" then
		-- Fix #6: Apply any last-millisecond queued mode/event cleanly before building the heat roster
		if self._queuedModeId then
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
		self._roster = self:_buildRoster()
		local targetEventId = if self._activeMode == "KNOCKOUT_TOURNAMENT"
				and self._tournamentService
			then self._tournamentService:GetActiveRoundEventId()
			else self._selectedEventId
		self:_switchActiveEvent(targetEventId)
		self._event:Prepare({
			eventId = self._event.EventId,
			modeId = self._activeMode,
			difficulty = "MEDIUM",
			levelIndex = math.clamp(self._roundNumber, 1, 8),
		}, self._roster)

		if self._ghostService then
			local humanIds: { number } = {}
			for _, entry in ipairs(self._roster) do
				if not entry.isBot and entry.userId then
					table.insert(humanIds, entry.userId)
				end
			end
			self._ghostService:BeginRecording(humanIds)
			if self._activeMode == "RANKED_TIMETRIAL" then
				self._ghostService:StreamGhostsForRanked(self._event.EventId, Players:GetPlayers())
			else
				self._ghostService:ClearClientGhosts()
			end
		end

		self:_broadcastState(ActiveProfile.session.countdownSec)
	elseif nextPhase == "GO_LAUNCH" then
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
		self._snapshotAccumSec = 0
		-- Fix #8: Use active event's actual DurationSec instead of hardcoded 25
		self:_broadcastState(self._event.DurationSec)
	elseif nextPhase == "BRAKE_COAST" then
		-- Brain Audit Fix #1: Immediately lock all unfinished lanes as DNF before BRAKE_COAST
		self._event:LockUnfinishedOnTimeout()
		self:_broadcastState(ActiveProfile.session.finishCoastHoldSec)
	elseif nextPhase == "JUDGING" then
		local verdicts = self._event:EvaluateVerdicts("MEDIUM", math.clamp(self._roundNumber, 1, 8))
		local rewardMap: { [number]: number } = {}
		local medalsMap: { [number]: number } = {}
		local pbMap: { [number]: boolean } = {}
		local rewards = ActiveProfile.economy.matchRewards
		local unitSuffix = self._event.ScoreUnit

		for rank, v in ipairs(verdicts) do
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
				if v.verdict == "NEW_WORLD_RECORD" then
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
						local wrPlayer = Players:GetPlayerByUserId(v.userId)
						local wrName = if wrPlayer then wrPlayer.Name else tostring(v.userId)
						self._retentionService:BroadcastBanner(
							"NEW_WORLD_RECORD",
							string.format("NEW WORLD RECORD! %.2f%s", v.scoreValue, unitSuffix),
							string.format(
								"%s shattered the %s record!",
								wrName,
								self._event.DisplayName
							)
						)
					end
				end
				local podiumBonus = rewards.podiumBonusCoins[rank]
				if podiumBonus then
					earned += self:_grantSafeCoins(v.userId, "match_completion", podiumBonus)
				end

				-- Brain Audit Fix #2: ONLY QUALIFIED / NEW_WORLD_RECORD may earn personal_best_bonus (+75) or overwrite PB ghost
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
						if pbOutcome.isPersonalBest then
							isPersonalBest = true
							pbMap[v.laneIndex] = true
							earned += self:_grantSafeCoins(
								v.userId,
								"personal_best_bonus",
								pbOutcome.bonusCoins
							)
							print(
								string.format(
									"[MatchService] NEW PERSONAL BEST for User %d (%s): %.2f%s (+%d Apex Coins)",
									v.userId,
									self._event.EventId,
									pbOutcome.newBestSec,
									unitSuffix,
									pbOutcome.bonusCoins
								)
							)
						end
					end
				end

				if self._ghostService then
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

		if self._remotes then
			self._remotes.VerdictSync:FireAllClients({
				roundNumber = self._roundNumber,
				modeId = self._activeMode,
				eventId = self._event.EventId,
				eventDisplayName = self._event.DisplayName,
				scoreUnit = unitSuffix,
				verdicts = verdicts,
				coinsAwardedByLane = rewardMap,
				medalsAwardedByLane = medalsMap,
				personalBestByLane = pbMap,
			})
		end
		self:_broadcastState(ActiveProfile.session.resultScreenSec)
	elseif nextPhase == "RESET" then
		self._event:Cleanup()
		self._roundJanitor:Cleanup()
		local leftover = workspace:FindFirstChild("ActiveArena")
		print(
			string.format(
				"[MatchService] Round %d RESET complete | ActiveArenaPresent=%s",
				self._roundNumber,
				tostring(leftover ~= nil)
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
	end

	self:_wireEventCallbacks()

	if self._economyService then
		self._economyService:SetLoadoutChangedCallback(function(player: Player, archetypeId: string)
			self._playerArchetypes[player.UserId] = archetypeId
		end)
	end

	self._janitor:Add(remotes.MashPulse.OnServerEvent:Connect(function(player: Player, rawBuf: any)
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

		local antiMacroVerdict =
			self._antiMacro:EvaluatePulse(player.UserId, nowSec, packet.actionMask)
		self._event:OnInputPulse({
			laneIndex = laneIdx,
			actionMask = packet.actionMask,
			serverTime = nowSec,
			effectiveMult = antiMacroVerdict.effectiveMult,
			rhythmDragRelief = 0,
		})
	end))

	self._janitor:Add(
		remotes.ActionCommit.OnServerEvent:Connect(function(player: Player, payload: any)
			local nowSec = os.clock()
			if not self._sanity:ConsumeRateLimit(player.UserId, "ActionCommit", nowSec) then
				return
			end
			if type(payload) ~= "table" or type(payload.actionId) ~= "string" then
				return
			end

			if payload.actionId == "SELECT_ARCHETYPE" and type(payload.archetypeId) == "string" then
				for _, arch in ipairs(ActiveProfile.archetypes) do
					if arch.id == payload.archetypeId then
						self._playerArchetypes[player.UserId] = arch.id
						break
					end
				end
			elseif payload.actionId == "SELECT_MODE" and type(payload.modeId) == "string" then
				local nextMode: GameTypes.GameModeId? = nil
				if payload.modeId == "CASUAL_HEAT" then
					nextMode = "CASUAL_HEAT"
				elseif payload.modeId == "RANKED_TIMETRIAL" then
					nextMode = "RANKED_TIMETRIAL"
				elseif payload.modeId == "KNOCKOUT_TOURNAMENT" then
					nextMode = "KNOCKOUT_TOURNAMENT"
				end
				if nextMode then
					if self._phase == "LOBBY" then
						self._activeMode = nextMode
						self._queuedModeId = nil
					else
						self._queuedModeId = nextMode
					end
				end
			elseif payload.actionId == "RETRY_HEAT" and self._phase == "JUDGING" then
				-- Allow rapid requeue once verdict screen has displayed >= 2.0s
				if self._phaseElapsedSec >= 2.0 then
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
				if self._dataService then
					local prof = self._dataService:GetProfileData(player)
					if prof then
						prof.modePreference = requestedMode
						self._dataService:SyncPlayer(player)
					end
				end

				-- Fix #6: Never reset active tournament or mutate mode mid-race; queue safely for next LOBBY/COUNTDOWN!
				if self._phase == "LOBBY" then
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
			if type(payload) ~= "table" or type(payload.eventId) ~= "string" then
				return
			end
			if EventRegistry.IsSupported(payload.eventId) then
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
		self._sanity:ClearPlayer(player.UserId)
		self._antiMacro:ClearPlayer(player.UserId)
		self._playerLanes[player.UserId] = nil
		self._playerRaceCount[player.UserId] = nil
	end))
end

function MatchService.Start(self: MatchServiceInstance)
	self:_transition("LOBBY")

	self._janitor:Add(RunService.Heartbeat:Connect(function(dt: number)
		local safeDt = math.min(dt, 0.1)
		self._phaseElapsedSec += safeDt

		if self._phase == "LOBBY" then
			local minPlayers = ActiveProfile.session.minPlayersToStart
			local lobbyWait = if #Players:GetPlayers() >= minPlayers
				then math.min(ActiveProfile.session.lobbyWaitSec, 4.0)
				else ActiveProfile.session.lobbyWaitSec
			if self._phaseElapsedSec >= lobbyWait then
				self:_transition("COUNTDOWN")
			end
		elseif self._phase == "COUNTDOWN" then
			if self._phaseElapsedSec >= ActiveProfile.session.countdownSec then
				self:_transition("GO_LAUNCH")
			end
		elseif self._phase == "GO_LAUNCH" then
			self._event:Step(safeDt, self._phaseElapsedSec)
			if self._phaseElapsedSec >= ActiveProfile.session.goLaunchBurstSec then
				self:_transition("ACTIVE")
			end
		elseif self._phase == "ACTIVE" then
			local done = self._event:Step(safeDt, self._phaseElapsedSec)
			if self._ghostService then
				self._ghostService:StepSampling(safeDt, self._event:GetHumanProgressMap())
			end
			self._snapshotAccumSec += safeDt
			if self._snapshotAccumSec >= SNAPSHOT_INTERVAL_SEC and self._remotes then
				self._snapshotAccumSec -= SNAPSHOT_INTERVAL_SEC
				self._event:WriteSnapshot(self._phaseElapsedSec, self._snapshotBuf)
				self._remotes.RaceSnapshot:FireAllClients(self._snapshotBuf)
			end
			if done then
				self:_transition("BRAKE_COAST")
			end
		elseif self._phase == "BRAKE_COAST" then
			self._event:Step(safeDt, self._phaseElapsedSec)
			if self._phaseElapsedSec >= ActiveProfile.session.finishCoastHoldSec then
				self:_transition("JUDGING")
			end
		elseif self._phase == "JUDGING" then
			if self._phaseElapsedSec >= ActiveProfile.session.resultScreenSec then
				self:_transition("RESET")
			end
		elseif self._phase == "RESET" then
			if self._phaseElapsedSec >= 0.5 then
				self:_transition("LOBBY")
			end
		end
	end))
end

return MatchService
