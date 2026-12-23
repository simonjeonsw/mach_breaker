# Visual Style Bible & 3D/Motion Asset Contract — Hyper Stride: Apex Games
**Document Tier**: Tier 2 (Project Blueprint — Freeze Before Phase 4)  
**Project Slug**: `hyper-stride` | **Profile ID**: `hyper_stride_v1`  
**Status**: `DRAFT` *(Synced 1:1 with `06_ASSET_HANDOFF.json`)*

---

## 1. Art Direction & Style Bible (Locked)
- **Visual Style Keyword**: `Neo-Arcade Orbital Athletic Stylized` (crisp, bright daytime orbital stadium clarity with kinetic energy accents, bold primary-color blocking, and high-contrast silhouettes readable on 6-inch mobile displays).
- **Silhouette & R15 Retargeting Rule**:
  - All playable archetypes strictly occupy **`5.75–6.80 Studs`** height (`Vanguard 6.20`, `Zephyr 5.85`, `Colossus 6.80`) so a single shared R15 animation library (`r15Retargetable: true`, `hipHeightNormalization: "r15_auto_scale"`) retargets cleanly with zero foot-sliding or lane-clipping.
  - **Blender Coordinate Standard**: `forwardAxisBlender: "-Y"`, `Z-Up`, pivot `bottom_center` (`(0, 0, 0)` at sole contact center) for all characters & arena props.
- **Locked Color Palette (Hex)**:
  - Primary Brand (Apex Cobalt): `#0066FF`
  - Secondary Accent (Solar Kinetic Gold): `#FFD000`
  - Neutral Environment Base (Track Terracotta / Orbital Ceramic): `#C84B31` / `#E4E8EE`
  - Positive / Qualified / New Record Feedback: `#00E676`
  - Danger / Telegraph / Overdrive Surge Warning: `#FF2E4C`
- **PBR & Lighting Baseline**:
  - Roughness: `0.60–0.85` (stylized matte technical sportswear & track elastomer) | Metalness: `0.0` (fabric/skin) / `0.85` (Maglev Express hull, finish arch trusses, starting blocks).
  - `Lighting.Technology`: `ShadowMap` (deterministic daytime contrast + guaranteed `>= 30 FPS` mobile fallback).

---

## 2. 2D Concept Turnaround Gate Rules
- Every hero archetype, prop, and boss MUST have an approved 2D turnaround sheet in `assets_raw/concepts/` BEFORE 3D generation (see parameterized prompt template in `07_WORLDVIEW_AND_CHARACTER_BIBLE.md`).
- Characters MUST use neutral **T-Pose**, solid neutral background, flat even lighting, showing Front / Side / Back orthographic views.
- **Clean-Room Rule**: Zero proprietary third-party sprite rips may enter `assets_raw/`. All designs are 100% original IP for **Hyper Stride: Apex Games**.

---

## 3. 3D Model Registry Summary (Synced 1:1 with `06_ASSET_HANDOFF.json`)
*(Scale factor: `1 Stud = 0.28 Meters` | Blender Forward Axis: `-Y`)*

