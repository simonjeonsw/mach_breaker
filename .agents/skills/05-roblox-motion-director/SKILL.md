---
name: 05-roblox-motion-director
description: Directs Roblox R15 Auto-Setup rigging, AI/capture/MCP animation authoring, quality verification, Animation Event Marker placement, and production AssetRegistry binding without hardcoding gameplay timing.
---

# Roblox Motion & Integration Director (Stage 4)

## Active Stage Profile
`stage_4_motion_and_integration` (`roblox-studio` MCP + optional `motion-tools` MCP + `asphalt`; `blender-assets` OFF).

## Execution Steps
1. Verify rig compliance: Humanoids via Studio **Avatar Auto-Setup (`Development Avatar` preset)** for R15; non-humanoids via verified custom skinned rig (`AnimationController` + `Animator`).
2. Author or ingest animation via `creationTrack` in `06_ASSET_HANDOFF.json`:
   - `studio_live_animation_capture` (<15s clean single-person clip -> `Optimize Keyframes`)
   - `motion_tools_mcp` (inspect foot clearance & loop seam numerically in Studio preview)
   - `mixamo_blender_retarget` (R15 FBX import with `Root Pose Source = Imported Rig`)
3. Enforce `AnimationPriority`, seamless loop matching, and exact spelling of ALL `requiredEventMarkers` (`HitStart`, `HitEnd`, `VfxSpawn`, `SoundTrigger`, etc.).
4. Publish animations under Group Creator inventory, bind `rbxassetid://...` in `src/shared/AssetRegistry.luau`, run `asphalt sync`, switch `AssetRegistry` to `mode = "production"`, and re-verify `[G-PLAYTEST]` + `[G-MOTION]` + mobile memory/FPS targets.
