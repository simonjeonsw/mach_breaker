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
local NetworkSchema = require(ReplicatedStorage.Shared.Types.NetworkSchema)
local Remotes = require(ReplicatedStorage.Shared.Network.Remotes)
local SanityValidator = require(script.Parent.Parent.Security.SanityValidator)
local AntiMacroDetector = require(script.Parent.Parent.Security.AntiMacroDetector)
local TurboSprintServer = require(script.Parent.Parent.Events.TurboSprintServer)
local DataService = require(script.Parent.Parent.Persistence.DataService)
local EconomyService = require(script.Parent.Parent.Economy.EconomyService)
local MonetizationService = require(script.Parent.Parent.Economy.MonetizationService)
local FunnelTelemetryService = require(script.Parent.Parent.Analytics.FunnelTelemetryService)

export type MatchServiceDeps = {
	dataService: DataService.DataServiceInstance?,
	economyService: EconomyService.EconomyServiceInstance?,
	monetizationService: MonetizationService.MonetizationServiceInstance?,
	funnelService: FunnelTelemetryService.FunnelTelemetryServiceInstance?,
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

local BOT_TIERS = { "rookie", "pro", "pro", "champion", "rookie", "pro", "champion", "pro" }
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
		_event: TurboSprintServer.TurboSprintServerInstance,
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
		_roster: { GameTypes.LaneRosterEntry },
		_dataService: DataService.DataServiceInstance?,
		_economyService: EconomyService.EconomyServiceInstance?,
		_monetizationService: MonetizationService.MonetizationServiceInstance?,
		_funnelService: FunnelTelemetryService.FunnelTelemetryServiceInstance?,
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
		_event = TurboSprintServer.new(),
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
		_roster = {} :: { GameTypes.LaneRosterEntry },
		_dataService = nil :: DataService.DataServiceInstance?,
		_economyService = nil :: EconomyService.EconomyServiceInstance?,
		_monetizationService = nil :: MonetizationService.MonetizationServiceInstance?,
		_funnelService = nil :: FunnelTelemetryService.FunnelTelemetryServiceInstance?,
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
		eventId = self._event.EventId,
		serverTime = os.clock(),
		phaseDurationSec = durationSec,
		laneRoster = self._roster,
	})
end

function MatchService._buildRoster(self: MatchServiceInstance): { GameTypes.LaneRosterEntry }
	local roster: { GameTypes.LaneRosterEntry } = {}
	self._playerLanes = {}

	local maxLanes = ActiveProfile.session.maxPlayersPerMatch
	local allPlayers = Players:GetPlayers()
	local laneIdx = 1

	for _, player in ipairs(allPlayers) do
		if laneIdx > maxLanes then
			break
		end
		local persistedArch: string? = nil
		if self._dataService then
			local prof = self._dataService:GetProfileData(player)
			if prof then
				persistedArch = prof.equippedArchetype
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

	-- Automatic AI Bot Backfill up to 8 lanes
	if ActiveProfile.session.aiBotBackfill then
		local botCounter = 1
		while laneIdx <= maxLanes do
			local archSpec =
				ActiveProfile.archetypes[((botCounter - 1) % #ActiveProfile.archetypes) + 1]
			table.insert(roster, {
				laneIndex = laneIdx,
				userId = nil,
				displayName = BOT_NAMES[((botCounter - 1) % #BOT_NAMES) + 1],
				archetypeId = archSpec.id,
				isBot = true,
				botSkillTier = BOT_TIERS[((botCounter - 1) % #BOT_TIERS) + 1],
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
		self:_broadcastState(ActiveProfile.session.lobbyWaitSec)
	elseif nextPhase == "COUNTDOWN" then
		self._roundNumber += 1
		self._roster = self:_buildRoster()
		self._event:Prepare({
			eventId = self._event.EventId,
			modeId = self._activeMode,
			difficulty = "MEDIUM",
			levelIndex = math.clamp(self._roundNumber, 1, 8),
		}, self._roster)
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
		self:_broadcastState(25)
	elseif nextPhase == "BRAKE_COAST" then
		self:_broadcastState(ActiveProfile.session.finishCoastHoldSec)
	elseif nextPhase == "JUDGING" then
		local verdicts = self._event:EvaluateVerdicts("MEDIUM", math.clamp(self._roundNumber, 1, 8))
		local rewardMap: { [number]: number } = {}
		local rewards = ActiveProfile.economy.matchRewards

		for rank, v in ipairs(verdicts) do
			if v.userId ~= nil or v.laneIndex == 1 then
				print(
					string.format(
						"[MatchService] Round %d Lane %d VERDICT=%s | Time=%.2fs | Rank=#%d",
						self._roundNumber,
						v.laneIndex,
						v.verdict,
						v.scoreValue,
						rank
					)
				)
			end
			if v.userId ~= nil then
				if self._funnelService then
					self._funnelService:RecordStepByUserId(v.userId, 4)
				end
				local earned =
					self:_grantSafeCoins(v.userId, "match_completion", rewards.participationCoins)
				if v.verdict == "QUALIFIED" or v.verdict == "NEW_WORLD_RECORD" then
					earned += self:_grantSafeCoins(
						v.userId,
						"event_qualify_bonus",
						rewards.qualifyBonusCoins
					)
				end
				if v.verdict == "NEW_WORLD_RECORD" and self._economyService then
					self._economyService:GrantCurrencyByUserId(
						v.userId,
						"prestige_token",
						"world_record_bonus",
						rewards.serverRecordBonusMedals
					)
				end
				local podiumBonus = rewards.podiumBonusCoins[rank]
				if podiumBonus then
					earned += self:_grantSafeCoins(v.userId, "match_completion", podiumBonus)
				end
				if self._dataService then
					local prof = self._dataService:GetProfileDataByUserId(v.userId)
					if prof then
						local prevBest = prof.personalBests[self._event.EventId]
						if prevBest == nil or v.scoreValue < prevBest then
							prof.personalBests[self._event.EventId] = v.scoreValue
						end
					end
				end
				rewardMap[v.laneIndex] = earned
			end
		end

		if self._remotes then
			self._remotes.VerdictSync:FireAllClients({
				roundNumber = self._roundNumber,
				verdicts = verdicts,
				coinsAwardedByLane = rewardMap,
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
	end

	self._event:SetTelemetryCallbacks(function(userId: number)
		if self._funnelService then
			self._funnelService:RecordStepByUserId(userId, 3)
		end
	end, function(userId: number, _finishTimeSec: number)
		if self._funnelService then
			self._funnelService:RecordStepByUserId(userId, 4)
		end
	end)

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

		local antiMacroVerdict = self._antiMacro:EvaluatePulse(player.UserId, nowSec)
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
				if
					payload.modeId == "CASUAL_HEAT"
					or payload.modeId == "RANKED_TIMETRIAL"
					or payload.modeId == "KNOCKOUT_TOURNAMENT"
				then
					self._activeMode = payload.modeId :: GameTypes.GameModeId
				end
			elseif payload.actionId == "RETRY_HEAT" and self._phase == "JUDGING" then
				-- Allow rapid requeue once verdict screen has displayed >= 2.0s
				if self._phaseElapsedSec >= 2.0 then
					self:_transition("RESET")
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
