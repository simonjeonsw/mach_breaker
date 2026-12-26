--!strict
-- Single Client Entry Point (Deterministic Init -> Start Lifecycle)
-- Phase 3E: Opt-in Helios Lobby Hub Queue/Party UI, non-participant Lobby camera protection,
-- mutual Shop/Daily drawer exclusion, DisplayOrder hierarchy, Shop ProximityPrompt trigger,
-- and unified pitch-escalating audio across Ev00, Ev01, and Ev02.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")

local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local NetworkSchema = require(ReplicatedStorage.Shared.Types.NetworkSchema)
local Remotes = require(ReplicatedStorage.Shared.Network.Remotes)

local InputAdapter = require(script.Parent.Input.InputAdapter)
local ClientPredictor = require(script.Parent.Simulation.ClientPredictor)
local RivalInterpolator = require(script.Parent.Simulation.RivalInterpolator)
local GhostRenderer = require(script.Parent.Simulation.GhostRenderer)
local CameraDirector = require(script.Parent.Feedback.CameraDirector)
local VfxManager = require(script.Parent.Feedback.VfxManager)
local AudioHapticsManager = require(script.Parent.Feedback.AudioHapticsManager)
local RunnerAnimator = require(script.Parent.Feedback.RunnerAnimator)
local MiniCompanionController = require(script.Parent.Feedback.MiniCompanionController)
local HudController = require(script.Parent.UI.HudController)
local PodiumAndVerdictUI = require(script.Parent.UI.PodiumAndVerdictUI)
local ShopAndLoadoutUI = require(script.Parent.UI.ShopAndLoadoutUI)
local ModeAndRetentionUI = require(script.Parent.UI.ModeAndRetentionUI)
local QueueAndPartyUI = require(script.Parent.UI.QueueAndPartyUI)
local StudioDevInspectorUI = require(script.Parent.UI.StudioDevInspectorUI)
local ToastNotificationUI = require(script.Parent.UI.ToastNotificationUI)

local remotes = Remotes.WaitForClient()
local localPlayer = Players.LocalPlayer

local inputAdapter = InputAdapter.new()
local predictor = ClientPredictor.new()
local interpolator = RivalInterpolator.new()
local ghostRenderer = GhostRenderer.new()
local cameraDirector = CameraDirector.new()
local vfxManager = VfxManager.new()
local audioHaptics = AudioHapticsManager.new()
local runnerAnimator = RunnerAnimator.new()
local miniCompanion = MiniCompanionController.new()
local hud = HudController.new()
local verdictUI = PodiumAndVerdictUI.new()
local shopUI = ShopAndLoadoutUI.new()
local retentionUI = ModeAndRetentionUI.new()
local queuePartyUI = QueueAndPartyUI.new()
local devInspectorUI = StudioDevInspectorUI.new()
local toastUI = ToastNotificationUI.new()

local localLaneIndex = 1
local localInHeat = false
local currentPhase = "LOBBY"
local activeEventId = "slice_01_turbo_sprint"
local activeModeId = "CASUAL_HEAT"
local lastStateModeId = "CASUAL_HEAT"
local lastActiveLanes: { number } = {}
local localPreferredModeId = "CASUAL_HEAT"
local localPreferredEventId = "slice_01_turbo_sprint"
local hasInitialProfileModeSync = false
local hasManualModeSelection = false
local equippedArchetypeId = "archetype_allrounder"
local audioMuted = false
local lastRoundNumber = -1
local phaseStartClock = os.clock()
local lastTournamentState: any = nil
local lastLrMask = GameTypes.ACTION_NONE
local clientAltStreak = 0
local wasInOverdrive = false
local countdownToken = 0

-- Read Ev01 angle bounds once from ActiveProfile (zero magic numbers)
local ev01AngleMin = 15.0
local ev01AngleMax = 65.0
for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
	if ev.id == "ev01_aero_glider" then
		ev01AngleMin = (ev.parameters.angleMinDeg :: number?) or ev01AngleMin
		ev01AngleMax = (ev.parameters.angleMaxDeg :: number?) or ev01AngleMax
		break
	end
end

local function setRaceCoreGuiHidden(hidden: boolean)
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, not hidden)
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Chat, not hidden)
	end)
