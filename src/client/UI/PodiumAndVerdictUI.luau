--!strict
local tr = require(script.Parent.Language)
-- Podium, Verdict & Near-Miss Retention Modal (`CoreUISafeInsets`)
-- Displays QUALIFIED / NEW WORLD RECORD / DISQUALIFIED, Near-Miss hint, Apex Coins, and 1-tap RETRY HEAT.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Catalog = require(ReplicatedStorage.Shared.Events.EventCatalog)
local UserInputService = game:GetService("UserInputService")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local ResponsiveUIScaler = require(script.Parent.ResponsiveUIScaler)
local CupSummary = require(ReplicatedStorage.Shared.MathCore.CupSummary)
local QueueManager = require(ReplicatedStorage.Shared.MathCore.QueueManager)
local VerdictEngine = require(ReplicatedStorage.Shared.MathCore.VerdictEngine)
local UIStateResolver = require(ReplicatedStorage.Shared.MathCore.UIStateResolver)
local UITheme = require(script.Parent.UITheme)

local PodiumAndVerdictUI = {}
PodiumAndVerdictUI.__index = PodiumAndVerdictUI

export type PodiumAndVerdictUIInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_gui: ScreenGui?,
		_card: Frame?,
		_headline: TextLabel?,
		_nearMissLabel: TextLabel?,
		_standingsLabel: TextLabel?,
		_rewardLabel: TextLabel?,
		_cupStatus: TextLabel?,
		_retryBtn: TextButton?,
		_retryClicked: boolean,
		_reviewBtn: TextButton?,
		_lastGP: any,
		_reviewOpen: boolean,
	},
	PodiumAndVerdictUI
))

function PodiumAndVerdictUI.new(): PodiumAndVerdictUIInstance
	return setmetatable({
		_janitor = Janitor.new(),
		_gui = nil :: ScreenGui?,
		_card = nil :: Frame?,
		_headline = nil :: TextLabel?,
		_nearMissLabel = nil :: TextLabel?,
		_standingsLabel = nil :: TextLabel?,
		_rewardLabel = nil :: TextLabel?,
		_cupStatus = nil :: TextLabel?,
		_retryBtn = nil :: TextButton?,
		_retryClicked = false,
		_reviewBtn = nil :: TextButton?,
		_lastGP = nil :: any,
		_reviewOpen = false,
	}, PodiumAndVerdictUI)
end

function PodiumAndVerdictUI._resetRetryButton(self: PodiumAndVerdictUIInstance)
	self._retryClicked = false
	local btn = self._retryBtn
	if btn then
		btn.Text = tr("RETRY HEAT")
		btn.BackgroundColor3 = UITheme.Colors.PrimaryCobalt
		btn.TextColor3 = UITheme.Colors.TextPrimary
		btn.Active = true
		btn.Visible = false
	end
end

