--!strict
-- Native Roblox R15 User Avatar Runner Rig Factory (Human Native R15 vs. AI Bot Exosuit Separation)
-- Spawns a lag-free, physics-jitter-free clone of the player's own Roblox R15 avatar for racing lanes
-- with welded eye-comfortable KineticCore waist/foot halo and standard/custom R15 Run & Idle animation IDs.
-- AI Bots spawn stylized futuristic exosuit NPC models via AssetTemplateResolver so humans vs. AI read clearly.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local AssetTemplateResolver = require(script.Parent.AssetTemplateResolver)

local PlayerAvatarRigFactory = {}

local function parseHexColor(hex: string, fallback: Color3): Color3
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

local function extractAnimIdsFromCharacter(character: Model?): (string, string)
	local runId = ActiveProfile.visualsAndTraining.defaultRunAnimId
	local idleId = ActiveProfile.visualsAndTraining.defaultIdleAnimId
	if not character then
		return runId, idleId
	end
	local animate = character:FindFirstChild("Animate")
	if not animate then
		return runId, idleId
	end
	local runVal = animate:FindFirstChild("run")
	if runVal then
		local runAnim = runVal:FindFirstChildOfClass("Animation")
		if runAnim and #runAnim.AnimationId > 0 then
			runId = runAnim.AnimationId
		end
	end
	local idleVal = animate:FindFirstChild("idle")
	if idleVal then
		local idleAnim = idleVal:FindFirstChildOfClass("Animation")
		if idleAnim and #idleAnim.AnimationId > 0 then
			idleId = idleAnim.AnimationId
		end
	end
	return runId, idleId
end

local function clonePlayerCharacterSafely(player: Player): Model?
	local char = player.Character
	if char then
		local hrp = char:FindFirstChild("HumanoidRootPart")
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hrp and hrp:IsA("BasePart") and hum then
			local prevArchivable = char.Archivable
			char.Archivable = true
			local ok, cloned = pcall(function()
				return char:Clone()
			end)
			char.Archivable = prevArchivable
			if ok and cloned and cloned:IsA("Model") then
				return cloned
			end
		end
	end

	-- Fallback: load official Roblox user avatar model when UserId > 0 (published/online Studio)
	if player.UserId > 0 then
		local ok, created = pcall(function()
			return Players:CreateHumanoidModelFromUserId(player.UserId)
		end)
		if ok and created and created:IsA("Model") then
			return created
		end
	end

	return nil
end

