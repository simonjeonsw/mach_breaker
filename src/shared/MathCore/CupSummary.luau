--!strict
-- One two-line personal summary for both compact and full standings.
type Row = {
	id: string,
	name: string,
	place: number,
	points: number,
	climb: number,
	gained: number,
	eventPlace: number?,
}
type Extras = {
	grandPrix: boolean?,
	void: boolean?,
	status: string?,
	unplaced: { { name: string, id: string, out: boolean } }?,
	disqualified: { [string]: boolean }?,
}
type Cup = {
	rows: { Row },
	index: number,
	total: number,
	fieldSize: number,
}
type Translate = (string) -> string
local CupSummary = {}
local function shortName(name: string, limit: number): string
	local stop = utf8.offset(name, limit + 1)
	return if stop then name:sub(1, stop - 1) else name
end

local function describe(cup: Cup, me: Row, tr: Translate): string
	local rows = cup.rows
	local gap = rows[1].points - me.points
	local left = cup.total - cup.index
	local move = if me.climb > 0
		then string.format(tr(" • UP %d"), me.climb)
		elseif me.climb < 0 then string.format(tr(" • DOWN %d"), -me.climb)
		else ""
	local note: string
	if gap == 0 then
		if rows[2] and rows[2].place == 1 then
			note = if left == 1 then tr("Tied! Win the final") else tr("Tied for first")
		elseif rows[2] then
			note = string.format(tr("Lead by %s"), tostring(me.points - rows[2].points))
		else
			note = tr("In the lead")
		end
	elseif left > 0 and gap > left * cup.fieldSize then
		-- One round can swing at most the initial field size, including a leader DNF.
		local ahead = rows[me.place - 1]
		note = string.format(tr("%s pts to #%d"), tostring(ahead.points - me.points), ahead.place)
	elseif left == 1 then
		note = string.format(tr("Gain %s to tie #1"), tostring(gap))
	else
		note = string.format(tr("%s pts behind #1"), tostring(gap))
	end
	return string.format(tr("#%d overall%s  •  %s"), me.place, move, note)
end

function CupSummary.Render(cup: Cup, uid: string, score: string?, tr: Translate, extra: Extras?)
	if extra and extra.void then
		return {
			winner = false,
			title = tr("GRAND PRIX VOID"),
			standings = if extra.status == "INVALID_BATCH"
				then tr("Results unavailable")
				else tr("Not enough eligible players"),
			hint = tr("Join the next competition in the lobby."),
		}
	end
	local final = cup.index == cup.total
	local rows = cup.rows
	local unplaced: { { name: string, id: string, out: boolean } } = if extra
			and extra.unplaced
		then extra.unplaced
		else {}
	local compact = #rows + #unplaced > 4
	local shared = rows[2] ~= nil and rows[2].place == 1
	local mine: Row? = nil
	local cells: { string } = {}
	for i, row in rows do
		local me = row.id == uid
		if me then
			mine = row
		end
		local raw = if me
			then tr("YOU")
			elseif row.id:sub(1, 2) == "AI" then "AI " .. row.name:gsub("^ApexBot_", "")
			else row.name
		local label = shortName(raw, if compact then 9 else 12)
		cells[i] = string.format(
			if compact then "#%d %-9s %4s +%s" else "#%d  %-12s  %5s   +%s",
			row.place,
			label,
			tostring(row.points),
			tostring(row.gained)
		)
	end
	for _, row in unplaced do
		table.insert(
			cells,
			string.format(
				"– %-9s %s",
				shortName(if row.id == uid then tr("YOU") else row.name, 9),
				if row.out then tr("OUT") else tr("NO SCORE")
			)
		)
	end
	local lines = {
		if compact
			then tr("    TOTAL + ROUND         TOTAL + ROUND")
			else tr("    OVERALL       TOTAL  +EVENT"),
	}
	for i = 1, math.min(4, #cells) do
		table.insert(
			lines,
			if compact then string.format("%-23s%s", cells[i], cells[i + 4] or "") else cells[i]
		)
	end
	local winner = final and mine ~= nil and mine.place == 1
	local title = if not final
		then string.format(
			if extra and extra.grandPrix then tr("GRAND PRIX  %d/%d") else tr("FRIENDLY CUP  %d/%d"),
			cup.index,
			cup.total
		)
		elseif not rows[1] then tr("NO FINISHERS")
		elseif shared then tr("SHARED VICTORY")
		elseif winner then (if mine and mine.climb > 0
			then tr("COMEBACK WIN!")
			else tr("CUP WINNER!"))
		else tr("FINAL STANDINGS")
	local hint = if mine then describe(cup, mine, tr) else tr("No score yet")
	local event = if mine
			and mine.eventPlace
			and score
		then string.format(
			tr("Event #%d  •  %s  •  +%s pts"),
			mine.eventPlace,
			score,
			tostring(mine.gained)
		)
		else tr("No finish  •  +0 pts")
	if extra and extra.disqualified and extra.disqualified[uid] then
		hint = tr("RUN INVALID • OUT")
	end
	return {
		winner = winner,
		title = title,
		standings = table.concat(lines, "\n"),
		hint = hint .. "\n" .. event,
	}
end
return CupSummary
