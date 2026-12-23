--!strict
-- Authoritative Event 00 Implementation: 100m Turbo Sprint vs. Maglev Express
-- Implements IEventModule; spawns stud-snapped Greybox arena via AssetRegistry & cleans up via Janitor.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local AssetRegistry = require(ReplicatedStorage.Shared.AssetRegistry)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local NetworkSchema = require(ReplicatedStorage.Shared.Types.NetworkSchema)
local RendaPhysics = require(ReplicatedStorage.Shared.MathCore.RendaPhysics)
local RhythmCombo = require(ReplicatedStorage.Shared.MathCore.RhythmCombo)
local SprintKinematics = require(ReplicatedStorage.Shared.MathCore.SprintKinematics)
local BotController = require(ReplicatedStorage.Shared.MathCore.BotController)
local VerdictEngine = require(ReplicatedStorage.Shared.MathCore.VerdictEngine)

export type LaneSimState = {
	roster: GameTypes.LaneRosterEntry,
	renda: RendaPhysics.RendaState,
	rendaCfg: RendaPhysics.RendaConfig,
	combo: RhythmCombo.RhythmComboState,
	runner: SprintKinematics.SprintRunnerState,
	sprintCfg: SprintKinematics.SprintConfig,
	bot: BotController.BotState?,
	botConfig: BotController.BotConfig?,
	rankedValid: boolean,
	rigPart: BasePart?,
}

local LANE_SPACING_STUDS = 6.5
local LANE_START_Z = 0.0
local MAGLEV_X_OFFSET = -34.0
local MAGLEV_TARGET_FINISH_SEC = 9.40 -- Exciting rival pace right near the 9.20s World Record!

local TurboSprintServer = {}
TurboSprintServer.__index = TurboSprintServer

export type TurboSprintServerInstance = typeof(setmetatable(
	{} :: {
		EventId: string,
		DisplayName: string,
		ScoreUnit: string,
		ScoreDirection: GameTypes.ScoreDirection,
		_janitor: any,
		_arenaFolder: Folder?,
		_maglevPart: BasePart?,
		_maglevPosNorm: number,
		_matchConfig: GameTypes.MatchConfig?,
		_lanes: { LaneSimState },
		_rendaCfg: RendaPhysics.RendaConfig,
		_sprintCfg: SprintKinematics.SprintConfig,
		_comboCfg: RhythmCombo.RhythmComboConfig,
		_verdictRule: VerdictEngine.EventVerdictRule,
		_eventDurationSec: number,
		_worldRecord: number,
		_trackLengthStuds: number,
		_timeoutLocked: boolean,
		_onHumanOverdrive: ((userId: number) -> ())?,
		_onHumanFinish: ((userId: number, finishTimeSec: number) -> ())?,
	},
	TurboSprintServer
))

local function findEv00Spec()
	for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
		if ev.id == "slice_01_turbo_sprint" then
			return ev
		end
	end
	error("[TurboSprintServer] Missing slice_01_turbo_sprint in ActiveProfile")
end

local function makeGreyboxPart(
	name: string,
	specKey: string,
	cframe: CFrame,
	parent: Instance,
	colorOverride: Color3?
): Part
	local spec = AssetRegistry.GetModelSpec(specKey)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	p.Size = Vector3.new(spec.sizeStuds.x, spec.sizeStuds.y, spec.sizeStuds.z)
	p.Color = colorOverride or Color3.fromRGB(spec.colorRgb[1], spec.colorRgb[2], spec.colorRgb[3])
	p.CFrame = cframe
	p.Parent = parent
	return p
end

function TurboSprintServer.LaneX(laneIndex: number): number
	-- Centers 8 lanes (6.5 studs each = 52 studs total) cleanly inside 64-stud wide track segments
	return (laneIndex - 4.5) * LANE_SPACING_STUDS
end

