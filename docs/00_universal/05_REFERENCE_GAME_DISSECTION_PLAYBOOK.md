# Universal Reference Game Dissection & Clean-Room Analysis Playbook
**Document Tier**: Tier 1 (Immutable Universal Standard)
**Template Version**: 1.1.0
**Purpose**: Standard operating procedure for making **REA (`morluto/rea`)**, **MAME Lua Telemetry**, **60fps Video Frame Audits**, and **AI Agents (Antigravity)** systematically open, dissect, and extract clean-room game architectures, math formulas, state machines, and game-feel timings from existing games — WITHOUT hallucination, context collapse, or copyright infringement.

---

## 1. The Clean-Room Two-Room Firewall (Mandatory Legal & Technical Rule)
Never mix raw reference game files with your new Roblox codebase. Enforce a strict two-room boundary:

```text
[ROOM A: research_sandbox/ (Gitignored)]          [CLEAN-ROOM WALL]          [ROOM B: docs/ & src/ (Git Tracked)]
- Raw binaries, ROMs, APKs, PCK, HAR logs    ---> Extract abstract math, ---> 02_REFERENCE_GAME_DNA.json
- MAME Lua telemetry CSV logs                     state machines, timing      MECHANICS_SPEC.md
- 60fps gameplay clips & frame notes              curves & UX patterns        configs/profiles/*.json
- Temporary REA/Ghidra analysis notes             (ZERO code/art copied)      Fresh Luau code + Fresh 3D assets
```

### Legal Compliance Boundaries (Non-Negotiable)
1. **No DRM / Copy Protection / Anti-Cheat Bypass**: Never inspect, strip, or defeat DRM (Denuvo, SafeDisc, SteamStub, license checks) or online anti-cheat systems.
2. **No Verbatim Code or Asset Extraction**: Never copy decompiled source functions, proprietary strings, lore, trademarks, sprites, 3D meshes, or audio files into `src/` or `assets_raw/`.
3. **Abstract Mechanics Only**: Copyright protects expression (code, art, audio, names), NOT abstract game rules, mathematical curves, state-machine patterns, or UI responsiveness principles. Extract ONLY parameterized rules and math models.
4. **Own/Licensed Copies Only**: Only analyze games you lawfully own or open-source titles under verified permissive licenses (MIT, BSD, Apache-2.0).

---

## 2. Setting Up REA (`morluto/rea`) for Antigravity (Stage 1A ONLY)
REA acts as a local **Model Context Protocol (MCP)** bridge between Antigravity and specialized reverse-engineering engines, forcing **Evidence Provenance** (file digests, byte offsets, symbol tokens, and explicit `Unknowns`).

### 2.1 Installation & Preflight Checklist
1. **Node.js Version**: Install an **even LTS/supported version** — Node `22.x (>=22.23.4)`, `24.x (>=24.22.1)`, or `26.12.1+` (avoid odd Node versions like 23/25).
2. **Register REA MCP & Skills into Antigravity**:
   ```bash
   npx rea-agents setup
   # Or install CLI globally to inspect health:
   npm install --global rea-agents
   rea doctor --json
   ```
3. **Install Optional External Providers ONLY If Needed by Target Runtime**:
   - **Native PC/DOS/Console Binaries**: Ghidra `12.1+` (free, requires JDK `21+`) or IDA Pro / Hopper.
   - **Android APK**: Headless JADX + JDK.
   - **WebAssembly (`.wasm`)**: WABT `1.0.42+`.
   - **Arcade ROM Telemetry**: MAME (with built-in Lua scripting) + Python 3 (`numpy` / standard library).
   - **Video Frame Audits**: `ffmpeg` + Python 3.
4. **Stage Isolation**: Keep `roblox-studio` and `blender-assets` MCPs **DISABLED** while `rea-analyzer` is enabled during Stage 1A.

---

## 3. Runtime-Adaptive Dissection Matrix (How to Open & Analyze Each Game Type)

Never throw a full game directory at an AI and ask "reverse engineer everything." Select the exact protocol matching the target's runtime:

