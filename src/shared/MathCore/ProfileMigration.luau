--!strict
-- Pure ProfileStore Schema Template & Versioned Migration Helper (SchemaVersion 0 -> 1 -> 2 -> 3 -> 4)
-- Zero Roblox Instance dependencies; 100% testable headlessly in Lune.

-- selene: allow(incorrect_standard_library_use)
local ActiveProfile = require("../Profiles/ActiveProfile")

export type AvatarDisplayMode = "NATIVE_AVATAR" | "CHARACTER_SKIN"

export type DailyQuestState = {
	progress: number,
	claimed: boolean,
}

export type ProfileData = {
	SchemaVersion: number,
	coins: number,
	medals: number,
	unlockedArchetypes: { [string]: boolean },
	equippedArchetype: string,
	unlockedCosmetics: { [string]: boolean },
	equippedAura: string,
	equippedFinishVfx: string,
	personalBests: { [string]: number },
	dailyStreak: number,
	processedReceipts: { [string]: number },
	ftueStep: number,
	vfxQuality: string,
	-- SchemaVersion 2 additions (Phase 3B)
	racesCompleted: number,
	pbGhosts: { [string]: string }, -- eventId -> 1000-char ASCII hex of 500B GhostCodec buffer (legacy 600-char / 300B supported)
	lastLoginUtcDay: number,
	dailyQuestUtcDay: number,
	dailyQuests: { [string]: DailyQuestState },
	modePreference: string,
	-- SchemaVersion 3 additions (Phase 3F)
	audioMuted: boolean,
	-- SchemaVersion 4 additions (Phase 4B-1: Native R15 Avatar default + future Mini-Companion slot)
	avatarDisplayMode: AvatarDisplayMode,
	equippedCompanionId: string?,
}

local CURRENT_SCHEMA_VERSION = 4

local ProfileMigration = {
	CURRENT_SCHEMA_VERSION = CURRENT_SCHEMA_VERSION,
}

local function getStartingCurrency(currencyId: string): number
	for _, spec in ipairs(ActiveProfile.economy.currencies) do
		if spec.id == currencyId then
			return spec.startingAmount
		end
	end
	return 0
end

local function defaultArchetypeId(): string
	for _, arch in ipairs(ActiveProfile.archetypes) do
		if arch.unlockCostCoins <= 0 then
			return arch.id
		end
	end
	return ActiveProfile.archetypes[1].id
end

local function defaultAuraId(): string
	for _, aura in ipairs(ActiveProfile.cosmeticAuras) do
		if aura.costCoins <= 0 then
			return aura.id
		end
	end
	return ActiveProfile.cosmeticAuras[1].id
end

local function defaultFinishVfxId(): string
	for _, fx in ipairs(ActiveProfile.finishExplosions) do
		if fx.costCoins <= 0 then
			return fx.id
		end
	end
	return ActiveProfile.finishExplosions[1].id
end

function ProfileMigration.CreateTemplate(): ProfileData
	local starterArch = defaultArchetypeId()
	local starterAura = defaultAuraId()
	local starterFinish = defaultFinishVfxId()

	local unlockedArchetypes: { [string]: boolean } = {}
	for _, arch in ipairs(ActiveProfile.archetypes) do
		if arch.unlockCostCoins <= 0 then
			unlockedArchetypes[arch.id] = true
		end
	end

	local unlockedCosmetics: { [string]: boolean } = {}
	for _, aura in ipairs(ActiveProfile.cosmeticAuras) do
		if aura.costCoins <= 0 then
			unlockedCosmetics[aura.id] = true
		end
	end
	for _, fx in ipairs(ActiveProfile.finishExplosions) do
		if fx.costCoins <= 0 then
			unlockedCosmetics[fx.id] = true
		end
	end

	local defaultQuests: { [string]: DailyQuestState } = {}
	for _, q in ipairs(ActiveProfile.dailyRetentionConfig.dailyQuests) do
		defaultQuests[q.id] = { progress = 0, claimed = false }
	end

	return {
		SchemaVersion = CURRENT_SCHEMA_VERSION,
		coins = getStartingCurrency("soft_coin"),
		medals = getStartingCurrency("prestige_token"),
		unlockedArchetypes = unlockedArchetypes,
		equippedArchetype = starterArch,
		unlockedCosmetics = unlockedCosmetics,
		equippedAura = starterAura,
		equippedFinishVfx = starterFinish,
		personalBests = {},
		dailyStreak = 0,
		processedReceipts = {},
		ftueStep = 0,
		vfxQuality = "High",
		racesCompleted = 0,
		pbGhosts = {},
		lastLoginUtcDay = 0,
		dailyQuestUtcDay = 0,
		dailyQuests = defaultQuests,
		modePreference = "CASUAL_HEAT",
		audioMuted = false,
		avatarDisplayMode = "NATIVE_AVATAR",
		equippedCompanionId = nil,
	}
