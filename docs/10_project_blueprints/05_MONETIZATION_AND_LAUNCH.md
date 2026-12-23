# Monetization, Analytics Telemetry & Micro Soft-Launch Plan — Hyper Stride: Apex Games
**Document Tier**: Tier 2 (Project Blueprint — Frozen Prior to Phase 2)  
**Project Slug**: `hyper-stride` | **Profile ID**: `hyper_stride_v1`  
**SSOT Config Ref**: `configs/profiles/hyper_stride_v1.json`

---

## 1. Ethical Monetization Matrix (Strict Zero-P2W Design)

> [!IMPORTANT]
> **Zero-P2W Guardrail (Non-Negotiable)**:
> 1. **ZERO purchasable speed, acceleration, drag-reduction, or timing-window boosts** may ever exist in `GamePasses`, `DeveloperProducts`, or `SeasonPass`.
> 2. **`RANKED_TIMETRIAL`** enforces `rankedNormalizeArchetypeStats: true` (`1.00×` base speed/power across all 7 archetypes, casual passives OFF).
> 3. Every playable archetype (`Vanguard`, `Zephyr`, `Pulse`, `Aero`, `Colossus`, `Flashpoint`, `Ironclad`) is **100% unlockable via free `Apex Coins`** earned from normal play.

### 1.1 GamePasses (Permanent Cosmetic & Convenience Value)
| Pass Key | Display Name | Target Price (Robux) | Value Granted (Zero-P2W) |
|---|---|---:|---|
| `gp_apex_vip` | **Apex VIP Stadium Pass** | `299 R$` | Gold `[VIP]` lobby nameplate, `+25%` `Apex Coins` match earn boost (soft cosmetic currency only), exclusive `Solar Flare` Overdrive aura, private practice lane access |
| `gp_exosuit_wardrobe` | **Kinetic Wardrobe Pack** | `199 R$` | Unlocks custom Kinetic Core colorways (Neon Cyan, Plasma Magenta, Championship Gold) on Dual Player-Avatar Overlay mode |
| `gp_replay_studio` | **Ghost & Emote Pro Pack** | `149 R$` | Increases saved Personal Ghost Replay slots (`1 -> 5`), unlocks 4 podium victory emotes & finish-line photo frames |

### 1.2 Developer Products (Repeatable Non-P2W & Social)
| Product Key | Display Name | Target Price (Robux) | Effect |
|---|---|---:|---|
| `dp_stadium_hype` | **Server Hype Fireworks (15 min)** | `49 R$` | Triggers stadium-wide celebration fireworks, custom BGM track, and `+20% Apex Coins` bonus for ALL 8 players in the server |
| `dp_coins_small` | **Apex Coin Pouch (1,000)** | `79 R$` | Grants `1,000 Apex Coins` (cosmetic shop / faster archetype cosmetic unlock; checked against `SanityValidator` whitelist) |
| `dp_coins_mega` | **Apex Coin Vault (5,000)** | `299 R$` | Grants `5,000 Apex Coins` |
| `dp_season_tier_skip` | **Season Tier Skip (+1 Tier)** | `59 R$` | Advances 1 cosmetic tier in Apex Season Pass |

### 1.3 Apex Season Pass (Free Track + Premium Cosmetic Track — `399 R$`)
- **20 Tiers per 30-day Season**, progressed via daily/weekly athletic challenges (e.g., "Trigger Overdrive 5 times", "Qualify 3 Heats in a row", "Beat a Personal Best").
- **Free Track**: `Apex Coins`, starter trails, title badges, 1 seasonal emote.
- **Premium Track**: Exclusive Overdrive sonic-cone VFX skins, Maglev Express livery themes (client-side), victory animations, and `Apex Medals` vanity banners.

---

