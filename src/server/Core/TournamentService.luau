--!strict
-- Server-Authoritative 3-Round Survival Knockout Tournament Manager (8 -> 4 -> 2 -> Champion)
-- Handles Spectator state, rate-limited zero-risk free-coin Cheer Predictions, and Champion payouts.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local Remotes = require(ReplicatedStorage.Shared.Network.Remotes)
local EventRotation = require(ReplicatedStorage.Shared.MathCore.EventRotation)
local EventRegistry = require(script.Parent.Parent.Events.EventRegistry)
local playlist = EventRotation.Build(
	ActiveProfile.tournamentConfig.eventRotation,
	EventRegistry.GetEnabledEventIds()
)
local TournamentBracket = require(ReplicatedStorage.Shared.MathCore.TournamentBracket)
local EconomyService = require(script.Parent.Parent.Economy.EconomyService)
local DataService = require(script.Parent.Parent.Persistence.DataService)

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

local TournamentService = {}
TournamentService.__index = TournamentService

export type TournamentServiceInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_remotes: Remotes.RemoteHandles?,
		_dataService: DataService.DataServiceInstance?,
		_economyService: EconomyService.EconomyServiceInstance?,
		_cheerOpen: boolean,
		_bracket: TournamentBracket.BracketState?,
		_laneToContestantId: { [number]: string },
		_onChampionBanner: ((championName: string, bestScore: number, scoreUnit: string) -> ())?,
		_onTournamentAborted: (() -> ())?,
	},
	TournamentService
))

function TournamentService.new(): TournamentServiceInstance
	return setmetatable({
		_janitor = Janitor.new(),
		_remotes = nil :: Remotes.RemoteHandles?,
		_dataService = nil :: DataService.DataServiceInstance?,
		_economyService = nil :: EconomyService.EconomyServiceInstance?,
		_cheerOpen = false,
		_bracket = nil :: TournamentBracket.BracketState?,
		_laneToContestantId = {} :: { [number]: string },
		_onChampionBanner = nil :: ((
			championName: string,
			bestScore: number,
			scoreUnit: string
		) -> ())?,
		_onTournamentAborted = nil :: (() -> ())?,
	}, TournamentService)
end

function TournamentService.SetOnTournamentAbortedCallback(
	self: TournamentServiceInstance,
	cb: () -> ()
)
	self._onTournamentAborted = cb
end

function TournamentService.GetEliminatedUserIds(self: TournamentServiceInstance): { number }
	local bracket = self._bracket
	if not bracket then
		return {}
	end
	local out: { number } = {}
	for uid, isElim in pairs(bracket.eliminatedUserIds) do
		if isElim == true then
			table.insert(out, uid)
		end
	end
	table.sort(out)
	return out
end

function TournamentService.Init(
	self: TournamentServiceInstance,
	remotes: Remotes.RemoteHandles,
	dataService: DataService.DataServiceInstance,
	economyService: EconomyService.EconomyServiceInstance,
	onChampionBanner: ((
		championName: string,
		bestScore: number,
		scoreUnit: string
	) -> ())?
)
	self._remotes = remotes
	self._dataService = dataService
	self._economyService = economyService
	self._onChampionBanner = onChampionBanner
end

function TournamentService.IsActive(self: TournamentServiceInstance): boolean
	return self._bracket ~= nil and not self._bracket.isComplete
end

function TournamentService.GetActiveRoundEventId(self: TournamentServiceInstance): string
	local roundIdx = if self._bracket and not self._bracket.isComplete
		then self._bracket.roundIndex
		else 1
	return EventRotation.ForRound(playlist, roundIdx)
end

function TournamentService.Reset(self: TournamentServiceInstance)
	self._bracket = nil
	self._laneToContestantId = {}
	if self._remotes then
		self._remotes.TournamentSync:FireAllClients({
			active = false,
		})
	end
end

