--!strict
-- Visual-only templates use a bottom pivot. Preserve the greybox as the physics owner.
local profile = require(game:GetService("ReplicatedStorage").Shared.Profiles.ActiveProfile)
local storage = game:GetService("ServerStorage")
local theme = require(script.Parent.WorldTheme)
local function cloneVisual(source: Instance?, limit: number): Model?
	if not source or not source:IsA("Model") or not source.Archivable then
		return nil
	end
	local model = source:Clone()
	local parts = 0
	local visible = false
	for _, child in model:GetDescendants() do
		if
			child:IsA("LuaSourceContainer")
			or child:IsA("ProximityPrompt")
			or child:IsA("ClickDetector")
			or child:IsA("SpawnLocation")
		then
			model:Destroy()
			return nil
		elseif child:IsA("BasePart") then
			parts += 1
			if parts > limit then
				model:Destroy()
				return nil
			end
			child.Anchored = true
			child.CanCollide = false
			child.CanTouch = false
			child.CanQuery = false
			if child.Transparency < 1 then
				visible = true
			end
		end
	end
	if not visible then
		model:Destroy()
		return nil
	end
	return model
end
return function(hub: Instance, origin: CFrame)
	local base = storage:FindFirstChild("AssetTemplates")
	for _, slot in profile.worldThemes.lobbySlots do
		local anchor = hub:FindFirstChild(slot.anchor)
		local frame = origin
		if slot.anchor ~= "LobbyOrigin" then
			if not anchor or not anchor:IsA("BasePart") then
				continue
			end
			frame = anchor.CFrame * CFrame.new(0, -anchor.Size.Y / 2, 0)
		end
		local model = cloneVisual(theme.FindProp(slot.key), slot.maxParts)
			or cloneVisual(if base then base:FindFirstChild(slot.key) else nil, slot.maxParts)
		if not model then
			continue
		end
		local delta = slot.offset
		model:ScaleTo(model:GetScale() * slot.scale)
		model:PivotTo(
			frame
				* CFrame.new(delta[1], delta[2], delta[3])
				* CFrame.Angles(0, math.rad(slot.yaw), 0)
		)
		model:SetAttribute("LogicalKey", slot.key)
		model.Parent = hub
		if slot.anchor ~= "LobbyOrigin" and anchor and anchor:IsA("BasePart") then
			anchor.Transparency = 1
		end
	end
end
