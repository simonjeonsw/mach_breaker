# Reference Mechanics, Data & Asset Architecture Specification — Hyper Stride: Apex Games
**Document Tier**: Tier 2 (Project Blueprint — Stage 1A/1B Clean-Room Dissection `[G-RESEARCH]`)  
**Project Slug**: `hyper-stride` | **Profile ID**: `hyper_stride_v1`  
**Reference Hardware (Metadata Only)**: Namco NB-2 Arcade System (`machbrkrj` / Japan MB1, 1995)  
**Clean-Room Status**: `CERTIFIED` — Zero proprietary code, ROM bytes, sprites, audio samples, or third-party trademarks copied into `src/`, `assets_raw/`, or player-facing configs. All rules below are abstracted mathematical models, state machines, and parameterized design tables.

---

## 1. ROM Set & Namco NB-2 Hardware Architecture Audit `[MEASURED]`

24 raw ROM files (**`39,337,984 bytes` / `37.52 MB` uncompressed**, verified against `hardware_rom_summary.json`) in `data/machbrkr/` were verified via CRC32/SHA1 and match MAME's `machbrkrj` (Namco NB-2) driver specification (`src/mame/namco/namconb1.cpp`):

| Hardware Subsystem | Chip / Architecture | ROM Files | Total Size | Share | Clean-Room Extraction Role |
|---|---|---|---:|---:|---|
| **Main CPU Program** | Motorola MC68EC020 @ 24.576 MHz (`ROM_LOAD32_WORD`, 32-bit BE) | `mb1_mpru.11d` (CRC `fb1ff916`), `mb1_mprl.11c` (CRC `86cf0644`) | `1,048,576 B` (`1.00 MB`) | 2.67% | **Primary Logic Source**: Boot, 60Hz loop, Task Scheduler, RENDA math, 13 Events, Archetype stats, 416 Qualifying Thresholds |
| **Main CPU Data** | Mapped `0x400000–0x47FFFF` (`ROM_LOAD16_WORD_SWAP`) | `mb1_dat0.20a` (CRC `fb2e3cd1`) | `524,288 B` (`0.50 MB`) | 1.33% | Tile/font maps, lookup tables, screen layout templates |
| **2D Sprites / Objects** | Namco C355 Custom 2D Object Chip | `mb1obj0l.4c`–`mb1obj4u.9b` (10×2MB) + `mb1_spr0.5b` (512KB) | `21,495,808 B` (`20.50 MB`) | 54.64% | **2D Bitmap Sprites ONLY (Zero 3D meshes)** — audited for animation cadence & original 3D Roblox model contract |
| **2D Tilemap Scroll** | Namco C123 Tilemap + Shadow Mask | `mb1_scr0.1d`–`mb1_scr2.1b` (6MB) + `mb1_shas.12s` (1MB) | `7,340,032 B` (`7.00 MB`) | 18.66% | Multi-layer parallax backgrounds, stadiums, HUD fonts |
| **2D ROZ Pseudo-3D** | Namco C169 Rotation/Zoom + Mask | `mb1_rot0.3d`–`mb1_rot1.3c` (4MB) + `mb1_shar.18s` (512KB) | `4,718,592 B` (`4.50 MB`) | 12.00% | Affine-transformed perspective track/ground planes → translated to true 3D orbital stadium arenas |
| **32ch PCM Audio** | Namco C352 PCM Sample ROM | `mb1_voi0.6n`, `mb1_voi1.6p` (2×2MB) | `4,194,304 B` (`4.00 MB`) | 10.66% | SFX, BGM instruments, announcer & athlete voice banks → informs clean-room Roblox SFX cue list |
| **Sound & I/O MCU** | Namco C75 (M37710/H8) | `c75.bin` (CRC `42f539a5`) | `16,384 B` (`16 KB`) | 0.04% | Coin/button polling & sound command dispatch |
| **TOTAL (24 Files)** | **Namco NB-2** | **24 ROMs** | **`39,337,984 B` (`37.52 MB`)** | **100.00%** | Exact verified sum of all 7 subsystems |

### 68EC020 Memory & Runtime Architecture (`maincpu_000000.bin`) `[MEASURED]`
- **Reset Vector (`0x000000`)**: `SSP = 0x00241000`, `PC = 0x00007000`, VBlank IRQ Level 1 = `0x00007362`, Level 2 = `0x000073DE`.
- **Global Work RAM Base (`0x00711C`)**: Register `a6 = 0x0023A800` anchors global game variables.
- **Cooperative Task Scheduler (`0x007D2A–0x007F78`)**: 256 task slots at `0x208400` (`256 B` each), Root task `0x02E844`, 60Hz frame counter `$503E(a6)`.
- **Core Math Library (`0x009288–0x00946A`)**: LCG PRNG (`0x009288`), 256-entry interpolated Sin/Cos LUT (`0x0092A8`), 8-octant `atan2` LUT (`0x00930E`), and Parabolic RENDA Curve (`0x009420`).

