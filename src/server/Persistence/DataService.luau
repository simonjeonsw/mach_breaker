--!strict
-- Session-Locked ProfileStore Persistence Service (SchemaVersion = 4)
-- Automatically switches to ProfileStore.Mock in unpublished local Studio sessions (zero DataStore crashes).

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local Remotes = require(ReplicatedStorage.Shared.Network.Remotes)
local ProfileMigration = require(ReplicatedStorage.Shared.MathCore.ProfileMigration)
local ProfileStore = require(ServerScriptService.ServerPackages.ProfileStore)

export type ProfileData = ProfileMigration.ProfileData

local STORE_NAME = ActiveProfile.meta.projectSlug .. "_profiles_v1"

local DataService = {}
DataService.__index = DataService

export type DataServiceInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_remotes: Remotes.RemoteHandles?,
		_store: any,
		_usingMock: boolean,
		_profiles: { [number]: any },
		_loadedCallbacks: { (player: Player, data: ProfileData) -> () },
		_ownedGamePassesProvider: ((player: Player) -> { [string]: boolean })?,
	},
	DataService
))

local function shouldUseMockStore(): boolean
	if game.PlaceId == 0 then
		return true
	end
	if RunService:IsStudio() then
		local ok = pcall(function()
			local probe = DataStoreService:GetDataStore("__probe_access")
			probe:GetAsync("__probe_key")
		end)
		if not ok then
			return true
		end
	end
	return false
end

function DataService.new(): DataServiceInstance
	return setmetatable({
		_janitor = Janitor.new(),
		_remotes = nil :: Remotes.RemoteHandles?,
		_store = nil :: any,
		_usingMock = false,
		_profiles = {} :: { [number]: any },
		_loadedCallbacks = {} :: { (player: Player, data: ProfileData) -> () },
		_ownedGamePassesProvider = nil :: ((player: Player) -> { [string]: boolean })?,
	}, DataService)
end

function DataService.SetOwnedGamePassesProvider(
	self: DataServiceInstance,
	provider: (player: Player) -> { [string]: boolean }
)
	self._ownedGamePassesProvider = provider
end

function DataService.IsUsingMock(self: DataServiceInstance): boolean
	return self._usingMock
end

function DataService.OnProfileLoaded(
	self: DataServiceInstance,
	callback: (player: Player, data: ProfileData) -> ()
)
	table.insert(self._loadedCallbacks, callback)
	for _, player in ipairs(Players:GetPlayers()) do
		local profile = self._profiles[player.UserId]
		if profile and profile:IsActive() then
			task.spawn(callback, player, profile.Data)
		end
	end
end

function DataService.GetProfileData(self: DataServiceInstance, player: Player): ProfileData?
	local profile = self._profiles[player.UserId]
	if profile and profile:IsActive() then
		return profile.Data :: ProfileData
	end
	return nil
end

function DataService.GetProfileDataByUserId(self: DataServiceInstance, userId: number): ProfileData?
	local profile = self._profiles[userId]
	if profile and profile:IsActive() then
		return profile.Data :: ProfileData
	end
	return nil
end

function DataService.SyncPlayer(self: DataServiceInstance, player: Player)
	local remotes = self._remotes
	if not remotes then
		return
	end
	local data = self:GetProfileData(player)
	if not data then
		return
	end

	local ownedGamePasses: { [string]: boolean } = if self._ownedGamePassesProvider
		then self._ownedGamePassesProvider(player)
		else {}

	remotes.ProfileSync:FireClient(player, {
		SchemaVersion = data.SchemaVersion,
		coins = data.coins,
		medals = data.medals,
		unlockedArchetypes = data.unlockedArchetypes,
		equippedArchetype = data.equippedArchetype,
		unlockedCosmetics = data.unlockedCosmetics,
		equippedAura = data.equippedAura,
		equippedFinishVfx = data.equippedFinishVfx,
		personalBests = data.personalBests,
		dailyStreak = data.dailyStreak,
		ftueStep = data.ftueStep,
		vfxQuality = data.vfxQuality,
		racesCompleted = data.racesCompleted,
		lastLoginUtcDay = data.lastLoginUtcDay,
		dailyQuests = data.dailyQuests,
		modePreference = data.modePreference,
		audioMuted = data.audioMuted,
		avatarDisplayMode = data.avatarDisplayMode,
		equippedCompanionId = data.equippedCompanionId,
		ownedGamePasses = ownedGamePasses,
	})
