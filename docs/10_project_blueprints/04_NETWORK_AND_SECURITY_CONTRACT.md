# Network Packet, Anti-Exploit & Policy Contract — Hyper Stride: Apex Games
**Document Tier**: Tier 2 (Project Blueprint — Frozen Prior to Phase 2)  
**Project Slug**: `hyper-stride` | **Profile ID**: `hyper_stride_v1`  
**SSOT Config Ref**: `configs/profiles/hyper_stride_v1.json`

---

## 1. Remote Transport Registry (Reliable vs. Unreliable Binary `buffer`)

All remotes live under `ReplicatedStorage.Remotes` and are typed strictly in `src/shared/Network/Remotes.luau`.

| Remote Name | Instance Type | Direction | Payload Schema (Strict Luau Types) | Rate Limit (`hyper_stride_v1`) | Server Authority & Validation Rules |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `MashPulse` | `RemoteEvent` | `C -> S` | `buffer` (6 bytes): `u8 laneActionMask` (`0x40=L, 0x10=R, 0x50=Both, 0x20=Center`), `u8 seqId`, `f32 clientElapsedSec` | `<= 20/sec` hard drop (`<= 16/sec` gameplay cap) | Phase MUST be `ACTIVE`; finite `clientElapsedSec`; monotonic `seqId`; passed through `AntiMacroDetector` before impulse integration |
| `ActionCommit` | `RemoteEvent` | `C -> S` | `{ actionId: string, payload: { [string]: number | string } }` | `<= 15/sec` | Used for archetype select, mode vote, queue ready, and timing actions; validates whitelist enum & cooldown |
| `PurchaseRequest` | `RemoteEvent` | `C -> S` | `{ catalogItemId: string, currencyId: "soft_coin" | "prestige_token" }` | `<= 2/sec` | Server looks up price from SSOT catalog; atomic balance check; never accepts client-supplied price |
| `StateSync` | `RemoteEvent` | `S -> C` | `{ phase: string, modeId: string, eventId: string, serverTime: number, countdownEnd: number, laneRoster: { LaneInfo } }` | On state transition | Authoritative server broadcast; drives Client FSM and HUD transitions |
| `VerdictSync` | `RemoteEvent` | `S -> C` | `{ laneResults: { LaneResult }, newWorldRecord: boolean, nearMissDeltaSec: number? }` | Once per heat | Authoritative finish time (`0.01s`), rank, reward grant receipt, and near-miss telemetry |
| `RaceSnapshot` | `UnreliableRemoteEvent` | `S -> C` | **32-byte packed `buffer`** (see Section 2) | `20 Hz` (`50 ms` tick) | Read-only cosmetic/interpolation snapshot for all 8 lanes + Maglev Express rival; never mutates saved state |

---

## 2. 20Hz 32-Byte Packed `buffer` Schema (`RaceSnapshot`)

To keep network egress well below `12 KB/s` per client in 8-lane heats on mobile LTE, `RaceSnapshot` packs all 8 lanes plus header into a fixed **32-byte Luau `buffer`** (`buffer.create(32)`):

| Byte Offset | Size | Luau `buffer` Type | Field | Quantization & Range |
|---:|---:|---|---|---|
| `0` | `2 B` | `u16` | `serverTickMs` | Wrapping race elapsed milliseconds (`0..65535 ms`) |
| `2` | `2 B` | `u16` | `maglevPosQ16` | Maglev Express normalized track position (`0..65535` → `0.0000..1.0000`) |
| `4` | `1 B` | `u8` | `overdriveBitmask` | 8-bit mask: bit `i` = `1` if Lane `i+1` is in Overdrive (`>= 70%`) |
| `5` | `1 B` | `u8` | `finishedBitmask` | 8-bit mask: bit `i` = `1` if Lane `i+1` crossed finish line |
| `6` | `2 B` | `u16` | `reservedFlags` | Bit `0..3`: active phase sub-id; Bit `4..15`: reserved |
| `8..31` | `24 B` | `8 × 3 B` | `laneState[0..7]` | Per lane (3 bytes): `u16 posQ16` (`0..65535` → `0.0..1.0` track, `~0.0015 m` precision!) + `u8 speedQ8` (`0..255` → `u ∈ [0, 1]`) |

- **Total Packet Size**: `8 + (8 × 3) = 32 bytes` (`640 B/s` raw payload at `20 Hz` per player!).
- Client interpolates local lane immediately via client-predicted RENDA physics and reconciles smoothly against `laneState[localLane]` (`lerp` threshold `< 0.015` track norm; snap if `>= 0.05`).

---

## 3. Server-Authoritative Threat Model & `AntiMacroDetector` Spec (45Hz Aliasing Fix)

