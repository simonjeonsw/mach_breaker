--!strict
local TimingHeat = require(script.Parent.TimingHeat)
local ReflexRangeServer = {}
function ReflexRangeServer.new()
	return TimingHeat.new("ev07_reflex_sniper")
end
return ReflexRangeServer