function TurboSprintServer.new(): TurboSprintServerInstance
	local ev00 = findEv00Spec()
	local params = ev00.parameters

	local rendaCfg: RendaPhysics.RendaConfig = {
		quadDragRatePerSec = params.quadDragRatePerSec :: number,
		linearDragPerSec = params.linearDragPerSec :: number,
		impulseAlternating = params.impulseAlternating :: number,
		impulseSimultaneous = params.impulseSimultaneous :: number,
		impulseSingle = params.impulseSingle :: number,
		minAlternatingSeparationMs = ActiveProfile.controlsAndFeel.minAlternatingSeparationMs,
		uncappedZeroDragMode = false,
	}

	local sprintCfg: SprintKinematics.SprintConfig = {
		trackLengthMeters = params.trackLengthMeters :: number,
		trackLengthStuds = params.trackLengthStuds :: number,
		overdriveTriggerNorm = params.overdriveTriggerNorm :: number,
		homestretchTriggerNorm = params.homestretchTriggerNorm :: number,
		launchBurstNorm = params.launchBurstNorm :: number,
		minSpeedFloorNorm = params.minSpeedFloorNorm :: number,
		maxSpeedNormPerSec = params.maxSpeedNormPerSec :: number,
		lagAssistEnabled = params.casualLagAssistEnabled :: boolean,
		lagAssistMultipliers = params.lagAssistMultipliers :: { number },
		strideCycleTriggerStuds = ActiveProfile.controlsAndFeel.strideCycleTriggerStuds,
		archetypeSpeedMult = 1.0,
	}

	local comboCfg: RhythmCombo.RhythmComboConfig = {
		maxDragReliefPct = ActiveProfile.controlsAndFeel.rhythmComboDragReliefMaxPct,
	}

	local verdictRule: VerdictEngine.EventVerdictRule = {
		scoreDirection = ev00.scoreDirection :: GameTypes.ScoreDirection,
		defaultWorldRecord = ev00.defaultWorldRecord,
		qualifyingByDifficulty = ev00.qualifyingByDifficulty,
		qualifyingMediumByLevel = ev00.qualifyingMediumByLevel,
	}

	return setmetatable({
		EventId = ev00.id,
		DisplayName = ev00.displayName,
		ScoreUnit = ev00.scoreUnit,
		ScoreDirection = ev00.scoreDirection :: GameTypes.ScoreDirection,
		_janitor = Janitor.new(),
		_arenaFolder = nil :: Folder?,
		_maglevPart = nil :: BasePart?,
		_maglevPosNorm = 0,
		_matchConfig = nil :: GameTypes.MatchConfig?,
		_lanes = {} :: { LaneSimState },
		_rendaCfg = rendaCfg,
		_sprintCfg = sprintCfg,
		_comboCfg = comboCfg,
		_verdictRule = verdictRule,
		_eventDurationSec = ev00.durationSec,
		_worldRecord = ev00.defaultWorldRecord,
		_trackLengthStuds = sprintCfg.trackLengthStuds,
		_timeoutLocked = false,
		_onHumanOverdrive = nil :: ((userId: number) -> ())?,
		_onHumanFinish = nil :: ((userId: number, finishTimeSec: number) -> ())?,
	}, TurboSprintServer)
end

function TurboSprintServer.LockUnfinishedOnTimeout(self: TurboSprintServerInstance)
	self._timeoutLocked = true
end

function TurboSprintServer.SetTelemetryCallbacks(
	self: TurboSprintServerInstance,
	onHumanOverdrive: ((userId: number) -> ())?,
	onHumanFinish: (
		(userId: number, finishTimeSec: number) -> ()
	)?
)
	self._onHumanOverdrive = onHumanOverdrive
	self._onHumanFinish = onHumanFinish
end

local function colorFromHex(hex: string, fallback: Color3): Color3
	local clean = string.gsub(hex, "#", "")
	if #clean ~= 6 then
		return fallback
	end
	local r = tonumber(string.sub(clean, 1, 2), 16)
	local g = tonumber(string.sub(clean, 3, 4), 16)
	local b = tonumber(string.sub(clean, 5, 6), 16)
	if r and g and b then
		return Color3.fromRGB(r, g, b)
	end
	return fallback
end

local function findArchetypeSpec(archetypeId: string): ActiveProfile.ArchetypeSpec?
	for _, spec in ipairs(ActiveProfile.archetypes) do
		if spec.id == archetypeId then
			return spec
		end
	end
	return nil
end

