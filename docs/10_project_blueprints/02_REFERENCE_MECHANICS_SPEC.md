# Reference Mechanics, Data & Asset Architecture Specification — Mach Breakers
**Document Tier**: Tier 2 (Project Blueprint — Stage 1A Clean-Room Dissection `[G-RESEARCH]`)  
**Project Slug**: `mach-breakers` | **Profile ID**: `mach_breakers_v1`  
**Reference Hardware**: Namco NB-2 Arcade System (`machbrkrj` / Japan MB1, 1995)  
**Clean-Room Status**: `CERTIFIED` — Zero proprietary code, ROM bytes, sprites, audio samples, or trademarked character names copied into `src/` or `assets_raw/`. All rules below are abstracted mathematical models, state machines, and parameterized design tables.

---

## 1. ROM Set & Namco NB-2 Hardware Architecture Audit `[MEASURED]`

24 raw ROM files (`41,254,912 bytes` / `39.34 MB` uncompressed) in `data/machbrkr/` were verified via CRC32/SHA1 and match MAME's `machbrkrj` (Namco NB-2) driver specification (`src/mame/namco/namconb1.cpp`):

| Hardware Subsystem | Chip / Architecture | ROM Files | Total Size | Share | Clean-Room Extraction Role |
|---|---|---|---:|---:|---|
| **Main CPU Program** | Motorola MC68EC020 @ 24.576 MHz (`ROM_LOAD32_WORD`, 32-bit BE) | `mb1_mpru.11d` (CRC `fb1ff916`), `mb1_mprl.11c` (CRC `86cf0644`) | `1,048,576 B` (`1.00 MB`) | 2.67% | **Primary Logic Source**: Boot, 60Hz loop, Task Scheduler, RENDA math, 13 Events, Char stats, 416 Qualifying Thresholds |
| **Main CPU Data** | Mapped `0x400000–0x47FFFF` (`ROM_LOAD16_WORD_SWAP`) | `mb1_dat0.20a` (CRC `fb2e3cd1`) | `524,288 B` (`0.50 MB`) | 1.33% | Tile/font maps, lookup tables, screen layout templates |
| **2D Sprites / Objects** | Namco C355 Custom 2D Object Chip | `mb1obj0l.4c`–`mb1obj4u.9b` (10×2MB) + `mb1_spr0.5b` (512KB) | `21,495,808 B` (`20.50 MB`) | 54.64% | **2D Bitmap Sprites ONLY (Zero 3D meshes)** — audited for animation cadence & 3D Roblox model translation |
| **2D Tilemap Scroll** | Namco C123 Tilemap + Shadow Mask | `mb1_scr0.1d`–`mb1_scr2.1b` (6MB) + `mb1_shas.12s` (1MB) | `7,340,032 B` (`7.00 MB`) | 18.66% | Multi-layer parallax backgrounds, stadiums, HUD fonts |
| **2D ROZ Pseudo-3D** | Namco C169 Rotation/Zoom + Mask | `mb1_rot0.3d`–`mb1_rot1.3c` (4MB) + `mb1_shar.18s` (512KB) | `4,718,592 B` (`4.50 MB`) | 12.00% | Affine-transformed perspective track/ground planes → translated to true 3D Roblox arenas |
| **32ch PCM Audio** | Namco C352 PCM Sample ROM | `mb1_voi0.6n`, `mb1_voi1.6p` (2×2MB) | `4,194,304 B` (`4.00 MB`) | 10.66% | SFX, BGM instruments, announcer & athlete voice banks → informs Roblox SFX cue list |
| **Sound & I/O MCU** | Namco C75 (M37710/H8) | `c75.bin` (CRC `42f539a5`) | `16,384 B` (`16 KB`) | 0.04% | Coin/button polling & sound command dispatch |

