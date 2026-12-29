--!strict
local ArchetypePassives =
	require(game:GetService("ReplicatedStorage").Shared.MathCore.ArchetypePassives)
-- Authoritative Event 01 Implementation: Aero Glider Launch (Parabolic Curve + Sweet-Spot Liftoff)
-- Implements IEventModule; spawns stud-snapped Greybox runway, cliff takeoff zone, canyon distance markers & glider wings.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local NetworkSchema = require(ReplicatedStorage.Shared.Types.NetworkSchema)
local EntityVisualAdapter = require(ReplicatedStorage.Shared.Visuals.EntityVisualAdapter)
local AeroGliderKinematics = require(ReplicatedStorage.Shared.MathCore.AeroGliderKinematics)
local BotController = require(ReplicatedStorage.Shared.MathCore.BotController)
local VerdictEngine = require(ReplicatedStorage.Shared.MathCore.VerdictEngine)
local theme = require(script.Parent.Parent.Visuals.WorldTheme)
local PlayerAvatarRigFactory = require(script.Parent.Parent.Visuals.PlayerAvatarRigFactory)

export type GliderLaneState = {
	roster: GameTypes.LaneRosterEntry,
	glider: AeroGliderKinematics.AeroGliderState,
	gliderCfg: AeroGliderKinematics.AeroGliderConfig,
	bot: BotController.BotState?,
	botConfig: BotController.BotConfig?,
	botLaunchTargetSec: number,
	rankedValid: boolean,
	rigPart: Instance?,
	wingPart: BasePart?,
}

local LANE_SPACING_STUDS = ActiveProfile.arenaLayout.sprintLaneSpacingStuds

local AeroGliderServer = {}
AeroGliderServer.__index = AeroGliderServer

export type AeroGliderServerInstance = typeof(setmetatable(
	{} :: {
		EventId: string,
		DisplayName: string,
		ScoreUnit: string,
		ScoreDirection: GameTypes.ScoreDirection,
		DurationSec: number,
		_janitor: any,
		_arenaFolder: Folder?,
		_activeModeId: GameTypes.GameModeId,
		_lanes: { GliderLaneState },
		_baseCfg: AeroGliderKinematics.AeroGliderConfig,
		_verdictRule: VerdictEngine.EventVerdictRule,
		_eventDurationSec: number,
		_worldRecord: number,
		_runwayLengthStuds: number,
		_canyonLengthStuds: number,
		_timeoutLocked: boolean,
		_onHumanOverdrive: ((userId: number) -> ())?,
		_onHumanFinish: ((userId: number, scoreValue: number) -> ())?,
	},
	AeroGliderServer
))

local function findEv01Spec()
	for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
		if ev.id == "ev01_aero_glider" then
			return ev
		end
	end
	error("[AeroGliderServer] Missing ev01_aero_glider in ActiveProfile")
end

local function laneX(laneIndex: number): number
	return (laneIndex - 4.5) * LANE_SPACING_STUDS
end

local function findArchetypeHex(archetypeId: string): string
	for _, spec in ipairs(ActiveProfile.archetypes) do
		if spec.id == archetypeId then
			return spec.accentHex
		end
	end
	return "#00D4FF"
end