local function sanitizeAndConfigureNativeAvatar(
	rig: Model,
	accentColor: Color3,
	runAnimId: string,
	idleAnimId: string
): Model
	-- Strip gameplay-interfering scripts, forcefields, tools, and sounds from the visual clone
	for _, desc in ipairs(rig:GetDescendants()) do
		if
			desc:IsA("BaseScript")
			or desc:IsA("ForceField")
			or desc:IsA("Sound")
			or desc:IsA("Tool")
		then
			desc:Destroy()
		end
	end

	local hrp = rig:FindFirstChild("HumanoidRootPart")
	local hum = rig:FindFirstChildOfClass("Humanoid")
	if hrp and hrp:IsA("BasePart") then
		rig.PrimaryPart = hrp
		rig.WorldPivot = hrp.CFrame
	end

	if hum then
		hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		hum.PlatformStand = false
		hum.AutoRotate = false
		pcall(function()
			hum.EvaluateStateMachine = false
		end)
		if not hum:FindFirstChildOfClass("Animator") then
			local animator = Instance.new("Animator")
			animator.Parent = hum
		end
	end

	-- Anchor ONLY HumanoidRootPart so all Motor6D limb joints animate smoothly at 60fps on the client!
	for _, desc in ipairs(rig:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.CanCollide = false
			desc.CanTouch = false
			desc.CanQuery = false
			desc.Anchored = (desc == hrp)
		end
	end

	-- Attach subtle, eye-comfortable diegetic KineticCore Waist/Foot Halo welded to HumanoidRootPart
	-- so VfxManager shows speed/Overdrive state WITHOUT ever recoloring the player's own avatar!
	if hrp and hrp:IsA("BasePart") then
		local halo = Instance.new("Part")
		halo.Name = "KineticCore"
		halo.Shape = Enum.PartType.Cylinder
		halo.Size = Vector3.new(0.18, 2.75, 2.75)
		halo.Material = Enum.Material.Neon
		halo.Color = accentColor
		halo.Transparency = 0.45
		halo.CanCollide = false
		halo.CanTouch = false
		halo.CanQuery = false
		halo.CastShadow = false
		halo.Massless = true
		halo.Anchored = false
		halo:SetAttribute("KineticCore", true)
		local footDrop = if hum and hum.HipHeight > 0.05
			then -(hum.HipHeight + hrp.Size.Y * 0.5 - 0.16)
			else -2.2
		halo.CFrame = hrp.CFrame * CFrame.new(0, footDrop, 0) * CFrame.Angles(0, 0, math.rad(90))
		halo.Parent = rig

		local weld = Instance.new("WeldConstraint")
		weld.Name = "KineticCoreHaloWeld"
		weld.Part0 = hrp
		weld.Part1 = halo
		weld.Parent = halo
	end

	rig:SetAttribute("IsNativeAvatar", true)
	rig:SetAttribute("IsBot", false)
	rig:SetAttribute("RunAnimId", runAnimId)
	rig:SetAttribute("IdleAnimId", idleAnimId)
	return rig
end

function PlayerAvatarRigFactory.CreateRunnerModel(
	player: Player?,
	archetypeHex: string,
	displayName: string,
	isBot: boolean,
	npcLogicalKey: string,
	avatarDisplayMode: ("NATIVE_AVATAR" | "CHARACTER_SKIN")?,
	equippedCompanionId: string?
): Model
	local accentColor = parseHexColor(archetypeHex, Color3.fromRGB(0, 102, 255))
	local resolvedMode = if avatarDisplayMode == "CHARACTER_SKIN"
		then "CHARACTER_SKIN"
		else "NATIVE_AVATAR"

	local model: Model
	-- Human Player Default: Native Roblox R15 User Avatar (unless explicitly toggled to CHARACTER_SKIN)
	if not isBot and player ~= nil and resolvedMode == "NATIVE_AVATAR" then
		local runAnimId, idleAnimId = extractAnimIdsFromCharacter(player.Character)
		local nativeClone = clonePlayerCharacterSafely(player)
		if nativeClone then
			model =
				sanitizeAndConfigureNativeAvatar(nativeClone, accentColor, runAnimId, idleAnimId)
			model:SetAttribute("AvatarDisplayMode", "NATIVE_AVATAR")
		else
			model = AssetTemplateResolver.SpawnModel(npcLogicalKey, {
				colorOverride = accentColor,
				displayName = displayName,
				isBot = false,
				canCollide = false,
			})
			model:SetAttribute("IsNativeAvatar", false)
			model:SetAttribute("IsBot", false)
			model:SetAttribute("AvatarDisplayMode", "CHARACTER_SKIN")
		end
	else
		-- Human CHARACTER_SKIN OR AI Bot: Stylized Futuristic Exosuit (respects ServerStorage.AssetTemplates hot-swap!)
		local isBotFlag: boolean = isBot == true
		model = AssetTemplateResolver.SpawnModel(npcLogicalKey, {
			colorOverride = if isBotFlag then nil else accentColor,
			displayName = displayName,
			isBot = isBotFlag,
			canCollide = false,
		})
		model:SetAttribute("IsNativeAvatar", false)
		model:SetAttribute("IsBot", isBotFlag)
		model:SetAttribute("AvatarDisplayMode", if isBotFlag then "AI_BOT" else resolvedMode)
	end

	if not isBot and type(equippedCompanionId) == "string" and #equippedCompanionId > 0 then
		model:SetAttribute("CompanionArchetypeId", equippedCompanionId)
	end

	return model
end

return PlayerAvatarRigFactory
