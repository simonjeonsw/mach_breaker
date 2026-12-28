--!strict
local TimingHeat = require(script.Parent.TimingHeat)
local HyperHurdlesServer = {}
function HyperHurdlesServer.new()
	return TimingHeat.new("ev08_hyper_hurdle")
end
return HyperHurdlesServer