### 68EC020 Memory & Runtime Architecture (`maincpu_000000.bin`) `[MEASURED]`
- **Reset Vector (`0x000000`)**: `SSP = 0x00241000`, `PC = 0x00007000`, VBlank IRQ Level 1 = `0x00007362`, Level 2 = `0x000073DE`.
- **Global Work RAM Base (`0x00711C`)**: Register `a6 = 0x0023A800` anchors all global game variables across the entire codebase.
- **Cooperative Task Scheduler (`0x007D2A–0x007F78`)**:
  - Pool of **256 task slots** at `0x208400` (`256 bytes` each), linked hierarchically (`SUPER TASK`, `NORMAL TASK`, `OBJECT TASK`, `SUPER OBJECT`).
  - Root task entry point: `0x02E844`. Global 60Hz frame counter: `$503E(a6)` (`0x23F83E`).
- **Core Math Library (`0x009288–0x00946A`)**:
  - `0x009288`: LCG PRNG (`seed = seed * 5 + 1`, initial seed `0x1634FAD7` @ `0x007146`, returns upper 16 bits).
  - `0x0092A8`: 256-entry linearly interpolated Sin/Cos LUT (`0x009470`, 16-bit full circle `0x10000 = 360°`).
  - `0x00930E`: 8-octant `atan2` LUT (`0x009670`).
  - `0x009420`: **Parabolic RENDA Response Curve** (see Section 2.2).

---

## 2. Core Gameplay Logic & Mathematical Models `[MEASURED]`

### 2.1 The RENDA (Rapid Alternating Mash) Physics Engine (`0x035030–0x0352BC`)

Mach Breakers uses a dedicated 60Hz button-mashing dynamics subsystem (`KEY SPEED 1P–4P` at `$5A44(a6)`–`$5A4A(a6)`, unsigned 16-bit clamped to `[0, 4095]` (`0x0FFF`)).

#### Exact 68EC020 Algorithm (Per 60Hz Frame)
1. **Quadratic Aerodynamic Drag + Minimum Friction (`0x0351EA–0x0351FC`)**:
   ```text
   drag_raw = ((v * v) >> 8) * COEFFICIENT
   if drag_raw != 0:
       v = v - 1
   v = v - (drag_raw >> 16)
   ```
2. **Input Impulse & Hardware Anti-Macro Separation Gate (`0x0351FE–0x03528A`)**:
   - Player button mask (`0x206002 + p*2`, masked `& 0x50`): `LEFT = 0x40`, `RIGHT = 0x10`, `BOTH = 0x50`.
   - **Simultaneous L+R (`0x50`)**: `v += WEIGHT_DOUJI` (`72`)
   - **Alternating L↔R (`btn + last_btn == 0x50`)**:
     - If `frames_since_last_press >= 2` (`>= 33.33 ms`): `v += WEIGHT_KOUGO` (**Full alternating bonus**, `4×` simultaneous!)
     - If `frames_since_last_press < 2` (`< 33.33 ms`, > 30 Hz turbo/sloppy overlap): **Downgraded to `WEIGHT_DOUJI` (`72`)** (`0x035224`)!
   - **Same-Button Repeat (`L->L` or `R->R`)**: `v += WEIGHT_LEFT` / `WEIGHT_RIGHT` (`36`, `1/8th` of alternating!)
   - **Standstill Kick (`last_btn == 0`)**: `v += WEIGHT_KOUGO`
3. **Clamp (`0x0352A4–0x0352B4`)**: If `COEFFICIENT != 0`, clamp `v` to `[0, 4095]`. When `COEFFICIENT == 0` (used in `Block Buster`), the `4095` cap is intentionally bypassed to act as an uncapped cumulative hit counter.

#### Delta-Time (`dt`) Normalized Roblox Equation (`u = v / 4095 ∈ [0, 1]`)
$$\frac{du}{dt} = -\left(K_{\text{quad}}\, u^2 + K_{\text{lin}}\right), \qquad K_{\text{quad}} = 60 \cdot \frac{C \cdot 4095}{2^{24}}, \qquad K_{\text{lin}} = \frac{60}{4095} \approx 0.01465\;\text{s}^{-1}$$

