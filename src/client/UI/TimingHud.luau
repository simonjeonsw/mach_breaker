--!strict
local tr = require(script.Parent.Language)
local gold = Color3.fromRGB(255, 208, 0)
local red = Color3.fromRGB(255, 82, 96)
local green = Color3.fromRGB(35, 246, 159)
local blue = Color3.fromRGB(39, 121, 235)
local dark = Color3.fromRGB(19, 30, 52)
local nextDraw = 0
return function(hud: any, lane: number, elapsed: number, pos: number)
	local now = os.clock()
	if now < nextDraw then
		return
	end
	nextDraw = now + 0.033
	local arena = workspace:FindFirstChild("ActiveArena")
	local rig = arena and arena:FindFirstChild("LaneRunner_" .. lane)
	if not rig then
		return
	end
	local cue = rig:GetAttribute("TrialCue") or "READY"
	local idx = rig:GetAttribute("TrialIndex") or 1
	local total = rig:GetAttribute("TrialCount") or 1
	local value = rig:GetAttribute("TrialValue") or 0
	local feedback = rig:GetAttribute("TrialFeedback") or ""
	local chain = rig:GetAttribute("TrialCombo") or 0
	local remaining = (rig:GetAttribute("TrialDeadline") or 0) - workspace:GetServerTimeNow()
	local range = hud._activeEventId == "ev07_reflex_sniper"
	local tint = if cue == "HOLD" or cue == "LATE"
		then red
		elseif cue == "LOCK" then (if chain > 0 then green else red)
		elseif cue == "READY" then blue
		else gold
	local hint = if cue == "LOCK"
		then tr(feedback)
		elseif cue == "HOLD" then tr("X  DO NOT FIRE")
		elseif cue == "READY" and feedback ~= "" then tr(feedback)
		else tr(cue)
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
		hud._leftPad.BackgroundColor3 = if cue == "LEFT" or cue == "HOLD" then tint else dark
		hud._rightPad.BackgroundColor3 = if cue == "RIGHT" or cue == "HOLD" then tint else dark
	else
		hud._centerPad.BackgroundColor3 = if now < hud._centerFlashUntil
			then green
			elseif cue == "JUMP" then gold
			else blue
	end
end
