--!strict
-- Pluggable IEventModule contract for all athletic events (Ev00 Turbo Sprint .. Ev12+)
-- Matches docs/10_project_blueprints/08_TECHNICAL_DESIGN_DOC.md

-- selene: allow(incorrect_standard_library_use)
local GameTypes = require("../Types/GameTypes")

export type IEventModule = {
	EventId: string,
	Prepare: (
		self: IEventModule,
		matchConfig: GameTypes.MatchConfig,
		laneRoster: { GameTypes.LaneRosterEntry }
	) -> (),
	OnInputPulse: (self: IEventModule, pulse: GameTypes.InputPulse) -> (),
	Step: (self: IEventModule, dt: number, elapsedSec: number) -> boolean,
	GetSnapshot: (self: IEventModule, elapsedSec: number) -> GameTypes.RaceSnapshot,
	WriteSnapshot: (self: IEventModule, elapsedSec: number, outBuf: buffer) -> buffer,
	EvaluateVerdicts: (
		self: IEventModule,
		difficulty: GameTypes.DifficultyTier,
		levelIndex: number
	) -> { GameTypes.LaneVerdict },
	Cleanup: (self: IEventModule) -> (),
}

local IEventModuleMarker = {}

return IEventModuleMarker
