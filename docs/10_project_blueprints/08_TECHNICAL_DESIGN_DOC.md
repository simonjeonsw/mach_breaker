# Technical Design Document (TDD) — Hyper Stride: Apex Games
**Document Tier**: Tier 2 (Project Blueprint — Frozen Prior to Phase 2)  
**Project Slug**: `hyper-stride` | **Profile ID**: `hyper_stride_v1`  
**Language Standard**: `--!strict` Luau (Zero untyped `any` across core modules)

---

## 1. Three-Layer Clean Dependency Architecture

Dependencies flow strictly **downward** (`Server/Client -> Shared`); `MathCore` and `Profiles` contain **ZERO Roblox `Instance` / `RunService` dependencies** so 100% of gameplay math, anti-macro logic, and economy sanity rules run headlessly inside **Lune (`lune run tests/lune/runner`)** for Gate `[G-UNIT]`.

```mermaid
flowchart TD
    subgraph Client ["src/client (LocalPlayer)"]
        CB[Bootstrap.client.luau] --> CC[Controllers: RaceClient, Camera, AudioVfx, GhostPlayer]
        CB --> CI[Input: DualPadInput, MobileSafeArea]
        CB --> CU[UI: HudMount, VerdictModal, LobbyShop]
    end
    subgraph Server ["src/server (Authoritative)"]
        SB[Bootstrap.server.luau] --> SC[Core: MatchOrchestrator, EventRegistry]
        CB -. "RemoteEvent / 20Hz buffer" .-> SC
        SC --> SS[Systems: Ev00TurboSprint, AiBotSystem, GhostRecorder, SoftShutdown]
        SC --> SSec[Security: AntiMacroDetector, SanityValidator, PolicyGuard]
        SC --> SD[Data: ProfileServiceWrapper, LeaderboardService]
    end
    subgraph Shared ["src/shared (Pure Luau — Lune Testable)"]
        MC[MathCore: RendaPhysics, SprintKinematics, QualifyingVerdict, BufferCodec]
        PR[Profiles: HyperStrideProfile]
        AR[AssetRegistry.luau]
        NW[Network: Remotes, PacketTypes]
    end
    CC --> Shared
    CI --> Shared
    SC --> Shared
    SS --> Shared
    SSec --> Shared
```

---

## 2. Single-Bootstrap Deterministic Lifecycle (`Init` → `Start`)
No loose `Script` or `LocalScript` files may be scattered inside `Workspace` or `StarterGui`.
- **`src/server/Bootstrap.server.luau`**:
  1. Loads `HyperStrideProfile` (synced from `configs/profiles/hyper_stride_v1.json`) and asserts schema version.
  2. Calls `:Init()` synchronously on all services in explicit topological order: `PolicyGuard` → `ProfileManager` → `SanityValidator` → `AntiMacroDetector` → `EventRegistry` → `MatchOrchestrator` → `SoftShutdownService`.
  3. Calls `:Start()` after all bindings and remotes exist, guaranteeing zero race conditions.
- **`src/client/Bootstrap.client.luau`**:
  1. Initializes `DualPadInput`, `CameraController`, `AudioVfxController`, `GhostPlayer`, `RaceClientController`, and `HudMount` via `Init() -> Start()`.
  2. Suppresses default mobile jump button cleanly during `COUNTDOWN/ACTIVE` states via `ContextActionService`.

---

## 3. Pluggable `IEventModule` Interface (Scalable from `Ev00` to `Ev12+`)
Every athletic event implements one uniform `--!strict` interface registered in `EventRegistry.luau`:

