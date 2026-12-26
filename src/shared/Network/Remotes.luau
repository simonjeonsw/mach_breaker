--!strict
-- Centralized RemoteEvent & UnreliableRemoteEvent Bootstrapper
-- Server creates remotes deterministically in Init(); Client resolves with finite timeouts (zero Infinite Yield).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- selene: allow(incorrect_standard_library_use)
local NetworkSchema = require("../Types/NetworkSchema")

export type RemoteHandles = {
	MashPulse: RemoteEvent,
	ActionCommit: RemoteEvent,
	PurchaseRequest: RemoteEvent,
	ModeSelect: RemoteEvent,
	EventSelect: RemoteEvent,
	CheerPick: RemoteEvent,
	QuestClaim: RemoteEvent,
	QueueAction: RemoteEvent,
	PartyAction: RemoteEvent,
	StateSync: RemoteEvent,
	VerdictSync: RemoteEvent,
	ProfileSync: RemoteEvent,
	PolicySync: RemoteEvent,
	GhostSync: RemoteEvent,
	TournamentSync: RemoteEvent,
	ServerBroadcast: RemoteEvent,
	QueueSync: RemoteEvent,
	OpenShop: RemoteEvent,
	ClientNotice: RemoteEvent,
	DevInspect: RemoteEvent,
	RaceSnapshot: UnreliableRemoteEvent,
}

local FOLDER_NAME = "Remotes"
local WAIT_TIMEOUT_SEC = 10

local Remotes = {}

local function getOrCreateRemote(
	folder: Folder,
	name: string,
	className: "RemoteEvent" | "UnreliableRemoteEvent"
): Instance
	local existing = folder:FindFirstChild(name)
	if existing then
		return existing
	end
	local created = Instance.new(className)
	created.Name = name
	created.Parent = folder
	return created
end

function Remotes.InitServer(): RemoteHandles
	local folder = ReplicatedStorage:FindFirstChild(FOLDER_NAME) :: Folder?
	if not folder then
		local newFolder = Instance.new("Folder")
		newFolder.Name = FOLDER_NAME
		newFolder.Parent = ReplicatedStorage
		folder = newFolder
	end
	local remoteFolder = folder :: Folder
	local names = NetworkSchema.Remotes

	return {
		MashPulse = getOrCreateRemote(remoteFolder, names.MashPulse, "RemoteEvent") :: RemoteEvent,
		ActionCommit = getOrCreateRemote(remoteFolder, names.ActionCommit, "RemoteEvent") :: RemoteEvent,
		PurchaseRequest = getOrCreateRemote(remoteFolder, names.PurchaseRequest, "RemoteEvent") :: RemoteEvent,
		ModeSelect = getOrCreateRemote(remoteFolder, names.ModeSelect, "RemoteEvent") :: RemoteEvent,
		EventSelect = getOrCreateRemote(remoteFolder, names.EventSelect, "RemoteEvent") :: RemoteEvent,
		CheerPick = getOrCreateRemote(remoteFolder, names.CheerPick, "RemoteEvent") :: RemoteEvent,
		QuestClaim = getOrCreateRemote(remoteFolder, names.QuestClaim, "RemoteEvent") :: RemoteEvent,
		QueueAction = getOrCreateRemote(remoteFolder, names.QueueAction, "RemoteEvent") :: RemoteEvent,
		PartyAction = getOrCreateRemote(remoteFolder, names.PartyAction, "RemoteEvent") :: RemoteEvent,
		StateSync = getOrCreateRemote(remoteFolder, names.StateSync, "RemoteEvent") :: RemoteEvent,
		VerdictSync = getOrCreateRemote(remoteFolder, names.VerdictSync, "RemoteEvent") :: RemoteEvent,
		ProfileSync = getOrCreateRemote(remoteFolder, names.ProfileSync, "RemoteEvent") :: RemoteEvent,
		PolicySync = getOrCreateRemote(remoteFolder, names.PolicySync, "RemoteEvent") :: RemoteEvent,
		GhostSync = getOrCreateRemote(remoteFolder, names.GhostSync, "RemoteEvent") :: RemoteEvent,
		TournamentSync = getOrCreateRemote(remoteFolder, names.TournamentSync, "RemoteEvent") :: RemoteEvent,
		ServerBroadcast = getOrCreateRemote(remoteFolder, names.ServerBroadcast, "RemoteEvent") :: RemoteEvent,
		QueueSync = getOrCreateRemote(remoteFolder, names.QueueSync, "RemoteEvent") :: RemoteEvent,
		OpenShop = getOrCreateRemote(remoteFolder, names.OpenShop, "RemoteEvent") :: RemoteEvent,
		ClientNotice = getOrCreateRemote(remoteFolder, names.ClientNotice, "RemoteEvent") :: RemoteEvent,
		DevInspect = getOrCreateRemote(remoteFolder, names.DevInspect, "RemoteEvent") :: RemoteEvent,
		RaceSnapshot = getOrCreateRemote(remoteFolder, names.RaceSnapshot, "UnreliableRemoteEvent") :: UnreliableRemoteEvent,
	}
end

function Remotes.WaitForClient(): RemoteHandles
	local folder = ReplicatedStorage:WaitForChild(FOLDER_NAME, WAIT_TIMEOUT_SEC) :: Folder?
	assert(folder ~= nil, "[Remotes] Timed out waiting for ReplicatedStorage.Remotes")
	local remoteFolder = folder :: Folder
	local names = NetworkSchema.Remotes

	local function waitChild(name: string): Instance
		local child = remoteFolder:WaitForChild(name, WAIT_TIMEOUT_SEC)
		assert(child ~= nil, "[Remotes] Timed out waiting for remote: " .. name)
		return child
	end

	return {
		MashPulse = waitChild(names.MashPulse) :: RemoteEvent,
		ActionCommit = waitChild(names.ActionCommit) :: RemoteEvent,
		PurchaseRequest = waitChild(names.PurchaseRequest) :: RemoteEvent,
		ModeSelect = waitChild(names.ModeSelect) :: RemoteEvent,
		EventSelect = waitChild(names.EventSelect) :: RemoteEvent,
		CheerPick = waitChild(names.CheerPick) :: RemoteEvent,
		QuestClaim = waitChild(names.QuestClaim) :: RemoteEvent,
		QueueAction = waitChild(names.QueueAction) :: RemoteEvent,
		PartyAction = waitChild(names.PartyAction) :: RemoteEvent,
		StateSync = waitChild(names.StateSync) :: RemoteEvent,
		VerdictSync = waitChild(names.VerdictSync) :: RemoteEvent,
		ProfileSync = waitChild(names.ProfileSync) :: RemoteEvent,
		PolicySync = waitChild(names.PolicySync) :: RemoteEvent,
		GhostSync = waitChild(names.GhostSync) :: RemoteEvent,
		TournamentSync = waitChild(names.TournamentSync) :: RemoteEvent,
		ServerBroadcast = waitChild(names.ServerBroadcast) :: RemoteEvent,
		QueueSync = waitChild(names.QueueSync) :: RemoteEvent,
		OpenShop = waitChild(names.OpenShop) :: RemoteEvent,
		ClientNotice = waitChild(names.ClientNotice) :: RemoteEvent,
		DevInspect = waitChild(names.DevInspect) :: RemoteEvent,
		RaceSnapshot = waitChild(names.RaceSnapshot) :: UnreliableRemoteEvent,
	}
end

return Remotes
