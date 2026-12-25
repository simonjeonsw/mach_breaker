---
name: roblox-motion-and-studio-integration
description: Stage 4 (stage_4_motion_and_integration) reference skill for importing normalized Blender 3D assets into Roblox Studio, running Avatar Auto-Setup, authoring 60fps animations with verified Animation Event Markers, configuring SurfaceAppearance/MaterialVariant and CollisionFidelity, and verifying live DP_Showcase swaps.
---

# Roblox Motion & Studio Integration Pipeline (Universal Stage 4 Standard)

## Purpose & Applicability
Prepared for **Stage 4 (`stage_4_motion_and_integration`)** — DO NOT execute during Stage 3 (`stage_3_blender_3d_assets`). During Stage 4, `roblox-studio` MCP (and optional `motion-tools` MCP) are active while `blender-assets` is turned OFF.

## 1. Studio 3D Import & Avatar Auto-Setup Checklist
1. Import normalized `.glb` / `.fbx` files from `assets_raw/3d_exports/` into the dedicated **`ASSET Place`** (never directly into dirty gameplay scripts).
2. For each `player_avatar` (`char_vanguard_r15`, `char_zephyr_r15`, `char_colossus_r15`):
   - Verify imported triangle count is **`<= 10,742`** and bounding height matches `06_ASSET_HANDOFF.json` (`5.85–6.80 studs`).
   - Run Roblox Studio **Avatar Auto-Setup (`Development Avatar` / R15 preset)**.
   - Confirm all 15 R15 `Motor6D` joints generate cleanly with zero limb fusion, proper `HipHeight` (`r15_auto_scale`), and upright `-Z` forward alignment (`HumanoidRootPart.CFrame.LookVector`).
   - Verify the `"KineticCore"` sub-mesh / child `MeshPart` retains its exact name `"KineticCore"` so `EntityVisualAdapter.SetVisualColor()` dynamically tints only the energy conduits without altering body armor.
3. Package each approved model as a versioned Roblox Model/Package and record its `robloxPackageId` in `docs/10_project_blueprints/06_ASSET_HANDOFF.json` and `src/shared/AssetRegistry.luau`.

## 2. Cautioned Blender-to-Roblox 60fps Animation Workflow
When authoring keyframe animations in Blender and transferring to Studio (e.g., via **`Blender Animations` plugin `16708835782`** or FBX `Root Pose Source = Imported Rig`):
- **60 FPS Timeline Lock**: Author and export strictly at **60 FPS** (`bpy.context.scene.render.fps = 60`) for crisp arcade responsiveness and exact marker frame alignment.
- **ZERO Scale Keyframes Rule**: NEVER keyframe bone `Scale` channels (`S`) in Blender animation curves — Roblox `Motor6D` animation tracks only consume Translation (`Location`, primarily `LowerTorso` root) and Rotation (`Quaternion` / `Euler`). Scale keyframes cause export warnings, bloated curves, or broken retargeting.
- **Loop Seam Verification**: For all looped clips (`anim_lobby_warmup`, `anim_sprint_run_cycle`, `anim_sprint_overdrive`), Frame `0` and Frame `N` MUST have identical pose transforms (with smooth tangent continuity) so zero pop occurs on loop wrap.
- **Foot-Clearance & Grounding Audit**: Verify sole contact does not sink below `Y = 0` on contact frames and clears ground cleanly on swing frames.

## 3. Mandatory `AssetRegistry.luau` 8-Animation Event Marker Contract
Every animation registered in `src/shared/AssetRegistry.luau` MUST bind all VFX, SFX, and cadence hooks strictly via `track:GetMarkerReachedSignal("<MarkerName>")` — **NEVER hardcoded `task.wait()` offsets**.

Verify exact spelling, `AnimationPriority`, looping flag, and marker presence for all 8 core launch animations:

