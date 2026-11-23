# Roblox Gameplay Architecture Research (BADMINTON-ROBLOX)

> **Checked:** 2026-11-23 against official Roblox Creator Hub (`create.roblox.com/docs`) and `MadStudioRoblox/ProfileStore`. Because `search_web` returns summarized excerpts rather than raw HTML, any number or exact quote not directly read verbatim is marked `[uncertain]`.

---

## 1. Server Fixed-Step Simulation (`Heartbeat` / `PreSimulation`) & Why Not Roblox Physics

- **Frame hooks (`RunService`):**
  - `RunService.PreSimulation` (replaced `Stepped`) fires every frame *before* the physics step; `RunService.Heartbeat` fires every frame *after* physics and immediately *before* network replication (`https://create.roblox.com/docs/reference/engine/classes/RunService`).
  - Roblox servers run their simulation loop at **60 Hz** (`dt ≈ 16.67 ms`). To keep our ported `STEP = 1/120` s (8.33 ms) exact, accumulate `dt` inside `Heartbeat` (clamped to e.g. `0.1–0.25 s` to avoid death spirals) and run `2` pure-Luau `stepRally` ticks per `Heartbeat` frame.
- **CPU budget:** A 60 Hz server frame has **16.67 ms** total budget (`[uncertain: exact per-server CPU core quota is not publicly published by Roblox]`). Our pure-Luau math (`stepRally` for 4 players + 1 shuttle) takes well under 0.1 ms per tick, so one 4-player match server uses negligible CPU even at 120 Hz internal steps.
- **Why the shuttle must NOT use Roblox's physics engine:**
  - Roblox uses **distributed network ownership** (`https://create.roblox.com/docs/physics/network-ownership`): unanchored parts automatically transfer physics ownership to nearby clients, which lets exploiters teleport the shuttle and causes ownership-handoff hitches every time the shuttle crosses the net.
  - Standard Roblox physics replication runs at **~20 Hz** (unordered/unreliable) and Roblox's built-in drag/gravity solver will not match our calibrated quadratic badminton drag (terminal speed 6.8 m/s) or deterministic `predictLanding`.
  - Instead, keep the shuttle **anchored** (or purely client-rendered from server snapshots) and run our own pure-Luau `Physics.stepShuttle` on the server (and locally on clients for smooth interpolation/prediction).

---

## 2. State Replication: `RemoteEvent` vs. `UnreliableRemoteEvent` & Netcode

- **Limits & semantics** (`https://create.roblox.com/docs/scripting/events/remote`):
  - **`RemoteEvent`:** Reliable and ordered. Use for low-frequency, must-arrive events: lobby/room updates, rally/match score changes, serve/interval/end events, and hit confirmation cues.
  - **`UnreliableRemoteEvent`:** Unordered and unreliable (dropped packets are not resent, avoiding head-of-line blocking). Payloads over **1,000 bytes** (originally ~900–1,000 bytes compressed) are dropped with a warning.
  - **Shared rate limit:** Both `RemoteEvent` and `UnreliableRemoteEvent` share a client-to-server limit of **~500 requests/second per client** (`FireServer()`).
