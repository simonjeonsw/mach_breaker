--!strict
-- Zero-Bandwidth Client Mini-Avatar Companion Follower Controller (0.38x Scale)
-- Reusable across any Roblox Game Factory title; zero server physics / zero network traffic.
-- Follows the local player smoothly in HeliosLobbyHub and alongside their lane in Casual/Knockout
-- heats, automatically hiding in RANKED_TIMETRIAL when companionHideInRanked == true.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local EntityVisualAdapter = require(ReplicatedStorage.Shared.Visuals.EntityVisualAdapter)

local COLOR_ORBITAL_WHITE = Color3.fromRGB(235, 240, 248)
local COLOR_DARK_SLATE = Color3.fromRGB(22, 30, 44)
local COLOR_CYAN = Color3.fromRGB(0, 198, 240)
local COLOR_GOLD = Color3.fromRGB(240, 196, 24)

local BASE_ATHLETE_HEIGHT_STUDS = 6.2

local MiniCompanionController = {}
MiniCompanionController.__index = MiniCompanionController

export type MiniCompanionControllerInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_equippedId: string?,
		_model: Model?,
		_currentPos: Vector3?,
		_currentYaw: number,
		_bobClock: number,
	},
	MiniCompanionController
))

local function parseHex(hex: string, fallback: Color3): Color3
	local clean = string.gsub(hex, "#", "")
	if #clean == 6 then
		local r = tonumber(string.sub(clean, 1, 2), 16)
		local g = tonumber(string.sub(clean, 3, 4), 16)
		local b = tonumber(string.sub(clean, 5, 6), 16)
		if r and g and b then
			return Color3.fromRGB(r, g, b)
		end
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