end

local function setRaceHudVisible(visible: boolean)
	hud:SetRaceHudVisible(visible)
	devInspectorUI:SetRaceHudOverlap(visible)
	toastUI:SetRaceHudVisible(visible)
end

local function applyCosmeticsToVfx(equippedAuraId: string, equippedFinishId: string)
	for _, aura in ipairs(ActiveProfile.cosmeticAuras) do
		if aura.id == equippedAuraId then
			vfxManager:SetAuraColors(aura.primaryHex, aura.secondaryHex)
			break
		end
	end
	for _, fx in ipairs(ActiveProfile.finishExplosions) do
		if fx.id == equippedFinishId then
			vfxManager:SetFinishVfxColor(fx.primaryHex)
			break
		end
	end
end

local function getLocalCheerPick(tState: any): string?
	if not localPlayer or type(tState) ~= "table" or type(tState.cheerPicks) ~= "table" then
		return nil
	end
	local uidStr = tostring(localPlayer.UserId)
	return tState.cheerPicks[uidStr] or tState.cheerPicks[localPlayer.UserId]
end

local function isLocalEliminated(tState: any): boolean
	if not localPlayer or type(tState) ~= "table" or type(tState.eliminatedUserIds) ~= "table" then
		return false
	end
	local uidStr = tostring(localPlayer.UserId)
	return tState.eliminatedUserIds[uidStr] == true
		or tState.eliminatedUserIds[localPlayer.UserId] == true
end

local function isTournamentSpectatorPanelAllowed(tState: any): boolean
	if type(tState) ~= "table" then
		return false
	end
	if tState.active ~= true or tState.isComplete == true then
		return false
	end
	if currentPhase == "LOBBY" or currentPhase == "JUDGING" or currentPhase == "RESET" then
		return false
	end
	return true
end

local function isKnockoutSpectatorInSession(): boolean
	return lastStateModeId == "KNOCKOUT_TOURNAMENT"
		and not localInHeat
		and #lastActiveLanes > 0
		and isLocalEliminated(lastTournamentState)
end

-- TASK-041 [P0-1] & TASK-046 [P0-3]: Single deterministic spectator & Lobby reconciliation helper invoked from
-- BOTH StateSync and TournamentSync so packet arrival ordering never hijacks non-participating Lobby players,
-- while allowing eliminated Knockout spectators to view JUDGING round verdicts in read-only mode!
local function reconcileSpectatorAndLobbyState(): boolean
	local isSpectating = (
		isKnockoutSpectatorInSession() and isTournamentSpectatorPanelAllowed(lastTournamentState)
	)
	local isSpectatorJudging = (currentPhase == "JUDGING" and isKnockoutSpectatorInSession())
	cameraDirector:SetSpectatorMode(isSpectating, lastActiveLanes)
	if isSpectating and lastTournamentState then
		retentionUI:UpdateSpectatorState(
			true,
			cameraDirector:GetSpectatorLane(),
			lastTournamentState.activeContestants,
			getLocalCheerPick(lastTournamentState)
		)
		if
			currentPhase == "COUNTDOWN"
			or currentPhase == "GO_LAUNCH"
			or currentPhase == "ACTIVE"
			or currentPhase == "BRAKE_COAST"
		then
			setRaceCoreGuiHidden(true)
			verdictUI:Hide()
			retentionUI:SetBarsHiddenForVerdict(false)
			shopUI:SetLobbyAllowed(false)
			retentionUI:SetLobbyAllowed(false)
			queuePartyUI:SetLobbyAllowed(false)
			inputAdapter:SetRaceActive(false)
			predictor:SetActive(false)
			cameraDirector:SetRaceCameraActive(true)
			setRaceHudVisible(true)
			hud:SetPhaseBanner(
				if currentPhase == "COUNTDOWN"
					then "SPECTATING KNOCKOUT..."
					elseif currentPhase == "BRAKE_COAST" then "FINISH!"
					else "SPECTATOR CAM",
				false
			)
		end
	elseif isSpectatorJudging then
		retentionUI:UpdateSpectatorState(false, 1, nil, nil)
		setRaceCoreGuiHidden(false)
		retentionUI:SetBarsHiddenForVerdict(true)
		shopUI:SetLobbyAllowed(false)
		retentionUI:SetLobbyAllowed(false)
		queuePartyUI:SetLobbyAllowed(false)
		inputAdapter:SetRaceActive(false)
		predictor:SetActive(false)
		setRaceHudVisible(false)
		hud:SetPhaseBanner("VERDICT", false)
	else
		retentionUI:UpdateSpectatorState(false, 1, nil, nil)
		if not localInHeat then
			setRaceCoreGuiHidden(false)
			verdictUI:Hide()
			retentionUI:SetBarsHiddenForVerdict(false)
			shopUI:SetLobbyAllowed(true)
			retentionUI:SetLobbyAllowed(true)
			queuePartyUI:SetLobbyAllowed(true)
			ghostRenderer:Clear()
			inputAdapter:SetRaceActive(false)
			predictor:SetActive(false)
			cameraDirector:SetRaceCameraActive(false)
			vfxManager:ResetHeat()
			setRaceHudVisible(false)
			hud:SetPhaseBanner(
				if currentPhase == "LOBBY"
					then "HELIOS LOBBY — BOARD A NORTH LAUNCH POD!"
					else "HEAT IN PROGRESS — BROWSE OR BOARD A POD!",
				false
			)
		end
	end
	return isSpectating
