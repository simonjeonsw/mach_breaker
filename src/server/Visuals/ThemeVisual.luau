--!strict
-- Copy an optional, visual-only model. Never replace gameplay hitboxes.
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
return function(key: string, limit: number): Model?
	local base = storage:FindFirstChild("AssetTemplates")
	return cloneVisual(theme.FindProp(key), limit)
		or cloneVisual(if base then base:FindFirstChild(key) else nil, limit)
end
