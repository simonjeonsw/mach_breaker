--!strict
-- Server-Authoritative Monetization Service (GamePass Ownership Cache + Idempotent ProcessReceipt)
-- Guarantees zero duplicate DevProduct grants via profile.processedReceipts[PurchaseId].

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local ShopLedger = require(ReplicatedStorage.Shared.MathCore.ShopLedger)
local DataService = require(script.Parent.Parent.Persistence.DataService)
local EconomyService = require(script.Parent.EconomyService)
local RetentionService = require(script.Parent.Parent.Core.RetentionService)

local MonetizationService = {}
MonetizationService.__index = MonetizationService

export type MonetizationServiceInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_dataService: DataService.DataServiceInstance?,
		_economyService: EconomyService.EconomyServiceInstance?,
		_retentionService: RetentionService.RetentionServiceInstance?,
		_gamePassCache: { [number]: { [string]: boolean } },
		_serverHypeEndsAt: number,
	},
	MonetizationService
))

function MonetizationService.new(): MonetizationServiceInstance
	return setmetatable({
		_janitor = Janitor.new(),
		_dataService = nil :: DataService.DataServiceInstance?,
		_economyService = nil :: EconomyService.EconomyServiceInstance?,
		_retentionService = nil :: RetentionService.RetentionServiceInstance?,
		_gamePassCache = {} :: { [number]: { [string]: boolean } },
		_serverHypeEndsAt = 0,
	}, MonetizationService)
end

function MonetizationService.OwnsGamePass(
	self: MonetizationServiceInstance,
	player: Player,
	gamePassCatalogId: string
): boolean
	local cache = self._gamePassCache[player.UserId]
	if cache and cache[gamePassCatalogId] ~= nil then
		return cache[gamePassCatalogId]
	end
	return false
end

function MonetizationService.GetOwnedGamePasses(
	self: MonetizationServiceInstance,
	player: Player
): { [string]: boolean }
	local cache = self._gamePassCache[player.UserId]
	if not cache then
		return {}
	end
	return table.clone(cache)
end

function MonetizationService.IsServerHypeActive(self: MonetizationServiceInstance): boolean
	return os.clock() < self._serverHypeEndsAt
end

function MonetizationService.GetServerHypeCoinMultiplier(self: MonetizationServiceInstance): number
	if self:IsServerHypeActive() then
		return 1.0 + (ActiveProfile.session.serverHypeCoinBonusPct / 100.0)
	end
	return 1.0
end

function MonetizationService.ActivateServerHype(
	self: MonetizationServiceInstance,
	activatorName: string
)
	local durationSec = ActiveProfile.session.serverHypeDurationSec
	local bonusPct = ActiveProfile.session.serverHypeCoinBonusPct
	local now = os.clock()
	self._serverHypeEndsAt = math.max(self._serverHypeEndsAt, now) + durationSec
	print(
		string.format(
			"[MonetizationService] SERVER HYPE activated by %s (+%d%% Apex Coins for %ds)",
			activatorName,
			bonusPct,
			durationSec
		)
	)
	if self._retentionService then
		self._retentionService:BroadcastBanner(
			"SERVER_HYPE",
			string.format("SERVER HYPE ACTIVATED! +%d%% COINS FOR 15 MIN!", bonusPct),
			string.format("%s lit up the Helios Stadium Fireworks!", activatorName)
		)
	end
end

function MonetizationService.GetCoinEarnMultiplier(
	self: MonetizationServiceInstance,
	player: Player
): number
	local bonusPct = 0
	for _, gp in ipairs(ActiveProfile.monetizationCatalog.gamePasses) do
		if gp.coinEarnBonusPct > 0 and self:OwnsGamePass(player, gp.id) then
			bonusPct += gp.coinEarnBonusPct
		end
	end
	return (1.0 + (bonusPct / 100.0)) * self:GetServerHypeCoinMultiplier()
end

