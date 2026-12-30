--!strict
-- Compiles configs/profiles/<gameProfileId>.json (resolved from PROJECT_MANIFEST.json)
-- into a strictly typed, zero-hardcoding Luau module: src/shared/Profiles/ActiveProfile.luau
local fs = require("@lune/fs")
local serde = require("@lune/serde")

local manifestRaw = fs.readFile("PROJECT_MANIFEST.json")
local manifest = serde.decode("json", manifestRaw)
local profileId = manifest.project.gameProfileId
assert(
	type(profileId) == "string" and #profileId > 0,
	"Missing project.gameProfileId in PROJECT_MANIFEST.json"
)

local profilePath = string.format("configs/profiles/%s.json", profileId)
assert(fs.isFile(profilePath), "Profile JSON not found: " .. profilePath)

local profileData = serde.decode("json", fs.readFile(profilePath))

local playlistPath = string.format("configs/profiles/%s.playlists.json", profileId)
profileData.playlists = serde.decode("json", fs.readFile(playlistPath))
local validate = require("./validate_profile")
validate(profileData)

local function isArray(tbl: { [any]: any }): boolean
	local count = 0
	for k in pairs(tbl) do
		if type(k) ~= "number" or k < 1 or math.floor(k) ~= k then
			return false
		end
		count += 1
	end
	for i = 1, count do
		if tbl[i] == nil then
			return false
		end
	end
	return true
end

local function isValidIdent(key: string): boolean
	return string.match(key, "^[%a_][%w_]*$") ~= nil
end

local function serializeValue(val: any, indentLevel: number): string
	local t = type(val)
	if t == "nil" then
		return "nil"
	elseif t == "boolean" then
		return if val then "true" else "false"
	elseif t == "number" then
		if math.floor(val) == val and math.abs(val) < 1e12 then
			return string.format("%d", val)
		end
		return tostring(val)
	elseif t == "string" then
		return string.format("%q", val)
	elseif t == "table" then
		local tabs = string.rep("\t", indentLevel)
		local innerTabs = string.rep("\t", indentLevel + 1)
		if isArray(val) then
			if #val == 0 then
				return "{}"
			end
			local allSimple = true
			for _, item in ipairs(val) do
				if type(item) == "table" then
					allSimple = false
					break
				end
			end
			if allSimple and #val <= 8 then
				local parts = {}
				for _, item in ipairs(val) do
					table.insert(parts, serializeValue(item, 0))
				end
				local inline = "{ " .. table.concat(parts, ", ") .. " }"
				if #inline + indentLevel * 4 <= 68 then
					return inline
				end
			end
			local lines = { "{" }
			for _, item in ipairs(val) do
				table.insert(lines, innerTabs .. serializeValue(item, indentLevel + 1) .. ",")
			end
			table.insert(lines, tabs .. "}")
			return table.concat(lines, "\n")
		else
			local keys = {}
			for k in pairs(val) do
				if k ~= "$schema" then
					table.insert(keys, tostring(k))
				end
			end
			table.sort(keys)
			if #keys == 0 then
				return "{}"
			end
			local lines = { "{" }
			for _, k in ipairs(keys) do
				local keyExpr = if isValidIdent(k) then k else string.format("[%q]", k)
				local v = val[k]
				table.insert(
					lines,
					innerTabs .. keyExpr .. " = " .. serializeValue(v, indentLevel + 1) .. ","
				)
			end
			table.insert(lines, tabs .. "}")
			return table.concat(lines, "\n")
		end
	end
	error("Unsupported JSON type: " .. t)
end

