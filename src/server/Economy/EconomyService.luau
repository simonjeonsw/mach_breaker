--!strict
-- Server-Authoritative Economy & Shop Transaction Service
-- Routes all coin/medal grants through SanityValidator and executes atomic ShopLedger unlock/equip operations.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local Remotes = require(ReplicatedStorage.Shared.Network.Remotes)
local ShopLedger = require(ReplicatedStorage.Shared.MathCore.ShopLedger)
local SanityValidator = require(script.Parent.Parent.Security.SanityValidator)
local DataService = require(script.Parent.Parent.Persistence.DataService)

local EconomyService = {}
EconomyService.__index = EconomyService

export type EconomyServiceInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_remotes: Remotes.RemoteHandles?,
		_dataService: DataService.DataServiceInstance?,
		_sanity: SanityValidator.SanityValidatorInstance,
		_coinHistory: { [number]: { SanityValidator.CurrencyGrantRecord } },
		_medalHistory: { [number]: { SanityValidator.CurrencyGrantRecord } },
		_onLoadoutChanged: ((player: Player, archetypeId: string) -> ())?,
		_onPlayerActivity: ((userId: number) -> ())?,
	},
	EconomyService
))

function EconomyService.new(): EconomyServiceInstance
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

	return setmetatable({
		_janitor = Janitor.new(),
		_remotes = nil :: Remotes.RemoteHandles?,
		_dataService = nil :: DataService.DataServiceInstance?,
		_sanity = sanity,
		_coinHistory = {} :: { [number]: { SanityValidator.CurrencyGrantRecord } },
		_medalHistory = {} :: { [number]: { SanityValidator.CurrencyGrantRecord } },
		_onLoadoutChanged = nil :: ((player: Player, archetypeId: string) -> ())?,
		_onPlayerActivity = nil :: ((userId: number) -> ())?,
	}, EconomyService)
end

function EconomyService.GetSanityValidator(
	self: EconomyServiceInstance
): SanityValidator.SanityValidatorInstance
	return self._sanity
end

function EconomyService.GetCoinHistory(
	self: EconomyServiceInstance,
	userId: number
): { SanityValidator.CurrencyGrantRecord }
	local hist = self._coinHistory[userId]
	if not hist then
		hist = {}
		self._coinHistory[userId] = hist
	end
	return hist
end

function EconomyService.SetLoadoutChangedCallback(
	self: EconomyServiceInstance,
	cb: (player: Player, archetypeId: string) -> ()
)
	self._onLoadoutChanged = cb
end

function EconomyService.SetPlayerActivityCallback(
	self: EconomyServiceInstance,
	cb: (userId: number) -> ()
)
	self._onPlayerActivity = cb
end

function EconomyService.GrantCurrencyByUserId(
	self: EconomyServiceInstance,
	userId: number,
	currencyId: "soft_coin" | "prestige_token",
	sourceId: string,
	amount: number
): number
	local dataService = self._dataService
	if not dataService then
		return 0
	end
	local profile = dataService:GetProfileDataByUserId(userId)
	if not profile then
		return 0
	end

	local nowSec = os.clock()
	local historyMap = if currencyId == "soft_coin" then self._coinHistory else self._medalHistory
	local existingHistory = historyMap[userId]
	local history: { SanityValidator.CurrencyGrantRecord }
	if existingHistory then
		history = existingHistory
	else
		local fresh: { SanityValidator.CurrencyGrantRecord } = {}
		historyMap[userId] = fresh
		history = fresh
	end

	-- Fix #8: Prune currency history entries older than 60s before validation/insertion
	while #history > 0 and (nowSec - history[1].timestampSec) > 60 do
		table.remove(history, 1)
	end

	local currentBalance = if currencyId == "soft_coin" then profile.coins else profile.medals
	local check = self._sanity:ValidateCurrencyGrant(
		sourceId,
		amount,
		history,
		nowSec,
		currencyId,
		currentBalance
	)
	if not check.allowed then
		warn(
			string.format(
				"[EconomyService] Blocked %s grant (source=%s, user=%d): %s",
				currencyId,
				sourceId,
				userId,
				check.reason
			)
		)
		return 0
	end

	table.insert(history, { timestampSec = nowSec, amount = amount })
	local newBalance = currentBalance + amount
	if currencyId == "soft_coin" then
		profile.coins = newBalance
	else
		profile.medals = newBalance
	end

	local player = Players:GetPlayerByUserId(userId)
	local label = if currencyId == "soft_coin" then "Apex Coins" else "Apex Medals"
	print(
		string.format(
			"[EconomyService] Granted +%d %s to %s (source=%s, balance=%d)",
			amount,
			label,
			if player then player.Name else tostring(userId),
			sourceId,
			newBalance
		)
	)

	if player then
		dataService:SyncPlayer(player)
	end

	return amount
end

