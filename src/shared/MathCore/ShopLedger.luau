--!strict
-- Pure Server-Authoritative Economy Shop Ledger & Idempotent Receipt Processor
-- Zero Roblox Instance dependencies; 100% testable headlessly in Lune.

-- selene: allow(incorrect_standard_library_use)
local ActiveProfile = require("../Profiles/ActiveProfile")
-- selene: allow(incorrect_standard_library_use)
local ProfileMigration = require("./ProfileMigration")

export type ShopCategory = "archetype" | "aura" | "finishVfx"
export type ShopAction = "unlock" | "equip"

export type TransactionResult = {
	success: boolean,
	reason: string,
	costDeducted: number,
	newCoinBalance: number,
}

export type ReceiptDecisionCode = "PurchaseGranted" | "NotProcessedYet"

export type ReceiptResult = {
	decision: ReceiptDecisionCode,
	alreadyProcessed: boolean,
	coinsGranted: number,
	reason: string,
}

export type ReceiptValidatorLike = any

local ShopLedger = {}

local function findArchetype(itemId: string): ActiveProfile.ArchetypeSpec?
	for _, spec in ipairs(ActiveProfile.archetypes) do
		if spec.id == itemId then
			return spec
		end
	end
	return nil
end

local function findAura(itemId: string): ActiveProfile.CosmeticAuraSpec?
	for _, spec in ipairs(ActiveProfile.cosmeticAuras) do
		if spec.id == itemId then
			return spec
		end
	end
	return nil
end

local function findFinishVfx(itemId: string): ActiveProfile.FinishExplosionSpec?
	for _, spec in ipairs(ActiveProfile.finishExplosions) do
		if spec.id == itemId then
			return spec
		end
	end
	return nil
end

function ShopLedger.GetItemCost(category: ShopCategory, itemId: string): number?
	if category == "archetype" then
		local spec = findArchetype(itemId)
		return if spec then spec.unlockCostCoins else nil
	elseif category == "aura" then
		local spec = findAura(itemId)
		return if spec then spec.costCoins else nil
	elseif category == "finishVfx" then
		local spec = findFinishVfx(itemId)
		return if spec then spec.costCoins else nil
	end
	return nil
end

function ShopLedger.TryUnlockItem(
	profile: ProfileMigration.ProfileData,
	category: ShopCategory,
	itemId: string
): TransactionResult
	if type(itemId) ~= "string" then
		return {
			success = false,
			reason = "INVALID_ITEM_ID",
			costDeducted = 0,
			newCoinBalance = profile.coins,
		}
	end

	local cost = ShopLedger.GetItemCost(category, itemId)
	if cost == nil then
		return {
			success = false,
			reason = "UNWHITELISTED_ITEM_ID",
			costDeducted = 0,
			newCoinBalance = profile.coins,
		}
	end

	if category == "archetype" then
		if profile.unlockedArchetypes[itemId] then
			return {
				success = false,
				reason = "ALREADY_OWNED",
				costDeducted = 0,
				newCoinBalance = profile.coins,
			}
		end
	else
		if profile.unlockedCosmetics[itemId] then
			return {
				success = false,
				reason = "ALREADY_OWNED",
				costDeducted = 0,
				newCoinBalance = profile.coins,
			}
		end
	end

	if profile.coins < cost then
		return {
			success = false,
			reason = "INSUFFICIENT_FUNDS",
			costDeducted = 0,
			newCoinBalance = profile.coins,
		}
	end

	-- Atomic deduction + unlock + auto-equip
	profile.coins -= cost
	if category == "archetype" then
		profile.unlockedArchetypes[itemId] = true
		profile.equippedArchetype = itemId
	elseif category == "aura" then
		profile.unlockedCosmetics[itemId] = true
		profile.equippedAura = itemId
	elseif category == "finishVfx" then
		profile.unlockedCosmetics[itemId] = true
		profile.equippedFinishVfx = itemId
	end

	return {
		success = true,
		reason = "OK",
		costDeducted = cost,
		newCoinBalance = profile.coins,
	}
end

function ShopLedger.TryEquipItem(
	profile: ProfileMigration.ProfileData,
	category: ShopCategory,
	itemId: string
): TransactionResult
	if type(itemId) ~= "string" or ShopLedger.GetItemCost(category, itemId) == nil then
		return {
			success = false,
			reason = "UNWHITELISTED_ITEM_ID",
			costDeducted = 0,
			newCoinBalance = profile.coins,
		}
	end

	if category == "archetype" then
		if not profile.unlockedArchetypes[itemId] then
			return {
				success = false,
				reason = "ITEM_NOT_OWNED",
				costDeducted = 0,
				newCoinBalance = profile.coins,
			}
		end
		profile.equippedArchetype = itemId
	elseif category == "aura" then
		if not profile.unlockedCosmetics[itemId] then
			return {
				success = false,
				reason = "ITEM_NOT_OWNED",
				costDeducted = 0,
				newCoinBalance = profile.coins,
			}
		end
		profile.equippedAura = itemId
	elseif category == "finishVfx" then
		if not profile.unlockedCosmetics[itemId] then
			return {
				success = false,
				reason = "ITEM_NOT_OWNED",
				costDeducted = 0,
				newCoinBalance = profile.coins,
			}
		end
		profile.equippedFinishVfx = itemId
	end

	return {
		success = true,
		reason = "OK",
		costDeducted = 0,
		newCoinBalance = profile.coins,
	}