function AeroGliderServer.new(): AeroGliderServerInstance
	local ev01 = findEv01Spec()
	local p = ev01.parameters

	local baseCfg: AeroGliderKinematics.AeroGliderConfig = {
		runwayDurationSec = p.runwayDurationSec :: number,
		canyonMaxMeters = p.canyonMaxMeters :: number,
		quadDragRatePerSec = p.quadDragRatePerSec :: number,
		linearDragPerSec = p.linearDragPerSec :: number,
		impulseAlternating = p.impulseAlternating :: number,
		impulseSimultaneous = p.impulseSimultaneous :: number,
		impulseSingle = p.impulseSingle :: number,
		minAlternatingSeparationMs = ActiveProfile.controlsAndFeel.minAlternatingSeparationMs,
		parabolicCurveK = p.parabolicCurveK :: number,
		angleMinDeg = p.angleMinDeg :: number,
		angleMaxDeg = p.angleMaxDeg :: number,
		optimalAngleDeg = p.optimalAngleDeg :: number,
		optimalToleranceDeg = p.optimalToleranceDeg :: number,
		playerHitboxGenerosityPct = ActiveProfile.controlsAndFeel.playerHitboxGenerosityPct,
		angleSweepFreqHz = p.angleSweepFreqHz :: number,
		baseGlideMeters = p.baseGlideMeters :: number,
		glideSpanMeters = p.glideSpanMeters :: number,
		referenceCurvePeak = p.referenceCurvePeak :: number,
		glideDurationSec = p.glideDurationSec :: number,
		casualLiftMult = 1.0,
		minRunwayLaunchFrac = (p.minRunwayLaunchFrac :: number?) or 0.35,
	}

	local verdictRule: VerdictEngine.EventVerdictRule = {
		scoreDirection = ev01.scoreDirection :: GameTypes.ScoreDirection,
		defaultWorldRecord = ev01.defaultWorldRecord,
		qualifyingByDifficulty = ev01.qualifyingByDifficulty,
		qualifyingMediumByLevel = ev01.qualifyingMediumByLevel,
	}

	return setmetatable({
		EventId = ev01.id,
		DisplayName = ev01.displayName,
		ScoreUnit = ev01.scoreUnit,
		ScoreDirection = ev01.scoreDirection :: GameTypes.ScoreDirection,
		DurationSec = ev01.durationSec,
		_janitor = Janitor.new(),
		_arenaFolder = nil :: Folder?,
		_activeModeId = "CASUAL_HEAT" :: GameTypes.GameModeId,
		_lanes = {} :: { GliderLaneState },
		_baseCfg = baseCfg,
		_verdictRule = verdictRule,
		_eventDurationSec = ev01.durationSec,
		_worldRecord = ev01.defaultWorldRecord,
		_runwayLengthStuds = p.runwayLengthStuds :: number,
		_canyonLengthStuds = p.canyonLengthStuds :: number,
		_timeoutLocked = false,
		_onHumanOverdrive = nil :: ((userId: number) -> ())?,
		_onHumanFinish = nil :: ((userId: number, scoreValue: number) -> ())?,
	}, AeroGliderServer)
end

function AeroGliderServer.SetTelemetryCallbacks(
	self: AeroGliderServerInstance,
	onHumanOverdrive: ((userId: number) -> ())?,
	onHumanFinish: ((userId: number, scoreValue: number) -> ())?
)
	self._onHumanOverdrive = onHumanOverdrive
	self._onHumanFinish = onHumanFinish
end

function AeroGliderServer.LockUnfinishedOnTimeout(self: AeroGliderServerInstance)
	self._timeoutLocked = true
	for _, lane in pairs(self._lanes) do
		AeroGliderKinematics.LockOnTimeout(lane.glider)
	end
end