- **Snapshot rate & payload size:**
  - **30 Hz** snapshots (every 2nd `Heartbeat` / every 4th 120 Hz tick) over `UnreliableRemoteEvent`, packed into a Luau **`buffer`** (4 players × pos/vel/facing/action/stamina + 1 shuttle pos/vel + tick + ackSeq easily fits in **~120–180 bytes**, well under the 1,000-byte cap).
  - Client sends `Intent` frames at **30–60 Hz** (or batched every `Heartbeat`) over `UnreliableRemoteEvent` (with reliable `RemoteEvent` or redundant `seq` for one-shot swing edges so a dropped packet doesn't eat a smash).
- **Keeping hits fair (70 m/s smashes):**
  - Mirror our web netcode (`src/net/` + `server/match.ts` in `BADMINTONGAME`): client predicts its own movement locally with `Sim.stepPlayer` and reconciles against `ackSeq`; remote players and the shuttle are interpolated ~2 snapshot intervals (~66 ms) in the past (shuttle stepped locally with `Physics.stepShuttle` between snapshots); server keeps a ring buffer of the last **14 ticks (~115 ms)** of shuttle states and judges racket-shuttle contact against the client's `renderedShuttleTick`, fast-forwarding the launched shuttle to the current server tick.

---

## 3. Mobile Controls & Device Detection

- **Device detection** (`https://create.roblox.com/docs/input`):
  - Use **`UserInputService.PreferredInput`** (recommended modern API for cross-platform games, handles touch + Bluetooth gamepad/keyboard switching dynamically) alongside `UserInputService.TouchEnabled` as a fallback. Listen to `UserInputService:GetPropertyChangedSignal("PreferredInput")` to swap HUD/control layouts live.
- **Movement thumbstick & custom buttons:**
  - Roblox's default mobile thumbstick is owned by CoreScripts and does not expose a direct vector event; for our server-authoritative `Intent.move`, either read `Humanoid.MoveDirection` (or build a lightweight custom left-half virtual thumbstick `ScreenGui` that outputs a clean `(-1..1, -1..1)` court vector with zero `Humanoid` physics fighting).
  - **`ContextActionService:BindAction(..., true, ...)`** auto-creates touch buttons (`SetTitle`, `SetImage`, `SetPosition`, `GetButton`), or build a dedicated mobile `ScreenGui` right-side cluster (Smash / Drop / Clear / Net / Jump / Dive) for full visual control and press-and-hold charge timing.
- **Gyroscope / tilt:** Check `UserInputService.GyroscopeEnabled` / `AccelerometerEnabled` and read `GetDeviceRotation()` / `DeviceGravityChanged` (`https://create.roblox.com/docs/reference/engine/classes/UserInputService`). Useful only as an optional toggle—most phone players move their hands while playing.
- **Finger-aiming patterns for a racket game on mobile:**
  1. **Default mobile assist (A-normal / auto-racket) + directional shot buttons:** Left thumb moves; right thumb holds/releases Smash, Drop, Clear, or Net (or drags slightly on the shot button for cross-court vs. straight aim, like mobile tennis/badminton games).
  2. **Optional right-half drag pad (manual/pro mobile):** Dragging on the right side of the screen positions the racket face `(x, y)` directly, releasing or tapping swings.

---

## 4. Characters: Player R15 Avatar vs. Fixed Game Character

- **Scaling to target height** (`https://create.roblox.com/docs/characters/appearance`):
  - Set `HumanoidDescription.HeightScale` and apply via `Humanoid:ApplyDescriptionAsync()` (maps to `Humanoid.BodyHeightScale`). Experience-level Avatar Settings (`AvatarSettingsBuildMode.CustomBuild` + `HumanoidDescription.UseAvatarSettings = true`) enforce consistent scale bounds (`0.90–1.05` standard R15 range `[uncertain: exact custom min/max bounds]` — enough to express our short/balanced/tall body types visibly without broken giant/tiny avatars).
- **Own R15 avatar vs. fixed game character:**
  - **Player's R15 avatar (scaled to character's body type/height):** Huge Roblox appeal (players love seeing their own outfit/face), works natively with standard R15 rigs and `Animator`, and we still override `HeightScale` + strip bulky/oversized accessories so hitboxes and court sightlines stay fair.
  - **Fixed game character:** Uniform silhouette and exact gender/body visuals matching the web version, but loses Roblox avatar identity and requires modelling/importing custom rigs.
- **Animations & attaching the racket** (`https://create.roblox.com/docs/animation`):
  - Load custom animations published via Studio's Animation Editor (`rbxassetid://...`) onto the `Humanoid`'s **`Animator`** (`animator:LoadAnimation(anim)` → `AnimationTrack:Play()`). Animations uploaded by the Group/owner work across the experience at **$0**.
  - Attach the racket to `RightHand` using **`Motor6D`** (recommended over `RigidConstraint` because `Motor6D` is animatable by `AnimationTrack` and `Transform` for procedural wrist flicks/IK, whereas `RigidConstraint` locks two attachments rigidly with no motor-driven animation).

---

## 5. Private Matches with Friends & Matchmaking

- **Reserved servers (`TeleportService`)** (`https://create.roblox.com/docs/projects/teleporting`):
  - Use **`TeleportOptions.ReservedServerId`** populated with `HttpService:GenerateGUID(false)` (modern replacement for deprecated `ReserveServerAsync`) + `TeleportService:TeleportAsync(placeId, players, options)`. Reusing the same `ReservedServerId` routes friends into the exact same isolated match server at **$0**.
- **Room codes & passing match settings safely:**
  - **`TeleportData` is client-transmitted and CAN be spoofed by exploiters** (`https://create.roblox.com/docs/projects/teleporting`). Do **not** trust `TeleportData` for authoritative settings, stats, or ranked flags.
  - Instead, store `{ reservedServerId, hostUserId, settings, seats }` in a **`MemoryStoreService` SortedMap/HashMap** keyed by our 6-character room code (TTL e.g. 30–60 min). When a friend enters the 6-character code in any lobby server, that lobby server looks up the room in `MemoryStoreService` and calls `TeleportAsync` with the stored `ReservedServerId`; the match server reads the authoritative settings from `MemoryStoreService` (not `TeleportData`).
