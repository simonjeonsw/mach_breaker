--!strict
-- Pure shared game domain types for Hyper Stride: Apex Games (zero Roblox Instance deps)

export type GameModeId =
	"FRIENDLY_SERIES"
	| "CASUAL_HEAT"
	| "RANKED_TIMETRIAL"
	| "KNOCKOUT_TOURNAMENT"
	| "GRAND_PRIX"

export type MatchPhase =
	"LOBBY"
	| "COUNTDOWN"
	| "GO_LAUNCH"
	| "ACTIVE"
	| "BRAKE_COAST"
	| "JUDGING"
	| "RESULT"
	| "RESET"

export type DifficultyTier = "EASY" | "MEDIUM" | "HARD" | "VERY_HARD"

export type VerdictCode = "NEW_WORLD_RECORD" | "QUALIFIED" | "DISQUALIFIED"

export type ScoreDirection = "lower_is_better" | "higher_is_better"

export type ActionMask = number -- 0x40 = LEFT, 0x10 = RIGHT, 0x50 = BOTH, 0x20 = CENTER

export type InputPulse = {
	laneIndex: number,
	actionMask: ActionMask,
	serverTime: number,
	effectiveMult: number,
	rhythmDragRelief: number,
}

export type LaneRosterEntry = {
	laneIndex: number,
	userId: number?, -- nil when AI Bot Backfill occupies the lane
	displayName: string,
	archetypeId: string,
	isBot: boolean,
	botSkillTier: string?, -- "rookie" | "pro" | "champion"
	avatarDisplayMode: ("NATIVE_AVATAR" | "CHARACTER_SKIN")?,
	equippedCompanionId: string?,
}

export type LaneSnapshot = {
	laneIndex: number,
	posNorm: number, -- [0, 1]
	speedNorm: number, -- [0, 1]
	isOverdrive: boolean,
	isFinished: boolean,
}

export type RaceSnapshot = {
	serverTickMs: number,
	maglevPosNorm: number,
	overdriveBitmask: number,
	finishedBitmask: number,
	reservedFlags: number,
	lanes: { LaneSnapshot },
}

export type LaneVerdict = {
	incompleteReason: ("NO_START" | "TIMEOUT")?,
	laneIndex: number,
	userId: number?,
	scoreValue: number,
	qualifyingThreshold: number?,
	worldRecord: number,
	verdict: VerdictCode,
	nearMissDelta: number?,
	rankedValid: boolean,
	ghostBuffer: buffer?,
}

export type MatchConfig = {
	eventId: string,
	modeId: GameModeId,
	difficulty: DifficultyTier,
	levelIndex: number, -- 1..8
}

local GameTypes = {
	ACTION_NONE = 0x00,
	ACTION_RIGHT = 0x10,
	ACTION_CENTER = 0x20,
	ACTION_LEFT = 0x40,
	ACTION_BOTH = 0x50,
	MAX_LANES = 8,
}

return GameTypes
