# Review: `agent/sonnet-M1` (commit `d7d7851`)

Server-side singles match against a bot (`CourtView`, `BotDemo`, `Match.server`, `MatchSession`), reviewed against `.orchestra/briefs/M1.md`, `src/shared/MatchProtocol.luau`, and integration with `agent/sonnet-M2`.

## Standards

- Scope: `git diff --stat main...agent/sonnet-M1` touches only the four owned files (`src/server/BotDemo.server.luau`, `src/server/CourtView.luau`, `src/server/Match.server.luau`, `src/server/MatchSession.luau`). `PlayerData.luau` and `MatchProtocol.luau` are untouched.
- `--!strict` at line 1 of all four files.
- No deprecated APIs (`task.wait`, `task.spawn`, `os.clock`, `AssemblyLinearVelocity`, `PivotTo` used throughout).

Findings:
- `src/server/BotDemo.server.luau:156,166` - JUDGEMENT - `BotDemo` only checks `paused()` after `task.wait(1.2)` or `task.wait(4)` completes - if a player starts a match during the between-point or end-of-match pause, `BotExhibition` stays visible on court for up to 4 seconds before hiding; connecting `court:GetAttributeChangedSignal("InUse")` would hide it immediately.

## Spec

- **Trust boundary (`Match.server.luau`, `MatchSession.luau`):** `MatchInput` is an `UnreliableRemoteEvent`; `OnServerEvent` checks `s ~= nil and s.player == player`; `s.input(seq, raw)` checks `type(seq) == "number"`, `seq == seq` (not NaN), `seq > lastSeq`, and sanitizes `raw` via `MatchProtocol.sanitizeIntent` (dropping nil). Input stops for `> 0.5 s` fall back to `MatchProtocol.idleIntent()`. `MatchRequest` checks sender and `type(req) == "table"` and only accepts `"newShuttle"` or `"leave"`.
- **Simulation & Assist:** Fixed `Rally.STEP` accumulator capped at `MAX_CATCHUP = 0.1`, `Rally.startRally`, `Rally.nextEquipment` with `bots = { near = false, far = true }`, `Rules.awardRally`, `Rules.FORMAT_1X15`, `Assist.applyAssist(..., "normal")` during play and `Rally.aimServe` when near serves, RNG seeded from `os.clock()`.
- **Avatar & Racket:** Anchors `HumanoidRootPart`, sets CFrame every frame using `CourtView.v3` + `hipHeight` and `CourtView.yawFor("near", p.facing)`, plays R15 walk animation while moving, welds `RacketModel.build(id)` to `RightHand` and swaps when the active racket changes.
- **Profile & Rewards:** Deep-copies `profile.bag` (with `Equipment.endRally` so an empty/broken bag gets the loaner), saves back after every rally via `PlayerData.get`/`PlayerData.set` + `ProfileChanged:FireClient` with `Equipment.forSave` stripping any loaner; awards `Economy.matchReward(won)` only in `finishMatch()` (never on forfeit/death/reset/leave).
- **Robustness:** `humanoid.Died`, `player.CharacterRemoving`, `Players.PlayerRemoving`, `MatchRequest("leave")`, `step` pcall failure, and missing/dead character all route through idempotent `stop()`, disconnecting all connections, destroying `walkAnim`/`racketModel`/`actors`, unanchoring `hrp`, restoring humanoid speeds, and teleporting alive players to `CourtView.exitCFrame`.

Findings:
- `src/server/MatchSession.luau:330-337` - JUDGEMENT - `finishMatch()` fires `MatchEnded` immediately and holds `hrp.Anchored = true` for `END_DELAY = 3.5 s` before `stop("done")` unanchors and teleports to `exitCFrame` - if the player dismisses the result card quickly, their controls and camera are already restored while their avatar remains frozen on court for the remaining seconds.
- `src/server/MatchSession.luau:414` - JUDGEMENT - `seq` does not reject `math.huge` - a malicious client sending `math.huge` only self-locks its own input stream (no impact on other players or the server), so non-blocking.

## Integration

Verified against `agent/sonnet-M2` (`e327f16`) and `src/shared/MatchProtocol.luau`:
- **Remotes & arguments:** `MatchInput` (`UnreliableRemoteEvent`: `seq, intent`), `MatchState` (`MatchView`), `MatchEnded` (`MatchResult`), and `MatchRequest` (`{ kind = "newShuttle" | "leave" } -> { ok, reason? }`) match M2 on both names and argument order.
- **`MatchView` fields & phases:** M1 sends every field M2's HUD reads (`matchId`, `you`, `score`, `games`, `server`, `phase`, `lastPoint`, `racket`, `spares`, `shuttle`) on start, point, serve→rally transition, gear snap/swap, and end.
- **Court & camera coordinates:** `CourtView` places the net at `z = 0`, near half at `+z`, `SCALE = 5.2 / 1.75 ≈ 2.9714` studs/m, and anchors/moves `HumanoidRootPart` — matching M2's `MatchCamera` assumptions exactly.
- **Serving & movement:** M1 sends `phase = "serve"` while `r.stage == "serve"` and expects near-side forward = `-z`, right = `+x` — matching M2's `MatchInput` serving check and `moveRelativeToYaw` convention.

## Checks

Run in `/Users/knimf/BADMINTON-ROBLOX-wt/sonnet-M1` with `~/.local/bin` on `PATH`:
- `lune run tests/run`: `Tests: 242 passed, 0 failed`
- `rojo build -o /tmp/xm1.rbxl` (deleted afterwards): succeeded
- `rojo sourcemap -o sourcemap.json && luau-lsp analyze --platform=roblox --definitions=$HOME/.local/share/luau-lsp/globalTypes.d.luau --sourcemap=sourcemap.json --ignore='**/vendor/**' src/server src/client src/first` (`sourcemap.json` deleted afterwards): 0 errors

APPROVE d7d7851