function AeroGliderServer._spawnGreyboxArena(self: AeroGliderServerInstance)
	local arena = Instance.new("Folder")
	arena.Name = "ActiveArena"
	arena.Parent = workspace
	self._janitor:Add(arena, "Destroy")
	self._arenaFolder = arena

	-- Elevated launch runway deck (0 .. runwayLengthStuds)
	local runway = Instance.new("Part")
	runway.Name = "AeroRunwayDeck"
	runway.Anchored = true
	runway.CanCollide = true
	runway.Material = Enum.Material.SmoothPlastic
	runway.Color = theme.Deck
	runway.Size = Vector3.new(64, 4, self._runwayLengthStuds)
	runway.CFrame = CFrame.new(0, 26, self._runwayLengthStuds * 0.5)
	runway.Parent = arena

	-- Glowing cliff takeoff strip
	local takeoff = Instance.new("Part")
	takeoff.Name = "CliffTakeoffStrip"
	takeoff.Anchored = true
	takeoff.CanCollide = false
	takeoff.Material = Enum.Material.Neon
	takeoff.Color = theme.Track
	takeoff.Size = Vector3.new(60, 0.5, 4)
	takeoff.CFrame = CFrame.new(0, 28.3, self._runwayLengthStuds)
	takeoff.Parent = arena

	-- Canyon floor & distance marker bands (100m .. 650m)
	local canyon = Instance.new("Part")
	canyon.Name = "CanyonLandingFloor"
	canyon.Anchored = true
	canyon.CanCollide = true
	canyon.Material = Enum.Material.SmoothPlastic
	canyon.Color = Color3.fromRGB(28, 36, 52)
	canyon.Size = Vector3.new(96, 2, self._canyonLengthStuds + 64)
	canyon.CFrame =
		CFrame.new(0, -1, self._runwayLengthStuds + (self._canyonLengthStuds + 64) * 0.5)
	canyon.Parent = arena

	for distM = 100, 650, 50 do
		local zPos = self._runwayLengthStuds
			+ (distM / self._baseCfg.canyonMaxMeters) * self._canyonLengthStuds
		local strip = Instance.new("Part")
		strip.Name = string.format("CanyonMarker_%dm", distM)
		strip.Anchored = true
		strip.CanCollide = false
		strip.Material = Enum.Material.Neon
		strip.Color = if distM >= 600
			then Color3.fromRGB(255, 208, 0)
			elseif distM >= 450 then Color3.fromRGB(0, 230, 118)
			else Color3.fromRGB(0, 102, 255)
		strip.Size = Vector3.new(68, 0.3, 1.4)
		strip.CFrame = CFrame.new(0, 0.2, zPos)
		strip.Parent = arena
	end
end

function AeroGliderServer.Prepare(
	self: AeroGliderServerInstance,
	matchConfig: GameTypes.MatchConfig,
	laneRoster: { GameTypes.LaneRosterEntry }
)
	self:Cleanup()
	self._activeModeId = matchConfig.modeId
	self._timeoutLocked = false
	self._lanes = {}

	local normalize = not ArchetypePassives.AllowsPassives(matchConfig.modeId)
	self:_spawnGreyboxArena()
	local arena = self._arenaFolder :: Folder

	local ev01LiftBonus = (findEv01Spec().parameters.aeroCasualLiftBonusPct :: number?) or 8
	for _, entry in ipairs(laneRoster) do
		-- Fix #10 (TASK-040): Applies Aero +8% lift AND Ironclad +10% timing generosity in Casual; 1.00x in Ranked
		local laneCfg = AeroGliderKinematics.ApplyArchetypeModifiers(
			self._baseCfg,
			entry.archetypeId,
			normalize,
			ev01LiftBonus
		)

		local botState: BotController.BotState? = nil
		local botCfg: BotController.BotConfig? = nil
		local botLaunchSec = laneCfg.runwayDurationSec * 0.88
		if entry.isBot then
			local tierName = entry.botSkillTier or "pro"
			local tier = ActiveProfile.aiBotController.botSkillTiers[tierName]
				or ActiveProfile.aiBotController.botSkillTiers.pro
			botState = BotController.NewState(0.2, 0x223344 + entry.laneIndex * 7919)
			botCfg = {
				rubberBandProportionalGainKp = ActiveProfile.aiBotController.rubberBandProportionalGainKp,
				velocitySmoothingTauSec = ActiveProfile.aiBotController.velocitySmoothingTauSec,
				minSpeedFloorNorm = ActiveProfile.aiBotController.minSpeedFloorNorm,
				skillTier = tier,
				enableRubberBand = false,
			}
			botLaunchSec = laneCfg.runwayDurationSec * (0.76 + (entry.laneIndex % 3) * 0.06)
		end

		local lx = laneX(entry.laneIndex)
		local accentHex = findArchetypeHex(entry.archetypeId)
		local modelKey = if entry.archetypeId == "archetype_agile_sprinter"
			then "char_zephyr_r15"
			elseif entry.archetypeId == "archetype_heavy_titan" then "char_colossus_r15"
			else "char_vanguard_r15"
		local humanPlayer: Player? = if not entry.isBot and entry.userId
			then Players:GetPlayerByUserId(entry.userId)
			else nil

		local rig = PlayerAvatarRigFactory.CreateRunnerModel(
			humanPlayer,
			accentHex,
			entry.displayName,
			entry.isBot,
			modelKey,
			entry.avatarDisplayMode,
			entry.equippedCompanionId
		)
		rig.Name = string.format("LaneRunner_%d", entry.laneIndex)
		rig:SetAttribute("LaneIndex", entry.laneIndex)
		rig:SetAttribute("IsBot", entry.isBot)
		rig:SetAttribute("DisplayName", entry.displayName)
		rig:SetAttribute("ArchetypeId", entry.archetypeId)
		rig:SetAttribute("ArchetypeAccentHex", accentHex)
		rig:SetAttribute("LaunchAngleDeg", laneCfg.optimalAngleDeg)
		rig:SetAttribute("GliderPhase", "RUNWAY")
		rig.Parent = arena
		EntityVisualAdapter.SetWorldPose(rig, Vector3.new(lx, 28.0, 0), math.pi)

		local wing = Instance.new("Part")
		wing.Name = string.format("GliderWing_%d", entry.laneIndex)
		wing.Anchored = true
		wing.CanCollide = false
		wing.Material = Enum.Material.SmoothPlastic
		wing.Color = if entry.isBot
			then Color3.fromRGB(120, 145, 180)
			else Color3.fromRGB(240, 196, 24)
		wing.Size = Vector3.new(5.6, 0.3, 3.2)
		wing.CFrame = CFrame.new(lx, 34.8, 0)
		wing.Parent = arena

		self._lanes[entry.laneIndex] = {
			roster = entry,
			glider = AeroGliderKinematics.NewState(),
			gliderCfg = laneCfg,
			bot = botState,
			botConfig = botCfg,
			botLaunchTargetSec = botLaunchSec,
			rankedValid = true,
			rigPart = rig,
			wingPart = wing,
		}
	end
