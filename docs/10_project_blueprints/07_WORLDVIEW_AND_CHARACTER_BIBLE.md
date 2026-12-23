# Worldview, Visual Language & Character Bible — Hyper Stride: Apex Games
**Document Tier**: Tier 2 (Project Blueprint — Frozen Prior to Phase 4)  
**Project Slug**: `hyper-stride` | **Profile ID**: `hyper_stride_v1`  
**Clean-Room Status**: `100% ORIGINAL IP` (Zero third-party names, nations, lore, or visual likenesses carried over)

---

## 1. Worldview Premise — The Helios Orbital Athletics Ring (Year 2094)
In the late 21st century, conventional track-and-field limits were shattered by **Kinetic Core Technology** — wearable resonant capacitor harnesses that amplify human bio-rhythm into supersonic athletic feats. To host safe, spectacle-scale competitions without leveling city blocks, the International Kinetic Federation constructed the **Helios Orbital Ring**: a sunlit, sky-suspended mega-stadium hovering above the cloud deck, ringed by maglev rail loops, modular gravity arenas, and holographic crowd grandstands.

Every match in **Hyper Stride: Apex Games** is a live broadcast heat inside the Helios Ring. In **Event 00 (`Turbo Sprint`)**, 8 Kinetic Runners line up beside the stadium's flagship **Helios Maglev Express** on a 100-meter crimson elastomer runway suspended over bright azure clouds, racing to shatter the supersonic **Overdrive Barrier** at the 70-meter mark!

---

## 2. Signature Visual Language — The "Kinetic Core" Diegetic Gauge
Every athlete wears a sleek **Kinetic Core** (chest-and-spine energy conduit + heel thruster vents) that acts as an instant **diegetic speed meter** visible to both the player and spectators across the 8 lanes:
- **Stage 1 — Ignition (`u < 0.45`)**: Crisp **Apex Cobalt (`#0066FF`)** steady glow + light dust puffs on footstep markers.
- **Stage 2 — Rhythm Lock (`0.45 <= u < 0.70`)**: Shifts to **Solar Kinetic Gold (`#FFD000`)** with rhythmic pulse flashes synchronized to valid alternating `L ↔ R` taps.
- **Stage 3 — Overdrive Surge (`Track >= 70%` / `u >= 0.75`)**: Erupts into **Crimson-Gold Plasma (`#FF2E4C` + `#FFD000`)**, spawning a translucent `prop_overdrive_sonic_cone_vfx` shockwave ring and stylized speed-trail ribbons (`VFX Quality` scalable).

---

## 3. Dual Avatar Mode (Original R15 Archetypes + Player Roblox Avatar Overlay)
Roblox players love showing off their own avatar cosmetics while also enjoying iconic hero silhouettes. **Hyper Stride: Apex Games** supports BOTH cleanly:
1. **Apex Roster Mode (Default / Arcade Spectacle)**: Player equips one of the 7 bespoke stylized R15 Archetype rigs (`char_vanguard_r15`, `char_zephyr_r15`, `char_colossus_r15`, etc.), normalized strictly within `5.85–6.80 studs` (`r15Retargetable: true`, `hipHeightNormalization: "r15_auto_scale"`).
2. **My Avatar Exosuit Overlay Mode (Optional Lobby Toggle)**: Player races as their own Roblox R15 avatar, automatically fitted with a lightweight **Kinetic Core Harness Accessory** (chest node + ankle rings + trail attachment) colored to their selected archetype's palette, keeping the exact same hitbox and animation retargeting contract!

---

## 4. The 7 Playable Archetypes (Synced 1:1 with `hyper_stride_v1.json`)
*(In `RANKED_TIMETRIAL`, all 7 normalize to `1.00×` base speed/power with passives disabled. In `CASUAL_HEAT` and `KNOCKOUT_TOURNAMENT`, each archetype brings a clear risk/reward passive tradeoff.)*

| Slot | Display Name | Archetype ID | Height (Studs) | Silhouette & Outfit Accent | Casual Passive (Bonus / Tradeoff) | VS#1 Launch |
|---:|---|---|---:|---|---|---|
| 0 | **Vanguard** | `archetype_allrounder` | `6.20` | Classic heroic sprinter; Cobalt `#0066FF` & Ceramic White tech-suit, visor headband | **Steady Cadence**: +20% faster Rhythm Combo build & forgiving overlap / 0% extra top-speed cap | **YES (Starter)** |
| 1 | **Zephyr** | `archetype_agile_sprinter` | `5.85` | Sleek aerodynamic wind-jacket; Sky Cyan `#00D4FF` & White, swept twin aero-fins | **Tailwind Launch**: +8% `GO!` burst for 1.5s / +6% drag above 85% speed if cadence drops | **YES** |
| 2 | **Pulse** | `archetype_power_hybrid` | `6.35` | Athletic street-tech runner; Emerald `#00E676` & Graphite, heavy forearm capacitors | **Kinetic Surge**: +10% accel surge for 2.0s on 70% Overdrive / -3% initial `GO!` burst | Phase 6 Roster |
| 3 | **Aero** | `archetype_precision_dash` | `6.00` | Precision fencing-inspired sleek bodysuit; Pearl White & Violet `#8B5CF6` trim | **Slipstream Lock**: +15% Rhythm Combo drag relief efficiency / Mistimed double-tap hard-resets combo | Phase 6 Roster |
| 4 | **Colossus** | `archetype_heavy_titan` | `6.80` | Broad-shouldered powerhouse; Crimson `#FF2E4C` & Matte Titanium pauldrons, oversized piston boots | **Juggernaut Inertia**: -14% quadratic speed decay & +12% strength power / -8% early accel (0–40%) | **YES** |
| 5 | **Flashpoint** | `archetype_ultra_speed` | `5.85` | Ultralight cyber-courier frame; Solar Gold `#FFD000` & Obsidian, glowing heel blades | **Hyper Redline**: +6% casual sprint ceiling & early Overdrive at 65% / +12% drag on pause & -10% strength | Phase 6 Roster |
| 6 | **Ironclad** | `archetype_martial_power` | `6.45` | Structured martial-gi athletic armor; Burnt Orange `#FF6B00` & Charcoal, kinetic belt | **Iron Finish**: +7% homestretch boost (last 20%) & +10% timing generosity / -4% mid-track cruise | Phase 6 Roster |

---

## 5. Parameterized 2D Concept Turnaround Prompt Template (Gate 3 Prerequisite)
Use this exact prompt template when generating turnaround sheets into `assets_raw/concepts/` prior to Phase 4A 3D normalization:

```text
Orthographic character turnaround sheet showing FRONT, SIDE, and BACK views side-by-side in a strict neutral T-POSE.
Subject: {{ARCHETYPE_DISPLAY_NAME}}, stylized Neo-Arcade futuristic athletic runner for Roblox R15 ({{HEIGHT_STUDS}} studs heroic proportion, clean readable silhouette for mobile screens).
Outfit & Gear: {{OUTFIT_DESCRIPTION}}, wearing a sleek glowing Kinetic Core chest conduit and heel vents in {{PRIMARY_HEX}} and {{ACCENT_HEX}}, matte technical sportswear fabric with minimal metallic trim.
Style: Vibrant 3D-ready stylized game art concept, clean crisp lines, bold color blocking, zero photorealistic noise, zero floating loose capes or tangled straps.
Lighting & Background: Flat even studio lighting, zero dramatic shadows, solid neutral mid-gray background (#808080), full head-to-toe framing with feet planted flat on ground line.
```
