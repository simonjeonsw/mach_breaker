# Visual Style Bible & 3D/Motion Asset Contract — Mach Breakers
**Document Tier**: Tier 2 (Project Blueprint — Freeze Before Phase 4)  
**Project Slug**: `mach-breakers` | **Status**: `DRAFT` *(Synced with `06_ASSET_HANDOFF.json`)*

---

## 1. Art Direction & Style Bible (Locked)
- **Visual Style Keyword**: `Neo-Arcade Vibrant Athletic Stylized` (crisp 1990s arcade sports spectacle translated into clean Roblox 3D silhouettes, inspired by NB-2 bright daytime stadiums & supersonic energy VFX without copying any 2D sprites).
- **Silhouette & Proportion Rule**: `R15 Stylized Heroic Proportions (~5.8–7.1 Studs tall by archetype)`, exaggerated limb readability at high sprint velocity on 6-inch mobile displays.
- **Locked Color Palette (Hex)**:
  - Primary Brand (Supersonic Cobalt): `#0066FF`
  - Secondary Accent (Mach Solar Gold): `#FFD000`
  - Neutral Environment Base (Track Terracotta / Stadium Concrete): `#C84B31` / `#E4E8EE`
  - Positive / Qualified / New Record Feedback: `#00E676`
  - Danger / Telegraph / Mach Overdrive Warning: `#FF2E4C`
- **PBR & Lighting Baseline**:
  - Roughness: `0.60–0.85` (stylized athletic matte fabrics & track rubber) | Metalness: `0.0` (clothing/skin) / `0.85` (bullet train chrome, finish arch trusses, starting blocks).
  - `Lighting.Technology`: `ShadowMap` (crisp daytime stadium sun shadows, guaranteed 30+ FPS mobile fallback).

---

## 2. 2D Concept Turnaround Gate Rules
- Every hero character/boss/prop MUST have an approved 2D turnaround sheet in `assets_raw/concepts/` BEFORE 3D generation.
- Characters MUST use neutral **T-Pose**, solid neutral background, flat even lighting, showing Front / Side / Back views.
- **Clean-Room Rule**: Zero ROM sprite rips (`mb1obj*`, `mb1_scr*`, `mb1_rot*`) may be placed in `assets_raw/`. All designs are original clean-room athletes and stadium assets.

---

## 3. 3D Model Registry Summary (Synced 1:1 with `06_ASSET_HANDOFF.json`)
*(Conversion ratio: `1 Stud = 0.28 Meters`)*

| Logical Key (`AssetRegistry`) | Category | Size (Studs X×Y×Z) | Size (Meters, ×0.28) | Pivot Rule | Max Tris | Rig Type | Phase | Status |
| :--- | :--- | :--- | :--- | :--- | ---: | :--- | :--- | :--- |
| `char_vanguard_r15` | `player_avatar` | `3.0×6.68×2.0` | `0.84×1.87×0.56` | `bottom_center` | `12,000` | `roblox_r15_autosetup` | VS#1 | `PENDING` |
| `char_zephyr_r15` | `player_avatar` | `2.6×5.82×1.8` | `0.73×1.63×0.50` | `bottom_center` | `12,000` | `roblox_r15_autosetup` | VS#1 | `PENDING` |
| `char_colossus_r15` | `player_avatar` | `4.2×7.11×2.8` | `1.18×1.99×0.78` | `bottom_center` | `12,000` | `roblox_r15_autosetup` | VS#1 | `PENDING` |
| `prop_bullet_train_head` | `environment_prop` | `12.5×14.0×64.0` | `3.50×3.92×17.92` | `bottom_center` | `4,000` | `none` | VS#1 | `PENDING` |
| `prop_starting_block` | `environment_prop` | `2.8×1.2×3.4` | `0.78×0.34×0.95` | `bottom_center` | `1,200` | `none` | VS#1 | `PENDING` |
| `arena_sprint_track_segment` | `arena_kit` | `64.0×2.0×64.0` | `17.92×0.56×17.92` | `bottom_center` | `3,000` | `none` | VS#1 | `PENDING` |
| `prop_finish_gate_arch` | `arena_kit` | `68.0×28.0×8.0` | `19.04×7.84×2.24` | `bottom_center` | `3,800` | `none` | VS#1 | `PENDING` |
| `prop_mach_sonic_cone_vfx` | `environment_prop` | `8.0×8.0×10.0` | `2.24×2.24×2.80` | `center_of_mass` | `800` | `none` | VS#1 | `PENDING` |
| `prop_stadium_bleacher_kit` | `arena_kit` | `64.0×24.0×28.0` | `17.92×6.72×7.84` | `bottom_center` | `3,500` | `none` | VS#1 | `PENDING` |
| `boss_titan_haul_kaiju` | `boss_creature` | `22.0×32.0×28.0` | `6.16×8.96×7.84` | `bottom_center` | `15,000` | `custom_skinned_mesh` | Phase 6 | `DEFERRED` |

---

## 4. Motion & Animation Event Marker Contract
*(All VFX/SFX/Gameplay timing MUST bind via `track:GetMarkerReachedSignal("<MarkerName>")` — zero hardcoded `task.wait()` offsets. Sprint animation playback speed scales dynamically with normalized velocity `u` to match the ROM's distance-driven `16`-unit stride cadence.)*

| Animation Key | Target Rig | Priority | Looped | Duration | Authoring Track | Required Event Markers (Exact Spelling) | AssetId |
| :--- | :--- | :--- | :--- | ---: | :--- | :--- | :--- |
| `anim_sprint_crouch_set` | `char_vanguard_r15` | `Action` | `false` | `1.00s` | `studio_live_animation_capture` | `CrouchLock`, `SoundTrigger` | `TBD` |
| `anim_sprint_launch_burst` | `char_vanguard_r15` | `Action2` | `false` | `0.35s` | `studio_live_animation_capture` | `LaunchBurst`, `VfxSpawn`, `SoundTrigger` | `TBD` |
| `anim_sprint_run_cycle` | `char_vanguard_r15` | `Movement` | `true` | `0.45s` | `studio_live_animation_capture` | `FootstepL`, `FootstepR` | `TBD` |
| `anim_sprint_mach_overdrive` | `char_vanguard_r15` | `Action` | `true` | `0.30s` | `studio_live_animation_capture` | `MachBoostStart`, `FootstepL`, `FootstepR`, `VfxSpawn` | `TBD` |
| `anim_verdict_victory` | `char_vanguard_r15` | `Action3` | `false` | `2.50s` | `studio_live_animation_capture` | `VfxSpawn`, `SoundTrigger` | `TBD` |
| `anim_verdict_disqualified` | `char_vanguard_r15` | `Action3` | `false` | `2.00s` | `studio_live_animation_capture` | `SoundTrigger` | `TBD` |
