--!strict
-- Only the compiled server module allowlist may construct an event.
local Shared = game:GetService("ReplicatedStorage").Shared
local Catalog = require(Shared.Events.EventCatalog)
local IEventModule = require(Shared.Events.IEventModule)
local factories = require(script.Parent.EventFactories)
local EventRegistry = {}
function EventRegistry.GetEnabledEventIds(): { string }
	return table.clone(Catalog.enabled)
end
function EventRegistry.IsSupported(eventId: string): boolean
	return factories[eventId] ~= nil
end
function EventRegistry.CreateEvent(eventId: string): IEventModule.IEventModule
	local create = assert(factories[eventId], "Unavailable event: " .. eventId)
	local event = create()
	assert(event.EventId == eventId, "Event pack ID mismatch: " .. eventId)
	return event
end
return EventRegistry
