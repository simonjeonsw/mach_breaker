# Universal Roblox Game Factory Template (Multi-Agent OS)

**Mach_Breakers 작업 시작** · [공통 지침](AGENTS.md) · [게임 목표와 제작 순서](docs/20_live_ops_state/00_PROJECT_COMPASS_KO.md) · [최신 인수인계](docs/20_live_ops_state/01_HANDOFF_STATE.md) · [게임 평가서](docs/20_live_ops_state/05_GAMEPLAY_REVIEW_KO.md)

All agents should follow AGENTS.md and the current handoff. The template overview below is background, not the active work queue.

A reusable, completely parameterized master template for researching reference games (clean-room), designing systems, engineering Roblox Studio games via **Google Antigravity + Roblox Studio MCP + Rojo**, normalizing AI 3D assets via **Blender MCP**, directing animations via **Animation Event Markers**, and deploying via **Open Cloud CI/CD**.

## Role Division (Brain vs. Hands)
- **Human Director**: Creative vision, fun judgment, 4 approval gates (Blueprint/Style Bible, Greybox Fun Check, 2D/3D Visual Sign-off, Stable->Prod Release).
- **Architect & QA Brain (Gemini)**: Documentation SSOT, game/economy/network design, English Task Dispatches, independent `APPROVED / REJECTED` auditing of verbatim Agent proof.
- **Execution Agent (Antigravity)**: Local CLI execution, Luau coding, linting, Lune tests, Studio MCP Playtesting, Blender MCP normalization, and CI/CD publishing.

## Quick Start for Any New Game
1. Clone or click **Use this template** to create a new repository `game-<slug>`.
2. Copy `PROJECT_MANIFEST.template.json` to `PROJECT_MANIFEST.json` and fill in your new game's parameters.
3. Run the automated bootstrap script:
   ```bash
   python3 tools/bootstrap_project.py --manifest PROJECT_MANIFEST.json
   ```
4. Install pinned Roblox CLI tools via Rokit:
   ```bash
   rokit install
   lune run tools/doctor
   ```
5. Follow `docs/00_universal/01_AGENT_GOVERNANCE_AND_GATES.md` and `configs/stage-mcp-profiles.json` to enable **ONLY** the MCP servers needed for the active phase.
6. If researching an existing reference game first, read `docs/00_universal/05_REFERENCE_GAME_DISSECTION_PLAYBOOK.md` and keep all raw binaries/ROMs strictly inside `research_sandbox/` (gitignored).

## Documentation Architecture (3-Tier SSOT)
- `docs/00_universal/` (**Tier 1**): Immutable cross-project standards, QA checklists, REA/Telemetry dissection playbook, and Brain<->Agent communication protocols.
- `docs/10_project_blueprints/` (**Tier 2**): Game-specific GDD, clean-room Reference Game DNA, Style Bible, Asset Handoff Contract, Network/Security Contract, and Launch Plan.
- `docs/20_live_ops_state/` (**Tier 3**): Live session handoff state, verbatim QA verification ledger, changelog, ADRs, and auto-generated `04_SOURCE_MAP_INDEX.json`.