end

-- 1. Init Phase
inputAdapter:Init(remotes.MashPulse, function(actionMask: number)
	local isCleanAlt = false
	local pitchStreak = 0
	if activeEventId == "slice_01_turbo_sprint" then
		isCleanAlt = predictor:OnLocalPulse(actionMask)
		local _, _, comboStacks = predictor:GetState()
		pitchStreak = comboStacks
	elseif actionMask == GameTypes.ACTION_LEFT or actionMask == GameTypes.ACTION_RIGHT then
		-- Fix #9 (TASK-040): Track clean client alternating streak so Ev01 & Ev02 tap audio escalates pitch!
		isCleanAlt = (lastLrMask == GameTypes.ACTION_NONE or lastLrMask ~= actionMask)
		lastLrMask = actionMask
		if isCleanAlt then
			clientAltStreak = math.min(12, clientAltStreak + 1)
		else
			clientAltStreak = math.max(0, clientAltStreak - 2)
		end
		pitchStreak = clientAltStreak
	end

	hud:OnPadPulse(actionMask, isCleanAlt)
	audioHaptics:OnTapPulse(actionMask, isCleanAlt, pitchStreak)
end)

hud:Init(function(actionMask: number)
	if actionMask == GameTypes.ACTION_LEFT then
		inputAdapter:EmitDirectionalPulse("LEFT")
	elseif actionMask == GameTypes.ACTION_RIGHT then
		inputAdapter:EmitDirectionalPulse("RIGHT")
	else
		inputAdapter:EmitPulse(actionMask)
	end
end, function()
	local q = vfxManager:CycleQuality()
	cameraDirector:SetVfxQuality(q :: CameraDirector.VfxQualityLevel)
	remotes.PurchaseRequest:FireServer({ action = "set_vfx_quality", vfxQuality = q })
	return q
end, function()
	audioMuted = not audioMuted
	audioHaptics:SetMuted(audioMuted)
	remotes.PurchaseRequest:FireServer({ action = "set_audio_muted", audioMuted = audioMuted })
	return audioMuted
end)

verdictUI:Init(function()
	remotes.ActionCommit:FireServer({ actionId = "RETRY_HEAT" })
end)

-- Fix #4 (TASK-040): Mutual Drawer Exclusion (opening Shop closes Daily Quests and vice versa)
shopUI:Init(function(action: string, category: string, itemId: string)
	remotes.PurchaseRequest:FireServer({
		action = action,
		category = category,
		itemId = itemId,
	})
end, function()
	retentionUI:CloseDrawer()
end)

