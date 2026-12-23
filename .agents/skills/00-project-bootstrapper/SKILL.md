---
name: 00-project-bootstrapper
description: Initializes a new Roblox game repository from the Universal Roblox Game Factory Template using PROJECT_MANIFEST.json, validates Rokit/Lune toolchain health, and prepares Phase 0 proof-of-work for Brain audit.
---

# Project Bootstrapper (Phase 0)

## Active Stage Profile
`stage_0_bootstrap` (All MCP servers DISABLED).

## Execution Steps
1. Verify `PROJECT_MANIFEST.json` exists and contains zero unresolved `{{...}}` placeholders for `project` and `scaleAndBudgets`. If missing, STOP and list missing keys.
2. Run `python3 tools/bootstrap_project.py --manifest PROJECT_MANIFEST.json` to instantiate all `*.template.*` files cleanly.
3. Run `rokit install` (if needed) and `lune run tools/doctor` to verify CLI tool readiness (`rojo`, `wally`, `lune`, `selene`, `stylua`, `luau-lsp`, `asphalt`, `rbxcloud`).
4. Run `lune run tools/source_map_gen` to initialize `docs/20_live_ops_state/04_SOURCE_MAP_INDEX.json`.
5. Update `docs/20_live_ops_state/01_HANDOFF_STATE.md` and return the standard Proof-of-Work Return Packet with verbatim `doctor` output.
