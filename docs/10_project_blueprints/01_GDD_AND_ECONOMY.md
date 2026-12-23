# Game Design Document (GDD) & Economy Blueprint — Mach Breakers
**Document Tier**: Tier 2 (Project Blueprint — Freeze Before Phase 2)  
**Project Slug**: `mach-breakers` | **Profile ID**: `mach_breakers_v1`  
**Status**: `DRAFT` *(Awaiting Brain Audit & Human Director Gate 1 Sign-off)*

---

## 1. High-Concept Pitch & Differentiation
- **One-Sentence Hook**: Outrun a supersonic bullet train and smash impossible superhuman athletic world records in an explosive 8-player Neo-Arcade stadium party game!
- **Genre & Reference DNA**: Arcade Superhuman Athletics / Party Sports (Clean-room mechanics extracted from `Mach Breakers: Numan Athletics 2`, Namco NB-2, 1995 — see `02_REFERENCE_GAME_DNA.json`).
- **Unique Roblox Viral Twist**: Expands the classic 2–4P arcade cabinet sprint into an **8-lane live Roblox multiplayer stadium** with AI Bot Backfill, real-time **Mach Boost (70% sonic-boom aura + FOV warp)**, cross-platform ergonomic Left/Right thumb pads for mobile, and global/server **0.01-second photo-finish World Record boards**.
- **Target Session Length**: `2–5` minutes per tournament heat | **Server Capacity**: `8` players (AI Bot Backfill: `true`).

---

## 2. Core Loop & Meta Loop
### 2.1 Core Loop (30 sec – 2 min)
1. **Trigger / Goal**: Match lobby fills (up to 8 lanes, instant AI Bot Backfill) → players pick 1 of 7 superhuman archetypes → `3-2-1-GO!` launch beside a roaring bullet train.
2. **Active Skill / Action**: Rhythmic alternating **Left ↔ Right** rapid inputs (`A/D` on PC, oversized dual thumb pads on Mobile) governed by the extracted quadratic-drag RENDA physics (`du/dt = -1.1276 u² - 0.01465`) with a built-in `33.3 ms` alternating separation rule that rewards crisp rhythm over simultaneous button mashing or macros.
3. **Feedback / Juice**: Instant `62.5%` launch burst on `GO!`, distance-driven stride animation (`0.425 studs/step`), dynamic camera FOV (`70° → 88°`), **Mach Boost sonic shockwave & afterimage trail at 70% track**, finish-line camera flash, and `QUALIFIED / NEW WORLD RECORD / DISQUALIFIED` stadium fanfare.
4. **Immediate Reward**: Instant podium ranking, `Mach Coins` (participation + qualify + podium + PB bonus), and `Hyper Medals` for setting server/global records.

### 2.2 Meta Loop (Day 1 – Day 30 Retention)
- **Short-Term (10–30 min)**: Unlock all 7 clean-room athlete archetypes (`Vanguard`, `Zephyr`, `Pulse`, `Aero`, `Colossus`, `Flash`, `Ironclad`) and beat Medium/Hard/Very Hard qualifying tiers (`15.80s → 12.80s → 9.20s WR`).
- **Mid-Term (1–7 days)**: Unlock cosmetic Mach Boost aura trails, sonic boom colorways, victory poses, and daily time-trial quests.
- **Long-Term (Endgame / Seasonal)**: 5-Day Multi-Event Championship rotation (Phase 6 adds all 12+1 classic event archetypes), Ranked Time Trial leaderboards (lag-assist OFF), and seasonal stadium themes.

---

## 3. Parameterized Progression & Economy Design
*(All numeric constants are synced 1:1 with `configs/profiles/mach_breakers_v1.json`.)*

| Currency / Resource | Sources (Inflow) | Sinks (Outflow) | Hard Cap / Anti-Inflation Guard |
| :--- | :--- | :--- | :--- |
| `soft_coin` (`Mach Coins`) | Participation (`+25`), Qualify (`+60`), Podium (`+120/+80/+50`), PB (`+75`), Daily Login, Quests | Archetype unlocks, Mach Aura trails, Victory emotes, Stadium titles | Soft cap `10,000,000`; Server sanity cap `5,000/min` (`SanityValidator.luau`) |
| `prestige_token` (`Hyper Medals`) | Server/Global Record (`+3`), Championship Trophy clears | Prestige Aura skins, Golden Laurels, Ranked Season Badges | Soft cap `100,000`; Server sanity cap `50/min` |

### Core Mathematical Formulas (Delta-Time Normalized)
- **RENDA Speed Dynamics (`Ev 00: Turbo Sprint`)**:
  $$\frac{du}{dt} = -(1.1276\, u^2 + 0.01465), \quad u \in [0, 1]$$
  Valid alternating input ($\Delta t \ge 33.33\text{ ms}$, server cap $\le 16\text{ Hz}$): $u \leftarrow \min(1, u + 0.05275)$; Simultaneous or $< 33.33\text{ ms}$: $+0.01758$; Single repeat: $+0.00879$.
- **Track Integration (`100 m` / `357.14 studs`)**:
  $$\frac{dx_{\text{norm}}}{dt} = 0.13823 \cdot \max(u, 0.25) \cdot M_{\text{lag}}(\text{gap}) \cdot M_{\text{archetype}}$$
- **Difficulty Scaling Curve**: 8 progression tiers matching ROM Medium Qualifying thresholds (`15.80s → 15.00s → 14.20s → 13.50s → 12.80s`, Default WR `9.20s`).

---

## 4. Vertical Slice #1 Scope Lock (Phase 2–5 Strict Boundary)
- **Included in Vertical Slice #1**:
  - 1 complete playable event: `slice_01_turbo_sprint` (**100m Turbo Sprint vs. Bullet Train**)
  - 3 launch archetypes (`archetype_allrounder`, `archetype_agile_sprinter`, `archetype_heavy_titan`) — all 7 stat configs pre-loaded in `mach_breakers_v1.json`
  - Full server-authoritative `LOBBY -> COUNTDOWN -> GO_LAUNCH -> ACTIVE (Sprint + Mach Boost + Homestretch) -> FINISH_COAST -> JUDGING -> RESULT -> SAVE -> RESET` loop
  - PC (`A/D`) + Mobile Dual Thumb Pads + Console (`L1/R1`) HUD + AI Bot Backfill (`Kp=1.125, tau=0.267s`) + Onboarding Funnel Analytics
- **Explicitly Deferred to Phase 6 (Do NOT build early)**:
  - Secondary events `ev01_aero_glider` through `ev12_exhibition_dash` (configs & qualifying thresholds already staged in `mach_breakers_v1.json`)
  - Clans / Clubs / Trading systems
