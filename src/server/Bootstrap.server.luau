--!strict
-- Single Server Entry Point (Deterministic Init -> Start Lifecycle)
-- Matches docs/10_project_blueprints/08_TECHNICAL_DESIGN_DOC.md

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Shared.Network.Remotes)
local DataService = require(script.Parent.Persistence.DataService)
local PolicyGuardService = require(script.Parent.Economy.PolicyGuardService)
local FunnelTelemetryService = require(script.Parent.Analytics.FunnelTelemetryService)
local EconomyService = require(script.Parent.Economy.EconomyService)
local MonetizationService = require(script.Parent.Economy.MonetizationService)
local RetentionService = require(script.Parent.Core.RetentionService)
local GhostReplayService = require(script.Parent.Core.GhostReplayService)
local TournamentService = require(script.Parent.Core.TournamentService)
local MatchService = require(script.Parent.Core.MatchService)

local remoteHandles = Remotes.InitServer()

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
dataService:Init(remoteHandles)
policyGuardService:Init(remoteHandles)
funnelService:Init(dataService)
economyService:Init(remoteHandles, dataService)
monetizationService:Init(dataService, economyService)
retentionService:Init(remoteHandles, dataService, economyService)
ghostService:Init(remoteHandles, dataService)
tournamentService:Init(
	remoteHandles,
	dataService,
	economyService,
	function(championName: string, bestScore: number, scoreUnit: string)
		local formatted = if scoreUnit == "m"
			then string.format("%.1fm", bestScore)
			else string.format("%.2fs", bestScore)
		retentionService:BroadcastBanner(
			"KNOCKOUT_CHAMPION",
			string.format("KNOCKOUT CHAMPION: %s!", championName),
			string.format("Crowned 1v1 Final Champion (%s)!", formatted)
		)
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
})

-- 2. Deterministic Start Phase
dataService:Start()
policyGuardService:Start()
funnelService:Start()
economyService:Start()
monetizationService:Start()
retentionService:Start()
ghostService:Start()
tournamentService:Start()
matchService:Start()

print("[ServerBootstrap] Hyper Stride: Apex Games Server Online (Phase 3D White-Box Polish)")
