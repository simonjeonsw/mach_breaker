--!strict
-- Scenario body for probe.luau. Uses public player actions and replicated state.
local function remote(name: string): RemoteEvent
	local untilTime = os.clock() + 50
	repeat
		local event = shared:FindFirstChild("Rem_" .. name, true)
		if event and event:IsA("RemoteEvent") then
			return event
		end
		task.wait(0.15)
	until os.clock() > untilTime
	error("missing remote " .. name)
end
local janitor = require(shared:WaitForChild("Packages"):WaitForChild("Janitor")).new()
local adapter =
	require(player:WaitForChild("PlayerScripts"):WaitForChild("Client").Input.InputAdapter).new()
local center = require(shared.Shared.Types.GameTypes).ACTION_CENTER
local action = remote("ActionCommit")
local signal = shared:WaitForChild("Ready_" .. run) :: RemoteEvent
local former = signal:GetAttribute("Departed")
if former or slot > count then
	local seen = false
	janitor:Add(remote("StateSync").OnClientEvent:Connect(function(s: any)
		if seen or s.phase == "LOBBY" then
			return
		end
		seen = true
		for _, row in s.laneRoster do
			check(row.userId ~= player.UserId and row.userId ~= former, "stale return lane")
		end
		task.wait(1)
		check(shown("FriendlyCup") and not shown("VerdictCard"), "late join lobby")
		emit("return", {
			id = tostring(player.UserId),
			prior = tostring(former),
			sameAccount = player.UserId == former,
			event = s.eventId,
			joinedPhase = s.phase,
		})
		janitor:Cleanup()
	end))
	task.wait(2)
	action:FireServer({ actionId = "SYNC_STATE" })
	return
end
local party = remote("PartyAction")
local queue = remote("QueueAction")
adapter:Init(remote("MashPulse"), function() end)
janitor:Add(adapter, "Destroy")
janitor:Add(RunService.RenderStepped:Connect(sample))
janitor:Add(
	game:GetService("LogService").MessageOut
		:Connect(function(message: string, kind: Enum.MessageType)
			if
				kind == Enum.MessageType.MessageError
				and not message:find("Unable to load plugin icon", 1, true)
			then
				check(false, "runtime " .. message:sub(1, 200))
			end
		end)
)
local gp = script:GetAttribute("GrandPrix") == true
local length = if gp
	then #require(shared.Shared.Profiles.ActiveProfile).session.grandPrix.rotation
	else require(shared.Shared.Events.EventCatalog).friendlyCount
local nextRequested = false
local function play(eventId: string, lane: number)
	local index = if eventId == "slice_01_turbo_sprint"
		then 1
		elseif eventId == "ev01_aero_glider" then 2
		else 3
	local fast = (slot == 1) == (index == 1)
	if round > length then
		fast = not fast
	end
	if round > length and index == 2 and slot == 2 then
		return
	end
	adapter:SetRaceActive(true, round)
	if eventId == "ev07_reflex_sniper" or eventId == "ev08_hyper_hurdle" then
		local last = 0
		local thisRound = round
		while round == thisRound and (phase == "GO_LAUNCH" or phase == "ACTIVE") do
			local arena = workspace:FindFirstChild("ActiveArena")
			local rig = arena and arena:FindFirstChild("LaneRunner_" .. lane)
			local cue = rig and rig:GetAttribute("TrialCue")
			local number = rig and rig:GetAttribute("TrialIndex")
			if number and number ~= last and (cue == "LEFT" or cue == "RIGHT" or cue == "JUMP") then
				last = number
				task.wait(
					if cue == "JUMP"
						then (if fast then 0.19 else 0.06)
						elseif fast then 0.22
						else 0.50
				)
				if round == thisRound and (phase == "GO_LAUNCH" or phase == "ACTIVE") then
					if cue == "JUMP" then
						adapter:EmitPulse(center)
					else
						adapter:EmitDirectionalPulse(cue)
					end
				end
			end
			task.wait(0.025)
		end
		adapter:SetRaceActive(false)
		return
	end
	for step = 1, 360 do
		if phase ~= "GO_LAUNCH" and phase ~= "ACTIVE" then
			break
		end
		if
			(index == 2 and step == (if fast then 32 else 10)) or (index == 3 and step % 32 == 0)
		then
			adapter:EmitPulse(center)
		else
			adapter:EmitDirectionalPulse(if step % 2 == 1 then "LEFT" else "RIGHT")
		end
		if step % 12 == 1 then
			record("pulse " .. step)
		end
		task.wait(
			if fast
				then 0.112
				else (if index == 1 then 0.208 elseif index == 2 then 0.28 else 0.195)
		)
	end
	adapter:SetRaceActive(false)