retentionUI:Init({
	onSelectMode = function(modeId: string)
		localPreferredModeId = modeId
		hasManualModeSelection = true
		remotes.ModeSelect:FireServer({ modeId = modeId })
	end,
	onSelectEvent = function(eventId: string)
		localPreferredEventId = eventId
		remotes.EventSelect:FireServer({ eventId = eventId })
	end,
	onClaimQuest = function(questId: string)
		remotes.QuestClaim:FireServer({ questId = questId })
	end,
	onCheerPick = function(contestantId: string)
		remotes.CheerPick:FireServer({ contestantId = contestantId })
	end,
	onCycleSpectator = function(delta: number)
		local lane = cameraDirector:CycleSpectatorTarget(delta)
		if isTournamentSpectatorPanelAllowed(lastTournamentState) and localPlayer then
			retentionUI:UpdateSpectatorState(
				cameraDirector:IsSpectating(),
				lane,
				lastTournamentState.activeContestants,
				getLocalCheerPick(lastTournamentState)
			)
		end
	end,
	onDailyDrawerOpened = function()
		shopUI:CloseDrawer()
	end,
})

queuePartyUI:Init({
	onQuickJoin = function()
		remotes.QueueAction:FireServer({
			action = "join",
			modeId = localPreferredModeId,
			eventId = localPreferredEventId,
		})
	end,
	onStartNow = function()
		remotes.QueueAction:FireServer({ action = "start_now" })
	end,
	onLeaveQueue = function()
		remotes.QueueAction:FireServer({ action = "leave" })
	end,
	onCreateParty = function()
		remotes.PartyAction:FireServer({ action = "create" })
	end,
	onJoinParty = function(roomCode: string)
		remotes.PartyAction:FireServer({ action = "join", roomCode = roomCode })
	end,
	onLeaveParty = function()
		remotes.PartyAction:FireServer({ action = "leave" })
	end,
})

devInspectorUI:Init({
	onTeleport = function(target: "LOBBY" | "DP_SHOWCASE" | "ARENA")
		remotes.DevInspect:FireServer({ action = "teleport", target = target })
	end,
	onToggleAutoQueue = function(nextPaused: boolean)
		remotes.DevInspect:FireServer({ action = "set_auto_queue_paused", paused = nextPaused })
	end,
})

toastUI:Init()

-- Client-side network-owner impulse handler for Lobby Aero Leap Pad (TrainingLeapVelocityY attribute)
local lastLocalLeapAt = 0
local function bindCharacterTrainingPads(char: Model)
	local hrp = char:WaitForChild("HumanoidRootPart", 5)
	local hum = char:WaitForChild("Humanoid", 5)
	if not (hrp and hrp:IsA("BasePart") and hum and hum:IsA("Humanoid")) then
		return
	end
	local function onTouched(hit: BasePart)
		local leapVel = hit:GetAttribute("TrainingLeapVelocityY")
		if type(leapVel) ~= "number" or leapVel <= 0 then
			return
		end
		if localInHeat or cameraDirector:IsSpectating() then
			return
		end
		local now = os.clock()
		if (now - lastLocalLeapAt) < 1.2 then
			return
		end
		lastLocalLeapAt = now
		hum:ChangeState(Enum.HumanoidStateType.Jumping)
		local curVel = hrp.AssemblyLinearVelocity
		hrp.AssemblyLinearVelocity = Vector3.new(curVel.X, leapVel, curVel.Z)
	end
	for _, part in ipairs(char:GetChildren()) do
		if part:IsA("BasePart") then
			part.Touched:Connect(onTouched)
		end
	end
	char.ChildAdded:Connect(function(child: Instance)
		if child:IsA("BasePart") then
			child.Touched:Connect(onTouched)
		end
	end)
end

if localPlayer then
	localPlayer.CharacterAdded:Connect(bindCharacterTrainingPads)
	if localPlayer.Character then
		task.spawn(bindCharacterTrainingPads, localPlayer.Character)
	end
end

-- 2. Remote Subscriptions (Start Phase)
remotes.ClientNotice.OnClientEvent:Connect(function(payload: any)
	if type(payload) ~= "table" or type(payload.message) ~= "string" then
		return
	end
	local kind = if type(payload.kind) == "string" then payload.kind else "INFO"
	local dur = if type(payload.durationSec) == "number" then payload.durationSec else nil
	toastUI:ShowToast(kind, payload.message, dur)
end)
remotes.DevInspect.OnClientEvent:Connect(function(payload: any)
	if type(payload) ~= "table" then
		return
	end
	if type(payload.autoQueuePaused) == "boolean" then
		devInspectorUI:SetAutoQueuePaused(payload.autoQueuePaused)
	end
end)