end

function DataService._loadPlayer(self: DataServiceInstance, player: Player)
	if self._profiles[player.UserId] ~= nil then
		return
	end
	if not self._store then
		return
	end

	local key = "Player_" .. tostring(player.UserId)
	local profile = self._store:StartSessionAsync(key, {
		Cancel = function()
			return player.Parent ~= Players
		end,
	})

	if profile == nil then
		if player.Parent == Players then
			player:Kick("Unable to load your player profile session. Please rejoin.")
		end
		return
	end

	if not ProfileMigration.CanMigrate(profile.Data) then
		profile:EndSession()
		if player.Parent == Players then
			player:Kick("Unsupported profile version. Please rejoin a newer server.")
		end
		return
	end
	profile:AddUserId(player.UserId)
	-- TASK-041 [P0-3]: Migrate BEFORE Reconcile so legacy v0 fields (softCoins/prestigeMedals) are never shadowed by 0 defaults!
	ProfileMigration.Migrate(profile.Data)
	profile:Reconcile()

	profile.OnSessionEnd:Connect(function()
		if self._profiles[player.UserId] == profile then
			self._profiles[player.UserId] = nil
		end
		if player.Parent == Players then
			player:Kick("Profile session released on another server. Please rejoin.")
		end
	end)

	if player.Parent ~= Players then
		profile:EndSession()
		return
	end

	self._profiles[player.UserId] = profile
	print(
		string.format(
			"[DataService] Loaded profile for %s (SchemaVersion=%d, coins=%d, archetype=%s, avatarDisplayMode=%s, mock=%s)",
			player.Name,
			profile.Data.SchemaVersion,
			profile.Data.coins,
			profile.Data.equippedArchetype,
			profile.Data.avatarDisplayMode,
			tostring(self._usingMock)
		)
	)

	self:SyncPlayer(player)

	for _, cb in ipairs(self._loadedCallbacks) do
		task.spawn(cb, player, profile.Data)
	end
end

function DataService._releasePlayer(self: DataServiceInstance, player: Player)
	local profile = self._profiles[player.UserId]
	if profile then
		self._profiles[player.UserId] = nil
		profile:EndSession()
	end
end

function DataService.Init(self: DataServiceInstance, remotes: Remotes.RemoteHandles)
	self._remotes = remotes

	local baseStore = ProfileStore.New(STORE_NAME, ProfileMigration.CreateTemplate())
	if shouldUseMockStore() then
		self._usingMock = true
		self._store = baseStore.Mock
		print("[DataService] Local Studio Mode -> ProfileStore.Mock active")
	else
		self._usingMock = false
		self._store = baseStore
		print("[DataService] Live DataStore ProfileStore active -> " .. STORE_NAME)
	end
end

function DataService.Start(self: DataServiceInstance)
	self._janitor:Add(Players.PlayerAdded:Connect(function(player: Player)
		task.spawn(function()
			self:_loadPlayer(player)
		end)
	end))

	self._janitor:Add(Players.PlayerRemoving:Connect(function(player: Player)
		self:_releasePlayer(player)
	end))

	for _, existingPlayer in ipairs(Players:GetPlayers()) do
		task.spawn(function()
			self:_loadPlayer(existingPlayer)
		end)
	end

	game:BindToClose(function()
		for userId, profile in pairs(self._profiles) do
			self._profiles[userId] = nil
			pcall(function()
				profile:EndSession()
			end)
		end
	end)
end

return DataService
