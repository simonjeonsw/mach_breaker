# QA Verification Ledger — Mach Breakers
**Document Tier**: Tier 3 (Append-Only Verbatim Proof Log)

---

## Entry 001 — Phase 0 Bootstrap Toolchain Check (`2026-12-22 23:27 KST`)
**Command**: `lune run tools/doctor`  
**Verdict**: `PASS` (Exit code `0`, `0 failure(s)`)
```text
=== Universal Roblox Game Factory Doctor ===
[OK]   rojo       -> Rojo 7.4.4
[OK]   wally      -> wally 0.3.2
[OK]   lune       -> lune 0.8.9
[OK]   selene     -> selene 0.27.1
[OK]   stylua     -> stylua 2.0.2
[OK]   luau-lsp   -> 1.36.0
[OK]   asphalt    -> asphalt 0.9.0
[OK]   rbxcloud   -> rbxcloud 0.15.0

--- Governance & Blueprint Checks ---
[OK]   docs/00_universal/01_AGENT_GOVERNANCE_AND_GATES.md
[OK]   docs/00_universal/02_ARCHITECTURE_AND_PIPELINE_STANDARD.md
[OK]   docs/00_universal/03_BRAIN_AUDIT_AND_QA_CHECKLIST.md
[OK]   docs/00_universal/04_DISPATCH_AND_PROOF_PROTOCOL.md
[OK]   docs/00_universal/05_REFERENCE_GAME_DISSECTION_PLAYBOOK.md
[OK]   configs/stage-mcp-profiles.json
[OK]   PROJECT_MANIFEST.json present
[INFO] .env not found (optional until Phase 7 Open Cloud publish)

Doctor Finished: 0 failure(s).
```

---

## Entry 002 — Stage 1A Reference Game Dissection `[G-RESEARCH]` (`2026-12-22 23:26 KST`)
**Tools**: Python `3.12.10`, `capstone 5.0.7` (`CS_ARCH_M68K` / `CS_MODE_M68K_020`), `tools/telemetry_curve_fitter.py`  
**ROM Digests Verified**: `24/24` files (`machbrkrj` Japan MB1):
- `mb1_mpru.11d` (`524288 B`, CRC32 `fb1ff916`, SHA1 `e0ba96c1f26a60f87d8050e582e164d91e132183`)
- `mb1_mprl.11c` (`524288 B`, CRC32 `86cf0644`, SHA1 `07eeadda1d94c9be2f882edb6f2eb0b98292e500`)
- `mb1_dat0.20a` (`524288 B`, CRC32 `fb2e3cd1`, SHA1 `019b1d645a07619036522f42e0b9a537f39b6b93`)

**Verbatim `telemetry_curve_fitter.py` Output (`Ev 00: Maximum Speed` Free Decay, `COEFF=0x4D`)**:
```json
{
  "gate": "G-RESEARCH",
  "sourceCsv": "c:\\antigravity-ide\\roblox-game-factory\\Mach_Breakers\\research_sandbox\\telemetry_renda_decay_ev00.csv",
  "targetVariable": "key_speed_norm",
  "sampleCount": 240,
  "captureFps": 60.0,
  "durationSec": 3.9833,
  "stepRateSummary": {
    "maxPositiveRatePerSec": 0.0,
    "medianPositiveRatePerSec": 0.0,
    "maxNegativeRatePerSec": -1.1282,
    "medianNegativeRatePerSec": -0.1026,
    "minObservedValue": 0.1692,
    "maxObservedValue": 1.0
  },
  "bestFit": {
    "model": "exponential_dt",
    "expression": "y(t) = 0.739089 * exp(-0.407447 * t)",
    "amplitude": 0.739089,
    "ratePerSec": -0.407447,
    "rSquared": 0.925915
  },
  "confidence": "measured"
}
```
**Clean-Room Audit**: Verified ZERO copyrighted ROM bytes, sprites, audio samples, or proprietary character names exist inside `src/`, `assets_raw/`, or `configs/profiles/mach_breakers_v1.json`.