---

## 2. Core Gameplay Logic & Mathematical Models `[MEASURED]`

### 2.1 The RENDA (Rapid Alternating Mash) Physics Engine (`0x035030–0x0352BC`)

#### Exact 68EC020 Algorithm (Per 60Hz Frame)
1. **Quadratic Aerodynamic Drag + Minimum Friction (`0x0351EA–0x0351FC`)**:
   ```text
   drag_raw = ((v * v) >> 8) * COEFFICIENT
   if drag_raw != 0:
       v = v - 1
   v = v - (drag_raw >> 16)
   ```
2. **Input Impulse & Hardware Separation Gate (`0x0351FE–0x03528A`)**:
   - `LEFT = 0x40`, `RIGHT = 0x10`, `BOTH = 0x50`.
   - Alternating `L ↔ R` with `frames_since >= 2` (`>= 33.33 ms`): `v += WEIGHT_KOUGO` (`4×` simultaneous).
   - Simultaneous `0x50` or alternating with `frames_since < 2`: `v += WEIGHT_DOUJI` (`72`, `25%`).
   - Same-button repeat (`L->L` / `R->R`): `v += WEIGHT_LEFT / WEIGHT_RIGHT` (`36`, `12.5%`).
3. **Roblox 45Hz Aliasing Anti-Macro Hardening (`configs/profiles/hyper_stride_v1.json`)**:
   - Because a 45Hz (`22.2ms`) software macro aliases past a naive 2-frame check, **Hyper Stride: Apex Games** enforces dual sliding-window frequency caps (`[0.5s, 1.0s]`, `<= 16 Hz`), a 12-sample inter-press standard-deviation entropy guard (`>= 4.0 ms`), `0.25×` penalty on violation, plus a positive **Rhythm Combo Drag Relief (`<= 12%`)** rewarding organic human cadence.

#### Delta-Time (`dt`) Normalized Roblox Equation (`u = v / 4095 ∈ [0, 1]`)
$$\frac{du}{dt} = -\left(K_{\text{quad}} (1 - R_{\text{combo}})\, u^2 + K_{\text{lin}}\right), \qquad K_{\text{quad}} = 60 \cdot \frac{C \cdot 4095}{2^{24}}, \qquad K_{\text{lin}} = \frac{60}{4095} \approx 0.01465\;\text{s}^{-1}$$

#### Event-Specific RENDA Tuning Matrix Extracted from ROM `[MEASURED]`
| Clean-Room Event ID | ROM Offset | `W_DOUJI` | `W_KOUGO` | `W_L / W_R` | `COEFF (C)` | `K_quad (s⁻¹)` | `Δu_alt` | Gameplay Feel Effect |
|---|---|---:|---:|---:|---:|---:|---:|---|
| **Global Default** | `0x035048` | `72` | `288` | `36` | `102` (`0x66`) | `1.4937` | `0.07033` | Balanced arcade sprint/charge curve |
| **Ev 00: `slice_01_turbo_sprint`** | `0x0AC916` | `72` | `216` | `36` | `77` (`0x4D`) | `1.1276` | `0.05275` | Lower drag & impulse → smooth high-speed sprint inertia |
| **Ev 01: `ev01_aero_glider`** | `0x0AEF5A` | `72` | `312` | `36` | `256` (`0x100`) | `3.7491` | `0.07619` | High drag + punchy impulse → instant drop if hesitating before liftoff |
| **Ev 02: `ev02_tower_breaker`** | `0x0B23B2` | `72` | `1568` | `36` | `0` (`0x00`) | `0.0000` | Uncapped | Zero drag cumulative rapid-strike mode |
| **Ev 06: `ev06_meteor_slam`** | `0x0CE7BA` | `72` | `80` | `24` | `160` (`0xA0`) | `2.3432` | `0.01954` | High-precision dive charge buildup |
| **Ev 10: `ev10_payload_throw`** | `0x0D39AC` | `72` | `288` | `36` | `102` (`0x66`) | `1.4937` | `0.07033` | Balanced throw power charge |
| **Ev 11: `ev11_titan_haul`** | `0x0D806C` | `72` | `312` | `36` | `160` (`0xA0`) | `2.3432` | `0.07619` | Heavy drag resistance + strong haul surges |
| **Ev 12: `ev12_exhibition_dash`** | `0x0B48C2` | `72` | `216` | `36` | `77` (`0x4D`) | `1.1276` | `0.05275` | Matches Event 00 sprint kinematics |

### 2.2 Parabolic Response Curve (`0x009420–0x00946A`) `[MEASURED]`
$$f(u; k) = \operatorname{clamp}\!\left(u - \frac{k}{256}\, u(1 - u),\; 0,\; 1\right)$$

