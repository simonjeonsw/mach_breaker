# UI/UX State Visibility Matrix & Governance Contract — Hyper Stride: Apex Games
**Document Tier**: Tier 2 (Project Blueprint — Synchronized 1:1 with `v0.6.1-phase3-hardened-dp`)  
**Project Slug**: `hyper-stride` | **Profile ID**: `hyper_stride_v1`  
**Skill Standard**: `.agent/skills/roblox-ui-ux-design-system/SKILL.md`  
**Authoritative Code Mirrors**: `src/client/Bootstrap.client.luau`, `src/client/UI/*.luau`, `src/client/Feedback/VfxManager.luau`, `src/shared/MathCore/ResponsiveScaleMath.luau`

---

## 1. Deterministic `DisplayOrder` Z-Layering Stack

All interactive `ScreenGui` instances use `ResetOnSpawn = false`, `ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets`, and wrap their root container inside `ResponsiveUIScaler.Attach(gui)` (`ResponsiveCanvas` with `s * invS == 1.0`).

| `DisplayOrder` | Exact `ScreenGui.Name` | Owning Module | Scope & Role |
|---:|---|---|---|
| **`1`** | `HyperStrideSpeedLines` | `VfxManager.luau` | Non-interactive full-bleed (`IgnoreGuiInset = true`) peripheral overdrive speed lines |
| **`10`** | `HyperStrideHUD` | `HudController.luau` | Phase banner, race timer, progress/rival/angle gauge, L/R/Center touch pads, VFX Quality & Audio Mute pills |
| **`15`** | `HyperStrideRetentionUI` | `ModeAndRetentionUI.luau` | Lobby Mode & Event selector bars, Daily Quests & 7-day Streak drawer, Server Broadcast Banner, Knockout Spectator Cheer panel |
| **`20`** | `HyperStrideQueuePartyUI` | `QueueAndPartyUI.luau` | Queue status pill, `QUICK JOIN` / `START NOW` / `LEAVE QUEUE`, Party Room Code input, Create / Join / Leave party row |
| **`25`** | `HyperStrideVerdictUI` | `PodiumAndVerdictUI.luau` | End-of-heat Verdict / Near-Miss modal, podium ranks 1–8, coins/medals breakdown, `RETRY HEAT` CTA (`"QUEUED FOR RETRY ✓"` repeat-click lock) |
| **`30`** | `HyperStrideShopUI` | `ShopAndLoadoutUI.luau` | Full Archetype / Aura / Finish VFX / GamePass / DevProduct Shop & Loadout drawer (triggered via Lobby button or `ProximityPrompt`) |
| **`35`** | `HyperStrideDevInspectorUI` | `StudioDevInspectorUI.luau` | Studio-only (`RunService:IsStudio()`) compact top-right Dev Inspector (Teleport `LOBBY` / `DP_SHOWCASE` / `ARENA`, Auto-Queue Pause toggle, live Phase/Queue badge) |

---

## 2. Exhaustive 13-State UI Visibility & Interaction Matrix

Legend: **ON** = Visible & interactive | **OFF** = Hidden / suppressed | **OPT** = Toggleable drawer allowed | **AUTO** = Triggered dynamically by telemetry/events.