- **Basic matchmaking (`MemoryStoreService` queues):**
  - Enqueue waiting players via `MemoryStoreService:GetQueue("Matchmaking_" .. event, 30)` (30 s invisibility timeout prevents double-matching if a server crashes), read batches of 2 (singles) or 4 (doubles), reserve a server, write the match config to `MemoryStoreService`, and `TeleportAsync` matched players in (`https://create.roblox.com/docs/cloud-services/memory-store`).

---

## 6. Saving Characters & Career with `DataStoreService`

- **Limits & throttling** (`https://create.roblox.com/docs/cloud-services/data-stores`):
  - Storage: **`500 MB + 1 MB × lifetime unique players`** (upgraded July 2026); max **4 MB** per key; per-key throughput **25 MB/min read**, **4 MB/min write**; going over throttles (`429`) and never bills money.
  - Our entire player save (characters + career brackets + settings) is ~4–8 KB—less than 0.2% of the 4 MB per-key cap.
- **Retries & session locking (`ProfileStore`):**
  - Raw `DataStoreService` calls fail transiently and risk race conditions when a player hops between lobby and match servers (`TeleportAsync`).
  - Use **`ProfileStore`** (`https://github.com/MadStudioRoblox/ProfileStore`, **Apache-2.0** `[uncertain: verify LICENSE file directly when adding]`, actively maintained official successor to deprecated `ProfileService`). It provides built-in **session locking** (prevents two servers writing the same player save during teleports), automatic retries with backoff, periodic auto-saving, strict Luau typing, and `ProfileStore.Mock` for offline/Studio tests.

---

## Recommendations for This Game

1. **Simulation loop:** Run our pure-Luau `stepRally` at 120 Hz via an accumulator inside `RunService.Heartbeat` on the server; keep the shuttle anchored/script-driven and never use Roblox's physics engine for it.
2. **Replication:** Send 30 Hz `buffer`-packed snapshots over `UnreliableRemoteEvent` (<200 bytes) with client-side prediction + 115 ms shuttle-rewind lag compensation, and send score/lobby/end events over reliable `RemoteEvent`.
3. **Mobile controls:** Switch layouts live via `UserInputService.PreferredInput`; default mobile players to a custom left-side virtual thumbstick + right-side shot buttons (with A-normal auto-racket and optional drag-to-aim).
4. **Characters:** Use the player's own R15 avatar scaled via `HumanoidDescription.HeightScale` (with oversized accessories stripped), `Animator` for custom swing/footwork tracks, and a `Motor6D` on `RightHand` for the racket.
5. **Private rooms & matchmaking:** Use `TeleportOptions.ReservedServerId` + `MemoryStoreService` keyed by 6-character room codes for friend rooms (never trusting `TeleportData`), and `MemoryStoreService:GetQueue` for Phase R5 matchmaking.
6. **Saves:** Use `ProfileStore` (Apache-2.0, session locking + retries) on top of `DataStoreService` so character stats and career progress stay safe across lobby ↔ match teleports.

---

## Decisions for the Owner

1. **Character visuals (needed before Phase R2):**
   - **Option A (Recommended):** Use the player's own **Roblox R15 avatar** (scaled to their character's height/body type, with oversized accessories hidden during matches) — stronger Roblox player appeal, zero custom character modelling needed.
   - **Option B:** Use a **fixed custom game character** (sportswear model per gender/body type) — uniform athletic look like the web game, but requires custom models and loses Roblox avatar identity.
2. **Default mobile aiming scheme (to play-test with friend in Phase R3):**
   - **Option A (Recommended):** Left virtual thumbstick + right-side shot buttons (Smash / Drop / Clear / Net / Jump / Dive) with auto-racket placement (A-normal) by default, plus an optional right-side drag pad for manual aiming.
   - **Option B:** Right-side finger-drag racket control by default (closer to the desktop mouse feel, steeper learning curve on small screens).
3. **DataStore library (needed before Phase R4):**
   - **Option A (Recommended):** Adopt **`ProfileStore`** (`MadStudioRoblox/ProfileStore`, open-source) for session locking across teleports and automatic retries.
   - **Option B:** Write a minimal custom `UpdateAsync` wrapper with our own session lock (~150 lines of Luau, zero external code).