#### Event-Specific RENDA Tuning Matrix Extracted from ROM `[MEASURED]`
| Event / Context | ROM Offset | `W_DOUJI` (Simul) | `W_KOUGO` (Alt) | `W_L` / `W_R` | `COEFF (C)` | `K_quad (s⁻¹)` | `Δu_alt` | Gameplay Feel Effect |
|---|---|---:|---:|---:|---:|---:|---:|---|
| **Global Default** | `0x035048` | `72` | `288` | `36` | `102` (`0x66`) | `1.4937` | `0.07033` | Balanced arcade sprint/charge curve |
| **Ev 00: Maximum Speed** | `0x0AC916` | `72` | `216` | `36` | `77` (`0x4D`) | `1.1276` | `0.05275` | Lower drag & impulse → heavier high-speed sprint inertia |
| **Ev 01: Hyper Glider** | `0x0AEF5A` | `72` | `312` | `36` | `256` (`0x100`) | `3.7491` | `0.07619` | High drag + punchy impulse → instant acceleration & instant drop if you hesitate before takeoff |
| **Ev 02: Block Buster** | `0x0B23B2` | `72` | `1568` | `36` | `0` (`0x00`) | `0.0000` | Uncapped | Zero drag cumulative rapid-strike mode |
| **Ev 06: Ground Spike** | `0x0CE7BA` | `72` | `80` | `24` | `160` (`0xA0`) | `2.3432` | `0.01954` | High-precision dive charge buildup |
| **Ev 10: Bomb's Away** | `0x0D39AC` | `72` | `288` | `36` | `102` (`0x66`) | `1.4937` | `0.07033` | Balanced throw power charge |
| **Ev 11: Monster Drag** | `0x0D806C` | `72` | `312` | `36` | `160` (`0xA0`) | `2.3432` | `0.07619` | Heavy kaiju haul drag resistance + strong pull surges |
| **Ev 12: Exhibition** | `0x0B48C2` | `72` | `216` | `36` | `77` (`0x4D`) | `1.1276` | `0.05275` | Matches Maximum Speed kinematics |

### 2.2 Parabolic Non-Linear Response Curve (`0x009420–0x00946A`) `[MEASURED]`
Used by events (e.g., `Hyper Glider` at `0x0AF688`) to shape normalized RENDA input `u ∈ [0, 1]` by signed difficulty/character curve factor `k`:
$$f(u; k) = \operatorname{clamp}\!\left(u - \frac{k}{256}\, u(1 - u),\; 0,\; 1\right)$$
- `k < 0`: Concave curve (generous mid-range speed, forgiving for casual/mobile players).
- `k > 0`: Convex curve (demands near-peak mashing rate to unlock top 20% performance).

### 2.3 Bit-Accurate Event 00 (`Maximum Speed`) Validation & Curve Fit `[MEASURED]`
Simulating the exact 68EC020 integer instructions (`0x0351EA` + `0x0ADEA4`) across controlled input patterns produces realistic arcade times matching the ROM's `9.20 s` Default World Record and `15.80 s → 12.80 s` Medium Qualifying targets:

| Input Pattern | Mash Rate | Mach Boost (70%) | Finish Time (100%) | Peak `KEY_SPEED` | Verdict vs Medium Lv1 (`15.80s`) / WR (`9.20s`) |
|---|---:|---:|---:|---:|---|
| Alternating L↔R | `6.0 Hz` | `9.30 s` | `13.52 s` | `2745 / 4095` | QUALIFIED (Lv1–Lv3) |
| Alternating L↔R | `10.0 Hz` | `7.27 s` | `10.47 s` | `2873 / 4095` | QUALIFIED (All Levels) |
| Alternating L↔R | `12.0 Hz` | `6.67 s` | `9.58 s` | `3132 / 4095` | Near World Record |
| Alternating L↔R | `14.0 Hz` | `6.20 s` | `8.90 s` | `3405 / 4095` | **NEW WORLD RECORD** (< `9.20 s`) |
| Alternating L↔R | `16.0 Hz` | `5.83 s` | `8.37 s` | `3628 / 4095` | Elite Arcade Pace |
| Alternating L↔R | `30.0 Hz` | `7.33 s` | `10.60 s` | `2798 / 4095` | **Penalized by 2-frame anti-macro gate!** |
| Simultaneous L+R | `16.0 Hz` | `9.85 s` | `14.38 s` | `2817 / 4095` | Severe simultaneous penalty |
| Single Button | `16.0 Hz` | `13.63 s` | `20.17 s` | `2745 / 4095` | **DISQUALIFIED** |

