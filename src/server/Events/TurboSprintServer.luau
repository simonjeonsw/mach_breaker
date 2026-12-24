--!strict
-- Authoritative Event 00 Implementation: 100m Turbo Sprint vs. Maglev Express
-- Implements IEventModule; spawns Hyperloop speed-feel Greybox arena & cleans up deterministically via Janitor.
-- Implements ALL 7 advertised Casual Passives per-lane via ArchetypePassives (never mutates shared configs).

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local AssetRegistry = require(ReplicatedStorage.Shared.AssetRegistry)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local NetworkSchema = require(ReplicatedStorage.Shared.Types.NetworkSchema)
local ArchetypePassives = require(ReplicatedStorage.Shared.MathCore.ArchetypePassives)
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
	comboCfg: RhythmCombo.RhythmComboConfig,
	runner: SprintKinematics.SprintRunnerState,
	sprintCfg: SprintKinematics.SprintConfig,
	passiveRuntime: ArchetypePassives.LanePassiveRuntime,
	bot: BotController.BotState?,
	botConfig: BotController.BotConfig?,
	rankedValid: boolean,
	rigPart: BasePart?,
}

local LANE_SPACING_STUDS = 6.5
local LANE_START_Z = 0.0
local MAGLEV_X_OFFSET = -34.0
local MAGLEV_CAR_SPACING_STUDS = 66.0
local MAGLEV_TARGET_FINISH_SEC = 9.40 -- Exciting rival pace right near the 9.20s World Record!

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
		_maglevPart: BasePart?,
		_maglevCars: { BasePart },
		_maglevPosNorm: number,
		_matchConfig: GameTypes.MatchConfig?,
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
		_maglevPart = nil :: BasePart?,
		_maglevCars = {} :: { BasePart },
		_maglevPosNorm = 0,
		_matchConfig = nil :: GameTypes.MatchConfig?,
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

function TurboSprintServer._applyNeoArcadeLighting(self: TurboSprintServerInstance)
	Lighting.ClockTime = 10.5
	Lighting.Brightness = 2.4
	Lighting.Ambient = Color3.fromRGB(115, 132, 160)
	Lighting.OutdoorAmbient = Color3.fromRGB(145, 165, 195)
	Lighting.GlobalShadows = true

	local prevAtmo = Lighting:FindFirstChild("HyperStrideAtmosphere")
	if prevAtmo then
		prevAtmo:Destroy()
	end
	local atmo = Instance.new("Atmosphere")
	atmo.Name = "HyperStrideAtmosphere"
	atmo.Density = 0.22
	atmo.Offset = 0.1
	atmo.Color = Color3.fromRGB(190, 220, 255)
	atmo.Decay = Color3.fromRGB(92, 128, 192)
	atmo.Glare = 0.15
	atmo.Haze = 1.1
	atmo.Parent = Lighting
	self._janitor:Add(atmo, "Destroy")

	local prevBloom = Lighting:FindFirstChild("HyperStrideBloom")
	if prevBloom then
		prevBloom:Destroy()
	end
	local bloom = Instance.new("BloomEffect")
	bloom.Name = "HyperStrideBloom"
	bloom.Intensity = 0.32
	bloom.Size = 18
	bloom.Threshold = 1.15
	bloom.Parent = Lighting
	self._janitor:Add(bloom, "Destroy")
end

