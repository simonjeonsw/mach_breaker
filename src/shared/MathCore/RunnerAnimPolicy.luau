--!strict
-- Pure Event-Aware Runner Animation State Policy (Zero Roblox Instance dependencies)
-- Reusable across any Roblox Game Factory title; 100% unit-testable in Lune.
-- Prevents Idle-while-sliding during floor-speed sprinting and prevents in-place sprinting
-- during stationary power-charge events (e.g. Tower Breaker) or airborne gliding.

export type AnimMode = "IDLE" | "RUN"

export type AnimDecision = {
	mode: AnimMode,
	playbackSpeed: number,
}

local DEFAULT_MIN_SPEED_FLOOR = 0.25

local RunnerAnimPolicy = {}

function RunnerAnimPolicy.Evaluate(
	phase: string,
	eventId: string,
	speedNorm: number,
	gliderPhase: string?,
	minSpeedFloorNorm: number?
): AnimDecision
	if phase ~= "ACTIVE" and phase ~= "GO_LAUNCH" then
		return { mode = "IDLE", playbackSpeed = 1.0 }
	end

	-- Stationary cumulative-mash power events never play a forward running cycle
	if
		eventId == "ev02_tower_breaker"
		or eventId == "ev07_reflex_sniper"
		or (eventId == "ev08_hyper_hurdle" and speedNorm <= 0)
	then
		return { mode = "IDLE", playbackSpeed = 1.0 }
	end

	-- Aero Glider switches from runway sprinting to airborne glide pose after liftoff
	if eventId == "ev01_aero_glider" and (gliderPhase == "GLIDING" or gliderPhase == "LANDED") then
		return { mode = "IDLE", playbackSpeed = 1.0 }
	end

	if eventId == "slice_01_turbo_sprint" and not (speedNorm > 0.001) then
		return { mode = "IDLE", playbackSpeed = 1.0 }
	end
	-- The glider runway advances even before the first tap.
	local floorVal = if type(minSpeedFloorNorm) == "number"
		then math.max(0.05, minSpeedFloorNorm)
		else DEFAULT_MIN_SPEED_FLOOR
	local safeSpeed = if speedNorm == speedNorm then math.max(speedNorm, floorVal) else floorVal
	local playback = math.clamp(0.7 + safeSpeed * 2.1, 0.7, 3.0)

	return {
		mode = "RUN",
		playbackSpeed = playback,
	}
end

return RunnerAnimPolicy
