# UI/UX Wireframe, Mobile SafeArea & Accessibility Spec — Hyper Stride: Apex Games
**Document Tier**: Tier 2 (Project Blueprint — Frozen Prior to Phase 2)  
**Project Slug**: `hyper-stride` | **Profile ID**: `hyper_stride_v1`  
**Target Displays**: 6-inch Mobile Landscape (`~844×390 pt`), Tablet (`1024×768`), Desktop (`1920×1080`), Console 10-foot Safe Zone.

---

## 1. End-to-End Screen Flow Diagram

```mermaid
flowchart LR
    LOAD["Splash & Profile Load"] --> LOBBY["Helios Lobby Hub\n(Auto-Queue 12s / Archetype & Wardrobe)"]
    LOBBY --> MODE["Mode Pill\n(Casual Heat / Ranked Time Trial)"]
    MODE --> READY["Lane Walk-In & 3-2-1-GO!\n(Default Jump Suppressed)"]
    READY --> RACE["Active Race HUD\n(Speed Gauge + L/R Thumb Pads + Rival Bar)"]
    RACE --> FINISH["Finish Flash & Brake Coast (2.0s)"]
    FINISH --> VERDICT["Near-Miss / Verdict Card\n(QUALIFIED / NEW RECORD / 0.14s AWAY!)"]
    VERDICT -->|"1-Tap RETRY HEAT"| READY
    VERDICT -->|"LOBBY / SHOP"| LOBBY
```

---

## 2. Mobile 6-Inch Landscape HUD Wireframe & `CoreUISafeInsets` Compliance

All `ScreenGui` instances MUST set `ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets` and `IgnoreGuiInset = false` (except full-bleed flash/vignette backdrops) so TopBar chat/menu buttons, Dynamic Island/notches, and bottom OS home bars NEVER overlap interactive controls.

```text
+----------------------------------------------------------------------------+
| [Safe TopBar]   [00:08.42]   [LANE 3 / 1ST]    [QUALIFY: 15.80s]  [VFX:HI] |
|                 ===|=======*=======|===  (Mini 100m Progress + Maglev Icon)|
|                                                                            |
|                                                                            |
|                       [ 3D ORBITAL STADIUM VIEW ]                          |
|                    (Athlete + Kinetic Core + Maglev)                       |
|                                                                            |
|  +-----------------+       [==== KINETIC GAUGE ====]      +--------------+ |
|  |                 |       [   RHYTHM COMBO x12!   ]      |              | |
|  |   LEFT  [ L ]   |                                      |  RIGHT [ R ] | |
|  |   (136 x 136pt) |                                      | (136 x 136pt)| |
|  +-----------------+       (Bottom Home-Bar Safe Margin)  +--------------+ |
+----------------------------------------------------------------------------+
```

### Mandatory Mobile Touch Ergonomics Rules
1. **Default Touch Jump & Thumbstick Suppression**:
   - During `COUNTDOWN` and `ACTIVE` states of `slice_01_turbo_sprint`, `MobileSafeArea.client.luau` hides Roblox's default `TouchGui` Jump button and Dynamic Thumbstick (restoring them immediately upon returning to `LOBBY`), eliminating accidental mid-sprint jumps!
2. **Oversized Dual Thumb Pads (`L` & `R`)**:
   - Minimum hit target: **`136 × 136 pt`** (`>= 24%` of short screen height), anchored bottom-left and bottom-right with `16 pt` safe padding inside `CoreUISafeInsets`.
   - **Visual Cadence Echo**: Tapping `L` illuminates the `R` pad outline in Solar Gold (`#FFD000`) to teach alternating rhythm visually within 1 second (zero text tutorial required!).
   - **Haptic Micro-Pulse**: Subtle `HapticService` light tick on valid alternating hits; dull muted thud if simultaneous/double-tap penalty triggers.
3. **PC & Console Binding Parity**:
   - PC: `KeyA / KeyD` (also `LeftArrow / RightArrow` and `KeyJ / KeyL`), `Space` for Center Action.
   - Console: `ButtonL1 / ButtonR1` (also `ButtonX / ButtonB`), `ButtonA` for Center Action.

---

## 3. 4-Level VFX Quality Toggle (`High | Medium | Low | Off`)

Accessible directly from the HUD gear pill and persisted in `ProfileStore.Settings.VfxQuality`:

| Quality Tier | Default Device Class | Overdrive Sonic Cone | Runner Afterimages | Particle Emit Rate | Dynamic FOV Warp | Stadium Crowd / Clouds |
|---|---|---|---|---:|---|---|
| **`High`** | Desktop / High-End Console | Full mesh + distortion ring | 6 translucent clones | `100%` | `70° -> 88°` smooth | Full animated bleachers |
| **`Medium`** | Mid-Range Tablet / Modern Mobile | Simplified cone mesh | 3 clones | `60%` | `70° -> 84°` | Static bleachers |
| **`Low`** | Entry-Level 6-inch Mobile (Default on Low-Mem) | Lightweight billboard ring | Disabled (`0`) | `25%` | `70° -> 78°` | Minimal skybox |
| **`Off`** | Accessibility / Photosensitivity / Max FPS | Disabled (UI border glow only) | Disabled (`0`) | `0%` | Locked `70°` (zero motion sickness) | Minimal skybox |

---

## 4. Near-Miss Verdict Screen & Instant Replay Retention Loop
- **Goal**: Convert near-losses into instant `"One More Try!"` replays (`Step 4 -> Step 5` funnel target `>= 45%`).
- **Dynamic Callouts**:
  - **New World / Personal Record**: Gold burst banner (`NEW RECORD! 8.94s  (-0.26s)`), `+3 Apex Medals` badge, auto-saves 292-byte Ghost Replay.
  - **Qualified**: Emerald banner (`QUALIFIED! 13.40s`), podium ranks 1–8, `Apex Coins` breakdown (`Participation + Qualify + Podium`).
  - **Disqualified / Near-Miss (`delta <= 1.00s`)**: High-energy orange callout: **`SO CLOSE! ONLY 0.14s FROM QUALIFYING!`** alongside a concise 1-line tip based on real telemetry (e.g., *"Tip: Alternate L ↔ R smoothly for +12% Rhythm Combo!"*).
- **Primary CTA**: Large glowing **`RETRY HEAT (3s)`** button positioned directly under the player's right thumb (`1-tap` zero-loading instant reset into next countdown!).
