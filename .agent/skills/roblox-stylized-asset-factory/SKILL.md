---
name: roblox-stylized-asset-factory
description: Universal Clean Stylized Mid-Poly 3D asset production standard for Roblox Studio + Blender. Enforces 3-tier silhouette hierarchy, uniform hard-surface bevels, 60-30-10 shared palette/trim-sheet PBR materials, strict Roblox coordinate/pivot/manifold/poly budgets from ASSET_HANDOFF.json, and an 18-Point Self-Audit Visual Rubric.
---

# Roblox Stylized Asset Factory (Universal Stage 3 Standard)

## Purpose & Applicability
Use this skill for **Stage 3 (`stage_3_blender_3d_assets`)** across any project in the Universal Roblox Game Factory. It defines the **Clean Stylized Mid-Poly Standard** — sharp, bright, high-readability game art engineered for 6-inch mobile screens and 60 FPS desktop/console clients (NOT heavy photorealistic sculpts, NOT crude raw un-beveled cubes).

## 1. Stage Isolation & Single Source of Truth
- **Active MCP Profile**: `stage_3_blender_3d_assets` (`blender-assets` / headless Blender CLI ONLY; `roblox-studio`, `rea-analyzer`, and `motion-tools` MUST be OFF).
- **Zero Hardcoding Rule**: Read exact `boundingBoxStuds`, `studToMeterRatio` (`0.28`), `maxTriangles`, `maxTexturePx`, `pivotRule`, `forwardAxisBlender` (`-Y`), and `exportFormat` (`glb` / `fbx`) strictly from `docs/10_project_blueprints/06_ASSET_HANDOFF.json` and `PROJECT_MANIFEST.json`.
- **Coordinate Conversion**:
  - Roblox `(X_width, Y_height, Z_depth)` -> Blender `(X = X_width * ratio, Y = Z_depth * ratio, Z = Y_height * ratio)`.
  - Forward Axis in Blender: **`-Y`** (front faces toward `-Y` so Roblox Studio GLB/FBX import aligns with `-Z` LookVector).
  - Pivot Rule: **`bottom_center`** (`min_z == 0.0`, `center_x == 0.0`, `center_y == 0.0` within `0.01m`), unless `ASSET_HANDOFF.json` explicitly specifies `center_of_mass` or `grip_handle`.

## 2. Clean Stylized Mid-Poly Geometry Standard
1. **3-Tier Silhouette Hierarchy**:
   - **Primary Forms (70% visual read)**: Bold, unmistakable macro silhouette readable in pure black-and-white at 64px thumbnail scale (chamfered arches, tapered aero hulls, athletic V-taper silhouettes).
   - **Secondary Forms (25% visual read)**: Functional structural breaks — armor seams, cowlings, bumper ribs, recessed cockpit frames, canopy trusses, inlaid track curbs, and hydraulic housing collars.
   - **Tertiary Accents (5% visual read)**: High-contrast emissive strips, kinetic vents, trim brackets, and grip ridges placed ONLY at focal points so surfaces stay clean and never look visually noisy.
2. **Uniform Hard-Surface Bevel Discipline**:
   - Apply a uniform **1-step (or 2-segment chamfered) hard-surface bevel (`0.02m–0.04m` scaled proportionally to prop size)** on major outer silhouette edges so specular highlights catch cleanly under Roblox `ShadowMap` / `Future` lighting.
   - Never leave razor-sharp 90-degree raw box edges on hero surfaces, and never waste triangles on sub-centimeter micro-bevels invisible at gameplay distance.
3. **Shading & Normals**:
   - Use **Auto-Smooth normals** (`shade_smooth_by_angle` / Weighted Normals at ~`35–42 deg`) so curved lofts shade smoothly while crisp chamfered panel faces remain razor-flat.
   - Always run `remove_doubles` (`0.0001m`) and `normals_make_consistent(inside=False)`.
4. **Manifold & Watertight Guarantee**:
   - Every exported mesh MUST pass **`nonManifoldEdges == 0`** AFTER any decimation pass.
   - Never construct thin single-sided open planes/strips for structural blades, heels, canopies, or arch walls; always build closed solid volumes with capped ends and clean loop bridges.
   - For hollow structures (arches, gates, tunnels), construct solid multi-segment frame pillars and headers around a true open passage — NEVER use boolean cutouts that leave degenerate n-gons or non-manifold seams.

## 3. Shared Palette & Trim-Sheet PBR Material Standard (60-30-10 Rule)
- **60-30-10 Color Balance**:
  - **60% Neutral Primary Surface**: Clean matte-satin structural ceramic, painted composite, or track elastomer (e.g., Orbital White `#EBF0F8`, Track Terracotta `#C84B31`).
  - **30% Structural Secondary**: High-contrast dark mechanical chassis/under-frame (`#101622` Dark Slate) or brand-defining body panel color (`#0066FF` Cobalt, `#00D4FF` Cyan, `#FF2E4C` Crimson).
  - **10% Focal / Emissive Accents**: High-luminance emissive kinetic conduits, visors, lane strips, and speed ribs (`#FFD000` Solar Gold, `#00D4FF` Electric Cyan).
