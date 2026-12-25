---
name: roblox-ui-ux-design-system
description: Universal Roblox UI/UX Design & State Governance Standard. Enforces deterministic DisplayOrder Z-layering (1-35), exhaustive FSM State-by-State Visibility Matrices, CoreGui suppression, mutual drawer exclusion, virtual-canvas ResponsiveUIScaler (s * invS == 1.0, minScale 0.55), multi-touch InputBegan bindings, Console Gamepad GuiService.SelectedObject focus, and Stage 4 9-slice/Asphalt/ViewportFrame polish.
---

# Roblox UI/UX Design & State Governance System (Universal Standard)

## Purpose & Applicability
Use this skill across any Universal Roblox Game Factory title during Blueprint Design (Phase 1B), Greybox UI Implementation (Stage 2), and Production UI Visual Polish (Stage 4). Guarantees zero Z-order collisions, zero CoreGui overlap, zero non-participant UI hijacking, crisp mobile `640×360` scaling, and full PC / Mobile / Console Gamepad parity.

## 1. Deterministic `DisplayOrder` Z-Layering Hierarchy (Immutable)
Every `ScreenGui` MUST explicitly assign its canonical `DisplayOrder` tier and `ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets` (except full-bleed non-interactive ambient overlays at tier `1`):

| `DisplayOrder` | Layer Tier | Purpose & Typical Components | Interactive? |
|---:|---|---|---|
| **`1`** | **Ambient VFX Overlay** | Full-bleed speed lines, overdrive vignette, hit-flash backdrop (`IgnoreGuiInset = true`) | No (`Active = false`) |
| **`10`** | **Core Gameplay HUD** | Race/event timer, progress bar, speed/rhythm gauge, L/R thumb pads, VFX/Audio quick pills, phase banner | Yes |
| **`15`** | **Mode & Retention Layer** | Lobby Mode/Event selector bars, Daily Quests/Streak drawer, Server Broadcast Banner, Knockout Spectator Cheer panel | Yes |
| **`20`** | **Queue & Party Overlay** | Queue status pill, `QUICK JOIN` / `START NOW` / `LEAVE QUEUE`, Party Room Code input, Create/Join/Leave controls | Yes |
| **`25`** | **Verdict & Podium Modals** | End-of-heat Verdict/Near-Miss modal, podium ranks, reward breakdown, `RETRY HEAT` CTA | Yes |
| **`30`** | **Shop, Loadout & Settings Drawers** | Full wardrobe/archetype/cosmetic/monetization shop drawer & settings modals | Yes |
| **`35`** | **Studio Dev Tools** | Studio-only (`RunService:IsStudio()`) compact Dev Inspector & teleport toolbar (never mounted in live production) | Studio Only |

## 2. Mandatory State-by-State UI Visibility Matrix Contract
Every project MUST author a Tier 2 blueprint (`docs/10_project_blueprints/09_UI_UX_STATE_MATRIX.md`) mapping **every** match FSM state PLUS **Non-Participant Lobby Browser** and **Spectator** modes against every UI layer and CoreGui flag:
- **Required States**:
  - `LOBBY` (Idle & Queued sub-states)
  - `Non-Participant Lobby Browser` (when another heat is running while local player is NOT in `laneRoster` and NOT an eliminated tournament spectator — **NEVER hijack camera, CoreGui, or hide Lobby Shop/Queue/Mode controls!**)
  - `COUNTDOWN`
  - `GO_LAUNCH`
  - `ACTIVE` (with event-specific HUD sub-states where applicable)
  - `BRAKE_COAST`
  - `JUDGING` (Verdict modal open -> MUST suppress overlapping Lobby Mode/Event bars & Queue overlay so Verdict CTA is 100% unobstructed!)
  - `Spectator` (Eliminated Knockout player watching active lanes -> race CoreGui hidden, Lobby drawers disabled, Spectator Cheer & Cam Cycle bar active)
  - `RESET` (Clean transition back to Lobby Hub restoring CoreGui & default movement/touch controls)
