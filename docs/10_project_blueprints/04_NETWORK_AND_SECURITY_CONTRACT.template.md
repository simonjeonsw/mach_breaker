# Network Packet, Anti-Exploit & Policy Contract — {{GAME_DISPLAY_NAME}}
**Document Tier**: Tier 2 (Project Blueprint — Freeze Before Phase 2)
**Project Slug**: `{{PROJECT_SLUG}}`

---

## 1. Remote Transport Registry
| Remote Name | Type | Direction | Payload Schema (Strict Types) | Rate Limit | Server Sanity Validation Rules |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `ActionCommit` | `RemoteEvent` | `C -> S` | `{ actionId: string, clientTs: number }` | `15/sec` | Phase == `ACTIVE`, valid `actionId`, finite numbers, cooldown elapsed, distance within bounds |
| `StateSync` | `RemoteEvent` | `S -> C` | `{ phase: string, timer: number, scores: table }` | On change | Authoritative server broadcast only |
| `VisualGaugePing` | `UnreliableRemoteEvent` | `S -> C` | `{ playerId: number, pct: number }` | `<= 10 Hz` | Cosmetic interpolation only; never mutates saved state |

---

## 2. Persistence & Migration Contract (`ProfileStore`)
- **DataStore Prefix**: `{{PROJECT_SLUG}}_profile_v1`
- **Current `SchemaVersion`**: `1`
- **Migration Policy**: Every schema increment requires an idempotent migration tested in `tests/lune/`.
- **Delta Whitelist Guard**: Server validates currency/item deltas against SSOT reward tables before commit.

---

## 3. Roblox Policy & Safety Compliance Matrix
- **Paid Randomized Items (`PolicyService.ArePaidRandomItemsRestricted`)**: Automatically hide/disable paid RNG UI when `true`.
- **Paid Item Trading (`PolicyService.IsPaidItemTradingAllowed`)**: Automatically disable paid trade UI when `false`.
- **Text Filtering**: All user-entered strings filtered via `TextService:FilterStringAsync()`.
- **External Links**: Verified against `PolicyService.AllowedExternalLinkReferences`.
