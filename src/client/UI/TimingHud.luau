--!strict
local tr = require(script.Parent.Language)
local gold = Color3.fromRGB(255, 208, 0)
local red = Color3.fromRGB(255, 82, 96)
local green = Color3.fromRGB(35, 246, 159)
local blue = Color3.fromRGB(39, 121, 235)
local dark = Color3.fromRGB(19, 30, 52)
local nextDraw = 0
return function(hud: any, lane: number, elapsed: number, pos: number): (string?, number)
	local now = os.clock()
	if now < nextDraw then
		return nil, 0
	end
	nextDraw = now + 0.033
	local arena = workspace:FindFirstChild("ActiveArena")
	local rig = arena and arena:FindFirstChild("LaneRunner_" .. lane)
	if not rig then
		return nil, 0
	end
	local cue = rig:GetAttribute("TrialCue") or "READY"
	local idx = rig:GetAttribute("TrialIndex") or 1
	local total = rig:GetAttribute("TrialCount") or 1
	local value = rig:GetAttribute("TrialValue") or 0
	local receipt = rig:GetAttribute("TrialReceipt") or ""
	local fresh = receipt ~= "" and receipt ~= hud._lastReceipt
	hud._lastReceipt = receipt
	local _, result, amount, streak = string.match(receipt, "^(%d+):(%u+):(%-?%d+):(%d+)$")
	local feedback = result or ""
	local delta = tonumber(amount) or 0
	local chain = tonumber(streak) or 0
	local remaining = (rig:GetAttribute("TrialDeadline") or 0) - workspace:GetServerTimeNow()
	local range = hud._activeEventId == "ev07_reflex_sniper"
	local tint = if cue == "HOLD" or cue == "LATE"
		then red
		elseif cue == "LOCK" then (if chain > 0 then green else red)
		elseif cue == "READY" then blue
		else gold
	local showingResult = feedback ~= "" and (cue == "LOCK" or cue == "READY" or cue == "END")
	local success = feedback == "HIT"
		or feedback == "PERFECT"
		or feedback == "CLEAR"
		or feedback == "SAFE"
	if showingResult then
		tint = if success then green else red
	end
	local hint = if showingResult
		then tr(feedback)
		elseif cue == "HOLD" then tr("X  DO NOT FIRE")
		else tr(cue)
	if showingResult and delta ~= 0 then
		hint ..= if range
			then string.format(" %+d", delta)
			else string.format(" +%.2fs", delta / 100)
	end
	hud._timerLabel.Text = string.format("%05.2fs", elapsed)
	hud._phaseLabel.Text = string.format(
		"%d/%d  •  %s",
		idx,
		total,
		if range then string.format(tr("%d PTS"), value) else string.format("+%.2fs", value / 100)
	)
	hud._comboLabel.Text = if chain > 1 then string.format("%s   x%d", hint, chain) else hint
	hud._comboLabel.TextColor3 = if tint == blue then Color3.new(1, 1, 1) else tint
	hud._gaugeFill.BackgroundColor3 = tint
	hud._gaugeFill.Size = UDim2.fromScale(
		if range
			then (if cue == "READY" or cue == "LOCK"
				then 0
				else math.clamp(remaining / (rig:GetAttribute("TrialWindow") or 1), 0, 1))
			else math.clamp(1 - remaining, 0, 1),
		1
	)
	hud._playerDot.Position = UDim2.fromScale(pos, 0.5)
	if range then
		hud._leftStroke.Color = if cue == "LEFT" then gold else blue
		hud._rightStroke.Color = if cue == "RIGHT" then gold else blue
		hud._leftStroke.Thickness = if cue == "LEFT" then 6 else 3
		hud._rightStroke.Thickness = if cue == "RIGHT" then 6 else 3
		hud._leftPad.BackgroundColor3 = if cue == "LEFT" or cue == "HOLD" then tint else dark
		hud._rightPad.BackgroundColor3 = if cue == "RIGHT" or cue == "HOLD" then tint else dark
	else
		hud._centerPad.BackgroundColor3 = if cue == "LOCK" or cue == "JUMP" then tint else blue
		hud._centerPad.TextColor3 = if hud._centerPad.BackgroundColor3 == blue
			then Color3.new(1, 1, 1)
			else dark
	end
	return if fresh then feedback else nil, chain
end
