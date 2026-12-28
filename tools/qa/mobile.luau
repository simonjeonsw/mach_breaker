--!strict
-- Execute once on an idle Studio Play Solo Client with phone emulation enabled.
local run = game:GetService("RunService")
assert(run:IsStudio() and run:IsClient(), "Studio client required")
assert(game:GetService("UserInputService").TouchEnabled, "Select a touchscreen device")
local player = game:GetService("Players").LocalPlayer
local gui = player.PlayerGui
local storage = game:GetService("ReplicatedStorage")
local janitor = require(storage.Packages.Janitor).new()
local thumb = gui.HyperStrideHUD.StudioThumbQA :: BindableEvent
local actions = require(storage.Shared.Types.GameTypes)
-- Set this attribute on the Play client only for the glider variant.
local glider = gui:GetAttribute("QA_Glider") == true
local tr = require(player.PlayerScripts.Client.UI.Language)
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
	if key == "initial" or key == "LOBBY" then
		local primary = gui:FindFirstChild("QueuePrimaryButton", true) :: TextButton
		save(key .. "Button", primary.Text)
	end
	local label = gui:FindFirstChild("PhaseLabel", true)
	save(
		key,
		{ tostring(size), #controls, table.concat(issues, ","), if label then label.Text else "" }
	)
end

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
		local combo = gui:FindFirstChild("ComboLabel", true) :: TextLabel
		local feedback = {}
		task.wait(0.12)
		for i = 1, 135 do
			if phase ~= "GO_LAUNCH" and phase ~= "ACTIVE" then
				break
			end
			-- Duplicate the first side once, then recover on the other side.
			if glider and i == 30 then
				thumb:Fire(actions.ACTION_CENTER)
			elseif not glider or i < 30 then
				thumb:Fire(
					if i == 1 or i % 2 == 0 then actions.ACTION_LEFT else actions.ACTION_RIGHT
				)
			end
			task.wait(0.102)
			if glider and i > 30 and combo.Text:find(tr("GLIDING"), 1, true) then
				save("flight", combo.Text)
				audit("flightUI")
				break
			end
			if i <= 6 then
				table.insert(feedback, combo.Text)
				if i == 6 then
					save("feedback", feedback)
					if not glider then
						save(
							"recovery",
							feedback[2] == tr("Next: RIGHT")
								and feedback[3] ~= feedback[2]
								and feedback[6]:find("x4", 1, true) ~= nil
						)
					end
				end
			end
		end
	elseif phase == "ACTIVE" then
		task.spawn(measure)
	elseif phase == "LOBBY" then
		if glider and not output:GetAttribute("flight") then
			save("flight", "FAIL: no flight HUD")
		end
		janitor:Cleanup()
	end
end))
audit("initial")
remote("QueueAction"):FireServer({
	action = "join",
	modeId = "CASUAL_HEAT",
	eventId = if glider then "ev01_aero_glider" else "slice_01_turbo_sprint",
})
task.delay(1, function()
	audit("queue")
end)
return "Read game.Players.LocalPlayer.PlayerGui.MobileSprintQA:GetAttributes() after LOBBY"