function EconomyService._handlePurchaseRequest(
	self: EconomyServiceInstance,
	player: Player,
	payload: any
)
	local nowSec = os.clock()
	if not self._sanity:ConsumeRateLimit(player.UserId, "PurchaseRequest", nowSec) then
		return
	end
	if type(payload) ~= "table" or type(payload.action) ~= "string" then
		return
	end

	local dataService = self._dataService
	if not dataService then
		return
	end
	local profile = dataService:GetProfileData(player)
	if not profile then
		return
	end

	if self._onPlayerActivity then
		self._onPlayerActivity(player.UserId)
	end

	if payload.action == "set_vfx_quality" then
		local q = payload.vfxQuality
		if q == "High" or q == "Medium" or q == "Low" or q == "Off" then
			profile.vfxQuality = q
			dataService:SyncPlayer(player)
		end
		return
	end

	if payload.action == "set_audio_muted" then
		if type(payload.audioMuted) == "boolean" then
			profile.audioMuted = payload.audioMuted
			dataService:SyncPlayer(player)
		end
		return
	end

	if payload.action == "set_avatar_mode" then
		local modeVal = if type(payload.mode) == "string"
			then payload.mode
			elseif type(payload.itemId) == "string" then payload.itemId
			else ""
		local modeRes = ShopLedger.TrySetAvatarDisplayMode(profile, modeVal)
		if modeRes.success then
			print(
				string.format(
					"[EconomyService] %s set_avatar_mode -> %s",
					player.Name,
					profile.avatarDisplayMode
				)
			)
			dataService:SyncPlayer(player)
		else
			print(
				string.format(
					"[EconomyService] Rejected set_avatar_mode=%s for %s (%s)",
					modeVal,
					player.Name,
					modeRes.reason
				)
			)
		end
		return
	end

	if payload.action == "set_companion" then
		local targetId: string? = if type(payload.itemId) == "string" then payload.itemId else nil
		local compRes = ShopLedger.TrySetEquippedCompanion(profile, targetId)
		if compRes.success then
			print(
				string.format(
					"[EconomyService] %s set_companion -> %s",
					player.Name,
					tostring(profile.equippedCompanionId or "NONE")
				)
			)
			dataService:SyncPlayer(player)
		else
			print(
				string.format(
					"[EconomyService] Rejected set_companion=%s for %s (%s)",
					tostring(targetId),
					player.Name,
					compRes.reason
				)
			)
		end
		return
	end

	local category = payload.category
	local itemId = payload.itemId
	if
		(category ~= "archetype" and category ~= "aura" and category ~= "finishVfx")
		or type(itemId) ~= "string"
	then
		return
	end

	local res: ShopLedger.TransactionResult
	if payload.action == "unlock" then
		res = ShopLedger.TryUnlockItem(profile, category :: ShopLedger.ShopCategory, itemId)
	elseif payload.action == "equip" then
		res = ShopLedger.TryEquipItem(profile, category :: ShopLedger.ShopCategory, itemId)
	else
		return
	end

	if res.success then
		print(
			string.format(
				"[EconomyService] %s %s %s:%s (cost=%d, balance=%d)",
				player.Name,
				payload.action,
				category,
				itemId,
				res.costDeducted,
				res.newCoinBalance
			)
		)
		if payload.action == "unlock" and self._remotes then
			self._remotes.ClientNotice:FireClient(player, {
				kind = "SUCCESS",
				message = "Unlocked & Equipped!",
				durationSec = 2.5,
			})
		end
		if category == "archetype" and self._onLoadoutChanged then
			self._onLoadoutChanged(player, profile.equippedArchetype)
		end
		dataService:SyncPlayer(player)
	else
		if res.reason == "INSUFFICIENT_FUNDS" and self._remotes then
			self._remotes.ClientNotice:FireClient(player, {
				kind = "WARN",
				message = "Not enough Apex Coins!",
				durationSec = 2.5,
			})
		end
		print(
			string.format(
				"[EconomyService] Rejected %s %s:%s for %s (%s)",
				payload.action,
				category,
				itemId,
				player.Name,
				res.reason
			)
		)
	end
end

function EconomyService.Init(
	self: EconomyServiceInstance,
	remotes: Remotes.RemoteHandles,
	dataService: DataService.DataServiceInstance
)
	self._remotes = remotes
	self._dataService = dataService
end

function EconomyService.Start(self: EconomyServiceInstance)
	local remotes = self._remotes
	if not remotes then
		return
	end

	self._janitor:Add(
		remotes.PurchaseRequest.OnServerEvent:Connect(function(player: Player, payload: any)
			self:_handlePurchaseRequest(player, payload)
		end)
	)

	self._janitor:Add(Players.PlayerRemoving:Connect(function(player: Player)
		self._sanity:ClearPlayer(player.UserId)
		self._coinHistory[player.UserId] = nil
		self._medalHistory[player.UserId] = nil
	end))
end

return EconomyService
