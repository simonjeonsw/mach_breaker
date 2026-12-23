--!strict
-- Pure ProfileStore Schema Template & Versioned Migration Helper (SchemaVersion 0 -> 1)
-- Zero Roblox Instance dependencies; 100% testable headlessly in Lune.

-- selene: allow(incorrect_standard_library_use)
local ActiveProfile = require("../Profiles/ActiveProfile")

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
}

local CURRENT_SCHEMA_VERSION = 1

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
	}
end

local function isFiniteNonNegative(val: any): boolean
	return type(val) == "number" and val == val and val ~= math.huge and val >= 0
end

-- Idempotently migrates legacy SchemaVersion 0 (or partial/corrupted tables) to SchemaVersion 1.
function ProfileMigration.Migrate(rawData: { [string]: any }): ProfileData
	local template = ProfileMigration.CreateTemplate()
	local rawVersion = if type(rawData.SchemaVersion) == "number" then rawData.SchemaVersion else 0

	-- Handle legacy v0 field aliases if present
	local coins = if isFiniteNonNegative(rawData.coins)
		then math.floor(rawData.coins)
		elseif isFiniteNonNegative(rawData.softCoins) then math.floor(rawData.softCoins)
		else template.coins

	local medals = if isFiniteNonNegative(rawData.medals)
		then math.floor(rawData.medals)
		elseif isFiniteNonNegative(rawData.prestigeMedals) then math.floor(
			rawData.prestigeMedals
		)
		else template.medals

	local unlockedArchetypes: { [string]: boolean } = table.clone(template.unlockedArchetypes)
	if type(rawData.unlockedArchetypes) == "table" then
		for k, v in pairs(rawData.unlockedArchetypes) do
			if type(k) == "string" and v == true then
				unlockedArchetypes[k] = true
			elseif type(k) == "number" and type(v) == "string" then
				-- Support v0 array-style unlocked list migration -> dictionary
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
	}

	-- Mutate rawData in place so ProfileStore.Data updates cleanly without breaking table identity
	for k in pairs(rawData) do
		rawData[k] = nil
	end
	for k, v in pairs(migrated :: { [string]: any }) do
		rawData[k] = v
	end

	return migrated
end

return ProfileMigration
