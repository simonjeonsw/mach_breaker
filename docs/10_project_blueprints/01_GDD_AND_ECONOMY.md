# Game Design Document (GDD) & Economy Blueprint — Hyper Stride: Apex Games
**Document Tier**: Tier 2 (Project Blueprint — Freeze Before Phase 2)  
**Project Slug**: `hyper-stride` | **Profile ID**: `hyper_stride_v1`  
**Status**: `DRAFT` *(Audit Remediated — Ready for Gate 1 Sign-off)*

---

## 1. High-Concept Pitch & Differentiation
- **One-Sentence Hook**: Outrun a supersonic orbital Maglev Express and shatter impossible superhuman athletic world records in an explosive 8-player Neo-Arcade stadium party game!
- **Genre & Reference DNA**: Arcade Superhuman Athletics / Party Sports (Clean-room mathematical mechanics abstracted from reference slug `machbrkr` — see `02_REFERENCE_GAME_DNA.json`; 100% original IP, world, characters, and assets).
- **Unique Roblox Viral Twist**: Expands classic arcade athletics into an **8-lane live Roblox orbital stadium** with AI Bot Backfill, diegetic **Kinetic Core Overdrive (70% sonic-boom cone + dynamic FOV warp)**, dual avatar support (**Apex Roster R15** OR **My Avatar Exosuit Overlay**), ergonomic mobile `L ↔ R` thumb pads, and **500-byte (25s @ 10Hz) holographic Ghost Replays** on global/server `0.01s` leaderboards.
- **Target Session Length**: `2–5` minutes per heat | **Server Capacity**: `8` players (AI Bot Backfill: `true`).

---

## 2. Core Loop, Game Modes & Meta Loop

For the five-mode roster, local Grand Prix pilot, retry eligibility and economy boundaries, see [Competition design (KO)](11_COMPETITION_DESIGN_KO.md). The original loop below predates the friendly cup. Only casual heats and completed friendly cups offer a rematch.

### 2.1 Core Loop (30 sec – 2 min)
1. **Trigger / Goal**: Helios Lobby auto-queues up to 8 lanes (instant AI Bot Backfill) → player selects mode (`CASUAL_HEAT`, `RANKED_TIMETRIAL`, or `KNOCKOUT_TOURNAMENT`) and 1 of 7 archetypes → `3-2-1-GO!` launch beside the **Helios Maglev Express**.
2. **Active Skill / Action**: Rhythmic alternating **Left ↔ Right** rapid inputs (`A/D` on PC, `136×136pt` dual thumb pads on Mobile with default jump suppressed) governed by delta-time quadratic-drag RENDA physics (`du/dt = -(1.1276 u² + 0.01465)`), protected by a multi-layer `AntiMacroDetector` (`[0.5s, 1.0s]` sliding window `<= 16 Hz`, interval std-dev `>= 4.0 ms` over `12` samples) and rewarded by **Rhythm Combo Drag Relief (up to `-12%` drag)**.
3. **Feedback / Juice**: Instant `62.5%` launch burst on `GO!`, distance-driven stride cadence (`0.4246 studs/step`), dynamic camera FOV (`70° → 88°`), **Overdrive shockwave & afterimage trail at 70% track**, `1.2s` brake-skid coast, finish-line camera flash, and **Near-Miss Verdict** screen with 1-tap **RETRY HEAT**.
4. **Immediate Reward**: Podium rank `1–8`, `Apex Coins` (participation + qualify + podium + PB), and `Apex Medals` for server/global records.

### 2.2 Ranked vs. Casual Archetype Balance Rules (Anti-P2W / Anti-Meta Lock-In)
Synced 1:1 with `configs/profiles/hyper_stride_v1.json -> archetypeBalanceRules`:
- **`RANKED_TIMETRIAL`** (`rankedNormalizeArchetypeStats: true`, `rankedDisableCasualPassives: true`, `rankedLagAssistEnabled: false`):
  - **ALL 7 archetypes run at exact `1.00×` base speed and `1.00×` base power** with zero casual passives and zero lag-assist catch-up, guaranteeing pure skill parity and zero P2W/meta lock-in on global leaderboards.
- **`CASUAL_HEAT` & `KNOCKOUT_TOURNAMENT`** (`casualPassivesEnabledModes`):
  - Archetype base stat flavors + distinct risk/reward **Casual Passives** apply for replay variety:
    1. **Vanguard** (*Steady Cadence*): +20% faster Rhythm Combo build / zero extra top-speed cap.
    2. **Zephyr** (*Tailwind Launch*): +8% `GO!` launch burst for 1.5s / +6% drag above 85% speed on cadence drop.
    3. **Pulse** (*Kinetic Surge*): +10% accel surge for 2.0s on 70% Overdrive / -3% `GO!` launch burst.
    4. **Aero** (*Slipstream Lock*): +15% Rhythm Combo drag relief efficiency / hard combo reset on mistimed double-tap.
    5. **Colossus** (*Juggernaut Inertia*): -14% quadratic speed decay & +12% strength power / -8% early accel (0–40%).
    6. **Flashpoint** (*Hyper Redline*): +6% casual sprint ceiling & 65% early Overdrive / +12% drag on pause & -10% strength.
    7. **Ironclad** (*Iron Finish*): +7% homestretch boost (last 20%) & +10% timing generosity / -4% mid-track cruise.

