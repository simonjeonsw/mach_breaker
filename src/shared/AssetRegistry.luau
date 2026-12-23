--!strict
-- Parameterized Asset & Animation Registry (Seamless Greybox <-> Production Switch)
-- Synced 1:1 with docs/10_project_blueprints/06_ASSET_HANDOFF.json

-- selene: allow(incorrect_standard_library_use)
local ActiveProfile = require("./Profiles/ActiveProfile")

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
	durationSec: number,
	requiredEventMarkers: { string },
}

local modeValue: "greybox" | "production" = if ActiveProfile.assetMode == "production"
	then "production"
	else "greybox"

local AssetRegistry = {
	ActiveMode = modeValue,
	Models = {
		char_vanguard_r15 = {
			mode = modeValue,
			sizeStuds = { x = 3.0, y = 6.20, z = 2.0 },
			colorRgb = { 0, 102, 255 },
			robloxPackageId = nil,
		},
		char_zephyr_r15 = {
			mode = modeValue,
			sizeStuds = { x = 2.6, y = 5.85, z = 1.8 },
			colorRgb = { 0, 212, 255 },
			robloxPackageId = nil,
		},
		char_colossus_r15 = {
			mode = modeValue,
			sizeStuds = { x = 4.0, y = 6.80, z = 2.6 },
			colorRgb = { 255, 46, 76 },
			robloxPackageId = nil,
		},
		prop_maglev_express_head = {
			mode = modeValue,
			sizeStuds = { x = 12.5, y = 14.0, z = 64.0 },
			colorRgb = { 235, 240, 248 },
			robloxPackageId = nil,
		},
		prop_starting_block = {
			mode = modeValue,
			sizeStuds = { x = 2.8, y = 1.2, z = 3.4 },
			colorRgb = { 60, 66, 78 },
			robloxPackageId = nil,
		},
		arena_sprint_track_segment = {
			mode = modeValue,
			sizeStuds = { x = 64.0, y = 2.0, z = 64.0 },
			colorRgb = { 200, 75, 49 },
			robloxPackageId = nil,
		},
		prop_finish_gate_arch = {
			mode = modeValue,
			sizeStuds = { x = 68.0, y = 28.0, z = 8.0 },
			colorRgb = { 255, 208, 0 },
			robloxPackageId = nil,
		},
		prop_overdrive_sonic_cone_vfx = {
			mode = modeValue,
			sizeStuds = { x = 8.0, y = 8.0, z = 10.0 },
			colorRgb = { 255, 208, 0 },
			robloxPackageId = nil,
		},
		prop_stadium_bleacher_kit = {
			mode = modeValue,
			sizeStuds = { x = 64.0, y = 24.0, z = 28.0 },
			colorRgb = { 228, 232, 238 },
			robloxPackageId = nil,
		},
	} :: { [string]: ModelSpec },
	Animations = {
		anim_lobby_warmup = {
			assetId = nil,
			priority = "Idle",
			looped = true,
			durationSec = 2.0,
			requiredEventMarkers = { "SoundTrigger" },
		},
		anim_sprint_crouch_set = {
			assetId = nil,
			priority = "Action",
			looped = false,
			durationSec = 1.0,
			requiredEventMarkers = { "CrouchLock", "SoundTrigger" },
		},
		anim_sprint_launch_burst = {
			assetId = nil,
			priority = "Action2",
			looped = false,
			durationSec = 0.35,
			requiredEventMarkers = { "LaunchBurst", "VfxSpawn", "SoundTrigger" },
		},
		anim_sprint_run_cycle = {
			assetId = nil,
			priority = "Movement",
			looped = true,
			durationSec = 0.45,
			requiredEventMarkers = { "FootstepL", "FootstepR" },
		},
		anim_sprint_overdrive = {
			assetId = nil,
			priority = "Action",
			looped = true,
			durationSec = 0.30,
			requiredEventMarkers = { "OverdriveStart", "FootstepL", "FootstepR", "VfxSpawn" },
		},
		anim_sprint_brake_coast = {
			assetId = nil,
			priority = "Action2",
			looped = false,
			durationSec = 1.20,
			requiredEventMarkers = { "BrakeSkid", "SoundTrigger" },
		},
		anim_verdict_victory = {
			assetId = nil,
			priority = "Action3",
			looped = false,
			durationSec = 2.50,
			requiredEventMarkers = { "VfxSpawn", "SoundTrigger" },
		},
		anim_verdict_disqualified = {
			assetId = nil,
			priority = "Action3",
			looped = false,
			durationSec = 2.00,
			requiredEventMarkers = { "SoundTrigger" },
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
