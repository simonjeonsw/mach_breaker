--!strict
-- Pure Declarative UI Visibility State Resolver (Law 1 — Zero Roblox Instance dependencies)
-- Reusable across Universal Roblox Game Factory titles; 100% deterministic & Lune unit-testable.
-- Computes every widget's exact boolean visibility from a single immutable UIContext snapshot,
-- guaranteeing zero t=0 race HUD leaks, zero Lobby/Race corner overlaps, and zero Verdict z-order conflicts.

export type ActiveDrawerId = "NONE" | "SHOP" | "DAILY"

export type UIContext = {
	phase: string, -- "LOBBY" | "COUNTDOWN" | "GO_LAUNCH" | "ACTIVE" | "BRAKE_COAST" | "JUDGING" | "RESET"
	isInHeat: boolean,
	isEliminatedInKnockout: boolean,
	isTournamentActive: boolean,
	hasActiveLanes: boolean,
	modeId: string,
	seriesFinal: boolean?,
	isQueued: boolean,
	activeDrawer: ActiveDrawerId,
	eventId: string,
	gliderPhase: string?, -- "RUNWAY" | "GLIDING" | "LANDED"
}

export type UIVisibilityMap = {
	hideRaceCoreGui: boolean,
	suppressMobileTouchGui: boolean,
	raceCameraActive: boolean,
	spectatorCameraActive: boolean,
	raceTopBar: boolean,
	raceInputPads: boolean,
	raceCenterPad: boolean,
	raceGaugesAndCombo: boolean,
	raceCadenceMeter: boolean,
	raceProgressSecondaryMarker: boolean,
	lobbyChromeDock: boolean, -- Single-owner Bottom-Left Lobby stack (Utility + Wallet + Shop + Daily)
	friendlyJoin: boolean,
	grandPrixJoin: boolean,
	lobbyQueuePartyPanel: boolean, -- Bottom-Right Action Dock
	podBoardingDock: boolean, -- Bottom-Center DOORS Boarding Dock
	podEventSelectorBar: boolean, -- Bottom-Center Event Selector above Boarding Dock
	shopDrawer: boolean, -- DisplayOrder = 30
	dailyDrawer: boolean, -- DisplayOrder = 15 (never conflicts with VerdictCard!)
	verdictModal: boolean, -- DisplayOrder = 25
	verdictReadOnlySpectator: boolean,
	verdictRetry: boolean,
	verdictCupStatus: boolean,
	spectatorCheerPanel: boolean,
	devInspectorRaceOverlap: boolean, -- Auto-collapse & park DevInspector top-right during active races
}

local UIStateResolver = {}
-- selene: allow(incorrect_standard_library_use)
local Policy = require("./ModePolicy")

function UIStateResolver.Resolve(ctx: UIContext): UIVisibilityMap
	local phase = ctx.phase
	local isActiveRacePhase = (
		phase == "COUNTDOWN"
		or phase == "GO_LAUNCH"
		or phase == "ACTIVE"
		or phase == "BRAKE_COAST"
	)
	local isRacingParticipant = ctx.isInHeat and isActiveRacePhase
	local isKnockoutSpectatorBase = (
		ctx.modeId == "KNOCKOUT_TOURNAMENT"
		and not ctx.isInHeat
		and ctx.isEliminatedInKnockout
		and ctx.hasActiveLanes
	)
	local isActiveSpectator = isKnockoutSpectatorBase
		and ctx.isTournamentActive
		and isActiveRacePhase
	local isParticipantJudging = ctx.isInHeat and phase == "JUDGING"
	local isSpectatorJudging = isKnockoutSpectatorBase and phase == "JUDGING"
	local between = Policy.isSeries(ctx.modeId) and ctx.seriesFinal ~= true
	local isVerdictState = isParticipantJudging or isSpectatorJudging
	local isLobbyBrowsing = (
		not (ctx.isInHeat and between and phase == "RESET")
		and not isRacingParticipant
		and not isActiveSpectator
		and not isVerdictState
	)

	local isGliderAirborne = (
		ctx.eventId == "ev01_aero_glider"
		and (ctx.gliderPhase == "GLIDING" or ctx.gliderPhase == "LANDED")
	)
	local hurdle = ctx.eventId == "ev08_hyper_hurdle"
	local timing = hurdle or ctx.eventId == "ev07_reflex_sniper"
	local isInputPhase = isRacingParticipant
		and (phase == "COUNTDOWN" or phase == "GO_LAUNCH" or phase == "ACTIVE")

	local canBrowse = isLobbyBrowsing
	local raceOrSpectating = isRacingParticipant or isActiveSpectator

	return {
		hideRaceCoreGui = raceOrSpectating,
		suppressMobileTouchGui = isRacingParticipant,
		raceCameraActive = raceOrSpectating,
		spectatorCameraActive = isActiveSpectator,
		raceTopBar = raceOrSpectating,
		raceInputPads = isInputPhase and not hurdle and not isGliderAirborne,
		raceCenterPad = isInputPhase
			and (
				(ctx.eventId == "ev01_aero_glider" and not isGliderAirborne)
				or hurdle
				or ctx.eventId == "ev02_tower_breaker"
			),
		raceGaugesAndCombo = isInputPhase,
		raceCadenceMeter = isInputPhase and not timing and not isGliderAirborne,
		raceProgressSecondaryMarker = raceOrSpectating and not timing and not isGliderAirborne,
		lobbyChromeDock = canBrowse,
		friendlyJoin = isLobbyBrowsing and not ctx.isQueued,
		grandPrixJoin = isLobbyBrowsing and not ctx.isQueued and Policy.gpEnabled,
		lobbyQueuePartyPanel = isLobbyBrowsing,
		podBoardingDock = isLobbyBrowsing and ctx.isQueued,
		podEventSelectorBar = isLobbyBrowsing and ctx.isQueued,
		shopDrawer = canBrowse and ctx.activeDrawer == "SHOP",
		dailyDrawer = canBrowse and ctx.activeDrawer == "DAILY",
		verdictModal = isVerdictState,
		verdictReadOnlySpectator = isSpectatorJudging,
		verdictRetry = isParticipantJudging and Policy.retryAction(ctx.modeId, not between) ~= nil,
		verdictCupStatus = isVerdictState
			and (between or ctx.modeId == "KNOCKOUT_TOURNAMENT" or ctx.modeId == "GRAND_PRIX"),
		spectatorCheerPanel = isActiveSpectator,
		devInspectorRaceOverlap = raceOrSpectating,
	}
end

function UIStateResolver.Review(v: UIVisibilityMap, hasResult: boolean, requested: boolean)
	local available = hasResult and v.grandPrixJoin and not v.shopDrawer and not v.dailyDrawer
	return { button = available, card = available and requested }
end

return UIStateResolver