local function addPart(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material,
	transparency: number?,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.Transparency = transparency or 0
	if shape then
		p.Shape = shape
	end
	p.Parent = parent
	return p
end

local function buildMiniExosuitModel(archetypeId: string, scaleFactor: number): Model
	local spec = findArchetypeSpec(archetypeId)
	local accentColor = if spec then parseHex(spec.accentHex, COLOR_CYAN) else COLOR_CYAN
	local displayName = if spec then spec.displayName else "Mini"
	local h = BASE_ATHLETE_HEIGHT_STUDS * scaleFactor

	local model = Instance.new("Model")
	model.Name = "MiniCompanionModel"
	model:SetAttribute("IsMiniCompanion", true)
	model:SetAttribute("CompanionArchetypeId", archetypeId)
	model:SetAttribute("CompanionScaleFactor", scaleFactor)
	model:SetAttribute("BottomPivot", true)

	local root = addPart(
		model,
		"RootPivot",
		Vector3.new(0.2, 0.1, 0.2),
		CFrame.new(0, 0, 0),
		COLOR_DARK_SLATE,
		Enum.Material.SmoothPlastic,
		1.0
	)
	model.PrimaryPart = root
	model.WorldPivot = CFrame.new(0, 0, 0)

	-- Subtle eye-comfortable hover foot halo ring
	local halo = addPart(
		model,
		"KineticCore",
		Vector3.new(0.08, h * 0.62, h * 0.62),
		CFrame.new(0, 0.05 * h, 0) * CFrame.Angles(0, 0, math.rad(90)),
		accentColor,
		Enum.Material.Neon,
		0.48,
		Enum.PartType.Cylinder
	)
	halo:SetAttribute("KineticCore", true)

	-- Compact chibi/athletic proportions (slightly oversized readable helmet at 0.38x scale!)
	for _, side in ipairs({ -1, 1 }) do
		local tag = if side < 0 then "L" else "R"
		addPart(
			model,
			"Leg_" .. tag,
			Vector3.new(0.14 * h, 0.34 * h, 0.16 * h),
			CFrame.new(side * 0.11 * h, 0.22 * h, 0),
			COLOR_ORBITAL_WHITE,
			Enum.Material.SmoothPlastic
		)
		addPart(
			model,
			"Boot_" .. tag,
			Vector3.new(0.15 * h, 0.08 * h, 0.22 * h),
			CFrame.new(side * 0.11 * h, 0.07 * h, -0.03 * h),
			accentColor,
			Enum.Material.SmoothPlastic
		)
		addPart(
			model,
			"Arm_" .. tag,
			Vector3.new(0.11 * h, 0.28 * h, 0.11 * h),
			CFrame.new(side * 0.24 * h, 0.50 * h, 0) * CFrame.Angles(0, 0, side * math.rad(20)),
			COLOR_ORBITAL_WHITE,
			Enum.Material.SmoothPlastic
		)
		addPart(
			model,
			"Pauldron_" .. tag,
			Vector3.new(0.14 * h, 0.10 * h, 0.15 * h),
			CFrame.new(side * 0.22 * h, 0.63 * h, 0),
			accentColor,
			Enum.Material.SmoothPlastic
		)
	end

	-- Torso & glowing chest KineticCore
	addPart(
		model,
		"Torso",
		Vector3.new(0.32 * h, 0.30 * h, 0.22 * h),
		CFrame.new(0, 0.53 * h, 0),
		COLOR_ORBITAL_WHITE,
		Enum.Material.SmoothPlastic
	)
	local chestCore = addPart(
		model,
		"KineticCore",
		Vector3.new(0.12 * h, 0.11 * h, 0.06 * h),
		CFrame.new(0, 0.55 * h, -0.12 * h),
		COLOR_GOLD,
		Enum.Material.Neon,
		0.22
	)
	chestCore:SetAttribute("KineticCore", true)

	-- Expressive stylized Helmet + glowing Visor facing local -Z
	local head = addPart(
		model,
		"Helmet",
		Vector3.new(0.30 * h, 0.28 * h, 0.30 * h),
		CFrame.new(0, 0.84 * h, 0),
		COLOR_ORBITAL_WHITE,
		Enum.Material.SmoothPlastic
	)
	addPart(
		model,
		"HelmetCrest",
		Vector3.new(0.08 * h, 0.07 * h, 0.26 * h),
		CFrame.new(0, 0.99 * h, 0.01 * h),
		accentColor,
		Enum.Material.SmoothPlastic
	)
	addPart(
		model,
		"VisorBezel",
		Vector3.new(0.31 * h, 0.11 * h, 0.08 * h),
		CFrame.new(0, 0.84 * h, -0.13 * h),
		COLOR_DARK_SLATE,
		Enum.Material.SmoothPlastic
	)
	addPart(
		model,
		"Visor",
		Vector3.new(0.27 * h, 0.075 * h, 0.04 * h),
		CFrame.new(0, 0.84 * h, -0.165 * h),
		accentColor,
		Enum.Material.Neon,
		0.15
	)

	-- Compact mini partner badge
	local bill = Instance.new("BillboardGui")
	bill.Name = "MiniTag"
	bill.Size = UDim2.fromScale(3.6, 0.9)
	bill.StudsOffset = Vector3.new(0, 0.85, 0)
	bill.MaxDistance = 55
	bill.AlwaysOnTop = false
	bill.Parent = head
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundColor3 = COLOR_DARK_SLATE
	lbl.BackgroundTransparency = 0.3
	lbl.Font = Enum.Font.GothamBold
	lbl.TextScaled = true
	lbl.TextColor3 = Color3.fromRGB(235, 244, 255)
	lbl.Text = "MINI " .. string.upper(displayName)
	lbl.Parent = bill
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 5)
	corner.Parent = lbl

	return model
end

function MiniCompanionController.new(): MiniCompanionControllerInstance
	return setmetatable({
		_janitor = Janitor.new(),
		_equippedId = nil :: string?,
		_model = nil :: Model?,
		_currentPos = nil :: Vector3?,
		_currentYaw = 0,
		_bobClock = 0,
	}, MiniCompanionController)
end

function MiniCompanionController._despawn(self: MiniCompanionControllerInstance)
	self._janitor:Cleanup()
	self._model = nil
	self._currentPos = nil
end

function MiniCompanionController.SetEquippedCompanion(
	self: MiniCompanionControllerInstance,
	archetypeId: string?
)
	local cleanId = if type(archetypeId) == "string" and #archetypeId > 0 then archetypeId else nil
	if cleanId == self._equippedId and (cleanId == nil or self._model ~= nil) then
		return
	end
	self:_despawn()
	self._equippedId = cleanId
	if cleanId == nil then
		return
	end

	local scaleFactor = ActiveProfile.visualsAndTraining.companionScaleFactor
	local model = buildMiniExosuitModel(cleanId, scaleFactor)
	model.Parent = workspace
	self._janitor:Add(model, "Destroy")
	self._model = model
end

