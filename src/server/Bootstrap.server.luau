--!strict
-- Single Server Entry Point (Deterministic Init -> Start Lifecycle)
-- Phase 3E: Adds persistent EnvironmentService (HeliosLobbyHub + Lighting) and LobbyQueueService.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Shared.Network.Remotes)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local TournamentBracket = require(ReplicatedStorage.Shared.MathCore.TournamentBracket)
local QueueManager = require(ReplicatedStorage.Shared.MathCore.QueueManager)
local DataService = require(script.Parent.Persistence.DataService)
local PolicyGuardService = require(script.Parent.Economy.PolicyGuardService)
local FunnelTelemetryService = require(script.Parent.Analytics.FunnelTelemetryService)
local EconomyService = require(script.Parent.Economy.EconomyService)
local MonetizationService = require(script.Parent.Economy.MonetizationService)
local RetentionService = require(script.Parent.Core.RetentionService)
local GhostReplayService = require(script.Parent.Core.GhostReplayService)
local TournamentService = require(script.Parent.Core.TournamentService)
local EnvironmentService = require(script.Parent.Core.EnvironmentService)
local LobbyQueueService = require(script.Parent.Core.LobbyQueueService)
local DpShowcaseService = require(script.Parent.Core.DpShowcaseService)
local MatchService = require(script.Parent.Core.MatchService)

local remoteHandles = Remotes.InitServer()

local environmentService = EnvironmentService.new()
local lobbyQueueService = LobbyQueueService.new()
local dpShowcaseService = DpShowcaseService.new()
local dataService = DataService.new()
local policyGuardService = PolicyGuardService.new()
local funnelService = FunnelTelemetryService.new()
local economyService = EconomyService.new()
local monetizationService = MonetizationService.new()
local retentionService = RetentionService.new()
local ghostService = GhostReplayService.new()
local tournamentService = TournamentService.new()
local matchService = MatchService.new()

-- 1. Deterministic Init Phase
environmentService:Init(remoteHandles)
environmentService:SetShopBoothTriggeredCallback(function(player: Player)
	lobbyQueueService:TouchPlayerActivity(player.UserId)
end)
environmentService:SetTrainingWarmupRewardCallback(function(player: Player, _stationName: string)
	lobbyQueueService:TouchPlayerActivity(player.UserId)
	return economyService:GrantCurrencyByUserId(
		player.UserId,
		"soft_coin",
		"training_warmup",
		ActiveProfile.visualsAndTraining.trainingWarmupRewardCoins
	)
end)
lobbyQueueService:Init(remoteHandles, environmentService)
dpShowcaseService:Init(remoteHandles, environmentService, lobbyQueueService)
dataService:Init(remoteHandles)
dataService:SetOwnedGamePassesProvider(function(player: Player)
	return monetizationService:GetOwnedGamePasses(player)
end)
dataService:OnProfileLoaded(function(player: Player, data)
	if QueueManager.IsValidMode(data.modePreference) then
		lobbyQueueService:SetPlayerPreferredMode(
			player.UserId,
			data.modePreference :: GameTypes.GameModeId
		)
	end
end)
policyGuardService:Init(remoteHandles)
funnelService:Init(dataService)
economyService:Init(remoteHandles, dataService)
economyService:SetPlayerActivityCallback(function(userId: number)
	lobbyQueueService:TouchPlayerActivity(userId)
end)
monetizationService:Init(dataService, economyService, retentionService)
retentionService:Init(remoteHandles, dataService, economyService)
ghostService:Init(
	remoteHandles,
	dataService,
	function(eventId: string, holderName: string, scoreValue: number)
		matchService:NotifyGlobalRankedBestLoaded(eventId, holderName, scoreValue)
	end
)
tournamentService:Init(
	remoteHandles,
	dataService,
	economyService,
	function(championName: string, bestScore: number, scoreUnit: string)
		local formatted = TournamentBracket.FormatChampionScore(bestScore, scoreUnit)
		retentionService:BroadcastBanner(
			"KNOCKOUT_CHAMPION",
			string.format("KNOCKOUT CHAMPION: %s!", championName),
			string.format("Crowned 1v1 Final Champion (%s)!", formatted)
		)
		matchService:NotifyChampionCrowned(championName, formatted)
	end
)
matchService:Init(remoteHandles, {
	dataService = dataService,
	economyService = economyService,
	monetizationService = monetizationService,
	funnelService = funnelService,
	ghostService = ghostService,
	tournamentService = tournamentService,
	retentionService = retentionService,
	environmentService = environmentService,
	lobbyQueueService = lobbyQueueService,
})

-- 2. Deterministic Start Phase (Environment & DP Showcase build before LobbyQueueService binds gates!)
environmentService:Start()
dpShowcaseService:Start()
lobbyQueueService:Start()
dataService:Start()
policyGuardService:Start()
funnelService:Start()
economyService:Start()
monetizationService:Start()
retentionService:Start()
ghostService:Start()
tournamentService:Start()
matchService:Start()

print(
	"[ServerBootstrap] Hyper Stride: Apex Games Server Online (Phase 3F Production Hardened & Art-Ready)"
)