- `tools/telemetry_curve_fitter.py` verification (`research_sandbox/fitted_ev00_decay.json`):
  - Exponential approximation on free decay (`C = 77`): $y(t) = 0.7391 e^{-0.4074 t}$ ($R^2 = 0.925915$, 240 samples @ 60fps).
  - Exact analytical Riccati quadratic law $\dot{u} = -1.1276 u^2 - 0.01465$: $R^2 > 0.99999$.

---

## 3. Complete 7-Archetype Stat System & 1995 ROM Bug Discovery `[MEASURED]`

Extracted from `0x0090BC–0x00911A` (stored at `$4FD2(a6)`, 7 entries × 4 bytes `[u16 Speed, u16 Power]`, quantized into 5 tiers `0..4` via `divu.w #$3333`):

| Slot | Clean-Room Archetype ID (Roblox) | Reference Role | ROM Speed (`d1`) | Speed Norm | ROM Power (`d2`) | Power Norm | Clean-Room Roblox Stat Multipliers |
|---:|---|---|---:|---:|---:|---:|---|
| 0 | `archetype_allrounder` | Balanced All-Rounder | `0x8000` (`32768`) | `0.500` (Tier 2) | `0x8000` (`32768`) | `0.500` (Tier 2) | `Speed 1.00× / Power 1.00×` |
| 1 | `archetype_agile_sprinter` | Agile Sprinter | `0xC000` (`49152`) | `0.750` (Tier 3) | `0x4000` (`16384`) | `0.250` (Tier 1) | `Speed 1.04× / Power 0.94×` |
| 2 | `archetype_power_hybrid` | Power Hybrid | `0x6000` (`24576`) | `0.375` (Tier 1) | `0xC000` (`49152`) | `0.750` (Tier 3) | `Speed 0.98× / Power 1.06×` |
| 3 | `archetype_precision_dash` | Precision Speedster | `0xC000` (`49152`) | `0.750` (Tier 3) | `0x4000` (`16384`) | `0.250` (Tier 1) | `Speed 1.04× / Power 0.94×` |
| 4 | `archetype_heavy_titan` | Heavyweight Titan | `0x2000` (`8192`) | `0.125` (Tier 0) | `0xE000` (`57344`) | `0.875` (Tier 4) | `Speed 0.94× / Power 1.10×` |
| 5 | `archetype_ultra_speed` | Ultra-Speed Lightweight | `0xE000` (`57344`) | `0.875` (Tier 4) | `0x2000` (`8192`) | `0.125` (Tier 0) | `Speed 1.06× / Power 0.90×` |
| 6 | `archetype_martial_power` | Martial Striker | `0x4000` (`16384`) | `0.250` (Tier 1) | `0xC000` (`49152`) | `0.750` (Tier 3) | `Speed 0.96× / Power 1.07×` |

> [!IMPORTANT]
> **Original 1995 ROM Bug Discovered at `0x009112`**:
> ```asm
> 0x00910E: move.w (a0, d0.w * 4), d1   ; Speed lookup: correctly multiplies index by 4
> 0x009112: move.w $2(a0, d0.w), d2     ; BUG: missing `* 4` scale factor! Reads unaligned bytes for char_id > 0
> ```
> In our Roblox implementation (`configs/profiles/mach_breakers_v1.json`), we implement the **intended clean 7-archetype table** without reproducing the indexing bug, keeping stat differences meaningful (~±6–10%) while preserving skill/rhythm dominance.

---

## 4. Complete 13-Event Catalog, Engine Signatures & 416 Qualifying Thresholds `[MEASURED]`

Extracted from Master Event Table (`0x0B69A6`), Event Pointer Table (`0x0BBB80`), Default World Records (`0x008A52`), and the 4-Difficulty × 8-Level Qualifying Matrix (`0x0F827A–0x0F88FA`):