## 2. PolicyService & TextService Compliance Branching
- **`PolicyService.ArePaidRandomItemsRestricted`**:
  - Evaluated on player join and cached in `PlayerPolicyCache`.
  - **Default Strategy**: All Robux purchases in VS#1 are **100% deterministic direct purchases** (zero paid loot boxes). If cosmetic capsules using free `Apex Coins` or future paid bundles are introduced, any `ArePaidRandomItemsRestricted == true` player automatically sees a direct-buy storefront with exact item preview and zero RNG rolls.
- **`PolicyService.IsPaidItemTradingAllowed`**: Trade UI remains hidden/disabled (`false` in VS#1).
- **`TextService:FilterStringAsync()`**: Mandatory on any user-entered arcade leaderboard 3-letter callsign or lobby chat/callout.

---

## 3. AnalyticsService 5-Step FTUE Onboarding Funnel (Mandatory Before Soft Launch)
Using `AnalyticsService:LogOnboardingFunnelStepEvent(player, stepNumber, stepName)`:

| Step | Event Key | Exact Trigger Condition | Target Conversion |
|---:|---|---|---:|
| `1` | `Step_1_Joined` | Character spawned in Helios Lobby Hub, `ProfileStore` loaded, SafeArea HUD mounted | `100%` |
| `2` | `Step_2_TutorialStarted` | Player enters starting lane (auto-queued within `8s` or manual tap) and receives first `L ↔ R` thumb/key prompt | `>= 85%` |
| `3` | `Step_3_FirstCoreAction` | Player completes `>= 5` valid alternating `L ↔ R` impulses during `ACTIVE` phase (`slice_01_turbo_sprint`) | `>= 75%` |
| `4` | `Step_4_FirstMatchComplete` | Player crosses `100m` finish line, views Near-Miss/Verdict screen, and receives first `Apex Coins` grant | `>= 65%` |
| `5` | `Step_5_FirstMetaPurchaseOrReplay` | Player either taps **RETRY HEAT** for Round 2 OR opens Wardrobe/Archetype shop and equips/purchases first item | `>= 45%` |

---

## 4. Micro Soft-Launch, QPTR Thumbnail & Soft Shutdown Checklist
### 4.1 QPTR (Qualified Play-Through Rate) & Thumbnail A/B Plan
- Launch polished **Vertical Slice #1 (`slice_01_turbo_sprint`)** to `PROD` early with AI Bot Backfill (`8` full lanes even at 1 concurrent player).
- Prepare **4 high-contrast 3D thumbnails** (`1920×1080`) + **2 square icons** (`512×512`) for Creator Hub CTR testing:
  1. **Hero Shot A**: Athlete in mid-Overdrive (`#FFD000` sonic cone) neck-and-neck with gleaming Maglev Express train, bold speed lines.
  2. **Hero Shot B**: Low-angle starting-block crouch (`3-2-1-GO!`) with 8 glowing stadium lanes stretching into orbital sky.
  3. **Hero Shot C**: Photo-finish tape snap with `9.18s NEW RECORD!` holographic banner.
  4. **Hero Shot D**: 3 launch archetypes (`Vanguard`, `Zephyr`, `Colossus`) striking podium poses with Kinetic Cores glowing.
- **Go / No-Go Gates before Phase 6 (Events 01–12 expansion)**:
  - Thumbnail CTR `>= 3.0%` | Funnel `Step 1 -> Step 4 >= 60%` | Avg Session `>= 7.5 min` | D1 Retention `>= 18%`.

### 4.2 Zero-Downtime Soft Shutdown Protocol
- Register `game:BindToClose()` Soft Shutdown handler (`SoftShutdownService.luau`):
  1. On live publish/update, freeze new match starts and flush all `ProfileStore` sessions cleanly.
  2. Reserve a temporary holding server via `TeleportService:ReserveServer()`, display `"UPDATING STADIUM — RETURNING IN 10s"` banner, and teleport all players smoothly without data loss.
  3. Holding server automatically teleports players back into fresh updated `PROD` servers once live.
