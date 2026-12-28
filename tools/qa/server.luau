--!strict
-- Readiness barrier for local Studio clients only. No gameplay state is mutated.
local runService = game:GetService("RunService")
if not runService:IsStudio() then
	return
end
local players = game:GetService("Players")
local storage = game:GetService("ReplicatedStorage")
local janitor = require(storage:WaitForChild("Packages"):WaitForChild("Janitor")).new()
local http = game:GetService("HttpService")
local run = script:GetAttribute("Run")
local count = script:GetAttribute("Players")
local ready = {}
local signal = Instance.new("RemoteEvent")
signal.Name = "Ready_" .. run
janitor:Add(signal)
janitor:Add(signal.OnServerEvent:Connect(function(player: Player)
	if player.UserId >= 0 or ready[player] then
		return
	end
	ready[player] = true
	local total = 0
	for _, p in players:GetPlayers() do
		if ready[p] then
			total += 1
		end
	end
	if total == count then
		warn("GAMEQA/" .. run .. " " .. http:JSONEncode({ kind = "ready", members = total }))
		signal:FireAllClients()
	end
end))
janitor:Add(
	game:GetService("LogService").MessageOut
		:Connect(function(message: string, kind: Enum.MessageType)
			if
				kind == Enum.MessageType.MessageError
				and not message:find("Unable to load plugin icon", 1, true)
			then
				local issue = { kind = "failure", reason = "server " .. message:sub(1, 200) }
				warn("GAMEQA/" .. run .. " " .. http:JSONEncode(issue))
			end
		end)
)
janitor:Add(players.PlayerRemoving:Connect(function(p)
	if ready[p] then
		signal:SetAttribute("Departed", p.UserId)
		ready[p] = nil
	end
end))
signal.Parent = storage
script.Destroying:Once(function()
	janitor:Cleanup()
end)
