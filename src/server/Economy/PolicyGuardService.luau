--!strict
-- Server-Authoritative PolicyService & TextService Compliance Guard ([G-POLICY])
-- Enforces conservative ArePaidRandomItemsRestricted fallback on API errors and filters all user text.

local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Remotes = require(ReplicatedStorage.Shared.Network.Remotes)
local PolicyRules = require(ReplicatedStorage.Shared.MathCore.PolicyRules)

export type PolicyFlags = PolicyRules.PolicyFlags

local PolicyGuardService = {}
PolicyGuardService.__index = PolicyGuardService

export type PolicyGuardServiceInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_remotes: Remotes.RemoteHandles?,
		_playerPolicies: { [number]: PolicyFlags },
	},
	PolicyGuardService
))

function PolicyGuardService.new(): PolicyGuardServiceInstance
	return setmetatable({
		_janitor = Janitor.new(),
		_remotes = nil :: Remotes.RemoteHandles?,
		_playerPolicies = {} :: { [number]: PolicyFlags },
	}, PolicyGuardService)
end

function PolicyGuardService.GetPolicyForPlayer(
	self: PolicyGuardServiceInstance,
	player: Player
): PolicyFlags
	return self._playerPolicies[player.UserId] or PolicyRules.ConservativeFallback()
end

function PolicyGuardService.CanOfferPaidRandomItem(
	self: PolicyGuardServiceInstance,
	player: Player
): boolean
	return PolicyRules.CanOfferPaidRandomItem(self:GetPolicyForPlayer(player))
end

function PolicyGuardService.FilterPlayerTextAsync(
	_self: PolicyGuardServiceInstance,
	player: Player,
	rawText: string
): string
	if type(rawText) ~= "string" or rawText == "" then
		return ""
	end
	local trimmed = string.sub(rawText, 1, 128)
	local ok, filtered = pcall(function()
		local result = TextService:FilterStringAsync(trimmed, player.UserId)
		return result:GetNonChatStringForBroadcastAsync()
	end)
	if ok and type(filtered) == "string" then
		return filtered
	end
	return "###"
end

function PolicyGuardService._resolvePlayerPolicy(self: PolicyGuardServiceInstance, player: Player)
	local ok, rawInfo = pcall(function()
		return PolicyService:GetPolicyInfoForPlayerAsync(player)
	end)

	local flags = if ok
		then PolicyRules.NormalizeRawPolicy(rawInfo)
		else PolicyRules.ConservativeFallback()

	if player.Parent ~= Players then
		return
	end

	self._playerPolicies[player.UserId] = flags
	print(
		string.format(
			"[PolicyGuard] %s policy resolved | ArePaidRandomItemsRestricted=%s | ok=%s",
			player.Name,
			tostring(flags.ArePaidRandomItemsRestricted),
			tostring(ok)
		)
	)

	if self._remotes then
		self._remotes.PolicySync:FireClient(player, flags)
	end
end

function PolicyGuardService.Init(self: PolicyGuardServiceInstance, remotes: Remotes.RemoteHandles)
	self._remotes = remotes
end

function PolicyGuardService.Start(self: PolicyGuardServiceInstance)
	self._janitor:Add(Players.PlayerAdded:Connect(function(player: Player)
		task.spawn(function()
			self:_resolvePlayerPolicy(player)
		end)
	end))

	self._janitor:Add(Players.PlayerRemoving:Connect(function(player: Player)
		self._playerPolicies[player.UserId] = nil
	end))

	for _, existingPlayer in ipairs(Players:GetPlayers()) do
		task.spawn(function()
			self:_resolvePlayerPolicy(existingPlayer)
		end)
	end
end

return PolicyGuardService
