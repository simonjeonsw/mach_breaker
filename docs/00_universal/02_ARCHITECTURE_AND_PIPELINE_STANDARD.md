# Universal Roblox Architecture, Asset, Motion & Release Standard
**Document Tier**: Tier 1 (Immutable Universal Standard)
**Template Version**: 1.1.0

---

## 1. Partially-Managed Rojo Ownership Boundary
Prevent sync conflicts between AI code agents and 3D Studio assets by strictly partitioning ownership:

| Domain | Single Source of Truth | Sync Mechanism |
| :--- | :--- | :--- |
| All `.luau` scripts (`shared`, `server`, `client`) | Git Repository | Rojo (`default.project.json`) |
| Parameterized Game Profiles & Balance Tables | Git (`configs/profiles/*.json`) | Generated Luau modules in `src/shared/Profiles/` |
| 2D UI Images, Icons, Audio Files | Git (`assets_raw/ui`, `assets_raw/audio`) | `Asphalt` CLI -> `src/shared/Generated/Assets.luau` |
| 3D Meshes, PBR `SurfaceAppearance`, Rigs, Level Staging | Roblox Studio (`ASSET Place`) | Group-owned Roblox Packages (`AutoUpdate` in `Dev`, stripped in `Stable`/`Prod`) |

**Strict Rule**: NEVER attempt to hand-sculpt artistic 3D characters, bosses, or props via Luau `Instance.new("Part")` loops. Build Phase 2 using labeled greybox `Part` primitives registered in `src/shared/AssetRegistry.luau`, then switch `mode = "production"` in Phase 5 after approved Packages are published.

---

## 2. Server-Authoritative Multiplayer & Security Standard
1. **Compromised Client Assumption**: Assume attackers have full read/write access to client memory and `LocalScript` execution.
2. **Transport Split**:
   - `RemoteEvent`: State transitions, validated action commits, combat/scoring confirmation, purchases, trades, inventory mutations.
   - `UnreliableRemoteEvent`: High-frequency non-critical visual replication (gauges, cosmetic trails, interpolated positions).
3. **Mandatory Server Middleware (`src/server/Security/SanityValidator.luau`)**:
   - Validate payload types (reject `NaN`, `inf`, wrong types, oversized strings/tables).
   - Enforce per-player token-bucket rate limits.
   - Verify active game phase, cooldown elapsed, and spatial/distance bounds.
4. **Session-Locked Persistence (`src/server/Data/`)**:
   - Use session-locked storage (`ProfileStore` pattern); prohibit raw `DataStoreService:SetAsync()` calls in gameplay scripts.
   - Maintain `SchemaVersion: number` with pure, unit-tested forward migrations (`v1 -> v2 -> ...`).
   - Validate all item/currency grants against SSOT whitelists auto-derived from `configs/profiles/` so legitimate updates never trigger false-positive rollbacks.

---

## 3. Mobile-First Ergonomics & Performance Standard
1. **Unified Input (`src/client/Input/`)**: Map every logical action (`PRIMARY_ACTION`, `SECONDARY_ACTION`, `DASH`, `INTERACT`, `MENU`) simultaneously to PC Keyboard/Mouse, Mobile Touch thumb buttons (`ContextActionService` / responsive `ScreenGui`), and Gamepad.
2. **Viewport Safety**: Respect `ScreenInsets`; verify zero button overlap and full scroll reach across Desktop 16:9, Mobile Landscape (compact), and Mobile Portrait.
3. **Performance & Memory Budgets**:
   - Enable `StreamingEnabled` for large maps; pool frequently spawned VFX/projectiles.
   - Include a user-facing VFX quality setting (`High | Medium | Low | Off`).
   - Target `<= 850 MB` client memory on low-end mobile devices; frame time `<= 16.6ms` (desktop) / `<= 33.3ms` (low-end mobile).

---

## 4. AI 3D Modeling & Blender MCP Normalization Standard
Every 3D mesh (Roblox Cube 3D, external 3D AI generator, or custom Blender build) MUST pass `tools/blender_normalize_roblox.py` before Studio import:
1. **Scale**: Exact match to `ASSET_HANDOFF.json` using `1 Roblox Stud = 0.28 Meters`, followed by `Apply All Transforms`.
2. **Pivot/Origin**: Aligned strictly to `pivotRule` (`bottom_center`, `grip_handle`, `center_of_mass`, or `hinge_axis`).
3. **Topology & Watertightness**: Remove doubles, repair non-manifold edges, recalculate normals outside.
4. **Triangle & Texture Budgets**:
   - Hard Roblox cap: `<= 20,000` tris/mesh (Recommended: Props `1,500–4,000`, Characters `6,000–12,000`).
   - Single PBR `SurfaceAppearance` per `MeshPart`; textures `256–1024px` (up to `4096px` only for hero/terrain atlases).
5. **Export Format**: `.glb` (embedded PBR) or `.fbx` (`path_mode='COPY'`, `embed_textures=True`, `apply_scale_options='FBX_SCALE_UNITS'`, `add_leaf_bones=False` for rigged meshes).
6. **Visual Sign-Off**: Render a 4-angle turntable PNG into `assets_raw/previews/` for Human Director approval before Studio import.

---

## 5. Rigging & AI Motion (Animation) Standard
1. **Rigging**:
   - Humanoid avatars/NPCs: Neutral T-Pose mesh -> Studio **Avatar Auto-Setup (`Development Avatar` preset)** for standard R15 compatibility.
   - Non-humanoid creatures/bosses: Custom Blender Armature -> FBX -> `AnimationController` + `Animator`.
2. **Authoring Tracks**:
   - Standard locomotion: Retargeted R15 base animations polished in Studio.
   - Unique skills/boss patterns: **Studio Live Animation Capture** (clean <15s reference clip -> `Optimize Keyframes`) or **Motion Tools MCP** (with foot-clearance and loop-seam numeric QA).
3. **Priority & Event Marker Contract**:
   - Strict priority tiers: `Idle` < `Movement` < `Action` (basic attacks) < `Action2`–`Action4` (ultimates/hitstun).
   - Gameplay impact frames (`HitStart`, `HitEnd`, `VfxSpawn`, `SoundTrigger`, `Footstep`) MUST be authored as **Animation Event Markers** matching `ASSET_HANDOFF.json`.

---

## 6. 4-Place Release Architecture & Compliance Standard
Maintain four places under one Roblox Group:
1. **`ASSET Place`**: 3D import staging, PBR inspection, Group Package publishing.
2. **`DEV Place`**: Active Rojo sync + Studio MCP playtesting + AutoUpdate Packages.
3. **`STABLE Place`**: Pre-production immutable QA snapshot (all `PackageLink` instances stripped) published via Open Cloud (`rbxcloud`).
4. **`PROD Place`**: Live experience promoted strictly from a verified `STABLE` artifact with **Soft Shutdown** enabled.

**Mandatory Launch Compliance**:
- `PolicyService:GetPolicyInfoForPlayerAsync()` gating paid randomized rewards and trading.
- `TextService:FilterStringAsync()` wrapping all user-generated strings.
- Roblox Experience Questionnaire completed.
- `AnalyticsService` onboarding funnel events wired (`Join -> TutorialStart -> TutorialComplete -> FirstCoreAction -> FirstReward`).
- Localization Table + Translation Glossary active for all `supportedLocales`.
