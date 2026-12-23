# Antigravity Workspace Rules (Always-On Mirror)
Read `docs/00_universal/01_AGENT_GOVERNANCE_AND_GATES.md` as authoritative law.

1. **Zero-Evidence-No-Done**: Never declare any script, test, 3D mesh, animation, or publish complete without pasting exact verbatim stdout/stderr, exit codes, Studio Playtest logs, or Blender JSON QA reports.
2. **Stage Isolation**: Verify that ONLY the MCP servers listed in `configs/stage-mcp-profiles.json` for the current stage are active.
3. **Clean-Room Firewall**: Raw reference binaries/ROMs live ONLY in `research_sandbox/`. Never copy proprietary code, ROM bytes, names, or copyrighted assets into `src/` or `assets_raw/`. Never bypass DRM or anti-cheat.
4. **Partially-Managed Rojo**: Never sculpt complex 3D characters/environments via Luau `Instance.new("Part")` loops. Build greybox first, generate `ASSET_HANDOFF.json`, normalize real meshes in Blender, and swap via `AssetRegistry.luau`.
5. **Zero Hardcoding**: All tunable gameplay numbers live in `configs/profiles/*.json` -> `src/shared/Profiles/`. Animation timing uses `GetMarkerReachedSignal()`, never hardcoded `task.wait()`.
6. **Proof-of-Work Return Format**: End every completed dispatch with the standard return packet in `docs/00_universal/04_DISPATCH_AND_PROOF_PROTOCOL.md` and update `docs/20_live_ops_state/01_HANDOFF_STATE.md`.
