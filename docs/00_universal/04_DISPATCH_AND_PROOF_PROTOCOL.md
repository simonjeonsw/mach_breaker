# Brain-to-Agent Task Dispatch & Proof-of-Work Return Protocol
**Document Tier**: Tier 1 (Immutable Universal Standard)
**Template Version**: 1.1.0

---

## 1. Standard Task Dispatch Envelope (Brain -> Antigravity)
```markdown
# TASK DISPATCH: {{TASK_ID}} — {{TASK_TITLE}}
- **Project**: `{{PROJECT_SLUG}}` (`{{GAME_PROFILE_ID}}`)
- **Phase / Stage Profile**: `{{PHASE_NAME}}` / `{{STAGE_PROFILE_ID}}`
- **Active MCPs ONLY**: `[{{ENABLED_MCPS}}]` (Verify `[{{DISABLED_MCPS}}]` are OFF)
- **Authoritative Docs to Read First**:
  1. `docs/00_universal/01_AGENT_GOVERNANCE_AND_GATES.md`
  2. `docs/20_live_ops_state/01_HANDOFF_STATE.md`
  3. `{{ADDITIONAL_SPEC_PATHS}}`

## Objective
{{SINGLE_SCOPED_OBJECTIVE}}

## Strict Scope Boundaries
- **Allowed Paths**: `[{{ALLOWED_PATHS}}]`
- **Forbidden Paths**: `[{{FORBIDDEN_PATHS}}]`

## Acceptance Criteria & Required Gates
- [ ] {{CRITERION_1}}
- [ ] {{CRITERION_2}}
- [ ] Execute & paste verbatim outputs for: `[{{REQUIRED_GATES}}]`

## Return Format Requirement
End strictly with the **Proof-of-Work Return Packet** defined in `docs/00_universal/04_DISPATCH_AND_PROOF_PROTOCOL.md`. Update `01_HANDOFF_STATE.md` and `04_SOURCE_MAP_INDEX.json` upon passing all gates.
```

---

## 2. Standard Proof-of-Work Return Packet (Antigravity -> Brain)
```markdown
# PROOF-OF-WORK REPORT: {{TASK_ID}}
- **Status Claim**: `READY_FOR_BRAIN_AUDIT` | `BLOCKED_MISSING_PREREQ` | `FAILED_GATE`
- **Active MCPs Used**: `[...]`
- **Files Created / Modified**:
  - `path/to/file` — purpose
- **Schema / Contract Changes**: `None` | exact summary

## Verbatim Gate Evidence
### [G-RESEARCH / G-STATIC / G-UNIT / G-BUILD / G-PLAYTEST / G-ASSET3D / G-MOTION / G-POLICY]
```text
<paste exact raw stdout/stderr, exit codes, Studio logs, or JSON reports>
```

## Unknowns, Risks & Handoff Verification
- Unresolved items requiring Brain/Director decision: ...
- Updated `01_HANDOFF_STATE.md`? `YES / NO`
- Updated `04_SOURCE_MAP_INDEX.json`? `YES / NO`
```