end

function ShopLedger.TrySetAvatarDisplayMode(
	profile: ProfileMigration.ProfileData,
	mode: string
): TransactionResult
	if mode ~= "NATIVE_AVATAR" and mode ~= "CHARACTER_SKIN" then
		return {
			success = false,
			reason = "INVALID_AVATAR_MODE",
			costDeducted = 0,
			newCoinBalance = profile.coins,
		}
	end
	profile.avatarDisplayMode = mode :: ProfileMigration.AvatarDisplayMode
	return {
		success = true,
		reason = "OK",
		costDeducted = 0,
		newCoinBalance = profile.coins,
	}
end

function ShopLedger.TrySetEquippedCompanion(
	profile: ProfileMigration.ProfileData,
	archetypeId: string?
): TransactionResult
	if archetypeId == nil or archetypeId == "" then
		profile.equippedCompanionId = nil
		return {
			success = true,
			reason = "OK",
			costDeducted = 0,
			newCoinBalance = profile.coins,
		}
	end
	if type(archetypeId) ~= "string" or findArchetype(archetypeId) == nil then
		return {
			success = false,
			reason = "UNWHITELISTED_ITEM_ID",
			costDeducted = 0,
			newCoinBalance = profile.coins,
		}
	end
	if not profile.unlockedArchetypes[archetypeId] then
		return {
			success = false,
			reason = "ITEM_NOT_OWNED",
			costDeducted = 0,
			newCoinBalance = profile.coins,
		}
	end
	profile.equippedCompanionId = archetypeId
	return {
		success = true,
		reason = "OK",
		costDeducted = 0,
		newCoinBalance = profile.coins,
	}
end

function ShopLedger.FindDevProductByCatalogOrAssetId(
	productIdOrKey: number | string
): ActiveProfile.DevProductCatalogItem?
	for _, prod in ipairs(ActiveProfile.monetizationCatalog.devProducts) do
		if type(productIdOrKey) == "string" and prod.id == productIdOrKey then
			return prod
		elseif
			type(productIdOrKey) == "number"
			and productIdOrKey > 0
			and prod.robloxProductId == productIdOrKey
		then
			return prod
		end
	end
	return nil
end

-- Idempotent ProcessReceipt core:
-- Duplicate PurchaseId ALWAYS returns PurchaseGranted with ZERO double-crediting.
function ShopLedger.ProcessReceiptPure(
	profile: ProfileMigration.ProfileData,
	purchaseId: string,
	productKeyOrAssetId: number | string,
	sanityValidator: ReceiptValidatorLike,
	grantHistory: { { timestampSec: number, amount: number } },
	nowSec: number
): ReceiptResult
	if type(purchaseId) ~= "string" or purchaseId == "" then
		return {
			decision = "NotProcessedYet",
			alreadyProcessed = false,
			coinsGranted = 0,
			reason = "INVALID_PURCHASE_ID",
		}
	end

	-- Idempotency check FIRST: never double-grant a previously processed PurchaseId
	if profile.processedReceipts[purchaseId] ~= nil then
		return {
			decision = "PurchaseGranted",
			alreadyProcessed = true,
			coinsGranted = 0,
			reason = "DUPLICATE_RECEIPT_IDEMPOTENT",
		}
	end

	local prod = ShopLedger.FindDevProductByCatalogOrAssetId(productKeyOrAssetId)
	if not prod then
		return {
			decision = "NotProcessedYet",
			alreadyProcessed = false,
			coinsGranted = 0,
			reason = "UNKNOWN_DEV_PRODUCT",
		}
	end

	if prod.rewardCoins > 0 then
		local validation = sanityValidator:ValidateCurrencyGrant(
			"dev_product_purchase",
			prod.rewardCoins,
			grantHistory,
			nowSec,
			"soft_coin",
			profile.coins
		)
		if not validation.allowed then
			return {
				decision = "NotProcessedYet",
				alreadyProcessed = false,
				coinsGranted = 0,
				reason = validation.reason,
			}
		end
		profile.coins += prod.rewardCoins
		-- Paid grants use processedReceipts and the balance cap, not the gameplay rate budget.
	end

	profile.processedReceipts[purchaseId] = math.floor(nowSec)

	return {
		decision = "PurchaseGranted",
		alreadyProcessed = false,
		coinsGranted = prod.rewardCoins,
		reason = "OK",
	}
end

return ShopLedger
