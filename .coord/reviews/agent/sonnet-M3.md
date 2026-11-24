# Review: `agent/sonnet-M3` (`d87a18d`)

## Standards

- Owned files only: `src/server/{MatchSession,PracticeSession,Match.server,BotDemo.server,CourtView,Avatar,SnapshotSender}.luau`, `src/shared/MatchProtocol.luau` (additive only: `IDLE_AFTER`, optional `MatchView.{doubles,partner,opponents}`, `InputQueue`/`newInputQueue`; `sanitizeIntent` untouched), and `tests/protocol.spec.luau`.
- `--!strict` at the top of every changed file; `src/shared/MatchProtocol.luau` remains pure Luau.
- No deprecated Roblox APIs (`task.wait`, `task.spawn`, `os.clock`, `Model:PivotTo`, `AssemblyLinearVelocity`, `CollectionService:AddTag`, `workspace:GetServerTimeNow`).

Findings:

- `src/server/BotDemo.server.luau:104-107` - JUDGEMENT - `hold()` does not re-check `paused()` immediately after `RunService.Heartbeat:Wait()` - If a player starts a match on Court 1 while `BotDemo` is yielded inside `hold()`, `draw(r)` runs once and publishes one exhibition snapshot after `InUse` became true; adding `if paused() then break end` right after `Heartbeat:Wait()` (matching line 137) avoids that 1-frame overlap.
- `src/server/MatchSession.luau:568, 662-664` - JUDGEMENT - `newShuttle` sets a single `wantsNewShuttle` boolean and `endRally` passes `{ near = want, far = false }` to `Rally.nextEquipment` - Works in 1vBot (human on `near`), and during the pause `startRally` honours `wantsNewShuttle` unconditionally, but in a 1v1/2v2 human match a `far`-side player requesting a new shuttle during a rally is attributed to `near` instead of `far`. Tracking `wantsNewShuttle` per side (`{ near = false, far = false }`) is cleaner for multi-human matches.

## Spec

- **Avatar extraction (`src/server/Avatar.luau`)**: Faithfully extracts HRP anchoring, `AssemblyLinearVelocity` zeroing, humanoid property save/restore, R15 walk animation speed scaling, right-hand `RacketModel` weld/swap, disconnect handling (`Died`, `CharacterRemoving`, `PlayerRemoving`), and exit teleport (`release`), used identically by `MatchSession` and `PracticeSession` with no behaviour change.
- **Seat validation (`MatchSession.start`)**: Rejects empty `humans`, invalid `side`, non-integer or out-of-range `slot` (slot 2 rejected in singles, allowed in doubles), duplicate seats, and duplicate players; rolls back already-taken avatars without teleporting if any human lacks a living character.
- **Doubles & Rally integration**: Uses `Rules.createMatch(..., doubles)`, `Rally.startRally`, `Rally.stepRally`, and `Rally.botContext` with per-slot `serverSlot`/`receiverSlot` handling (`MatchSession.luau:463, 466`).
- **Per-human `MatchView` & `MatchEnded`**: Each active human gets their own `you = { side, slot }`, `racket`/`spares`, `caption`, side-scoped `call.challengeable`, `doubles`/`partner`/`opponents`, and individual `MatchEnded` with their own `won` and `coins`.
- **Rewards & leavers**: Coins are awarded only when `opts.rewards` is truthy and only to humans still in `present()` when `finishMatch()` runs. A human who leaves/dies/resets/disconnects (`dropHuman`) receives `forfeit` with 0 coins, is replaced by a bot (`botSeat`) on that seat so the match continues, and when no humans remain the session ends via `stop()`.
- **Challenges**: `session.challenge(player)` verifies `not session.finished`, `pending.challengeable`, and that `player` is an active human on `pending.side`.
- **`onEnd` callback**: `report(finished)` is guarded by `reported` so `opts.onEnd` fires at most once (with `finished = true` on completion or `false` on early stop), wrapped in `pcall`.
- **`Match.server.luau`**: Routes `input` and `request` with `player`, removes individual leavers from `byPlayer` via `s.has(p)` without unlocking the court until `s.finished`, and keeps the `"Play vs Bot"` pad working identically through `MatchSession.start(opts)`.

## Integration

Checked end-to-end against `agent/agy` (`9f27918`, `src/client/CourtRender.client.luau` + `src/shared/Interp.luau`) and `src/shared/Snapshot.luau`:

- **Remote & wire format**: `SnapshotSender` creates `ReplicatedStorage.Remotes[Snapshot.REMOTE]` (`UnreliableRemoteEvent` `"CourtSnapshot"`) and broadcasts `Snapshot.encode(...)` at ~30 Hz (`INTERVAL - JITTER`) with monotonic u16 `seq` and `workspace:GetServerTimeNow()`. `CourtRender.client` waits for that exact remote, decodes with `Snapshot.decode`, filters via `Snapshot.newer`, and renders against `workspace:GetServerTimeNow()`. **Compatible.**
- **Index layout & actor tags**: `SnapshotSender.index` maps `near1 = 1, far1 = 2, near2 = 3, far2 = 4` (practice: human 1, coach 2; exhibition: near bot 1, far bot 2), and `tagActor` sets `Court`, `Index`, `Kind` (`"body" | "racket"`) with `Snapshot.TAG_ACTOR`. `CourtRender.client` indexes `pose.players[idx]` by `Court`/`Index`/`Kind` and positions `"body"` at `feet + 0.875 * SCALE` with `Interp.yawFor(p.z, p.facing)` (matching `CourtView.yawFor`) and `"racket"` at `(rx, ry, rz)`. **Compatible.**
- **Shuttle tag & resting velocity**: `CourtView.build` tags `shuttle` with `Snapshot.TAG_SHUTTLE` and `Court = court.id`; `CourtRender.client` moves it via `Venue.court(id)` and `Venue.SCALE`. `SnapshotSender.publish` zeros shuttle velocity when `resting` is true. **Compatible.** *(Note for renderer follow-up on `agent/agy`: `Interp.extrapShuttle` runs `Physics.stepShuttle` even when `vx = vy = vz = 0`, which could apply gravity during a >100 ms packet stall while a shuttle is held in mid-air at serve; skipping physics extrapolation when speed is 0 in `Interp.luau` will make held shuttles completely rock-steady.)*
- **Human players**: Sent with non-zero `userId` and untagged; `CourtRender.client` resolves `Players:GetPlayerByUserId(p.userId)` and applies feet + `HipHeight + hrp.Size.Y / 2` and `Interp.yawFor(p.z, p.facing)`. **Compatible.**

No HARD integration mismatches on either side.

## Checks

All run in `/Users/knimf/BADMINTON-ROBLOX-wt/sonnet-M3` at `d87a18d`:

- `lune run tests/run`: 318 passed, 0 failed
- `luau-lsp analyze src/shared tests`: 0 errors
- `rojo sourcemap -o sourcemap.json` + `luau-lsp analyze --platform=roblox --definitions=$HOME/.local/share/luau-lsp/globalTypes.d.luau --sourcemap=sourcemap.json --ignore='**/vendor/**' src/server src/client src/first`: 0 errors (sourcemap deleted)
- `rojo build -o /tmp/xm3.rbxl`: OK (output deleted)

APPROVE d87a18d
