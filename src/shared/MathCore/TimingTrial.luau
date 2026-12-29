--!strict
-- Only server simulation time enters the scoring path. No client clocks or claimed scores.
-- selene: allow(incorrect_standard_library_use)
local Actions = require("../Types/GameTypes")
local Trial = {}
local EPS = 1e-9
export type Params = { [string]: number }
export type State = {
	range: boolean,
	p: Params,
	deck: { string },
	index: number,
	at: number,
	lastGate: number,
	lastShot: number,
	penalty: number,
	points: number,
	hits: number,
	combo: number,
	left: boolean,
	right: boolean,
	spent: boolean,
	feedback: string,
	delta: number,
	jump: number,
	resolved: boolean,
	done: boolean,
	score: number,
}
function Trial.MaxPoints(p: Params): number
	return (p.count - 2) * (p.hitPoints + p.fastBonus) + (p.count - 4) * p.chainBonus + p.finalBonus
end
function Trial.Validate(id: string, p: Params, duration: number)
	local range = id == "ev07_reflex_sniper"
	assert(range or id == "ev08_hyper_hurdle", "Unknown trial")
	for _, k in { "count", "interval", "window", "perfect", "minHits", "laneSpacing" } do
		assert(p[k] > 0 and p[k] < math.huge, "Invalid " .. k)
	end
	assert(
		p.count % 1 == 0 and p.minHits % 1 == 0 and p.perfect < p.window and p.window < p.interval,
		"Invalid timing"
	)
	local finish = (p.count + 1) * p.interval
	if range then
		assert(
			p.rearmSec > 0
				and p.rearmSec <= p.interval - p.window
				and p.count >= 6
				and p.count % 2 == 0
				and p.minHits <= p.count - 2,
			"Invalid target deck"
		)
		for _, k in { "hitPoints", "fastBonus", "chainBonus", "trapPenalty", "finalBonus" } do
			assert(p[k] >= 0 and p[k] < math.huge, "Invalid " .. k)
		end
	else
		assert(
			p.minHits <= p.count
				and p.window < p.jumpLead
				and 2 * p.jumpLead < p.interval
				and p.gateSpacing > 0,
			"Invalid jump"
		)
		assert(p.missPenalty > p.clearPenalty and p.clearPenalty >= 0, "Invalid hurdle penalty")
		finish += p.count * p.missPenalty
	end
	assert(finish < duration, "Insufficient round duration")
end

-- Equal numbers of left and right targets. Keep the opener and final bonus playable.
function Trial.Deck(n: number, draw: (number) -> number): { string }
	local deck: { string } = {}
	for i = 1, n - 2 do
		deck[i] = if i % 2 == 1 then "LEFT" else "RIGHT"
	end
	for i = #deck, 2, -1 do
		local j = draw(i)
		deck[i], deck[j] = deck[j], deck[i]
	end
	local a = 1 + draw(n / 2 - 1)
	local b = n / 2 + draw(n / 2 - 1)
	table.insert(deck, a, "HOLD")
	table.insert(deck, b, "HOLD")
	return deck
end

function Trial.New(p: Params, deck: { string }): State
	return {
		range = #deck > 0,
		p = p,
		deck = deck,
		index = 1,
		at = p.interval,
		lastGate = 0,
		lastShot = -10,
		penalty = 0,
		points = 0,
		hits = 0,
		combo = 0,
		left = false,
		right = false,
		spent = false,
		feedback = "",
		delta = 0,
		jump = -10,
		resolved = false,
		done = false,
		score = 0,
	}
end
function Trial.Cue(s: State, t: number): string
	if s.done or s.index > s.p.count then
		return "END"
	end
	if s.spent then
		return "LOCK"
	end
	if s.range then
		return if t >= s.at then s.deck[s.index] else "READY"
	end
	local delta = t - s.at + s.p.jumpLead
	return if delta < -s.p.window - EPS
		then "READY"
		elseif delta <= s.p.window + EPS then "JUMP"
		else "LATE"
end
local function miss(s: State, reason: string)
	s.combo = 0
	s.feedback = reason
	s.delta = if s.range then 0 else math.round(s.p.missPenalty * 100)
	s.spent = true