end

local function isFiniteNonNegative(val: any): boolean
	return type(val) == "number" and val == val and val ~= math.huge and val >= 0
end

function ProfileMigration.CanMigrate(raw: { [string]: any }): boolean
	local version = raw.SchemaVersion
	return version == nil
		or (isFiniteNonNegative(version) and version % 1 == 0 and version <= CURRENT_SCHEMA_VERSION)
end

-- Idempotently migrates legacy SchemaVersion 0, 1, or 2 (or pre-reconciled/partial tables) to SchemaVersion 3.
function ProfileMigration.Migrate(rawData: { [string]: any }): ProfileData
	local template = ProfileMigration.CreateTemplate()
	local rawVersion = if type(rawData.SchemaVersion) == "number" then rawData.SchemaVersion else 0

	-- Step 1: Migrate v0/v1 fields cleanly (lossless even if rawData was pre-reconciled with coins=0 / medals=0)
	local useLegacyCoins = isFiniteNonNegative(rawData.softCoins)
		and (not isFiniteNonNegative(rawData.coins) or (rawVersion < 1 and rawData.coins == 0))
	local coins = if useLegacyCoins
		then math.floor(rawData.softCoins)
		elseif isFiniteNonNegative(rawData.coins) then math.floor(rawData.coins)
		else template.coins

	local useLegacyMedals = isFiniteNonNegative(rawData.prestigeMedals)
		and (not isFiniteNonNegative(rawData.medals) or (rawVersion < 1 and rawData.medals == 0))
	local medals = if useLegacyMedals
		then math.floor(rawData.prestigeMedals)
		elseif isFiniteNonNegative(rawData.medals) then math.floor(rawData.medals)
		else template.medals

	local unlockedArchetypes: { [string]: boolean } = table.clone(template.unlockedArchetypes)
	if type(rawData.unlockedArchetypes) == "table" then
		for k, v in pairs(rawData.unlockedArchetypes) do
			if type(k) == "string" and v == true then
				unlockedArchetypes[k] = true
			elseif type(k) == "number" and type(v) == "string" then
				unlockedArchetypes[v] = true
			end
		end
	end

	local equippedArchetype = template.equippedArchetype
	if
		type(rawData.equippedArchetype) == "string"
		and unlockedArchetypes[rawData.equippedArchetype]
	then
		equippedArchetype = rawData.equippedArchetype
	end

	local unlockedCosmetics: { [string]: boolean } = table.clone(template.unlockedCosmetics)
	if type(rawData.unlockedCosmetics) == "table" then
		for k, v in pairs(rawData.unlockedCosmetics) do
			if type(k) == "string" and v == true then
				unlockedCosmetics[k] = true
			elseif type(k) == "number" and type(v) == "string" then
				unlockedCosmetics[v] = true
			end
		end
	end

	local equippedAura = template.equippedAura
	if type(rawData.equippedAura) == "string" and unlockedCosmetics[rawData.equippedAura] then
		equippedAura = rawData.equippedAura
	end

	local equippedFinishVfx = template.equippedFinishVfx
	if
		type(rawData.equippedFinishVfx) == "string"
		and unlockedCosmetics[rawData.equippedFinishVfx]
	then
		equippedFinishVfx = rawData.equippedFinishVfx
	end

	local personalBests: { [string]: number } = {}
	if type(rawData.personalBests) == "table" then
		for k, v in pairs(rawData.personalBests) do
			if type(k) == "string" and isFiniteNonNegative(v) then
				personalBests[k] = v
			end
		end
	end

	local processedReceipts: { [string]: number } = {}
	if type(rawData.processedReceipts) == "table" then
		for k, v in pairs(rawData.processedReceipts) do
			if type(k) == "string" and isFiniteNonNegative(v) then
				processedReceipts[k] = v
			end
		end
	end

	local dailyStreak = if isFiniteNonNegative(rawData.dailyStreak)
		then math.floor(rawData.dailyStreak)
		else 0

	local ftueStep = if isFiniteNonNegative(rawData.ftueStep)
		then math.clamp(math.floor(rawData.ftueStep), 0, 5)
		else 0

	local vfxQuality = template.vfxQuality
	if
		rawData.vfxQuality == "High"
		or rawData.vfxQuality == "Medium"
		or rawData.vfxQuality == "Low"
		or rawData.vfxQuality == "Off"
	then
		vfxQuality = rawData.vfxQuality
	end

	-- Step 2: Migrate v1 -> v2 additions (Phase 3B Retention & Ghost Replay)
	local racesCompleted = if isFiniteNonNegative(rawData.racesCompleted)
		then math.floor(rawData.racesCompleted)
		else 0

	local pbGhosts: { [string]: string } = {}
	if type(rawData.pbGhosts) == "table" then
		for k, v in pairs(rawData.pbGhosts) do
			if type(k) == "string" and type(v) == "string" then
				pbGhosts[k] = v
			end
		end
	end

	local lastLoginUtcDay = if isFiniteNonNegative(rawData.lastLoginUtcDay)
		then math.floor(rawData.lastLoginUtcDay)
		else 0

	local dailyQuestUtcDay = if isFiniteNonNegative(rawData.dailyQuestUtcDay)
		then math.floor(rawData.dailyQuestUtcDay)
		else 0

	local dailyQuests: { [string]: DailyQuestState } = {}
	for qId, defaultState in pairs(template.dailyQuests) do
		dailyQuests[qId] = { progress = defaultState.progress, claimed = defaultState.claimed }
	end
	if type(rawData.dailyQuests) == "table" then
		for qId, entry in pairs(rawData.dailyQuests) do
			if type(qId) == "string" and type(entry) == "table" then
				local prog = if isFiniteNonNegative(entry.progress)
					then math.floor(entry.progress)
					else 0
				local clm = (entry.claimed == true)
				dailyQuests[qId] = { progress = prog, claimed = clm }
			end
		end
	end

	local modePreference = template.modePreference
	if
		rawData.modePreference == "CASUAL_HEAT"
		or rawData.modePreference == "KNOCKOUT_TOURNAMENT"
		or rawData.modePreference == "RANKED_TIMETRIAL"
	then
		modePreference = rawData.modePreference
	end

	-- Step 3: Migrate v2 -> v3 additions (Phase 3F audio mute preference)
	local audioMuted = (rawData.audioMuted == true)

	-- Step 4: Migrate v3 -> v4 additions (Phase 4B-1 native avatar display mode & companion slot)
	local avatarDisplayMode: AvatarDisplayMode = if rawData.avatarDisplayMode
			== "CHARACTER_SKIN"
		then "CHARACTER_SKIN"
		else "NATIVE_AVATAR"
	local equippedCompanionId: string? = if type(rawData.equippedCompanionId) == "string"
			and #rawData.equippedCompanionId > 0
		then rawData.equippedCompanionId
		else nil

	local nextVersion = math.max(rawVersion, CURRENT_SCHEMA_VERSION)

	local migrated: ProfileData = {
		SchemaVersion = nextVersion,
		coins = coins,
		medals = medals,
		unlockedArchetypes = unlockedArchetypes,
		equippedArchetype = equippedArchetype,
		unlockedCosmetics = unlockedCosmetics,
		equippedAura = equippedAura,
		equippedFinishVfx = equippedFinishVfx,
		personalBests = personalBests,
		dailyStreak = dailyStreak,
		processedReceipts = processedReceipts,
		ftueStep = ftueStep,
		vfxQuality = vfxQuality,
		racesCompleted = racesCompleted,
		pbGhosts = pbGhosts,
		lastLoginUtcDay = lastLoginUtcDay,
		dailyQuestUtcDay = dailyQuestUtcDay,
		dailyQuests = dailyQuests,
		modePreference = modePreference,
		audioMuted = audioMuted,
		avatarDisplayMode = avatarDisplayMode,
		equippedCompanionId = equippedCompanionId,
	}

	for k in pairs(rawData) do
		rawData[k] = nil
	end
	for k, v in pairs(migrated :: { [string]: any }) do
		rawData[k] = v
	end

	return migrated
end

return ProfileMigration
