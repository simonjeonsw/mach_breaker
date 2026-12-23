--!strict
-- Single Server Entry Point (Deterministic Init -> Start Lifecycle)
-- Matches docs/10_project_blueprints/08_TECHNICAL_DESIGN_DOC.md

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Shared.Network.Remotes)
local MatchService = require(script.Parent.Core.MatchService)

local remoteHandles = Remotes.InitServer()
local matchService = MatchService.new()

matchService:Init(remoteHandles)
matchService:Start()

print("[ServerBootstrap] Hyper Stride: Apex Games Server Online (Vertical Slice #1)")