- **Stylized Principled BSDF Construction**:
  - Look up shader nodes by `node.type` (`"BSDF_PRINCIPLED"`, `"AMBIENT_OCCLUSION"`, `"MIX"`, `"VERTEX_COLOR"`), never localized node names.
  - Keep Roughness crisp and intentional: matte technical gear/elastomer (`0.55–0.80`), satin painted armor (`0.32–0.48`), glossy cockpit glass (`0.08–0.18`), metallic trim (`Metallic 0.80–0.90`, `Roughness 0.22–0.35`).
  - Add subtle procedural **Ambient Occlusion** (`0.12–0.22` crevice darkening) and/or **subtle top-down gradient shading** (baked cleanly to a `Color` vertex color attribute `Col` for GLB/Roblox survival) so forms pop cleanly without noisy grunge textures.
  - **Mobile VRAM Discipline**: Share a single project palette material library (`style_palette_lib.py`) or `512px` prop / `1024px` hero trim sheets so batching stays high and client memory remains well under `850 MB`.

## 4. Strict Technical Budgets & Automated QA Gate (`[G-ASSET3D]`)
| Metric | Standard Prop | Hero Prop / Arena Kit | R15 Character | Hard Ceiling |
|---|---:|---:|---:|---:|
| Triangle Budget | `<= 1,200–4,000` | `<= 3,000–4,000` | `6,000–9,500` (`<= 10,742`) | `<= 20,000` |
| Max Texture Resolution | `512px` | `512–1024px` | `1024px` | `1024px` |
| Non-Manifold Edges | `0` | `0` | `0` | `0` |
| Origin Tolerance | `<= 0.01m` | `<= 0.01m` | `<= 0.01m` | `<= 0.01m` |
| Dimension Accuracy | `<= 1.0%` | `<= 1.0%` | `<= 1.0%` | `<= 1.0%` |

Every asset MUST run through `tools/blender_normalize_roblox.py` and emit:
- Normalized export in `assets_raw/3d_exports/<logicalKey>.<fmt>`
- 4-angle EEVEE turntable PNGs in `assets_raw/previews/<logicalKey>_{front,side,back,three_quarter}.png`
- Verbatim JSON QA report with `status == "PASS"`.

## 5. Mandatory 18-Point Self-Audit Visual Rubric (Gate 3B)
Inspect ALL 4 turntable angles (`front`, `side`, `back`, `three_quarter`) for every asset and score **9 criteria from `0` to `2`** (`0 = Fail / Rework Required`, `1 = Acceptable / Minor Polish`, `2 = Production Ready`).
**Pass Threshold**: **`>= 14 / 18`** AND **ZERO `0` scores** on any criterion.

| # | Criterion | 0 (Reject) | 1 (Acceptable) | 2 (Production Ready) |
|---|---|---|---|---|
| 1 | **Silhouette Readability** | Blobby/primitive cube or unreadable outline | Recognizable shape, minor clutter | Crisp iconic 3-tier silhouette readable at 64px |
| 2 | **Proportions & Scale** | Off-spec axis ratio or distorted scale | Within 1% max axis, minor secondary drift | Exact `ASSET_HANDOFF.json` proportions across all 3 axes |
| 3 | **Bevel & Surface Cleanliness** | Harsh shading artifacts, inverted normals, or un-beveled blocks | Mostly clean with minor pinch/facet | Crisp uniform chamfers & clean Auto-Smooth highlights |
| 4 | **Palette Cohesion (60-30-10)** | Clashing colors or flat monochrome grey | Matches palette with uneven balance | Textbook 60-30-10 brand cohesion across roster/kit |
| 5 | **Focal & Emissive Accents** | Missing accents or blown-out over-glow | Accents present but weak contrast | Clean high-contrast emissive ribs/visors guide the eye |
| 6 | **Orientation `-Y` Clarity** | Facing wrong axis or ambiguous front/back | Correct `-Y` front, subtle directionality | Unmistakable `-Y` forward facing verified on all 4 views |
| 7 | **Watertight Manifold** | Any `nonManifoldEdges > 0` or visible holes | Watertight (`0`) with minor internal overlap | Strictly `0` non-manifold edges, solid closed volumes |
| 8 | **Poly Budget Headroom** | Exceeds budget or triggered harsh Decimate | Within budget (`>90%` used) | Cleanly within budget with healthy headroom & clean edge flow |
| 9 | **Modular Snap Alignment** | Floating off ground or misaligned edges | Planted at `Z=0`, minor edge overhang | Exact `bottom_center` origin & clean tile/grid alignment |
