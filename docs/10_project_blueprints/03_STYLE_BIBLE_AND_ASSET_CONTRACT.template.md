# Visual Style Bible & 3D/Motion Asset Contract — {{GAME_DISPLAY_NAME}}
**Document Tier**: Tier 2 (Project Blueprint — Freeze Before Phase 4)
**Project Slug**: `{{PROJECT_SLUG}}` | **Status**: `DRAFT` | `DIRECTOR_APPROVED`

---

## 1. Art Direction & Style Bible (Locked)
- **Visual Style Keyword**: `TBD_PHASE_1` (e.g., Stylized Low-Poly, Neo-Arcade Vibrant, Hand-Painted Fantasy)
- **Silhouette & Proportion Rule**: `R15 Stylized (~5.2 Studs tall), bold readable silhouettes for 6-inch mobile screens`
- **Locked Color Palette (Hex)**:
  - Primary Brand: `#TBD`
  - Secondary Accent: `#TBD`
  - Neutral Environment Base: `#TBD`
  - Positive / Reward Feedback: `#TBD`
  - Danger / Telegraph Warning: `#TBD`
- **PBR & Lighting Baseline**:
  - Roughness: `0.6–0.85` (stylized matte) | Metalness: `0.0` (non-metal) / `0.85` (accents)
  - `Lighting.Technology`: `ShadowMap` or `Future` (verify mobile fallback)

---

## 2. 2D Concept Turnaround Gate Rules
- Every hero character/boss/prop MUST have an approved 2D turnaround sheet in `assets_raw/concepts/` BEFORE 3D generation.
- Characters MUST use neutral **T-Pose**, solid neutral background, flat even lighting, showing Front / Side / Back views.

---

## 3. 3D Model Registry Summary (Synced with `06_ASSET_HANDOFF.json`)
| Logical Key (`AssetRegistry`) | Category | Size (Studs X×Y×Z) | Size (Meters, ×0.28) | Pivot Rule | Max Tris | Rig Type | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `placeholder_hero_prop` | `environment_prop` | `4×4×4` | `1.12×1.12×1.12` | `bottom_center` | `4000` | `none` | `PENDING` |

---

## 4. Motion & Animation Event Marker Contract
| Animation Key | Target Rig | Priority | Looped | Authoring Track | Required Event Markers (Exact Spelling) | AssetId |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `anim_primary_action` | `player_r15` | `Action` | `false` | `studio_live_animation_capture` | `HitStart`, `HitEnd`, `VfxSpawn`, `SoundTrigger` | `TBD` |
