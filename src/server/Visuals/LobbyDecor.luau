--!strict
-- Visual-only templates use a bottom pivot. Preserve the greybox as the physics owner.
local profile = require(game:GetService("ReplicatedStorage").Shared.Profiles.ActiveProfile)
local themeVisual = require(script.Parent.ThemeVisual)
return function(hub: Instance, origin: CFrame)
	for _, slot in profile.worldThemes.lobbySlots do
		local anchor = hub:FindFirstChild(slot.anchor)
		local frame = origin
		if slot.anchor ~= "LobbyOrigin" then
			if not anchor or not anchor:IsA("BasePart") then
				continue
			end
			frame = anchor.CFrame * CFrame.new(0, -anchor.Size.Y / 2, 0)
		end
		local model = themeVisual(slot.key, slot.maxParts)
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
