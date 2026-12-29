--!strict
-- Pure Daily Retention Engine: UTC 7-Day Login Streak, Daily 3-Quest Tracker & Personal Best Evaluator
-- Zero Roblox Instance dependencies; 100% testable headlessly in Lune.

-- selene: allow(incorrect_standard_library_use)
local ActiveProfile = require("../Profiles/ActiveProfile")
-- selene: allow(incorrect_standard_library_use)
local ProfileMigration = require("./ProfileMigration")

export type StreakClaimResult = {
	claimed: boolean,
	newStreakDay: number,
	coinsAwarded: number,
	reason: string,
}

export type QuestClaimResult = {
	success: boolean,
	coinsAwarded: number,
	reason: string,
}

export type PersonalBestOutcome = {
	isPersonalBest: boolean,
	previousBestSec: number?,
	newBestSec: number,
	bonusCoins: number,
}

local DailyRetention = {}

function DailyRetention.UtcDayFromUnix(unixTimestampSec: number): number
	return math.floor(math.max(0, unixTimestampSec) / 86400)
end

-- Idempotently ensures today's quest slots exist and resets progress when UTC day rolls over.
function DailyRetention.EnsureDailyQuestsForDay(
	profile: ProfileMigration.ProfileData,
	currentUtcDay: number,
	questSpecs: { ActiveProfile.DailyQuestSpec }?
)
	local specs = questSpecs or ActiveProfile.dailyRetentionConfig.dailyQuests
	if profile.dailyQuestUtcDay ~= currentUtcDay then
		profile.dailyQuestUtcDay = currentUtcDay
		profile.dailyQuests = {}
	end
	for _, spec in ipairs(specs) do
		if profile.dailyQuests[spec.id] == nil then
			profile.dailyQuests[spec.id] = { progress = 0, claimed = false }
		end
	end
end

-- Evaluates 7-day UTC login streak (increments on consecutive UTC day, resets after missed day, idempotent same day).
function DailyRetention.EvaluateLoginStreak(
	profile: ProfileMigration.ProfileData,
	currentUtcDay: number,
	streakRewards: { number }?,
	grant: ((number) -> number)?
): StreakClaimResult
	local rewards = streakRewards or ActiveProfile.dailyRetentionConfig.streakRewardsCoins
	assert(#rewards > 0, "streakRewardsCoins must be non-empty")

	if profile.lastLoginUtcDay == currentUtcDay then
		return {
			claimed = false,
			newStreakDay = math.max(1, profile.dailyStreak),
			coinsAwarded = 0,
			reason = "ALREADY_CLAIMED_TODAY",
		}
	end

	local nextStreak: number
	if profile.lastLoginUtcDay > 0 and currentUtcDay == profile.lastLoginUtcDay + 1 then
		nextStreak = (profile.dailyStreak % #rewards) + 1
	else
		nextStreak = 1
	end

	local rewardCoins = rewards[nextStreak] or rewards[1]
	if grant and rewardCoins > 0 and grant(rewardCoins) ~= rewardCoins then
		return {
			claimed = false,
			newStreakDay = profile.dailyStreak,
			coinsAwarded = 0,
			reason = "GRANT_REJECTED",
		}
	end
	profile.lastLoginUtcDay = currentUtcDay
	profile.dailyStreak = nextStreak

	DailyRetention.EnsureDailyQuestsForDay(profile, currentUtcDay)

	return {
		claimed = true,
		newStreakDay = nextStreak,
		coinsAwarded = rewardCoins,
		reason = "OK",
	}
end

function DailyRetention.IncrementQuestProgress(
	profile: ProfileMigration.ProfileData,
	questId: string,
	delta: number,
	currentUtcDay: number,
	questSpecs: { ActiveProfile.DailyQuestSpec }?
): number
	if delta <= 0 then
		return 0
	end
	local specs = questSpecs or ActiveProfile.dailyRetentionConfig.dailyQuests
	DailyRetention.EnsureDailyQuestsForDay(profile, currentUtcDay, specs)

	local targetSpec: ActiveProfile.DailyQuestSpec? = nil
	for _, s in ipairs(specs) do
		if s.id == questId then
			targetSpec = s
			break
		end
	end
	if not targetSpec then
		return 0
	end

	local state = profile.dailyQuests[questId]
	if not state then
		state = { progress = 0, claimed = false }
		profile.dailyQuests[questId] = state
	end
	state.progress = math.min(targetSpec.target, state.progress + math.floor(delta))
	return state.progress
end

function DailyRetention.TryClaimQuest(
	profile: ProfileMigration.ProfileData,
	questId: string,
	questSpecs: { ActiveProfile.DailyQuestSpec }?,
	grant: ((number) -> number)?
): QuestClaimResult
	local specs = questSpecs or ActiveProfile.dailyRetentionConfig.dailyQuests
	local targetSpec: ActiveProfile.DailyQuestSpec? = nil
	for _, s in ipairs(specs) do
		if s.id == questId then
			targetSpec = s
			break
		end
	end
	if not targetSpec then
		return { success = false, coinsAwarded = 0, reason = "UNKNOWN_QUEST_ID" }
	end

	local state = profile.dailyQuests[questId]
	if not state then
		return { success = false, coinsAwarded = 0, reason = "QUEST_NOT_INITIALIZED" }
	end
	if state.claimed then
		return { success = false, coinsAwarded = 0, reason = "ALREADY_CLAIMED" }
	end
	if state.progress < targetSpec.target then
		return { success = false, coinsAwarded = 0, reason = "INCOMPLETE_QUEST" }
	end

	local reward = targetSpec.rewardCoins
	if grant and reward > 0 and grant(reward) ~= reward then
		return { success = false, coinsAwarded = 0, reason = "GRANT_REJECTED" }
	end
	state.claimed = true
	return {
		success = true,
		coinsAwarded = targetSpec.rewardCoins,
		reason = "OK",
	}
end

-- Evaluates Personal Best improvement with AFK/DQ guard:
-- ONLY QUALIFIED or NEW_WORLD_RECORD runs may trigger personal_best_bonus (+75) or overwrite PB!
function DailyRetention.EvaluatePersonalBest(
	profile: ProfileMigration.ProfileData,
	eventId: string,
	scoreValue: number,
	bonusCoinsOverride: number?,
	verdict: string?,
	scoreDirection: string?
): PersonalBestOutcome
	local prevBest = profile.personalBests[eventId]
	local verdictCode = verdict or "QUALIFIED"
	if verdictCode ~= "QUALIFIED" and verdictCode ~= "NEW_WORLD_RECORD" then
		return {
			isPersonalBest = false,
			previousBestSec = prevBest,
			newBestSec = prevBest or scoreValue,
			bonusCoins = 0,
		}
	end

	local bonusCoins = bonusCoinsOverride
		or ActiveProfile.economy.matchRewards.personalBestBonusCoins
	local isHigherBetter = (scoreDirection == "higher_is_better")
	local isImproved: boolean
	if prevBest == nil then
		isImproved = true
	elseif isHigherBetter then
		isImproved = scoreValue > prevBest + 1e-4
	else
		isImproved = scoreValue < prevBest - 1e-4
	end

	if isImproved then
		profile.personalBests[eventId] = scoreValue
		return {
			isPersonalBest = true,
			previousBestSec = prevBest,
			newBestSec = scoreValue,
			bonusCoins = bonusCoins,
		}
	end

	return {
		isPersonalBest = false,
		previousBestSec = prevBest,
		newBestSec = prevBest :: number,
		bonusCoins = 0,
	}
end

return DailyRetention