remotes.OpenShop.OnClientEvent:Connect(function()
	shopUI:OpenDrawer()
end)

remotes.QueueSync.OnClientEvent:Connect(function(qPayload: any)
	if localPlayer then
		queuePartyUI:UpdateQueueState(localPlayer.UserId, qPayload)
		local uidStr = tostring(localPlayer.UserId)
		local myQueuedMode: string? = if type(qPayload) == "table"
				and type(qPayload.queuedByUser) == "table"
			then qPayload.queuedByUser[uidStr]
			else nil
		retentionUI:SetQueueBoardedState(myQueuedMode ~= nil, myQueuedMode)
	end
	if type(qPayload) == "table" and type(qPayload.counts) == "table" then
		local totalQueued = 0
		for _, cnt in pairs(qPayload.counts) do
			if type(cnt) == "number" then
				totalQueued += cnt
			end
		end
		devInspectorUI:UpdateQueueCount(totalQueued)
	end
end)

remotes.StateSync.OnClientEvent:Connect(function(state: any)
	if type(state) ~= "table" or type(state.phase) ~= "string" then
		return
	end

	local prevPhase = currentPhase
	local nextRound = if type(state.roundNumber) == "number"
		then state.roundNumber
		else lastRoundNumber
	local isGoToActiveContinuation = (
		prevPhase == "GO_LAUNCH"
		and state.phase == "ACTIVE"
		and nextRound == lastRoundNumber
	)
	local phaseChanged = (state.phase ~= prevPhase) or (nextRound ~= lastRoundNumber)
	currentPhase = state.phase
	lastRoundNumber = nextRound
	devInspectorUI:UpdatePhase(currentPhase)
	if phaseChanged and not isGoToActiveContinuation then
		phaseStartClock = os.clock()
	end

	-- TASK-040B: StateSync updates activeModeId / activeEventId for the running heat ONLY,
	-- and NEVER overwrites localPreferredModeId / localPreferredEventId while browsing the Lobby!
	if type(state.modeId) == "string" then
		activeModeId = state.modeId
		lastStateModeId = state.modeId
	end
	retentionUI:SetQueuedSelection(state.queuedModeId, state.queuedEventId)

	if type(state.eventId) == "string" then
		activeEventId = state.eventId
		predictor:SetEventId(state.eventId)
		interpolator:SetEventId(state.eventId)
		ghostRenderer:SetEventId(state.eventId)
		hud:SetEventId(state.eventId)
		cameraDirector:SetEventId(state.eventId)
	end
	predictor:SetRunContext(activeModeId, equippedArchetypeId)

	local inRoster = false
	local activeLanes: { number } = {}
	if type(state.laneRoster) == "table" and localPlayer then
		for _, entry in ipairs(state.laneRoster) do
			table.insert(activeLanes, entry.laneIndex)
			if entry.userId == localPlayer.UserId then
				localLaneIndex = entry.laneIndex
				inRoster = true
				if type(entry.archetypeId) == "string" then
					equippedArchetypeId = entry.archetypeId
					predictor:SetRunContext(activeModeId, equippedArchetypeId)
				end
			end
		end
	end
	localInHeat = inRoster
	lastActiveLanes = activeLanes
	ghostRenderer:UpdateOccupiedLanes(localLaneIndex, lastActiveLanes)

	local isSpectating = reconcileSpectatorAndLobbyState()
	local isSpectatorJudging = (currentPhase == "JUDGING" and isKnockoutSpectatorInSession())

	if not phaseChanged then
		return
	end

	-- Part A (No Forced Hijacking): Players NOT in the active heat stay freely browsing HeliosLobbyHub!
	local isParticipating = inRoster or isSpectating or isSpectatorJudging

	if currentPhase == "LOBBY" or not isParticipating then
		setRaceCoreGuiHidden(false)
		verdictUI:Hide()
		retentionUI:SetBarsHiddenForVerdict(false)
		shopUI:SetLobbyAllowed(true)
		retentionUI:SetLobbyAllowed(true)
		queuePartyUI:SetLobbyAllowed(true)
		ghostRenderer:Clear()
		inputAdapter:SetRaceActive(false)
		predictor:SetActive(false)
		cameraDirector:SetRaceCameraActive(false)
		vfxManager:ResetHeat()
		runnerAnimator:Reset()
		setRaceHudVisible(false)
		hud:SetPhaseBanner(
			if currentPhase == "LOBBY"
				then "HELIOS LOBBY — BOARD A NORTH LAUNCH POD!"
				else "HEAT IN PROGRESS — BROWSE OR BOARD A POD!",
			false
		)
		return
	end

	if currentPhase == "COUNTDOWN" then
		setRaceCoreGuiHidden(true)
		verdictUI:Hide()
		retentionUI:SetBarsHiddenForVerdict(false)
		shopUI:SetLobbyAllowed(false)
		retentionUI:SetLobbyAllowed(false)
		queuePartyUI:SetLobbyAllowed(false)
		predictor:SetRunContext(activeModeId, equippedArchetypeId)
		predictor:ResetForHeat(localLaneIndex)
		interpolator:Reset()
		vfxManager:ResetHeat()
		runnerAnimator:Reset()
		hud:ResetCadence()
		lastLrMask = GameTypes.ACTION_NONE
		clientAltStreak = 0
		wasInOverdrive = false
		inputAdapter:SetRaceActive(false)
		inputAdapter:SetTouchControlsSuppressed(not isSpectating)
		cameraDirector:SetRaceCameraActive(true)
		setRaceHudVisible(true)
		hud:SetPhaseBanner(
			if isSpectating then "SPECTATING KNOCKOUT..." else "READY... SET...",
			not isSpectating
		)

		countdownToken += 1
		local myToken = countdownToken
		for step = 1, 3 do
			task.delay((step - 1) * 1.0, function()
				if countdownToken == myToken and currentPhase == "COUNTDOWN" then
					audioHaptics:PlayCountdownTick(step)
				end
			end)
		end
	elseif currentPhase == "GO_LAUNCH" or currentPhase == "ACTIVE" then
		setRaceCoreGuiHidden(true)
		shopUI:SetLobbyAllowed(false)
		retentionUI:SetLobbyAllowed(false)
		queuePartyUI:SetLobbyAllowed(false)
		local shouldRaceInputBeActive = not isSpectating
		if not shouldRaceInputBeActive then
			inputAdapter:SetRaceActive(false)
		elseif not inputAdapter:IsRaceActive() then
			inputAdapter:SetRaceActive(true)
		end
		predictor:SetActive(not isSpectating and activeEventId == "slice_01_turbo_sprint")
		if currentPhase == "GO_LAUNCH" then
			audioHaptics:PlayGoHorn()
		end
		setRaceHudVisible(true)
		hud:SetPhaseBanner(
			if isSpectating then "SPECTATOR CAM" else "GO!! MASH L <-> R!",
			not isSpectating
		)
	elseif currentPhase == "BRAKE_COAST" then
		setRaceCoreGuiHidden(true)
		shopUI:SetLobbyAllowed(false)
		retentionUI:SetLobbyAllowed(false)
		queuePartyUI:SetLobbyAllowed(false)
		inputAdapter:SetRaceActive(false)
		predictor:SetActive(false)
		if not isSpectating then
			vfxManager:TriggerFinishExplosion(localLaneIndex)
			audioHaptics:PlayFinishChime()
		end
		setRaceHudVisible(true)
		hud:SetPhaseBanner("FINISH!", false)
	elseif currentPhase == "JUDGING" then
		setRaceCoreGuiHidden(false)
		-- Fix #4 (TASK-040): Hide LobbyModeBar / LobbyEventBar while VerdictCard is open during JUDGING!
		retentionUI:SetBarsHiddenForVerdict(true)
		local allowLobbyDrawers = not isSpectatorJudging
		shopUI:SetLobbyAllowed(allowLobbyDrawers)
		retentionUI:SetLobbyAllowed(allowLobbyDrawers)
		queuePartyUI:SetLobbyAllowed(false)
		retentionUI:UpdateSpectatorState(false, 1, nil, nil)
		inputAdapter:SetRaceActive(false)
		vfxManager:ResetHeat()
		setRaceHudVisible(false)
		hud:SetPhaseBanner("VERDICT", false)
	elseif currentPhase == "RESET" then
		setRaceCoreGuiHidden(false)
		verdictUI:Hide()
		retentionUI:SetBarsHiddenForVerdict(false)
		shopUI:SetLobbyAllowed(true)
		retentionUI:SetLobbyAllowed(true)
		queuePartyUI:SetLobbyAllowed(true)
		retentionUI:UpdateSpectatorState(false, 1, nil, nil)
		ghostRenderer:Clear()
		cameraDirector:SetRaceCameraActive(false)
		vfxManager:ResetHeat()
		runnerAnimator:Reset()
		setRaceHudVisible(false)
		hud:SetPhaseBanner("RETURNING TO HELIOS LOBBY...", false)
	end
end)