function PodiumAndVerdictUI.Init(
	self: PodiumAndVerdictUIInstance,
	onRetryHeat: () -> (),
	dock: Frame,
	refresh: () -> ()
)
	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return
	end
	local playerGui = localPlayer:WaitForChild("PlayerGui", 10)
	if not playerGui then
		return
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "HyperStrideVerdictUI"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 25
	gui.Enabled = false
	gui.Parent = playerGui
	self._janitor:Add(gui, "Destroy")
	self._gui = gui
	local review = Instance.new("TextButton")
	review.Name = "GrandPrixResults"
	review.Visible = false
	review.LayoutOrder = 5
	review.Size =
		UDim2.fromOffset(152, if UserInputService.TouchEnabled then UITheme.TouchTarget else 32)
	review.BackgroundColor3 = UITheme.Colors.PrimaryCobalt
	review.TextColor3 = UITheme.Colors.TextPrimary
	review.Font = Enum.Font.GothamBold
	review.TextSize = 14
	review.Parent = dock
	local reviewCorner = Instance.new("UICorner")
	reviewCorner.Parent = review
	self._reviewBtn = review
	self._janitor:Add(review, "Destroy")
	self._janitor:Add(review.Activated:Connect(function()
		self._reviewOpen = not self._reviewOpen
		refresh()
	end))

	local touch = UserInputService.TouchEnabled
	local target = if touch then UITheme.TouchTarget else 44
	local card = Instance.new("Frame")
	card.Name = "VerdictCard"
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.new(0.5, 0, 0.57, 0)
	card.Size = UDim2.fromOffset(476, 254 + target)
	card.BackgroundColor3 = Color3.fromRGB(18, 24, 38)
	card.BackgroundTransparency = 0.08
	card.Parent = gui
	self._card = card

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 16)
	corner.Parent = card

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3
	stroke.Color = Color3.fromRGB(255, 208, 0)
	stroke.Parent = card

	local headline = Instance.new("TextLabel")
	headline.Name = "Headline"
	headline.Position = UDim2.new(0, 16, 0, 14)
	headline.Size = UDim2.new(1, -32, 0, 42)
	headline.BackgroundTransparency = 1
	headline.Font = Enum.Font.GothamBlack
	headline.TextSize = 30
	headline.TextColor3 = Color3.fromRGB(0, 230, 118)
	headline.Text = tr("QUALIFIED!")
	headline.Parent = card
	self._headline = headline

	local nearMiss = Instance.new("TextLabel")
	nearMiss.Name = "NearMissHint"
	nearMiss.Position = UDim2.new(0, 16, 0, 54)
	nearMiss.Size = UDim2.new(1, -32, 0, 34)
	nearMiss.BackgroundTransparency = 1
	nearMiss.Font = Enum.Font.GothamBold
	nearMiss.TextSize = 15
	nearMiss.TextWrapped = true
	nearMiss.TextColor3 = Color3.fromRGB(255, 208, 0)
	nearMiss.Text = ""
	nearMiss.Parent = card
	self._nearMissLabel = nearMiss

	local standings = Instance.new("TextLabel")
	standings.Name = "Standings"
	standings.Position = UDim2.new(0, 20, 0, 88)
	standings.Size = UDim2.new(1, -40, 0, 116)
	standings.BackgroundTransparency = 1
	standings.Font = Enum.Font.RobotoMono
	standings.TextSize = 16
	standings.TextColor3 = Color3.fromRGB(230, 235, 245)
	standings.TextYAlignment = Enum.TextYAlignment.Top
	standings.TextXAlignment = Enum.TextXAlignment.Left
	standings.Text = ""
	standings.Parent = card
	self._standingsLabel = standings

	local reward = Instance.new("TextLabel")
	reward.Name = "RewardLabel"
	reward.Position = UDim2.new(0, 16, 0, 208)
	reward.Size = UDim2.new(1, -32, 0, 24)
	reward.BackgroundTransparency = 1
	reward.Font = Enum.Font.GothamBold
	reward.TextSize = 16
	reward.TextColor3 = Color3.fromRGB(0, 212, 255)
	reward.Text = ""
	reward.Parent = card
	self._rewardLabel = reward

	local retryBtn = Instance.new("TextButton")
	retryBtn.Name = "RetryHeatButton"
	retryBtn.AnchorPoint = Vector2.new(0.5, 1)
	retryBtn.Position = UDim2.new(0.5, 0, 1, -14)
	retryBtn.Size = UDim2.fromOffset(220, target)
	retryBtn.BackgroundColor3 = Color3.fromRGB(0, 102, 255)
	retryBtn.Font = Enum.Font.GothamBlack
	retryBtn.TextSize = 18
	retryBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	retryBtn.Text = tr("RETRY HEAT")
	retryBtn.Selectable = true
	retryBtn.Visible = false
	retryBtn.Parent = card
	local status = Instance.new("TextLabel")
	status.Name = "CupStatus"
	status.Visible = false
	status.AnchorPoint = retryBtn.AnchorPoint
	status.Position = retryBtn.Position
	status.Size = UDim2.new(1, -28, 0, target)
	status.TextWrapped = true
	status.Font = Enum.Font.GothamBold
	status.TextSize = 17
	status.BackgroundTransparency = 1
	status.TextColor3 = UITheme.Colors.AccentGold
	status.Parent = card
	self._cupStatus = status
	self._retryBtn = retryBtn

	local btnCorner = Instance.new("UICorner")
	btnCorner.CornerRadius = UDim.new(0, 10)
	btnCorner.Parent = retryBtn

	self._janitor:Add(retryBtn.Activated:Connect(function()
		if self._retryClicked then
			return
		end
		-- The server confirms the vote. A rejected or delayed request remains retryable.
		onRetryHeat()
	end))

	self._janitor:Add(ResponsiveUIScaler.Attach(gui))
