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

local MonetizationService = {}
MonetizationService.__index = MonetizationService

export type MonetizationServiceInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_dataService: DataService.DataServiceInstance?,
		_economyService: EconomyService.EconomyServiceInstance?,
		_gamePassCache: { [number]: { [string]: boolean } },
	},
	MonetizationService
))

function MonetizationService.new(): MonetizationServiceInstance
	return setmetatable({
		_janitor = Janitor.new(),
		_dataService = nil :: DataService.DataServiceInstance?,
		_economyService = nil :: EconomyService.EconomyServiceInstance?,
		_gamePassCache = {} :: { [number]: { [string]: boolean } },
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
	return 1.0 + (bonusPct / 100.0)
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
	economyService: EconomyService.EconomyServiceInstance
)
	self._dataService = dataService
	self._economyService = economyService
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
				for _, gp in ipairs(ActiveProfile.monetizationCatalog.gamePasses) do
					if gp.robloxAssetId == gamePassId and gp.robloxAssetId > 0 then
						local cache = self._gamePassCache[player.UserId]
						if not cache then
							cache = {}
							self._gamePassCache[player.UserId] = cache
						end
						cache[gp.id] = true
					end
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