remotes.ProfileSync.OnClientEvent:Connect(function(profilePayload: any)
	if type(profilePayload) ~= "table" then
		return
	end
	shopUI:UpdateProfile(profilePayload)
	retentionUI:UpdateProfile(profilePayload)
	if
		not hasInitialProfileModeSync
		and not hasManualModeSelection
		and type(profilePayload.modePreference) == "string"
	then
		hasInitialProfileModeSync = true
		localPreferredModeId = profilePayload.modePreference
	end
	retentionUI:SetActiveMode(localPreferredModeId, localPreferredEventId)
	if type(profilePayload.equippedArchetype) == "string" then
		equippedArchetypeId = profilePayload.equippedArchetype
		predictor:SetRunContext(activeModeId, equippedArchetypeId)
	end
	if
		type(profilePayload.equippedAura) == "string"
		and type(profilePayload.equippedFinishVfx) == "string"
	then
		applyCosmeticsToVfx(profilePayload.equippedAura, profilePayload.equippedFinishVfx)
	end
	if
		profilePayload.vfxQuality == "High"
		or profilePayload.vfxQuality == "Medium"
		or profilePayload.vfxQuality == "Low"
		or profilePayload.vfxQuality == "Off"
	then
		vfxManager:SetQuality(profilePayload.vfxQuality)
		cameraDirector:SetVfxQuality(profilePayload.vfxQuality)
		hud:SetVfxQualityLabel(profilePayload.vfxQuality)
	end
	if type(profilePayload.audioMuted) == "boolean" then
		audioMuted = profilePayload.audioMuted
		audioHaptics:SetMuted(audioMuted)
		hud:SetAudioMuted(audioMuted)
	end
	miniCompanion:SetEquippedCompanion(
		if type(profilePayload.equippedCompanionId) == "string"
			then profilePayload.equippedCompanionId
			else nil
	)
end)

