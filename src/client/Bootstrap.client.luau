--!strict
-- Single Client Entry Point (Deterministic Init -> Start Lifecycle)
-- Wires InputAdapter, ClientPredictor, RivalInterpolator, GhostRenderer, CameraDirector,
-- VfxManager, AudioHapticsManager, HUD, Shop, Retention & Verdict UI.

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
local HudController = require(script.Parent.UI.HudController)
local PodiumAndVerdictUI = require(script.Parent.UI.PodiumAndVerdictUI)
local ShopAndLoadoutUI = require(script.Parent.UI.ShopAndLoadoutUI)
local ModeAndRetentionUI = require(script.Parent.UI.ModeAndRetentionUI)

local remotes = Remotes.WaitForClient()
local localPlayer = Players.LocalPlayer

local inputAdapter = InputAdapter.new()
local predictor = ClientPredictor.new()
local interpolator = RivalInterpolator.new()
local ghostRenderer = GhostRenderer.new()
local cameraDirector = CameraDirector.new()
local vfxManager = VfxManager.new()
local audioHaptics = AudioHapticsManager.new()
local hud = HudController.new()
local verdictUI = PodiumAndVerdictUI.new()
local shopUI = ShopAndLoadoutUI.new()
local retentionUI = ModeAndRetentionUI.new()

local localLaneIndex = 1
local currentPhase = "LOBBY"
local activeEventId = "slice_01_turbo_sprint"
local activeModeId = "CASUAL_HEAT"
local equippedArchetypeId = "archetype_allrounder"
local lastRoundNumber = -1
local phaseStartClock = os.clock()
local lastTournamentState: any = nil
local lastLrMask = GameTypes.ACTION_NONE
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

-- 1. Init Phase
inputAdapter:Init(remotes.MashPulse, function(actionMask: number)
	local isCleanAlt = false
	if activeEventId == "slice_01_turbo_sprint" then
		isCleanAlt = predictor:OnLocalPulse(actionMask)
	elseif actionMask == GameTypes.ACTION_LEFT or actionMask == GameTypes.ACTION_RIGHT then
		isCleanAlt = (lastLrMask == GameTypes.ACTION_NONE or lastLrMask ~= actionMask)
		lastLrMask = actionMask
	end

	-- Deliverable 9 & 11: Immediate Visual Cadence Echo + Pitch-Escalating Audio/Haptics for PC & Mobile!
	hud:OnPadPulse(actionMask, isCleanAlt)
	local _, _, comboStacks = predictor:GetState()
	audioHaptics:OnTapPulse(actionMask, isCleanAlt, comboStacks)
end)

hud:Init(function(actionMask: number)
	inputAdapter:EmitPulse(actionMask)
end, function()
	local q = vfxManager:CycleQuality()
	cameraDirector:SetVfxQuality(q :: CameraDirector.VfxQualityLevel)
	remotes.PurchaseRequest:FireServer({ action = "set_vfx_quality", vfxQuality = q })
	return q
end)

verdictUI:Init(function()
	remotes.ActionCommit:FireServer({ actionId = "RETRY_HEAT" })
end)

shopUI:Init(function(action: string, category: string, itemId: string)
	remotes.PurchaseRequest:FireServer({
		action = action,
		category = category,
		itemId = itemId,
	})
end)

retentionUI:Init({
	onSelectMode = function(modeId: string)
		remotes.ModeSelect:FireServer({ modeId = modeId })
	end,
	onSelectEvent = function(eventId: string)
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
})

