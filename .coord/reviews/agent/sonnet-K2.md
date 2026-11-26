# Review: `agent/sonnet-K2` (`c99d687`)

## Standards

- Owned files only: `src/server/{Online,Rooms,Ranked.server,ReservedMatch.server}.luau`, `src/client/RankedUI.client.luau`, `src/shared/{Economy,OnlineFlow}.luau`, `tests/{economy,onlineflow}.spec.luau`. Did not touch `Match.server.luau`, `CourtLobby`, or `LobbyUI`.
- `--!strict` at the top of every changed file; `src/shared/{Economy,OnlineFlow}.luau` remain pure Luau with no Roblox globals.
- No deprecated Roblox APIs (`TeleportOptions.ReservedServerId`, `TeleportService:TeleportAsync`, `task.wait`, `task.spawn`, `task.delay`, `os.clock`, `os.time`, `Random.new()`, `TextButton.Activated`).

Findings:

- `src/server/ReservedMatch.server.luau:117, 186-195` - JUDGEMENT - When a ranked match ends undecided (`decided == false`, e.g., every player leaves), `finish()` checks `quit[uid]` populated by a 0.25 s polling loop rather than synchronously recording leavers - The last player to trigger `leave` ends the session synchronously inside `MatchSession.dropHuman` -> `stop()`, so `session.finished` becomes `true` before the next 0.25 s tick and `quit[uid]` stays `nil` for that last leaver (restoring their original rating). Acceptable in 1v1 where leaving against an active opponent lets the match finish (`decided == true`, which uses `result.players[i].left`), but recording `quit` before `stop` (or passing a distinct server-error vs. leaver flag) would close the 0.25 s edge case.
- `src/server/Ranked.server.luau:425-435` - JUDGEMENT - `refreshEntries()` iterates `queued` while yielding on `SetAsync` - If `onMatched()` fires via `MessagingService` while `refreshEntries()` is yielded, a subsequent `SetAsync` could briefly re-insert an already-matched player's queue entry (harmless because `onMatched` guards `queueOf(p) ~= nil and not teleporting[p]` and any phantom match cancels after 20 s without rating change, but checking `if queued[leader] == q` before `SetAsync` avoids stale re-writes).
- `src/server/ReservedMatch.server.luau:239` - JUDGEMENT - `sendStrangersHome` disconnects its `Players.PlayerAdded` listener once all matched players arrive - Keeping it connected for the life of the ranked server is free and prevents any late stranger from remaining in a ranked instance.

## Spec

- **Cloud services, retries & quotas**: Every MemoryStore, MessagingService, OrderedDataStore, and Teleport call goes through `Online.retry` / `pcall` with backoff (`0.5 s, 1 s, ...`) and `TeleportInitFailed` retries only `Failure`/`Flooded` up to 3 tries reusing the event's `TeleportOptions`. Quotas stay well within `.coord/research/roblox-online.md` limits: 4 s coordinator poll with 10 s `MemoryStoreHashMap` lock (only when players are queued), 30 s queue entry refresh (`QUEUE_TTL = 120 s`), 120 s per-server `OrderedDataStore` leaderboard cache (100/page), ~100-byte `MessagingService` payloads.
- **Authority & anti-abuse**: MemoryStore ticket (`KadTickets_v1`, sanitized by `OnlineFlow.validTicket` with `ticket.id == id`) is the sole source of truth; `TeleportData` (`hintOf(first)`) is used only as a lookup key fallback, never for rules/roles/ratings. `RankedAction` (`8 / 5 s`), `createRoom` (`3 / 60 s`), `joinRoom` (`5 / 60 s` before normalization so bad guesses count against the 31^6 ≈ 887M code space), and `RoomAction` (`6 / 5 s`) are all validated and rate-limited server-side. No client action can set ratings, join an unmatched ranked server (`sendStrangersHome`), start another host's room (`room.hostId == player.UserId`), or teleport other players without consent.
- **Coordinator & failure modes**: Coordinator lock expires in 10 s on crash; `dispatch` writes the ticket before removing queue entries, refreshes re-register entries if a coordinator dies mid-dispatch, `handled[ticketId]` deduplicates `onMatched`, and `onMatched` runs locally so `MessagingService` self-delivery is not relied on. Arrival timeout (`20 s`) cancels cleanly with no rating change.
- **Builder choices**: `TeleportOptions.ReservedServerId` matches current official Roblox docs; staking a loss at ranked start and correcting on win/cancel ensures quitting mid-match never saves a rating; ranked pays coins (`rewards = true`) while rooms do not (`rewards = false`), both `1x15`; `setRatings` and `MatchSession.saveProfile` both clone the profile cleanly without wiping each other's fields.
- **Profile & Studio path**: `Economy.validProfile` accepts old saves without `ratings` and rejects malformed boards; shop actions preserve `ratings`. When `game.PlaceId == 0` (unpublished Studio), `Online.available()` short-circuits cloud loops/subscriptions and returns `Online.UNAVAILABLE` cleanly without errors.
- **Kiosk placement (`Ranked.server.luau:60-95`)**: `RankedKiosk` at `x = -5.2, z = 58.5` (`y = 0.16`) mirrors `CareerDesk` (`x = +5.2, z = 58.5`), leaving a 7.7-stud clear walkway (`x ∈ [-3.85, +3.85]`) and clearing the west curb/glass (`x = -7.15`) and canopy (`y = 14.4`).
- **Tests**: `tests/onlineflow.spec.luau` and `tests/economy.spec.luau` assert concrete invariants for codes, rooms, tickets, seats, ratings, queue entries, rate limiting, and profile compatibility; each would fail if its rule broke.

## Checks

All run in `/Users/knimf/BADMINTON-ROBLOX-wt/sonnet-K2` at `c99d687`:

- `lune run tests/run`: 384 passed, 0 failed
- `luau-lsp analyze src/shared tests`: 0 errors
- `rojo sourcemap -o sourcemap.json` + `luau-lsp analyze --platform=roblox --definitions=$HOME/.local/share/luau-lsp/globalTypes.d.luau --sourcemap=sourcemap.json --ignore='**/vendor/**' src/server src/client src/first`: 0 errors (sourcemap deleted)
- `rojo build -o /tmp/xk2.rbxl`: OK (output deleted)

APPROVE c99d687