function TurboSprintServer._spawnGreyboxArena(self: TurboSprintServerInstance)
	local arena = Instance.new("Folder")
	arena.Name = "ActiveArena"
	arena.Parent = workspace
	self._janitor:Add(arena, "Destroy")
	self._arenaFolder = arena

	-- 6 stud-snapped 64x2x64 track modules covering -32 .. +416 studs along +Z
	local segSpec = AssetRegistry.GetModelSpec("arena_sprint_track_segment")
	local segLen = segSpec.sizeStuds.z
	for i = 0, 6 do
		local zCenter = i * segLen
		local seg = makeGreyboxPart(
			string.format("TrackSegment_%02d", i + 1),
			"arena_sprint_track_segment",
			CFrame.new(0, -segSpec.sizeStuds.y * 0.5, zCenter),
			arena,
			nil
		)
		seg.CanCollide = true
	end

	-- Parallel Maglev Express rail deck
	local railDeck = Instance.new("Part")
	railDeck.Name = "MaglevRailDeck"
	railDeck.Anchored = true
	railDeck.CanCollide = false
	railDeck.Material = Enum.Material.Metal
	railDeck.Color = Color3.fromRGB(70, 80, 96)
	railDeck.Size = Vector3.new(14, 1.5, segLen * 7)
	railDeck.CFrame = CFrame.new(MAGLEV_X_OFFSET, -0.75, segLen * 3)
	railDeck.Parent = arena

	-- 8 lane divider lines + starting blocks
	local blockSpec = AssetRegistry.GetModelSpec("prop_starting_block")
	for laneIdx = 1, GameTypes.MAX_LANES do
		local lx = TurboSprintServer.LaneX(laneIdx)
		makeGreyboxPart(
			string.format("StartingBlock_%d", laneIdx),
			"prop_starting_block",
			CFrame.new(lx, blockSpec.sizeStuds.y * 0.5, LANE_START_Z - 2.0),
			arena,
			nil
		)
	end

	-- 70% Overdrive gate marker line
	local overdriveZ = self._trackLengthStuds * self._sprintCfg.overdriveTriggerNorm
	local marker = Instance.new("Part")
	marker.Name = "OverdriveLineMarker"
	marker.Anchored = true
	marker.CanCollide = false
	marker.Material = Enum.Material.Neon
	marker.Color = Color3.fromRGB(255, 208, 0)
	marker.Size = Vector3.new(54, 0.2, 1.2)
	marker.CFrame = CFrame.new(0, 0.12, overdriveZ)
	marker.Parent = arena

	-- Finish Gate Arch at exact 100m (357.14 studs)
	local archSpec = AssetRegistry.GetModelSpec("prop_finish_gate_arch")
	makeGreyboxPart(
		"FinishGateArch",
		"prop_finish_gate_arch",
		CFrame.new(0, archSpec.sizeStuds.y * 0.5, self._trackLengthStuds),
		arena,
		nil
	)

	-- Greybox Maglev Express Head
	local maglevSpec = AssetRegistry.GetModelSpec("prop_maglev_express_head")
	local maglev = makeGreyboxPart(
		"MaglevExpressHead",
		"prop_maglev_express_head",
		CFrame.new(MAGLEV_X_OFFSET, maglevSpec.sizeStuds.y * 0.5, LANE_START_Z),
		arena,
		nil
	)
	self._maglevPart = maglev
end

