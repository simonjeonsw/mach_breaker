--!strict
-- Single Client Entry Point (Deterministic Init -> Start Lifecycle)
-- Wires InputAdapter, ClientPredictor, RivalInterpolator, CameraDirector, VfxManager, HUD & Verdict UI.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local NetworkSchema = require(ReplicatedStorage.Shared.Types.NetworkSchema)
local Remotes = require(ReplicatedStorage.Shared.Network.Remotes)

local InputAdapter = require(script.Parent.Input.InputAdapter)
local ClientPredictor = require(script.Parent.Simulation.ClientPredictor)
local RivalInterpolator = require(script.Parent.Simulation.RivalInterpolator)
local CameraDirector = require(script.Parent.Feedback.CameraDirector)
local VfxManager = require(script.Parent.Feedback.VfxManager)
local HudController = require(script.Parent.UI.HudController)
local PodiumAndVerdictUI = require(script.Parent.UI.PodiumAndVerdictUI)
local ShopAndLoadoutUI = require(script.Parent.UI.ShopAndLoadoutUI)

local remotes = Remotes.WaitForClient()
local localPlayer = Players.LocalPlayer

local inputAdapter = InputAdapter.new()
local predictor = ClientPredictor.new()
local interpolator = RivalInterpolator.new()
local cameraDirector = CameraDirector.new()
local vfxManager = VfxManager.new()
local hud = HudController.new()
local verdictUI = PodiumAndVerdictUI.new()
local shopUI = ShopAndLoadoutUI.new()

local localLaneIndex = 1
local currentPhase = "LOBBY"
local phaseStartClock = os.clock()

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

-- 1. Init Phase
inputAdapter:Init(remotes.MashPulse, function(actionMask: number)
	predictor:OnLocalPulse(actionMask)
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

-- 2. Remote Subscriptions (Start Phase)
remotes.StateSync.OnClientEvent:Connect(function(state: any)
	if type(state) ~= "table" or type(state.phase) ~= "string" then
		return
	end
	currentPhase = state.phase
	phaseStartClock = os.clock()

	if type(state.laneRoster) == "table" and localPlayer then
		for _, entry in ipairs(state.laneRoster) do
			if entry.userId == localPlayer.UserId then
				localLaneIndex = entry.laneIndex
				break
			end
		end
	end

	if currentPhase == "LOBBY" then
		verdictUI:Hide()
		shopUI:SetLobbyAllowed(true)
		inputAdapter:SetRaceActive(false)
		predictor:SetActive(false)
		cameraDirector:SetRaceCameraActive(false)
		hud:SetPhaseBanner("LOBBY — PREPARING HEAT...", false)
	elseif currentPhase == "COUNTDOWN" then
		verdictUI:Hide()
		shopUI:SetLobbyAllowed(false)
		predictor:ResetForHeat(localLaneIndex)
		interpolator:Reset()
		vfxManager:ResetHeat()
		inputAdapter:SetRaceActive(false)
		inputAdapter:SetTouchControlsSuppressed(true)
		cameraDirector:SetRaceCameraActive(true)
		hud:SetPhaseBanner("READY... SET...", true)
	elseif currentPhase == "GO_LAUNCH" or currentPhase == "ACTIVE" then
		shopUI:SetLobbyAllowed(false)
		inputAdapter:SetRaceActive(true)
		predictor:SetActive(true)
		hud:SetPhaseBanner("GO!! MASH L <-> R!", true)
	elseif currentPhase == "BRAKE_COAST" then
		shopUI:SetLobbyAllowed(false)
		inputAdapter:SetRaceActive(false)
		predictor:SetActive(false)
		vfxManager:TriggerFinishExplosion(localLaneIndex)
		hud:SetPhaseBanner("FINISH!", false)
	elseif currentPhase == "JUDGING" then
		shopUI:SetLobbyAllowed(true)
		inputAdapter:SetRaceActive(false)
		hud:SetPhaseBanner("VERDICT", false)
	elseif currentPhase == "RESET" then
		verdictUI:Hide()
		shopUI:SetLobbyAllowed(true)
		cameraDirector:SetRaceCameraActive(false)
		hud:SetPhaseBanner("RESETTING ARENA...", false)
	end
end)

remotes.ProfileSync.OnClientEvent:Connect(function(profilePayload: any)
	if type(profilePayload) ~= "table" then
		return
	end
	shopUI:UpdateProfile(profilePayload)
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
		payload.coinsAwardedByLane or {}
	)
end)

-- 3. 60fps RenderStepped Visual Loop
RunService.RenderStepped:Connect(function(dt: number)
	local safeDt = math.min(dt, 0.1)
	if currentPhase == "ACTIVE" or currentPhase == "GO_LAUNCH" then
		predictor:Step(safeDt)
	end

	local posNorm, speedNorm, comboStacks, inOverdrive = predictor:GetState()
	local isActive = (currentPhase == "ACTIVE" or currentPhase == "GO_LAUNCH")
	interpolator:Step(safeDt, localLaneIndex, if isActive then posNorm else nil)

	if currentPhase == "COUNTDOWN" or isActive or currentPhase == "BRAKE_COAST" then
		local runnerPos = interpolator:GetLaneWorldPosition(localLaneIndex)
		cameraDirector:Step(safeDt, runnerPos, speedNorm, inOverdrive)
		vfxManager:Step(safeDt, localLaneIndex, speedNorm, inOverdrive)
	end

	if isActive then
		local elapsed = math.max(0, os.clock() - phaseStartClock)
		hud:UpdateTelemetry(
			elapsed,
			posNorm,
			interpolator:GetMaglevPosNorm(),
			speedNorm,
			comboStacks,
			inOverdrive
		)
	end
end)

print("[ClientBootstrap] Hyper Stride: Apex Games Client Online (Phase 3A MVP)")
