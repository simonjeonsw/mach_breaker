# Universal Agent Governance & Mandatory Verification Gates
**Document Tier**: Tier 1 (Immutable Universal Standard)
**Template Version**: 1.1.0
**Effective Date**: 2026-12-22
**Precedence Rule**: Rules are append-only with dates. When two rules conflict, the later effective date takes precedence.

---

## 1. Multi-Agent Operating Model (Director / Brain / Hands)
1. **Human Director**: Final authority on creative direction, game feel ("fun check"), visual approvals (2D turnarounds & 3D turntables), paid resources, and `Stable -> Prod` live launches.
2. **Architect & QA Brain (Gemini)**: Owns Tier 1 standards, Tier 2 blueprint synthesis (GDD, Game DNA translation, Economy, Security), English Task Dispatches, and independent `APPROVED / REJECTED` auditing of verbatim agent proof.
3. **Execution Agent (Antigravity)**: Executes strictly scoped Task Dispatches using local CLI tools and stage-isolated MCP servers, returning verbatim tool evidence and maintaining Tier 3 live state documents.

---

## 2. Hard Ban on False Completion ("Zero-Evidence-No-Done")
The Execution Agent MUST NEVER claim any task, script, 3D model, animation, or release is "done", "fixed", or "working" without pasting **verbatim, unedited tool outputs** proving every required gate passed:

| Gate ID | Domain | Mandatory Verbatim Evidence | Pass Criterion |
| :--- | :--- | :--- | :--- |
| **G-RESEARCH** | Reference Dissection | REA evidence digest / MAME CSV summary / Frame table + `telemetry_curve_fitter.py` $R^2$ output | Every claim tagged `[MEASURED]` or `[INFERRED]`; zero proprietary code/assets copied |
| **G-STATIC** | Code Hygiene | `selene src/` + `stylua --check src/` + `luau-lsp analyze` | Exit code `0`, `0` errors |
| **G-UNIT** | Pure Logic | `lune run tests/lune/runner` (MathCore, Economy, Anti-Cheat fuzzing) | `100%` pass, exit code `0` |
| **G-BUILD** | Place Artifact | `rojo build default.project.json -o dist/build.rbxl` | Exit code `0`, fresh artifact |
| **G-PLAYTEST** | Live Runtime | Roblox Studio MCP automated Playtest Output log | `0` Lua runtime errors/warnings, confirmed state transitions |
| **G-ASSET3D** | 3D Mesh Quality | `blender_normalize_roblox.py` JSON QA report + 4-angle turntable PNG | Dimensions within ±1% of `ASSET_HANDOFF`, tris <= budget (cap 20k), Watertight = PASS, Origin = PASS |
| **G-MOTION** | Animation QA | Studio preview check + Animation Event Marker dump | Correct `AnimationPriority`, seamless loop (if looped), exact `requiredEventMarkers` match |
| **G-POLICY** | Safety & Policy | `PolicyService` + `TextService` + Secret scan audit | Paid RNG/trade gated, all user text filtered, zero hardcoded secrets |

If a required binary, MCP server, or Studio connection is missing or failing: **STOP immediately**, print the exact error, and NEVER fabricate workarounds or simulated logs.

---

## 3. Stage Isolation Protocol (Anti-Context-Bloat)
NEVER enable all MCP servers simultaneously. Follow `configs/stage-mcp-profiles.json`:
- **Stage 0 (Bootstrap) & 1B (Blueprint)**: Zero MCPs active; CLI & filesystem only.
- **Stage 1A (Reference Dissection)**: `rea-analyzer` MCP and local Python/MAME scripts ONLY (`roblox-studio` OFF, `blender-assets` OFF).
- **Stage 2 (Greybox Slice & QA)**: `roblox-studio` MCP + Rojo/Selene/StyLua/Lune ONLY (`rea-analyzer` OFF, `blender-assets` OFF).
- **Stage 3 (3D Modeling & Normalization)**: `blender-assets` MCP + Blender CLI ONLY (`roblox-studio` OFF).
- **Stage 4 (Motion & Integration)**: `roblox-studio` MCP + optional `motion-tools` MCP + `asphalt` (`blender-assets` OFF).
- **Stage 5 (Release & LiveOps)**: CI/CD (`rbxcloud` / Open Cloud) + verification scripts ONLY.

---

## 4. Parameterization, SSOT & Scope Discipline
1. **Zero Hardcoding**: All gameplay constants (speeds, timers, cooldowns, drop rates, prices, hitboxes, UI strings, AssetIds) live in `configs/profiles/{{GAME_PROFILE_ID}}.json` -> `src/shared/Profiles/`.
2. **Event-Driven Animation Timing**: Gameplay impact/VFX/SFX timing MUST subscribe to `track:GetMarkerReachedSignal("<MarkerName>")` — NEVER hardcoded `task.wait()` offsets.
3. **Token-Efficient Indexing**: Run `lune run tools/source_map_gen` after structural code changes and read `docs/20_live_ops_state/04_SOURCE_MAP_INDEX.json` before scanning large files.
4. **Scope Containment**: Modify ONLY files explicitly listed in the active Task Dispatch's `Allowed Paths`.

---

## 5. Legal, Clean-Room, Secrets & Budget Guardrails
1. **Clean-Room Firewall**: Raw reference binaries, ROMs, and temporary decompilation logs MUST stay strictly inside `research_sandbox/` (gitignored) and NEVER cross into `src/`, `assets_raw/`, or Git history.
2. **Zero DRM / Anti-Cheat Bypass**: Never inspect, bypass, or disable DRM, copy protection, license checks, or online anti-cheat systems.
3. **Zero Committed Secrets**: Open Cloud API keys, third-party AI keys, and webhooks live strictly in `.env` (gitignored) or CI/CD secrets.
4. **Paid Resource Confirmation**: Never trigger paid API calls, cloud plan upgrades, paid uploads, or ad spend without explicit Human Director approval.

## 6. Cross-agent continuity (effective 2026-12-26, owner request)

Every agent using this checkout must read AGENTS.md, docs/20_live_ops_state/00_PROJECT_COMPASS_KO.md and the CURRENT section of docs/20_live_ops_state/01_HANDOFF_STATE.md at session start. Reconcile these with the actual branch, working tree, target place and latest owner instructions. Preserve others' work.

Keep one active objective with explicit scope and acceptance criteria. Record important goal, design, plan and priority changes with date, reason and approval status in the compass as they occur. Record reproduction and verification evidence in the QA ledger. Keep proposals separate from decisions. Do not silently expand scope or mark untested work complete.

Before switching tasks, handing off or stopping, including on failure, refresh CURRENT with date, baseline, work and files changed, verification scope, remaining issues, next concrete step, and local/commit/remote status. Retain earlier evidence as history. Keep owner-facing summaries in Korean. Do not rely on chat memory, log secrets or infer permission to publish or push.

2026-12-26 owner clarification (supersedes earlier frequency instructions): batch meaningful changes, decisions and evidence into one compact checkpoint per milestone or requested handoff. No document churn for routine checks or individual edits. Keep the owner's long-term direction available across agents.