function MonetizationService._refreshPlayerGamePasses(
	self: MonetizationServiceInstance,
	player: Player
)
	local ownedMap: { [string]: boolean } = {}
	for _, gp in ipairs(ActiveProfile.monetizationCatalog.gamePasses) do
		if gp.robloxAssetId > 0 then
			local ok, owns = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, gp.robloxAssetId)
			end)
			ownedMap[gp.id] = (ok and owns == true)
		else
			-- Placeholder ID 0 in local dev: cleanly default to unowned without throwing API errors
			ownedMap[gp.id] = false
		end
	end
	if player.Parent == Players then
		self._gamePassCache[player.UserId] = ownedMap
		if self._dataService then
			self._dataService:SyncPlayer(player)
		end
	end
end

function MonetizationService._processReceipt(
	self: MonetizationServiceInstance,
	receiptInfo: {
		PurchaseId: string,
		PlayerId: number,
		ProductId: number,
		PlaceIdWherePurchased: number,
		CurrencySpent: number,
		CurrencyType: Enum.CurrencyType,
	}
): Enum.ProductPurchaseDecision
	local dataService = self._dataService
	local economyService = self._economyService
	if not dataService or not economyService then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local profile = dataService:GetProfileData(player)
	if not profile then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local result = ShopLedger.ProcessReceiptPure(
		profile,
		receiptInfo.PurchaseId,
		receiptInfo.ProductId,
		economyService:GetSanityValidator(),
		economyService:GetCoinHistory(player.UserId),
		os.clock()
	)

	if result.decision == "PurchaseGranted" then
		if not result.alreadyProcessed then
			local prod = ShopLedger.FindDevProductByCatalogOrAssetId(receiptInfo.ProductId)
			if prod and prod.id == "dp_stadium_hype" then
				self:ActivateServerHype(player.Name)
			end
			print(
				string.format(
					"[MonetizationService] Processed receipt %s for %s (+%d Apex Coins)",
					receiptInfo.PurchaseId,
					player.Name,
					result.coinsGranted
				)
			)
			dataService:SyncPlayer(player)
		end
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end

	warn(
		string.format(
			"[MonetizationService] Receipt %s deferred: %s",
			receiptInfo.PurchaseId,
			result.reason
		)
	)
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

function MonetizationService.Init(
	self: MonetizationServiceInstance,
	dataService: DataService.DataServiceInstance,
	economyService: EconomyService.EconomyServiceInstance,
	retentionService: RetentionService.RetentionServiceInstance?
)
	self._dataService = dataService
	self._economyService = economyService
	self._retentionService = retentionService
end

function MonetizationService.Start(self: MonetizationServiceInstance)
	MarketplaceService.ProcessReceipt = function(receiptInfo)
		return self:_processReceipt(receiptInfo)
	end

	self._janitor:Add(
		MarketplaceService.PromptGamePassPurchaseFinished:Connect(
			function(player: Player, gamePassId: number, wasPurchased: boolean)
				if not wasPurchased then
					return
				end
				local updated = false
				for _, gp in ipairs(ActiveProfile.monetizationCatalog.gamePasses) do
					if gp.robloxAssetId == gamePassId and gp.robloxAssetId > 0 then
						local cache = self._gamePassCache[player.UserId]
						if not cache then
							cache = {}
							self._gamePassCache[player.UserId] = cache
						end
						cache[gp.id] = true
						updated = true
					end
				end
				if updated and self._dataService then
					self._dataService:SyncPlayer(player)
				end
			end
		)
	)

	self._janitor:Add(Players.PlayerAdded:Connect(function(player: Player)
		task.spawn(function()
			self:_refreshPlayerGamePasses(player)
		end)
	end))

	self._janitor:Add(Players.PlayerRemoving:Connect(function(player: Player)
		self._gamePassCache[player.UserId] = nil
	end))

	for _, existingPlayer in ipairs(Players:GetPlayers()) do
		task.spawn(function()
			self:_refreshPlayerGamePasses(existingPlayer)
		end)
	end
end

return MonetizationService
