--!strict
local Shared = game:GetService("ReplicatedStorage").Shared
local Janitor = require(Shared.Parent.Packages.Janitor)
local Profile = require(Shared.Profiles.ActiveProfile)
local Types = require(Shared.Types.GameTypes)
local Net = require(Shared.Types.NetworkSchema)
local Trial = require(Shared.MathCore.TimingTrial)
local Verdict = require(Shared.MathCore.VerdictEngine)
local Arena = require(script.Parent.Parent.Visuals.TimingArena)
type Lane = {
	entry: Types.LaneRosterEntry,
	s: Trial.State,
	view: Arena.View,
	botAt: number,
	botIndex: number,
	valid: boolean,
	progress: number,
	notified: boolean,
}
local Heat = {}
Heat.__index = Heat
local function spec(id: string)
	for _, ev in Profile.stagesOrEvents do
		if ev.id == id then
			return ev
		end
	end
	error("Unknown timing event")
end
function Heat.new(id: string)
	local ev = spec(id)
	return setmetatable({
		EventId = id,
		DisplayName = ev.displayName,
		ScoreUnit = ev.scoreUnit,
		ScoreDirection = ev.scoreDirection :: Types.ScoreDirection,
		DurationSec = ev.durationSec,
		range = id == "ev07_reflex_sniper",
		p = ev.parameters :: Trial.Params,
		rule = {
			scoreDirection = ev.scoreDirection :: Types.ScoreDirection,
			defaultWorldRecord = ev.defaultWorldRecord,
			qualifyingMediumByLevel = ev.qualifyingMediumByLevel,
		} :: Verdict.EventVerdictRule,
		lanes = {} :: { Lane },
		janitor = Janitor.new(),
		mode = "CASUAL_HEAT" :: Types.GameModeId,
		locked = true,
		time = 0,
		frame = 0,
		rng = Random.new(),
		onFinish = nil :: ((number, number) -> ())?,
	}, Heat)
end
type Event = typeof(Heat.new("ev08_hyper_hurdle"))
function Heat.SetTelemetryCallbacks(
	self: Event,
	_od: ((number) -> ())?,
	finish: ((number, number) -> ())?
)
	self.onFinish = finish
end
function Heat.Cleanup(self: Event)
	self.locked = true
	self.janitor:Cleanup()
	table.clear(self.lanes)
end
function Heat.Prepare(self: Event, config: Types.MatchConfig, roster: { Types.LaneRosterEntry })
	self:Cleanup()
	self.mode = config.modeId
	self.time = 0
	self.frame = 0
	local folder = Instance.new("Folder")
	folder.Name = "ActiveArena"
	folder.Parent = workspace
	self.janitor:Add(folder, "Destroy")
	Arena.Build(folder, self.p, self.range)
	local deck = if self.range
		then Trial.Deck(self.p.count, function(max: number)
			return self.rng:NextInteger(1, max)
		end)
		else {}
	for _, entry in roster do
		local s = Trial.New(self.p, deck)
		self.lanes[entry.laneIndex] = {
			entry = entry,
			s = s,
			view = Arena.Lane(folder, entry, s),
			botAt = 0,
			botIndex = 0,
			valid = true,
			progress = 0,
			notified = false,
		}
	end
	self.locked = false
end
function Heat.LockUnfinishedOnTimeout(self: Event)
	self.locked = true
end
function Heat.OnInputPulse(self: Event, pulse: Types.InputPulse)
	local lane = self.lanes[pulse.laneIndex]
	if self.locked or not lane or lane.entry.isBot or self.time <= 0 then
		return
	end
	if pulse.effectiveMult < 0.99 then
		lane.valid = false
		return
	end
	if Trial.Press(lane.s, self.time, pulse.actionMask) then
		Arena.Update(lane.view, lane.s, self.time)
	end
end
local function bot(l: Lane, t: number, rng: Random)
	local s = l.s
	if s.index > s.p.count or s.spent then
		return
	end
	if s.index ~= l.botIndex then
		l.botIndex = s.index
		local tier = l.entry.botSkillTier
		local skill = if tier == "champion" then 0.93 elseif tier == "pro" then 0.76 else 0.56
		if rng:NextNumber() > skill then
			l.botAt = math.huge
		elseif s.range then
			l.botAt = s.at + rng:NextNumber(0.22, 0.86)
		else
			l.botAt = s.at - s.p.jumpLead + rng:NextNumber(-0.22, 0.22) * (1.5 - skill)
		end
	end
	if t >= l.botAt then
		local cue = s.deck[s.index]
		if cue ~= "HOLD" then
			Trial.Press(
				s,
				t,
				if not s.range
					then Types.ACTION_CENTER
					elseif cue == "LEFT" then Types.ACTION_LEFT
					else Types.ACTION_RIGHT
			)
		end
	end
end
function Heat.Step(self: Event, dt: number, t: number): boolean
	if self.locked then
		return true
	end
	self.time = t
	self.frame += dt
	local update = self.frame >= 1 / 30
	if update then
		self.frame %= 1 / 30
	end
	local finished = true
	for _, l in self.lanes do
		local s = l.s
		if s.done then
			continue
		end
		Trial.Step(s, t)
		if l.entry.isBot then
			bot(l, t, self.rng)
		end
		l.progress = Trial.Progress(s, t)
		if update or s.done then
			Arena.Update(l.view, s, t)
		end
		if not s.done then
			finished = false
		elseif Trial.Complete(s) and l.entry.userId and self.onFinish and not l.notified then
			l.notified = true
			self.onFinish(l.entry.userId, s.score)
		end
	end
	return finished or t >= self.DurationSec
end
function Heat.GetHumanProgressMap(self: Event): { [number]: number }
	local result = {}
	for _, l in self.lanes do
		if l.entry.userId then
			result[l.entry.userId] = l.progress
		end
	end
	return result
end
function Heat.GetSnapshot(self: Event, t: number): Types.RaceSnapshot
	local lanes: { Types.LaneSnapshot } = {}
	for i = 1, Types.MAX_LANES do
		local l = self.lanes[i]
		lanes[i] = {
			laneIndex = i,
			posNorm = if l then l.progress else 0,
			speedNorm = if l and not self.range and not l.s.done then 0.55 else 0,
			isOverdrive = false,
			isFinished = if l then Trial.Complete(l.s) else false,
		}
	end
	return {
		lanes = lanes,
		serverTickMs = math.floor(t * 1000),
		maglevPosNorm = 0,
		overdriveBitmask = 0,
		finishedBitmask = 0,
		reservedFlags = if self.range then 7 else 8,
	}
end
function Heat.WriteSnapshot(self: Event, t: number, out: buffer): buffer
	return Net.PackRaceSnapshot(self:GetSnapshot(t), out)
end
function Heat.EvaluateVerdicts(
	self: Event,
	difficulty: Types.DifficultyTier,
	level: number,
	wr: number?
): { Types.LaneVerdict }
	local entries: { Verdict.SymmetricLaneInput } = {}
	for i, l in self.lanes do
		table.insert(entries, {
			laneIndex = i,
			userId = l.entry.userId,
			scoreValue = l.s.score,
			rankedValid = l.valid,
			incompleteReason = if Trial.Complete(l.s)
				then nil
				elseif l.s.hits == 0 then "NO_START"
				else "TIMEOUT",
		})
	end
	local result = Verdict.EvaluateSymmetricBatch(
		entries,
		self.rule,
		difficulty,
		level,
		wr or self.rule.defaultWorldRecord,
		self.mode
	)
	return result
end
return Heat
