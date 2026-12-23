---
name: 02-game-dna-to-roblox-architect
description: Translates approved Reference Game DNA or original GDD concepts into an exploit-resistant, mobile-first, data-driven Roblox Studio architecture (Rojo map, Network Contract, ProfileStore schema, and parameterized GAME_PROFILE.json).
---

# Game DNA -> Roblox Architecture Translator (Stage 1B)

## Active Stage Profile
`stage_1b_blueprint_design` (All MCP servers OFF).

## Execution Steps
1. Read `02_REFERENCE_GAME_DNA.json` (if present), `01_GDD_AND_ECONOMY.md`, and `02_ARCHITECTURE_AND_PIPELINE_STANDARD.md`.
2. Define exact Server-Authoritative vs. Client-Predicted boundaries in `04_NETWORK_AND_SECURITY_CONTRACT.md` (separating `RemoteEvent` vs. `UnreliableRemoteEvent`, strict payload schemas, rate limits, and `PolicyService` gates).
3. Translate all abstract inputs into dual PC + Mobile Touch ergonomic bindings.
4. Determine custom physics (`LinearVelocity` / `AlignOrientation` / `Shapecast`) vs. default `Humanoid` based on arcade precision needs.
5. Populate `configs/profiles/{{GAME_PROFILE_ID}}.json` with zero hardcoded logic constants.
6. Lock Vertical Slice #1 (1 stage/event/biome end-to-end) and pause for Brain Audit + Director Gate 1 approval.
