# Universal Roblox Game Factory — Master Agent Operating Contract (`AGENTS.md`)

**Authoritative References (Read First Every Session)**:
0. Read `docs/20_live_ops_state/00_PROJECT_COMPASS_KO.md` and CURRENT in `docs/20_live_ops_state/01_HANDOFF_STATE.md`. Batch material decisions, blockers and verification into one short milestone or requested handoff update. Skip paperwork for routine checks.
1. `.agent/rules/00_FACTORY_MASTER_RULES.md` (mirrored 1:1 at `docs/00_universal/06_SYSTEM_AND_UI_INTEGRITY_RULES.md`)
2. `docs/00_universal/01_AGENT_GOVERNANCE_AND_GATES.md`
3. `PROJECT_MANIFEST.json` & `configs/stage-mcp-profiles.json`
4. `docs/20_live_ops_state/01_HANDOFF_STATE.md` & `docs/10_project_blueprints/09_UI_UX_STATE_MATRIX.md`
5. Domain Skills in `.agent/skills/` (`roblox-ui-ux-design-system`, `roblox-stylized-asset-factory`, `roblox-r15-modular-character`, `roblox-2d-concept-and-prompt-factory`, `roblox-motion-and-studio-integration`)

---

## 6 Non-Negotiable Factory Laws (Immutable Across All Titles)

1. **Law 1 — Default-Hidden & Single Declarative UI State (`UIStateResolver`)**:
   - Every UI widget/panel/pad MUST initialize with `Visible = false` at creation time (`t = 0` safe).
   - Runtime visibility MUST be resolved exclusively by a pure, Lune-testable `src/shared/MathCore/UIStateResolver.luau` function mapping `(phase, isInHeat, isEliminatedInKnockout, isTournamentActive, isQueued, activeDrawer, eventId, gliderPhase)` -> explicit boolean `UIVisibilityMap`. Scattered imperative `.Visible = true/false` toggles across controllers are FORBIDDEN.
2. **Law 2 — Single-Owner Layout Containers & Explicit `LayoutOrder`**:
   - Multiple `ScreenGui`s MUST NEVER manually stack hardcoded pixel Y-offsets at the same screen corner. Co-located corner controls MUST live inside ONE single-owner `UIListLayout` container.
   - Every `UIListLayout` and `UIGridLayout` MUST explicitly set `SortOrder = Enum.SortOrder.LayoutOrder` and assign explicit integer `LayoutOrder` to every child (zero alphabetical ordering drift).
3. **Law 3 — Join-Time Full State Hydration & Deterministic Packet Ordering**:
   - Every stateful server service (`MatchService`, `LobbyQueueService`, `TournamentService`, `DataService`, `PolicyGuardService`) MUST send an authoritative initial state snapshot on `Players.PlayerAdded` (never wait for the next match phase transition).
   - Phase state transitions (`StateSync`) MUST fire BEFORE phase-dependent payload events (`VerdictSync`) so declarative client UI never flickers.
4. **Law 4 — 4-Layer Architecture & Client Physics Ownership**:
   - Layer 1: Pure deterministic math & state policies in `src/shared/MathCore/` (`0` Roblox Instance deps, `100%` Lune unit-tested).
   - Layer 2: Server authority, validation, persistence & anti-macro in `src/server/`.
   - Layer 3: Client prediction, 60fps interpolation, animation & declarative UI in `src/client/`.
   - Layer 4: Hot-swappable 3D visuals via `ServerStorage.AssetTemplates` + `AssetTemplateResolver` + `EntityVisualAdapter`.
   - Any Lobby character physics impulse (jump/leap/dash pads) MUST execute locally on the network-owning client via data-driven Part attributes while keeping reward/cooldown validation strictly server-authoritative.
5. **Law 5 — Motion, Camera & 3D Signage Clearance**:
   - Pure `RunnerAnimPolicy` drives animation states; `CameraDirector` toggles `CameraType` on state transitions only (never hijacking non-participants).
   - World-space `BillboardGui` / `SurfaceGui` signage headers MUST maintain `>= 2.0 studs` physical air clearance from surrounding canopies, beams, and roofs (zero architectural clipping).
