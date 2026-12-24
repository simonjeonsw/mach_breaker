# Automated Roblox Studio MCP Playtest Scenario — Hyper Stride: Apex Games
**Gate**: `[G-PLAYTEST]`

## Scenario Checklist (Execute via `roblox-studio` MCP)
1. Confirm open place contains expected Rojo hierarchy (`ReplicatedStorage/Shared`, `ServerScriptService/Server`, `StarterPlayerScripts/Client`).
2. Start Playtest session (`Play` mode).
3. Verify HUD mounts cleanly with zero errors on both Desktop (16:9) and Mobile compact viewport.
4. Simulate full core loop (`LOBBY -> COUNTDOWN -> ACTIVE inputs -> SCORE commit -> RESULT -> RESET`).
5. Confirm AI Bot Backfill activates when solo player starts.
6. Confirm malformed/over-rate `RemoteEvent` packet is rejected by `SanityValidator` without crashing server.
7. Capture full verbatim Studio Output log and confirm **0 errors, 0 unexpected warnings**.
