# Universal Roblox Game Factory — Permanent System & UI Integrity Master Rules
**Document Tier**: Tier 1 (Immutable Factory Law — Auto-Enforced by `Test_38` & `[G-UI-AUDIT]`)
**Mirror Contract**: `.agent/rules/00_FACTORY_MASTER_RULES.md` <-> `docs/00_universal/06_SYSTEM_AND_UI_INTEGRITY_RULES.md`

---

## Purpose
Eliminates `t = 0` race HUD leaks in Lobby, cross-`ScreenGui` corner collisions, alphabetical `UIListLayout` button scrambling, late-joiner state desyncs, `JUDGING` packet-order flicker, client/server `HumanoidRootPart` network-ownership physics drops, and 3D world signage canopy clipping across every Universal Roblox Game Factory title.

---

## The 6 Non-Negotiable Factory Laws

### Law 1: Default-Hidden Widgets & Single Declarative `UIStateResolver`
1. **Default-Hidden Initialization**: Every `ScreenGui` panel, HUD bar, thumb pad, gauge, dock, and modal drawer MUST be constructed with `Visible = false` (or `ScreenGui.Enabled = false` for dedicated modals) so zero unauthorized UI can ever flash at `t = 0` before remote hydration.
2. **Pure Declarative Visibility (`UIStateResolver`)**: Runtime widget visibility MUST be computed exclusively by a pure, zero-Instance, 100% Lune-tested module (`src/shared/MathCore/UIStateResolver.luau`) mapping:
   `(phase, isInHeat, isEliminatedInKnockout, isTournamentActive, hasActiveLanes, modeId, isQueued, activeDrawer, eventId, gliderPhase)` -> `UIVisibilityMap`.
3. **Zero Scattered Imperative Toggles**: Controllers expose `ApplyVisibility(vis: UIVisibilityMap)` as their sole visibility entry point. Scattered imperative `.Visible = true/false` mutations across ad-hoc remote callbacks are FORBIDDEN.

### Law 2: Single-Owner Layout Containers & Explicit `LayoutOrder`
1. **Single-Owner Corner Stacks**: Multiple `ScreenGui`s MUST NEVER manually stack hardcoded pixel Y-offsets at the same screen corner. Co-located corner controls (e.g., Bottom-Left Utility pills, Wallet pill, Shop toggle, Daily Quests toggle) MUST reside inside ONE single-owner `UIListLayout` container.
2. **Mandatory `SortOrder = LayoutOrder`**: Every `UIListLayout` and `UIGridLayout` in the codebase MUST explicitly set `SortOrder = Enum.SortOrder.LayoutOrder`, and every child element MUST assign an explicit integer `LayoutOrder` (`1, 2, 3, ...`) so button order is 100% deterministic and immune to alphabetical `Name` sorting.
3. **Gamepad Focus Preservation**: Whenever a visible drawer rebuilds dynamic cards while `UserInputService.GamepadEnabled == true`, it MUST restore `GuiService.SelectedObject` to a live actionable button if the previous selection was destroyed.

### Law 3: Join-Time Full State Hydration & Deterministic Packet Ordering
1. **`Players.PlayerAdded` Full Hydration**: Every stateful server service (`MatchService`, `LobbyQueueService`, `TournamentService`, `DataService`, `PolicyGuardService`) MUST immediately send its authoritative initial snapshot (`StateSync`, `QueueSync`, `TournamentSync`, `ProfileSync`, `PolicySync`) on `Players.PlayerAdded` (plus existing players on `Start()`), never leaving a client waiting for the next phase transition.
2. **Phase-First Packet Ordering**: Phase transition broadcasts (`StateSync`) MUST fire BEFORE phase-dependent payload broadcasts (`VerdictSync`) so declarative client UI enters the target phase cleanly with zero 1-frame flicker.

