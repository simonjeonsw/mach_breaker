--!strict
-- Execute once on an idle Studio Play Solo Client with phone emulation enabled.
local run = game:GetService("RunService")
assert(run:IsStudio() and run:IsClient(), "Studio client required")
assert(game:GetService("UserInputService").TouchEnabled, "Select a touchscreen device")
local player = game:GetService("Players").LocalPlayer
local gui = player.PlayerGui
local storage = game:GetService("ReplicatedStorage")
local janitor = require(storage.Packages.Janitor).new()
local adapter = require(player.PlayerScripts.Client.Input.InputAdapter).new()
local function remote(name: string): RemoteEvent
	return assert(storage:FindFirstChild("Rem_" .. name, true), name) :: RemoteEvent
end
local function visible(node: Instance?): boolean
	while node and node ~= gui do
		if node:IsA("GuiObject") and not node.Visible then
			return false
		end
		if node:IsA("ScreenGui") and not node.Enabled then
			return false
		end
		node = node.Parent
	end
	return node == gui
end
assert(visible(gui:FindFirstChild("FriendlyCup", true)), "Wait for an unqueued lobby")
local output = Instance.new("Folder")
output.Name = "MobileSprintQA"
assert(not gui:FindFirstChild(output.Name), "Run once per session")
output.Parent = gui
local function save(key: string, value: any)
	output:SetAttribute(key, game:GetService("HttpService"):JSONEncode(value))
end
local function audit(key: string)
	local size = workspace.CurrentCamera.ViewportSize
	local controls: { GuiObject } = {}
	local issues = {}
	for _, widget in gui:GetDescendants() do
		if not visible(widget) then
			continue
		end
		if (widget:IsA("TextButton") or widget:IsA("TextLabel")) and not widget.TextFits then
			table.insert(issues, "clip " .. widget.Name)
		end
		if not (widget:IsA("GuiButton") or widget:IsA("TextBox")) then
			continue
		end
		local a = widget.AbsolutePosition
		local b = a + widget.AbsoluteSize
		if a.X < -1 or a.Y < -1 or b.X > size.X + 1 or b.Y > size.Y + 1 then
			table.insert(issues, "bounds " .. widget.Name)
		end
		for _, other in controls do
			local c = other.AbsolutePosition
			local d = c + other.AbsoluteSize
			if
				math.min(b.X, d.X) - math.max(a.X, c.X) >= 2
				and math.min(b.Y, d.Y) - math.max(a.Y, c.Y) >= 2
			then
				table.insert(issues, widget.Name .. "/" .. other.Name)
			end
		end
		table.insert(controls, widget)
	end
	if key == "ACTIVE" or key == "JUDGING" then
		for _, kind in { Enum.CoreGuiType.Chat, Enum.CoreGuiType.PlayerList } do
			if game.StarterGui:GetCoreGuiEnabled(kind) == (key == "ACTIVE") then
				table.insert(issues, kind.Name)
			end
		end
	end
	local label = gui:FindFirstChild("PhaseLabel", true)
	save(
		key,
		{ tostring(size), #controls, table.concat(issues, ","), if label then label.Text else "" }
	)
end
adapter:Init(remote("MashPulse"), function() end)
janitor:Add(adapter, "Destroy")
local phase = "LOBBY"
local function measure()
	local samples = {}
	local elapsed = 0
	for _ = 1, 210 do
		if phase ~= "ACTIVE" then
			save("perf", { error = "incomplete frame sample" })
			return
		end
		local dt = run.RenderStepped:Wait()
		elapsed += dt
		table.insert(samples, dt)
	end
	table.sort(samples)
	save("perf", {
		fps = math.floor(210 / elapsed + 0.5),
		p95ms = math.ceil(samples[200] * 1000),
		worstMs = math.ceil(samples[210] * 1000),
	})
	audit("midrace")
end
janitor:Add(remote("StateSync").OnClientEvent:Connect(function(state: any)
	local nextPhase = state.phase
	if nextPhase == phase then
		return
	end
	phase = nextPhase
	task.delay(0.6, function()
		if phase == nextPhase then
			audit(nextPhase)
		end
	end)
	if phase == "GO_LAUNCH" then
		adapter:SetRaceActive(true)
		for i = 1, 135 do
			if phase ~= "GO_LAUNCH" and phase ~= "ACTIVE" then
				break
			end
			adapter:EmitDirectionalPulse(if i % 2 == 1 then "LEFT" else "RIGHT")
			task.wait(0.102)
		end
	elseif phase == "ACTIVE" then
		task.spawn(measure)
	elseif phase == "BRAKE_COAST" then
		adapter:SetRaceActive(false)
	elseif phase == "LOBBY" then
		janitor:Cleanup()
	end
end))
audit("initial")
remote("QueueAction"):FireServer({
	action = "join",
	modeId = "CASUAL_HEAT",
	eventId = "slice_01_turbo_sprint",
})
task.delay(1, function()
	audit("queue")
end)
return "Read game.Players.LocalPlayer.PlayerGui.MobileSprintQA:GetAttributes() after LOBBY"
