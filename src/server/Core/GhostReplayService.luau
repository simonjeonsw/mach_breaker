--!strict
-- Server-Authoritative 500-Byte (1000-char hex) Ghost Replay Recorder & Playback Streamer
-- Samples active player progressNorm at 10 Hz for up to 25s, saves PB ghosts in DataService (SchemaVersion 2),
-- maintains strict Ranked vs Casual Server #1 separation (Fix #4), seeds synthetic pace ghosts for all 3 events,
-- and streams Ranked ghosts to clients in RANKED_TIMETRIAL via Rem_GhostSync.

local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local IEventModule = require(ReplicatedStorage.Shared.Events.IEventModule)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local Remotes = require(ReplicatedStorage.Shared.Network.Remotes)
local GhostCodec = require(ReplicatedStorage.Shared.MathCore.GhostCodec)
local VerdictEngine = require(ReplicatedStorage.Shared.MathCore.VerdictEngine)
local DataService = require(script.Parent.Parent.Persistence.DataService)

export type ServerBestRecord = {
	holderName: string,
	scoreValue: number,
	buf: buffer,
}

local GhostReplayService = {}
GhostReplayService.__index = GhostReplayService

export type GhostReplayServiceInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_remotes: Remotes.RemoteHandles?,
		_dataService: DataService.DataServiceInstance?,
		_sampleAccumSec: number,
		_activeSamplesByUser: { [number]: { number } },
		_rankedServerBestByEvent: { [string]: ServerBestRecord },
		_casualServerBestByEvent: { [string]: ServerBestRecord },
		_onGlobalBestLoaded: ((eventId: string, holderName: string, scoreValue: number) -> ())?,
	},
	GhostReplayService
))

local function buildSyntheticSprintGhost(targetFinishSec: number): buffer
	local samples: { number } = table.create(GhostCodec.MAX_SAMPLES)
	for i = 1, GhostCodec.MAX_SAMPLES do
		local t = (i - 1) * GhostCodec.SAMPLE_DT_SEC
		local norm = math.clamp(t / math.max(1, targetFinishSec), 0, 1)
		local curved = math.clamp(norm * (0.85 + 0.15 * norm), 0, 1)
		samples[i] = curved
	end
	return GhostCodec.Encode(samples)
end

local function buildSyntheticGliderGhost(
	targetMeters: number,
	canyonMaxMeters: number,
	runwaySec: number,
	glideSec: number
): buffer
	local samples: { number } = table.create(GhostCodec.MAX_SAMPLES)
	local launchTime = runwaySec * 0.85
	local targetNorm = math.clamp(targetMeters / math.max(1, canyonMaxMeters), 0, 1)
	for i = 1, GhostCodec.MAX_SAMPLES do
		local t = (i - 1) * GhostCodec.SAMPLE_DT_SEC
		if t <= launchTime then
			samples[i] = 0.25 * math.clamp(t / math.max(0.5, launchTime), 0, 1)
		else
			local gNorm = math.clamp((t - launchTime) / math.max(0.5, glideSec), 0, 1)
			local horizEase = 1 - (1 - gNorm) * (1 - gNorm)
			samples[i] = 0.25 + 0.75 * targetNorm * horizEase
		end
	end
	return GhostCodec.Encode(samples)
end

local function buildSyntheticBreakerGhost(targetFinishSec: number): buffer
	local samples: { number } = table.create(GhostCodec.MAX_SAMPLES)
	for i = 1, GhostCodec.MAX_SAMPLES do
		local t = (i - 1) * GhostCodec.SAMPLE_DT_SEC
		samples[i] = math.clamp(t / math.max(1, targetFinishSec), 0, 1)
	end
	return GhostCodec.Encode(samples)
end

local function getEventScoreUnit(eventId: string): string
	for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
		if ev.id == eventId then
			return ev.scoreUnit
		end
	end
	return "sec"
end

