---
name: 04-blender-3d-normalizer
description: Normalizes AI-generated or custom 3D meshes in Blender via Blender MCP and tools/blender_normalize_roblox.py to match ASSET_HANDOFF.json stud-to-meter dimensions, pivot rules, triangle caps, watertightness, and PBR export rules for Roblox Studio.
---

# Blender 3D Asset Normalizer (Stage 3)

## Active Stage Profile
`stage_3_blender_3d_assets` (`blender-assets` MCP + local Blender CLI ONLY; `roblox-studio` & `rea-analyzer` OFF).

## Execution Steps
1. Verify approved 2D concept turnaround sheet exists in `assets_raw/concepts/` before processing.
2. Run `tools/blender_normalize_roblox.py` (or equivalent Blender MCP `bpy` execution) driven strictly by `docs/10_project_blueprints/06_ASSET_HANDOFF.json` for `{{ASSET_LOGICAL_KEY}}`:
   - Convert `boundingBoxStuds * 0.28` meters -> scale -> `Apply All Transforms`.
   - Align origin strictly to `pivotRule` (`bottom_center`, `grip_handle`, `center_of_mass`, `hinge_axis`).
   - Clean geometry, verify watertight/non-manifold status, recalculate normals outside.
   - Enforce `tris <= maxTriangles` (hard cap 20,000) via controlled Decimate if needed.
   - Render 4-angle turntable PNG to `assets_raw/previews/{{ASSET_LOGICAL_KEY}}_turntable.png`.
   - Export `.glb` or `.fbx` (`COPY` + `Embed Textures` + `FBX_SCALE_UNITS`, `add_leaf_bones=False`) to `assets_raw/3d_exports/`.
3. Return verbatim JSON QA report (`[G-ASSET3D]`) + turntable path and pause for Human Director visual sign-off before Studio import into `ASSET Place`.
