--!strict
local ArchetypePassives =
	require(game:GetService("ReplicatedStorage").Shared.MathCore.ArchetypePassives)
-- Authoritative Event 02 Implementation: Tower Breaker (Uncapped Zero-Drag Cumulative Mash)
-- Implements IEventModule; spawns 8-lane Greybox reinforced monolith towers whose slabs shatter visually.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local NetworkSchema = require(ReplicatedStorage.Shared.Types.NetworkSchema)
local EntityVisualAdapter = require(ReplicatedStorage.Shared.Visuals.EntityVisualAdapter)
local TowerBreakerKinematics = require(ReplicatedStorage.Shared.MathCore.TowerBreakerKinematics)
local BotController = require(ReplicatedStorage.Shared.MathCore.BotController)
local VerdictEngine = require(ReplicatedStorage.Shared.MathCore.VerdictEngine)
local theme = require(script.Parent.Parent.Visuals.WorldTheme)
local PlayerAvatarRigFactory = require(script.Parent.Parent.Visuals.PlayerAvatarRigFactory)

export type BreakerLaneState = {
	roster: GameTypes.LaneRosterEntry,
	breaker: TowerBreakerKinematics.TowerBreakerState,
	breakerCfg: TowerBreakerKinematics.TowerBreakerConfig,
	bot: BotController.BotState?,
	botConfig: BotController.BotConfig?,
	rankedValid: boolean,
	rigPart: Instance?,
	towerPart: BasePart?,
	shownSlabs: number?,
}

local LANE_SPACING_STUDS = ActiveProfile.arenaLayout.towerLaneSpacingStuds
local INITIAL_TOWER_HEIGHT = ActiveProfile.arenaLayout.towerInitialHeightStuds

local TowerBreakerServer = {}
TowerBreakerServer.__index = TowerBreakerServer

export type TowerBreakerServerInstance = typeof(setmetatable(
	{} :: {
		EventId: string,
		DisplayName: string,
		ScoreUnit: string,
		ScoreDirection: GameTypes.ScoreDirection,
		DurationSec: number,
		_janitor: any,
		_arenaFolder: Folder?,
		_activeModeId: GameTypes.GameModeId,
		_lanes: { BreakerLaneState },
		_baseCfg: TowerBreakerKinematics.TowerBreakerConfig,
		_verdictRule: VerdictEngine.EventVerdictRule,
		_eventDurationSec: number,
		_worldRecord: number,
		_timeoutLocked: boolean,
		_onHumanOverdrive: ((userId: number) -> ())?,
		_onHumanFinish: ((userId: number, scoreValue: number) -> ())?,
	},
	TowerBreakerServer
))

local function findEv02Spec()
	for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
		if ev.id == "ev02_tower_breaker" then
			return ev
		end
	end
	error("[TowerBreakerServer] Missing ev02_tower_breaker in ActiveProfile")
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
	return "#FF6B00"
end

function TowerBreakerServer.new(): TowerBreakerServerInstance
	local ev02 = findEv02Spec()
	local p = ev02.parameters

	local baseCfg: TowerBreakerKinematics.TowerBreakerConfig = {
		totalSlabs = p.totalSlabs :: number,
		energyPerSlab = p.energyPerSlab :: number,
		hitEnergyAlternating = p.hitEnergyAlternating :: number,
		hitEnergySimultaneous = p.hitEnergySimultaneous :: number,
		hitEnergySingle = p.hitEnergySingle :: number,
		minAlternatingSeparationMs = ActiveProfile.controlsAndFeel.minAlternatingSeparationMs,
		powerSmashGaugeMax = p.powerSmashGaugeMax :: number,
		powerSmashBonusEnergy = p.powerSmashBonusEnergy :: number,
		casualPowerMult = 1.0,
	}

	local verdictRule: VerdictEngine.EventVerdictRule = {
		scoreDirection = ev02.scoreDirection :: GameTypes.ScoreDirection,
		defaultWorldRecord = ev02.defaultWorldRecord,
		qualifyingByDifficulty = ev02.qualifyingByDifficulty,
		qualifyingMediumByLevel = ev02.qualifyingMediumByLevel,
	}

	return setmetatable({
		EventId = ev02.id,
		DisplayName = ev02.displayName,
		ScoreUnit = ev02.scoreUnit,
		ScoreDirection = ev02.scoreDirection :: GameTypes.ScoreDirection,
		DurationSec = ev02.durationSec,
		_janitor = Janitor.new(),
		_arenaFolder = nil :: Folder?,
		_activeModeId = "CASUAL_HEAT" :: GameTypes.GameModeId,
		_lanes = {} :: { BreakerLaneState },
		_baseCfg = baseCfg,
		_verdictRule = verdictRule,
		_eventDurationSec = ev02.durationSec,
		_worldRecord = ev02.defaultWorldRecord,
		_timeoutLocked = false,
		_onHumanOverdrive = nil :: ((userId: number) -> ())?,
		_onHumanFinish = nil :: ((userId: number, scoreValue: number) -> ())?,
	}, TowerBreakerServer)
end