local typeDefinitions = [[
export type BotSkillTier = {
	jitterHz: number,
	targetMashHz: number,
}

export type CurrencySpec = {
	displayName: string,
	id: string,
	maxGainPerMinuteSanityCap: number,
	maxSoftCap: number,
	startingAmount: number,
}

export type CasualPassiveSpec = {
	bonus: string,
	displayName: string,
	id: string,
	parameters: { [string]: number | boolean | string },
	tradeoff: string,
}

export type ArchetypeSpec = {
	accentHex: string,
	casualPassive: CasualPassiveSpec,
	displayName: string,
	id: string,
	roleTitle: string,
	romSlotIndex: number,
	stats: {
		powerMult: number,
		powerNorm: number,
		speedMult: number,
		speedNorm: number,
		staminaMult: number,
	},
	unlockCostCoins: number,
}

export type CosmeticAuraSpec = {
	costCoins: number,
	displayName: string,
	id: string,
	primaryHex: string,
	secondaryHex: string,
}

export type FinishExplosionSpec = {
	costCoins: number,
	displayName: string,
	id: string,
	primaryHex: string,
}

export type GamePassCatalogItem = {
	coinEarnBonusPct: number,
	displayName: string,
	id: string,
	isPaidRandomItem: boolean,
	robloxAssetId: number,
	robuxPrice: number,
}

export type DevProductCatalogItem = {
	displayName: string,
	id: string,
	isPaidRandomItem: boolean,
	rewardCoins: number,
	robloxProductId: number,
	robuxPrice: number,
}

export type DailyQuestSpec = {
	displayName: string,
	id: string,
	rewardCoins: number,
	target: number,
	thresholdValue: number?,
}

export type ArenaLayoutSpec = {
	lobbyHubCenterZ: number,
	lobbyWalkSpeed: number,
	maglevCarSpacingStuds: number,
	maglevTargetFinishSec: number,
	maglevXOffsetStuds: number,
	podExitOffsetZ: number,
	podSignForwardStuds: number,
	sprintLaneSpacingStuds: number,
	towerInitialHeightStuds: number,
	towerLaneSpacingStuds: number,
	warmupWalkSpeed: number,
}

export type UiThemeSpec = {
	accentCyanHex: string,
	accentGoldHex: string,
	alertCrimsonHex: string,
	maxUiScale: number,
	minUiScale: number,
	touchTargetPx: number,
	compactChatWidthScale: number,
	touchChatHeightScale: number,
	touchDockBottomScale: number,
	mutedSlateHex: string,
	positiveGreenHex: string,
	primaryCobaltHex: string,
	referenceHeightPx: number,
	referenceWidthPx: number,
	surfaceCardHex: string,
	surfaceDarkHex: string,
	textPrimaryHex: string,
}

export type EventStageSpec = {
	daySlot: number,
	defaultWorldRecord: number,
	displayName: string,
	durationSec: number,
	enabledInVerticalSlice: boolean,
	pack: { module: string, label: string, short: string, hint: string }?,
	id: string,
	parameters: { [string]: any },
	qualifyingByDifficulty: { [string]: { number } }?,
	qualifyingMediumByLevel: { number },
	romEventId: number,
	scoreDirection: string,
	scoreUnit: string,
}

export type WorldThemeSpec = {
	lobbySlots: {
		{
			key: string,
			anchor: string,
			offset: { number },
			yaw: number,
			scale: number,
			maxParts: number,
		}
	},
	active: string,
	presets: { [string]: { deck: string, trim: string, track: string } },
}

export type ActiveProfileType = {
	playlists: {
		active: string,
		presets: {
			[string]: {
				selection: string,
				eventCount: number,
				pool: { string },
				exclude: { string },
				avoidRecent: boolean,
			},
		},
	},
	aiBotController: {
		botSkillTiers: { [string]: BotSkillTier },
		minSpeedFloorNorm: number,
		modeBotMix: {
			casualHeat: { string },
			ftueFirstTwoHeats: { string },
			knockoutFinal: { string },
			knockoutRound1: { string },
			knockoutRound2: { string },
		},
		rubberBandProportionalGainKp: number,
		velocitySmoothingTauSec: number,
	},
	archetypeBalanceRules: {
		casualPassivesEnabledModes: { string },
		rankedDisableCasualPassives: boolean,
		rankedNormalizeArchetypeStats: boolean,
		rankedNormalizedBasePowerMult: number,
		rankedNormalizedBaseSpeedMult: number,
	},
	archetypes: { ArchetypeSpec },
	arenaLayout: ArenaLayoutSpec,
	assetMode: string,
	controlsAndFeel: {
		antiMacroEntropySampleSize: number,
		antiMacroJitterGracePulses: number,
		antiMacroMaxInputsPerSec: number,
		antiMacroMinIntervalStdDevMs: number,
		antiMacroPenaltyMult: number,
		antiMacroSlidingWindowSec: { number },
		cameraFovBaseDeg: number,
		cameraFovOverdriveMaxDeg: number,
		coyoteTimeMs: number,
		hitstopMs: number,
		inputBufferMs: number,
		sprintCoastSec: number,
		minAlternatingSeparationMs: number,
		mobileThumbLayoutVerified: boolean,
		playerHitboxGenerosityPct: number,
		rankedRhythmComboDragReliefMaxPct: number,
		rhythmComboDragReliefMaxPct: number,
		simultaneousChordWindowMs: number,
		simultaneousPressPenaltyMult: number,
		singleButtonRepeatPenaltyMult: number,
		strideCycleTriggerStuds: number,
	},
	cosmeticAuras: { CosmeticAuraSpec },
	dailyRetentionConfig: {
		dailyQuests: { DailyQuestSpec },
		streakRewardsCoins: { number },
	},
	economy: {
		currencies: { CurrencySpec },
		matchRewards: {
			participationCoins: number,
			personalBestBonusCoins: number,
			podiumBonusCoins: { number },
			qualifyBonusCoins: number,
			serverRecordBonusMedals: number,
		},
		rewardWhitelists: { string },
	},
	finishExplosions: { FinishExplosionSpec },
	ghostConfig: {
		ghostMaxDurationSec: number,
		ghostSampleHz: number,
	},
	meta: {
		displayName: string,
		genre: string,
		profileId: string,
		projectSlug: string,
		referenceDnaRef: string,
		schemaVersion: number,
	},
	monetizationCatalog: {
		devProducts: { DevProductCatalogItem },
		gamePasses: { GamePassCatalogItem },
	},
	rendaPhysicsDefaults: {
		impulseAlternating: number,
		impulseSimultaneous: number,
		impulseSingle: number,
		linearDragPerSec: number,
		minSpeedFloorNorm: number,
		parabolicCurveK: number,
		quadDragRatePerSec: number,
	},
	security: {
		antiMacroEntropySampleSize: number,
		antiMacroJitterGracePulses: number,
		antiMacroMaxInputsPerSec: number,
		antiMacroMinIntervalStdDevMs: number,
		antiMacroPenaltyMult: number,
		antiMacroSlidingWindowSec: { number },
		enforcePolicyService: boolean,
		enforceTextFiltering: boolean,
		remoteRateLimitsPerSec: { [string]: number },
		rhythmComboDragReliefMaxPct: number,
	},
	session: {
		aiBotBackfill: boolean,
		autoQueueSoloAfterSec: number,
		countdownSec: number,
		finishCoastHoldSec: number,
		gameModes: { string },
		grandPrix: {
			enabled: boolean,
			version: string,
			minStart: number,
			minRemaining: number,
			recruitSec: number,
			level: number,
			rotation: { string },
		},
		goLaunchBurstSec: number,
		lobbyWaitSec: number,
		maxPlayersPerMatch: number,
		minPlayersToStart: number,
		partyCoinBonusPct: number,
		queueCountdownSec: number,
		resultScreenSec: number,
		serverHypeCoinBonusPct: number,
		serverHypeDurationSec: number,
	},
	stagesOrEvents: { EventStageSpec },
	tournamentConfig: {
		advanceBonusCoins: number,
		championCoins: number,
		championMedals: number,
		cheerPredictionBonusCoins: number,
		eventRotation: { string },
		rounds: { number },
	},
	worldThemes: WorldThemeSpec,
	uiTheme: UiThemeSpec,
	visualsAndTraining: {
		atmosphereDensity: number,
		atmosphereGlare: number,
		bloomIntensity: number,
		bloomSize: number,
		bloomThreshold: number,
		companionHideInRanked: boolean,
		companionLobbyOffset: {
			x: number,
			y: number,
			z: number,
		},
		companionRaceOffsetX: number,
		companionScaleFactor: number,
		defaultIdleAnimId: string,
		defaultRunAnimId: string,
		lightingBrightness: number,
		lightingClockTime: number,
		shockwaveInitialTransparency: number,
		speedLineTransHigh: number,
		speedLineTransMedium: number,
		trainingCornerOriginX: number,
		trainingCornerOriginZ: number,
		trainingLeapVelocityY: number,
		trainingSprintDurationSec: number,
		trainingSprintWalkSpeed: number,
		trainingWarmupRewardCoins: number,
		trainingWarmupRewardCooldownSec: number,
	},
}
]]