end

function AeroGliderServer.OnInputPulse(self: AeroGliderServerInstance, pulse: GameTypes.InputPulse)
	local lane = self._lanes[pulse.laneIndex]
	if self._timeoutLocked or not lane or lane.roster.isBot or lane.glider.finished then
		return
	end
	if pulse.effectiveMult < 0.99 then
		lane.rankedValid = false
	end
	local outcome = AeroGliderKinematics.ApplyInputPulse(
		lane.glider,
		pulse.actionMask,
		lane.gliderCfg,
		pulse.effectiveMult
	)
	if outcome.launched then
		if lane.rigPart then
			lane.rigPart:SetAttribute(
				"LaunchAngleDeg",
				lane.glider.lockedAngleDeg or lane.glider.currentAngleDeg
			)
			lane.rigPart:SetAttribute("GliderPhase", lane.glider.phase)
		end
		print(
			string.format(
				"[AeroGlider] Lane %d (%s) LIFTOFF angle=%.1fdeg -> target=%.1fm",
				lane.roster.laneIndex,
				lane.roster.displayName,
				lane.glider.lockedAngleDeg or 0,
				lane.glider.targetDistanceMeters
			)
		)
	end
end

function AeroGliderServer.Step(
	self: AeroGliderServerInstance,
	dt: number,
	elapsedSec: number
): boolean
	if self._timeoutLocked then
		return true
	end
	if elapsedSec >= self._eventDurationSec then
		self:LockUnfinishedOnTimeout()
		return true
	end

	local botSteps = BotController.CountSteps(elapsedSec, dt)
	local allFinished = true
	for _, lane in pairs(self._lanes) do
		if lane.glider.finished then
			continue
		end
		local overdrive, touchedDown = false, false
		if lane.roster.isBot and lane.bot and lane.botConfig then
			for _ = 1, botSteps do
				if lane.glider.finished then
					break
				end
				if lane.glider.phase == "RUNWAY" then
					local botPulse = BotController.StepSkillPulse(
						lane.bot,
						BotController.STEP_SEC,
						lane.botConfig
					)
					if botPulse ~= GameTypes.ACTION_NONE then
						AeroGliderKinematics.ApplyInputPulse(
							lane.glider,
							botPulse,
							lane.gliderCfg,
							1.0
						)
					end
					if lane.glider.runwayElapsedSec >= lane.botLaunchTargetSec then
						-- Bots aim near optimal angle with skill-based variance
						local variance = if lane.roster.botSkillTier == "champion"
							then 2.0
							elseif lane.roster.botSkillTier == "pro" then 6.0
							else 14.0
						local botAngle = lane.gliderCfg.optimalAngleDeg
							+ ((lane.roster.laneIndex % 2 == 0) and variance or -variance)
						AeroGliderKinematics.TriggerLaunch(lane.glider, lane.gliderCfg, botAngle)
					end
				end
				local ev = AeroGliderKinematics.Step(
					lane.glider,
					BotController.STEP_SEC,
					lane.gliderCfg,
					0
				)
				overdrive = overdrive or ev.triggeredOverdrive
				touchedDown = touchedDown or ev.touchedDown
			end
		else
			local ev = AeroGliderKinematics.Step(lane.glider, dt, lane.gliderCfg, 0)
			overdrive, touchedDown = ev.triggeredOverdrive, ev.touchedDown
		end
		if not lane.roster.isBot or lane.roster.laneIndex == 1 then
			if overdrive then
				print(
					string.format(
						"[AeroGlider] Lane %d (%s) OVERDRIVE_RUNWAY @ %.2fs",
						lane.roster.laneIndex,
						lane.roster.displayName,
						elapsedSec
					)
				)
				if not lane.roster.isBot and lane.roster.userId and self._onHumanOverdrive then
					self._onHumanOverdrive(lane.roster.userId)
				end
			end
			if touchedDown then
				local distM = math.floor(lane.glider.targetDistanceMeters * 10 + 0.5) / 10
				print(
					string.format(
						"[AeroGlider] Lane %d (%s) TOUCHDOWN @ %.1fm",
						lane.roster.laneIndex,
						lane.roster.displayName,
						distM
					)
				)
				if
					AeroGliderKinematics.HasParticipated(lane.glider)
					and not lane.roster.isBot
					and lane.roster.userId
					and self._onHumanFinish
				then
					self._onHumanFinish(lane.roster.userId, distM)
				end
			end
		end

		-- Update Native R15 / NPC runner & glider wing world positions via EntityVisualAdapter
		if lane.rigPart then
			local lx = laneX(lane.roster.laneIndex)
			local zPos: number
			local groundY: number
			if lane.glider.phase == "RUNWAY" then
				zPos = lane.glider.runwayProgressNorm * self._runwayLengthStuds
				groundY = 28.0
			else
				zPos = self._runwayLengthStuds
					+ (lane.glider.currentDistanceMeters / self._baseCfg.canyonMaxMeters)
						* self._canyonLengthStuds
				groundY = lane.glider.altitudeNorm * 46.0
					+ (1 - lane.glider.glideElapsedSec / self._baseCfg.glideDurationSec) * 26.0
				groundY = math.max(0.0, groundY)
			end
			EntityVisualAdapter.SetWorldPose(lane.rigPart, Vector3.new(lx, groundY, zPos), math.pi)
			lane.rigPart:SetAttribute(
				"LaunchAngleDeg",
				lane.glider.lockedAngleDeg or lane.glider.currentAngleDeg
			)
			lane.rigPart:SetAttribute("GliderPhase", lane.glider.phase)
			if lane.wingPart then
				lane.wingPart.CFrame = CFrame.new(lx, groundY + 6.8, zPos)
			end
		end

		if not lane.glider.finished then
			allFinished = false
		end
	end

	return allFinished
