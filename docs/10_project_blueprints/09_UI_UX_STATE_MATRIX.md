# UI/UX State Visibility Matrix & Governance Contract — Hyper Stride: Apex Games

See [competition screens and controls](11_COMPETITION_DESIGN_KO.md#화면-구성과-조작) for the five-mode design. The local pilot exposes Grand Prix next to Friendly Cup and a read-only last result in the lobby. Ranked time trials, knockout and GP never show retry. GP keeps its next-event or locked-result label in that slot.

**Document Tier** — Tier 2. Selected state updates for e22e995 and the proposed review patch. Studio validation pending.
**Project Slug**: `hyper-stride` | **Profile ID**: `hyper_stride_v1`  
**Skill Standard**: `.agent/skills/roblox-ui-ux-design-system/SKILL.md`  
**Authoritative Code Mirrors**: `src/client/Bootstrap.client.luau`, `src/client/UI/*.luau`, `src/client/Feedback/VfxManager.luau`, `src/shared/MathCore/ResponsiveScaleMath.luau`

---

## 1. Deterministic `DisplayOrder` Z-Layering Stack

All interactive `ScreenGui` instances use `ResetOnSpawn = false`, `ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets`, and wrap their root container inside `ResponsiveUIScaler.Attach(gui)` (`ResponsiveCanvas` with `s * invS == 1.0`).

| `DisplayOrder` | Exact `ScreenGui.Name` | Owning Module | Scope & Role |
|---:|---|---|---|
| **`1`** | `HyperStrideSpeedLines` | `VfxManager.luau` | Non-interactive full-bleed (`IgnoreGuiInset = true`) peripheral overdrive speed lines |
| **`10`** | `HyperStrideHUD` | `HudController.luau` | Race `TopBar` (hidden in Lobby; shown ONLY during active races & spectating), L/R/Center touch pads, Cadence/Kinetic gauges, and compact **Bottom-Left Utility Strip** (`SFX: ON/OFF`, `VFX: High`) |
| **`20`** | `HyperStrideQueuePartyUI` | `QueueAndPartyUI.luau` | Party, quick join, FriendlyCup and PodBoardingDock |
| **`25`** | `HyperStrideVerdictUI` | `PodiumAndVerdictUI.luau` | Results and server-confirmed retry votes. Only the final friendly event offers a rematch. |
| **`28`** | `HyperStrideRetentionUI` | `ModeAndRetentionUI.luau` | Wallet, daily drawer, event selector or cup label, broadcast banner and spectator cheer panel |
| **`30`** | `HyperStrideShopUI` | `ShopAndLoadoutUI.luau` | Full Archetype (`RACE AS: MY ROBLOX AVATAR` / `EXOSUIT SKIN` + `MINI: ON/OFF`) / Aura / Finish VFX / GamePass / DevProduct Shop & Loadout drawer (`ModalBackdrop` + `[X]` + `ESC`/`ButtonB` close, lazy `_dirty` render) |
| **`32`** | `HyperStrideToastUI` | `ToastNotificationUI.luau` | Non-blocking animated top-center toast stack (`INFO` / `SUCCESS` / `WARN` / `COINS`, `Y=48px` in Lobby, `Y=82px` below `TopBar` when racing, max 3 stacked) |
| **`35`** | `HyperStrideDevInspectorUI` | `StudioDevInspectorUI.luau` | Studio-only (`RunService:IsStudio()`) compact single-row **Top-Center** (`AnchorPoint(0.5, 0)`, `height=34px`) Dev Inspector in Lobby that auto-collapses & docks **Top-Right** (`UDim2.new(1, -14, 0, 6)`) when Race `TopBar` is active |

---

## 2. UI visibility and interaction

The default FRIENDLY_SERIES uses five enabled events in order EV00, EV08, EV01, EV07 and EV02. Use the server route for classic and randomFive. Between events, show CupStatus during judging and hide the lobby controls during RESET. The final event offers REMATCH to participants. Confirm READY only from the server vote map. Knockout uses its own bracket and read-only spectator results.

Legend: **ON** = Visible & interactive | **OFF** = Hidden / suppressed | **OPT** = Toggleable drawer allowed | **AUTO** = Triggered dynamically by telemetry/events.

| State / Context | CoreGui (`PlayerList` + `Chat`) | Default Mobile `TouchGui` | `SpeedLines` (`1`) | `HUD` Race `TopBar` (`10`) | `HUD` Utility Strip (`10`) & Pads | `RetentionUI` Wallet, EventBar & Daily (`28`) | `RetentionUI` Spectator Cheer (`28`) | `QueuePartyUI` Action Dock & Boarding Dock (`20`) | `VerdictUI` (`25`) | `ShopUI` (`30`) | `DevInspectorUI` (`35`) |
|---|---|---|---|---|---|---|---|---|---|---|---|
| **`LOBBY_IDLE`** | ON | ON (Free Walk) | OFF | **OFF** *(85% Clear Lobby)* | Utility Strip ON (Bottom-Left); Pads OFF | Wallet ON, Daily OPT, `LobbyModeBar` OFF, `LobbyEventBar` OFF | OFF | Action Dock ON (Bottom-Right); **`PodBoardingDock` OFF** | OFF | OPT | Studio Only (Top-Center) |
| **`LOBBY_QUEUED`** *(Boarded in Pod or Quick Joined)* | ON | ON (Free Walk) | OFF | **OFF** | Utility Strip ON (Bottom-Left); Pads OFF | Wallet ON, Daily OPT, `LobbyModeBar` OFF, **`LobbyEventBar` ON (Bottom-Center)** | OFF | Action Dock ON + **`PodBoardingDock` ON (Bottom-Center: `LAUNCH NOW!` / `EXIT POD`)** | OFF | OPT | Studio Only (Top-Center) |
| **`LOBBY_NON_PARTICIPANT`** *(Heat running, local NOT in roster & NOT eliminated spectator)* | **ON** *(Protected)* | **ON** *(Protected)* | OFF | **OFF** *(Protected)* | Utility Strip ON; Pads OFF | **Wallet ON, Daily OPT, EventBar ON if Queued** *(No Hijack)* | OFF | **Action Dock ON** (+ Boarding Dock if Queued) | OFF | **OPT** *(No Hijack)* | Studio Only (Top-Center) |
| **`COUNTDOWN`** *(Participant)* | **OFF** | **OFF** *(Suppressed)* | OFF | **ON** (`READY... SET...`) | Utility Strip ON; L/R Pads Armed, Input Locked | OFF | OFF | OFF | OFF | OFF *(Forced Closed)* | Studio Only |
| **`GO_LAUNCH`** *(Participant)* | **OFF** | **OFF** | AUTO | **ON** (`GO!! MASH L <-> R!`) | Utility Strip ON; Full Active Input | OFF | OFF | OFF | OFF | OFF | Studio Only |
| **`ACTIVE_EV00`** *(Turbo Sprint)* | **OFF** | **OFF** | AUTO (Overdrive) | **ON** (`GO!! MASH L <-> R!` + 100m + Maglev) | Utility Strip ON; L/R Cadence Echo + Combo | OFF | OFF | OFF | OFF | OFF | Studio Only |
| **`ACTIVE_EV01_RUNWAY`** *(Aero Glider Run-Up)* | **OFF** | **OFF** | AUTO | **ON** (Event 01 Runway) | Utility Strip ON; L/R Sprint Mash + Launch Angle Meter | OFF | OFF | OFF | OFF | OFF | Studio Only |
| **`ACTIVE_EV01_GLIDING`** *(Aero Glider Flight)* | **OFF** | **OFF** | AUTO | **ON** (Event 01 Glide) | Utility Strip ON; `CenterTimingPad` hidden after liftoff; `ComboLabel` displays live gliding distance in meters vs. WR | OFF | OFF | OFF | OFF | OFF | Studio Only |
| **`ACTIVE_EV02`** *(Tower Breaker)* | **OFF** | **OFF** | AUTO (Power Smash) | **ON** (Event 02 Power Charge) | Utility Strip ON; L/R Power Charge + Center Smash Trigger | OFF | OFF | OFF | OFF | OFF | Studio Only |
| **`ACTIVE_EV08`** Hyper Hurdles | OFF | OFF | OFF | TimingHud, gate and penalty | Center jump only | OFF | OFF | OFF | OFF | OFF | Studio Only |
| **`ACTIVE_EV07`** Reflex Range | OFF | OFF | OFF | TimingHud, target and score | Left and right, no press on HOLD | OFF | OFF | OFF | OFF | OFF | Studio Only |
| **`BRAKE_COAST`** Participant | OFF | OFF | OFF | Finish or incomplete status | Input locked | OFF | OFF | OFF | OFF | OFF | Studio Only |
| **`JUDGING`** Participant | ON | ON | OFF | OFF | Pads OFF | OFF | OFF | OFF | Result, retry only for eligible modes and rounds | OFF | Studio Only |
| **`KNOCKOUT_SPECTATOR`** *(Eliminated, Round Active)* | **OFF** | ON (Cam Locked) | OFF | **ON** (`SPECTATING KNOCKOUT...` / `SPECTATOR CAM`) | Utility Strip ON; Pads OFF (No Input) | OFF | **ON** (Cam Prev/Next + Cheer Pick) | OFF | OFF | OFF | Studio Only |
| **`RESET`** | ON | ON | OFF | OFF | Pads OFF | Hidden between friendly events, otherwise lobby | OFF | Hidden between friendly events, otherwise lobby | OFF | Hidden between friendly events, otherwise lobby | Studio Only |

> **Broadcast Banner (`HyperStrideRetentionUI` @ `DisplayOrder = 28`)**: Non-blocking top ticker (`NEW_WORLD_RECORD`, `TOURNAMENT_CHAMPION`, `SERVER_HYPE`) animates independently across all phases without intercepting pointer input.

---

## 3. Mutual Exclusion, CoreGui & Anti-Hijack Invariants

1. **Mutual Drawer Exclusion (`Shop` <-> `Daily Quests`)**:
   - `ShopAndLoadoutUI` passes `onOpened -> retentionUI:CloseDrawer()`.
   - `ModeAndRetentionUI` passes `onDailyDrawerOpened -> shopUI:CloseDrawer()`.
   - Opening either drawer automatically dismisses the other so overlapping drawers are impossible at `640×360` or `1080p`.
2. **Verdict Bar Suppression**:
   - On `JUDGING` and `VerdictSync`, `retentionUI:SetBarsHiddenForVerdict(true)` hides `LobbyModeBar` / `LobbyEventBar` and `queuePartyUI:SetLobbyAllowed(false)` hides Queue controls so `HyperStrideVerdictUI` (`DisplayOrder = 25`) has 100% clean focus.
3. **Non-Participant Lobby Browser Isolation (`reconcileSpectatorAndLobbyState`)**:
   - Both `StateSync` and `TournamentSync` route through a single deterministic reconciliation function ensuring players browsing `HeliosLobbyHub` while another heat runs NEVER lose their Lobby camera, CoreGui, Shop access, or Queue controls regardless of packet arrival order.
4. **CoreGui Suppression Window**:
   - `StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList | Chat, false)` applies ONLY to active participants (and active tournament spectators) during `COUNTDOWN`, `GO_LAUNCH`, `ACTIVE`, and `BRAKE_COAST`, restoring immediately on `JUDGING`, `RESET`, and `LOBBY`.

---

## 4. Virtual-Canvas `ResponsiveUIScaler` Breakpoints (`s * invS == 1.0`)

Driven by `src/shared/MathCore/ResponsiveScaleMath.luau` (`ComputeCanvasScaleFactor2D`, `referenceWidthPx = 1280`, `referenceHeightPx = 720`, `minUiScale = 0.55`, `maxUiScale = 1.0`):

| Device Target | Viewport (`W × H`) | `UIScale.Scale` (`s`) | `ResponsiveCanvas.Size` (`invS`) | Product `s * invS` | Effective L/R Pad Size |
|---|---|---:|---:|---:|---|
| **Desktop / Console 1080p** | `1920 × 1080` | `1.000` (clamped `maxScale`) | `1.000 × 1.000` | `1.000` | `136 × 136 px` |
| **Reference HD 720p** | `1280 × 720` | `1.000` | `1.000 × 1.000` | `1.000` | `136 × 136 px` |
| **Modern 6-in Mobile** | `844 × 390` | `0.550` (`clamped minScale`) | `1.818 × 1.818` | `1.000` | `75 × 75 pt` (zero overflow) |
| **Entry Mobile Floor** | `640 × 360` | `0.550` (`minScale = 0.55`) | `1.818 × 1.818` | `1.000` | `75 × 75 pt` (zero clipping) |

---

## 5. Multi-Touch & Console Gamepad Focus Contract

- **Zero-Latency Multi-Touch (`InputAdapter` + `HudController`)**:
  - `L` / `R` sprint pads and Center Action pad bind `InputBegan` checking `Enum.UserInputType.Touch` or `Enum.UserInputType.MouseButton1` (instant press registration, full simultaneous dual-thumb support).
  - Keyboard parity: `KeyA / KeyD`, `Left / Right`, `KeyJ / KeyL`, `Space`.
  - Gamepad parity: `ButtonL1 / ButtonR1`, `ButtonX / ButtonB`, `ButtonA`.
- **Console Gamepad `GuiService.SelectedObject` Focus Map**:
  - **Open `HyperStrideShopUI` (`30`)**: `GuiService.SelectedObject = self._tabArchBtn`; on close, clear to `nil` if descendant.
  - **Open `HyperStrideRetentionUI` Daily Drawer (`28`)**: `GuiService.SelectedObject = firstClaimBtn or dailyCloseBtn`; on close, clear to `nil` if descendant.
  - **Show `HyperStrideVerdictUI` (`25`)**: `GuiService.SelectedObject = self._retryBtn`; on hide, clear to `nil` if descendant.

---

## 6. Stage 4 Visual Polish Checklist (`stage_4_motion_and_integration`)
- [ ] Replace greybox solid `UICorner` panel backgrounds with 9-Slice chamfered Neo-Arcade frames (`ScaleType = Slice`, palette `#101622` / `#EBF0F8` / `#00D4FF` / `#FFD000`).
- [ ] Sync flat vector icon atlas (`assets_raw/ui/`) via `asphalt sync` and bind currency, event, trophy, VFX, and audio icons in `AssetRegistry`.
- [ ] Mount lightweight 3D `ViewportFrame` archetype/cosmetic previews inside `ShopAndLoadoutUI` cards using normalized `assets_raw/3d_exports/*.glb` models.
- [ ] Re-verify `1080p`, `720p`, and `640×360` viewports + `0` Lua errors + `< 850 MB` mobile client memory during Stage 4 `[G-PLAYTEST]`.
