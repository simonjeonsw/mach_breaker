--!strict
-- Pluggable Server Event Registry
-- Dynamically resolves all enabled IEventModule plugins from ActiveProfile.stagesOrEvents.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local IEventModule = require(ReplicatedStorage.Shared.Events.IEventModule)
local TurboSprintServer = require(script.Parent.TurboSprintServer)
local AeroGliderServer = require(script.Parent.AeroGliderServer)
local TowerBreakerServer = require(script.Parent.TowerBreakerServer)

local FACTORIES: { [string]: () -> IEventModule.IEventModule } = {
	slice_01_turbo_sprint = function()
		return TurboSprintServer.new() :: any
	end,
	ev01_aero_glider = function()
		return AeroGliderServer.new() :: any
	end,
	ev02_tower_breaker = function()
		return TowerBreakerServer.new() :: any
	end,
}

local EventRegistry = {}

function EventRegistry.GetEnabledEventIds(): { string }
	local ids: { string } = {}
	for _, ev in ipairs(ActiveProfile.stagesOrEvents) do
		if ev.enabledInVerticalSlice and FACTORIES[ev.id] ~= nil then
			table.insert(ids, ev.id)
		end
	end
	return ids
end

function EventRegistry.IsSupported(eventId: string): boolean
	return table.find(EventRegistry.GetEnabledEventIds(), eventId) ~= nil
end

function EventRegistry.CreateEvent(eventId: string): IEventModule.IEventModule
	local factory = FACTORIES[eventId]
	if factory then
		return factory()
	end
	warn(
		string.format(
			"[EventRegistry] Unknown eventId '%s' — falling back to slice_01_turbo_sprint",
			tostring(eventId)
		)
	)
	return TurboSprintServer.new() :: any
end

return EventRegistry