function TowerBreakerServer.SetTelemetryCallbacks(
	self: TowerBreakerServerInstance,
	onHumanOverdrive: ((userId: number) -> ())?,
	onHumanFinish: ((userId: number, scoreValue: number) -> ())?
)
	self._onHumanOverdrive = onHumanOverdrive
	self._onHumanFinish = onHumanFinish
end

function TowerBreakerServer.LockUnfinishedOnTimeout(self: TowerBreakerServerInstance)
	self._timeoutLocked = true
	for _, lane in pairs(self._lanes) do
		TowerBreakerKinematics.LockOnTimeout(lane.breaker)
	end
end

function TowerBreakerServer._spawnGreyboxArena(self: TowerBreakerServerInstance)
	local arena = Instance.new("Folder")
	arena.Name = "ActiveArena"
	arena.Parent = workspace
	self._janitor:Add(arena, "Destroy")
	self._arenaFolder = arena

	local platform = Instance.new("Part")
	platform.Name = "TowerArenaDeck"
	platform.Anchored = true
	platform.CanCollide = true
	platform.Material = Enum.Material.SmoothPlastic
	platform.Color = theme.Deck
	platform.Size = Vector3.new(76, 2, 40)
	platform.CFrame = CFrame.new(0, -1, 8)
	platform.Parent = arena
end

