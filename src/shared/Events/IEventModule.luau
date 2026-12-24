--!strict
-- Pluggable IEventModule contract for all athletic events (Ev00 Turbo Sprint .. Ev12+)
-- Matches docs/10_project_blueprints/08_TECHNICAL_DESIGN_DOC.md

-- selene: allow(incorrect_standard_library_use)
local GameTypes = require("../Types/GameTypes")

export type IEventModule = {
	EventId: string,
	DisplayName: string,
	ScoreUnit: string,
	ScoreDirection: GameTypes.ScoreDirection,
	DurationSec: number,
	SetTelemetryCallbacks: (
		self: any,
		onHumanOverdrive: ((userId: number) -> ())?,
		onHumanFinish: ((userId: number, scoreValue: number) -> ())?
	) -> (),
	Prepare: (
		self: any,
		matchConfig: GameTypes.MatchConfig,
		laneRoster: { GameTypes.LaneRosterEntry }
	) -> (),
	OnInputPulse: (self: any, pulse: GameTypes.InputPulse) -> (),
	Step: (self: any, dt: number, elapsedSec: number) -> boolean,
	LockUnfinishedOnTimeout: (self: any) -> (),
	GetHumanProgressMap: (self: any) -> { [number]: number },
	GetSnapshot: (self: any, elapsedSec: number) -> GameTypes.RaceSnapshot,
	WriteSnapshot: (self: any, elapsedSec: number, outBuf: buffer) -> buffer,
	EvaluateVerdicts: (
		self: any,
		difficulty: GameTypes.DifficultyTier,
		levelIndex: number,
		worldRecordOverride: number?
	) -> { GameTypes.LaneVerdict },
	Cleanup: (self: any) -> (),
}

local IEventModuleMarker = {}

return IEventModuleMarker
