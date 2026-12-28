--!strict
-- Standalone Studio-only observer. A scenario is appended by the local runner.
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local player = Players.LocalPlayer
if not RunService:IsStudio() or not player or player.UserId >= 0 then
	return
end
local gui = player:WaitForChild("PlayerGui")
local starter = game:GetService("StarterGui")
local http = game:GetService("HttpService")
local shared = game:GetService("ReplicatedStorage")
local run = script:GetAttribute("Run")
local count = script:GetAttribute("Players")
local slot = tonumber(player.Name:match("^Player(%d+)$"))
if not run or not slot then
	return
end
local phase = "LOBBY"
local round = 0
local frames = 0
local elapsed = 0
local worst = 0
local trace = {}
local function record(detail: string)
	table.insert(trace, { math.floor(os.clock() * 10) / 10, detail })
	if #trace > 32 then
		table.remove(trace, 1)
	end
end
local function emit(kind: string, data: any)
	data.kind = kind
	data.slot = slot
	data.round = round
	data.phase = phase
	warn("GAMEQA/" .. run .. " " .. http:JSONEncode(data))
end
local function check(ok: boolean, reason: string)
	if not ok then
		emit(
			"failure",
			{ reason = string.format("P%d R%d %s %s", slot, round, phase, reason), trace = trace }
		)
	end
end
local function visible(node: Instance?): boolean
	while node and node ~= gui do
		if
			(node:IsA("GuiObject") and not node.Visible)
			or (node:IsA("ScreenGui") and not node.Enabled)
		then
			return false
		end
		node = node.Parent
	end
	return node == gui
end
local function shown(name: string): boolean
	return visible(gui:FindFirstChild(name, true))
end
local function audit(participant: boolean, labels: { string })
	local buttons: { GuiObject } = {}
	local viewport = workspace.CurrentCamera.ViewportSize
	for _, b in gui:GetDescendants() do
		if (b:IsA("UIListLayout") or b:IsA("UIGridLayout")) and visible(b.Parent) then
			local screen = b:FindFirstAncestorOfClass("ScreenGui")
			if screen and screen.Name:match("^HyperStride") then
				check(b.SortOrder == Enum.SortOrder.LayoutOrder, "layout order " .. b.Parent.Name)
				local orders = {}
				for _, child in b.Parent:GetChildren() do
					if child:IsA("GuiObject") and child.Visible then
						check(not orders[child.LayoutOrder], "duplicate order " .. child.Name)
						orders[child.LayoutOrder] = true
					end
				end
			end
		end
		if not (b:IsA("GuiButton") or b:IsA("TextBox")) or not visible(b) then
			continue
		end
		local a = b.AbsolutePosition
		local z = a + b.AbsoluteSize
		check(
			a.X >= -1 and a.Y >= -1 and z.X <= viewport.X + 1 and z.Y <= viewport.Y + 1,
			"bounds " .. b.Name .. " " .. tostring(a) .. " to " .. tostring(z)
		)
		for _, other in buttons do
			local x = other.AbsolutePosition
			local y = x + other.AbsoluteSize
			check(
				math.min(z.X, y.X) - math.max(a.X, x.X) < 2
					or math.min(z.Y, y.Y) - math.max(a.Y, x.Y) < 2,
				"overlap " .. b.Name .. " " .. other.Name
			)
		end
		table.insert(buttons, b)
	end
	for _, name in labels do
		local label = gui:FindFirstChild(name, true)
		if label and label:IsA("TextLabel") and visible(label) then
			check(label.TextFits, "clipped " .. name)
		end
	end
	local racing = participant and phase == "ACTIVE"
	for _, kind in { Enum.CoreGuiType.Chat, Enum.CoreGuiType.PlayerList } do
		check(starter:GetCoreGuiEnabled(kind) ~= racing, "CoreGui " .. kind.Name)
	end
	emit("audit", {
		buttons = #buttons,
		width = viewport.X,
		height = viewport.Y,
		fps = math.floor(frames / math.max(elapsed, 0.001)),
		worstMs = math.ceil(worst * 1000),
		memoryKB = math.floor(gcinfo()),
	})
	frames, elapsed, worst = 0, 0, 0
end
local function sample(dt: number)
	frames += 1
	elapsed += dt
	worst = math.max(worst, dt)
end
