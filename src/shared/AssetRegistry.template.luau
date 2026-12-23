-- Parameterized Asset & Animation Registry (Seamless Greybox <-> Production Switch)
export type ModelSpec = {
	mode: "greybox" | "production",
	sizeStuds: { x: number, y: number, z: number },
	colorRgb: { number },
	robloxPackageId: string?,
}

export type AnimationSpec = {
	assetId: string?,
	priority: string,
	looped: boolean,
	requiredEventMarkers: { string },
}

local AssetRegistry = {
	ActiveMode = "greybox" :: "greybox" | "production",
	Models = {
		-- Populate from configs/profiles/ and docs/10_project_blueprints/06_ASSET_HANDOFF.json
		arena_floor = {
			mode = "greybox",
			sizeStuds = { x = 120, y = 2, z = 120 },
			colorRgb = { 90, 140, 100 },
			robloxPackageId = nil,
		},
	} :: { [string]: ModelSpec },
	Animations = {
		anim_primary_action = {
			assetId = nil,
			priority = "Action",
			looped = false,
			requiredEventMarkers = { "HitStart", "HitEnd", "VfxSpawn", "SoundTrigger" },
		},
	} :: { [string]: AnimationSpec },
}

function AssetRegistry.GetModelSpec(logicalKey: string): ModelSpec
	local spec = AssetRegistry.Models[logicalKey]
	assert(spec ~= nil, "[AssetRegistry] Unknown model key: " .. tostring(logicalKey))
	return spec
end

function AssetRegistry.GetAnimationSpec(logicalKey: string): AnimationSpec
	local spec = AssetRegistry.Animations[logicalKey]
	assert(spec ~= nil, "[AssetRegistry] Unknown animation key: " .. tostring(logicalKey))
	return spec
end

return AssetRegistry