end

function PodiumAndVerdictUI.UpdateRetry(
	self: PodiumAndVerdictUIInstance,
	status: QueueManager.RetryStatus,
	userId: number,
	cup: boolean
)
	local btn = self._retryBtn
	if not btn or not btn.Visible or not self._gui or not self._gui.Enabled then
		return
	end
	local accepted = status.votes[tostring(userId)] == true
	self._retryClicked = accepted
	btn.Active = not accepted
	btn.BackgroundColor3 = if accepted
		then UITheme.Colors.PositiveGreen
		else UITheme.Colors.PrimaryCobalt
	btn.TextColor3 = if accepted then Color3.fromRGB(16, 22, 34) else UITheme.Colors.TextPrimary
	local label = if accepted
		then tr("READY ✓")
		elseif cup then tr("REMATCH")
		else tr("RETRY HEAT")
	btn.Text = if status.total > 1
		then string.format("%s  %d/%d", label, status.ready, status.total)
		else label
end

function PodiumAndVerdictUI.ShowVerdicts(
	self: PodiumAndVerdictUIInstance,
	localUserId: number,
	verdicts: { GameTypes.LaneVerdict },
	coinsByLane: { [number]: number },
	personalBestByLane: { [number]: boolean }?,
	scoreUnit: string?,
	medalsByLane: { [number]: number }?,
	isSpectatorView: boolean?,
	previousBest: number?,
	eventId: string?,
	visibility: UIStateResolver.UIVisibilityMap,
	cup: any
)
	if not self._gui then
		return
	end
	self:_resetRetryButton()
	local spectatorMode = (isSpectatorView == true)

	local unit = scoreUnit or "sec"
	local fmtScore = function(val: number): string
		if unit == "pts" then
			return string.format(tr("%d PTS"), val)
		end
		if unit == "m" then
			return string.format("%.1fm", val)
		end
		return string.format("%05.2fs", val)
	end

	local myRank = 0
	local localVerdict: GameTypes.LaneVerdict? = nil
	local lines: { string } = {}
	for rank, v in ipairs(verdicts) do
		local isMe = (not spectatorMode) and (v.userId == localUserId)
		if isMe then
			localVerdict = v
			myRank = rank
		end
	end
	for rank, v in ipairs(verdicts) do
		if VerdictEngine.ShowStanding(rank, myRank, #verdicts) then
			local racer = if v.userId then Players:GetPlayerByUserId(v.userId) else nil
			local name = if rank == myRank
				then tr("YOU")
				elseif racer then racer.Name:sub(1, 12)
				elseif v.userId then tr("PLAYER")
				else "AI"
			local result = if v.incompleteReason
				then (if eventId == "ev07_reflex_sniper" or eventId == "ev08_hyper_hurdle"
					then tr("NOT ENOUGH HITS")
					elseif v.incompleteReason == "TIMEOUT" then tr("TIME UP")
					else tr("NO START"))
				elseif v.verdict == "NEW_WORLD_RECORD" then tr("RECORD")
				elseif v.verdict == "QUALIFIED" then tr("QUALIFIED")
				else tr("OFF PACE")
			table.insert(
				lines,
				string.format(
					"#%d  L%d  %-12s  %s  %s",
					rank,
					v.laneIndex,
					name,
					if v.incompleteReason then "  --  " else fmtScore(v.scoreValue),
					result
				)
			)
		end
	end

	if self._standingsLabel then
		self._standingsLabel.Text = table.concat(lines, "\n")
	end

	if self._retryBtn then
		self._retryBtn.Visible = visibility.verdictRetry
	end
	if self._cupStatus then
		self._cupStatus.Visible = visibility.verdictCupStatus
		if visibility.verdictCupStatus and cup and not cup.rows then
			local eliminated = spectatorMode
				or (cup.eliminatedUserIds and cup.eliminatedUserIds[tostring(localUserId)])
			local pack = Catalog.packs[cup.eventId]
			local nextEvent = if pack then tr(pack.label) else ""
			self._cupStatus.Text = if cup.isComplete
				then (if cup.championName
					then tr("CUP WINNER  •  ") .. cup.championName
					else tr("CUP COMPLETE"))
				else string.format(
					tr("%s  •  ROUND %d/%d  •  %s"),
					if eliminated then tr("WATCH NEXT") else tr("ADVANCED"),
					cup.roundIndex,
					cup.totalRounds,
					nextEvent
				)
		end
	end

	if spectatorMode and self._headline and self._nearMissLabel and self._rewardLabel then
		self._headline.Text = tr("KNOCKOUT ROUND RESULTS")
		self._headline.TextColor3 = UITheme.Colors.AccentGold
		local topEntry = verdicts[1]
		self._nearMissLabel.Text = if topEntry and not topEntry.incompleteReason
			then string.format(
				tr("ROUND LEADER: LANE %d (%s)"),
				topEntry.laneIndex,
				fmtScore(topEntry.scoreValue)
			)
			else tr("SPECTATOR VIEW — TOURNAMENT STANDINGS")
		self._rewardLabel.Text = tr("SPECTATOR MODE — READ ONLY")
	elseif localVerdict and self._headline and self._nearMissLabel and self._rewardLabel then
		if
			localVerdict.incompleteReason
			and (eventId == "ev07_reflex_sniper" or eventId == "ev08_hyper_hurdle")
		then
			self._headline.Text = tr("NOT ENOUGH HITS")
			self._headline.TextColor3 = UITheme.Colors.AccentGold
			self._nearMissLabel.Text = if eventId == "ev07_reflex_sniper"
				then tr("Hit both sides. Skip X")
				else tr("Jump once per gold gate")
		elseif localVerdict.incompleteReason == "TIMEOUT" then
			self._headline.Text = tr("TIME UP")
			self._headline.TextColor3 = UITheme.Colors.AccentGold
			self._nearMissLabel.Text = if eventId == "ev02_tower_breaker"
				then tr("Alternate hits and smash when the meter fills.")
				else tr("Keep alternating LEFT and RIGHT to reach the finish.")
		elseif localVerdict.incompleteReason then
			self._headline.Text = tr("NO START")
			self._headline.TextColor3 = UITheme.Colors.AccentGold
			self._nearMissLabel.Text = tr("After GO, alternate LEFT and RIGHT to build speed.")
		elseif localVerdict.verdict == "NEW_WORLD_RECORD" then
			self._headline.Text =
				string.format(tr("NEW WORLD RECORD! %s"), fmtScore(localVerdict.scoreValue))
			self._headline.TextColor3 = UITheme.Colors.AccentGold
			self._nearMissLabel.Text = tr("UNBELIEVABLE PACE — RECORD SAVED!")
		elseif localVerdict.verdict == "QUALIFIED" then
			self._headline.Text =
				string.format(tr("QUALIFIED!  %s"), fmtScore(localVerdict.scoreValue))
			self._headline.TextColor3 = UITheme.Colors.PositiveGreen
			if eventId == "slice_01_turbo_sprint" or not localVerdict.nearMissDelta then
				self._nearMissLabel.Text = tr("Target cleared! Beat your time next run.")
			elseif localVerdict.nearMissDelta ~= nil then
				self._nearMissLabel.Text = string.format(
					tr("ONLY %s FROM WORLD RECORD (%s)!"),
					fmtScore(localVerdict.nearMissDelta),
					fmtScore(localVerdict.worldRecord)
				)
			end
		else
			self._headline.Text =
				string.format(tr("DISQUALIFIED  %s"), fmtScore(localVerdict.scoreValue))
			self._headline.TextColor3 = UITheme.Colors.AlertCrimson
			local delta = localVerdict.nearMissDelta or 0
			local tip = if eventId == "ev01_aero_glider"
				then tr("Launch in the sweet spot.")
				elseif eventId == "ev02_tower_breaker" then tr("Time your power smash.")
				elseif eventId == "ev07_reflex_sniper" then tr("Match the side. Hold on X")
				elseif eventId == "ev08_hyper_hurdle" then tr("Jump on gold")
				else tr("Keep your rhythm.")
			self._nearMissLabel.Text = string.format(tr("%s to qualify. %s"), fmtScore(delta), tip)
		end

		if previousBest and localVerdict.verdict == "QUALIFIED" then
			local delta = math.abs(previousBest - localVerdict.scoreValue)
			local improved = personalBestByLane and personalBestByLane[localVerdict.laneIndex]
			local gap = if delta < (if unit == "m" then 0.05 else 0.005)
				then tr("Photo finish!")
				elseif improved then tr("Improved by ") .. fmtScore(delta)
				else fmtScore(delta) .. tr(" from your best")
			self._nearMissLabel.Text =
				string.format(tr("%s   |   Previous best %s"), gap, fmtScore(previousBest))
		end
		if eventId == "slice_01_turbo_sprint" and not localVerdict.incompleteReason then
			local ahead = verdicts[myRank - 1]
			local behind = verdicts[myRank + 1]
			local rival = ahead or behind
			if rival and not rival.incompleteReason then
				local gap = math.abs(localVerdict.scoreValue - rival.scoreValue)
				local hint = if gap < 0.005
					then tr("Tied time • lane tiebreak")
					elseif ahead then string.format(tr("%.2fs behind #%d"), gap, myRank - 1)
					else string.format(tr("Won by %.2fs"), gap)
				local detail = self._nearMissLabel.Text
				local otherRank = VerdictEngine.ClosestPlayer(verdicts, myRank)
				if otherRank then
					local other = verdicts[otherRank]
					local opponent = if other.userId
						then Players:GetPlayerByUserId(other.userId)
						else nil
					local name = if opponent
						then opponent.Name:sub(1, 12)
						else "Lane " .. other.laneIndex
					local margin = math.abs(localVerdict.scoreValue - other.scoreValue)
					local comparison = if margin < 0.005
						then tr("Tie with ") .. name
						else string.format(
							tr("%.2fs %s %s"),
							margin,
							if myRank < otherRank then tr("ahead of") else tr("behind"),
							name
						)
					if otherRank == myRank - 1 or (myRank == 1 and otherRank == 2) then
						hint = comparison
					elseif not previousBest and localVerdict.verdict == "QUALIFIED" then
						detail = comparison
					else
						hint = string.format(
							tr("%.2fs to #%d  |  %s"),
							gap,
							if ahead then myRank - 1 else 2,
							comparison
						)
					end
				end
				self._nearMissLabel.Text = string.format("#%d  •  %s\n%s", myRank, hint, detail)
			end
		end
		local coins = coinsByLane[localVerdict.laneIndex] or 0
		local medals = if medalsByLane then (medalsByLane[localVerdict.laneIndex] or 0) else 0
		local isPb = personalBestByLane ~= nil
			and personalBestByLane[localVerdict.laneIndex] == true
		local parts: { string } = { string.format(tr("+%d Apex Coins Earned"), coins) }
		if medals > 0 then
			table.insert(parts, string.format(tr("+%d Apex Medals!"), medals))
		end
		if isPb then
			table.insert(parts, tr("NEW PERSONAL BEST!"))
		end
		self._rewardLabel.Text = if localVerdict.incompleteReason
			then tr("No race rewards this time")
			else table.concat(parts, "  |  ")
	end

	if self._standingsLabel then
		self._standingsLabel.TextSize = 16
	end
	if cup and cup.rows and self._headline and self._nearMissLabel and self._standingsLabel then
		local final = cup.index == cup.total
		local summary = CupSummary.Render(
			cup,
			tostring(localUserId),
			if localVerdict and not localVerdict.incompleteReason
				then fmtScore(localVerdict.scoreValue)
				else nil,
			tr,
			cup
		)
		self._headline.Text = summary.title
		self._headline.TextColor3 = if summary.winner
			then UITheme.Colors.PositiveGreen
			else UITheme.Colors.AccentGold
		local size = if cup.grandPrix then cup.fieldSize else #cup.rows
		self._standingsLabel.TextSize = if size <= 3 then 20 elseif size <= 4 then 18 else 15
		self._standingsLabel.Text = summary.standings
		self._nearMissLabel.Text = summary.hint
		if self._cupStatus then
			local nextPack = Catalog.packs[cup.nextEvent]
			self._cupStatus.Text = if nextPack
				then string.format(
					"%s • %s / %s",
					if cup.index + 1 == cup.total then tr("FINAL") else tr("NEXT"),
					tr(nextPack.short),
					tr(nextPack.hint)
				)
				elseif cup.grandPrix then tr("RESULT LOCKED  •  RETURNING TO LOBBY")
				else ""
		end
		if cup.grandPrix and self._rewardLabel then
			local history = tr("GRAND PRIX  •  FINAL")
			if final and not cup.void then
				for _, row in cup.rows do
					if row.id == tostring(localUserId) then
						history = string.format(
							tr("GP  •  %s  =  %s pts"),
							table.concat(row.history, " + "),
							tostring(row.points)
						)
					end
				end
			end
			self._rewardLabel.Text = if cup.void
				then tr("NO WINNER")
				elseif final then history
				else tr("GRAND PRIX  •  POINTS ONLY")
			if final or cup.void then
				self._lastGP = {
					title = summary.title,
					hint = summary.hint,
					standings = summary.standings,
					size = self._standingsLabel.TextSize,
					history = self._rewardLabel.Text,
				}
			end
		end
		if final and visibility.verdictRetry and self._retryBtn then
			self._retryBtn.Text = tr("REMATCH CUP")
		end
	end
	self._gui.Enabled = true
	if UserInputService.GamepadEnabled and visibility.verdictRetry and self._retryBtn then
		GuiService.SelectedObject = self._retryBtn
	end
end

function PodiumAndVerdictUI.UpdateReview(
	self: PodiumAndVerdictUIInstance,
	v: UIStateResolver.UIVisibilityMap
)
	local state = UIStateResolver.Review(v, self._lastGP ~= nil, self._reviewOpen)
	self._reviewOpen = state.card
	if self._reviewBtn then
		self._reviewBtn.Visible = state.button
		self._reviewBtn.Text = if state.card then tr("CLOSE RESULTS") else tr("LAST GRAND PRIX")
	end
	if v.verdictModal then
		return
	end
	if not state.card then
		self:Hide()
		return
	end
	local last = self._lastGP
	if self._headline then
		self._headline.Text = last.title
		self._headline.TextColor3 = UITheme.Colors.AccentGold
	end
	if self._nearMissLabel then
		self._nearMissLabel.Text = last.hint
	end
	if self._standingsLabel then
		self._standingsLabel.Text = last.standings
		self._standingsLabel.TextSize = last.size
	end
	if self._rewardLabel then
		self._rewardLabel.Text = last.history
	end
	if self._retryBtn then
		self._retryBtn.Visible = v.verdictRetry
	end
	if self._cupStatus then
		self._cupStatus.Visible = v.verdictCupStatus
	end
	if self._gui then
		self._gui.Enabled = state.card
	end
end

function PodiumAndVerdictUI.Hide(self: PodiumAndVerdictUIInstance)
	self:_resetRetryButton()
	if self._gui then
		self._gui.Enabled = false
		local sel = GuiService.SelectedObject
		if sel and sel:IsDescendantOf(self._gui) then
			GuiService.SelectedObject = nil
		end
	end
end

function PodiumAndVerdictUI.Destroy(self: PodiumAndVerdictUIInstance)
	self._janitor:Cleanup()
end

return PodiumAndVerdictUI