| Target Game Runtime | Best Dissection Track | Required Tools | What You Can Extract Cleanly | Critical Pitfalls to Avoid |
| :--- | :--- | :--- | :--- | :--- |
| **C# / .NET** (Unity Mono, MonoGame, XNA, Terraria/Stardew style) | **Track B: Scoped Static Inspection** | REA built-in `.NET` inspector (no execution needed) | Class hierarchy, stat/balance tables, combat & progression formulas, state machines | Obfuscated assemblies lose symbol names; never copy C# code verbatim |
| **Unity (IL2CPP)** | **Track B: Metadata + Seeded Native** | REA built-in `global-metadata.dat` decoder (v24–v39) -> Ghidra method seeds | Method signatures, struct layouts, specific physics/scoring formulas | Scenes, prefabs, shaders, and Animator graphs are NOT cleanly recovered from IL2CPP alone |
| **Godot (`.pck`)** | **Track B: Archive & Script Inspection** | REA built-in Godot PCK parser (v2/v3/v4) | Project structure, scene tree patterns, GDScript/C# gameplay rules, balance JSON/tres | Encrypted `.pck` or native C++ GDExtensions raise difficulty sharply |
| **Web / JS / Electron / WASM** (HTML5, RPG Maker MV/MZ, Browser MMOs) | **Track B: Static JS + HAR Surface** | REA built-in JS/Electron analyzer + offline HAR (`api-surface`) + WABT | Client state loop, HUD flow, local combat math, packet schemas | **Server-side MMO logic cannot be seen from client files** (only protocol shape) |
| **Legacy PC CD Games** (1990s–2000s DOS MZ / Win32 PE / DirectX) | **Track B + Track A Hybrid** | REA + Ghidra/IDA/Hopper (scoped to 5–15 functions max) + Frame Audit | Specific physics/AI/scoring formulas (e.g., ball bounce, bullet angles, economy curves) | Stripped symbols, custom compressed archive formats, old CD copy protection (do NOT bypass) |
| **Arcade ROMs / Retro Consoles** (MAME: 68000, Z80, SH-2, MIPS, NB-2, etc.) | **Track A (Primary): MAME Lua Telemetry + 60fps Frame Audit** *(Optional: Ghidra + Hardware Memory Map)* | `tools/mame_telemetry_logger.template.lua` + `tools/telemetry_curve_fitter.py` + `ffmpeg` | **Exact acceleration, gauge gain/decay, timer windows, hitstop frames, difficulty thresholds, round FSM** | **DO NOT dump raw ROM bytes into an LLM.** Arcade ROMs are raw hardware dumps with 2D tile/sprite chips — they contain NO modern scripts or 3D FBX models |

---

## 4. Step-by-Step Practical Workflows

### Workflow A: Arcade ROM / Retro Console Dissection (MAME Lua Telemetry + Curve Fitting)
*Best for Mach Breakers, Track & Field, Metal Slug, beat-'em-ups, racing, and classic arcade action games.*

1. **Identify 1 Focused Slice**: Pick ONE stage, event, or core mechanic (e.g., "100m Power Sprint + Jump Launch").
2. **Locate 3–5 Live RAM Variables**: Using MAME's built-in cheat/memory watch finder while playing manually, locate the RAM addresses for `speed`, `gauge`, `timer`, `position_x`, and `score`.
3. **Record Deterministic Frame Logs**:
   - Copy `tools/mame_telemetry_logger.template.lua` to `research_sandbox/run_logger.lua` and enter the target RAM addresses.
   - Launch MAME with `-autoboot_script research_sandbox/run_logger.lua <rom_short_name>` and play 3–5 controlled test runs (e.g., slow tapping, fast tapping, zero input decay test, early/perfect/late release).
   - Output: `research_sandbox/telemetry_<slice>.csv` (`frame, input_mask, speed, gauge, timer, score`).
4. **Fit Exact Mathematical Formulas via Python**:
   ```bash
   python3 tools/telemetry_curve_fitter.py \
     --csv research_sandbox/telemetry_<slice>.csv \
     --x-col frame \
     --y-col gauge \
     --mode decay_and_gain \
     --fps 60 \
     --out research_sandbox/fitted_formulas.json
   ```
5. **Convert to Clean-Room `GAME_DNA.json`**: Feed ONLY `fitted_formulas.json` + your gameplay notes to Antigravity (Skill `01-reference-game-dissector`) to emit `docs/10_project_blueprints/02_REFERENCE_GAME_DNA.json`, normalizing all 60fps constants into delta-time (`dt`) formulas suitable for Roblox.

