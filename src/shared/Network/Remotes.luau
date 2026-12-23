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
	StateSync: RemoteEvent,
	VerdictSync: RemoteEvent,
	ProfileSync: RemoteEvent,
	PolicySync: RemoteEvent,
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
		StateSync = getOrCreateRemote(remoteFolder, names.StateSync, "RemoteEvent") :: RemoteEvent,
		VerdictSync = getOrCreateRemote(remoteFolder, names.VerdictSync, "RemoteEvent") :: RemoteEvent,
		ProfileSync = getOrCreateRemote(remoteFolder, names.ProfileSync, "RemoteEvent") :: RemoteEvent,
		PolicySync = getOrCreateRemote(remoteFolder, names.PolicySync, "RemoteEvent") :: RemoteEvent,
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
		StateSync = waitChild(names.StateSync) :: RemoteEvent,
		VerdictSync = waitChild(names.VerdictSync) :: RemoteEvent,
		ProfileSync = waitChild(names.ProfileSync) :: RemoteEvent,
		PolicySync = waitChild(names.PolicySync) :: RemoteEvent,
		RaceSnapshot = waitChild(names.RaceSnapshot) :: UnreliableRemoteEvent,
	}
end

return Remotes
