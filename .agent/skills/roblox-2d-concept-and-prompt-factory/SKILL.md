---
name: roblox-2d-concept-and-prompt-factory
description: Universal Pre-3D 2D Concept-First Workflow and Image-to-3D-Ready Prompt Factory for Roblox Game Factory titles. Enforces neutral studio backdrops, orthographic A-Pose character turnarounds, isometric prop/building grids, even lighting, zero-text rules, dynamic 60-30-10 palette injection, and the 07_CONCEPT_ART_AND_PROMPT_REGISTRY.json SSOT schema.
---

# Roblox 2D Concept & Prompt Factory (Universal Pre-3D Art Standard)

## Purpose & Applicability
Use this skill across any project in the Universal Roblox Game Factory **before** modeling, procedurally generating, or running Image-to-3D synthesis in Stage 3 (`stage_3_blender_3d_assets`). Every playable hero, NPC, drone, lobby building, equipment prop, arena kit, VFX mesh, and UI icon system starts as a clean, unambiguous, clean-room 2D concept anchored to a single parameterized JSON registry.

## 1. Pre-3D Concept-First Workflow Across All 7 Asset Classes
| Asset Class | Framing & Orthographic Standard | Primary Readability Goal |
|---|---|---|
| **Playable Characters** (`player_avatar`) | 3-view orthographic turnaround (**Front / Side / Back**) in strict symmetrical upright **A-Pose** (arms `35°–48°` downward, clear neck & inner-thigh gap) | Instant silhouette & archetype class recognition on 6-inch mobile screens; Roblox Avatar Auto-Setup compatibility |
| **NPCs & Drones** (`npc_humanoid` / `npc_drone`) | 3-view orthographic turnaround (Front / Side / Back) + hovering neutral rest pose | Distinct friendly role silhouette (shopkeeper, referee, announcer) without competing with playable athletes |
| **Modular Buildings & Lobby Hubs** (`env_building`) | Clean **three-quarter isometric orthographic grid** showing Front-3/4, Side Elevation, and Floor Footprint cues | Clear walk-in portal/gate sightlines, modular snapping edges, and unobstructed player traversal |
| **Props & Equipment** (`environment_prop` / `equipment`) | Three-quarter hero view + Front & Side elevation on a clean studio grid | Immediate functional clarity (`-Y` forward direction, grip/footplate contact, scale cues) |
| **Arena Environments & Kits** (`arena_kit`) | Three-quarter modular tile elevation showing seam edges (`-Y` to `+Y` seamless tiling) | Crisp lane/boundary contrast against moving player silhouettes; zero muddy ground clutter |
| **VFX Meshes** (`vfx_mesh`) | Front-3/4 + Side orthographic view on mid-neutral studio backdrop | Bold concentric / directional energy forms readable at 60 FPS with zero visual noise |
| **UI Iconography & Style Kits** (`ui_kit`) | Structured dark-slate moodboard grid showcasing HUD bars, button states, rarity badges, and flat vector icon sheet | Consistent corner chamfering, 60-30-10 color contrast, and instant legibility at `24–48px` mobile icon size |

## 2. Mandatory 3D-Ready & Image-to-3D-Ready Format Rules
Every prompt generated for 2D concept sheets MUST strictly enforce ALL 5 format invariants:
1. **Clean Solid Neutral Studio Background**:
   - Use **solid neutral light gray (`#D8DCE2` / `#C8CDD5`)** for all bright, white, metallic, or vivid 3D modeling sheets so Image-to-3D segmentation masks cleanly extract silhouettes with zero edge bleed.
   - Use **solid dark slate (`#101622`)** exclusively for UI/UX moodboards, HUD kits, and glowing emissive VFX style sheets.
2. **Strict Orthographic Geometry & Symmetrical A-Pose**:
   - Characters MUST stand in a **strict symmetrical upright A-Pose** (NEVER dynamic action poses, NEVER crossed arms, NEVER I-Pose with arms glued to ribs, NEVER perspective fish-eye distortion).
   - Buildings, modular kits, and props MUST use **clean orthographic / isometric three-quarter studio grids** with feet/bases planted flat on an implied horizontal ground line.
3. **Crisp Even Studio Lighting (Zero Harsh Cast Shadows)**:
   - Require **flat, soft, even wrap-around studio illumination** with zero dramatic rim spotlights, zero dark ground drop shadows, and zero harsh directional shadows — preventing Image-to-3D pipelines from baking fake black shadows into diffuse albedo maps.
4. **Strict Zero-Text Rule**:
   - Append verbatim to every modeling reference prompt:
     `"Do not render any text, labels, letters, numbers, logos, callout arrows, or watermarks."`
   - Text/labels pollute Image-to-3D depth estimators and contaminate clean 3D silhouette references.