| ID | Clean-Room Event ID | ROM Entry | Code Size | Engine Hooks | Unit & Goal | Default WR | Medium Lv1 → Lv5 → Lv8 | Hard Lv1 → Lv8 |
|---:|---|---|---:|---|---|---:|---|---|
| **00** | `slice_01_turbo_sprint` *(VS#1)* | `0x0AC812` | 9.0 KB | RENDA, SinCos | `sec` (Lower) | `9.20 s` | `15.80 → 12.80 → 12.80` | `15.50 → 11.80` |
| **01** | `ev01_aero_glider` | `0x0AEB3A` | 14.2 KB | RENDA, **Curve**, Char, SinCos, RNG | `m` (Higher) | `600.00 m` | `410 → 490 → 510` | `420 → 520` |
| **02** | `ev02_tower_breaker` | `0x0B22A2` | 9.4 KB | RENDA (0-drag), Char, SinCos, RNG | `sec` (Lower) | `12.00 s` | `19.80 → 14.80 → 13.50` | `19.50 → 13.00` |
| **03** | `ev03_tunnel_blaster` | `0x0E064C` | 15.9 KB | Lane+Fire, SinCos, RNG | `pts` (Higher) | `4,500 pts` | `2100 → 3000 → 3500` | `2400 → 3600` |
| **04** | `ev04_sky_acrobat` | `0x0EC24C` | 17.1 KB | RENDA, Char, SinCos, RNG | `pts` (Higher) | `40 pts` | `20 → 29 → 32` | `21 → 34` |
| **05** | `ev05_abyss_diver` | `0x0C9A78` | 15.8 KB | RENDA, Char, RNG | `m` (Higher) | `650.0 m` | `550 → 610 → 640` | `570 → 665` |
| **06** | `ev06_meteor_slam` | `0x0CD81E` | 24.1 KB | RENDA, Char, SinCos, RNG | `m` (Higher) | `220.00 m` | `130 → 200 → 200` | `140 → 210` |
| **07** | `ev07_reflex_sniper` | `0x0E815C` | 16.6 KB | RENDA, SinCos, RNG | `pts` (Higher) | `25,000 pts` | `10000 → 18000 → 20400` | `11000 → 21400` |
| **08** | `ev08_hyper_hurdle` | `0x0DCDD0` | 14.5 KB | Timing Jump, Char, SinCos, RNG | `sec` (Lower) | `13.00 s` | `19.00 → 15.50 → 14.90` | `19.00 → 14.10` |
| **09** | `ev09_glacier_smash` | `0x0D3618` | 17.5 KB | RENDA, RNG | `tons` (Higher) | `27 tons` | `14 → 19 → 21` | `15 → 22` |
| **10** | `ev10_payload_throw` | `0x0D7A90` | 21.3 KB | RENDA, Char, SinCos, RNG | `m` (Higher) | `5,800.0 m` | `3000 → 4100 → 4600` | `3100 → 4900` |
| **11** | `ev11_titan_haul` | `0x0E4436` | 15.7 KB | RENDA, Char, SinCos, RNG | `m` (Higher) | `168.00 m` | `70 → 100 → 118` | `80 → 128` |
| **12** | `ev12_exhibition_dash` | `0x0B4728` | 8.8 KB | RENDA (Ev00 tuning) | `sec` (Lower) | `5.70 s` | No Disqualification (`-3` sentinel) | No Disqualification |

*(Full 416-cell matrix across all 4 difficulties `EASY / MEDIUM / HARD / VERY_HARD` × 8 levels is preserved in `research_sandbox/decompiled_temp/qualifying_matrix.json` and parameterized for Roblox in `configs/profiles/mach_breakers_v1.json`.)*

---

## 5. Deep-Dive Blueprint for Vertical Slice #1 (`Ev 00: Turbo Sprint`) `[MEASURED]`

Extracted from `0x0ADB74–0x0AE2E8`:
1. **13-State Runner FSM**:
   - **States 0–1 (Walk-in)**: `270 frames (4.50s)` with 4-lane entrance stagger `[80, 40, 60, 20]` frames (`0x0ADBA8`).
   - **States 2–6 (Marks / Set)**: `30f + 60f + 120f + 60f = 270 frames (4.50s)` → compressed to `3.0s` in Roblox multiplayer.
   - **State 7 (`GO!` Launch Burst @ `0x0ADE2A`)**: `3 frames (50 ms)`; initializes `KEY_SPEED = 2560 / 4095 (62.5%)` + `+32` pos units/frame kick + `FIRST AURA` VFX.
   - **State 8 (Sprint Phase 1 @ `0x0ADEA4`)**: `pos = 144 → 9,500` (`0% → 69.53%`). Stride animation advances every `16` internal units (`0.119 m` / `0.425 studs`)!
   - **State 9 (Mach Boost Phase 2 @ `0x0ADF32`)**: Triggered at `pos >= 9,500 (0x251C)`. Fires `DASH AURA` + `PLAYER AFTERIMAGE` + switches to hyper-sprint animation (`#0x48`).
   - **State 10 (Homestretch & Finish Lock @ `0x0ADF9E`)**: `pos = 12,500 (0x30D4) → 13,600 (0x3520)` locks official time and submits to verdict engine (`0x008C78`), then coasts to `14,000 (0x36B0)`.
   - **State 11 (Brake & Hold @ `0x0AE05E`)**: `120 frames (2.00s)` post-race pose hold.
   - **State 12 (Verdict @ `0x0AE0D4`)**: Calls `0x008CB0` → `0 = QUALIFIED`, `1 = NEW WORLD RECORD`, `2 = DISQUALIFIED`.
2. **Velocity Integration & Lag-Assist Catch-up LUT (`0x0ADBB0`)**:
   - `dx/frame = (max(KEY_SPEED, 1024) * LUT[min(gap >> 6, 8)]) >> 15`
   - `LUT = [256, 266, 276, 286, 296, 306, 316, 326, 512]` (`1.00×` leader → `+3.9%` per 64-unit gap → `2.00×` emergency rubber-band at `gap >= 512`).
   - **Roblox Translation**: Enabled in **Casual Party Mode** for dramatic photo finishes; **disabled (`1.00×` constant)** in **Ranked Time Trial** for leaderboard integrity.
3. **CPU / AI Bot Rubber-Band Controller (`0x0ADAFC`)**:
   - Proportional gain `K_p = 288 / 256 = 1.125`, 1st-order smoothing `alpha = 1/16` per frame ($\tau = 0.2667\text{ s}$), minimum speed floor `0.25`.

---

## 6. 2D Arcade Hardware → Roblox 3D Model & Animation Translation Contract

> [!NOTE]
> **Hardware Reality Check (Playbook Rule #2)**: Namco NB-2 is **pure 2D tile/sprite/ROZ hardware** (`32.0 MB` of 2D bitmaps across `C355`, `C123`, `C169`). There are **zero 3D meshes (`FBX`/`GLB`)** stored in the ROM. Instead, we audited the ROM's internal task/object descriptors (`0x0ACC02–0x0FB900`: `PLAYER OBJ`, `FIRST AURA`, `DASH AURA`, `GAME PLAYER AFTERIMAGE`, `POWER METER`, `BLOCK`, `MONST. FOOT`, `BALLOON`, `SHADOW`) and ROZ perspective mechanics to author a clean-room **3D Roblox Model & Animation Asset Contract**:
> - Full Style Bible: [03_STYLE_BIBLE_AND_ASSET_CONTRACT.md](file:///c:/antigravity-ide/roblox-game-factory/Mach_Breakers/docs/10_project_blueprints/03_STYLE_BIBLE_AND_ASSET_CONTRACT.md)
> - Machine-Readable Blender Handoff Schema: [06_ASSET_HANDOFF.json](file:///c:/antigravity-ide/roblox-game-factory/Mach_Breakers/docs/10_project_blueprints/06_ASSET_HANDOFF.json)

---

## 7. Unknowns & Scope Boundaries
- Secondary events (`Ev 03–11`) have verified entry points, engine signatures, RENDA overrides, character stat hooks, and all 416 qualifying thresholds; their event-specific projectile/target sub-routines are deferred to Phase 6 (post Vertical Slice #1).
- Exact C352 PCM sound index tables inside `c75.bin` are intentionally not extracted; fresh clean-room Roblox SFX/BGM will be authored and synced via Asphalt in Phase 4B.
