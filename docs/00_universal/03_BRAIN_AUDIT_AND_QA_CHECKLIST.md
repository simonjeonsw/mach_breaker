# Brain (Gemini) Independent Audit & QA Gate Checklist
**Document Tier**: Tier 1 (Immutable Universal Standard)
**Template Version**: 1.1.0

---

## Audit Verdict States
- **`APPROVED`**: All required gates passed with verbatim evidence; authorized to advance.
- **`APPROVED_WITH_MINOR_FIX`**: Non-blocking cleanup logged in `01_HANDOFF_STATE.md`.
- **`REJECTED`**: Missing evidence, unverified claims, rule violation, or runtime error. Must fix and re-submit verbatim proof.

---

## Phase-by-Phase Audit Matrix

### Phase 0 — Bootstrap & Toolchain
- [ ] `PROJECT_MANIFEST.json` populated with zero unresolved `{{...}}` placeholders in active fields.
- [ ] `lune run tools/doctor` verbatim output confirms all pinned `rokit.toml` tools healthy.
- [ ] `.gitignore` verified to exclude `.env`, `dist/`, and `research_sandbox/raw_binaries/`.

### Phase 1A — Reference Game Dissection (If Applicable)
- [ ] Raw binaries/ROMs confined strictly to `research_sandbox/` (zero files copied into `src/` or `assets_raw/`).
- [ ] Every formula/timing value in `02_REFERENCE_GAME_DNA.json` tagged `[MEASURED]` (with REA digest, MAME CSV $R^2$, or video frame indices) or `[INFERRED]`.
- [ ] `## Unknowns & Unverified Assumptions` section explicitly populated (no fabricated certainty).
- [ ] Zero DRM, copy protection, or anti-cheat logic analyzed or bypassed.

### Phase 1B — Blueprint Freeze (Director Gate 1)
- [ ] `01_GDD_AND_ECONOMY.md` defines 1 Core Loop, 1 Meta Loop, Economy Sources & Sinks, and a tightly bounded Vertical Slice #1.
- [ ] `03_STYLE_BIBLE_AND_ASSET_CONTRACT.md` locks Hex palette, proportions, PBR rules, and stud scale.
- [ ] `04_NETWORK_AND_SECURITY_CONTRACT.md` specifies every RemoteEvent, strict types, rate limits, and server sanity checks.
- [ ] `configs/profiles/{{GAME_PROFILE_ID}}.json` validated with zero hardcoded constants planned for scripts.

### Phase 2 & 3 — Greybox Vertical Slice & Automated QA (Director Gate 2)
- [ ] `[G-STATIC]` `selene src/` + `stylua --check src/` verbatim output -> `0` errors.
- [ ] `[G-UNIT]` `lune run tests/lune/runner` verbatim output -> `100%` pass on `MathCore`, Economy, and Exploit/Fuzz tests.
- [ ] `[G-BUILD]` `rojo build` verbatim output -> exit code `0`.
- [ ] `[G-PLAYTEST]` Roblox Studio MCP Playtest Output log -> `0` runtime errors during full `LOBBY -> ACTIVE -> REWARD -> RESET` cycle.
- [ ] Mobile + PC dual controls verified without overlapping buttons.
- [ ] `docs/10_project_blueprints/06_ASSET_HANDOFF.json` populated with exact stud/meter bounding boxes, poly budgets, and Animation Event Markers.

### Phase 4 — AI Design, 3D Assets & Motion (Director Gate 3)
- [ ] 2D T-Pose turnaround sheets approved by Director BEFORE 3D generation.
- [ ] `[G-ASSET3D]` Blender JSON QA report confirms scale ±1%, `Apply Transforms`, exact `pivotRule`, tris <= budget (hard cap 20,000), watertight = PASS, texture <= budget.
- [ ] 4-angle turntable PNG visually approved by Director; asset published as Group Package in `ASSET Place`.
- [ ] `[G-MOTION]` Studio preview confirms `AnimationPriority`, seamless loop, zero extreme clipping, and 100% exact `requiredEventMarkers` spelling match with Luau bindings.

### Phase 5 & 6 — Integration, Optimization & Expansion
- [ ] `AssetRegistry.luau` switched to `mode = "production"` with zero broken AssetIds and intact hitboxes.
- [ ] `Asphalt` sync clean; client memory `<= 850 MB`, mobile FPS meets target, VFX quality toggle working.
- [ ] All regression tests pass 100% after each content expansion.

### Phase 7 & 8 — Release & LiveOps (Director Gate 4)
- [ ] `DEV -> STABLE` snapshot confirmed stripped of `PackageLink` instances.
- [ ] `[G-POLICY]` `PolicyService`, `TextService`, `SoftShutdown`, `AnalyticsService` funnel, and Experience Questionnaire verified `PASS`.
- [ ] Zero debug flags or admin backdoors left enabled for non-admin players.
- [ ] Explicit Director sign-off recorded before `STABLE -> PROD` promotion.
