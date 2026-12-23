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
local MatchService = require(script.Parent.Core.MatchService)

local remoteHandles = Remotes.InitServer()

local dataService = DataService.new()
local policyGuardService = PolicyGuardService.new()
local funnelService = FunnelTelemetryService.new()
local economyService = EconomyService.new()
local monetizationService = MonetizationService.new()
local matchService = MatchService.new()

-- 1. Deterministic Init Phase
dataService:Init(remoteHandles)
policyGuardService:Init(remoteHandles)
funnelService:Init(dataService)
economyService:Init(remoteHandles, dataService)
monetizationService:Init(dataService, economyService)
matchService:Init(remoteHandles, {
	dataService = dataService,
	economyService = economyService,
	monetizationService = monetizationService,
	funnelService = funnelService,
})

-- 2. Deterministic Start Phase
dataService:Start()
policyGuardService:Start()
funnelService:Start()
economyService:Start()
monetizationService:Start()
matchService:Start()

print("[ServerBootstrap] Hyper Stride: Apex Games Server Online (Phase 3A MVP)")