### Law 4: 4-Layer Architecture & Client Physics Network Ownership
1. **4-Layer Separation**:
   - **Layer 1 (`src/shared/MathCore/`)**: Pure deterministic kinematics, economy ledgers, bracket math, input chord policy, 2D responsive scaling, ghost lane allocation, and `UIStateResolver` (`0` Roblox runtime dependencies; `100%` headless Lune unit coverage).
   - **Layer 2 (`src/server/`)**: Authoritative match FSM, `SanityValidator`, `AntiMacroDetector`, `ProfileStore` session-locked persistence, and atomic `MemoryStoreService:UpdateAsync` cross-server records.
   - **Layer 3 (`src/client/`)**: Zero-latency `ClientPredictor`, 60fps `RivalInterpolator`, `RunnerAnimator`, `CameraDirector`, and declarative UI controllers driven by `UITheme` & `UIStateResolver`.
   - **Layer 4 (`ServerStorage.AssetTemplates` + `AssetTemplateResolver` + `EntityVisualAdapter`)**: Hot-swappable 3D models with cached `_CachedGroundOffsetY` / `BottomPivot` attributes (`0` per-frame `GetBoundingBox()` calls).
2. **Client Network-Owner Physics Rule**: Because Roblox assigns `Player.Character` physics network ownership to the client, server-only writes to `HumanoidRootPart.AssemblyLinearVelocity` are dropped by client replication. All Lobby character physics gimmicks (jump pads, dash boosters) MUST apply local velocity/state transitions on the network-owning client via data-driven Part attributes while keeping coin rewards and cooldowns strictly server-authoritative.

### Law 5: Motion, Camera & 3D World Signage Clearance
1. **Motion & Camera**: `RunnerAnimPolicy` governs event-aware Idle/Run transitions; `CameraDirector` toggles `CameraType` strictly on active participation/spectator transitions (never hijacking Lobby browsers).
2. **3D Signage Air Clearance**: All 3D `BillboardGui` and `SurfaceGui` signage headers MUST maintain **`>= 2.0 studs`** physical air clearance from overhead canopies, beams, and roofs (`canopyBottomY - billboardTopY >= 2.0`), and directional portals/pods MUST follow natural Left-to-Right player-facing spatial order from spawn.

### Law 6: Mandatory `[G-UI-AUDIT]` & One-Click Verification Gate
1. **One-Click CLI Verification**: `lune run tools/verify_all` MUST pass with exit code `0` (`compile_profile`, `stylua --check`, `selene`, `rojo sourcemap`, `luau-lsp analyze`, `source_map_gen`, `tests/lune/runner`, `rojo build`, `bake_studio_preview`).
2. **Live Studio `[G-UI-AUDIT]`**: Every UI/UX or Lobby/Race task MUST execute an automated Studio MCP Playtest inspection proving:
   - `raceWidgetsVisibleInLobby == 0` at `t = 0` Lobby spawn and upon post-heat return to Lobby.
   - `visibleInteractiveOverlaps == 0` (`>= 2px` pairwise 2D AABB intersection across all visible interactive panels, pills, and buttons in `PlayerGui` is a **HARD FAIL**) across Lobby Idle, Pod Boarded, Active Race, and Verdict states.
   - Deterministic left-to-right / top-to-bottom `LayoutOrder` verification on toolbars, event selectors, and docks.
   - `0` overlap with active Roblox CoreGui (`Chat` top-left, `PlayerList` top-right) and `>= 2.0 studs` 3D pod signage clearance.

---

## God-File Guard & Build Hygiene
- **God-File Guard**: Author new UI widget factories, `ViewportFrame` 3D previews, procedural event debris, and world decorations as focused **150–350 line** composable modules rather than expanding `> 900`-line files.
- **Template Exclusion**: `default.project.json` MUST define `"globIgnorePaths": ["**/*.template.luau", "**/*.template.*"]` so factory bootstrap templates never leak into runtime `.rbxl` builds.