### Why a Naive 2-Frame Check Fails
The reference 60Hz arcade engine downgraded alternating presses separated by `< 33.33 ms` (`2 frames`). However, on modern PCs, a **45 Hz (`22.22 ms` period) auto-clicker macro** aliases against discrete 60Hz ticks or stays constant-period with near-zero human variance, bypassing naive frame-gap checks while sustaining unnatural velocity.

### Multi-Layer Server `AntiMacroDetector` (`configs/profiles/hyper_stride_v1.json`)
All checks run server-side using **server receipt timestamps** (`os.clock()`, NEVER trusting client wall-clock):

1. **Layer 1 — Hard Transport Rate Limiter (`SanityValidator.luau`)**:
   - Token bucket `MashPulse <= 20/sec` (`remoteRateLimitsPerSec.MashPulse`). Excess packets dropped silently.
2. **Layer 2 — Minimum Alternating Separation Gate**:
   - Alternating `L ↔ R` presses with `dt_since < 33.33 ms` (`minAlternatingSeparationMs`) are immediately downgraded to `simultaneousPressPenaltyMult = 0.25`.
3. **Layer 3 — Dual Sliding-Window Frequency Ceiling (`antiMacroSlidingWindowSec = [0.5, 1.0]`)**:
   - Server tracks valid input count in BOTH a `0.5s` burst window (`<= 8` pulses) and a `1.0s` sustained window (`<= 16` pulses, `antiMacroMaxInputsPerSec = 16`).
   - Exceeding either window applies `antiMacroPenaltyMult = 0.25` to impulse gain for the remainder of the window and flags the run ineligible for Global Leaderboards (`rankedValid = false`).
4. **Layer 4 — Inter-Press Interval Entropy Guard (`antiMacroMinIntervalStdDevMs = 4.0`, `antiMacroEntropySampleSize = 12`)**:
   - Server maintains a circular buffer of the last `12` inter-press intervals $\Delta t_1 \dots \Delta t_{12}$ (in milliseconds).
   - Once `12` samples are collected, compute sample standard deviation $\sigma(\Delta t)$.
   - Human fingers tapping at `10–16 Hz` exhibit natural neuromuscular jitter ($\sigma \approx 8\text{–}25\text{ ms}$). Software macros exhibit $\sigma < 2.0\text{ ms}$.
   - If $\sigma(\Delta t) < 4.0\text{ ms}$ while rate `> 9 Hz`: apply `antiMacroPenaltyMult = 0.25`, suppress Rhythm Combo, and log an audit telemetry counter (never kick/ban on a single trigger to avoid false positives; simply neutralize the exploit mathematically).
5. **Positive Counter-Incentive — Rhythm Combo Drag Relief (`rhythmComboDragReliefMaxPct = 12`)**:
   - Clean, organic alternating presses ($\Delta t \ge 33.33\text{ ms}$, rate $\le 16\text{ Hz}$, $\sigma \ge 4.0\text{ ms}$) build a Rhythm Combo (`0..12` stacks), reducing quadratic drag `K_quad` by up to **`12%`** — rewarding skillful human cadence over brute-force spam!

### Threat Matrix
| Threat Vector | Server Mitigation |
|---|---|
| Client CFrame / WalkSpeed teleport | Server owns kinematic position `pos_norm` completely; client avatar CFrame is driven from server-validated track progress; Roblox `Humanoid.WalkSpeed` is locked (`0`) during heats |
| `clientElapsedSec` timestamp forgery | `AntiMacroDetector` and finish clock use authoritative `os.clock()` on server; `clientElapsedSec` is used solely for jitter-buffer ordering within `±150 ms` clamp |
| Infinite currency / fake reward RPC | Zero client-callable currency grant remotes; `SanityValidator` enforces `5,000 Apex Coins/min` and `50 Apex Medals/min` sanity caps + whitelisted source IDs |
| NaN / `inf` / negative payload injection | `SanityValidator.IsFiniteNumber()` rejects any non-finite or out-of-range numeric field before state mutation |

---

## 4. Persistence (`ProfileStore`) & Roblox Policy Compliance Matrix
- **DataStore Prefix**: `hyper-stride_profile_v1` | **`SchemaVersion`**: `1` (full schema in `08_TECHNICAL_DESIGN_DOC.md`).
- **Session Locking**: Mandatory via `ProfileStore` to prevent item/currency duplication across server hops.
- **PolicyService Gates (`enforcePolicyService = true`)**:
  - `PolicyService:GetPolicyInfoForPlayerAsync(player)` cached per session on join.
  - `ArePaidRandomItemsRestricted == true` → hide/disable any randomized Robux crate UI; expose direct-purchase cosmetic equivalents only.
  - `IsPaidItemTradingAllowed == false` → trading disabled globally in VS#1 (and gated if added post-launch).
- **TextService Filtering (`enforceTextFiltering = true`)**: Any custom 3-character arcade leaderboard tag or club banner passes through `TextService:FilterStringAsync()` before save or broadcast; non-compliant tags fall back to default Roblox `@Username` / `APX`.