end

function AeroGliderServer.GetHumanProgressMap(self: AeroGliderServerInstance): { [number]: number }
	local out: { [number]: number } = {}
	for _, lane in pairs(self._lanes) do
		if not lane.roster.isBot and lane.roster.userId then
			out[lane.roster.userId] = math.clamp(lane.glider.progressNorm, 0, 1)
		end
	end
	return out
end

function AeroGliderServer.GetSnapshot(
	self: AeroGliderServerInstance,
	elapsedSec: number
): GameTypes.RaceSnapshot
	local lanesOut: { GameTypes.LaneSnapshot } = table.create(GameTypes.MAX_LANES)
	-- Fix #7: Global runway oscillating sweep norm in maglevPosNorm (never overwritten by another human);
	-- per-lane personal locked/live LaunchAngleDeg replicates via LaneRunner_<lane> attribute.
	local angleSpan = math.max(1, self._baseCfg.angleMaxDeg - self._baseCfg.angleMinDeg)
	local midDeg = (self._baseCfg.angleMinDeg + self._baseCfg.angleMaxDeg) * 0.5
	local ampDeg = angleSpan * 0.5
	local globalAngleDeg = midDeg
		+ ampDeg * math.sin(elapsedSec * math.pi * 2 * self._baseCfg.angleSweepFreqHz)
	local angleNorm = math.clamp((globalAngleDeg - self._baseCfg.angleMinDeg) / angleSpan, 0, 1)

	for i = 1, GameTypes.MAX_LANES do
		local lane = self._lanes[i]
		if lane then
			lanesOut[i] = {
				laneIndex = i,
				posNorm = math.clamp(lane.glider.progressNorm, 0, 1),
				speedNorm = math.clamp(lane.glider.renda.speedNorm, 0, 1),
				isOverdrive = lane.glider.phase == "GLIDING",
				isFinished = lane.glider.finished
					and (lane.roster.isBot or AeroGliderKinematics.HasParticipated(lane.glider)),
			}
		else
			lanesOut[i] = {
				laneIndex = i,
				posNorm = 0,
				speedNorm = 0,
				isOverdrive = false,
				isFinished = false,
			}
		end
	end

	return {
		serverTickMs = math.floor(elapsedSec * 1000),
		maglevPosNorm = angleNorm, -- Reuses 16-bit slot to transmit live launch-angle needle norm [0, 1]
		overdriveBitmask = 0,
		finishedBitmask = 0,
		reservedFlags = 1, -- Event 01 flag
		lanes = lanesOut,
	}