function TurboSprintServer._spawnGreyboxArena(self: TurboSprintServerInstance)
	self:_applyNeoArcadeLighting()

	local arena = Instance.new("Folder")
	arena.Name = "ActiveArena"
	arena.Parent = workspace
	self._janitor:Add(arena, "Destroy")
	self._arenaFolder = arena

	-- 7 stud-snapped 64x2x64 track modules covering -32 .. +416 studs along +Z
	local segSpec = AssetRegistry.GetModelSpec("arena_sprint_track_segment")
	local segLen = segSpec.sizeStuds.z
	local totalDeckLen = segLen * 7
	local totalDeckCenterZ = segLen * 3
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
		0
	)

	-- 25m / 50m / 75m transverse distance bars + illuminated side distance pylons
	for _, distM in ipairs({ 25, 50, 75 }) do
		local zDist = self._trackLengthStuds * (distM / 100)
		makePart(
			string.format("DistanceBar_%dm", distM),
			Vector3.new(54, 0.12, 0.75),
			CFrame.new(0, 0.07, zDist),
			Color3.fromRGB(220, 238, 255),
			Enum.Material.Neon,
			arena,
			0.15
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
		bill.MaxDistance = 180
		bill.AlwaysOnTop = false
		bill.Parent = pylon
		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.fromScale(1, 1)
		lbl.BackgroundColor3 = Color3.fromRGB(16, 22, 34)
		lbl.BackgroundTransparency = 0.15
		lbl.Font = Enum.Font.GothamBlack
		lbl.TextScaled = true
		lbl.TextColor3 = Color3.fromRGB(0, 212, 255)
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
			0
		)
	end

	-- Sleek Curved/Trussed Hollow Hyperloop Speed Arches every 45 studs (strong peripheral optical flow!)
	local archIdx = 1
	local archZ = 30
	while archZ <= 345 do
		local isOverdriveZone = (
			archZ >= self._trackLengthStuds * self._baseSprintCfg.overdriveTriggerNorm
		)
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
		-- Overhead truss span + glowing cobalt/gold optical-flow rib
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
			0
		)

		archIdx += 1
		archZ += 45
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
		Color3.fromRGB(0, 212, 255),
		Enum.Material.Neon,
		arena,
		0
	)

	-- 8 starting blocks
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
	local overdriveZ = self._trackLengthStuds * self._baseSprintCfg.overdriveTriggerNorm
	makePart(
		"OverdriveLineMarker",
		Vector3.new(54, 0.2, 1.4),
		CFrame.new(0, 0.12, overdriveZ),
		Color3.fromRGB(255, 208, 0),
		Enum.Material.Neon,
		arena,
		0
	)

	-- HOLLOW Finish Gate Arch at exact 100m (357.14 studs) — Left/Right pillars + top crossbar + translucent tape!
	local finishZ = self._trackLengthStuds
	makePart(
		"FinishGatePillar_L",
		Vector3.new(3.2, 26.0, 4.0),
		CFrame.new(-30.5, 13.0, finishZ),
		Color3.fromRGB(255, 208, 0),
		Enum.Material.SmoothPlastic,
		arena,
		0
	)
	makePart(
		"FinishGatePillar_R",
		Vector3.new(3.2, 26.0, 4.0),
		CFrame.new(30.5, 13.0, finishZ),
		Color3.fromRGB(255, 208, 0),
		Enum.Material.SmoothPlastic,
		arena,
		0
	)
	local finishBar = makePart(
		"FinishGateArch",
		Vector3.new(64.2, 3.6, 4.2),
		CFrame.new(0, 25.5, finishZ),
		Color3.fromRGB(255, 208, 0),
		Enum.Material.Neon,
		arena,
		0
	)
	local finishBill = Instance.new("BillboardGui")
	finishBill.Size = UDim2.fromScale(24, 4.5)
	finishBill.StudsOffset = Vector3.new(0, 4.6, 0)
	finishBill.MaxDistance = 420
	finishBill.AlwaysOnTop = false
	finishBill.Parent = finishBar
	local finishTxt = Instance.new("TextLabel")
	finishTxt.Size = UDim2.fromScale(1, 1)
	finishTxt.BackgroundColor3 = Color3.fromRGB(16, 22, 34)
	finishTxt.BackgroundTransparency = 0.15
	finishTxt.Font = Enum.Font.GothamBlack
	finishTxt.TextScaled = true
	finishTxt.TextColor3 = Color3.fromRGB(255, 208, 0)
	finishTxt.Text = "FINISH — 100m"
	finishTxt.Parent = finishBill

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

	-- 3-Car Maglev Express Bullet Train (Lead head + 2 sleek passenger cars with glowing cobalt stripes)
	local maglevSpec = AssetRegistry.GetModelSpec("prop_maglev_express_head")
	local maglev = makeGreyboxPart(
		"MaglevExpressHead",
		"prop_maglev_express_head",
		CFrame.new(MAGLEV_X_OFFSET, maglevSpec.sizeStuds.y * 0.5, LANE_START_Z),
		arena,
		Color3.fromRGB(238, 244, 252)
	)
	local headGlow = makePart(
		"MaglevHeadStripe",
		Vector3.new(maglevSpec.sizeStuds.x + 0.3, 1.4, maglevSpec.sizeStuds.z - 2.0),
		maglev.CFrame * CFrame.new(0, 1.2, 0),
		Color3.fromRGB(0, 175, 255),
		Enum.Material.Neon,
		maglev,
		0
	)
	headGlow.Anchored = false
	local headWeld = Instance.new("WeldConstraint")
	headWeld.Part0 = maglev
	headWeld.Part1 = headGlow
	headWeld.Parent = headGlow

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
			Vector3.new(maglevSpec.sizeStuds.x + 0.3, 1.4, 58.0),
			car.CFrame * CFrame.new(0, 1.0, 0),
			Color3.fromRGB(0, 175, 255),
			Enum.Material.Neon,
			car,
			0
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
	self._maglevPosNorm = 0
	self._timeoutLocked = false
	self._lanes = {}

	local isRanked = (matchConfig.modeId == "RANKED_TIMETRIAL")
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
			self._baseComboCfg
		)

		local renda = RendaPhysics.NewState(bundle.runtime.initialLaunchNorm)
		local combo = RhythmCombo.NewState()
		local runner = SprintKinematics.NewRunnerState()

		local botState: BotController.BotState? = nil
		local botCfg: BotController.BotConfig? = nil
		if entry.isBot then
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
		rigPart:SetAttribute("PassiveId", bundle.runtime.passiveId)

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
	if elapsedSec >= self._eventDurationSec then
		self:LockUnfinishedOnTimeout()
		return true
	end

	-- Determine current leader position for Casual Lag-Assist LUT
	local leaderPos = 0.0
	local humanLeaderPos = 0.0
	local humanLeaderSpeed = self._baseSprintCfg.launchBurstNorm
	for _, lane in pairs(self._lanes) do
		if lane.runner.posNorm > leaderPos then
			leaderPos = lane.runner.posNorm
		end
		if not lane.roster.isBot and lane.runner.posNorm >= humanLeaderPos then
			humanLeaderPos = lane.runner.posNorm
			humanLeaderSpeed = lane.renda.speedNorm
		end
	end

	-- Advance 3-Car Maglev Express pacemaker smoothly along parallel rail
	self._maglevPosNorm = math.clamp(elapsedSec / MAGLEV_TARGET_FINISH_SEC, 0, 1.15)
	local maglevHeadZ = LANE_START_Z + self._maglevPosNorm * self._trackLengthStuds
	if self._maglevPart then
		local halfY = self._maglevPart.Size.Y * 0.5
		self._maglevPart.CFrame = CFrame.new(MAGLEV_X_OFFSET, halfY, maglevHeadZ)
	end
	for carIdx, carPart in ipairs(self._maglevCars) do
		local halfY = carPart.Size.Y * 0.5
		carPart.CFrame =
			CFrame.new(MAGLEV_X_OFFSET, halfY, maglevHeadZ - carIdx * MAGLEV_CAR_SPACING_STUDS)
	end

	local allFinished = true
	for _, lane in pairs(self._lanes) do
		-- Step AI Bot Backfill inputs
		if lane.roster.isBot and lane.bot and lane.botConfig and not lane.runner.finished then
			local botPulse = BotController.StepSkillPulse(lane.bot, dt, lane.botConfig)
			if botPulse ~= GameTypes.ACTION_NONE then
				local botMult = ArchetypePassives.ComputePulseMultiplier(
					lane.passiveRuntime,
					lane.runner.posNorm,
					1.0
				)
				RendaPhysics.ApplyInputPulse(lane.renda, botPulse, lane.rendaCfg, botMult)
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

		local stepEvents =
			SprintKinematics.StepRunner(lane.runner, v0, v1, leaderPos, dt, lane.sprintCfg)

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
	self._maglevCars = {}
	self._lanes = {}
end

return TurboSprintServer
