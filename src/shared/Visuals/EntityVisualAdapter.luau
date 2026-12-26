--!strict
-- Universal Polymorphic Visual Entity Adapter (BasePart & Model Abstraction)
-- Reusable across any Roblox Game Factory title so Greybox BaseParts, Native R15 Humanoid Avatars,
-- and production multi-mesh Models share identical grounding, orientation, transform, bounding,
-- KineticCore color-accent, and afterimage-proxy calls with zero consumer rewrites.

local EntityVisualAdapter = {}

function EntityVisualAdapter.IsVisualEntity(inst: Instance?): boolean
	if inst == nil then
		return false
	end
	return inst:IsA("BasePart") or inst:IsA("Model")
end

function EntityVisualAdapter.GetWorldCFrame(entity: Instance): CFrame
	if entity:IsA("BasePart") then
		return entity.CFrame
	elseif entity:IsA("Model") then
		return entity:GetPivot()
	end
	return CFrame.identity
end

function EntityVisualAdapter.GetWorldPosition(entity: Instance): Vector3
	return EntityVisualAdapter.GetWorldCFrame(entity).Position
end

function EntityVisualAdapter.GetBoundingSize(entity: Instance): Vector3
	if entity:IsA("BasePart") then
		return entity.Size
	elseif entity:IsA("Model") then
		local cached = entity:GetAttribute("_CachedBoundingSize")
		if typeof(cached) == "Vector3" then
			return cached
		end
		local _, size = entity:GetBoundingBox()
		if size.Magnitude > 0.01 then
			entity:SetAttribute("_CachedBoundingSize", size)
		end
		return size
	end
	return Vector3.new(2, 5, 2)
end

-- Computes the exact vertical offset (in studs) from ground Y to the entity's pivot/CFrame origin
-- so feet or baseplates always sit flush on groundPos.Y with zero floating or sinking.
function EntityVisualAdapter.GetGroundOffsetY(entity: Instance): number
	if entity:IsA("Model") then
		if entity:GetAttribute("BottomPivot") == true then
			return 0
		end
		local cached = entity:GetAttribute("_CachedGroundOffsetY")
		if type(cached) == "number" then
			return cached
		end
		local hum = entity:FindFirstChildOfClass("Humanoid")
		local hrp = entity:FindFirstChild("HumanoidRootPart")
		if hum and hrp and hrp:IsA("BasePart") then
			if hum.HipHeight > 0.05 then
				local offset = hum.HipHeight + hrp.Size.Y * 0.5
				entity:SetAttribute("_CachedGroundOffsetY", offset)
				return offset
			end
		end
		local pivotY = entity:GetPivot().Position.Y
		local bbCf, bbSize = entity:GetBoundingBox()
		local bottomY = bbCf.Position.Y - bbSize.Y * 0.5
		local computed = math.max(0, pivotY - bottomY)
		if computed > 0 then
			entity:SetAttribute("_CachedGroundOffsetY", computed)
		end
		return computed
	end
	return EntityVisualAdapter.GetBoundingSize(entity).Y * 0.5
end

function EntityVisualAdapter.SetWorldCFrame(entity: Instance, cf: CFrame)
	if entity:IsA("BasePart") then
		entity.CFrame = cf
	elseif entity:IsA("Model") then
		entity:PivotTo(cf)
	end
end

-- Places any BasePart or Model so its feet/base rest flush on groundPos.Y facing yawRad.
function EntityVisualAdapter.SetWorldPose(entity: Instance, groundPos: Vector3, yawRad: number?)
	local offsetY = EntityVisualAdapter.GetGroundOffsetY(entity)
	local cf = CFrame.new(groundPos.X, groundPos.Y + offsetY, groundPos.Z)
		* CFrame.Angles(0, yawRad or 0, 0)
	EntityVisualAdapter.SetWorldCFrame(entity, cf)
end

-- Colors a raw single-part Greybox BasePart directly, OR for Models colors ONLY descendants explicitly
-- tagged with attribute `KineticCore == true` or named `"KineticCore"`.
-- NEVER overwrites a player's native Roblox R15 avatar skin/clothing or authored PBR body parts!
function EntityVisualAdapter.SetVisualColor(entity: Instance, color: Color3)
	if entity:IsA("BasePart") then
		entity.Color = color
		return
	end
	if entity:IsA("Model") then
		for _, desc in ipairs(entity:GetDescendants()) do
			if
				desc:IsA("BasePart")
				and (desc:GetAttribute("KineticCore") == true or desc.Name == "KineticCore")
			then
				desc.Color = color
			end
		end
	end
end

function EntityVisualAdapter.CreateAfterimageProxy(
	entity: Instance,
	color: Color3,
	transparency: number,
	parent: Instance
): BasePart
	local ghost = Instance.new("Part")
	ghost.Name = "AfterimageClone"
	ghost.Anchored = true
	ghost.CanCollide = false
	ghost.CastShadow = false
	ghost.Material = Enum.Material.Neon
	ghost.Color = color
	ghost.Transparency = transparency
	ghost.Size = EntityVisualAdapter.GetBoundingSize(entity)
	ghost.CFrame = EntityVisualAdapter.GetWorldCFrame(entity)
	ghost.Parent = parent
	return ghost
end

return EntityVisualAdapter