```luau
--!strict
export type InputPulse = {
    laneIndex: number,
    actionMask: number,       -- 0x40=L, 0x10=R, 0x50=Both, 0x20=Center
    serverTime: number,
    effectiveMult: number,    -- Output from AntiMacroDetector (1.0 or 0.25)
    rhythmDragRelief: number, -- 0.00 .. 0.12
}

export type LaneVerdict = {
    laneIndex: number,
    userId: number?,          -- nil for AI Bot
    scoreValue: number,       -- seconds, meters, pts, or tons
    verdict: "NEW_WORLD_RECORD" | "QUALIFIED" | "DISQUALIFIED",
    nearMissDelta: number?,   -- e.g. +0.14s away from qualifying
    ghostBuffer: buffer?,
}

export type IEventModule = {
    EventId: string,
    Prepare: (self: IEventModule, matchConfig: any, laneRoster: { any }) -> (),
    OnInputPulse: (self: IEventModule, pulse: InputPulse) -> (),
    Step: (self: IEventModule, dt: number, elapsedSec: number) -> boolean, -- returns true when heat complete
    WriteSnapshot: (self: IEventModule, outBuf: buffer) -> (),
    EvaluateVerdicts: (self: IEventModule, difficulty: string, levelIndex: number) -> { LaneVerdict },
    Cleanup: (self: IEventModule) -> (),
}
```
- **Phase 2 (VS#1)** implements `Ev00TurboSprint.luau` (`slice_01_turbo_sprint`).
- **Phase 6** adds `Ev01AeroGlider.luau` .. `Ev12ExhibitionDash.luau` simply by registering new `IEventModule` implementations without touching `MatchOrchestrator`, `AntiMacroDetector`, or `ProfileManager`.

---

## 4. `ProfileStore` Persistence Schema v1 & Migration Policy
- **Store Name**: `hyper-stride_profile_v1`
```luau
export type PlayerProfileV1 = {
    SchemaVersion: number,             -- 1
    ApexCoins: number,                 -- Soft currency (cap 10,000,000)
    ApexMedals: number,                -- Prestige currency (cap 100,000)
    SelectedArchetypeId: string,       -- Default "archetype_allrounder"
    AvatarMode: "ROSTER_R15" | "PLAYER_OVERLAY",
    UnlockedArchetypes: { [string]: boolean },
    UnlockedCosmetics: { [string]: boolean },
    EquippedCosmetics: { AuraId: string?, CoreColorId: string?, EmoteId: string? },
    BestRecords: { [string]: number }, -- e.g. { slice_01_turbo_sprint = 9.42 }
    PersonalBestGhostB64: { [string]: string }, -- Base64 of <=300-byte ghost buffer
    Settings: {
        VfxQuality: "High" | "Medium" | "Low" | "Off",
        MusicVolume: number,
        SfxVolume: number,
        HapticsEnabled: boolean,
    },
    OnboardingStepCompleted: number,   -- 0..5 (AnalyticsService idempotency)
    Stats: { HeatsPlayed: number, HeatsQualified: number, WorldRecordsSet: number },
}
```
- **Migration Rule**: Every schema bump (`v1 -> v2`) appends an idempotent transformer function in `ProfileMigrations.luau` verified by Lune unit tests before merge.

---

## 5. 300-Byte Compressed Ghost Replay Specification
To let players race translucent holographic ghosts of their Personal Best or Server Record without bloating `DataStore` limits:
- **Sample Rate**: `10 Hz` (`100 ms` intervals) up to `14.0 s` max ghost duration = `<= 140` samples.
- **Binary Packing (`buffer.create(292)`)**:
  - Bytes `0..11` (**12-byte Header**): `u8 version (1)`, `u8 archetypeSlot (0..6)`, `u16 finishTimeCentisec`, `u16 sampleCount (<=140)`, `u16 sampleRateDeciHz (100)`, `u32 recordedUnixDay`.
  - Bytes `12..291` (**`140 × u16` = 280 bytes**): Quantized normalized track position `posQ16` (`0..65535` → `0.0015 m` resolution!).
- **Total Size**: **292 bytes** raw (`<= 300 bytes` hard budget; `~390 bytes` Base64 inside `ProfileStore`).
- **Playback**: `GhostPlayer.client.luau` performs cubic/linear interpolation between `samples[floor(t*10)]` and `samples[ceil(t*10)]` at 60 FPS with zero network traffic during the heat!
