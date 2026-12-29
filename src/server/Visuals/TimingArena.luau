--!strict
local Shared = game:GetService("ReplicatedStorage").Shared
local profile = require(Shared.Profiles.ActiveProfile)
local types = require(Shared.Types.GameTypes)
local Trial = require(Shared.MathCore.TimingTrial)
local visual = require(Shared.Visuals.EntityVisualAdapter)
local rigs = require(script.Parent.PlayerAvatarRigFactory)
local theme = require(script.Parent.WorldTheme)
local themeVisual = require(script.Parent.ThemeVisual)
local Arena = {}
export type View = { rig: Model, x: number, targets: { Part }, last: string, gate: number }
local function part(parent: Instance, name: string, size: Vector3, at: Vector3, color: Color3): Part
	local block = Instance.new("Part")
	block.Name = name
	block.Anchored = true
	block.CanCollide = false
	block.CanQuery = false
	block.CanTouch = false
	block.Size = size
	block.Position = at
	block.Material = Enum.Material.SmoothPlastic
	block.Color = color
	block.Parent = parent
	return block
end
function Arena.Build(parent: Folder, p: Trial.Params, range: boolean)
	local length = if range then 32 else (p.count + 1) * p.gateSpacing
	local width = types.MAX_LANES * p.laneSpacing
	local backdrop =
		themeVisual(if range then "arena_range_backdrop" else "arena_hurdles_backdrop", 160)
	if backdrop then
		backdrop:PivotTo(CFrame.new(0, 0, length + 15))
		backdrop.Parent = parent
	end
	part(
		parent,
		"Deck",
		Vector3.new(width, 1, length + 26),
		Vector3.new(0, -0.5, length / 2),
		theme.Deck
	)
	for i = 0, types.MAX_LANES do
		part(
			parent,
			"Line",
			Vector3.new(0.16, 0.03, length + 20),
			Vector3.new((i - types.MAX_LANES / 2) * p.laneSpacing, 0, length / 2),
			theme.Trim
		)
	end
	if not range then
		part(
			parent,
			"Finish",
			Vector3.new(width, 0.05, 1),
			Vector3.new(0, 0, length),
			Color3.new(1, 1, 1)
		)
	end
end
function Arena.Lane(parent: Folder, entry: types.LaneRosterEntry, s: Trial.State): View
	local x = (entry.laneIndex - (types.MAX_LANES + 1) / 2) * s.p.laneSpacing
	local color = "#40CFFF"
	for _, a in profile.archetypes do
		if a.id == entry.archetypeId then
			color = a.accentHex
			break
		end
	end
	local key = if entry.archetypeId == "archetype_agile_sprinter"
		then "char_zephyr_r15"
		elseif entry.archetypeId == "archetype_heavy_titan" then "char_colossus_r15"
		else "char_vanguard_r15"
	local player = if entry.userId
		then game:GetService("Players"):GetPlayerByUserId(entry.userId)
		else nil
	local rig = rigs.CreateRunnerModel(
		player,
		color,
		entry.displayName,
		entry.isBot,
		key,
		entry.avatarDisplayMode,
		entry.equippedCompanionId
	)
	rig.Name = "LaneRunner_" .. entry.laneIndex
	rig:SetAttribute("LaneIndex", entry.laneIndex)
	rig:SetAttribute("IsBot", entry.isBot)
	rig:SetAttribute("DisplayName", entry.displayName)
	rig:SetAttribute("ArchetypeId", entry.archetypeId)
	rig:SetAttribute("ArchetypeAccentHex", color)
	rig.Parent = parent
	visual.SetWorldPose(rig, Vector3.new(x, 0, 0), math.pi)
	local targets: { Part } = {}
	if s.range then
		part(
			parent,
			"RangeWall",
			Vector3.new(s.p.laneSpacing - 0.3, 12, 0.5),
			Vector3.new(x, 6, 16),
			theme.Deck
		)
		for i = 1, 2 do
			local board = part(
				parent,
				"Target",
				Vector3.new(0.45, 4.6, 4.6),
				Vector3.new(x + (if i == 1 then 3.2 else -3.2), 6, 15),
				theme.Trim
			)
			board.Shape = Enum.PartType.Cylinder
			board.Orientation = Vector3.new(0, 90, 0)
			targets[i] = board
		end
	else
		for i = 1, s.p.count do
			local z = i * s.p.gateSpacing
			local w = s.p.laneSpacing * 0.72
			targets[i] = part(
				parent,
				"Hurdle",
				Vector3.new(w, 0.42, 0.4),
				Vector3.new(x, 2.1, z),
				theme.Track
			)
			for _, side in { -1, 1 } do
				part(
					parent,
					"Post",
					Vector3.new(0.25, 2, 0.3),
					Vector3.new(x + side * w * 0.48, 1, z),
					theme.Trim
				)
			end
		end
	end
	return { rig = rig, x = x, targets = targets, last = "", gate = 0 }
end
local gold = Color3.fromRGB(255, 206, 34)
local red = Color3.fromRGB(255, 49, 78)
local green = Color3.fromRGB(24, 255, 156)
function Arena.Update(view: View, s: Trial.State, t: number)
	local cue = Trial.Cue(s, t)
	if not s.range then
		local u = math.clamp((t - s.jump) / (2 * s.p.jumpLead), 0, 1)
		local z = Trial.Progress(s, t) * (s.p.count + 1) * s.p.gateSpacing
		visual.SetWorldPose(view.rig, Vector3.new(view.x, 16 * u * (1 - u), z), math.pi)
	end
	if view.last == cue and view.gate == s.index then
		return
	end
	if not s.range and view.gate ~= s.index then
		local previous = view.targets[view.gate]
		if previous then
			previous.Material = Enum.Material.SmoothPlastic
			previous.Color = theme.Track
		end
	end
	view.last = cue
	view.gate = s.index
	local rig = view.rig
	rig:SetAttribute("TrialCue", cue)
	rig:SetAttribute("TrialIndex", math.min(s.index, s.p.count))
	rig:SetAttribute("TrialCount", s.p.count)
	rig:SetAttribute("TrialWindow", s.p.window)
	rig:SetAttribute("TrialReceipt", Trial.Receipt(s))
	rig:SetAttribute("TrialValue", if s.range then s.points else math.round(s.penalty * 100))
	rig:SetAttribute(
		"TrialDeadline",
		workspace:GetServerTimeNow() + s.at - t + (if s.range then s.p.window else -s.p.jumpLead)
	)
	if s.range then
		local rangeSuccess = s.feedback == "PERFECT" or s.feedback == "HIT" or s.feedback == "SAFE"
		for i, board in view.targets do
			local active = cue == (if i == 1 then "LEFT" else "RIGHT")
			board.Material = if active or cue == "HOLD"
				then Enum.Material.Neon
				else Enum.Material.SmoothPlastic
			board.Color = if cue == "HOLD"
				then red
				elseif active then gold
				elseif cue == "LOCK" then (if rangeSuccess then green else red)
				elseif cue == "READY" and s.feedback == "SAFE" then green
				else theme.Trim
		end
	else
		local bar = view.targets[s.index]
		if bar then
			bar.Material = if cue == "JUMP" or cue == "LOCK"
				then Enum.Material.Neon
				else Enum.Material.SmoothPlastic
			bar.Color = if cue == "JUMP"
				then gold
				elseif cue == "LOCK" then (if s.resolved then green else red)
				else theme.Track
		end
	end
end
return Arena