function GhostReplayService.new(): GhostReplayServiceInstance
	local sprintRecord = 9.2
	local gliderRecord = 600.0
	local gliderCanyonMax = 680.0
	local gliderRunwaySec = 7.0
	local gliderGlideSec = 6.5
	local breakerRecord = 12.0

	for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
		if ev.id == "slice_01_turbo_sprint" then
			sprintRecord = ev.defaultWorldRecord
		elseif ev.id == "ev01_aero_glider" then
			gliderRecord = ev.defaultWorldRecord
			gliderCanyonMax = (ev.parameters.canyonMaxMeters :: number?) or 680.0
			gliderRunwaySec = (ev.parameters.runwayDurationSec :: number?) or 7.0
			gliderGlideSec = (ev.parameters.glideDurationSec :: number?) or 6.5
		elseif ev.id == "ev02_tower_breaker" then
			breakerRecord = ev.defaultWorldRecord
		end
	end

	local initialRankedBest: { [string]: ServerBestRecord } = {
		slice_01_turbo_sprint = {
			holderName = "ApexPace_WR",
			scoreValue = sprintRecord,
			buf = buildSyntheticSprintGhost(sprintRecord),
		},
		ev01_aero_glider = {
			holderName = "ApexPace_WR",
			scoreValue = gliderRecord,
			buf = buildSyntheticGliderGhost(
				gliderRecord,
				gliderCanyonMax,
				gliderRunwaySec,
				gliderGlideSec
			),
		},
		ev02_tower_breaker = {
			holderName = "ApexPace_WR",
			scoreValue = breakerRecord,
			buf = buildSyntheticBreakerGhost(breakerRecord),
		},
	}

	local initialCasualBest: { [string]: ServerBestRecord } = {}
	for k, v in pairs(initialRankedBest) do
		initialCasualBest[k] = {
			holderName = v.holderName,
			scoreValue = v.scoreValue,
			buf = v.buf,
		}
	end

	return setmetatable({
		_janitor = Janitor.new(),
		_remotes = nil :: Remotes.RemoteHandles?,
		_dataService = nil :: DataService.DataServiceInstance?,
		_sampleAccumSec = 0,
		_activeSamplesByUser = {} :: { [number]: { number } },
		_rankedServerBestByEvent = initialRankedBest,
		_casualServerBestByEvent = initialCasualBest,
		_onGlobalBestLoaded = nil :: ((
			eventId: string,
			holderName: string,
			scoreValue: number
		) -> ())?,
	}, GhostReplayService)
end

function GhostReplayService.Init(
	self: GhostReplayServiceInstance,
	remotes: Remotes.RemoteHandles,
	dataService: DataService.DataServiceInstance,
	onGlobalBestLoaded: ((
		eventId: string,
		holderName: string,
		scoreValue: number
	) -> ())?
)
	self._remotes = remotes
	self._dataService = dataService
	self._onGlobalBestLoaded = onGlobalBestLoaded
end

function GhostReplayService.BeginRecording(self: GhostReplayServiceInstance, userIds: { number })
	self._sampleAccumSec = 0
	self._activeSamplesByUser = {}
	for _, uid in ipairs(userIds) do
		self._activeSamplesByUser[uid] = { 0 }
	end
end

-- Defer the per-lane map allocation until a sample or the last frame is due.
function GhostReplayService.StepEvent(
	self: GhostReplayServiceInstance,
	dt: number,
	event: IEventModule.IEventModule,
	final: boolean
)
	if not final and self._sampleAccumSec + dt + 1e-9 < GhostCodec.SAMPLE_DT_SEC then
		self._sampleAccumSec += dt
		return
	end
	self:StepSampling(dt, event:GetHumanProgressMap(), final)
end

