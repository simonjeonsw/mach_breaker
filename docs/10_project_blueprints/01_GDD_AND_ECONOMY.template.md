# Game Design Document (GDD) & Economy Blueprint — {{GAME_DISPLAY_NAME}}
**Document Tier**: Tier 2 (Project Blueprint — Freeze Before Phase 2)
**Project Slug**: `{{PROJECT_SLUG}}` | **Profile ID**: `{{GAME_PROFILE_ID}}`
**Status**: `DRAFT` | `DIRECTOR_APPROVED`

---

## 1. High-Concept Pitch & Differentiation
- **One-Sentence Hook**: `TBD_PHASE_1`
- **Genre & Reference DNA**: `{{GENRE}}` (Reference inspiration: `{{OPTIONAL_REFERENCE_GAME_NAME_OR_NONE}}`, clean-room mechanics only)
- **Unique Roblox Viral Twist**: `TBD_PHASE_1`
- **Target Session Length**: `TBD_PHASE_1` minutes | **Server Capacity**: `8` players (AI Bot Backfill: `true`)

---

## 2. Core Loop & Meta Loop
### 2.1 Core Loop (30 sec – 3 min)
1. **Trigger / Goal**: `TBD_PHASE_1`
2. **Active Skill / Action**: `TBD_PHASE_1`
3. **Feedback / Juice**: `TBD_PHASE_1`
4. **Immediate Reward**: `TBD_PHASE_1`

### 2.2 Meta Loop (Day 1 – Day 30 Retention)
- **Short-Term (10–30 min)**: `TBD_PHASE_1`
- **Mid-Term (1–7 days)**: `TBD_PHASE_1`
- **Long-Term (Endgame / Seasonal)**: `TBD_PHASE_1`

---

## 3. Parameterized Progression & Economy Design
*(All numeric constants MUST match `configs/profiles/{{GAME_PROFILE_ID}}.json`.)*

| Currency / Resource | Sources (Inflow) | Sinks (Outflow) | Hard Cap / Anti-Inflation Guard |
| :--- | :--- | :--- | :--- |
| `soft_coin` | `TBD_PHASE_1` | `TBD_PHASE_1` | `TBD_PHASE_1` |
| `prestige_token` | `TBD_PHASE_1` | `TBD_PHASE_1` | `TBD_PHASE_1` |

### Core Mathematical Formulas (Delta-Time Normalized)
- **Progression / XP Curve**: `TBD_PHASE_1`
- **Combat / Scoring Formula**: `TBD_PHASE_1`
- **Difficulty Scaling Curve**: `TBD_PHASE_1`

---

## 4. Vertical Slice #1 Scope Lock (Phase 2–5 Strict Boundary)
- **Included in Vertical Slice #1**:
  - 1 complete playable stage/event/biome: `slice_01_primary`
  - 1–3 playable character archetypes
  - Full `LOBBY -> COUNTDOWN -> ACTIVE -> RESULT -> SAVE -> RESET` loop
  - PC + Mobile Touch input & HUD + AI Bot Backfill + Onboarding Funnel Analytics
- **Explicitly Deferred to Phase 6 (Do NOT build early)**:
  - Additional stages/events/biomes
  - Guilds / Clan wars / Complex trading houses
