---
name: 01-reference-game-dissector
description: Dissects existing reference games into clean-room, mathematically grounded GAME_DNA.json blueprints using REA MCP (scoped static analysis), MAME Lua RAM telemetry curve fitting, or 60fps video frame audits without copying proprietary code or assets.
---

# Reference Game Dissector (Stage 1A — Clean-Room Firewall)

## Active Stage Profile
`stage_1a_reference_dissection` (`rea-analyzer` MCP + local Python/MAME/ffmpeg ONLY; `roblox-studio` & `blender-assets` MUST be OFF).

## Authoritative Reference
Follow `docs/00_universal/05_REFERENCE_GAME_DISSECTION_PLAYBOOK.md` strictly.

## Hard Rules
1. Never inspect or bypass DRM, copy protection, license validators, or anti-cheat logic.
2. Never claim to extract 3D meshes or modern engine scripts from 2D arcade ROMs or stripped binaries.
3. Scope every static REA pass to `<= 15` functions within ONE focused subsystem.
4. Separate `[MEASURED]` facts (with REA digest, MAME CSV $R^2$, or video frame index) from `[INFERRED]` design estimates, and populate `unknowns[]` honestly.
5. Normalize all extracted 60fps formulas into delta-time (`dt`) mathematical models ready for Roblox.

## Outputs
- `docs/10_project_blueprints/02_REFERENCE_GAME_DNA.json`
- `docs/10_project_blueprints/02_REFERENCE_MECHANICS_SPEC.md`
- Return Proof-of-Work packet (`[G-RESEARCH]`) for Brain audit before disabling `rea-analyzer`.
