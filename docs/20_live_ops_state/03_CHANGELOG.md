# Changelog — Hyper Stride: Apex Games
**Document Tier**: Tier 3 (Updated Every Milestone / Release)

---

## [v0.5.0-phase3-complete] — 2026-12-24
### Added & Fixed (`TASK-040B` — Phase 3E Final 8-Point White-Box Closure)
- **Ranked-Only Official World Record Isolation & Multi-WR Tie Guard**:
  - Added `VerdictEngine.CanClaimOfficialWorldRecord(modeId, rankedValid)` and `VerdictEngine.IsStrictlyBetterScore(candidate, currentBest, direction)` across `MatchService`, `TurboSprintServer`, `AeroGliderServer`, and `TowerBreakerServer` so Casual/Knockout runs (with archetype boosts & lag-assist) never claim official World Records or `+3 Apex Medals`, and a slower 2nd-place WR in the same heat never overwrites a faster 1st-place WR.
- **Instant-Start Authority & Cross-Mode Hijack Guard**:
  - Added `QueueManager.CanTriggerInstantStart(state, userId, activeCountdownModeId)` and wired `canStartNowByUser` in `LobbyQueueService` + `QueueAndPartyUI` (`"START NOW!"` vs `"WAITING..."`).
- **Party Room Join UI & 1-Tap Open Room Pill**:
  - Upgraded `QueueAndPartyUI.luau` (`282x184`, `DisplayOrder=20`) with `RoomCodeInput` (`TextBox`), `JoinPartyButton`, and mobile-friendly 1-tap `QuickJoinRoomButton` for open party rooms.
- **Initial Spawn Safety, Race Deck Movement Lock & Warmup Token Guard**:
  - Updated `EnvironmentService.luau` to enforce `_ensureCharacterInHub` within `85` studs of `HeliosLobbyHub`, lock parked racers on `StadiumViewingDeck` (`WalkSpeed=0, JumpPower=0, JumpHeight=0`), restore Lobby movement (`WalkSpeed=16, JumpPower=50, JumpHeight=7.2`), and guard `LobbyWarmupPad` timers with `_warmupTokenByUser` + `_parkedUserIds`.
- **`RETRY_HEAT` Participant Guard, Consensus Auto-Requeue & Client Feedback**:
  - Guarded `RETRY_HEAT` strictly to heat participants (`_playerLanes[userId] ~= nil`), triggered consensus instant `RESET` + `EnqueuePlayerForRetry`, and added `"QUEUED FOR RETRY ✓"` repeat-click lock in `PodiumAndVerdictUI.luau`.
- **Per-Player Lobby Mode/Event Isolation**:
  - Isolated per-player Lobby mode/event selection in `MatchService`, `LobbyQueueService` (`_playerSelectedEvent`), and `Bootstrap.client.luau` (`localPreferredModeId` / `localPreferredEventId`) so `StateSync` never hijacks another browsing player's Lobby UI.
- **Blender 4.x/5.x EEVEE Compatibility & Lune Test 16**:
  - Updated `tools/blender_normalize_roblox.py` engine priority to `("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE", "CYCLES")` and expanded `tests/lune/runner.luau` to **16/16 PASS** (`Test_16_Phase3E_Closure_Guards`).

## [v0.5.0-phase3e-lobby-audit-seal] — 2026-12-24
### Added
- **Phase 3E 3D Helios Orbital Lobby Hub & Walk-In Queue/Party System (`TASK-040`)**:
  - Added `EnvironmentService.luau` owning persistent Neo-Arcade daylight `Lighting`/`Atmosphere`/`BloomEffect` and `Workspace.HeliosLobbyHub` (`Z=-220`): `140x4x140` Orbital Plaza + `SpawnLocation` + safety guardrails, 3 glowing walk-in Queue Gates (`Gate_CASUAL_HEAT`, `Gate_KNOCKOUT_TOURNAMENT`, `Gate_RANKED_TIMETRIAL`) with live `BillboardGui` counters, `LobbyWarmupPad`, `ShopShowcaseBooth` (`ProximityPrompt` -> `Rem_OpenShop`), 3D Champion Podium & live `SurfaceGui` Server Record Jumbotron, and `StadiumViewingDeck` for active racers.
  - Added pure `QueueManager.luau`, `LobbyQueueService.luau`, and `QueueAndPartyUI.luau` with opt-in matchmaking (zero forced hijacking of Lobby browsers), same-server Party Rooms (up to 8 players, `+15%` party coins), `SocialService:PromptGameInvite`, and configurable `session.autoQueueSoloAfterSec`.
  - Expanded Lune unit tests to **15/15 PASS** (added Test 14 `QueueManager` & Test 15 Paid-Robux Cap Bypass / AFK Podium Block / Ironclad Tolerance).

### Fixed (Final 11 White-Box Audit Remediation)
- Bypassed 60s gameplay `maxGainPerMinuteSanityCap` for `dev_product_purchase` in `SanityValidator.luau` (still enforcing finite positive integer + `maxSoftCap`) and implemented real `dp_stadium_hype` (`+20%` server-wide Apex Coins for 15 min + broadcast).
- Blocked AFK/Ranked/solo podium bonus farming via `VerdictEngine.IsPodiumBonusEligible` and persisted `_sessionWorldRecordByEvent` in `MatchService.luau` across event switches.
- Established strict `DisplayOrder` hierarchy (`1/10/15/20/25/30`), mutual Shop/Daily drawer exclusion, and hid `LobbyModeBar`/`LobbyEventBar` during `JUDGING` VerdictCard.
- Upgraded `tools/blender_normalize_roblox.py` for Phase 4A (`dimensionsWithin1Pct`, `originCheck`, `forwardAxisExpected`, 4-angle turntable PNGs, hard FAIL checks) and `.github/workflows/deploy-opencloud.yml` (`wally install` + full gates).
- Removed legacy unverified `SELECT_ARCHETYPE`/`SELECT_MODE` from `ActionCommit`, preserved archetype accent color in `VfxManager`, pooled `HapticEffect` + added Ev01/Ev02 streak pitch escalation in `AudioHapticsManager`, wired Ironclad `+10%` glider timing tolerance in Casual, added `Janitor` to `GhostReplayService`, and updated `DataService` & `PLAYTEST_SCENARIO.md` docs.

