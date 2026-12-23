--!strict
-- 5-Step FTUE Onboarding Funnel Telemetry Service (AnalyticsService)
-- Exact steps: 1=Joined, 2=FirstRaceStarted, 3=FirstOverdriveTriggered, 4=FirstRaceFinished, 5=SecondRaceStarted

local AnalyticsService = game:GetService("AnalyticsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local DataService = require(script.Parent.Parent.Persistence.DataService)

export type FtueStepSpec = {
	index: number,
	name: string,
}

local FTUE_STEPS: { [number]: string } = {
	[1] = "Joined",
	[2] = "FirstRaceStarted",
	[3] = "FirstOverdriveTriggered",
	[4] = "FirstRaceFinished",
	[5] = "SecondRaceStarted",
}

local FunnelTelemetryService = {}
FunnelTelemetryService.__index = FunnelTelemetryService

export type FunnelTelemetryServiceInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_dataService: DataService.DataServiceInstance?,
		_sessionHighestStep: { [number]: number },
	},
	FunnelTelemetryService
))

function FunnelTelemetryService.new(): FunnelTelemetryServiceInstance
	return setmetatable({
		_janitor = Janitor.new(),
		_dataService = nil :: DataService.DataServiceInstance?,
		_sessionHighestStep = {} :: { [number]: number },
	}, FunnelTelemetryService)
end

function FunnelTelemetryService.Init(
	self: FunnelTelemetryServiceInstance,
	dataService: DataService.DataServiceInstance
)
	self._dataService = dataService
end

function FunnelTelemetryService.RecordStep(
	self: FunnelTelemetryServiceInstance,
	player: Player,
	stepIndex: number
)
	local stepName = FTUE_STEPS[stepIndex]
	if not stepName then
		return
	end

	local dataService = self._dataService
	local profileData = if dataService then dataService:GetProfileData(player) else nil
	local persistedStep = if profileData then profileData.ftueStep else 0
	local memStep = self._sessionHighestStep[player.UserId] or 0
	local highestReached = math.max(persistedStep, memStep)

	if stepIndex <= highestReached then
		return
	end

	self._sessionHighestStep[player.UserId] = stepIndex
	if profileData then
		profileData.ftueStep = stepIndex
	end

	-- Safe wrapper: AnalyticsService may warn/error in unpublished local Studio sessions
	pcall(function()
		AnalyticsService:LogOnboardingFunnelStepEvent(player, stepIndex, stepName)
	end)

	print(
		string.format(
			"[FunnelTelemetry] Player %s -> Step %d (%s)",
			player.Name,
			stepIndex,
			stepName
		)
	)
end

function FunnelTelemetryService.RecordStepByUserId(
	self: FunnelTelemetryServiceInstance,
	userId: number,
	stepIndex: number
)
	local player = Players:GetPlayerByUserId(userId)
	if player then
		self:RecordStep(player, stepIndex)
	end
end

function FunnelTelemetryService.Start(self: FunnelTelemetryServiceInstance)
	local dataService = self._dataService
	if dataService then
		dataService:OnProfileLoaded(function(player: Player)
			self:RecordStep(player, 1)
		end)
	end

	self._janitor:Add(Players.PlayerRemoving:Connect(function(player: Player)
		self._sessionHighestStep[player.UserId] = nil
	end))
end

return FunnelTelemetryService
