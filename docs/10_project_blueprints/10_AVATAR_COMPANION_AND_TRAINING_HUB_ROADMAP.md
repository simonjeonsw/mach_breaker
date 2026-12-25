# Avatar Ecosystem, Companion & Training Hub Roadmap — Hyper Stride: Apex Games
**Document Tier**: Tier 2 (Project Blueprint — Strategic Expansion Roadmap)  
**Project Slug**: `hyper-stride` | **Profile ID**: `hyper_stride_v1`  
**Status**: `APPROVED_ROADMAP` *(Phase 4B-1 implements Native R15 Racing, Hot-Swap Templates, Profile Schema v4, & Shared Lobby Training Corner; Phase 2 features scheduled post-core-launch)*

---

## 1. Strategic Architecture — Functionality-First & 100% Hot-Swappable

To ship fast with high player affinity and zero art-pipeline bottlenecks:
1. **Native Roblox R15 User Avatar First**: Human players default to racing as their **own Roblox R15 Avatar** (preserving their personal cosmetics, clothing, and identity) driven by smooth 60fps velocity-coupled R15 running animations.
2. **Instant Human vs. AI Clarity**: AI Bots / computer rivals spawn as stylized futuristic exosuit NPC models (`char_vanguard_r15`, `char_zephyr_r15`, `char_colossus_r15`) tagged `IsBot = true`, making human challengers immediately distinguishable from AI backfill.
3. **Zero-Rewrite Hot-Swap Asset Layer (`AssetTemplateResolver`)**: Every prop, arena kit, NPC, and optional character skin resolves first from `ServerStorage.AssetTemplates/<logicalKey>`, falling back cleanly to eye-comfortable stylized multi-part Roblox prototype models. Dropping higher-craft `.glb`/`.fbx` imports or Roblox Packages into `AssetTemplates` upgrades both `ActiveArena` and `DP_Showcase` with zero Luau rewrites.

---

## 2. Three-Mode Avatar Ecosystem (Profile `SchemaVersion = 4` Ready)

All three modes preserve identical lane hitboxes, `Y = 0` grounding (`EntityVisualAdapter.SetWorldPose`), and `+Z` forward orientation:

| Mode Key (`avatarDisplayMode` / Companion) | Availability | Visual Behavior | Gameplay Fairness (`RANKED_TIMETRIAL`) |
|---|---|---|---|
| **`NATIVE_AVATAR`** *(Default)* | Phase 4B-1 (Live) | Clones the player's own Roblox R15 Avatar into the race lane with a welded, eye-comfortable diegetic **`KineticCore` Waist/Foot Halo** (never recolors the player's own skin or clothing). Optional future futuristic visor accessories attach cleanly to `Head`. | 100% cosmetic; normalized `1.00x` physics. |
| **`CHARACTER_SKIN`** *(Optional Full-Body Morph)* | Schema Ready (Phase 4B-2 / Post-Launch) | Players who unlock and toggle full-body Apex Exosuit Skins (`Vanguard`, `Zephyr`, `Colossus`, Wave 2 roster) swap their lane model cleanly via `ServerStorage.AssetTemplates/<skinKey>` with dedicated `"KineticCore"` tint conduits. | 100% cosmetic visual swap; Ranked passives disabled. |
| **`MINI_COMPANION`** (`equippedCompanionId`) | Schema Ready (Future Retention Update) | A `~0.38×` scale **Mini-Avatar Companion** (miniature runner or hovering kinetic drone) that sprints or hovers alongside the player in `HeliosLobbyHub` and `CASUAL_HEAT` heats, mirroring hype emotes on Finish/Victory. | **100% cosmetic / zero P2W**; hidden or non-interfering in `RANKED_TIMETRIAL`. |

---

## 3. Two-Phase Training Hub Evolution (Zero-Boredom Retention Loop)

### Phase 1 — Shared **Apex Training Corner** in `HeliosLobbyHub` *(Implemented in TASK-043)*
Located in the South-West corner of `HeliosLobbyHub` (`X = -38, Z = -252`), spatially clear of all 3 Queue Gates and the West Warmup Pad so players always have playful tactile interactions while waiting for friends or heats:
1. **Hyper Treadmill Pad (`TrainingPad_Sprint`)**: Stepping on grants a snappy 2.0s athletic sprint burst (`WalkSpeed = 28`) and pulses a `"WARMUP: SPRINT RHYTHM READY!"` billboard cue.
2. **Kinetic Power Bag (`TrainingPad_Smash`)**: Interactive `ProximityPrompt` (`"Practice Power Smash [E]"`) triggers a crisp non-blinding shockwave ring + tactile impact feedback, rehearsing Event 02 timing.
3. **Aero Leap Pad (`TrainingPad_Glide`)**: Stepping on delivers a clean vertical athletic launch (`AssemblyLinearVelocity` upward `48 studs/s`, safely bounded inside the 14-stud perimeter void barriers) for fun airborne warmup.

### Phase 2 — **My Apex Gym** (Personal Customizable Training Room — *Future Update*)
An instanced or perimeter-plot personal athletic training studio accessible from `HeliosLobbyHub`:
- **Trophy & Record Showcase**: Automatically mounts earned **World Record Plaques**, **Knockout Champion Cups**, and Event Podium Medals on wall displays.
- **Futuristic Training Machines**: Placeable treadmills, power-smash monolith dummies, wind-tunnel glider simulators, and holographic pace-bot tracks.
- **Room Themes & Lighting Presets**: Daylight Orbital Ceramic, Sunset Track, and Cool Dusk Studio lighting profiles (all bounded by Eye-Comfort bloom caps).
- **Living Roster & Mini-Avatars**: Unlocked Character Skins and Mini-Avatar Companions autonomously jog, stretch, and spar inside the player's gym, giving cosmetic unlocks persistent daily-visit utility.

---

## 4. Eye-Comfort & Long-Session Retention Standards
1. **Anti-Eye-Strain Lighting & Bloom Caps**:
   - `BloomEffect.Intensity <= 0.18` (baseline `0.14`), `BloomEffect.Threshold >= 1.40` (baseline `1.45`), `BloomEffect.Size <= 16`.
   - Clean daytime Olympic lighting (`ClockTime = 11.0`, `Brightness = 2.1`, `Atmosphere.Density = 0.18`, `Atmosphere.Glare = 0.05`) prioritizing crisp silhouette contrast over blinding neon glare.
   - `VfxManager` peripheral speed lines stay soft (`0.58` High / `0.76` Medium) and Overdrive shockwaves stay translucent (`0.38` initial transparency) with full 4-tier `High | Medium | Low | Off` accessibility toggle.
2. **Retention Micro-Goals & Tactile Audio**:
   - Pair zero-boredom Lobby Training Corner stations with Daily Quests, Near-Miss Verdict callouts (`0.14s FROM QUALIFYING!`), and pitch-escalating alternating cadence audio across all 3 events.
