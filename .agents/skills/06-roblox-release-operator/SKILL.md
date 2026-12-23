---
name: 06-roblox-release-operator
description: Executes 4-Place Roblox release gates (PolicyService, TextService, AnalyticsService funnel, PackageLink stripping for Stable snapshot, Open Cloud rbxcloud publish, SoftShutdown, and Changelog updates).
---

# Roblox Release & LiveOps Operator (Stage 5)

## Active Stage Profile
`stage_5_release_liveops` (`roblox-studio` MCP + `rbxcloud` + CI verification).

## Pre-Release Hard Gates (Abort on Any Failure)
1. Re-run `[G-STATIC]`, `[G-UNIT]`, `[G-BUILD]`, and `[G-PLAYTEST]` on the release commit.
2. Execute `[G-POLICY]` audit:
   - `PolicyService:GetPolicyInfoForPlayerAsync()` active on paid RNG & trading.
   - `TextService:FilterStringAsync()` active on all user text inputs.
   - `AnalyticsService` 5-step onboarding funnel verified firing.
   - Zero debug flags, test currency grants, or non-admin bypasses active.
   - Zero secrets committed in repo history.
3. **DEV -> STABLE**: Build immutable snapshot with all `PackageLink` instances stripped; publish to `STABLE_PLACE_ID` via Open Cloud (`rbxcloud`).
4. **STABLE -> PROD**: Require explicit Human Director approval (`Gate 4`), promote immutable `STABLE` artifact to `PROD_PLACE_ID`, trigger `SoftShutdown` notice, and append release entry to `docs/20_live_ops_state/03_CHANGELOG.md`.