function GhostReplayService.StepSampling(
	self: GhostReplayServiceInstance,
	dt: number,
	progressByUser: { [number]: number },
	final: boolean?
)
	self._sampleAccumSec += dt
	while self._sampleAccumSec + 1e-9 >= GhostCodec.SAMPLE_DT_SEC do
		self._sampleAccumSec = math.max(0, self._sampleAccumSec - GhostCodec.SAMPLE_DT_SEC)
		for uid, samples in pairs(self._activeSamplesByUser) do
			if #samples < GhostCodec.MAX_SAMPLES then
				local p = progressByUser[uid]
				if type(p) == "number" then
					table.insert(samples, math.clamp(p, 0, 1))
				end
			end
		end
	end
	if final then
		-- Preserve each actual endpoint, including shorter glides and non-maximal scores.
		for uid, samples in self._activeSamplesByUser do
			local p = progressByUser[uid]
			if type(p) == "number" then
				local extra = if self._sampleAccumSec > 1e-9 then 1 else 0
				samples[math.min(#samples + extra, GhostCodec.MAX_SAMPLES)] = math.clamp(p, 0, 1)
			end
		end
		self._sampleAccumSec = 0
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
	isQualified: boolean?,
	modeId: string?,
	rankedValid: boolean?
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

	local isHigherBetter = (scoreDirection == "higher_is_better")
	local isPureRanked = (modeId == "RANKED_TIMETRIAL" and rankedValid == true)
	local targetTable = if isPureRanked
		then self._rankedServerBestByEvent
		else self._casualServerBestByEvent
	local currentBest = targetTable[eventId]
	local beatsBest = qualified
		and (
			currentBest == nil
			or (isHigherBetter and scoreValue > currentBest.scoreValue)
			or (not isHigherBetter and scoreValue < currentBest.scoreValue)
		)

	if beatsBest then
		targetTable[eventId] = {
			holderName = displayName,
			scoreValue = scoreValue,
			buf = buf,
		}
		print(
			string.format(
				"[GhostReplayService] New %s Server #1 Ghost for %s: %s (%.2f)",
				if isPureRanked then "RANKED" else "CASUAL",
				eventId,
				displayName,
				scoreValue
			)
		)

		-- Atomic cross-server MemoryStoreService publish ONLY for pure RANKED_TIMETRIAL valid runs
		if isPureRanked and self._dataService and not self._dataService:IsUsingMock() then
			local direction: GameTypes.ScoreDirection = if isHigherBetter
				then "higher_is_better"
				else "lower_is_better"
			task.spawn(function()
				pcall(function()
					local map =
						MemoryStoreService:GetSortedMap("HyperStride_RankedBest_" .. eventId)
					map:UpdateAsync("server_best", function(oldVal: any): any
						if
							type(oldVal) == "table"
							and type(oldVal.scoreValue) == "number"
							and oldVal.scoreValue == oldVal.scoreValue
							and oldVal.scoreValue ~= math.huge
							and oldVal.scoreValue ~= -math.huge
						then
							if
								not VerdictEngine.IsStrictlyBetterScore(
									scoreValue,
									oldVal.scoreValue,
									direction
								)
							then
								return nil
							end
						end
						return {
							holderName = displayName,
							scoreValue = scoreValue,
							hex = hex,
						}
					end, 86400)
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

	local serverBest = self._rankedServerBestByEvent[eventId]
	local scoreUnit = getEventScoreUnit(eventId)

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
			scoreUnit = scoreUnit,
			enabled = true,
			pbGhostBuf = pbBuf,
			pbTimeSec = pbTimeSec,
			serverBestBuf = if serverBest then serverBest.buf else nil,
			serverBestHolder = if serverBest then serverBest.holderName else nil,
			serverBestTimeSec = if serverBest then serverBest.scoreValue else nil,
		})
	end
end

function GhostReplayService.ClearClientGhosts(self: GhostReplayServiceInstance)
	if self._remotes then
		self._remotes.GhostSync:FireAllClients({ enabled = false })
	end
end

function GhostReplayService.GetServerBestHolder(
	self: GhostReplayServiceInstance,
	eventId: string
): (string, number?)
	local rec = self._rankedServerBestByEvent[eventId] or self._casualServerBestByEvent[eventId]
	if rec then
		return rec.holderName, rec.scoreValue
	end
	return "ApexPace_WR", nil
end

-- TASK-041 [P1-4]: Cross-server MemoryStoreService Ranked Best loader on server boot
function GhostReplayService.LoadGlobalRankedBestsAsync(
	self: GhostReplayServiceInstance,
	onLoaded: ((
		eventId: string,
		holderName: string,
		scoreValue: number
	) -> ())?
)
	if not self._dataService or self._dataService:IsUsingMock() then
		return
	end
	local callback: ((eventId: string, holderName: string, scoreValue: number) -> ())? = if onLoaded
		then onLoaded
		else self._onGlobalBestLoaded
	task.spawn(function()
		for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
			-- TASK-041B [FIX-3]: Only query MemoryStoreService for enabled vertical-slice events
			if not ev.enabledInVerticalSlice then
				continue
			end
			local ok, rec = pcall(function()
				local map = MemoryStoreService:GetSortedMap("HyperStride_RankedBest_" .. ev.id)
				return map:GetAsync("server_best")
			end)
			if
				ok
				and type(rec) == "table"
				and type(rec.holderName) == "string"
				and type(rec.scoreValue) == "number"
				and rec.scoreValue == rec.scoreValue
				and rec.scoreValue ~= math.huge
				and type(rec.hex) == "string"
			then
				local decodedBuf = GhostCodec.DecodeFromHex(rec.hex)
				if decodedBuf then
					local isHigherBetter = (ev.scoreDirection == "higher_is_better")
					local current = self._rankedServerBestByEvent[ev.id]
					local isBetter = (current == nil)
						or (isHigherBetter and rec.scoreValue > current.scoreValue)
						or (not isHigherBetter and rec.scoreValue < current.scoreValue)
					if isBetter then
						self._rankedServerBestByEvent[ev.id] = {
							holderName = rec.holderName,
							scoreValue = rec.scoreValue,
							buf = decodedBuf,
						}
						print(
							string.format(
								"[GhostReplayService] Loaded cross-server Ranked Best for %s: %s (%.2f)",
								ev.id,
								rec.holderName,
								rec.scoreValue
							)
						)
						if callback then
							callback(ev.id, rec.holderName, rec.scoreValue)
						end
					end
				end
			end
		end
	end)
end

function GhostReplayService.Start(self: GhostReplayServiceInstance)
	self._janitor:Add(Players.PlayerRemoving:Connect(function(player: Player)
		self._activeSamplesByUser[player.UserId] = nil
	end))

	if self._dataService and not self._dataService:IsUsingMock() then
		self:LoadGlobalRankedBestsAsync(self._onGlobalBestLoaded)
	end
end

return GhostReplayService