### 2.3 Meta Loop (Day 1 – Day 30 Retention)
- **Short-Term (10–30 min)**: Unlock all 7 clean-room archetypes using free `Apex Coins`, beat Medium/Hard/Very Hard qualifying tiers (`15.80s → 12.80s → 9.20s WR`), and race your own 500-byte (25s) Personal Best Ghost.
- **Mid-Term (1–7 days)**: Progress the 20-tier Apex Season Pass (cosmetics only), unlock Kinetic Core colorways, Overdrive sonic-cone skins, and podium victory emotes.
- **Long-Term (Endgame / Seasonal)**: 5-Day Multi-Event Championship rotation (Phase 6 adds `Ev01–Ev12`), Ranked Time Trial seasonal ladders, and Server Hype events.

---

## 3. Parameterized Progression & Economy Design
*(All numeric constants match `configs/profiles/hyper_stride_v1.json`.)*

| Currency / Resource | Sources (Inflow) | Sinks (Outflow) | Hard Cap / Anti-Inflation Guard |
| :--- | :--- | :--- | :--- |
| `soft_coin` (`Apex Coins`) | Participation (`+25`), Qualify (`+60`), Podium (`+120/+80/+50`), PB (`+75`), Daily Login, Quests | Archetype unlocks (100% free-earnable), Kinetic Core colorways, Overdrive trails, Emotes | Soft cap `10,000,000`; Server sanity cap `5,000/min` (`SanityValidator.luau`) |
| `prestige_token` (`Apex Medals`) | Server/Global Record (`+3`), Championship clears | Prestige Overdrive VFX, Golden Laurels, Ranked Season Banners | Soft cap `100,000`; Server sanity cap `50/min` |

### Core Mathematical Formulas (Delta-Time Normalized)
- **RENDA Speed Dynamics (`slice_01_turbo_sprint`)**:
  $$\frac{du}{dt} = -\left(1.1276 \cdot (1 - R_{\text{combo}}) \cdot u^2 + 0.01465\right), \qquad R_{\text{combo}} \in [0,\; 0.12]$$
  Valid alternating input ($\Delta t \ge 33.33\text{ ms}$, rate $\le 16\text{ Hz}$, $\sigma(\Delta t) \ge 4.0\text{ ms}$): $u \leftarrow \min(1, u + 0.05275)$; Simultaneous or anti-macro penalty (`0.25×`): $+0.01758$ (or `0.25×` impulse); Single repeat: $+0.00879$.
- **Track Integration (`100 m` / `357.14 studs`)**:
  $$\frac{dx_{\text{norm}}}{dt} = 0.141 \cdot \max(u, 0.25) \cdot M_{\text{lag}}(\text{gap}) \cdot M_{\text{archetype}}$$
- **Difficulty Scaling Curve**: Monotonically non-increasing 8-level qualifying targets per difficulty tier (e.g., `MEDIUM`: `15.8s → 12.8s`; `HARD`: `15.5s → 11.8s` with Lv8 normalized from original ROM's `12.8s` anomaly to `11.8s`; Default WR `9.20s`).

---

## 4. Vertical Slice & Phase 3C/3D Multi-Event MVP Scope
- **Included in Playable White-Box MVP (`Phase_3D_WhiteBox_Polish`)**:
  - 3 complete playable `IEventModule` events:
    1. `slice_01_turbo_sprint` (**100m Turbo Sprint vs. Maglev Express**)
    2. `ev01_aero_glider` (**Aero Glider Launch** — runway charge + oscillating launch angle + canyon glide)
    3. `ev02_tower_breaker` (**Tower Breaker** — zero-drag cumulative mash + Power Smash)
  - 3 launch 3D archetype rigs (`Vanguard`, `Zephyr`, `Colossus`) + all 7 functional Casual Passives (100% normalized `1.00×` in `RANKED_TIMETRIAL`)
  - Full server-authoritative `LOBBY -> COUNTDOWN -> GO_LAUNCH -> ACTIVE -> BRAKE_COAST -> JUDGING -> RESET` loop + 3-Event Knockout Cup (`8 -> 4 -> 2 -> Champion`)
  - PC + Mobile Dual Thumb Pads (SafeArea + jump suppression + live Cadence Sweet-Spot Guide) + Console HUD + AI Bot Backfill + 500-byte (25s @ 10Hz) Ghost Replay + 5-step `AnalyticsService` FTUE Funnel
- **Explicitly Deferred to Phase 6 (Do NOT build early)**:
  - Secondary events `ev03_tunnel_blaster` through `ev12_exhibition_dash` (modular `IEventModule` plugin architecture ready)
  - Clans / Clubs / Trading systems