remotes.PolicySync.OnClientEvent:Connect(function(policyPayload: any)
	shopUI:UpdatePolicyFlags(policyPayload)
end)

remotes.GhostSync.OnClientEvent:Connect(function(ghostPayload: any)
	ghostRenderer:SetGhostPayload(ghostPayload, localLaneIndex, lastActiveLanes)
end)

remotes.TournamentSync.OnClientEvent:Connect(function(tPayload: any)
	lastTournamentState = tPayload
	reconcileSpectatorAndLobbyState()
end)

remotes.ServerBroadcast.OnClientEvent:Connect(function(bPayload: any)
	if type(bPayload) ~= "table" then
		return
	end
	retentionUI:ShowBroadcastBanner(
		tostring(bPayload.kind or "NEW_WORLD_RECORD"),
		tostring(bPayload.title or ""),
		tostring(bPayload.subtitle or "")
	)
end)

remotes.RaceSnapshot.OnClientEvent:Connect(function(rawBuf: any)
	if type(rawBuf) ~= "buffer" or buffer.len(rawBuf) ~= NetworkSchema.RACE_SNAPSHOT_BYTES then
		return
	end
	local snapshot = NetworkSchema.UnpackRaceSnapshot(rawBuf)
	interpolator:IngestSnapshot(snapshot)
	predictor:ReconcileSnapshot(snapshot)
end)