function TurboSprintServer.Prepare(
	self: TurboSprintServerInstance,
	matchConfig: GameTypes.MatchConfig,
	laneRoster: { GameTypes.LaneRosterEntry }
)
	self:Cleanup()
	self._matchConfig = matchConfig
	self._maglevPosNorm = 0
	self._timeoutLocked = false
	self._lanes = {}

	local isRanked = (matchConfig.modeId == "RANKED_TIMETRIAL")
	self._sprintCfg.lagAssistEnabled = if isRanked then false else true
	self._comboCfg.maxDragReliefPct = if isRanked
		then ActiveProfile.controlsAndFeel.rankedRhythmComboDragReliefMaxPct
		else ActiveProfile.controlsAndFeel.rhythmComboDragReliefMaxPct

	self:_spawnGreyboxArena()
	local arena = self._arenaFolder :: Folder

	for _, entry in ipairs(laneRoster) do
		local archSpec = findArchetypeSpec(entry.archetypeId)
		local laneSprintCfg: SprintKinematics.SprintConfig = table.clone(self._sprintCfg)
		local laneRendaCfg: RendaPhysics.RendaConfig = table.clone(self._rendaCfg)
		local initialLaunch = laneSprintCfg.launchBurstNorm

		if isRanked then
			laneSprintCfg.archetypeSpeedMult =
				ActiveProfile.archetypeBalanceRules.rankedNormalizedBaseSpeedMult
		elseif archSpec then
			laneSprintCfg.archetypeSpeedMult = archSpec.stats.speedMult
			local pParams = archSpec.casualPassive.parameters
			local launchBonus = pParams.launchBurstBonusPct
			if type(launchBonus) == "number" then
				initialLaunch = math.min(1.0, initialLaunch * (1 + launchBonus / 100))
			end
			local launchPenalty = pParams.launchBurstPenaltyPct
			if type(launchPenalty) == "number" then
				initialLaunch = math.max(0.25, initialLaunch * (1 - launchPenalty / 100))
			end
			local customOverdrive = pParams.overdriveTriggerNorm
			if type(customOverdrive) == "number" then
				laneSprintCfg.overdriveTriggerNorm = customOverdrive
			end
			local dragReduction = pParams.quadDragReductionPct
			if type(dragReduction) == "number" then
				laneRendaCfg.quadDragRatePerSec *= (1 - dragReduction / 100)
			end
			local dragPenalty = pParams.quadDragPenaltyPct
			if type(dragPenalty) == "number" then
				laneRendaCfg.quadDragRatePerSec *= (1 + dragPenalty / 100)
			end
		end

		local renda = RendaPhysics.NewState(initialLaunch)
		local combo = RhythmCombo.NewState()
		local runner = SprintKinematics.NewRunnerState()

		local botState: BotController.BotState? = nil
		local botCfg: BotController.BotConfig? = nil
		if entry.isBot then
			local tierName = entry.botSkillTier or "pro"
			local tier = ActiveProfile.aiBotController.botSkillTiers[tierName]
				or ActiveProfile.aiBotController.botSkillTiers.pro
			botState = BotController.NewState(initialLaunch, 0x1634FAD7 + entry.laneIndex * 9973)
			botCfg = {
				rubberBandProportionalGainKp = ActiveProfile.aiBotController.rubberBandProportionalGainKp,
				velocitySmoothingTauSec = ActiveProfile.aiBotController.velocitySmoothingTauSec,
				minSpeedFloorNorm = ActiveProfile.aiBotController.minSpeedFloorNorm,
				skillTier = tier,
				enableRubberBand = not isRanked,
			}
		end

		-- Spawn Greybox lane runner proxy part (client interpolates smoothly; zero Humanoid jitter)
		local modelKey = if entry.archetypeId == "archetype_agile_sprinter"
			then "char_zephyr_r15"
			elseif entry.archetypeId == "archetype_heavy_titan" then "char_colossus_r15"
			else "char_vanguard_r15"
		local rigSpec = AssetRegistry.GetModelSpec(modelKey)
		local lx = TurboSprintServer.LaneX(entry.laneIndex)
		local fallbackColor =
			Color3.fromRGB(rigSpec.colorRgb[1], rigSpec.colorRgb[2], rigSpec.colorRgb[3])
		local rigColor = if entry.isBot
			then Color3.fromRGB(160, 175, 195)
			elseif archSpec then colorFromHex(archSpec.accentHex, fallbackColor)
			else fallbackColor

		local rigPart = makeGreyboxPart(
			string.format("LaneRunner_%d", entry.laneIndex),
			modelKey,
			CFrame.new(lx, rigSpec.sizeStuds.y * 0.5, LANE_START_Z),
			arena,
			rigColor
		)
		rigPart:SetAttribute("LaneIndex", entry.laneIndex)
		rigPart:SetAttribute("IsBot", entry.isBot)
		rigPart:SetAttribute("DisplayName", entry.displayName)
		rigPart:SetAttribute("ArchetypeId", entry.archetypeId)
		rigPart:SetAttribute(
			"PassiveId",
			if not isRanked and archSpec then archSpec.casualPassive.id else "RANKED_NORMALIZED"
		)

		self._lanes[entry.laneIndex] = {
			roster = entry,
			renda = renda,
			rendaCfg = laneRendaCfg,
			combo = combo,
			runner = runner,
			sprintCfg = laneSprintCfg,
			bot = botState,
			botConfig = botCfg,
			rankedValid = true,
			rigPart = rigPart,
		}
	end