| State / Context | CoreGui (`PlayerList` + `Chat`) | Default Mobile `TouchGui` | `SpeedLines` (`1`) | `HUD` Banner & Pills (`10`) | `HUD` Telemetry & Pads (`10`) | `RetentionUI` Lobby Bars & Daily (`15`) | `RetentionUI` Spectator Cheer (`15`) | `QueuePartyUI` (`20`) | `VerdictUI` (`25`) | `ShopUI` (`30`) | `DevInspectorUI` (`35`) |
|---|---|---|---|---|---|---|---|---|---|---|---|
| **`LOBBY_IDLE`** | ON | ON (Free Walk) | OFF | ON (`HELIOS LOBBY — STEP INTO A GATE!`) | OFF | ON (Bars ON, Daily OPT) | OFF | ON (Quick Join + Party) | OFF | OPT | Studio Only |
| **`LOBBY_QUEUED`** | ON | ON (Free Walk) | OFF | ON (Lobby Banner) | OFF | ON (Bars ON, Daily OPT) | OFF | ON (Queued Pill + `START NOW` if eligible + `LEAVE`) | OFF | OPT | Studio Only |
| **`LOBBY_NON_PARTICIPANT`** *(Heat running, local NOT in roster & NOT eliminated spectator)* | **ON** *(Protected)* | **ON** *(Protected)* | OFF | ON (`HEAT IN PROGRESS — BROWSE OR QUEUE!`) | OFF | **ON** *(No Hijack)* | OFF | **ON** *(Can Queue Next)* | OFF | **OPT** *(No Hijack)* | Studio Only |
| **`COUNTDOWN`** *(Participant)* | **OFF** | **OFF** *(Suppressed)* | OFF | ON (`READY... SET...`) | ON (L/R Pads Armed, Input Locked) | OFF | OFF | OFF | OFF | OFF *(Forced Closed)* | Studio Only |
| **`GO_LAUNCH`** *(Participant)* | **OFF** | **OFF** | AUTO | ON (`GO!! MASH L <-> R!`) | ON (Full Active Input) | OFF | OFF | OFF | OFF | OFF | Studio Only |
| **`ACTIVE_EV00`** *(Turbo Sprint)* | **OFF** | **OFF** | AUTO (Overdrive) | ON (`GO!! MASH L <-> R!`) | ON (L/R Cadence Echo + 100m + Maglev Rival + Combo) | OFF | OFF | OFF | OFF | OFF | Studio Only |
| **`ACTIVE_EV01_RUNWAY`** *(Aero Glider Run-Up)* | **OFF** | **OFF** | AUTO | ON (Event 01 Runway) | ON (L/R Sprint Mash + Launch Angle Meter) | OFF | OFF | OFF | OFF | OFF | Studio Only |
| **`ACTIVE_EV01_GLIDING`** *(Aero Glider Flight)* | **OFF** | **OFF** | AUTO | ON (Event 01 Glide) | ON (`CenterTimingPad` hidden after liftoff; `ComboLabel` displays live gliding distance in meters vs. WR) | OFF | OFF | OFF | OFF | OFF | Studio Only |
| **`ACTIVE_EV02`** *(Tower Breaker)* | **OFF** | **OFF** | AUTO (Power Smash) | ON (Event 02 Power Charge) | ON (L/R Power Charge + Center Smash Trigger) | OFF | OFF | OFF | OFF | OFF | Studio Only |
| **`BRAKE_COAST`** *(Participant)* | **OFF** | **OFF** | OFF | ON (`FINISH!`) | ON (Final Telemetry Hold, Input Locked) | OFF | OFF | OFF | OFF | OFF | Studio Only |
| **`JUDGING`** *(Participant)* | **ON** | ON | OFF | ON (`VERDICT`) | OFF | **Bars OFF** (`SetBarsHiddenForVerdict(true)`), Daily OPT | OFF | **OFF** *(No Overlap)* | **ON** (`RETRY HEAT` CTA) | OPT | Studio Only |
| **`KNOCKOUT_SPECTATOR`** *(Eliminated, Round Active)* | **OFF** | ON (Cam Locked) | OFF | ON (`SPECTATING KNOCKOUT...` / `SPECTATOR CAM`) | OFF (No Input) | OFF | **ON** (Cam Prev/Next + Cheer Pick) | OFF | OFF | OFF | Studio Only |
| **`RESET`** | **ON** | ON | OFF | ON (`RETURNING TO HELIOS LOBBY...`) | OFF | ON (Bars Restored) | OFF | ON | OFF | OPT | Studio Only |

> **Broadcast Banner (`HyperStrideRetentionUI` @ `DisplayOrder = 15`)**: Non-blocking top ticker (`NEW_WORLD_RECORD`, `TOURNAMENT_CHAMPION`, `SERVER_HYPE`) animates independently across all phases without intercepting pointer input.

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

Driven by `src/shared/MathCore/ResponsiveScaleMath.luau` (`DEFAULT_REFERENCE_HEIGHT = 720`, `DEFAULT_MIN_SCALE = 0.55`, `DEFAULT_MAX_SCALE = 1.0`):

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
  - **Open `HyperStrideRetentionUI` Daily Drawer (`15`)**: `GuiService.SelectedObject = firstClaimBtn or dailyCloseBtn`; on close, clear to `nil` if descendant.
  - **Show `HyperStrideVerdictUI` (`25`)**: `GuiService.SelectedObject = self._retryBtn`; on hide, clear to `nil` if descendant.

---

## 6. Stage 4 Visual Polish Checklist (`stage_4_motion_and_integration`)
- [ ] Replace greybox solid `UICorner` panel backgrounds with 9-Slice chamfered Neo-Arcade frames (`ScaleType = Slice`, palette `#101622` / `#EBF0F8` / `#00D4FF` / `#FFD000`).
- [ ] Sync flat vector icon atlas (`assets_raw/ui/`) via `asphalt sync` and bind currency, event, trophy, VFX, and audio icons in `AssetRegistry`.
- [ ] Mount lightweight 3D `ViewportFrame` archetype/cosmetic previews inside `ShopAndLoadoutUI` cards using normalized `assets_raw/3d_exports/*.glb` models.
- [ ] Re-verify `1080p`, `720p`, and `640×360` viewports + `0` Lua errors + `< 850 MB` mobile client memory during Stage 4 `[G-PLAYTEST]`.
