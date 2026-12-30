--!strict
-- Authoritative Event 00 Implementation: 100m Turbo Sprint vs. Maglev Express
-- Implements IEventModule; spawns Hyperloop speed-feel Greybox arena & cleans up deterministically via Janitor.
-- Implements ALL 7 advertised Casual Passives per-lane via ArchetypePassives (never mutates shared configs).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Policy = require(ReplicatedStorage.Shared.MathCore.ModePolicy)

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local AssetRegistry = require(ReplicatedStorage.Shared.AssetRegistry)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local NetworkSchema = require(ReplicatedStorage.Shared.Types.NetworkSchema)
local EntityVisualAdapter = require(ReplicatedStorage.Shared.Visuals.EntityVisualAdapter)
local ArchetypePassives = require(ReplicatedStorage.Shared.MathCore.ArchetypePassives)
local RendaPhysics = require(ReplicatedStorage.Shared.MathCore.RendaPhysics)
local RhythmCombo = require(ReplicatedStorage.Shared.MathCore.RhythmCombo)
local SprintKinematics = require(ReplicatedStorage.Shared.MathCore.SprintKinematics)
local BotController = require(ReplicatedStorage.Shared.MathCore.BotController)
local VerdictEngine = require(ReplicatedStorage.Shared.MathCore.VerdictEngine)
local WorldTheme = require(script.Parent.Parent.Visuals.WorldTheme)
local AssetTemplateResolver = require(script.Parent.Parent.Visuals.AssetTemplateResolver)
local PlayerAvatarRigFactory = require(script.Parent.Parent.Visuals.PlayerAvatarRigFactory)

export type LaneSimState = {
	roster: GameTypes.LaneRosterEntry,
	renda: RendaPhysics.RendaState,
	rendaCfg: RendaPhysics.RendaConfig,
	combo: RhythmCombo.RhythmComboState,
	comboCfg: RhythmCombo.RhythmComboConfig,
	runner: SprintKinematics.SprintRunnerState,
	sprintCfg: SprintKinematics.SprintConfig,
	passiveRuntime: ArchetypePassives.LanePassiveRuntime,
	bot: BotController.BotState?,
	botConfig: BotController.BotConfig?,
	rankedValid: boolean,
	rigPart: Instance?,
}

local LANE_SPACING_STUDS = ActiveProfile.arenaLayout.sprintLaneSpacingStuds
local LANE_START_Z = 0.0
local MAGLEV_X_OFFSET = ActiveProfile.arenaLayout.maglevXOffsetStuds
local MAGLEV_CAR_SPACING_STUDS = ActiveProfile.arenaLayout.maglevCarSpacingStuds
local MAGLEV_TARGET_FINISH_SEC = ActiveProfile.arenaLayout.maglevTargetFinishSec -- Exciting rival pace right near the 9.20s World Record!

local TurboSprintServer = {}
TurboSprintServer.__index = TurboSprintServer