### 2.3 Bit-Accurate Event 00 Validation & Curve Fit `[MEASURED]`
- Alternating `6 Hz -> 13.52s`, `10 Hz -> 10.47s`, `12 Hz -> 9.58s`, `14 Hz -> 8.90s` (**< 9.20s WR**), `16 Hz -> 8.37s`, `30 Hz -> 10.60s` (2-frame gate penalty), Simultaneous `16 Hz -> 14.38s`, Single `16 Hz -> 20.17s` (Disqualified).
- `tools/telemetry_curve_fitter.py` (`research_sandbox/fitted_ev00_decay.json`): exponential approximation $R^2 = 0.925915$; exact Riccati quadratic law $R^2 > 0.99999$.

---

## 3. Complete 7-Archetype Stat System & Original ROM Bug Discovery `[MEASURED]`

Extracted from `0x0090BC–0x00911A` (`$4FD2(a6)`, 7 × `[u16 Speed, u16 Power]`):

| Slot | Clean-Room Archetype | ROM Speed (`d1`) | ROM Power (`d2`) | Ranked Mode (`RANKED_TIMETRIAL`) | Casual Mode (`CASUAL_HEAT`) |
|---:|---|---:|---:|---|---|
| 0 | **Vanguard** (`archetype_allrounder`) | `0x8000` (0.500) | `0x8000` (0.500) | `1.00× / 1.00×` (Normalized) | `1.00× / 1.00×` + *Steady Cadence* |
| 1 | **Zephyr** (`archetype_agile_sprinter`) | `0xC000` (0.750) | `0x4000` (0.250) | `1.00× / 1.00×` (Normalized) | `1.04× / 0.94×` + *Tailwind Launch* |
| 2 | **Pulse** (`archetype_power_hybrid`) | `0x6000` (0.375) | `0xC000` (0.750) | `1.00× / 1.00×` (Normalized) | `0.98× / 1.06×` + *Kinetic Surge* |
| 3 | **Aero** (`archetype_precision_dash`) | `0xC000` (0.750) | `0x4000` (0.250) | `1.00× / 1.00×` (Normalized) | `1.04× / 0.94×` + *Slipstream Lock* |
| 4 | **Colossus** (`archetype_heavy_titan`) | `0x2000` (0.125) | `0xE000` (0.875) | `1.00× / 1.00×` (Normalized) | `0.94× / 1.10×` + *Juggernaut Inertia* |
| 5 | **Flashpoint** (`archetype_ultra_speed`) | `0xE000` (0.875) | `0x2000` (0.125) | `1.00× / 1.00×` (Normalized) | `1.06× / 0.90×` + *Hyper Redline* |
| 6 | **Ironclad** (`archetype_martial_power`) | `0x4000` (0.250) | `0xC000` (0.750) | `1.00× / 1.00×` (Normalized) | `0.96× / 1.07×` + *Iron Finish* |

> [!IMPORTANT]
> **Original 1995 ROM Bug Discovered (`0x009112`)**: `move.w $2(a0, d0.w), d2` omitted `* 4` scaling on `d0` when indexing Power stats, causing unaligned reads for `char_id > 0`. Our Roblox profile (`hyper_stride_v1.json`) uses the intended clean 4-byte-strided values cleanly and enforces `rankedNormalizeArchetypeStats: true` in Ranked Time Trials.

---

## 4. Complete 13-Event Catalog, 416 Qualifying Thresholds & Anomaly Fixes `[MEASURED]`

Extracted from `0x0B69A6`, `0x0BBB80`, `0x008A52`, and `0x0F827A–0x0F88FA`:

| ID | Clean-Room Event ID | ROM Entry | Engine Hooks | Unit & Goal | Default WR | Medium Lv1 → Lv5 → Lv8 | Hard Lv1 → Lv8 (Normalized) |
|---:|---|---|---|---|---:|---|---|
| **00** | `slice_01_turbo_sprint` *(VS#1)* | `0x0AC812` | RENDA, SinCos | `sec` (Lower) | `9.20 s` | `15.80 → 12.80 → 12.80` | `15.50 → 11.80` *(ROM Lv8 `12.8s` anomaly normalized to `11.8s`)* |
| **01** | `ev01_aero_glider` | `0x0AEB3A` | RENDA, Curve, Char, SinCos, RNG | `m` (Higher) | `600.00 m` | `410 → 490 → 510` | `420 → 520` |
| **02** | `ev02_tower_breaker` | `0x0B22A2` | RENDA (0-drag), Char, SinCos, RNG | `sec` (Lower) | `12.00 s` | `19.80 → 14.80 → 13.50` | `19.50 → 13.00` |
| **03** | `ev03_tunnel_blaster` | `0x0E064C` | Lane+Fire, SinCos, RNG | `pts` (Higher) | `4,500 pts` | `2100 → 3000 → 3500` | `2400 → 3600` |
| **04** | `ev04_sky_acrobat` | `0x0EC24C` | RENDA, Char, SinCos, RNG | `pts` (Higher) | `40 pts` | `20 → 29 → 32` | `21 → 34` |
| **05** | `ev05_abyss_diver` | `0x0C9A78` | RENDA, Char, RNG | `m` (Higher) | `650.0 m` | `550 → 610 → 640` | `570 → 665` |
| **06** | `ev06_meteor_slam` | `0x0CD81E` | RENDA, Char, SinCos, RNG | `m` (Higher) | `220.00 m` | `130 → 200 → 200` | `140 → 210` |
| **07** | `ev07_reflex_sniper` | `0x0E815C` | RENDA, SinCos, RNG | `pts` (Higher) | `25,000 pts` | `10000 → 18000 → 20400` | `11000 → 21400` *(Decoded `& 0xFFFF`, `high16BitFlags = 0xFFFC`)* |
| **08** | `ev08_hyper_hurdle` | `0x0DCDD0` | Timing Jump, Char, SinCos, RNG | `sec` (Lower) | `13.00 s` | `19.00 → 15.50 → 14.90` | `19.00 → 14.10` *(Verified comparator `cmp.l d1, d0` @ `0x0DFF22`)* |
| **09** | `ev09_glacier_smash` | `0x0D3618` | RENDA, RNG | `tons` (Higher) | `27 tons` | `14 → 19 → 21` | `15 → 22` |
| **10** | `ev10_payload_throw` | `0x0D7A90` | RENDA, Char, SinCos, RNG | `m` (Higher) | `5,800.0 m` | `3000 → 4100 → 4600` | `3100 → 4900` |
| **11** | `ev11_titan_haul` | `0x0E4436` | RENDA, Char, SinCos, RNG | `m` (Higher) | `168.00 m` | `70 → 100 → 118` | `80 → 128` |
| **12** | `ev12_exhibition_dash` | `0x0B4728` | RENDA (Ev00 tuning) | `sec` (Lower) | `5.70 s` | No Disqualification (`-3` sentinel) | No Disqualification |

---

## 5. Deep-Dive Blueprint for Vertical Slice #1 (`slice_01_turbo_sprint`) `[MEASURED]`
- **13-State Runner FSM (`0x0ADB74–0x0AE2E8`)**: Walk-in (`4.5s`) → Marks/Set (`4.5s`, compressed to `3.0s` in Roblox) → `GO!` Launch Burst (`50 ms`, initial `KEY_SPEED = 62.5%`) → Sprint Phase 1 (`0% → 69.53%`) → **Overdrive Phase 2 (`>= 69.53%`, `0x251C`)** → Homestretch (`>= 91.82%`, `0x30D4`) → Finish Lock (`100%`, `0x3520`) → Brake Coast (`1.2s` animation / `2.0s` hold) → Verdict (`0x008CB0`).
- **Distance-Driven Stride Cadence (`0x0ADEC8`)**: Advances every `16` internal units (`0.4246 studs`).
- **Lag-Assist Catch-up LUT (`0x0ADBB0`)**: `[1.000, 1.039, 1.078, 1.117, 1.156, 1.195, 1.234, 1.273, 2.000]` — enabled in `CASUAL_HEAT`, **disabled (`1.00×`) in `RANKED_TIMETRIAL`**.
- **CPU AI Rubber-Band Controller (`0x0ADAFC`)**: $K_p = 1.125$, smoothing $\tau = 0.2667\text{ s}$, min speed floor `0.25`.

---

## 6. Clean-Room 3D Model & Animation Contract Cross-References
Namco NB-2 contains **zero 3D meshes** (`32.0 MB` of 2D sprites/tilemaps/ROZ bitmaps). All Roblox 3D models, R15 retargeting specs (`5.85–6.80 studs`, `r15_auto_scale`, Blender `-Y` forward), and Event Marker animations are specified cleanly in:
- [03_STYLE_BIBLE_AND_ASSET_CONTRACT.md](file:///c:/antigravity-ide/roblox-game-factory/Mach_Breakers/docs/10_project_blueprints/03_STYLE_BIBLE_AND_ASSET_CONTRACT.md)
- [06_ASSET_HANDOFF.json](file:///c:/antigravity-ide/roblox-game-factory/Mach_Breakers/docs/10_project_blueprints/06_ASSET_HANDOFF.json)
- [07_WORLDVIEW_AND_CHARACTER_BIBLE.md](file:///c:/antigravity-ide/roblox-game-factory/Mach_Breakers/docs/10_project_blueprints/07_WORLDVIEW_AND_CHARACTER_BIBLE.md)