remotes.VerdictSync.OnClientEvent:Connect(function(payload: any)
	if type(payload) ~= "table" or not localPlayer then
		return
	end
	local isSpecVerdict = (
		not localInHeat
		and (payload.modeId == "KNOCKOUT_TOURNAMENT" or lastStateModeId == "KNOCKOUT_TOURNAMENT")
		and isLocalEliminated(lastTournamentState)
	)
	if not localInHeat and not isSpecVerdict then
		return
	end
	retentionUI:SetBarsHiddenForVerdict(true)
	verdictUI:ShowVerdicts(
		localPlayer.UserId,
		payload.verdicts or {},
		payload.coinsAwardedByLane or {},
		payload.personalBestByLane,
		payload.scoreUnit,
		payload.medalsAwardedByLane,
		isSpecVerdict
	)
end)

-- 3. 60fps RenderStepped Visual Loop
RunService.RenderStepped:Connect(function(dt: number)
	local safeDt = math.min(dt, 0.1)
	local isActive = (currentPhase == "ACTIVE" or currentPhase == "GO_LAUNCH")
	local isSpectating = cameraDirector:IsSpectating()
	local isParticipating = localInHeat or isSpectating

	if not isParticipating then
		miniCompanion:Step(safeDt, currentPhase, activeModeId, false, false, localLaneIndex, 0)
		return
	end

	local isTurboSprint = (activeEventId == "slice_01_turbo_sprint")
	if isActive and not isSpectating and isTurboSprint then
		local currentLocalPos = predictor:GetState()
		local leaderPosNorm = interpolator:GetLeaderPosNorm(localLaneIndex, currentLocalPos)
		predictor:Step(safeDt, leaderPosNorm)
	end

	local followLane = if isSpectating then cameraDirector:GetSpectatorLane() else localLaneIndex
	local posNorm: number
	local speedNorm: number
	local comboStacks: number
	local inOverdrive: boolean

	if isTurboSprint and not isSpectating then
		posNorm, speedNorm, comboStacks, inOverdrive = predictor:GetState()
	else
		posNorm, speedNorm, inOverdrive = interpolator:GetLaneSnapshot(followLane)
		comboStacks = 0
	end

	-- TASK-041 [P1-5]: True rising-edge Overdrive / Power Smash audio detection (resets cleanly when not inOverdrive!)
	if not inOverdrive then
		wasInOverdrive = false
	elseif isActive and not isSpectating and not wasInOverdrive then
		wasInOverdrive = true
		audioHaptics:PlayOverdriveBoom()
	end

	interpolator:Step(
		safeDt,
		localLaneIndex,
		if isActive and not isSpectating and isTurboSprint then posNorm else nil
	)

	if currentPhase == "COUNTDOWN" or isActive or currentPhase == "BRAKE_COAST" then
		local runnerPos = interpolator:GetLaneWorldPosition(followLane)
		cameraDirector:Step(safeDt, runnerPos, speedNorm, inOverdrive)
		if not isSpectating then
			vfxManager:Step(safeDt, localLaneIndex, speedNorm, inOverdrive)
		end
		runnerAnimator:Step(currentPhase, activeEventId, function(laneIdx: number): number
			if isTurboSprint and not isSpectating and laneIdx == localLaneIndex then
				return speedNorm
			end
			local _, laneSpd = interpolator:GetLaneSnapshot(laneIdx)
			return laneSpd
		end)
	end

	miniCompanion:Step(
		safeDt,
		currentPhase,
		activeModeId,
		isParticipating,
		isSpectating,
		localLaneIndex,
		speedNorm
	)

	if isActive then
		local elapsed = math.max(0, os.clock() - phaseStartClock)
		ghostRenderer:Step(elapsed)

		if activeEventId == "ev01_aero_glider" then
			hud:SetGliderPhase(interpolator:GetLocalGliderPhase(followLane))
		end

		local secondaryNorm = if activeEventId == "ev01_aero_glider"
			then interpolator:GetLocalGliderAngleNorm(followLane, ev01AngleMin, ev01AngleMax)
			elseif activeEventId == "ev02_tower_breaker" then speedNorm
			else interpolator:GetMaglevPosNorm()

		hud:UpdateTelemetry(
			elapsed,
			posNorm,
			secondaryNorm,
			speedNorm,
			comboStacks,
			inOverdrive,
			safeDt
		)
	end
end)

print(
	"[ClientBootstrap] Hyper Stride: Apex Games Client Online (Phase 3F Production Hardened & Art-Ready)"
)