| Logical Key (`AssetRegistry`) | Category | Size (Studs X×Y×Z) | Size (Meters, ×0.28) | Pivot Rule | Max Tris | Rig & Retargeting | Phase | Status |
| :--- | :--- | :--- | :--- | :--- | ---: | :--- | :--- | :--- |
| `char_vanguard_r15` | `player_avatar` | `3.0×6.20×2.0` | `0.84×1.74×0.56` | `bottom_center` | `12,000` | `roblox_r15_autosetup` (`r15_auto_scale`) | VS#1 | `PENDING` |
| `char_zephyr_r15` | `player_avatar` | `2.6×5.85×1.8` | `0.73×1.64×0.50` | `bottom_center` | `12,000` | `roblox_r15_autosetup` (`r15_auto_scale`) | VS#1 | `PENDING` |
| `char_colossus_r15` | `player_avatar` | `4.0×6.80×2.6` | `1.12×1.90×0.73` | `bottom_center` | `12,000` | `roblox_r15_autosetup` (`r15_auto_scale`) | VS#1 | `PENDING` |
| `prop_maglev_express_head` | `environment_prop` | `12.5×14.0×64.0` | `3.50×3.92×17.92` | `bottom_center` | `4,000` | `none` | VS#1 | `PENDING` |
| `prop_starting_block` | `environment_prop` | `2.8×1.2×3.4` | `0.78×0.34×0.95` | `bottom_center` | `1,200` | `none` | VS#1 | `PENDING` |
| `arena_sprint_track_segment` | `arena_kit` | `64.0×2.0×64.0` | `17.92×0.56×17.92` | `bottom_center` | `3,000` | `none` | VS#1 | `PENDING` |
| `prop_finish_gate_arch` | `arena_kit` | `68.0×28.0×8.0` | `19.04×7.84×2.24` | `bottom_center` | `3,800` | `none` | VS#1 | `PENDING` |
| `prop_overdrive_sonic_cone_vfx` | `environment_prop` | `8.0×8.0×10.0` | `2.24×2.24×2.80` | `center_of_mass` | `800` | `none` | VS#1 | `PENDING` |
| `prop_stadium_bleacher_kit` | `arena_kit` | `64.0×24.0×28.0` | `17.92×6.72×7.84` | `bottom_center` | `3,500` | `none` | VS#1 | `PENDING` |
| `boss_titan_haul_colossus` | `boss_creature` | `22.0×32.0×28.0` | `6.16×8.96×7.84` | `bottom_center` | `15,000` | `custom_skinned_mesh` | Phase 6 | `DEFERRED` |

---

## 4. Motion & Animation Event Marker Contract
*(All VFX/SFX/Gameplay hooks MUST subscribe to `track:GetMarkerReachedSignal("<MarkerName>")` — NEVER hardcoded `task.wait()` offsets. Sprint animation playback speed dynamically couples to normalized speed `u` so stride cadence matches the measured `0.4246 studs/step` kinematic rhythm.)*

| Animation Key | Target Rig | Priority | Looped | Duration | Authoring Track | Required Event Markers (Exact Spelling) | AssetId |
| :--- | :--- | :--- | :--- | ---: | :--- | :--- | :--- |
| `anim_lobby_warmup` | `char_vanguard_r15` | `Idle` | `true` | `2.00s` | `studio_live_animation_capture` | `SoundTrigger` | `TBD` |
| `anim_sprint_crouch_set` | `char_vanguard_r15` | `Action` | `false` | `1.00s` | `studio_live_animation_capture` | `CrouchLock`, `SoundTrigger` | `TBD` |
| `anim_sprint_launch_burst` | `char_vanguard_r15` | `Action2` | `false` | `0.35s` | `studio_live_animation_capture` | `LaunchBurst`, `VfxSpawn`, `SoundTrigger` | `TBD` |
| `anim_sprint_run_cycle` | `char_vanguard_r15` | `Movement` | `true` | `0.45s` | `studio_live_animation_capture` | `FootstepL`, `FootstepR` | `TBD` |
| `anim_sprint_overdrive` | `char_vanguard_r15` | `Action` | `true` | `0.30s` | `studio_live_animation_capture` | `OverdriveStart`, `FootstepL`, `FootstepR`, `VfxSpawn` | `TBD` |
| `anim_sprint_brake_coast` | `char_vanguard_r15` | `Action2` | `false` | `1.20s` | `studio_live_animation_capture` | `BrakeSkid`, `SoundTrigger` | `TBD` |
| `anim_verdict_victory` | `char_vanguard_r15` | `Action3` | `false` | `2.50s` | `studio_live_animation_capture` | `VfxSpawn`, `SoundTrigger` | `TBD` |
| `anim_verdict_disqualified` | `char_vanguard_r15` | `Action3` | `false` | `2.00s` | `studio_live_animation_capture` | `SoundTrigger` | `TBD` |