function MiniCompanionController.Step(
	self: MiniCompanionControllerInstance,
	dt: number,
	phase: string,
	activeModeId: string,
	isParticipating: boolean,
	isSpectating: boolean,
	localLaneIndex: number,
	raceSpeedNorm: number
)
	local model = self._model
	if not model then
		return
	end

	local vt = ActiveProfile.visualsAndTraining
	self._bobClock += dt

	local inRacePhase = (
		phase == "COUNTDOWN"
		or phase == "GO_LAUNCH"
		or phase == "ACTIVE"
		or phase == "BRAKE_COAST"
	)

	-- In active races: hide cleanly during RANKED_TIMETRIAL (zero visual distraction) or when spectating
	if inRacePhase and isParticipating then
		if isSpectating or (activeModeId == "RANKED_TIMETRIAL" and vt.companionHideInRanked) then
			if model.Parent ~= nil then
				model.Parent = nil
			end
			return
		end

		local arena = workspace:FindFirstChild("ActiveArena")
		local runner = if arena
			then arena:FindFirstChild(string.format("LaneRunner_%d", localLaneIndex))
			else nil
		if runner and EntityVisualAdapter.IsVisualEntity(runner) then
			if model.Parent ~= workspace then
				model.Parent = workspace
			end
			local rPos = EntityVisualAdapter.GetWorldPosition(runner)
			local groundY = math.max(0, rPos.Y - EntityVisualAdapter.GetGroundOffsetY(runner))
			local bobFreq = 4.5 + math.clamp(raceSpeedNorm, 0, 1) * 9.0
			local bobY = 0.22 + 0.16 * math.abs(math.sin(self._bobClock * bobFreq))
			local targetPos =
				Vector3.new(rPos.X + vt.companionRaceOffsetX, groundY + bobY, rPos.Z - 0.65)
			local alpha = 1 - math.exp(-dt * 16)
			local cur = self._currentPos or targetPos
			if (targetPos - cur).Magnitude > 35 then
				cur = targetPos
			else
				cur = cur:Lerp(targetPos, alpha)
			end
			self._currentPos = cur
			EntityVisualAdapter.SetWorldPose(model, cur, math.pi)
		end
		return
	end

	-- Lobby / Judging / Reset / Non-Participant: spring-damped partner beside local player's character
	local localPlayer = Players.LocalPlayer
	local char = if localPlayer then localPlayer.Character else nil
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if not (char and hrp and hrp:IsA("BasePart")) then
		if model.Parent ~= nil then
			model.Parent = nil
		end
		return
	end

	if model.Parent ~= workspace then
		model.Parent = workspace
	end

	local off = vt.companionLobbyOffset
	local worldOff = hrp.CFrame:PointToWorldSpace(Vector3.new(off.x, 0, off.z))
	local groundY = hrp.Position.Y - EntityVisualAdapter.GetGroundOffsetY(char)
	local horizSpeed =
		Vector3.new(hrp.AssemblyLinearVelocity.X, 0, hrp.AssemblyLinearVelocity.Z).Magnitude
	local bobY = off.y
		+ (
			if horizSpeed > 1.5
				then 0.18 * math.abs(math.sin(self._bobClock * 9.0))
				else 0.12 * math.sin(self._bobClock * 3.8)
		)
	local targetPos = Vector3.new(worldOff.X, groundY + bobY, worldOff.Z)

	local alpha = 1 - math.exp(-dt * 8)
	local cur = self._currentPos or targetPos
	local nextPos: Vector3
	if (targetPos - cur).Magnitude > 35 then
		nextPos = targetPos
	else
		nextPos = cur:Lerp(targetPos, alpha)
	end
	local delta = Vector3.new(nextPos.X - cur.X, 0, nextPos.Z - cur.Z)
	if delta.Magnitude > 0.02 then
		-- Local model forward is -Z, so yaw toward delta direction is atan2(-dx, -dz)
		self._currentYaw = math.atan2(-delta.X, -delta.Z)
	else
		local look = hrp.CFrame.LookVector
		self._currentYaw = math.atan2(-look.X, -look.Z)
	end
	self._currentPos = nextPos
	EntityVisualAdapter.SetWorldPose(model, nextPos, self._currentYaw)
end

function MiniCompanionController.Destroy(self: MiniCompanionControllerInstance)
	self:_despawn()
	self._equippedId = nil
end

return MiniCompanionController