local header = string.format(
	"--!strict\n-- AUTO-GENERATED by tools/compile_profile.luau from %s\n-- Do NOT edit manually; edit the JSON profile and re-run `lune run tools/compile_profile`.\n\n",
	profilePath
)

local body = typeDefinitions
	.. "\nlocal ActiveProfile: ActiveProfileType = "
	.. serializeValue(profileData, 0)
	.. "\n\nreturn ActiveProfile\n"
local outputPath = "src/shared/Profiles/ActiveProfile.luau"
local imports = {
	"--!strict",
	"-- Generated by tools/compile_profile from enabled packs.",
	'local IEventModule = require(game:GetService("ReplicatedStorage").Shared.Events.IEventModule)',
	"local factories: { [string]: () -> IEventModule.IEventModule } = {}",
}
for _, ev in profileData.stagesOrEvents do
	if ev.enabledInVerticalSlice then
		table.insert(
			imports,
			string.format(
				'factories["%s"] = require(script.Parent.%s).new :: any',
				ev.id,
				ev.pack.module
			)
		)
	end
end
table.insert(imports, "return factories\n")
fs.writeFile("src/server/Events/EventFactories.luau", table.concat(imports, "\n"))
fs.writeFile(outputPath, header .. body)
print(string.format("[OK] Compiled %s -> %s", profilePath, outputPath))