- **CoreGui Suppression Rule**:
  - Suppress `Enum.CoreGuiType.PlayerList` and `Enum.CoreGuiType.Chat` ONLY for active participants (or active tournament spectators) during `COUNTDOWN`, `GO_LAUNCH`, `ACTIVE`, and `BRAKE_COAST`.
  - Immediately restore both `PlayerList` and `Chat` on `JUDGING`, `RESET`, `LOBBY`, and for all non-participant Lobby browsers.
  - Suppress default mobile `TouchGui` Jump/Thumbstick ONLY during active touch-pad event phases (`COUNTDOWN` / `GO_LAUNCH` / `ACTIVE` for non-spectators) and restore cleanly in `LOBBY`.

## 3. Interaction, Scaling & Cross-Platform Ergonomics
1. **Mandatory Mutual Drawer Exclusion**:
   - Opening the **Shop / Loadout Drawer (`DisplayOrder = 30`)** MUST immediately close the **Daily Quests Drawer (`DisplayOrder = 15`)**, and opening **Daily Quests** MUST immediately close **Shop / Loadout**.
   - Entering any active race phase (`COUNTDOWN`+) MUST automatically close all open Lobby drawers (`SetLobbyAllowed(false)`).
2. **Virtual-Canvas `ResponsiveUIScaler` Contract**:
   - Wrap every interactive `ScreenGui` root inside an inverse-scaled `ResponsiveCanvas` frame driven by pure math (`ResponsiveScaleMath.ComputeCanvasScaleFactor`):
     - Reference height: `720px`
     - `minScale = 0.55` (guarantees clean, zero-overflow mobile `640×360` layout), `maxScale = 1.0`
     - Strict invariant: **`s * invS == 1.0`** (`UIScale.Scale = s`, `ResponsiveCanvas.Size = UDim2.fromScale(invS, invS)`), so `Scale`-positioned children span 100% of the viewport without double-shrinking while `Offset` pixel margins and fonts scale uniformly.
3. **Zero-Latency Multi-Touch Input Bindings**:
   - Action gameplay buttons (e.g., `L` / `R` sprint mash pads, launch/action triggers) MUST bind **`InputBegan`** filtering explicitly for `Enum.UserInputType.Touch` and `Enum.UserInputType.MouseButton1` — NEVER `MouseButton1Click` (which fires on release and blocks simultaneous two-thumb multi-touch on mobile!).
   - Touch pads MUST meet `>= 136×136` reference pt hit area with `>= 16pt` `CoreUISafeInsets` margin.
4. **Console Gamepad Focus Management (`GuiService.SelectedObject`)**:
   - When opening any modal/drawer (`Shop`, `Daily Quests`, `Verdict Card`), explicitly assign `GuiService.SelectedObject` to the primary actionable button (`TabArchetype`, first claimable Quest/Close button, or `RETRY HEAT`).
   - When hiding or closing any modal/drawer, check if `GuiService.SelectedObject` is a descendant of that GUI and reset `GuiService.SelectedObject = nil` so console focus never gets trapped on invisible UI.

## 4. Stage 4 Production UI Visual Polish Pipeline
When transitioning from Stage 2/3 functional greybox UI to Stage 4 production polish (`stage_4_motion_and_integration`):
1. **9-Slice Chamfered Frames**: Replace plain `UICorner` flat rectangles with crisp Neo-Arcade chamfered **9-Slice** `ImageLabel` / `ImageButton` panels (`ScaleType = Enum.ScaleType.Slice`, verified `SliceCenter`) respecting the 60-30-10 project palette.
2. **Flat Vector Icon Atlas via `asphalt sync`**: Author crisp flat vector HUD/currency/event/archetype icons in `assets_raw/ui/`, sync via `asphalt sync`, and bind immutable `rbxassetid://` entries through `AssetRegistry` (zero raw hardcoded image URLs).
3. **3D `ViewportFrame` Item Previews**: Render live normalized R15 archetypes and cosmetic props inside Shop & Loadout cards using lightweight `ViewportFrame` previews with consistent key/fill lighting and slow turntable rotation (respecting `VfxQuality` mobile memory caps `< 850 MB`).
