# Changelog — Hyper Stride: Apex Games
**Document Tier**: Tier 3 (Updated Every Milestone / Release)

---

## [v0.2.0-greybox-vs1] — 2026-12-23
### Added
- **Stage 1A / 1B Clean-Room Blueprint Freeze (`TASK-015`)**:
  - Rebranded clean-room IP to **Hyper Stride: Apex Games** (`hyper-stride` / `hyper_stride_v1`, `Apex Coins` / `Apex Medals`).
  - Extracted 68EC020 RENDA quadratic drag physics, parabolic response curve, 13-event qualifying matrix (416 cells), 7-archetype stat table, and Event 00 sprint kinematics into `docs/10_project_blueprints/02_REFERENCE_GAME_DNA.json` & `02_REFERENCE_MECHANICS_SPEC.md`.
  - Authored Tier 2 studio blueprints `01` through `09` including Network/Security (`32-byte` `buffer` `RaceSnapshot`, 45Hz aliasing `AntiMacroDetector`), Zero-P2W Monetization/Launch, Worldview/Character Bible, Technical Design Doc, and Mobile SafeArea UI/UX spec.
- **Phase 2A Headless Pure MathCore (`TASK-020` / `TASK-025B`)**:
  - Built `tools/compile_profile.luau` → generates strictly typed `src/shared/Profiles/ActiveProfile.luau`.
  - Implemented pure `--!strict` `MathCore` (`RendaPhysics`, `RhythmCombo`, `SprintKinematics`, `BotController`, `VerdictEngine`), `GameTypes`, `NetworkSchema`, `IEventModule`, `SanityValidator`, and `AntiMacroDetector`.
  - Verified 5/5 Lune unit & fuzz suites (`12Hz=9.585s Δ=0.005s`, `14Hz=8.898s Δ=0.002s`, `30/60/144fps spread=0.00096s`, 30Hz/45Hz/15.5Hz robotic macros blocked, 8.1ms human jitter clean, 32B buffer error `0.001765`, 8/8 economy exploits rejected).
- **Phase 2B/2C Playable Greybox Vertical Slice #1 (`TASK-025` / `TASK-025C` / `TASK-029`)**:
  - Wired single-entry `Bootstrap.server/client.luau`, `MatchService`, `TurboSprintServer` (8-lane AI Bot Backfill, Maglev Express rival, `Janitor` teardown), `InputAdapter` (PC/Console/Mobile SafeArea + TouchGui jump suppression), `ClientPredictor`, `RivalInterpolator`, `CameraDirector`, `VfxManager` (4-level VFX toggle), `HudController`, and `PodiumAndVerdictUI`.
  - Added structured server telemetry logs for `OVERDRIVE_70PCT`, `FINISH`, and `VERDICT`.
  - Verified live 2+ consecutive heats via Roblox Studio MCP (`[G-PLAYTEST]` PASS: `0` Lua errors, `0` Infinite Yield warnings, `ActiveArenaPresent=false` on both resets).
