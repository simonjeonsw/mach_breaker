--!strict
-- Server-Authoritative 300-Byte Ghost Replay Recorder & Playback Streamer
-- Samples active player progressNorm at 10 Hz, saves PB ghosts in DataService (SchemaVersion 2),
-- caches Server #1 Ghost (with safe MemoryStoreService bypass in local Studio Mock mode),
-- and streams ghosts to clients in RANKED_TIMETRIAL via Rem_GhostSync.

local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local Remotes = require(ReplicatedStorage.Shared.Network.Remotes)
local GhostCodec = require(ReplicatedStorage.Shared.MathCore.GhostCodec)
local DataService = require(script.Parent.Parent.Persistence.DataService)

export type ServerBestRecord = {
	holderName: string,
	timeSec: number,
	buf: buffer,
}

local GhostReplayService = {}
GhostReplayService.__index = GhostReplayService

export type GhostReplayServiceInstance = typeof(setmetatable(
	{} :: {
		_remotes: Remotes.RemoteHandles?,
		_dataService: DataService.DataServiceInstance?,
		_sampleAccumSec: number,
		_activeSamplesByUser: { [number]: { number } },
		_serverBestByEvent: { [string]: ServerBestRecord },
	},
	GhostReplayService
))

local function buildSyntheticPaceGhost(targetFinishSec: number): buffer
	local samples: { number } = table.create(GhostCodec.MAX_SAMPLES)
	for i = 1, GhostCodec.MAX_SAMPLES do
		local t = (i - 1) * GhostCodec.SAMPLE_DT_SEC
		local norm = math.clamp(t / math.max(1, targetFinishSec), 0, 1)
		-- Smooth ease-in-out acceleration curve approximating a clean 100m sprint
		local curved = math.clamp(norm * (0.85 + 0.15 * norm), 0, 1)
		samples[i] = curved
	end
	return GhostCodec.Encode(samples)
end

function GhostReplayService.new(): GhostReplayServiceInstance
	local defaultRecordSec = 9.2
	for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
		if ev.id == "slice_01_turbo_sprint" then
			defaultRecordSec = ev.defaultWorldRecord
			break
		end
	end

	local initialBest: { [string]: ServerBestRecord } = {
		slice_01_turbo_sprint = {
			holderName = "ApexPace_WR",
			timeSec = defaultRecordSec,
			buf = buildSyntheticPaceGhost(defaultRecordSec),
		},
	}

	return setmetatable({
		_remotes = nil :: Remotes.RemoteHandles?,
		_dataService = nil :: DataService.DataServiceInstance?,
		_sampleAccumSec = 0,
		_activeSamplesByUser = {} :: { [number]: { number } },
		_serverBestByEvent = initialBest,
	}, GhostReplayService)
end

function GhostReplayService.Init(
	self: GhostReplayServiceInstance,
	remotes: Remotes.RemoteHandles,
	dataService: DataService.DataServiceInstance
)
	self._remotes = remotes
	self._dataService = dataService
end

function GhostReplayService.BeginRecording(self: GhostReplayServiceInstance, userIds: { number })
	self._sampleAccumSec = 0
	self._activeSamplesByUser = {}
	for _, uid in ipairs(userIds) do
		self._activeSamplesByUser[uid] = { 0 }
	end
end

function GhostReplayService.StepSampling(
	self: GhostReplayServiceInstance,
	dt: number,
	progressByUser: { [number]: number }
)
	self._sampleAccumSec += dt
	while self._sampleAccumSec >= GhostCodec.SAMPLE_DT_SEC do
		self._sampleAccumSec -= GhostCodec.SAMPLE_DT_SEC
		for uid, samples in pairs(self._activeSamplesByUser) do
			if #samples < GhostCodec.MAX_SAMPLES then
				local p = progressByUser[uid]
				if type(p) == "number" then
					table.insert(samples, math.clamp(p, 0, 1))
				end
			end
		end
	end
end

function GhostReplayService.FinalizeLaneGhost(
	self: GhostReplayServiceInstance,
	userId: number,
	displayName: string,
	eventId: string,
	scoreValue: number,
	isPersonalBest: boolean,
	scoreDirection: string?,
	isQualified: boolean?
): buffer?
	local samples = self._activeSamplesByUser[userId]
	if not samples or #samples == 0 then
		return nil
	end

	local buf = GhostCodec.Encode(samples)
	local hex = GhostCodec.EncodeToHex(buf)
	local qualified = if isQualified ~= nil then isQualified else isPersonalBest

	if isPersonalBest and qualified and self._dataService then
		local prof = self._dataService:GetProfileDataByUserId(userId)
		if prof then
			prof.pbGhosts[eventId] = hex
		end
		print(
			string.format(
				"[GhostReplayService] Recorded %dB PB Ghost for %s (event=%s, score=%.2f, samples=%d)",
				buffer.len(buf),
				displayName,
				eventId,
				scoreValue,
				#samples
			)
		)
	end

	local currentBest = self._serverBestByEvent[eventId]
	local isHigherBetter = (scoreDirection == "higher_is_better")
	local beatsServerBest = qualified
		and (
			currentBest == nil
			or (isHigherBetter and scoreValue > currentBest.timeSec)
			or (not isHigherBetter and scoreValue < currentBest.timeSec)
		)

	if beatsServerBest then
		self._serverBestByEvent[eventId] = {
			holderName = displayName,
			timeSec = scoreValue,
			buf = buf,
		}
		print(
			string.format(
				"[GhostReplayService] New Server #1 Ghost for %s: %s (%.2f)",
				eventId,
				displayName,
				scoreValue
			)
		)

		-- Safe MemoryStoreService publish (cleanly skipped in Local Studio Mock mode)
		if self._dataService and not self._dataService:IsUsingMock() then
			task.spawn(function()
				pcall(function()
					local map =
						MemoryStoreService:GetSortedMap("HyperStride_ServerBest_" .. eventId)
					map:SetAsync("server_best", {
						holderName = displayName,
						timeSec = scoreValue,
						hex = hex,
					}, 3600)
				end)
			end)
		end
	end

	return buf
end

function GhostReplayService.StreamGhostsForRanked(
	self: GhostReplayServiceInstance,
	eventId: string,
	playersList: { Player }
)
	local remotes = self._remotes
	if not remotes then
		return
	end

	local serverBest = self._serverBestByEvent[eventId]
	for _, player in ipairs(playersList) do
		local pbBuf: buffer? = nil
		local pbTimeSec: number? = nil
		if self._dataService then
			local prof = self._dataService:GetProfileData(player)
			if prof then
				pbTimeSec = prof.personalBests[eventId]
				local hex = prof.pbGhosts[eventId]
				if type(hex) == "string" then
					pbBuf = GhostCodec.DecodeFromHex(hex)
				end
			end
		end

		remotes.GhostSync:FireClient(player, {
			eventId = eventId,
			enabled = true,
			pbGhostBuf = pbBuf,
			pbTimeSec = pbTimeSec,
			serverBestBuf = if serverBest then serverBest.buf else nil,
			serverBestHolder = if serverBest then serverBest.holderName else nil,
			serverBestTimeSec = if serverBest then serverBest.timeSec else nil,
		})
	end
end

function GhostReplayService.ClearClientGhosts(self: GhostReplayServiceInstance)
	if self._remotes then
		self._remotes.GhostSync:FireAllClients({ enabled = false })
	end
end

function GhostReplayService.Start(self: GhostReplayServiceInstance)
	Players.PlayerRemoving:Connect(function(player: Player)
		self._activeSamplesByUser[player.UserId] = nil
	end)
end

return GhostReplayService