local function syncBracket(self: TournamentServiceInstance, player: Player?)
	local remotes = self._remotes
	local bracket = self._bracket
	if not remotes then
		return
	end
	if not bracket then
		if player then
			remotes.TournamentSync:FireClient(player, { active = false })
		end
		return
	end

	local finalists: { { id: string, displayName: string, isBot: boolean } } = {}
	for _, c in ipairs(bracket.activeContestants) do
		table.insert(finalists, {
			id = c.id,
			displayName = c.displayName,
			isBot = c.isBot,
		})
	end

	-- Fix #5: Convert integer UserId dictionaries to string-keyed dictionaries for safe RemoteEvent serialization
	local eliminatedStr: { [string]: boolean } = {}
	for uid, isElim in pairs(bracket.eliminatedUserIds) do
		if isElim then
			eliminatedStr[tostring(uid)] = true
		end
	end
	local cheerPicksStr: { [string]: string } = {}
	for uid, pickId in pairs(bracket.cheerPicks) do
		cheerPicksStr[tostring(uid)] = pickId
	end

	local packet = {
		active = not bracket.isComplete,
		isComplete = bracket.isComplete,
		roundIndex = bracket.roundIndex,
		totalRounds = #bracket.roundsConfig,
		targetCutoff = TournamentBracket.GetTargetCutoff(bracket),
		isFinalRound = TournamentBracket.IsFinalRound(bracket),
		eventId = self:GetActiveRoundEventId(),
		eventRotation = playlist,
		activeContestants = finalists,
		eliminatedUserIds = eliminatedStr,
		cheerPicks = cheerPicksStr,
		cheerBonusCoins = ActiveProfile.tournamentConfig.cheerPredictionBonusCoins,
		championName = if bracket.champion then bracket.champion.displayName else nil,
	}
	if player then
		remotes.TournamentSync:FireClient(player, packet)
	else
		remotes.TournamentSync:FireAllClients(packet)
	end
end

function TournamentService.SyncPlayer(self: TournamentServiceInstance, player: Player)
	syncBracket(self, player)
end

function TournamentService._broadcastBracket(self: TournamentServiceInstance)
	syncBracket(self, nil)
end

