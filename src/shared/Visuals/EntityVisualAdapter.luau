--!strict
-- Universal Polymorphic Visual Entity Adapter (BasePart & Model Abstraction)
-- Reusable across any Roblox Game Factory title so Greybox BaseParts and production R15/multi-mesh Models
-- share identical transform, bounding, color-accent, and afterimage-proxy calls with zero consumer rewrites.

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
		local _, size = entity:GetBoundingBox()
		return size
	end
	return Vector3.new(2, 5, 2)
end

function EntityVisualAdapter.SetWorldCFrame(entity: Instance, cf: CFrame)
	if entity:IsA("BasePart") then
		entity.CFrame = cf
	elseif entity:IsA("Model") then
		entity:PivotTo(cf)
	end
end

-- Colors a raw Greybox BasePart directly, OR for production Models colors only descendants tagged with
-- attribute `KineticCore == true` or named `"KineticCore"` (falling back to PrimaryPart if none tagged)
-- so authored PBR character skins/textures are never overwritten.
function EntityVisualAdapter.SetVisualColor(entity: Instance, color: Color3)
	if entity:IsA("BasePart") then
		entity.Color = color
		return
	end
	if entity:IsA("Model") then
		local coloredAny = false
		for _, desc in ipairs(entity:GetDescendants()) do
			if
				desc:IsA("BasePart")
				and (desc:GetAttribute("KineticCore") == true or desc.Name == "KineticCore")
			then
				desc.Color = color
				coloredAny = true
			end
		end
		if not coloredAny and entity.PrimaryPart then
			entity.PrimaryPart.Color = color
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