export type TurboSprintServerInstance = typeof(setmetatable(
	{} :: {
		EventId: string,
		DisplayName: string,
		ScoreUnit: string,
		ScoreDirection: GameTypes.ScoreDirection,
		DurationSec: number,
		_janitor: any,
		_arenaFolder: Folder?,
		_maglevPart: Instance?,
		_maglevCars: { Instance },
		_maglevPosNorm: number,
		_matchConfig: GameTypes.MatchConfig?,
		_activeModeId: GameTypes.GameModeId,
		_lanes: { LaneSimState },
		_baseRendaCfg: RendaPhysics.RendaConfig,
		_baseSprintCfg: SprintKinematics.SprintConfig,
		_baseComboCfg: RhythmCombo.RhythmComboConfig,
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

local function makePart(
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material,
	parent: Instance,
	transparency: number?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = material
	p.Size = size
	p.Color = color
	p.Transparency = transparency or 0
	p.CFrame = cframe
	p.Parent = parent
	return p
end

local function makeGreyboxPart(
	name: string,
	specKey: string,
	cframe: CFrame,
	parent: Instance,
	colorOverride: Color3?
): Part
	local spec = AssetRegistry.GetModelSpec(specKey)
	return makePart(
		name,
		Vector3.new(spec.sizeStuds.x, spec.sizeStuds.y, spec.sizeStuds.z),
		cframe,
		colorOverride or Color3.fromRGB(spec.colorRgb[1], spec.colorRgb[2], spec.colorRgb[3]),
		Enum.Material.SmoothPlastic,
		parent,
		0
	)
end

function TurboSprintServer.LaneX(laneIndex: number): number
	-- Centers 8 lanes (6.5 studs each = 52 studs total) cleanly inside 64-stud wide track segments
	return (laneIndex - 4.5) * LANE_SPACING_STUDS
end

function TurboSprintServer.new(): TurboSprintServerInstance
	local ev00 = findEv00Spec()
	local params = ev00.parameters

	local baseRendaCfg: RendaPhysics.RendaConfig = {
		quadDragRatePerSec = params.quadDragRatePerSec :: number,
		linearDragPerSec = params.linearDragPerSec :: number,
		impulseAlternating = params.impulseAlternating :: number,
		impulseSimultaneous = params.impulseSimultaneous :: number,
		impulseSingle = params.impulseSingle :: number,
		minAlternatingSeparationMs = ActiveProfile.controlsAndFeel.minAlternatingSeparationMs,
		uncappedZeroDragMode = false,
	}

	local baseSprintCfg: SprintKinematics.SprintConfig = {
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

	local baseComboCfg: RhythmCombo.RhythmComboConfig = {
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
		DurationSec = ev00.durationSec,
		_janitor = Janitor.new(),
		_arenaFolder = nil :: Folder?,
		_maglevPart = nil :: Instance?,
		_maglevCars = {} :: { Instance },
		_maglevPosNorm = 0,
		_matchConfig = nil :: GameTypes.MatchConfig?,
		_activeModeId = "CASUAL_HEAT" :: GameTypes.GameModeId,
		_lanes = {} :: { LaneSimState },
		_baseRendaCfg = baseRendaCfg,
		_baseSprintCfg = baseSprintCfg,
		_baseComboCfg = baseComboCfg,
		_verdictRule = verdictRule,
		_eventDurationSec = ev00.durationSec,
		_worldRecord = ev00.defaultWorldRecord,
		_trackLengthStuds = baseSprintCfg.trackLengthStuds,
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

function TurboSprintServer._spawnGreyboxArena(self: TurboSprintServerInstance)
	local arena = Instance.new("Folder")
	arena.Name = "ActiveArena"
	arena.Parent = workspace
	self._janitor:Add(arena, "Destroy")
	self._arenaFolder = arena

	-- Dynamic stud-snapped 64x2x64 track modules covering full trackLengthStuds (900+ studs!)
	local segSpec = AssetRegistry.GetModelSpec("arena_sprint_track_segment")
	local segLen = segSpec.sizeStuds.z
	local segCount = math.ceil((self._trackLengthStuds + 128) / segLen)
	local totalDeckLen = segLen * segCount
	local totalDeckCenterZ = (segCount - 1) * segLen * 0.5
	for i = 0, segCount - 1 do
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

	-- Crisp white lane divider stripes (9 boundaries framing all 8 lanes)
	for divIdx = 0, GameTypes.MAX_LANES do
		local xDiv = (divIdx - 4) * LANE_SPACING_STUDS
		makePart(
			string.format("LaneStripe_%d", divIdx),
			Vector3.new(0.28, 0.08, self._trackLengthStuds + 36),
			CFrame.new(xDiv, 0.05, self._trackLengthStuds * 0.5 + 8),
			Color3.fromRGB(245, 248, 255),
			Enum.Material.SmoothPlastic,
			arena,
			0
		)
	end

	-- Start line white stripe
	makePart(
		"StartLineBar",
		Vector3.new(54, 0.1, 1.0),
		CFrame.new(0, 0.06, LANE_START_Z),
		Color3.fromRGB(255, 255, 255),
		Enum.Material.Neon,
		arena,
		0.1
	)

	local overdriveZ = self._trackLengthStuds * self._baseSprintCfg.overdriveTriggerNorm

	-- High-Frequency Ground Speed Chevrons every 20 studs along both outer curbs (4-6 per sec optical flow!)
	local chevronIdx = 1
	local chevronZ = 10.0
	while chevronZ <= self._trackLengthStuds - 10.0 do
		local isOd = (chevronZ >= overdriveZ)
		local chevColor = if isOd then Color3.fromRGB(255, 208, 0) else WorldTheme.Track
		for _, side in ipairs({ -1, 1 }) do
			local tag = if side < 0 then "L" else "R"
			makePart(
				string.format("SpeedChevron_%02d_%s", chevronIdx, tag),
				Vector3.new(2.6, 0.08, 1.1),
				CFrame.new(side * 26.2, 0.08, chevronZ) * CFrame.Angles(0, side * math.rad(28), 0),
				chevColor,
				Enum.Material.Neon,
				arena,
				0.28
			)
		end
		chevronIdx += 1
		chevronZ += 20.0
	end

	-- Distance Markers every 10m (10m .. 90m) with crisp transverse bars & illuminated side pylons
	for distM = 10, 90, 10 do
		local zDist = self._trackLengthStuds * (distM / 100)
		local isMajor = (distM % 20 == 0 or distM == 50)
		makePart(
			string.format("DistanceBar_%dm", distM),
			Vector3.new(54, 0.1, if isMajor then 0.85 else 0.45),
			CFrame.new(0, 0.07, zDist),
			if zDist >= overdriveZ
				then Color3.fromRGB(255, 224, 102)
				else Color3.fromRGB(220, 238, 255),
			Enum.Material.Neon,
			arena,
			0.22
		)
		local pylon = makePart(
			string.format("DistancePylon_%dm", distM),
			Vector3.new(1.4, 7.5, 1.4),
			CFrame.new(29.8, 3.75, zDist),
			Color3.fromRGB(24, 34, 52),
			Enum.Material.Metal,
			arena,
			0
		)
		local bill = Instance.new("BillboardGui")
		bill.Size = UDim2.fromScale(5.5, 2.2)
		bill.StudsOffset = Vector3.new(0, 4.8, 0)
		bill.MaxDistance = 220
		bill.AlwaysOnTop = false
		bill.Parent = pylon
		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.fromScale(1, 1)
		lbl.BackgroundColor3 = Color3.fromRGB(16, 22, 34)
		lbl.BackgroundTransparency = 0.15
		lbl.Font = Enum.Font.GothamBlack
		lbl.TextScaled = true
		lbl.TextColor3 = if zDist >= overdriveZ
			then Color3.fromRGB(255, 208, 0)
			else WorldTheme.Track
		lbl.Text = string.format("%dm", distM)
		lbl.Parent = bill
	end

	-- Stadium Side Guardrails (left separator & right outer rail with cobalt neon trim)
	for _, railX in ipairs({ -27.4, 27.4 }) do
		local sideTag = if railX < 0 then "Left" else "Right"
		makePart(
			"StadiumGuardrail_" .. sideTag,
			Vector3.new(1.2, 2.6, totalDeckLen),
			CFrame.new(railX, 1.3, totalDeckCenterZ),
			Color3.fromRGB(36, 46, 66),
			Enum.Material.Metal,
			arena,
			0
		)
		makePart(
			"GuardrailNeonTrim_" .. sideTag,
			Vector3.new(0.35, 0.35, totalDeckLen),
			CFrame.new(railX + (if railX < 0 then 0.55 else -0.55), 2.35, totalDeckCenterZ),
			Color3.fromRGB(0, 175, 255),
			Enum.Material.Neon,
			arena,
			0.25
		)
	end

	-- High-Density Hollow Hyperloop Speed Arches every 36 studs (~24 arches over 900 studs!)
	local archIdx = 1
	local archZ = 24.0
	while archZ <= self._trackLengthStuds - 20.0 do
		local isOverdriveZone = (archZ >= overdriveZ)
		local accentColor = if isOverdriveZone
			then Color3.fromRGB(255, 208, 0)
			else Color3.fromRGB(0, 170, 255)

		-- Left & Right vertical truss pillars
		makePart(
			string.format("HyperloopArch_%02d_L", archIdx),
			Vector3.new(1.8, 19.0, 2.2),
			CFrame.new(-29.2, 9.5, archZ),
			Color3.fromRGB(32, 42, 60),
			Enum.Material.Metal,
			arena,
			0
		)
		makePart(
			string.format("HyperloopArch_%02d_R", archIdx),
			Vector3.new(1.8, 19.0, 2.2),
			CFrame.new(29.2, 9.5, archZ),
			Color3.fromRGB(32, 42, 60),
			Enum.Material.Metal,
			arena,
			0
		)
		-- Angled upper chamfer ribs
		makePart(
			string.format("HyperloopArch_%02d_ChamferL", archIdx),
			Vector3.new(1.5, 10.0, 2.0),
			CFrame.new(-24.8, 21.5, archZ) * CFrame.Angles(0, 0, math.rad(-42)),
			Color3.fromRGB(40, 52, 74),
			Enum.Material.Metal,
			arena,
			0
		)
		makePart(
			string.format("HyperloopArch_%02d_ChamferR", archIdx),
			Vector3.new(1.5, 10.0, 2.0),
			CFrame.new(24.8, 21.5, archZ) * CFrame.Angles(0, 0, math.rad(42)),
			Color3.fromRGB(40, 52, 74),
			Enum.Material.Metal,
			arena,
			0
		)
		-- Overhead truss span + eye-comfortable glowing cobalt/gold optical-flow rib
		makePart(
			string.format("HyperloopArch_%02d_Top", archIdx),
			Vector3.new(43.0, 1.8, 2.2),
			CFrame.new(0, 24.8, archZ),
			Color3.fromRGB(36, 48, 68),
			Enum.Material.Metal,
			arena,
			0
		)
		makePart(
			string.format("HyperloopArch_%02d_NeonRib", archIdx),
			Vector3.new(41.0, 0.55, 0.9),
			CFrame.new(0, 23.6, archZ),
			accentColor,
			Enum.Material.Neon,
			arena,
			0.22
		)

		archIdx += 1
		archZ += 36.0
	end

	-- Parallel Maglev Express rail deck + glowing cobalt magnetic guide rail strip
	makePart(
		"MaglevRailDeck",
		Vector3.new(15, 1.6, totalDeckLen),
		CFrame.new(MAGLEV_X_OFFSET, -0.8, totalDeckCenterZ),
		Color3.fromRGB(58, 68, 86),
		Enum.Material.Metal,
		arena,
		0
	)
	makePart(
		"MaglevCobaltGuideStrip",
		Vector3.new(1.6, 0.3, totalDeckLen),
		CFrame.new(MAGLEV_X_OFFSET, 0.15, totalDeckCenterZ),
		WorldTheme.Track,
		Enum.Material.Neon,
		arena,
		0.25
	)

	-- 8 starting blocks resolved via AssetTemplateResolver (hot-swappable)
	for laneIdx = 1, GameTypes.MAX_LANES do
		local lx = TurboSprintServer.LaneX(laneIdx)
		local block = AssetTemplateResolver.SpawnModel("prop_starting_block")
		block.Name = string.format("StartingBlock_%d", laneIdx)
		block.Parent = arena
		EntityVisualAdapter.SetWorldPose(block, Vector3.new(lx, 0, LANE_START_Z - 2.0), math.pi)
	end

	-- 70% Overdrive gate marker line
	makePart(
		"OverdriveLineMarker",
		Vector3.new(54, 0.2, 1.4),
		CFrame.new(0, 0.12, overdriveZ),
		Color3.fromRGB(255, 208, 0),
		Enum.Material.Neon,
		arena,
		0.25
	)

	-- HOLLOW Finish Gate Arch at exact 100m (trackLengthStuds) via AssetTemplateResolver
	local finishZ = self._trackLengthStuds
	local finishArch = AssetTemplateResolver.SpawnModel("prop_finish_gate_arch")
	finishArch.Name = "FinishGateArch"
	finishArch.Parent = arena
	EntityVisualAdapter.SetWorldPose(finishArch, Vector3.new(0, 0, finishZ), 0)

	-- Hanging translucent Solar Gold finish tape (non-solid, runs cleanly across chest height)
	makePart(
		"FinishTapeRibbon",
		Vector3.new(54.0, 0.8, 0.25),
		CFrame.new(0, 4.0, finishZ),
		Color3.fromRGB(255, 208, 0),
		Enum.Material.Neon,
		arena,
		0.45
	)

	-- Dynamically spaced East-side Stadium Bleachers spanning full trackLengthStuds
	local bleacherSpacing = 72.0
	local bleacherCount = math.max(5, math.floor(self._trackLengthStuds / bleacherSpacing))
	for bIdx = 0, bleacherCount - 1 do
		local bleacher = AssetTemplateResolver.SpawnModel("prop_stadium_bleacher_kit")
		bleacher.Name = string.format("StadiumBleacher_R%d", bIdx + 1)
		bleacher.Parent = arena
		EntityVisualAdapter.SetWorldPose(
			bleacher,
			Vector3.new(52.0, 0, 36.0 + bIdx * bleacherSpacing),
			math.rad(90)
		)
	end

	-- 3-Car Maglev Express Bullet Train (Lead nose via AssetTemplateResolver + 2 sleek passenger cars)
	local maglevSpec = AssetRegistry.GetModelSpec("prop_maglev_express_head")
	local maglev = AssetTemplateResolver.SpawnModel("prop_maglev_express_head")
	maglev.Name = "MaglevExpressHead"
	maglev.Parent = arena
	EntityVisualAdapter.SetWorldPose(maglev, Vector3.new(MAGLEV_X_OFFSET, 0, LANE_START_Z), math.pi)

	self._maglevPart = maglev
	self._maglevCars = {}

	for carIdx = 1, 2 do
		local carZ = LANE_START_Z - carIdx * MAGLEV_CAR_SPACING_STUDS
		local car = makePart(
			string.format("MaglevExpressCar_%d", carIdx),
			Vector3.new(maglevSpec.sizeStuds.x, maglevSpec.sizeStuds.y - 0.6, 62.0),
			CFrame.new(MAGLEV_X_OFFSET, (maglevSpec.sizeStuds.y - 0.6) * 0.5, carZ),
			Color3.fromRGB(224, 232, 245),
			Enum.Material.SmoothPlastic,
			arena,
			0
		)
		local carGlow = makePart(
			string.format("MaglevCarStripe_%d", carIdx),
			Vector3.new(maglevSpec.sizeStuds.x + 0.3, 1.2, 58.0),
			car.CFrame * CFrame.new(0, 1.0, 0),
			Color3.fromRGB(0, 175, 255),
			Enum.Material.Neon,
			car,
			0.25
		)
		carGlow.Anchored = false
		local carWeld = Instance.new("WeldConstraint")
		carWeld.Part0 = car
		carWeld.Part1 = carGlow
		carWeld.Parent = carGlow

		table.insert(self._maglevCars, car)
	end
end

function TurboSprintServer.Prepare(
	self: TurboSprintServerInstance,
	matchConfig: GameTypes.MatchConfig,
	laneRoster: { GameTypes.LaneRosterEntry }
)
	self:Cleanup()
	self._matchConfig = matchConfig
	self._activeModeId = matchConfig.modeId
	self._maglevPosNorm = 0
	self._timeoutLocked = false
	self._lanes = {}

	local isRanked = Policy.normalized(matchConfig.modeId)
	self:_spawnGreyboxArena()
	local arena = self._arenaFolder :: Folder

	for _, entry in ipairs(laneRoster) do
		local archSpec = ArchetypePassives.FindArchetype(entry.archetypeId)
		-- Fix #2: Clone rendaCfg, sprintCfg, comboCfg cleanly per lane (NEVER mutate shared configs!)
		local bundle = ArchetypePassives.BuildLaneBundle(
			entry.archetypeId,
			isRanked,
			self._baseRendaCfg,
			self._baseSprintCfg,
			self._baseComboCfg,
			matchConfig.modeId
		)

		local renda = RendaPhysics.NewState(bundle.runtime.initialLaunchNorm)
		local combo = RhythmCombo.NewState()
		local runner = SprintKinematics.NewRunnerState()

		local botState: BotController.BotState? = nil
		local botCfg: BotController.BotConfig? = nil
		if entry.isBot then
			-- Bots already get bounded acceleration. Never stack the human catch-up multiplier.
			bundle.sprintCfg.lagAssistEnabled = false
			local tierName = entry.botSkillTier or "pro"
			local tier = ActiveProfile.aiBotController.botSkillTiers[tierName]
				or ActiveProfile.aiBotController.botSkillTiers.pro
			botState = BotController.NewState(
				bundle.runtime.initialLaunchNorm,
				0x1634FAD7 + entry.laneIndex * 9973
			)
			botCfg = {
				rubberBandProportionalGainKp = ActiveProfile.aiBotController.rubberBandProportionalGainKp,
				velocitySmoothingTauSec = ActiveProfile.aiBotController.velocitySmoothingTauSec,
				minSpeedFloorNorm = ActiveProfile.aiBotController.minSpeedFloorNorm,
				skillTier = tier,
				enableRubberBand = not isRanked,
			}
		end

		-- Spawn Native Roblox R15 User Avatar for humans, Stylized Exosuit NPC for AI Bots
		local modelKey = if entry.archetypeId == "archetype_agile_sprinter"
			then "char_zephyr_r15"
			elseif entry.archetypeId == "archetype_heavy_titan" then "char_colossus_r15"
			else "char_vanguard_r15"
		local lx = TurboSprintServer.LaneX(entry.laneIndex)
		local accentHex = if archSpec then archSpec.accentHex else "#0066FF"
		local humanPlayer: Player? = if not entry.isBot and entry.userId
			then Players:GetPlayerByUserId(entry.userId)
			else nil

		local rigModel = PlayerAvatarRigFactory.CreateRunnerModel(
			humanPlayer,
			accentHex,
			entry.displayName,
			entry.isBot,
			modelKey,
			entry.avatarDisplayMode,
			entry.equippedCompanionId
		)
		rigModel.Name = string.format("LaneRunner_%d", entry.laneIndex)
		rigModel:SetAttribute("LaneIndex", entry.laneIndex)
		rigModel:SetAttribute("IsBot", entry.isBot)
		rigModel:SetAttribute("DisplayName", entry.displayName)
		rigModel:SetAttribute("ArchetypeId", entry.archetypeId)
		rigModel:SetAttribute("ArchetypeAccentHex", accentHex)
		rigModel:SetAttribute("PassiveId", bundle.runtime.passiveId)
		rigModel.Parent = arena
		EntityVisualAdapter.SetWorldPose(rigModel, Vector3.new(lx, 0, LANE_START_Z), math.pi)

		self._lanes[entry.laneIndex] = {
			roster = entry,
			renda = renda,
			rendaCfg = bundle.rendaCfg,
			combo = combo,
			comboCfg = bundle.comboCfg,
			runner = runner,
			sprintCfg = bundle.sprintCfg,
			passiveRuntime = bundle.runtime,
			bot = botState,
			botConfig = botCfg,
			rankedValid = true,
			rigPart = rigModel,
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

	local pulseMult = ArchetypePassives.ComputePulseMultiplier(
		lane.passiveRuntime,
		lane.runner.posNorm,
		pulse.effectiveMult
	)

	local outcome =
		RendaPhysics.ApplyInputPulse(lane.renda, pulse.actionMask, lane.rendaCfg, pulseMult)
	RhythmCombo.RecordPulse(lane.combo, outcome.wasCleanAlternating, antiMacroClean, lane.comboCfg)
end

function TurboSprintServer.Step(
	self: TurboSprintServerInstance,
	dt: number,
	elapsedSec: number
): boolean
	if self._timeoutLocked then
		return true
	end
	local lastStep = elapsedSec >= self._eventDurationSec
	if lastStep then
		dt = math.clamp(self._eventDurationSec - (elapsedSec - dt), 0, dt)
		elapsedSec = self._eventDurationSec
	end

	-- Determine current leader position for Casual Lag-Assist LUT
	local leaderPos = 0.0
	local humanLeaderPos = 0.0
	local humanLeaderSpeed = self._baseSprintCfg.launchBurstNorm
	for _, lane in pairs(self._lanes) do
		if lane.runner.posNorm > leaderPos then
			leaderPos = lane.runner.posNorm
		end
		if
			not lane.roster.isBot
			and not lane.runner.finished
			and RendaPhysics.CanAdvanceSprint(
				lane.renda,
				ActiveProfile.controlsAndFeel.sprintCoastSec
			)
			and lane.runner.posNorm >= humanLeaderPos
		then
			humanLeaderPos = lane.runner.posNorm
			humanLeaderSpeed = lane.renda.speedNorm
		end
	end

	-- Advance 3-Car Maglev Express pacemaker progress scalar (TASK-041 [P1-2]: client RivalInterpolator
	-- drives smooth 60/144fps visual CFrames exclusively from 20Hz 32-byte Rem_RaceSnapshot; zero 60Hz server CFrame tug-of-war!)
	self._maglevPosNorm = math.clamp(elapsedSec / MAGLEV_TARGET_FINISH_SEC, 0, 1.15)

	local allFinished = true
	for _, lane in pairs(self._lanes) do
		-- Step AI Bot Backfill inputs
		if lane.roster.isBot and lane.bot and lane.botConfig and not lane.runner.finished then
			local botPulse = BotController.StepSkillPulse(lane.bot, dt, lane.botConfig, true)
			if botPulse ~= GameTypes.ACTION_NONE then
				local botMult = ArchetypePassives.ComputePulseMultiplier(
					lane.passiveRuntime,
					lane.runner.posNorm,
					1.0
				)
				RendaPhysics.ApplyInputPulse(lane.renda, botPulse, lane.rendaCfg, botMult)
			end
			lane.renda.speedNorm = BotController.AssistSprint(
				lane.bot,
				lane.renda.speedNorm,
				humanLeaderPos - lane.runner.posNorm,
				humanLeaderSpeed,
				dt,
				lane.botConfig
			)
		end

		-- Apply dynamic Casual Passive step modifiers (Zephyr high-speed drag, Ironclad mid/homestretch, Pulse surge)
		ArchetypePassives.PrepareStepModifiers(
			lane.passiveRuntime,
			lane.renda,
			lane.runner.posNorm,
			dt,
			lane.rendaCfg,
			lane.sprintCfg
		)

		local relief = RhythmCombo.Step(lane.combo, dt, lane.comboCfg)
		local v0 = lane.renda.speedNorm
		local v1 = RendaPhysics.Step(lane.renda, dt, lane.rendaCfg, relief)

		local stepEvents = SprintKinematics.StepRunner(
			lane.runner,
			v0,
			v1,
			leaderPos,
			dt,
			lane.sprintCfg,
			lane.roster.isBot
				or RendaPhysics.CanAdvanceSprint(
					lane.renda,
					ActiveProfile.controlsAndFeel.sprintCoastSec
				)
		)

		if stepEvents.triggeredOverdrive then
			ArchetypePassives.OnOverdriveTriggered(lane.passiveRuntime)
		end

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

		if not lane.runner.finished then
			allFinished = false
		end
	end

	if lastStep then
		self:LockUnfinishedOnTimeout()
	end
	return allFinished or lastStep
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
				speedNorm = if lane.roster.isBot
						or RendaPhysics.CanAdvanceSprint(
							lane.renda,
							ActiveProfile.controlsAndFeel.sprintCoastSec
						)
					then math.clamp(lane.renda.speedNorm, 0, 1)
					else 0,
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
			local finishTime = lane.runner.finishTimeSec or self._eventDurationSec
			local roundedTime = math.floor(finishTime * 100 + 0.5) / 100
			table.insert(entries, {
				laneIndex = i,
				userId = lane.roster.userId,
				scoreValue = roundedTime,
				incompleteReason = if lane.runner.finishTimeSec
					then nil
					elseif lane.roster.isBot or lane.renda.hasInput then "TIMEOUT"
					else "NO_START",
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
	self._maglevCars = {}
	self._lanes = {}
end

return TurboSprintServer