5. **Dynamic 60-30-10 Palette Injection**:
   - Never hardcode ad-hoc hex colors in ad-hoc prompts. Inject exact project palette tokens (`60%` Primary Neutral Surface, `30%` Structural Secondary / Archetype Brand, `10%` Focal Emissive Accent) dynamically from the project's palette JSON (e.g., `tools/blender_generators/asset_style_palette.json`) and `03_STYLE_BIBLE_AND_ASSET_CONTRACT.md`.

## 3. Parameterized Prompt Templates
### Character Turnaround Prompt Formula
```text
Clean stylized Neo-Arcade 3D-ready orthographic character turnaround sheet showing FRONT, SIDE, and BACK views aligned horizontally in a strict symmetrical upright A-POSE (arms angled 42 degrees downward, clear gap between arms and torso, clear inner-thigh separation, distinct neck). Subject: {{DISPLAY_NAME}} ({{HEIGHT_STUDS}} studs heroic Roblox R15 proportion, {{SILHOUETTE_SUMMARY}}). Materials & 60-30-10 Palette: {{PRIMARY_NEUTRAL_HEX}} ceramic athletic armor (60%), {{DARK_SLATE_HEX}} articulated under-suit joints + {{ARCHETYPE_HEX}} sculpted accent plates (30%), {{EMISSIVE_HEX}} glowing helmet visor and dedicated chest/spine Kinetic Core vents (10%). Clean stylized mid-poly hard-surface bevels, solid watertight footwear planted flat on ground line, zero loose capes or photorealistic grunge. Solid neutral light gray studio background, crisp even flat studio lighting with zero harsh cast shadows. Do not render any text, labels, letters, numbers, or watermarks.
```

### Prop / Building / Arena Kit Prompt Formula
```text
Clean stylized mid-poly 3D-ready studio concept sheet showing a three-quarter isometric view alongside clean front and side elevations on a solid neutral light gray studio background. Subject: {{DISPLAY_NAME}} ({{WIDTH_STUDS}} x {{HEIGHT_STUDS}} x {{DEPTH_STUDS}} studs Roblox modular asset, {{DESIGN_SUMMARY}}). Materials & 60-30-10 Palette: {{PRIMARY_NEUTRAL_HEX}} (60%), {{SECONDARY_HEX}} (30%), {{ACCENT_EMISSIVE_HEX}} glowing focal trim (10%). Crisp uniform hard-surface chamfers, bold 3-tier silhouette readability for mobile displays, flat bottom contact plane, crisp even studio lighting with zero harsh cast shadows. Do not render any text, labels, letters, numbers, or watermarks.
```

## 4. Standard SSOT Registry Schema (`07_CONCEPT_ART_AND_PROMPT_REGISTRY.json`)
Every project MUST maintain `docs/10_project_blueprints/07_CONCEPT_ART_AND_PROMPT_REGISTRY.json` as the Single Source of Truth linking 2D concepts, prompts, and 3D production status:

```json
{
  "schemaVersion": "1.0.0",
  "projectSlug": "<project-slug>",
  "handoffRef": "docs/10_project_blueprints/06_ASSET_HANDOFF.json",
  "paletteRef": "tools/blender_generators/asset_style_palette.json",
  "assets": [
    {
      "assetKey": "<logicalKey>",
      "category": "player_avatar | npc_drone | env_building | environment_prop | arena_kit | vfx_mesh | ui_kit",
      "wave": "wave_1_launch | wave_2_roster | wave_2_lobby | wave_2_events",
      "status": "pending_2d | approved_2d | approved_2d_lineup | 3d_normalized | studio_integrated",
      "conceptSheetPath": "assets_raw/concepts/<file>.png",
      "paletteKeys": ["orbital_white", "dark_slate", "primary_cobalt", "solar_gold"],
      "targetDimensionsStuds": { "x": 3.0, "y": 6.2, "z": 2.0 },
      "promptTemplateEn": "<complete 3D-ready English prompt with zero-text rule>"
    }
  ]
}
```

## 5. Gate 3A -> Stage 3 Handoff Checklist
- [ ] Every asset entry in `07_CONCEPT_ART_AND_PROMPT_REGISTRY.json` matches exact dimensions in `06_ASSET_HANDOFF.json` (when modeled) and palette keys in `asset_style_palette.json`.
- [ ] Every modeling prompt specifies solid neutral studio backdrop, orthographic A-Pose or isometric framing, even lighting, and the verbatim zero-text prohibition.
- [ ] Clean-room IP compliance: 100% original silhouette, proportions, and naming — zero third-party copyrighted references.
