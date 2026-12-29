--!strict
-- Compare runners on the same server tick. Finished order belongs to VerdictSync.
local SprintStanding = {}
export type State = {
	rank: number,
	pending: number,
	since: number,
	flashUntil: number,
	count: number,
}
function SprintStanding.new(): State
	return { rank = 0, pending = 0, since = 0, flashUntil = 0, count = 0 }
end

local function identity(key: string): string
	return key
end
function SprintStanding.update(
	state: State,
	active: { number },
	positions: { number },
	lane: number,
	meters: number,
	now: number,
	translate: ((string) -> string)?,
	finished: boolean?
): string?
	local tr = translate or identity
	local me = positions[lane]
	if #active < 2 and state.count >= 2 then
		state.count = #active
		return tr("SOLO RUN")
	end
	if #active < 2 or not me or me <= 0 then
		return nil
	end
	if finished == true or (finished == nil and me >= 1) then
		return tr("FINISH")
	end
	local rank = 1
	local ahead = math.huge
	local behind = math.huge
	for _, i in active do
		if i == lane then
			continue
		end
		local delta = (positions[i] - me) * meters
		if delta > 0 then
			rank += 1
			ahead = math.min(ahead, delta)
		else
			behind = math.min(behind, -delta)
		end
	end
	if state.count ~= #active then
		state.count = #active
		state.rank = rank
		state.pending = rank
		state.flashUntil = 0
	elseif state.pending ~= rank then
		state.pending = rank
		state.since = now
	elseif state.rank ~= rank and now - state.since >= 0.15 then
		if rank < state.rank and behind >= 0.1 then
			state.flashUntil = now + 0.65
		else
			state.flashUntil = 0
		end
		state.rank = rank
	end
	local status = if now < state.flashUntil and state.rank == rank
		then tr("OVERTAKE!")
		elseif math.min(ahead, behind) < 0.05 then tr("SIDE BY SIDE")
		elseif rank == 1 then string.format(tr("LEAD %.1fm"), behind)
		else string.format(tr("%.1fm TO #%d"), ahead, rank - 1)
	return string.format("#%d/%d   %s", rank, #active, status)
end
return SprintStanding