| Logical Key | Priority | Looped | Duration | Required Event Markers (Exact Case-Sensitive Spelling) |
|---|---|---|---:|---|
| `anim_lobby_warmup` | `Idle` | `true` | `2.00s` | `SoundTrigger` |
| `anim_sprint_crouch_set` | `Action` | `false` | `1.00s` | `CrouchLock`, `SoundTrigger` |
| `anim_sprint_launch_burst` | `Action2` | `false` | `0.35s` | `LaunchBurst`, `VfxSpawn`, `SoundTrigger` |
| `anim_sprint_run_cycle` | `Movement` | `true` | `0.45s` | `FootstepL`, `FootstepR` |
| `anim_sprint_overdrive` | `Action` | `true` | `0.30s` | `OverdriveStart`, `FootstepL`, `FootstepR`, `VfxSpawn` |
| `anim_sprint_brake_coast` | `Action2` | `false` | `1.20s` | `BrakeSkid`, `SoundTrigger` |
| `anim_verdict_victory` | `Action3` | `false` | `2.50s` | `VfxSpawn`, `SoundTrigger` |
| `anim_verdict_disqualified` | `Action3` | `false` | `2.00s` | `SoundTrigger` |

Core gameplay markers to verify across the full playback lifecycle:
- `FootstepL`, `FootstepR` (coupled dynamically to normalized velocity `u` and `0.4246 studs/step` cadence)
- `OverdriveStart` (triggers Overdrive plasma shift + sonic cone VFX)
- `LaunchBurst` (triggers `GO!` burst camera kick & heel sparks)
- `BrakeSkid` (triggers post-finish coast slide dust & audio)
- `VfxSpawn` & `SoundTrigger` (generic synchronized audio/VFX cues)

## 4. Material Packaging (`SurfaceAppearance` / `MaterialVariant`) & `CollisionFidelity`
1. **PBR Materials**:
   - Package multi-channel textures using `SurfaceAppearance` (`AlphaMode = Opaque` for solid armor/props; `Overlay` for decal trims) synced via `asphalt sync`.
   - Use `MaterialService` **`MaterialVariant`** for tiled arena surfaces (`arena_sprint_track_segment` terracotta track elastomer, brushed orbital alloy) so draw calls and client memory stay minimal (`< 850 MB` mobile target).
   - Set `"KineticCore"` and visor glowing parts to `Enum.Material.Neon` (or emissive `SurfaceAppearance`) with controlled brightness so bloom remains crisp and readable.
2. **CollisionFidelity Matrix (Performance + Gameplay Safety)**:
   - **`Box`**: `char_*_r15` (non-blocking visual parts / `CanCollide = false` on cosmetic attachments), `prop_maglev_express_head`, `prop_starting_block`, `arena_sprint_track_segment`, `prop_stadium_bleacher_kit`.
   - **`Hull`**: `prop_finish_gate_arch` (ONLY if solid pillars are separate parts — or better, set arch visual mesh to `CanCollide = false` + invisible simple `Box` pillar colliders so the 8-lane archway opening is 100% unobstructed!).
   - **`CanCollide = false` (`CanQuery = false`, `CanTouch = false`)**: Purely decorative trims, canopy ribs, holograms, aero-fins, and VFX cones (`prop_overdrive_sonic_cone_vfx`) so physics broadphase cost stays near zero.

## 5. Production Swap & `DP_Showcase` Live Verification (`[G-MOTION]` + `[G-PLAYTEST]`)
1. Flip `assetMode` from `"greybox"` to `"production"` in `configs/profiles/hyper_stride_v1.json` -> run `lune run tools/compile_profile.luau`.
2. Verify in **Studio Playtest**:
   - **`DP_Showcase` Hall**: All 3 hero archetypes (`Vanguard`, `Zephyr`, `Colossus`) render on display pedestals with crisp lighting, proper ground contact, and live `"KineticCore"` color cycling.
   - **Turbo Sprint Live Heat**: Maglev Express (`-Y` nose facing forward along track), Starting Blocks, 8-lane Terracotta Track segments (zero Z-fighting or seam gaps), Hollow Finish Gate Arch (unobstructed 8-lane passage), and Stadium Bleachers load cleanly.
   - **Zero Regressions**: `0` Lua errors, `0` Infinite Yield warnings, all 8 animations fire expected Event Markers, and client memory stays `< 850 MB` at `>= 30 FPS` mobile / `60 FPS` desktop.