## [v0.4.5-phase3d-polish] — 2026-12-23 (`7e860fb`)
### Added & Fixed
- **Phase 3D White-Box Audit Remediation & Polish (`TASK-039` / `TASK-038B`)**:
  - Fixed all 14 white-box audit bugs (multi-event client sync, all 7 Casual Passives via `ArchetypePassives.luau`, CoreGui & UI collision fixes, Ranked vs Casual ghost separation, string-key RemoteEvent serialization, queued mode/event safety, Ev01/Ev02 snapshot isolation, Ev01 Overdrive `>= 0.70`, `ACTION_CENTER` anti-macro exemption, WR medals verdict display, 60s currency history pruning).
  - Added Visual Rhythm/Cadence Guide (`HudController` Gold Border pad echo + Live Cadence Sweet-Spot Meter), Hyperloop Speed-Feel Arena (`TurboSprintServer` arches, lane stripes, distance pylons, hollow Finish Arch, 3-car Maglev Express), and `AudioHapticsManager.luau`.
  - Upgraded `tools/export_review_bundle.py` with `--group` role splits and `--max-part-kb` splitting.

## [v0.4.0-phase3c-multievent-mvp] — 2026-12-23
### Added
- **Phase 3C Multi-Event MVP Expansion & Audit Fixes (`TASK-037`)**:
  - Remediated all 3 Phase 3B audit findings: `BRAKE_COAST` timeout DNF lock across all event modules, qualified-only Personal Best `+75` bonus & PB ghost guard, and full-duration `500-byte` (`250 samples @ 10 Hz`) `GhostCodec.luau` with backward-compatible `300-byte` decoding.
  - Implemented `AeroGliderKinematics.luau` (`ev01_aero_glider`: high-drag RENDA `3.7491`, parabolic curve `0x009420`, oscillating `15°..65°` liftoff gate) & `TowerBreakerKinematics.luau` (`ev02_tower_breaker`: zero-drag uncapped mash, 24 slabs, `ACTION_CENTER` Power Smash).
  - Built `EventRegistry.luau`, `AeroGliderServer.luau`, and `TowerBreakerServer.luau` implementing `IEventModule`, wired 3-event Knockout Cup rotation (`R1 Sprint -> R2 Glider -> Final Breaker`), Lobby event selector pills, `ACTION_CENTER` (`Space`/Mobile Pad) timing controls, and event-adaptive camera/HUD/verdict formatting.
  - Expanded Lune tests to **12/12 PASS** and verified live 6-round multi-mode Studio Playtest (`CASUAL_HEAT`, `KNOCKOUT_TOURNAMENT` 3-event cup, and `RANKED_TIMETRIAL` Ghost spawning).

## [v0.3.5-phase3b-retention] — 2026-12-23 (`5e15a33`)
### Added
- **Phase 3B Modes, Ghost Replay & Daily Retention (`TASK-036`)**:
  - Added pure 300-byte `GhostCodec.luau` (`10 Hz` x `150` `u16` samples + 600-char DataStore-safe hex + mid-frame linear interpolator) and `GhostReplayService.luau` + client `GhostRenderer.luau` (PB & Server #1 holographic Ghosts in `RANKED_TIMETRIAL`).
  - Added 3-round Survival Knockout Tournament (`TournamentBracket.luau`, `TournamentService.luau`: `8 -> 4 -> 2 -> 1v1 Final`) with eliminated-player Spectator Camera (`CameraDirector.luau`) and zero-risk free-coin Finalist Cheer Prediction (`+40 Apex Coins`, `0` loss).
  - Added UTC 7-day Login Streak (`100..1000` Apex Coins), Daily 3-Quest tracker (`DailyRetention.luau`, `RetentionService.luau`), Personal Best `+75 Apex Coins` bonus, parameterized `aiBotController.modeBotMix` (`ftueFirstTwoHeats` -> `casualHeat` auto-progression), and Server-Wide World Record / Champion Broadcast Banner (`ModeAndRetentionUI.luau`).
  - Upgraded `ProfileMigration.luau` to `SchemaVersion = 2` (`0 -> 1 -> 2` idempotent) and expanded Lune unit/fuzz tests to **10/10 PASS**.

## [v0.3.0-phase3a-mvp] — 2026-12-23 (`ee21b56`)
### Added
- **Phase 3A Persistence, Economy, PolicyGuard & FTUE Analytics (`TASK-035`)**:
  - Installed `ProfileStore = "lm-loleris/profilestore@1.0.3"` and built `DataService.luau` (`SchemaVersion = 1`, automatic `ProfileStore.Mock` fallback in local Studio, `BindToClose` graceful release).
  - Built `EconomyService.luau`, `MonetizationService.luau` (GamePass cache + idempotent `ProcessReceipt`), `PolicyGuardService.luau` (`PolicyService` conservative fallback + `TextService`), `FunnelTelemetryService.luau` (5-step `AnalyticsService` onboarding funnel), and Lobby-only `ShopAndLoadoutUI.luau` (7 archetypes + 5 Mach Auras + 3 Finish Explosions driving live `VfxManager`).

## [v0.2.0-greybox-vs1] — 2026-12-23 (`ea418b9`)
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