end
local participant = false
local function inspect()
	local judging = participant and phase == "JUDGING"
	check(shown("VerdictCard") == judging, "verdict visibility")
	check(
		shown("RetryHeatButton") == (not gp and judging and round % length == 0),
		"retry visibility"
	)
	check(
		shown("CupStatus") == (judging and (if gp then round <= length else round % length ~= 0)),
		"next event visibility"
	)
	if gp then
		check(shown("GrandPrix") == not participant, "GP join visibility")
		check(
			shown("GrandPrixResults") == (not participant and round >= length),
			"GP review visibility"
		)
		for _, name in { "FriendlyCup", "GrandPrix" } do
			local b = gui:FindFirstChild(name, true)
			if b and b:IsA("TextButton") and visible(b) then
				check(b.TextFits, "clipped " .. name)
			end
		end
	end
	check(shown("FriendlyCup") == not participant, "join visibility")
	audit(participant, { "Standings", "NearMissHint", "CupStatus", "Headline", "RewardLabel" })
end
janitor:Add(remote("StateSync").OnClientEvent:Connect(function(s: any)
	if gp and s.phase == "JUDGING" then
		check(not s.retry, "retry votes published")
	end
	if s.phase == "JUDGING" and s.roundNumber == length and s.retry and s.retry.ready > 0 then
		local accepted = s.retry.votes[tostring(player.UserId)] == true
		emit("rematch", { accepted = accepted, ready = s.retry.ready, total = s.retry.total })
		if accepted then
			task.delay(0.12, function()
				if phase == "JUDGING" and round == length then
					local button = gui:FindFirstChild("RetryHeatButton", true)
					check(
						button ~= nil
							and button:IsA("TextButton")
							and not button.Active
							and button.TextFits,
						"rematch acknowledgement"
					)
				end
			end)
		end
	end
	if phase == s.phase and round == s.roundNumber then
		return
	end
	phase = s.phase
	round = s.roundNumber
	record(phase .. " " .. round)
	if round < 1 then
		return
	end
	local roster = {}
	local localLane = 0
	participant = false
	for _, row in s.laneRoster do
		table.insert(roster, row.displayName)
		if row.userId == player.UserId then
			participant = true
			localLane = row.laneIndex
		end
	end
	emit("state", {
		roster = roster,
		event = s.eventId,
		mode = s.modeId,
		index = s.seriesIndex,
		route = s.seriesEvents,
		competition = s.competitionId,
		version = s.rulesVersion,
	})
	if phase == "ACTIVE" and participant and s.eventId == "slice_01_turbo_sprint" then
		task.delay(4, function()
			if phase ~= "ACTIVE" then
				return
			end
			local label = gui:FindFirstChild("PhaseLabel", true)
			if label and label:IsA("TextLabel") then
				check(label.TextFits, "standing clipped")
				emit("pace", { label = label.Text })
			end
		end)
	end
	if phase == "GO_LAUNCH" and participant then
		task.spawn(play, s.eventId, localLane)
	end
	if phase == "ACTIVE" then
		task.delay(0.8, function()
			if phase == "ACTIVE" then
				inspect()
			end
			if not gp and count == 4 and slot == 4 and round == 1 then
				emit("depart", {})
				janitor:Cleanup()
				player:Kick("Studio QA planned departure")
			end
		end)
	elseif gp and phase == "LOBBY" and round == length then
		task.delay(1, function()
			inspect()
			nextRequested = true
			queue:FireServer({
				action = "join",
				modeId = "RANKED_TIMETRIAL",
				eventId = "slice_01_turbo_sprint",
			})
		end)
	elseif phase == "LOBBY" and round == (if gp then length + 1 else 2 * length) then
		task.delay(0.8, function()
			inspect()
			emit("done", {})
			janitor:Cleanup()
		end)
	end
end))
janitor:Add(remote("VerdictSync").OnClientEvent:Connect(function(t: any)
	if t.roundNumber < 1 or t.roundNumber > 2 * length then
		return
	end
	check(phase == "JUDGING" and t.roundNumber == round, "verdict ordering")
	if gp then
		check(not t.retry, "verdict retry")
		action:FireServer({
			actionId = "RETRY_HEAT",
			roundNumber = round,
			competitionId = t.competitionId,
		})
		queue:FireServer({ action = "join", modeId = "CASUAL_HEAT" })
		if round > length then
			check(t.modeId == "RANKED_TIMETRIAL" and not t.series, "stale GP result")
			emit("ranked", { competition = t.competitionId })
			task.wait(0.8)
			inspect()
			return
		end
		check(
			t.modeId == "GRAND_PRIX" and t.series and t.series.grandPrix and not t.series.void,
			"invalid GP result"
		)
		check(
			next(t.personalBestByLane) == nil and next(t.medalsAwardedByLane) == nil,
			"GP PB/medal leak"
		)
	end
	local results = {}
	for _, v in t.verdicts do
		table.insert(results, {
			id = tostring(v.userId),
			score = v.scoreValue,
			dnf = v.incompleteReason,
			coins = t.coinsAwardedByLane[v.laneIndex] or 0,
		})
	end
	emit("result", {
		rows = t.series.rows,
		results = results,
		index = t.series.index,
		total = t.series.total,
		nextEvent = t.series.nextEvent,
		status = t.series.status,
		competition = t.competitionId,
	})
	task.wait(0.8)
	inspect()
	if not gp and round == length and slot <= 2 then
		if slot == 2 then
			task.wait(0.25)
		end
		action:FireServer({ actionId = "RETRY_HEAT", roundNumber = round })
	end
end))
local joined = false
local queued = false
local ready = false
local roomCode: string? = nil
local function join()
	if ready and roomCode and slot ~= 1 and not joined then
		joined = true
		party:FireServer({ action = "join", roomCode = roomCode })
	end