end

function TurboSprintServer.OnInputPulse(
	self: TurboSprintServerInstance,
	pulse: GameTypes.InputPulse
)
	local lane = self._lanes[pulse.laneIndex]
	if self._timeoutLocked or not lane or lane.roster.isBot or lane.runner.finished then
		return
	end

	local antiMacroClean = (pulse.effectiveMult >= 0.99)
	if not antiMacroClean then
		lane.rankedValid = false
	end

	local outcome = RendaPhysics.ApplyInputPulse(
		lane.renda,
		pulse.actionMask,
		lane.rendaCfg,
		pulse.effectiveMult
	)
	RhythmCombo.RecordPulse(lane.combo, outcome.wasCleanAlternating, antiMacroClean, self._comboCfg)
end

function TurboSprintServer.Step(
	self: TurboSprintServerInstance,
	dt: number,
	elapsedSec: number
): boolean
	-- Brain Audit Fix #1: Once timeout-locked (BRAKE_COAST / post-durationSec), block all unfinished lane progress & FINISH writes
	if self._timeoutLocked then
		return true
	end
	if elapsedSec >= self._eventDurationSec then
		self:LockUnfinishedOnTimeout()
		return true
	end
	-- Determine current leader position for Casual Lag-Assist LUT
	local leaderPos = 0.0
	local humanLeaderPos = 0.0
	local humanLeaderSpeed = self._sprintCfg.launchBurstNorm
	for _, lane in pairs(self._lanes) do
		if lane.runner.posNorm > leaderPos then
			leaderPos = lane.runner.posNorm
		end
		if not lane.roster.isBot and lane.runner.posNorm >= humanLeaderPos then
			humanLeaderPos = lane.runner.posNorm
			humanLeaderSpeed = lane.renda.speedNorm
		end
	end

	-- Advance Maglev Express pacemaker smoothly along parallel rail
	self._maglevPosNorm = math.clamp(elapsedSec / MAGLEV_TARGET_FINISH_SEC, 0, 1.15)
	if self._maglevPart then
		local halfY = self._maglevPart.Size.Y * 0.5
		self._maglevPart.CFrame = CFrame.new(
			MAGLEV_X_OFFSET,
			halfY,
			LANE_START_Z + self._maglevPosNorm * self._trackLengthStuds
		)
	end

	local allFinished = true
	for _, lane in pairs(self._lanes) do
		-- Step AI Bot Backfill inputs
		if lane.roster.isBot and lane.bot and lane.botConfig and not lane.runner.finished then
			local botPulse = BotController.StepSkillPulse(lane.bot, dt, lane.botConfig)
			if botPulse ~= GameTypes.ACTION_NONE then
				RendaPhysics.ApplyInputPulse(lane.renda, botPulse, lane.rendaCfg, 1.0)
			end
			if lane.botConfig.enableRubberBand then
				local guided = BotController.StepRubberBandSpeed(
					lane.bot,
					humanLeaderPos,
					lane.runner.posNorm,
					humanLeaderSpeed,
					dt,
					lane.botConfig
				)
				lane.renda.speedNorm = 0.5 * lane.renda.speedNorm + 0.5 * guided
			end
		end

		local relief = RhythmCombo.Step(lane.combo, dt, self._comboCfg)
		local v0 = lane.renda.speedNorm
		local v1 = RendaPhysics.Step(lane.renda, dt, lane.rendaCfg, relief)

		local stepEvents =
			SprintKinematics.StepRunner(lane.runner, v0, v1, leaderPos, dt, lane.sprintCfg)

		if not lane.roster.isBot or lane.roster.laneIndex == 1 then
			if stepEvents.triggeredOverdrive then
				print(
					string.format(
						"[TurboSprint] Lane %d (%s) OVERDRIVE_70PCT @ %.2fs",
						lane.roster.laneIndex,
						lane.roster.displayName,
						elapsedSec
					)
				)
				if not lane.roster.isBot and lane.roster.userId and self._onHumanOverdrive then
					self._onHumanOverdrive(lane.roster.userId)
				end
			end
			if stepEvents.crossedFinish then
				local finishSec = lane.runner.finishTimeSec or elapsedSec
				print(
					string.format(
						"[TurboSprint] Lane %d (%s) FINISH @ %.2fs",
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

		if lane.rigPart then
			local lx = TurboSprintServer.LaneX(lane.roster.laneIndex)
			local halfY = lane.rigPart.Size.Y * 0.5
			local zPos = LANE_START_Z + math.min(lane.runner.posNorm, 1.06) * self._trackLengthStuds
			lane.rigPart.CFrame = CFrame.new(lx, halfY, zPos)
		end

		if not lane.runner.finished then
			allFinished = false
		end
	end

	return allFinished or (elapsedSec >= self._eventDurationSec)
end

function TurboSprintServer.GetSnapshot(
	self: TurboSprintServerInstance,
	elapsedSec: number
): GameTypes.RaceSnapshot
	local lanesOut: { GameTypes.LaneSnapshot } = table.create(GameTypes.MAX_LANES)
	for i = 1, GameTypes.MAX_LANES do
		local lane = self._lanes[i]
		if lane then
			lanesOut[i] = {
				laneIndex = i,
				posNorm = math.clamp(lane.runner.posNorm, 0, 1),
				speedNorm = math.clamp(lane.renda.speedNorm, 0, 1),
				isOverdrive = lane.runner.inOverdrive,
				isFinished = lane.runner.finished,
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
		maglevPosNorm = math.clamp(self._maglevPosNorm, 0, 1),
		overdriveBitmask = 0,
		finishedBitmask = 0,
		reservedFlags = 0,
		lanes = lanesOut,
	}
end

function TurboSprintServer.WriteSnapshot(
	self: TurboSprintServerInstance,
	elapsedSec: number,
	outBuf: buffer
): buffer
	local snap = self:GetSnapshot(elapsedSec)
	return NetworkSchema.PackRaceSnapshot(snap, outBuf)
end

function TurboSprintServer.EvaluateVerdicts(
	self: TurboSprintServerInstance,
	difficulty: GameTypes.DifficultyTier,
	levelIndex: number
): { GameTypes.LaneVerdict }
	local verdicts: { GameTypes.LaneVerdict } = {}
	for i = 1, GameTypes.MAX_LANES do
		local lane = self._lanes[i]
		if lane then
			local finishTime = lane.runner.finishTimeSec or self._eventDurationSec
			local roundedTime = math.floor(finishTime * 100 + 0.5) / 100
			local eval = VerdictEngine.Evaluate(
				roundedTime,
				self._verdictRule,
				difficulty,
				levelIndex,
				self._worldRecord,
				lane.rankedValid
			)
			if eval.verdict == "NEW_WORLD_RECORD" and not lane.roster.isBot then
				self._worldRecord = roundedTime
			end
			table.insert(verdicts, {
				laneIndex = i,
				userId = lane.roster.userId,
				scoreValue = roundedTime,
				qualifyingThreshold = eval.qualifyingThreshold,
				worldRecord = eval.worldRecord,
				verdict = eval.verdict,
				nearMissDelta = eval.nearMissDelta,
				rankedValid = lane.rankedValid,
				ghostBuffer = nil,
			})
		end
	end
	table.sort(verdicts, function(a, b)
		return a.scoreValue < b.scoreValue
	end)
	return verdicts
end

function TurboSprintServer.GetHumanProgressMap(
	self: TurboSprintServerInstance
): { [number]: number }
	local out: { [number]: number } = {}
	for _, lane in pairs(self._lanes) do
		if not lane.roster.isBot and lane.roster.userId then
			out[lane.roster.userId] = math.clamp(lane.runner.posNorm, 0, 1)
		end
	end
	return out
end

function TurboSprintServer.Cleanup(self: TurboSprintServerInstance)
	self._janitor:Cleanup()
	self._arenaFolder = nil
	self._maglevPart = nil
	self._lanes = {}
end

return TurboSprintServer