end

function AeroGliderServer.WriteSnapshot(
	self: AeroGliderServerInstance,
	elapsedSec: number,
	outBuf: buffer
): buffer
	return NetworkSchema.PackRaceSnapshot(self:GetSnapshot(elapsedSec), outBuf)
end

function AeroGliderServer.EvaluateVerdicts(
	self: AeroGliderServerInstance,
	difficulty: GameTypes.DifficultyTier,
	levelIndex: number,
	worldRecordOverride: number?
): { GameTypes.LaneVerdict }
	if type(worldRecordOverride) == "number" then
		self._worldRecord = worldRecordOverride
	end
	local entries: { VerdictEngine.SymmetricLaneInput } = {}
	for i = 1, GameTypes.MAX_LANES do
		local lane = self._lanes[i]
		if lane then
			local distM = if lane.glider.finished
				then math.floor(lane.glider.targetDistanceMeters * 10 + 0.5) / 10
				else math.floor(lane.glider.currentDistanceMeters * 10 + 0.5) / 10
			table.insert(entries, {
				laneIndex = i,
				userId = lane.roster.userId,
				incompleteReason = if not lane.roster.isBot
						and not AeroGliderKinematics.HasParticipated(lane.glider)
					then "NO_START"
					elseif lane.glider.finished then nil
					else "TIMEOUT",
				scoreValue = distM,
				rankedValid = lane.rankedValid,
			})
		end
	end
	local verdicts, nextWr = VerdictEngine.EvaluateSymmetricBatch(
		entries,
		self._verdictRule,
		difficulty,
		levelIndex,
		self._worldRecord,
		self._activeModeId
	)
	self._worldRecord = nextWr
	return verdicts
end

function AeroGliderServer.Cleanup(self: AeroGliderServerInstance)
	self._janitor:Cleanup()
	self._arenaFolder = nil
	self._lanes = {}
end

return AeroGliderServer
