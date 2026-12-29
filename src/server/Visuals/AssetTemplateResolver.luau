--!strict
-- Universal Hot-Swappable 3D Asset Template Resolver (Production AssetTemplates <-> Stylized Prototype)
-- Priority 1: Clones imported production .glb/.fbx/Package templates from ServerStorage.AssetTemplates/<logicalKey>
-- Priority 2: Assembles eye-comfortable, recognizable multi-part Roblox stylized prototype Models at exact
--             AssetRegistry.Models dimensions with local Forward = -Z and Pivot = bottom_center (BottomPivot = true).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local WorldTheme = require(script.Parent.WorldTheme)
local AssetRegistry = require(ReplicatedStorage.Shared.AssetRegistry)

export type SpawnModelOptions = {
	colorOverride: Color3?,
	displayName: string?,
	isBot: boolean?,
	canCollide: boolean?,
}

local TEMPLATES_FOLDER_NAME = "AssetTemplates"

-- Eye-comfortable Neo-Arcade Orbital Athletics palette
local COLOR_ORBITAL_WHITE = Color3.fromRGB(235, 240, 248)
local COLOR_DARK_SLATE = Color3.fromRGB(22, 30, 44)
local COLOR_CHARCOAL_METAL = Color3.fromRGB(48, 58, 76)
local COLOR_COBALT = Color3.fromRGB(0, 102, 255)
local COLOR_CYAN = Color3.fromRGB(0, 198, 240)
local COLOR_GOLD = Color3.fromRGB(240, 196, 24)
local COLOR_CRIMSON = Color3.fromRGB(235, 48, 76)
local COLOR_TERRACOTTA = Color3.fromRGB(200, 75, 49)
local COLOR_GLASS = Color3.fromRGB(18, 28, 46)

local AssetTemplateResolver = {}

function AssetTemplateResolver.EnsureTemplatesFolder(): Folder
	local existing = ServerStorage:FindFirstChild(TEMPLATES_FOLDER_NAME)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = TEMPLATES_FOLDER_NAME
	folder.Parent = ServerStorage
	return folder
end

function AssetTemplateResolver.HasImportedTemplate(logicalKey: string): boolean
	local folder = ServerStorage:FindFirstChild(TEMPLATES_FOLDER_NAME)
	local item = WorldTheme.FindProp(logicalKey) or (folder and folder:FindFirstChild(logicalKey))
	return item ~= nil and item.Archivable and (item:IsA("Model") or item:IsA("BasePart"))
end