-- 2. Remote Subscriptions (Start Phase)
remotes.StateSync.OnClientEvent:Connect(function(state: any)
	if type(state) ~= "table" or type(state.phase) ~= "string" then
		return
	end

	local prevPhase = currentPhase
	local nextRound = if type(state.roundNumber) == "number"
		then state.roundNumber
		else lastRoundNumber
	local phaseChanged = (state.phase ~= prevPhase) or (nextRound ~= lastRoundNumber)
	currentPhase = state.phase
	lastRoundNumber = nextRound
	if phaseChanged then
		phaseStartClock = os.clock()
	end

	if type(state.modeId) == "string" then
		activeModeId = state.modeId
		retentionUI:SetActiveMode(state.modeId, state.selectedEventId)
	end
	retentionUI:SetQueuedSelection(state.queuedModeId, state.queuedEventId)

	-- Fix #1: Propagate activeEventId to ALL client simulation, rendering, camera, and HUD systems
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

	local isSpectating = (
		state.modeId == "KNOCKOUT_TOURNAMENT"
		and not inRoster
		and #activeLanes > 0
		and isTournamentSpectatorPanelAllowed(lastTournamentState)
	)
	cameraDirector:SetSpectatorMode(isSpectating, activeLanes)
	if isSpectating and lastTournamentState then
		retentionUI:UpdateSpectatorState(
			true,
			cameraDirector:GetSpectatorLane(),
			lastTournamentState.activeContestants,
			getLocalCheerPick(lastTournamentState)
		)
	else
		retentionUI:UpdateSpectatorState(false, 1, nil, nil)
	end

	if not phaseChanged then
		return
	end

	if currentPhase == "LOBBY" then
		setRaceCoreGuiHidden(false)
		verdictUI:Hide()
		shopUI:SetLobbyAllowed(true)
		retentionUI:SetLobbyAllowed(true)
		ghostRenderer:Clear()
		inputAdapter:SetRaceActive(false)
		predictor:SetActive(false)
		cameraDirector:SetRaceCameraActive(false)
		vfxManager:ResetHeat()
		hud:SetPhaseBanner("LOBBY — PREPARING HEAT...", false)
	elseif currentPhase == "COUNTDOWN" then
		setRaceCoreGuiHidden(true)
		verdictUI:Hide()
		shopUI:SetLobbyAllowed(false)
		retentionUI:SetLobbyAllowed(false)
		predictor:SetRunContext(activeModeId, equippedArchetypeId)
		predictor:ResetForHeat(localLaneIndex)
		interpolator:Reset()
		vfxManager:ResetHeat()
		hud:ResetCadence()
		lastLrMask = GameTypes.ACTION_NONE
		wasInOverdrive = false
		inputAdapter:SetRaceActive(false)
		inputAdapter:SetTouchControlsSuppressed(not isSpectating)
		cameraDirector:SetRaceCameraActive(true)
		hud:SetPhaseBanner(
			if isSpectating then "SPECTATING KNOCKOUT..." else "READY... SET...",
			not isSpectating
		)

		-- Deliverable 11: Crisp 3-2-1 countdown audio ticks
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
		inputAdapter:SetRaceActive(not isSpectating)
		predictor:SetActive(not isSpectating and activeEventId == "slice_01_turbo_sprint")
		if currentPhase == "GO_LAUNCH" then
			audioHaptics:PlayGoHorn()
		end
		hud:SetPhaseBanner(
			if isSpectating then "SPECTATOR CAM" else "GO!! MASH L <-> R!",
			not isSpectating
		)
	elseif currentPhase == "BRAKE_COAST" then
		setRaceCoreGuiHidden(true)
		shopUI:SetLobbyAllowed(false)
		retentionUI:SetLobbyAllowed(false)
		inputAdapter:SetRaceActive(false)
		predictor:SetActive(false)
		if not isSpectating then
			vfxManager:TriggerFinishExplosion(localLaneIndex)
			audioHaptics:PlayFinishChime()
		end
		hud:SetPhaseBanner("FINISH!", false)
	elseif currentPhase == "JUDGING" then
		setRaceCoreGuiHidden(false)
		shopUI:SetLobbyAllowed(true)
		retentionUI:SetLobbyAllowed(true)
		retentionUI:UpdateSpectatorState(false, 1, nil, nil)
		inputAdapter:SetRaceActive(false)
		vfxManager:ResetHeat()
		hud:SetPhaseBanner("VERDICT", false)
	elseif currentPhase == "RESET" then
		setRaceCoreGuiHidden(false)
		verdictUI:Hide()
		shopUI:SetLobbyAllowed(true)
		retentionUI:SetLobbyAllowed(true)
		retentionUI:UpdateSpectatorState(false, 1, nil, nil)
		ghostRenderer:Clear()
		cameraDirector:SetRaceCameraActive(false)
		vfxManager:ResetHeat()
		hud:SetPhaseBanner("RESETTING ARENA...", false)
	end
end)

remotes.ProfileSync.OnClientEvent:Connect(function(profilePayload: any)
	if type(profilePayload) ~= "table" then
		return
	end
	shopUI:UpdateProfile(profilePayload)
	retentionUI:UpdateProfile(profilePayload)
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
	end
end)

remotes.PolicySync.OnClientEvent:Connect(function(policyPayload: any)
	shopUI:UpdatePolicyFlags(policyPayload)
end)

remotes.GhostSync.OnClientEvent:Connect(function(ghostPayload: any)
	ghostRenderer:SetGhostPayload(ghostPayload, localLaneIndex)
end)

remotes.TournamentSync.OnClientEvent:Connect(function(tPayload: any)
	lastTournamentState = tPayload
	-- Fix #5: Cleanly hide SpectatorCheerPanel when tournament is inactive or complete (JUDGING after Final)
	if not isTournamentSpectatorPanelAllowed(tPayload) then
		retentionUI:UpdateSpectatorState(false, 1, nil, nil)
		return
	end
	if localPlayer then
		local eliminated = isLocalEliminated(tPayload)
		retentionUI:UpdateSpectatorState(
			eliminated,
			cameraDirector:GetSpectatorLane(),
			tPayload.activeContestants,
			getLocalCheerPick(tPayload)
		)
	end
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
	verdictUI:ShowVerdicts(
		localPlayer.UserId,
		payload.verdicts or {},
		payload.coinsAwardedByLane or {},
		payload.personalBestByLane,
		payload.scoreUnit,
		payload.medalsAwardedByLane
	)
end)

-- 3. 60fps RenderStepped Visual Loop
RunService.RenderStepped:Connect(function(dt: number)
	local safeDt = math.min(dt, 0.1)
	local isActive = (currentPhase == "ACTIVE" or currentPhase == "GO_LAUNCH")
	local isSpectating = cameraDirector:IsSpectating()
	local isTurboSprint = (activeEventId == "slice_01_turbo_sprint")

	if isActive and not isSpectating and isTurboSprint then
		predictor:Step(safeDt)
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

	-- Deliverable 11: Trigger Overdrive sonic boom once on rising edge
	if isActive and not isSpectating and inOverdrive and not wasInOverdrive then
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
	end

	if isActive then
		local elapsed = math.max(0, os.clock() - phaseStartClock)
		ghostRenderer:Step(elapsed)

		local secondaryNorm = if activeEventId == "ev01_aero_glider"
			then interpolator:GetLocalGliderAngleNorm(followLane, ev01AngleMin, ev01AngleMax)
			elseif activeEventId == "ev02_tower_breaker" then speedNorm
			else interpolator:GetMaglevPosNorm()

		hud:UpdateTelemetry(elapsed, posNorm, secondaryNorm, speedNorm, comboStacks, inOverdrive)
	end
end)

print("[ClientBootstrap] Hyper Stride: Apex Games Client Online (Phase 3D White-Box Polish)")