end

function Trial.Press(s: State, t: number, mask: number): boolean
	local p = s.p
	if
		s.range
		and not s.done
		and (
			mask == Actions.ACTION_LEFT
			or mask == Actions.ACTION_RIGHT
			or mask == Actions.ACTION_BOTH
		)
	then
		local gap = t - s.lastShot
		s.lastShot = t
		if gap + EPS < p.rearmSec then
			return false
		end
	end
	if s.done or s.index > p.count or s.spent or t < s.lastGate then
		return false
	end
	if s.range then
		if t < s.at or t >= s.at + p.window then
			return false
		end
		if
			mask ~= Actions.ACTION_LEFT
			and mask ~= Actions.ACTION_RIGHT
			and mask ~= Actions.ACTION_BOTH
		then
			return false
		end
		local target = s.deck[s.index]
		if target == "HOLD" then
			miss(s, "TRAP")
			s.delta = -math.min(s.points, p.trapPenalty)
			s.points += s.delta
			return true
		end
		if mask ~= (if target == "LEFT" then Actions.ACTION_LEFT else Actions.ACTION_RIGHT) then
			miss(s, "WRONG")
			return true
		end
		local fast = t - s.at <= p.perfect + EPS
		s.left = s.left or target == "LEFT"
		s.right = s.right or target == "RIGHT"
		s.delta = p.hitPoints
			+ (if fast then p.fastBonus else 0)
			+ (if s.combo >= 2 then p.chainBonus else 0)
			+ (if s.index == p.count then p.finalBonus else 0)
		s.points += s.delta
		s.feedback = if fast then "PERFECT" else "HIT"
	else
		if mask ~= Actions.ACTION_CENTER or t >= s.at then
			return false
		end
		local diff = t - s.at + p.jumpLead
		s.jump = t
		if math.abs(diff) > p.window + EPS then
			miss(s, if diff < 0 then "EARLY" else "LATE")
			return true
		end
		s.jump = s.at - p.jumpLead + diff * 0.65
		local perfect = math.abs(diff) <= p.perfect + EPS
		s.delta = if perfect then 0 else math.round(p.clearPenalty * 100)
		s.feedback = if perfect then "PERFECT" else "CLEAR"
		s.resolved = true
		if not perfect then
			s.penalty += p.clearPenalty
		end
	end
	s.spent = true
	s.combo += 1
	s.hits += 1
	return true
end

function Trial.Step(s: State, t: number)
	local p = s.p
	if s.done then
		return
	end
	while s.index <= p.count and t >= s.at + (if s.range then p.window else 0) do
		if s.range then
			if not s.spent then
				if s.deck[s.index] == "HOLD" then
					s.feedback = "SAFE"
					s.delta = 0
				else
					miss(s, "MISS")
				end
			end
		elseif not s.resolved then
			s.penalty += p.missPenalty
			if not s.spent then
				miss(s, "MISS")
			end
		end
		s.lastGate = s.at
		s.index += 1
		s.at = p.interval * s.index + s.penalty
		s.spent = false
		s.resolved = false
	end
	if s.index > p.count and t >= s.at then
		s.done = true
		s.score = if s.range then s.points else math.round(s.at * 100) / 100
	end
end
-- Replicate one atomic result per gate, including consecutive identical outcomes.
function Trial.Receipt(s: State): string
	if s.feedback == "" then
		return ""
	end
	return string.format(
		"%d:%s:%d:%d",
		if s.spent then s.index else s.index - 1,
		s.feedback,
		s.delta,
		s.combo
	)
end

function Trial.Complete(s: State): boolean
	return s.done
		and s.hits >= s.p.minHits
		and (not s.range or (s.left and s.right and s.points > 0))
end
function Trial.Progress(s: State, t: number): number
	if s.range then
		return math.clamp(s.points / (Trial.MaxPoints(s.p)), 0, 1)
	end
	return math.clamp(
		(s.index - 1 + math.clamp((t - s.lastGate) / (s.at - s.lastGate), 0, 1)) / (s.p.count + 1),
		0,
		1
	)
end
return Trial
