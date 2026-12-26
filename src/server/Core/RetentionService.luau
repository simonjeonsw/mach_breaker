--!strict
-- Server-Authoritative Daily Retention, 7-Day Login Streak, Daily 3-Quest & Server-Wide Broadcast Service
-- All rewards routed through EconomyService -> SanityValidator (100% whitelisted & capped).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local Remotes = require(ReplicatedStorage.Shared.Network.Remotes)
local DailyRetention = require(ReplicatedStorage.Shared.MathCore.DailyRetention)
local DataService = require(script.Parent.Parent.Persistence.DataService)
local EconomyService = require(script.Parent.Parent.Economy.EconomyService)

local RetentionService = {}
RetentionService.__index = RetentionService

export type RetentionServiceInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_remotes: Remotes.RemoteHandles?,
		_dataService: DataService.DataServiceInstance?,
		_economyService: EconomyService.EconomyServiceInstance?,
	},
	RetentionService
))

function RetentionService.new(): RetentionServiceInstance
	return setmetatable({
		_janitor = Janitor.new(),
		_remotes = nil :: Remotes.RemoteHandles?,
		_dataService = nil :: DataService.DataServiceInstance?,
		_economyService = nil :: EconomyService.EconomyServiceInstance?,
	}, RetentionService)
end

function RetentionService.Init(
	self: RetentionServiceInstance,
	remotes: Remotes.RemoteHandles,
	dataService: DataService.DataServiceInstance,
	economyService: EconomyService.EconomyServiceInstance
)
	self._remotes = remotes
	self._dataService = dataService
	self._economyService = economyService
end

function RetentionService._currentUtcDay(_self: RetentionServiceInstance): number
	return DailyRetention.UtcDayFromUnix(os.time())
end

function RetentionService._onPlayerProfileLoaded(
	self: RetentionServiceInstance,
	player: Player,
	profile: DataService.ProfileData
)
	local utcDay = self:_currentUtcDay()
	DailyRetention.EnsureDailyQuestsForDay(profile, utcDay)

	local streakRes = DailyRetention.EvaluateLoginStreak(profile, utcDay)
	if streakRes.claimed and streakRes.coinsAwarded > 0 and self._economyService then
		self._economyService:GrantCurrencyByUserId(
			player.UserId,
			"soft_coin",
			"daily_streak_bonus",
			streakRes.coinsAwarded
		)
		print(
			string.format(
				"[RetentionService] Daily Streak Day %d claimed for %s (+%d Apex Coins)",
				streakRes.newStreakDay,
				player.Name,
				streakRes.coinsAwarded
			)
		)
	elseif self._dataService then
		self._dataService:SyncPlayer(player)
	end
end

function RetentionService.OnOverdriveTriggered(self: RetentionServiceInstance, userId: number)
	local dataService = self._dataService
	if not dataService then
		return
	end
	local prof = dataService:GetProfileDataByUserId(userId)
	if not prof then
		return
	end
	DailyRetention.IncrementQuestProgress(prof, "trigger_overdrive_5", 1, self:_currentUtcDay())
	local player = Players:GetPlayerByUserId(userId)
	if player then
		dataService:SyncPlayer(player)
	end
end

local function getQuestThreshold(questId: string, fallback: number): number
	for _, spec in ipairs(ActiveProfile.dailyRetentionConfig.dailyQuests) do
		if spec.id == questId and type(spec.thresholdValue) == "number" then
			return spec.thresholdValue
		end
	end
	return fallback
end

function RetentionService.OnHeatFinished(
	self: RetentionServiceInstance,
	userId: number,
	scoreValue: number,
	eventId: string?,
	scoreUnit: string?
)
	local dataService = self._dataService
	if not dataService then
		return
	end
	local prof = dataService:GetProfileDataByUserId(userId)
	if not prof then
		return
	end
	local utcDay = self:_currentUtcDay()
	DailyRetention.IncrementQuestProgress(prof, "finish_heats_3", 1, utcDay)
	-- Fix #8: Guard beat_13s_once strictly to slice_01_turbo_sprint (seconds) using parameterized thresholdValue
	local isTurboSprint = (eventId == "slice_01_turbo_sprint")
		and (scoreUnit == nil or scoreUnit == "sec")
	local beatThreshold = getQuestThreshold("beat_13s_once", 13.0)
	if isTurboSprint and scoreValue < beatThreshold then
		DailyRetention.IncrementQuestProgress(prof, "beat_13s_once", 1, utcDay)
	end
	local player = Players:GetPlayerByUserId(userId)
	if player then
		dataService:SyncPlayer(player)
	end
end

function RetentionService.BroadcastBanner(
	self: RetentionServiceInstance,
	kind: "NEW_WORLD_RECORD" | "KNOCKOUT_CHAMPION" | "SERVER_HYPE",
	title: string,
	subtitle: string
)
	print(string.format("[ServerBroadcast] [%s] %s — %s", kind, title, subtitle))
	if self._remotes then
		self._remotes.ServerBroadcast:FireAllClients({
			kind = kind,
			title = title,
			subtitle = subtitle,
			timestamp = os.clock(),
		})
	end
end

function RetentionService.Start(self: RetentionServiceInstance)
	local dataService = self._dataService
	if dataService then
		dataService:OnProfileLoaded(function(player: Player, data: DataService.ProfileData)
			self:_onPlayerProfileLoaded(player, data)
		end)
	end

	local remotes = self._remotes
	if not remotes then
		return
	end

	self._janitor:Add(
		remotes.QuestClaim.OnServerEvent:Connect(function(player: Player, payload: any)
			local economyService = self._economyService
			if economyService then
				local sanity = economyService:GetSanityValidator()
				if not sanity:ConsumeRateLimit(player.UserId, "QuestClaim", os.clock()) then
					return
				end
			end
			if type(payload) ~= "table" or type(payload.questId) ~= "string" then
				return
			end
			if not dataService or not economyService then
				return
			end
			local prof = dataService:GetProfileData(player)
			if not prof then
				return
			end

			local claimRes = DailyRetention.TryClaimQuest(prof, payload.questId)
			if claimRes.success and claimRes.coinsAwarded > 0 then
				local granted = economyService:GrantCurrencyByUserId(
					player.UserId,
					"soft_coin",
					"quest_clear",
					claimRes.coinsAwarded
				)
				if granted > 0 then
					remotes.ClientNotice:FireClient(player, {
						kind = "COINS",
						message = string.format("+%d Apex Coins — Daily Quest Claimed!", granted),
						durationSec = 2.8,
					})
				end
				print(
					string.format(
						"[RetentionService] %s claimed Daily Quest %s (+%d Apex Coins)",
						player.Name,
						payload.questId,
						claimRes.coinsAwarded
					)
				)
			end
		end)
	)
end

return RetentionService