function TournamentService.PrepareRoundRoster(
	self: TournamentServiceInstance,
	playersList: { Player }
): { GameTypes.LaneRosterEntry }
	local cfg = ActiveProfile.tournamentConfig
	local botMix = ActiveProfile.aiBotController.modeBotMix

	if not self._bracket or self._bracket.isComplete then
		local initial: { TournamentBracket.Contestant } = {}
		local targetSize = cfg.rounds[1] or 8

		for _, p in ipairs(playersList) do
			if #initial >= targetSize then
				break
			end
			local archId = "archetype_allrounder"
			if self._dataService then
				local prof = self._dataService:GetProfileData(p)
				if prof then
					archId = prof.equippedArchetype
				end
			end
			table.insert(initial, {
				id = "u:" .. tostring(p.UserId),
				userId = p.UserId,
				displayName = p.Name,
				archetypeId = archId,
				isBot = false,
				botSkillTier = nil,
			})
		end

		local botIdx = 1
		while #initial < targetSize do
			local tier = botMix.knockoutRound1[((botIdx - 1) % #botMix.knockoutRound1) + 1]
			local arch = ActiveProfile.archetypes[((botIdx - 1) % #ActiveProfile.archetypes) + 1]
			table.insert(initial, {
				id = "b:" .. tostring(botIdx),
				userId = nil,
				displayName = BOT_NAMES[((botIdx - 1) % #BOT_NAMES) + 1],
				archetypeId = arch.id,
				isBot = true,
				botSkillTier = tier,
			})
			botIdx += 1
		end

		self._bracket = TournamentBracket.New(initial, cfg.rounds)
	end

	local bracket = self._bracket :: TournamentBracket.BracketState
	local tierPool = if bracket.roundIndex == 1
		then botMix.knockoutRound1
		elseif bracket.roundIndex == 2 then botMix.knockoutRound2
		else botMix.knockoutFinal

	self._laneToContestantId = {}
	local roster: { GameTypes.LaneRosterEntry } = {}
	local botCursor = 1
	for idx, c in ipairs(bracket.activeContestants) do
		local tier = c.botSkillTier
		if c.isBot then
			tier = tierPool[((botCursor - 1) % #tierPool) + 1]
			botCursor += 1
		end
		local avatarDisplayMode: ("NATIVE_AVATAR" | "CHARACTER_SKIN")? = nil
		local equippedCompanionId: string? = nil
		if not c.isBot and c.userId and self._dataService then
			local prof = self._dataService:GetProfileDataByUserId(c.userId)
			if prof then
				avatarDisplayMode = prof.avatarDisplayMode
				equippedCompanionId = prof.equippedCompanionId
			end
		end
		self._laneToContestantId[idx] = c.id
		table.insert(roster, {
			laneIndex = idx,
			userId = c.userId,
			displayName = c.displayName,
			archetypeId = c.archetypeId,
			isBot = c.isBot,
			botSkillTier = tier,
			avatarDisplayMode = avatarDisplayMode,
			equippedCompanionId = equippedCompanionId,
		})
	end

	print(
		string.format(
			"[TournamentService] Knockout Round %d/%d prepared (%d racers -> Top %d)",
			bracket.roundIndex,
			#bracket.roundsConfig,
			#roster,
			TournamentBracket.GetTargetCutoff(bracket)
		)
	)
	self:_broadcastBracket()
	return roster
end

function TournamentService.ResolveRoundVerdicts(
	self: TournamentServiceInstance,
	verdicts: { GameTypes.LaneVerdict },
	scoreDirection: string?,
	scoreUnit: string?
): TournamentBracket.RoundAdvanceOutcome?
	local bracket = self._bracket
	if not bracket then
		return nil
	end

	local roundResults: { TournamentBracket.RoundResultEntry } = {}
	for _, v in ipairs(verdicts) do
		local cid = self._laneToContestantId[v.laneIndex]
		if cid then
			table.insert(roundResults, {
				contestantId = cid,
				incompleteReason = v.incompleteReason,
				laneIndex = v.laneIndex,
				scoreValue = v.scoreValue,
			})
		end
	end

	local cfg = ActiveProfile.tournamentConfig
	local outcome = TournamentBracket.ResolveRound(
		bracket,
		roundResults,
		cfg.cheerPredictionBonusCoins,
		scoreDirection
	)

	if self._economyService then
		if outcome.isTournamentComplete then
			local champ = outcome.champion
			if champ then
				if champ.userId then
					self._economyService:GrantCurrencyByUserId(
						champ.userId,
						"soft_coin",
						"tournament_champion_bonus",
						cfg.championCoins
					)
					self._economyService:GrantCurrencyByUserId(
						champ.userId,
						"prestige_token",
						"tournament_champion_bonus",
						cfg.championMedals
					)
				end
				local bestScore = if verdicts[1] then verdicts[1].scoreValue else 0
				local unit = scoreUnit or "sec"
				local formattedScore = if unit == "m"
					then string.format("%.1fm", bestScore)
					else string.format("%.2fs", bestScore)
				print(
					string.format(
						"[TournamentService] KNOCKOUT CHAMPION: %s (%s)",
						champ.displayName,
						formattedScore
					)
				)
				if self._onChampionBanner then
					self._onChampionBanner(champ.displayName, bestScore, unit)
				end
			end

			for _, reward in ipairs(outcome.cheerRewards) do
				if reward.won and reward.bonusCoins > 0 then
					self._economyService:GrantCurrencyByUserId(
						reward.userId,
						"soft_coin",
						"cheer_prediction_bonus",
						reward.bonusCoins
					)
				end
			end
		else
			for _, adv in ipairs(outcome.advancing) do
				if adv.userId then
					self._economyService:GrantCurrencyByUserId(
						adv.userId,
						"soft_coin",
						"tournament_advance_bonus",
						cfg.advanceBonusCoins
					)
				end
			end
		end
	end

	self:_broadcastBracket()
	return outcome
end

function TournamentService.SetCheerWindow(
	self: TournamentServiceInstance,
	phase: GameTypes.MatchPhase
)
	self._cheerOpen = TournamentBracket.CanPick(phase)
end

function TournamentService.Start(self: TournamentServiceInstance)
	self._janitor:Add(Players.PlayerAdded:Connect(function(player: Player)
		syncBracket(self, player)
	end))
	for _, player in Players:GetPlayers() do
		syncBracket(self, player)
	end
	-- TASK-041 [P1-3]: Cleanly handle mid-tournament disconnects & abort bot-only brackets
	self._janitor:Add(Players.PlayerRemoving:Connect(function(player: Player)
		local bracket = self._bracket
		if not bracket or bracket.isComplete then
			return
		end
		local res = TournamentBracket.HandlePlayerDisconnect(bracket, player.UserId)
		if res.remainingTotalHumans == 0 then
			print(
				string.format(
					"[TournamentService] Last human %s disconnected -> resetting active Knockout Cup",
					player.Name
				)
			)
			self:Reset()
			if self._onTournamentAborted then
				self._onTournamentAborted()
			end
		else
			self:_broadcastBracket()
		end
	end))

	local remotes = self._remotes
	if not remotes then
		return
	end

	self._janitor:Add(remotes.CheerPick.OnServerEvent:Connect(function(player: Player, payload: any)
		if self._economyService then
			local sanity = self._economyService:GetSanityValidator()
			if not sanity:ConsumeRateLimit(player.UserId, "CheerPick", os.clock()) then
				return
			end
		end
		if type(payload) ~= "table" or type(payload.contestantId) ~= "string" then
			return
		end
		local bracket = self._bracket
		if not bracket or bracket.isComplete then
			return
		end
		if
			self._cheerOpen
			and TournamentBracket.SetCheerPick(bracket, player.UserId, payload.contestantId)
		then
			print(
				string.format(
					"[TournamentService] Spectator %s cheered for %s (zero-risk free bonus)",
					player.Name,
					payload.contestantId
				)
			)
			self:_broadcastBracket()
		end
	end))
end

return TournamentService