local function addPart(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material,
	transparency: number?,
	canCollide: boolean?,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = canCollide == true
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

local function createModelWithBottomRoot(name: string, logicalKey: string): (Model, Part)
	local model = Instance.new("Model")
	model.Name = name
	model:SetAttribute("LogicalKey", logicalKey)
	model:SetAttribute("BottomPivot", true)

	local root = addPart(
		model,
		"RootPivot",
		Vector3.new(0.4, 0.2, 0.4),
		CFrame.new(0, 0, 0),
		COLOR_DARK_SLATE,
		Enum.Material.SmoothPlastic,
		1.0,
		false
	)
	root.CastShadow = false
	model.PrimaryPart = root
	model.WorldPivot = CFrame.new(0, 0, 0)
	return model, root
end

local function buildMaglevExpressHead(logicalKey: string, size: Vector3): Model
	local model = createModelWithBottomRoot(logicalKey, logicalKey)
	local sx, sy, sz = size.X, size.Y, size.Z

	-- Lower Dark Slate maglev levitation skirt (bottom flush at Y = 0)
	addPart(
		model,
		"MaglevSkirt",
		Vector3.new(sx * 0.90, sy * 0.22, sz * 0.90),
		CFrame.new(0, sy * 0.11, sz * 0.03),
		COLOR_DARK_SLATE,
		Enum.Material.Metal
	)
	-- Main Orbital White fuselage body (rear 66% of car)
	local bodyLen = sz * 0.68
	addPart(
		model,
		"FuselageMain",
		Vector3.new(sx, sy * 0.72, bodyLen),
		CFrame.new(0, sy * 0.56, sz * 0.16),
		COLOR_ORBITAL_WHITE,
		Enum.Material.SmoothPlastic
	)
	-- Tapered multi-step aerodynamic bullet nose pointing toward local -Z
	addPart(
		model,
		"NoseUpperTaper",
		Vector3.new(sx * 0.88, sy * 0.54, sz * 0.18),
		CFrame.new(0, sy * 0.47, -sz * 0.26),
		COLOR_ORBITAL_WHITE,
		Enum.Material.SmoothPlastic
	)
	addPart(
		model,
		"NoseTipCone",
		Vector3.new(sx * 0.62, sy * 0.34, sz * 0.16),
		CFrame.new(0, sy * 0.33, -sz * 0.41),
		COLOR_ORBITAL_WHITE,
		Enum.Material.SmoothPlastic
	)
	-- Sleek dark wraparound cockpit glass canopy sloped toward -Z
	addPart(
		model,
		"CockpitCanopy",
		Vector3.new(sx * 0.84, sy * 0.26, sz * 0.22),
		CFrame.new(0, sy * 0.70, -sz * 0.22) * CFrame.Angles(math.rad(18), 0, 0),
		COLOR_GLASS,
		Enum.Material.Glass,
		0.15
	)
	-- Side panoramic passenger glass band
	addPart(
		model,
		"SideWindows",
		Vector3.new(sx + 0.12, sy * 0.20, sz * 0.56),
		CFrame.new(0, sy * 0.68, sz * 0.18),
		COLOR_GLASS,
		Enum.Material.Glass,
		0.18
	)
	-- Soft Cobalt & Cyan side magnetic rail stripes (non-blinding SmoothPlastic + subtle Neon)
	addPart(
		model,
		"CobaltRailStripe",
		Vector3.new(sx + 0.18, sy * 0.10, sz * 0.80),
		CFrame.new(0, sy * 0.38, sz * 0.04),
		COLOR_COBALT,
		Enum.Material.SmoothPlastic
	)
	local cyanStripe = addPart(
		model,
		"KineticCore",
		Vector3.new(sx + 0.22, sy * 0.05, sz * 0.74),
		CFrame.new(0, sy * 0.30, sz * 0.02),
		COLOR_CYAN,
		Enum.Material.Neon,
		0.25
	)
	cyanStripe:SetAttribute("KineticCore", true)
	-- Roof Solar Gold kinetic crest
	addPart(
		model,
		"RoofCrest",
		Vector3.new(sx * 0.24, sy * 0.08, sz * 0.58),
		CFrame.new(0, sy * 0.96, sz * 0.14),
		COLOR_COBALT,
		Enum.Material.SmoothPlastic
	)
	addPart(
		model,
		"RoofGoldTrim",
		Vector3.new(sx * 0.10, sy * 0.04, sz * 0.50),
		CFrame.new(0, sy * 0.99, sz * 0.14),
		COLOR_GOLD,
		Enum.Material.Metal
	)
	return model
end

local function buildStartingBlock(logicalKey: string, size: Vector3): Model
	local model = createModelWithBottomRoot(logicalKey, logicalKey)
	local sx, sy, sz = size.X, size.Y, size.Z

	-- Central Dark Slate adjustment spine
	addPart(
		model,
		"CentralSpine",
		Vector3.new(sx * 0.28, sy * 0.34, sz * 0.96),
		CFrame.new(0, sy * 0.17, 0),
		COLOR_DARK_SLATE,
		Enum.Material.Metal
	)
	-- Front (-Z) & rear (+Z) anchor baseplates
	addPart(
		model,
		"FrontAnchor",
		Vector3.new(sx * 0.56, sy * 0.18, sz * 0.16),
		CFrame.new(0, sy * 0.09, -sz * 0.42),
		COLOR_CHARCOAL_METAL,
		Enum.Material.Metal
	)
	addPart(
		model,
		"RearAnchor",
		Vector3.new(sx * 0.48, sy * 0.18, sz * 0.16),
		CFrame.new(0, sy * 0.09, sz * 0.42),
		COLOR_CHARCOAL_METAL,
		Enum.Material.Metal
	)
	-- Twin staggered angled footplates facing local -Z
	local pedals = {
		{ name = "PedalL", x = -sx * 0.33, z = -sz * 0.14 },
		{ name = "PedalR", x = sx * 0.33, z = sz * 0.16 },
	}
	for _, ped in ipairs(pedals) do
		addPart(
			model,
			ped.name .. "_Base",
			Vector3.new(sx * 0.36, sy * 0.22, sz * 0.24),
			CFrame.new(ped.x * 0.72, sy * 0.15, ped.z),
			COLOR_CHARCOAL_METAL,
			Enum.Material.Metal
		)
		addPart(
			model,
			ped.name .. "_Plate",
			Vector3.new(sx * 0.34, sy * 0.85, 0.22),
			CFrame.new(ped.x, sy * 0.55, ped.z) * CFrame.Angles(math.rad(-42), 0, 0),
			COLOR_ORBITAL_WHITE,
			Enum.Material.SmoothPlastic
		)
		addPart(
			model,
			ped.name .. "_Grip",
			Vector3.new(sx * 0.26, sy * 0.64, 0.12),
			CFrame.new(ped.x, sy * 0.58, ped.z - 0.10) * CFrame.Angles(math.rad(-42), 0, 0),
			COLOR_COBALT,
			Enum.Material.SmoothPlastic
		)
	end
	return model
end

local function buildFinishGateArch(logicalKey: string, size: Vector3): Model
	local model = createModelWithBottomRoot(logicalKey, logicalKey)
	local sx, sy, sz = size.X, size.Y, size.Z

	local pillarW = math.max(3.6, sx * 0.095)
	local clearH = sy * 0.78
	local headerH = sy - clearH
	local halfSpan = sx * 0.5 - pillarW * 0.5

	-- Left & Right Dark Slate + Orbital White pylons (wide unobstructed 8-lane hollow opening!)
	for _, side in ipairs({ -1, 1 }) do
		local tag = if side < 0 then "L" else "R"
		addPart(
			model,
			"Plinth_" .. tag,
			Vector3.new(pillarW * 1.15, sy * 0.13, sz * 0.96),
			CFrame.new(side * halfSpan, sy * 0.065, 0),
			COLOR_ORBITAL_WHITE,
			Enum.Material.SmoothPlastic
		)
		addPart(
			model,
			"Pylon_" .. tag,
			Vector3.new(pillarW, sy * 0.92, sz * 0.78),
			CFrame.new(side * halfSpan, sy * 0.46, 0),
			COLOR_DARK_SLATE,
			Enum.Material.Metal
		)
		addPart(
			model,
			"Buttress_" .. tag,
			Vector3.new(pillarW * 0.34, clearH * 0.80, sz * 0.62),
			CFrame.new(side * (halfSpan + pillarW * 0.42), clearH * 0.52, 0),
			COLOR_GOLD,
			Enum.Material.SmoothPlastic
		)
		addPart(
			model,
			"InnerRib_" .. tag,
			Vector3.new(0.45, clearH * 0.85, sz * 0.30),
			CFrame.new(side * (halfSpan - pillarW * 0.52), clearH * 0.48, 0),
			COLOR_GOLD,
			Enum.Material.Neon,
			0.25
		)
	end

	-- Monumental Solar Gold & Dark Slate overhead header crown
	addPart(
		model,
		"HeaderCore",
		Vector3.new(sx - pillarW * 0.6, headerH * 0.82, sz * 0.80),
		CFrame.new(0, clearH + headerH * 0.41, 0),
		COLOR_DARK_SLATE,
		Enum.Material.Metal
	)
	addPart(
		model,
		"HeaderCrownGold",
		Vector3.new(sx * 0.98, headerH * 0.54, sz * 0.92),
		CFrame.new(0, clearH + headerH * 0.72, 0),
		COLOR_GOLD,
		Enum.Material.SmoothPlastic
	)
	-- Central scoreboard housing
	local board = addPart(
		model,
		"ScoreboardHousing",
		Vector3.new(sx * 0.36, headerH * 0.96, sz * 1.0),
		CFrame.new(0, clearH + headerH * 0.52, 0),
		COLOR_ORBITAL_WHITE,
		Enum.Material.SmoothPlastic
	)
	addPart(
		model,
		"InnerSpeedRib",
		Vector3.new(sx - pillarW * 2.0, 0.55, sz * 0.28),
		CFrame.new(0, clearH - 0.20, 0),
		COLOR_CYAN,
		Enum.Material.Neon,
		0.25
	)

	local finishBill = Instance.new("BillboardGui")
	finishBill.Size = UDim2.fromScale(24, 4.4)
	finishBill.StudsOffset = Vector3.new(0, headerH * 0.85, 0)
	finishBill.MaxDistance = 420
	finishBill.Parent = board
	local finishTxt = Instance.new("TextLabel")
	finishTxt.Size = UDim2.fromScale(1, 1)
	finishTxt.BackgroundColor3 = COLOR_DARK_SLATE
	finishTxt.BackgroundTransparency = 0.15
	finishTxt.Font = Enum.Font.GothamBlack
	finishTxt.TextScaled = true
	finishTxt.TextColor3 = COLOR_GOLD
	finishTxt.Text = "FINISH — 100m"
	finishTxt.Parent = finishBill

	return model
end

local function buildTrackSegment(logicalKey: string, size: Vector3, canCollide: boolean): Model
	local model = createModelWithBottomRoot(logicalKey, logicalKey)
	local sx, sy, sz = size.X, size.Y, size.Z
	local curbW = sx * 0.055
	local surfaceW = sx - curbW * 2

	addPart(
		model,
		"SubDeck",
		Vector3.new(sx, sy * 0.72, sz),
		CFrame.new(0, sy * 0.36, 0),
		COLOR_DARK_SLATE,
		Enum.Material.Metal,
		0,
		canCollide
	)
	addPart(
		model,
		"TerracottaSurface",
		Vector3.new(surfaceW, sy * 0.28, sz),
		CFrame.new(0, sy * 0.86, 0),
		COLOR_TERRACOTTA,
		Enum.Material.SmoothPlastic,
		0,
		canCollide
	)
	local laneW = surfaceW / 8
	for i = 0, 8 do
		local xDiv = -surfaceW * 0.5 + i * laneW
		addPart(
			model,
			string.format("LaneLine_%d", i),
			Vector3.new(0.26, 0.08, sz),
			CFrame.new(xDiv, sy + 0.02, 0),
			COLOR_ORBITAL_WHITE,
			Enum.Material.SmoothPlastic
		)
	end
	for _, side in ipairs({ -1, 1 }) do
		local tag = if side < 0 then "L" else "R"
		local cx = side * (sx * 0.5 - curbW * 0.5)
		addPart(
			model,
			"Curb_" .. tag,
			Vector3.new(curbW, sy * 0.44, sz),
			CFrame.new(cx, sy * 0.88, 0),
			COLOR_ORBITAL_WHITE,
			Enum.Material.SmoothPlastic
		)
		addPart(
			model,
			"CurbAccent_" .. tag,
			Vector3.new(curbW * 0.35, sy * 0.16, sz),
			CFrame.new(cx - side * curbW * 0.30, sy * 1.06, 0),
			COLOR_COBALT,
			Enum.Material.SmoothPlastic
		)
	end
	return model
end

local function buildStadiumBleacherKit(logicalKey: string, size: Vector3): Model
	local model = createModelWithBottomRoot(logicalKey, logicalKey)
	local sx, sy, sz = size.X, size.Y, size.Z
	local tiers = 6
	local frontH = sy * 0.18
	local seatingTop = sy * 0.62
	local tierD = (sz * 0.74) / tiers
	local tierRise = (seatingTop - frontH) / tiers

	-- Structural Dark Slate base & front fascia facing local -Z
	addPart(
		model,
		"BleacherBase",
		Vector3.new(sx, frontH, sz * 0.92),
		CFrame.new(0, frontH * 0.5, sz * 0.02),
		COLOR_DARK_SLATE,
		Enum.Material.SmoothPlastic
	)
	addPart(
		model,
		"FrontFascia",
		Vector3.new(sx * 0.98, frontH * 0.65, 0.5),
		CFrame.new(0, frontH * 0.55, -sz * 0.45),
		COLOR_ORBITAL_WHITE,
		Enum.Material.SmoothPlastic
	)
	addPart(
		model,
		"FrontStripe",
		Vector3.new(sx * 0.96, frontH * 0.22, 0.25),
		CFrame.new(0, frontH * 0.55, -sz * 0.48),
		COLOR_COBALT,
		Enum.Material.SmoothPlastic
	)

	-- 6 Ascending Orbital White tiers + Cobalt benches
	for i = 1, tiers do
		local zTier = -sz * 0.36 + (i - 0.5) * tierD
		local topY = frontH + i * tierRise
		local deckH = topY - frontH * 0.45
		addPart(
			model,
			string.format("Tier_%d", i),
			Vector3.new(sx, deckH, tierD * 1.04),
			CFrame.new(0, frontH * 0.45 + deckH * 0.5, zTier),
			COLOR_ORBITAL_WHITE,
			Enum.Material.SmoothPlastic
		)
		addPart(
			model,
			string.format("Bench_%d", i),
			Vector3.new(sx * 0.94, 0.45, tierD * 0.52),
			CFrame.new(0, topY + 0.22, zTier),
			COLOR_COBALT,
			Enum.Material.SmoothPlastic
		)
	end

	-- Rear wall & 5 cantilevered overhead canopy ribs
	addPart(
		model,
		"RearWall",
		Vector3.new(sx, seatingTop + 1.5, 1.4),
		CFrame.new(0, (seatingTop + 1.5) * 0.5, sz * 0.44),
		COLOR_DARK_SLATE,
		Enum.Material.Metal
	)
	for rIdx = 1, 5 do
		local rx = -sx * 0.44 + (rIdx - 1) * (sx * 0.88 / 4)
		addPart(
			model,
			string.format("CanopyCol_%d", rIdx),
			Vector3.new(1.2, sy * 0.88, 1.6),
			CFrame.new(rx, sy * 0.44, sz * 0.44),
			COLOR_DARK_SLATE,
			Enum.Material.Metal
		)
		addPart(
			model,
			string.format("CanopyRib_%d", rIdx),
			Vector3.new(1.0, 1.2, sz * 0.84),
			CFrame.new(rx, sy * 0.90, 0) * CFrame.Angles(math.rad(-10), 0, 0),
			COLOR_COBALT,
			Enum.Material.Metal
		)
	end
	addPart(
		model,
		"CanopyRoof",
		Vector3.new(sx, 0.8, sz * 0.84),
		CFrame.new(0, sy * 0.95, 0) * CFrame.Angles(math.rad(-10), 0, 0),
		COLOR_ORBITAL_WHITE,
		Enum.Material.SmoothPlastic
	)
	return model
end

local function buildOverdriveSonicCone(logicalKey: string, size: Vector3): Model
	local model = createModelWithBottomRoot(logicalKey, logicalKey)
	local sx, sy, sz = size.X, size.Y, size.Z
	local cy = sy * 0.5

	local rings = {
		{ name = "MachNoseRing", r = sx * 0.36, z = -sz * 0.36, col = COLOR_CYAN, trans = 0.32 },
		{ name = "MachMidRing", r = sx * 0.66, z = -sz * 0.06, col = COLOR_CYAN, trans = 0.40 },
		{ name = "MachOuterRing", r = sx * 0.96, z = sz * 0.28, col = COLOR_GOLD, trans = 0.36 },
	}
	for _, r in ipairs(rings) do
		local ringPart = addPart(
			model,
			r.name,
			Vector3.new(sz * 0.14, r.r, r.r),
			CFrame.new(0, cy, r.z) * CFrame.Angles(0, math.rad(90), 0),
			r.col,
			Enum.Material.Neon,
			r.trans,
			false,
			Enum.PartType.Cylinder
		)
		ringPart:SetAttribute("KineticCore", true)
	end
	for fIdx = 0, 3 do
		local ang = math.rad(45 + fIdx * 90)
		addPart(
			model,
			string.format("SonicFin_%d", fIdx + 1),
			Vector3.new(0.28, sx * 0.42, sz * 0.72),
			CFrame.new(math.cos(ang) * sx * 0.34, cy + math.sin(ang) * sy * 0.34, sz * 0.06)
				* CFrame.Angles(0, 0, ang),
			if fIdx % 2 == 0 then COLOR_GOLD else COLOR_CYAN,
			Enum.Material.SmoothPlastic,
			0.22
		)
	end
	return model
end

local function buildStylizedNpcExosuit(
	logicalKey: string,
	size: Vector3,
	primaryColor: Color3,
	opts: SpawnModelOptions?
): Model
	local model = createModelWithBottomRoot(logicalKey, logicalKey)
	local h = size.Y
	local isZephyr = (logicalKey == "char_zephyr_r15")
	local isColossus = (logicalKey == "char_colossus_r15")

	local torsoW = if isColossus then h * 0.29 elseif isZephyr then h * 0.21 else h * 0.24
	local torsoD = if isColossus then h * 0.19 elseif isZephyr then h * 0.14 else h * 0.16
	local limbScale = if isColossus then 1.22 elseif isZephyr then 0.88 else 1.0
	local visorColor = if isColossus then COLOR_CRIMSON else COLOR_CYAN
	local coreColor = if isZephyr then COLOR_CYAN else COLOR_GOLD

	-- Legs & solid watertight running cleats (feet flush at Y = 0)
	local stanceX = torsoW * 0.32
	for _, side in ipairs({ -1, 1 }) do
		local tag = if side < 0 then "L" else "R"
		local lx = side * stanceX
		addPart(
			model,
			"Boot_" .. tag,
			Vector3.new(0.11 * h * limbScale, 0.08 * h, 0.22 * h * limbScale),
			CFrame.new(lx, 0.04 * h, -0.03 * h),
			COLOR_ORBITAL_WHITE,
			Enum.Material.SmoothPlastic
		)
		addPart(
			model,
			"Sole_" .. tag,
			Vector3.new(0.115 * h * limbScale, 0.025 * h, 0.225 * h * limbScale),
			CFrame.new(lx, 0.0125 * h, -0.03 * h),
			primaryColor,
			Enum.Material.SmoothPlastic
		)
		addPart(
			model,
			"LowerLeg_" .. tag,
			Vector3.new(0.095 * h * limbScale, 0.21 * h, 0.105 * h * limbScale),
			CFrame.new(lx, 0.185 * h, 0),
			COLOR_ORBITAL_WHITE,
			Enum.Material.SmoothPlastic
		)
		addPart(
			model,
			"Knee_" .. tag,
			Vector3.new(0.105 * h * limbScale, 0.075 * h, 0.115 * h * limbScale),
			CFrame.new(lx, 0.295 * h, -0.02 * h),
			primaryColor,
			Enum.Material.SmoothPlastic
		)
		addPart(
			model,
			"UpperLeg_" .. tag,
			Vector3.new(0.115 * h * limbScale, 0.21 * h, 0.12 * h * limbScale),
			CFrame.new(lx, 0.415 * h, 0),
			COLOR_ORBITAL_WHITE,
			Enum.Material.SmoothPlastic
		)
		if isColossus then
			addPart(
				model,
				"CalfPiston_" .. tag,
				Vector3.new(0.045 * h, 0.18 * h, 0.045 * h),
				CFrame.new(lx + side * 0.075 * h, 0.19 * h, 0.05 * h),
				COLOR_GOLD,
				Enum.Material.Metal
			)
		end
	end

	-- Pelvis, Waist Belt & Athletic V-Taper Chest Cuirass
	addPart(
		model,
		"LowerTorso",
		Vector3.new(torsoW * 0.88, 0.12 * h, torsoD * 0.90),
		CFrame.new(0, 0.54 * h, 0),
		COLOR_DARK_SLATE,
		Enum.Material.SmoothPlastic
	)
	addPart(
		model,
		"UpperTorso",
		Vector3.new(torsoW, 0.22 * h, torsoD),
		CFrame.new(0, 0.70 * h, 0),
		COLOR_ORBITAL_WHITE,
		Enum.Material.SmoothPlastic
	)
	addPart(
		model,
		"ChestPlateL",
		Vector3.new(torsoW * 0.34, 0.11 * h, torsoD * 0.28),
		CFrame.new(-torsoW * 0.28, 0.72 * h, -torsoD * 0.46),
		primaryColor,
		Enum.Material.SmoothPlastic
	)
	addPart(
		model,
		"ChestPlateR",
		Vector3.new(torsoW * 0.34, 0.11 * h, torsoD * 0.28),
		CFrame.new(torsoW * 0.28, 0.72 * h, -torsoD * 0.46),
		primaryColor,
		Enum.Material.SmoothPlastic
	)
	-- Dedicated KineticCore chest & dorsal spine emitters (tintable by EntityVisualAdapter!)
	local chestCore = addPart(
		model,
		"KineticCore",
		Vector3.new(torsoW * 0.28, 0.08 * h, torsoD * 0.20),
		CFrame.new(0, 0.71 * h, -torsoD * 0.54),
		coreColor,
		Enum.Material.Neon,
		0.15
	)
	chestCore:SetAttribute("KineticCore", true)
	addPart(
		model,
		"DorsalPack",
		Vector3.new(torsoW * 0.62, 0.16 * h, torsoD * 0.55),
		CFrame.new(0, 0.71 * h, torsoD * 0.62),
		COLOR_DARK_SLATE,
		Enum.Material.Metal
	)
	local spineCore = addPart(
		model,
		"KineticCore",
		Vector3.new(torsoW * 0.32, 0.11 * h, 0.08 * h),
		CFrame.new(0, 0.71 * h, torsoD * 0.90),
		coreColor,
		Enum.Material.Neon,
		0.15
	)
	spineCore:SetAttribute("KineticCore", true)

	-- Arms & Pauldrons (Symmetrical A-Pose)
	for _, side in ipairs({ -1, 1 }) do
		local tag = if side < 0 then "L" else "R"
		local shX = side * (torsoW * 0.62)
		addPart(
			model,
			"Pauldron_" .. tag,
			Vector3.new(0.11 * h * limbScale, 0.08 * h * limbScale, 0.12 * h * limbScale),
			CFrame.new(shX, 0.80 * h, 0) * CFrame.Angles(0, 0, side * math.rad(-22)),
			primaryColor,
			Enum.Material.SmoothPlastic
		)
		addPart(
			model,
			"UpperArm_" .. tag,
			Vector3.new(0.08 * h * limbScale, 0.17 * h, 0.08 * h * limbScale),
			CFrame.new(shX + side * 0.05 * h, 0.68 * h, 0)
				* CFrame.Angles(0, 0, side * math.rad(18)),
			COLOR_ORBITAL_WHITE,
			Enum.Material.SmoothPlastic
		)
		addPart(
			model,
			"LowerArm_" .. tag,
			Vector3.new(
				0.075 * h * limbScale * (if isColossus then 1.35 else 1.0),
				0.17 * h,
				0.08 * h * limbScale * (if isColossus then 1.35 else 1.0)
			),
			CFrame.new(shX + side * 0.10 * h, 0.53 * h, -0.02 * h)
				* CFrame.Angles(math.rad(-10), 0, side * math.rad(16)),
			if isColossus then primaryColor else COLOR_ORBITAL_WHITE,
			Enum.Material.SmoothPlastic
		)
		if isZephyr then
			addPart(
				model,
				"AeroFin_" .. tag,
				Vector3.new(0.03 * h, 0.16 * h, 0.12 * h),
				CFrame.new(shX * 0.85, 0.82 * h, torsoD * 0.72)
					* CFrame.Angles(math.rad(36), side * math.rad(18), 0),
				COLOR_CYAN,
				Enum.Material.SmoothPlastic
			)
		end
	end

	-- Distinct Neck + Helmet + Emissive Visor facing local -Z
	addPart(
		model,
		"Neck",
		Vector3.new(0.075 * h, 0.06 * h, 0.075 * h),
		CFrame.new(0, 0.835 * h, 0),
		COLOR_DARK_SLATE,
		Enum.Material.SmoothPlastic
	)
	addPart(
		model,
		"Helmet",
		Vector3.new(0.16 * h, 0.155 * h, 0.17 * h),
		CFrame.new(0, 0.922 * h, 0),
		COLOR_ORBITAL_WHITE,
		Enum.Material.SmoothPlastic
	)
	addPart(
		model,
		"HelmetCrest",
		Vector3.new(0.045 * h, 0.045 * h, 0.16 * h),
		CFrame.new(0, 1.00 * h, 0.01 * h),
		primaryColor,
		Enum.Material.SmoothPlastic
	)
	addPart(
		model,
		"VisorBezel",
		Vector3.new(0.168 * h, 0.065 * h, 0.06 * h),
		CFrame.new(0, 0.925 * h, -0.072 * h),
		COLOR_DARK_SLATE,
		Enum.Material.SmoothPlastic
	)
	addPart(
		model,
		"Visor",
		Vector3.new(0.156 * h, 0.042 * h, 0.03 * h),
		CFrame.new(0, 0.925 * h, -0.095 * h),
		visorColor,
		Enum.Material.Neon,
		0.12
	)

	-- Optional subtle overhead AI Bot label
	if opts and opts.isBot and opts.displayName then
		local headRef = model:FindFirstChild("Helmet")
		if headRef and headRef:IsA("BasePart") then
			local bill = Instance.new("BillboardGui")
			bill.Name = "BotNameTag"
			bill.Size = UDim2.fromScale(6.5, 1.5)
			bill.StudsOffset = Vector3.new(0, 1.5, 0)
			bill.MaxDistance = 95
			bill.AlwaysOnTop = false
			bill.Parent = headRef

			local lbl = Instance.new("TextLabel")
			lbl.Size = UDim2.fromScale(1, 1)
			lbl.BackgroundColor3 = COLOR_DARK_SLATE
			lbl.BackgroundTransparency = 0.25
			lbl.Font = Enum.Font.GothamBold
			lbl.TextScaled = true
			lbl.TextColor3 = Color3.fromRGB(185, 220, 255)
			lbl.Text = "AI • " .. opts.displayName
			lbl.Parent = bill
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0, 6)
			corner.Parent = lbl
		end
	end

	return model