### Workflow B: 60fps Video Frame-by-Frame Audit (Works for 100% of Games, Zero ROM/Binary Needed)
1. Capture or clip a clean 30–60 second 60fps gameplay clip of ONE mechanic into `research_sandbox/videos/<slice>.mp4`.
2. Extract timestamped keyframes for key events using `ffmpeg`:
   ```bash
   mkdir -p research_sandbox/frames_<slice>
   ffmpeg -i research_sandbox/videos/<slice>.mp4 -vf "fps=60,drawtext=text='%{n}':x=10:y=10:fontsize=24:fontcolor=yellow:box=1:boxcolor=black@0.6" research_sandbox/frames_<slice>/frame_%04d.png
   ```
3. Record key frame indices in `research_sandbox/frame_audit.csv`:
   - `telegraph_start_frame`, `input_press_frame`, `action_startup_frames`, `active_window_frames`, `hitstop_frames`, `recovery_frames`, `round_transition_sec`.
4. Antigravity converts frame intervals (`frames / 60.0 * 1000` ms) into `gameFeel` and `fsm` blocks in `02_REFERENCE_GAME_DNA.json`, tagging them `[MEASURED_VIDEO]`.

### Workflow C: Scoped REA Static Analysis (C# / Unity / Godot / Web / Legacy PC)
1. Place target artifact in `research_sandbox/raw_binaries/`.
2. Enable **ONLY** `rea-analyzer` MCP in Antigravity.
3. Restrict every prompt to **at most 1 subsystem and <= 15 functions per iteration** (e.g., "Inspect damage calculation and stamina regen formulas ONLY").
4. Require REA provenance fields (`file_digest`, `symbol_or_offset`, `confidence: measured | inferred`, `unknowns[]`) in every output.
5. After `02_REFERENCE_GAME_DNA.json` is audited by Brain (Gemini) and approved by Director, **DISABLE `rea-analyzer` MCP** before entering Stage 2 (Roblox implementation) to enforce clean-room isolation.

---

## 5. Ready-to-Use English Task Dispatch for Antigravity (Stage 1A Dissection)
```markdown
# TASK DISPATCH: TASK-010 — Clean-Room Reference Game DNA Extraction
- **Project**: `{{PROJECT_SLUG}}`
- **Phase / Stage Profile**: `Phase_1_Research` / `stage_1a_reference_dissection`
- **Active MCPs ONLY**: `["rea-analyzer"]` (Verify `roblox-studio` and `blender-assets` are OFF)
- **Authoritative Docs to Read First**:
  1. `docs/00_universal/01_AGENT_GOVERNANCE_AND_GATES.md`
  2. `docs/00_universal/05_REFERENCE_GAME_DISSECTION_PLAYBOOK.md`
  3. `PROJECT_MANIFEST.json`

## Parameters
- `SOURCE_GAME_NAME`: "{{REFERENCE_GAME_NAME}}"
- `RUNTIME_TYPE`: "{{RUNTIME_TYPE}}"  # dotnet_mono | unity_il2cpp | godot_pck | web_js | dos_win32 | arcade_rom | video_only
- `EVIDENCE_TRACK`: "{{EVIDENCE_TRACK}}"  # mame_lua_telemetry | frame_video_audit | rea_scoped_static
- `EVIDENCE_INPUT_PATH`: "research_sandbox/{{EVIDENCE_FILE_OR_DIR}}"
- `TARGET_SLICE`: "{{SINGLE_MECHANIC_OR_EVENT_NAME}}"

## Strict Boundaries
- **Allowed Outputs**: `docs/10_project_blueprints/02_REFERENCE_GAME_DNA.json`, `docs/10_project_blueprints/02_REFERENCE_MECHANICS_SPEC.md`
- **Forbidden**: Copying any proprietary code, ROM bytes, names, lore, or art/audio assets; inspecting DRM/anti-cheat; writing any `.luau` code yet.

## Required Deliverables & Gate [G-RESEARCH]
1. Run the appropriate track (`telemetry_curve_fitter.py`, frame-to-ms conversion, or scoped REA inspection <= 15 functions).
2. Populate all 6 Game DNA layers (`fsm`, `inputGrammar`, `mathModels` normalized to `dt`, `gameFeel`, `progressionCurve`, `robloxMultiplayerTranslationNotes`).
3. Tag every numeric parameter with `"confidence": "measured"` (with exact provenance) or `"inferred"` (awaiting Director sign-off).
4. Include an explicit `unknowns` array documenting anything not directly proven by evidence.
5. Return the standard Proof-of-Work Return Packet for Brain audit.
```