end
janitor:Add(remote("QueueSync").OnClientEvent:Connect(function(q: any)
	if gp then
		local m = q.queuedByUser[tostring(player.UserId)]
		if m then
			check(
				(round == 0 and m == "GRAND_PRIX")
					or (nextRequested and round == length and m == "RANKED_TIMETRIAL"),
				"unexpected queue " .. m
			)
			if m == "GRAND_PRIX" and not queued then
				queued = true
				emit("queuedGP", { members = q.counts.GRAND_PRIX })
			end
		end
		return
	end
	if round > 0 then
		return
	end
	for code, room in q.rooms do
		roomCode = code
		join()
		if slot == 1 and room.memberCount == count and not queued then
			queued = true
			emit("party", { members = room.memberCount })
			queue:FireServer({ action = "join", modeId = "FRIENDLY_SERIES" })
		end
	end
end))
local function creatorSnapshot(stage: string)
	local ok, value = pcall(function()
		return game.CreatorType.Name
	end)
	emit("creator", {
		stage = stage,
		valid = ok,
		value = tostring(value),
		creatorId = game.CreatorId,
		placeId = game.PlaceId,
	})
end
creatorSnapshot("start")
task.delay(5, creatorSnapshot, "settled")
emit("start", { id = tostring(player.UserId) })
repeat
	task.wait(0.2)
until #Players:GetPlayers() >= count
check(not shown("VerdictCard") and not shown("RetryHeatButton"), "early verdict")
local deadline = os.clock() + 45
local stableFrames = 0
local previousSize = Vector2.zero
repeat
	RunService.RenderStepped:Wait()
	local size = workspace.CurrentCamera.ViewportSize
	if size == previousSize and size.Magnitude > 10 and shown("FriendlyCup") then
		stableFrames += 1
	else
		stableFrames = 0
	end
	previousSize = size
until stableFrames >= 12 or os.clock() > deadline
check(stableFrames >= 12, "initial viewport timeout")
inspect()
ready = true
local barrier = false
janitor:Add(signal.OnClientEvent:Connect(function()
	barrier = true
end))
signal:FireServer()
repeat
	task.wait(0.1)
until barrier
if gp then
	task.wait((slot - 1) * 0.6)
	queue:FireServer({ action = "join", modeId = "GRAND_PRIX" })
elseif slot == 1 then
	party:FireServer({ action = "create" })
else
	join()
end
