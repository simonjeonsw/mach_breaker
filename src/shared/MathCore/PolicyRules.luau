--!strict
-- Pure PolicyService Compliance Evaluator (Zero Roblox Instance dependencies)
-- Enforces ArePaidRandomItemsRestricted conservative fallback and paid-RNG offer filtering.

export type PolicyFlags = {
	ArePaidRandomItemsRestricted: boolean,
	IsPaidItemTradingAllowed: boolean,
	AllowedExternalLinkReferences: { string },
}

export type OfferItemLike = {
	id: string,
	displayName: string,
	isPaidRandomItem: boolean,
}

local PolicyRules = {}

function PolicyRules.ConservativeFallback(): PolicyFlags
	return {
		ArePaidRandomItemsRestricted = true,
		IsPaidItemTradingAllowed = false,
		AllowedExternalLinkReferences = {},
	}
end

function PolicyRules.NormalizeRawPolicy(rawPolicy: any): PolicyFlags
	if type(rawPolicy) ~= "table" then
		return PolicyRules.ConservativeFallback()
	end

	local restricted = if type(rawPolicy.ArePaidRandomItemsRestricted) == "boolean"
		then rawPolicy.ArePaidRandomItemsRestricted
		else true

	local tradingAllowed = if type(rawPolicy.IsPaidItemTradingAllowed) == "boolean"
		then rawPolicy.IsPaidItemTradingAllowed
		else false

	local links: { string } = {}
	if type(rawPolicy.AllowedExternalLinkReferences) == "table" then
		for _, link in ipairs(rawPolicy.AllowedExternalLinkReferences) do
			if type(link) == "string" then
				table.insert(links, link)
			end
		end
	end

	return {
		ArePaidRandomItemsRestricted = restricted,
		IsPaidItemTradingAllowed = tradingAllowed,
		AllowedExternalLinkReferences = links,
	}
end

function PolicyRules.CanOfferPaidRandomItem(flags: PolicyFlags): boolean
	return not flags.ArePaidRandomItemsRestricted
end

function PolicyRules.FilterOffers<T>(offers: { T }, flags: PolicyFlags): { T }
	local allowed: { T } = {}
	for _, offer in ipairs(offers) do
		local item = offer :: any
		local isPaidRng = (type(item) == "table" and item.isPaidRandomItem == true)
		if not (isPaidRng and flags.ArePaidRandomItemsRestricted) then
			table.insert(allowed, offer)
		end
	end
	return allowed
end

return PolicyRules
