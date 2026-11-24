# Roblox Online Play Research: Matchmaking, Private Rooms, Ranking & Latency

Research from official Roblox Creator Hub documentation (`create.roblox.com/docs`) and Roblox Help / Community Standards (`en.help.roblox.com`). Unconfirmed details are marked `[uncertain]`.

---

## 1. Cross-Server Matchmaking

### MemoryStoreService (SortedMap & Queue)
- **Per-structure limits** ([Memory Stores — Limits and Quotas](https://create.roblox.com/docs/cloud-services/memory-stores)):
  - Max items per `MemoryStoreSortedMap` or `MemoryStoreQueue`: **1,000,000 items**; max total size: **100 MB** (including keys).
  - SortedMap key max **128 chars**, sort key max **128 chars**, value max **32 KB** ([MemoryStoreSortedMap](https://create.roblox.com/docs/reference/engine/classes/MemoryStoreSortedMap)).
- **Experience-wide memory quota** ([Memory Stores](https://create.roblox.com/docs/cloud-services/memory-stores)):
  - **`64 KB + 1.2 KB × CCU`** across the entire experience. Quota shrinks lazily after CCU drops (cool-down up to ~8 days). When exceeded, memory-increasing writes fail while deletes/shrinking writes still succeed.
- **Request Unit (RU) quotas** ([Memory Stores](https://create.roblox.com/docs/cloud-services/memory-stores)):
  - Experience-wide: **`1,000 + 120 × CCU` RUs/min**.
  - Single-partition ceiling: each `SortedMap` or `Queue` lives on a single partition that throttles around **30,000 RUs/min**; shard across multiple maps/queues if scaling past that.
  - Most calls cost **1 RU**; `SortedMap:GetRangeAsync()` and `Queue:ReadAsync()` scale with items returned (1 RU per returned item, min 1 RU).
- **Expiry (TTL)** ([MemoryStoreSortedMap](https://create.roblox.com/docs/reference/engine/classes/MemoryStoreSortedMap), [MemoryStoreQueue](https://create.roblox.com/docs/reference/engine/classes/MemoryStoreQueue)):
  - Every write requires an explicit TTL (max **45 days**). Official guidance is to use the shortest practical TTL (e.g., 2–5 minutes for matchmaking tickets) and explicitly call `RemoveAsync` on cancel/disconnect so stale entries do not exhaust the memory quota.

### TeleportService & Reserved Servers
- **Reserving a server & teleporting a party** ([Teleporting Between Places](https://create.roblox.com/docs/projects/teleporting), [TeleportOptions](https://create.roblox.com/docs/reference/engine/classes/TeleportOptions)):
  - All teleports should be server-initiated via `TeleportService:TeleportAsync(placeId, players, teleportOptions)` (max **50 players** per call; client-side teleports are deprecated).
  - `TeleportService:ReserveServer()` and `TeleportOptions.ReservedServerAccessCode` are **deprecated** for new work in favour of `TeleportOptions.ShouldReserveServer = true` (auto-provisions a new reserved server for one `TeleportAsync` call) or assigning a developer-generated GUID (`HttpService:GenerateGUID(false)`) to `TeleportOptions.ReservedServerId` so multiple servers can route matched players into the *same* reserved server ([TeleportOptions](https://create.roblox.com/docs/reference/engine/classes/TeleportOptions)).
- **Teleport data security** ([Teleporting Between Places](https://create.roblox.com/docs/projects/teleporting)):
  - `TeleportOptions:SetTeleportData()` / `Player:GetJoinData()` is **visible to the client and unencrypted**. Never pass authoritative state (ratings, coins, match roles/permissions); pass only non-sensitive routing hints and read authoritative state from `MemoryStoreService` or `DataStoreService`.
- **Failure handling & retries** ([TeleportService.TeleportInitFailed](https://create.roblox.com/docs/reference/engine/classes/TeleportService#TeleportInitFailed)):
  - Wrap `TeleportAsync` in `pcall` and connect `TeleportService.TeleportInitFailed(player, teleportResult, errorMessage, targetPlaceId, teleportOptions)`.
  - Retry **only** transient `Enum.TeleportResult` values (`Failure`, `Flooded`) with a short delay (e.g., 2 s, capped retry count) and reuse the event's `teleportOptions` so retries still target the same reserved server. Do not retry permanent errors (`Unauthorized`, `InvalidPlaceId`, etc.).

### Official Matchmaking Guidance & Patterns
- **Built-in Custom Matchmaking** ([Matchmaking](https://create.roblox.com/docs/matchmaking), [MatchmakingService](https://create.roblox.com/docs/reference/engine/classes/MatchmakingService)):
  - Roblox's built-in Custom Matchmaking configures server-selection signals (latency, age, custom DataStore attributes like skill rating) in the Creator Dashboard, with `MatchmakingService:GetServerAttribute()` / `SetServerAttribute()` for routing joins to existing public servers. It routes *place joins*, not arbitrary 1v1/2v2 match queues into fresh instances.
- **Custom cross-server queue pattern** ([Memory Stores](https://create.roblox.com/docs/cloud-services/memory-stores), [Cross-Server Messaging](https://create.roblox.com/docs/cloud-services/cross-server-messaging)):
  - Store waiting tickets (single players or party IDs + rating + timestamp) in a `MemoryStoreSortedMap` (keyed by ticket/userId, sorted by rating for skill-based matching) or `MemoryStoreQueue` (FIFO for unranked quick-match).
  - Use a short-TTL leader lock (e.g., `MemoryStoreHashMap` / `SortedMap:UpdateAsync`) so only **one coordinator server** polls every ~3–5 s instead of every server hammering the same partition.
  - When a match is formed, the coordinator generates a `ReservedServerId` GUID, writes match metadata (teams, mode, expected `UserId`s) to `MemoryStoreService` with a short TTL, and notifies the players' current servers via `MessagingService:PublishAsync()` (limits: **1 KB** message, **80-char** topic, `600 + 240 × serverPlayers` sends/min per server, `40 + 80 × servers` receives/min per topic, `400 + 200 × servers` receives/min experience-wide; [Cross-Server Messaging](https://create.roblox.com/docs/cloud-services/cross-server-messaging)). Each server holding a matched player then calls `TeleportAsync` with that `ReservedServerId`.

---

## 2. Private Rooms

- **Reserved Servers vs. Private (VIP) Servers** ([Private Servers](https://create.roblox.com/docs/production/monetization/private-servers), [DataModel.PrivateServerId](https://create.roblox.com/docs/reference/engine/classes/DataModel#PrivateServerId), [DataModel.PrivateServerOwnerId](https://create.roblox.com/docs/reference/engine/classes/DataModel#PrivateServerOwnerId)):
  - **Private (VIP) servers** are player-purchased/created from the Roblox website (`game.PrivateServerId ~= ""` and `game.PrivateServerOwnerId ~= 0`). Good for friend groups who want a persistent private hall, but cannot be joined via an in-game short code.
  - **Reserved servers** are script-created via `TeleportAsync` + `TeleportOptions.ReservedServerId` (`game.PrivateServerId ~= ""` and `game.PrivateServerOwnerId == 0`). Ideal for ephemeral room-code lobbies and matchmade games.
- **Mapping a player-typed room code to a reserved server**:
  - Store `roomCode -> { reservedServerId, hostUserId, mode, maxPlayers, createdAt }` in a **`MemoryStoreHashMap` or `MemoryStoreSortedMap`** with a short TTL (e.g., 10–30 minutes, refreshed while the room is open, deleted when the match starts or host leaves) ([Memory Stores](https://create.roblox.com/docs/cloud-services/memory-stores)).
  - Use `MemoryStoreService` rather than `DataStoreService` because room codes are ephemeral, need low latency across servers, and automatically expire if a server crashes.
  - Limits to watch: `MemoryStore` key ≤ 128 chars, value ≤ 32 KB, experience memory `64 KB + 1.2 KB × CCU`; rate-limit room-code guesses per player on the server to prevent brute-forcing active codes and burning RUs. Rate limits on reserving servers via `TeleportAsync` are not separately published beyond general teleport throttling (`Enum.TeleportResult.Flooded`) `[uncertain]`.

---

## 3. Ranked Ladder & Security

- **Storing ratings & leaderboards** ([Data Store Error Codes and Limits](https://create.roblox.com/docs/cloud-services/data-stores/error-codes-and-limits), [OrderedDataStore](https://create.roblox.com/docs/reference/engine/classes/OrderedDataStore)):
  - Store full ranked history/MMR details in the player's main `DataStore` (via `ProfileStore`), and mirror an **integer** rating into an `OrderedDataStore` for global top-N leaderboards (`OrderedDataStore` accepts integers only; keys and store names ≤ 50 chars).
  - `OrderedDataStore:GetSortedAsync()` returns pages of **1 to 100** items per page ([OrderedDataStore](https://create.roblox.com/docs/reference/engine/classes/OrderedDataStore)).
  - **Quotas**: Read requests scale at `300 + 40 × CCU` per minute experience-wide; per-server budgets scale with player count (`60 + 10 × NumPlayers` per minute for standard DataStore ops `[uncertain]` for exact current breakdown per request type — verify at runtime with `DataStoreService:GetRequestBudgetForRequestType()`). Roblox **removed the legacy 6-second per-key write cooldown**, though requests still share server budgets and a **30-request throttling queue** before dropping with 301–306 errors ([Data Store Error Codes and Limits](https://create.roblox.com/docs/cloud-services/data-stores/error-codes-and-limits)).
  - Best practice: cache the leaderboard page on each server and refresh only every 60–120 s rather than per player.
- **Anti-cheat basics for server-authoritative games** ([Security Tactics and Cheat Mitigation](https://create.roblox.com/docs/scripting/security/security-tactics), [Server Authority](https://create.roblox.com/docs/projects/server-authority)):
  - **Never trust the client**: validate every `RemoteEvent` / `RemoteFunction` parameter on the server (types, bounds, match membership, turn/phase) and never accept client-reported scores, hits, or teleport data as authoritative.
  - Keep simulation and scoring server-authoritative (or use Roblox's **Server Authority** prediction/rollback model for physics characters); keep `BasePart:SetNetworkOwner(nil)` on server-owned game objects so clients cannot spoof positions ([Network Ownership](https://create.roblox.com/docs/physics/network-ownership)).
  - For ranked integrity, Roblox also offers the **Device Trust API** (`IntegrityService.EvaluatePlayerDeviceTrust` / `Player.DeviceTrustLevel`) to flag or segregate untrusted devices ([Security Tactics and Cheat Mitigation](https://create.roblox.com/docs/scripting/security/security-tactics)).
- **Roblox rules on competitive / ranked modes** ([Roblox Community Standards](https://en.help.roblox.com/hc/en-us/articles/203313410-Roblox-Community-Standards)):
  - Standard skill-based ranked ladders and cosmetic/earned-coin rewards are allowed, but **wagering, betting, or Robux entry-fee prize pools** (including currencies purchasable with Robux) violate Roblox's gambling / commerce restrictions. Never charge Robux or paid currency to enter a ranked match or wager coins between players.

---

## 4. Latency, Replication & Smoothing

- **Server tick & replication rates** ([RunService.Heartbeat](https://create.roblox.com/docs/reference/engine/classes/RunService#Heartbeat), [Adaptive Timestepping](https://create.roblox.com/docs/physics/adaptive-timestepping)):
  - Server simulation and `RunService.Heartbeat` run at up to **60 Hz** (physics can adaptively step at 60/120/240 Hz).
  - Default engine property/physics replication sends updates at **20 Hz** (roughly every 3 frames at 60 FPS) `[uncertain]` for exact non-physics property flush cap across all network conditions, with client-side physics interpolation smoothing at **60 Hz**.
- **UnreliableRemoteEvent limits** ([Remote Events and Callbacks](https://create.roblox.com/docs/scripting/events/remote), [UnreliableRemoteEvent](https://create.roblox.com/docs/reference/engine/classes/UnreliableRemoteEvent)):
  - Hard payload cap: **1,000 bytes** (oversized payloads are silently dropped; Studio logs a warning). Pack high-frequency snapshots compactly (e.g., `buffer` or minimal flat tables).
  - Rate limit: ~**500 requests/sec per client** shared across remotes of the same type; firing blindly on every high-FPS client frame can trigger spam warnings, so cap client sends (e.g., 30–60 Hz).
  - UDP-like: unordered and unretried — always include a monotonic sequence number and drop out-of-order packets.
- **Official advice for smoothing remote players** ([Network Ownership](https://create.roblox.com/docs/physics/network-ownership), [Server Authority](https://create.roblox.com/docs/projects/server-authority), [UnreliableRemoteEvent](https://create.roblox.com/docs/reference/engine/classes/UnreliableRemoteEvent)):
  - For server-anchored/server-driven parts (where `NetworkOwner` is server, as in our anchored-HRP badminton sim), default 20 Hz CFrame replication looks choppy for fast shuttles and moving opponents unless clients interpolate.
  - Recommended pattern: either send compact timestamped state snapshots over `UnreliableRemoteEvent` (or rely on replicated attributes/parts) and **interpolate/extrapolate on `RenderStepped`** on the client using a small render buffer (~50–100 ms) so remote players and the shuttle move smoothly at 60+ FPS even with jitter or dropped packets.

---

## What This Means for Our Design

- **Same-server 1v1 and 2v2 need zero cross-server services**: Our 4 courts in `Venue.COURTS` already support independent `MatchSession` instances on one server. Friends on the same server (or in a Roblox VIP server) can queue onto any free court directly via pads/prompts with no `MemoryStore` or `TeleportService` overhead.
- **Quick-match & ranked cross-server queues fit easily within MemoryStore quotas**: For 1v1 (2 players) and 2v2 (4 players), use a `MemoryStoreSortedMap` per mode (`queue_1v1`, `queue_2v2`, sorted by MMR) with a **120 s TTL**, a single coordinator server elected via a short-TTL lock polling every **3–5 s**, and `MessagingService` to tell players' servers to call `TeleportAsync` with a shared `TeleportOptions.ReservedServerId` GUID (avoid deprecated `ReserveServer` / `ReservedServerAccessCode`).
- **Room codes belong in `MemoryStoreHashMap`, never `DataStore`**: Map a 6-character code to `{ reservedServerId, mode, hostId }` with a **15 min TTL** and server-side per-player rate limiting on joins. Never trust `GetJoinData()` for match rules or ratings — store the authoritative match ticket in `MemoryStoreService` keyed by `game.PrivateServerId`.
- **Ranked ladder = `ProfileStore` + integer `OrderedDataStore`**: Keep authoritative MMR, wins/losses, and anti-smurf/placement flags in `ProfileStore`, mirror `math.floor(mmr)` into an `OrderedDataStore` only at match end, and cache `GetSortedAsync(false, 100)` per server every 60–120 s. Keep ranked entry 100% free (no Robux/coin wagers) to stay compliant with Roblox Community Standards.
- **Input & snapshot bandwidth stay well under `UnreliableRemoteEvent` limits**: Our existing `MatchInput` (`UnreliableRemoteEvent` at 60 Hz with monotonic `seq`) is safe as long as we keep each payload well below **1,000 bytes** and cap client send rate at ≤60 Hz.
- **Smooth the shuttle and remote players client-side**: Because our server steps `Rally` at 120 Hz internally while Roblox replicates anchored `Part` CFrames at ~20 Hz, fast smashes and remote players will visibly stutter on real internet latency. Broadcast a tiny `<100`-byte `UnreliableRemoteEvent` snapshot (shuttle pos/vel + player positions/facings + server time) at 30–60 Hz and interpolate/extrapolate the shuttle (using our shared pure-Luau `Physics.stepShuttle`!) and remote avatars on `RenderStepped`.
- **Keep teleport retries and disconnect handling rock-solid**: Always wrap `TeleportAsync` in `pcall`, handle `TeleportService.TeleportInitFailed` (retrying only `Failure`/`Flooded` with the provided `teleportOptions`), and handle a player failing to arrive in a reserved match server (e.g., 15 s arrival timeout → abort match without rating penalty).