end

function AssetTemplateResolver.SpawnModel(logicalKey: string, opts: SpawnModelOptions?): Model
	local templatesFolder = AssetTemplateResolver.EnsureTemplatesFolder()
	local canCollide = (opts ~= nil and opts.canCollide == true)

	-- Priority 1: Hot-Swap Production Template inside ServerStorage.AssetTemplates/<logicalKey>
	local seasonal = WorldTheme.FindProp(logicalKey)
	local imported = seasonal or templatesFolder:FindFirstChild(logicalKey)
	if imported and imported.Archivable and (imported:IsA("Model") or imported:IsA("BasePart")) then
		local model: Model
		if imported:IsA("Model") then
			model = imported:Clone()
		else
			model = Instance.new("Model")
			model.Name = logicalKey
			local partClone = imported:Clone()
			if partClone:IsA("BasePart") then
				partClone.Parent = model
				model.PrimaryPart = partClone
			end
		end
		for _, desc in ipairs(model:GetDescendants()) do
			if desc:IsA("BasePart") then
				desc.Anchored = true
				if seasonal then
					desc.CanCollide = false
					desc.CanTouch = false
					desc.CanQuery = false
				else
					desc.CanCollide = canCollide
				end
				if desc.Name == "KineticCore" then
					desc:SetAttribute("KineticCore", true)
				end
			end
		end
		model:SetAttribute("LogicalKey", logicalKey)
		model:SetAttribute("AssetSource", "AssetTemplates")
		if model:GetAttribute("BottomPivot") == nil then
			model:SetAttribute("BottomPivot", logicalKey ~= "prop_overdrive_sonic_cone_vfx")
		end
		return model
	end

	-- Priority 2: Eye-Comfortable Stylized Multi-Part Prototype Fallback (exact AssetRegistry dimensions)
	local spec = AssetRegistry.GetModelSpec(logicalKey)
	local size = Vector3.new(spec.sizeStuds.x, spec.sizeStuds.y, spec.sizeStuds.z)
	local baseColor = if opts and opts.colorOverride
		then opts.colorOverride
		else Color3.fromRGB(spec.colorRgb[1], spec.colorRgb[2], spec.colorRgb[3])

	local model: Model
	if logicalKey == "prop_maglev_express_head" then
		model = buildMaglevExpressHead(logicalKey, size)
	elseif logicalKey == "prop_starting_block" then
		model = buildStartingBlock(logicalKey, size)
	elseif logicalKey == "prop_finish_gate_arch" then
		model = buildFinishGateArch(logicalKey, size)
	elseif logicalKey == "arena_sprint_track_segment" then
		model = buildTrackSegment(logicalKey, size, canCollide)
	elseif logicalKey == "prop_stadium_bleacher_kit" then
		model = buildStadiumBleacherKit(logicalKey, size)
	elseif logicalKey == "prop_overdrive_sonic_cone_vfx" then
		model = buildOverdriveSonicCone(logicalKey, size)
	elseif
		logicalKey == "char_vanguard_r15"
		or logicalKey == "char_zephyr_r15"
		or logicalKey == "char_colossus_r15"
	then
		model = buildStylizedNpcExosuit(logicalKey, size, baseColor, opts)
	else
		-- Generic fallback for any future factory model key
		model = createModelWithBottomRoot(logicalKey, logicalKey)
		addPart(
			model,
			"Body",
			size,
			CFrame.new(0, size.Y * 0.5, 0),
			baseColor,
			Enum.Material.SmoothPlastic,
			0,
			canCollide
		)
	end

	model:SetAttribute("AssetSource", "StylizedPrototype")
	return model
end

return AssetTemplateResolver