function TowerBreakerServer.Prepare(
	self: TowerBreakerServerInstance,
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

	local ev02Params = findEv02Spec().parameters
	local powerBonus = (ev02Params.casualPowerArchetypeBonusPct :: number?) or 12
	local weakPenalty = (ev02Params.casualWeakPowerPenaltyPct :: number?) or 10

	for _, entry in ipairs(laneRoster) do
		local laneCfg = TowerBreakerKinematics.ApplyArchetypeModifiers(
			self._baseCfg,
			entry.archetypeId,
			normalize,
			powerBonus,
			weakPenalty
		)

		local botState: BotController.BotState? = nil
		local botCfg: BotController.BotConfig? = nil
		if entry.isBot then
			local tierName = entry.botSkillTier or "pro"
			local tier = ActiveProfile.aiBotController.botSkillTiers[tierName]
				or ActiveProfile.aiBotController.botSkillTiers.pro
			botState = BotController.NewState(0, 0x334455 + entry.laneIndex * 8191)
			botCfg = {
				rubberBandProportionalGainKp = ActiveProfile.aiBotController.rubberBandProportionalGainKp,
				velocitySmoothingTauSec = ActiveProfile.aiBotController.velocitySmoothingTauSec,
				minSpeedFloorNorm = ActiveProfile.aiBotController.minSpeedFloorNorm,
				skillTier = tier,
				enableRubberBand = false,
			}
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
		rig.Parent = arena
		EntityVisualAdapter.SetWorldPose(rig, Vector3.new(lx, 0, 0), math.pi)

		-- Greybox reinforced monolith tower (drops vertically as slabs shatter)
		local tower = Instance.new("Part")
		tower.Name = string.format("MonolithTower_%d", entry.laneIndex)
		tower.Anchored = true
		tower.CanCollide = false
		tower.Material = Enum.Material.Concrete
		tower.Color = if entry.isBot
			then Color3.fromRGB(110, 120, 138)
			else Color3.fromRGB(255, 46, 76)
		tower.Size = Vector3.new(5.2, INITIAL_TOWER_HEIGHT, 5.2)
		tower.CFrame = CFrame.new(lx, INITIAL_TOWER_HEIGHT * 0.5, 6.0)
		tower.Parent = arena

		self._lanes[entry.laneIndex] = {
			roster = entry,
			breaker = TowerBreakerKinematics.NewState(laneCfg),
			breakerCfg = laneCfg,
			bot = botState,
			botConfig = botCfg,
			rankedValid = true,
			rigPart = rig,
			towerPart = tower,
			shownSlabs = laneCfg.totalSlabs,
		}
	end
end

function TowerBreakerServer._applyPulseToLane(
	self: TowerBreakerServerInstance,
	lane: BreakerLaneState,
	actionMask: GameTypes.ActionMask,
	effectiveMult: number
)
	local outcome = TowerBreakerKinematics.ApplyInputPulse(
		lane.breaker,
		actionMask,
		lane.breakerCfg,
		effectiveMult
	)
	if not lane.roster.isBot or lane.roster.laneIndex == 1 then
		if outcome.triggeredOverdrive then
			print(
				string.format(
					"[TowerBreaker] Lane %d (%s) OVERDRIVE_50PCT_SLABS @ %.2fs",
					lane.roster.laneIndex,
					lane.roster.displayName,
					lane.breaker.elapsedSec
				)
			)
			if not lane.roster.isBot and lane.roster.userId and self._onHumanOverdrive then
				self._onHumanOverdrive(lane.roster.userId)
			end
		end
		if outcome.crossedFinish then
			local finishSec = lane.breaker.finishTimeSec or lane.breaker.elapsedSec
			print(
				string.format(
					"[TowerBreaker] Lane %d (%s) MONOLITH_SHATTERED @ %.2fs",
					lane.roster.laneIndex,
					lane.roster.displayName,
					finishSec
				)
			)
			if not lane.roster.isBot and lane.roster.userId and self._onHumanFinish then
				self._onHumanFinish(lane.roster.userId, finishSec)
			end
		end
	end
end

function TowerBreakerServer.OnInputPulse(
	self: TowerBreakerServerInstance,
	pulse: GameTypes.InputPulse
)
	local lane = self._lanes[pulse.laneIndex]
	if self._timeoutLocked or not lane or lane.roster.isBot or lane.breaker.finished then
		return
	end
	if pulse.effectiveMult < 0.99 then
		lane.rankedValid = false
	end
	self:_applyPulseToLane(lane, pulse.actionMask, pulse.effectiveMult)
end

function TowerBreakerServer.Step(
	self: TowerBreakerServerInstance,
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
		if lane.roster.isBot and lane.bot and lane.botConfig then
			for _ = 1, botSteps do
				if lane.breaker.finished then
					break
				end
				TowerBreakerKinematics.Step(lane.breaker, BotController.STEP_SEC)
				if lane.breaker.powerSmashReady then
					self:_applyPulseToLane(lane, GameTypes.ACTION_CENTER, 1.0)
				else
					local botPulse = BotController.StepSkillPulse(
						lane.bot,
						BotController.STEP_SEC,
						lane.botConfig
					)
					if botPulse ~= GameTypes.ACTION_NONE then
						self:_applyPulseToLane(lane, botPulse, 1.0)
					end
				end
			end
		else
			TowerBreakerKinematics.Step(lane.breaker, dt)
		end

		if lane.towerPart and lane.shownSlabs ~= lane.breaker.slabsRemaining then
			lane.shownSlabs = lane.breaker.slabsRemaining
			local fracLeft = lane.breaker.slabsRemaining / math.max(1, lane.breakerCfg.totalSlabs)
			local h = math.max(0.4, INITIAL_TOWER_HEIGHT * fracLeft)
			local lx = laneX(lane.roster.laneIndex)
			lane.towerPart.Size = Vector3.new(5.2, h, 5.2)
			lane.towerPart.CFrame = CFrame.new(lx, h * 0.5, 6.0)
			lane.towerPart.Transparency = if lane.breaker.finished then 0.85 else 0
		end

		if not lane.breaker.finished then
			allFinished = false
		end
	end

	return allFinished
end

function TowerBreakerServer.GetHumanProgressMap(
	self: TowerBreakerServerInstance
): { [number]: number }
	local out: { [number]: number } = {}
	for _, lane in pairs(self._lanes) do
		if not lane.roster.isBot and lane.roster.userId then
			out[lane.roster.userId] = math.clamp(lane.breaker.progressNorm, 0, 1)
		end
	end
	return out
end

function TowerBreakerServer.GetSnapshot(
	self: TowerBreakerServerInstance,
	elapsedSec: number
): GameTypes.RaceSnapshot
	local lanesOut: { GameTypes.LaneSnapshot } = table.create(GameTypes.MAX_LANES)
	local firstHumanGaugeNorm = 0
	local foundHuman = false
	for i = 1, GameTypes.MAX_LANES do
		local lane = self._lanes[i]
		if lane then
			-- Fix #7: Compute each lane's own smash gauge norm (never leak across lanes!)
			local laneGaugeNorm = math.clamp(
				lane.breaker.powerSmashCharge / math.max(1, lane.breakerCfg.powerSmashGaugeMax),
				0,
				1
			)
			if not lane.roster.isBot and not foundHuman then
				firstHumanGaugeNorm = laneGaugeNorm
				foundHuman = true
			end
			lanesOut[i] = {
				laneIndex = i,
				posNorm = lane.breaker.slabsBroken / lane.breakerCfg.totalSlabs,
				speedNorm = laneGaugeNorm,
				isOverdrive = lane.breaker.powerSmashReady,
				isFinished = lane.breaker.finished,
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
		maglevPosNorm = firstHumanGaugeNorm,
		overdriveBitmask = 0,
		finishedBitmask = 0,
		reservedFlags = 2, -- Event 02 flag
		lanes = lanesOut,
	}
end

function TowerBreakerServer.WriteSnapshot(
	self: TowerBreakerServerInstance,
	elapsedSec: number,
	outBuf: buffer
): buffer
	return NetworkSchema.PackRaceSnapshot(self:GetSnapshot(elapsedSec), outBuf)
end

function TowerBreakerServer.EvaluateVerdicts(
	self: TowerBreakerServerInstance,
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
			local finishTime = lane.breaker.finishTimeSec or self._eventDurationSec
			local roundedTime = math.floor(finishTime * 100 + 0.5) / 100
			table.insert(entries, {
				laneIndex = i,
				userId = lane.roster.userId,
				incompleteReason = if lane.breaker.finishTimeSec
					then nil
					elseif lane.roster.isBot or lane.breaker.renda.hasInput then "TIMEOUT"
					else "NO_START",
				scoreValue = roundedTime,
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

function TowerBreakerServer.Cleanup(self: TowerBreakerServerInstance)
	self._janitor:Cleanup()
	self._arenaFolder = nil
	self._lanes = {}
end

return TowerBreakerServer