6. **Law 6 — Mandatory `[G-UI-AUDIT]` & One-Click Verification (`lune run tools/verify_all`)**:
   - Run `lune run tools/verify_all` (`compile_profile` -> `stylua` -> `selene` -> `rojo sourcemap` -> `luau-lsp` -> `source_map_gen` -> `lune tests` -> `rojo build` -> `bake_studio_preview`) before every Studio playtest and commit (`0` errors, `0` warnings).
   - Every UI/UX or Lobby/Race change MUST pass live Studio MCP `[G-UI-AUDIT]` proving: (a) `0` unauthorized widgets visible at `t = 0` Lobby join and during active races, (b) `0` pairwise 2D AABB overlaps (`>= 2px` intersection = HARD FAIL) among all visible interactive panels/buttons/pills, (c) explicit left-to-right / top-to-bottom `LayoutOrder` integrity, and (d) `0` overlap with Roblox CoreGui (`Chat` / `PlayerList`).

---

## God-File Guard & Module Hygiene
- Keep new UI visual components, 3D `ViewportFrame` previews, event VFX, and world builders in focused, reusable **150–350 line** modules rather than bloating existing `> 900`-line orchestrators/controllers.
- Template files (`*.template.*`) are excluded from runtime `.rbxl` artifacts via `default.project.json` `globIgnorePaths`.
- All code MUST use `--!strict`, Wally `Janitor` lifecycle cleanup, parameterized `ActiveProfile` constants, and zero legacy `wait()` / `spawn()` / `delay()`.

## Reusable QA and context budget

- Read CURRENT, the compass and the relevant diff first. Reuse previously read material in the same session. Keep full logs, screenshots and generated scripts local. Return concise counts and the first distinct failures. Expand only affected code, traces and screens. Record decisions and measured limitations together at milestones.
- Run `python tools/qa.py quick` for Lune regressions and `python tools/qa.py simulate` for synthetic queue and scoring runs. Synthetic outcomes describe test inputs only. Use `python tools/qa.py verify` for the complete `lune run tools/verify_all` gate before every playtest and commit. A failed command blocks that gate.
- For Studio use `python tools/qa.py multiplayer --players 4` (2, 3 or 4). This runs the full gate and writes a unique local folder under `local_backups/qa`. In the matching local Edit place, confirm source sync, execute that folder's `install.luau` through Studio MCP or Command Bar, then start Server & Clients with the selected count. Pass the file directly to the tool where possible. Keep fixtures outside Rojo mappings and never save or publish an instrumented place.
- Run `python tools/qa.py report --wait 420` once while the clients play. Use `--logs PATH` for the Studio log directory when needed. Let the local reader wait in the background. Check exit code, counts and errors in `report.json`. Investigate failures using the corresponding events and bounded input traces in `events.jsonl`. Require complete evidence from each expected client. Stop the test and execute the matching `cleanup.luau` in Edit even on failure. Verify both fixtures are gone and restore the prior Studio settings.
- Use `python tools/qa.py replay --run RUN_ID` to recheck archived events without relaunching Studio. Replay validates recorded evidence only. Runtime changes still need a fresh playtest.
- For the four-player return test, add one Studio client after the departure during round one. Compare the logged prior and returning IDs. A new ID covers late join only. Require a positive sameAccount count for an actual same-account return. Core script errors remain blocking in the report.
- For touch QA, run verify, select a phone in Studio and start Play Solo. Execute `tools/qa/mobile.luau` once on the Client after lobby initialization. After the race read `game.Players.LocalPlayer.PlayerGui.MobileSprintQA:GetAttributes()`. Require initial, queue, countdown, active, midrace, judging, lobby and complete performance samples. Each screen sample gives viewport, control count, issue text and phase label. Check representative screenshots and restore simulator settings.
- Preserve G-UI-AUDIT and manual visual review. Inspect representative changed states, CoreGui and target device layouts. Capture additional frames for anomalies. Automated button bounds and flags cover only sampled states. Record untested devices, human feedback and performance separately.
- For another title reuse `tools/qa/probe.luau`, `server.luau`, the local build wrapper and the tagged log collector. Adapt the scenario, game-specific assertions, dependencies, UI names, simulator and validator to its public entry points. Keep the run ID, readiness barrier, per-client evidence, timeout failure and cleanup. No assistant-specific session state is required.
