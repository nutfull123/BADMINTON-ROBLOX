# Review: `agent/sonnet-W1` (`ced672a`)

## Standards

- Owned files only: `src/server/{MatchSession,Match.server,BotDemo.server,OfficialsView}.luau`, `src/client/{MatchHud,Review}.client.luau`, `src/shared/MatchProtocol.luau` (additive only: `REMOTES.review`, optional `MatchView.{caption,call,challenges}`, `ReviewMessage`, `Request` `"challenge"`; `sanitizeIntent` untouched), and `tests/protocol.spec.luau`.
- `--!strict` at the top of every changed file; `src/shared/MatchProtocol.luau` remains pure Luau.
- No deprecated Roblox APIs (`task.delay`, `os.clock`, `CFrame.lookAt`, `BindToRenderStep`/`UnbindFromRenderStep`, `GetPropertyChangedSignal`, `TweenService:Create`, `TextButton.Activated`).

Findings:

- `src/client/Review.client.luau:142` - JUDGEMENT - `finish()` unconditionally restores `camera.FieldOfView = savedFov` (MatchCamera's `62`) even when `MatchEnded` has already fired - If a match ends during a review (player forfeits mid-review, or `MatchEnded` arrives just before `task.delay(3, finish)` on a failed match-point challenge) and `MatchCamera`'s `MatchEnded` listener runs before `Review.client`'s, `MatchCamera` restores the default FOV (`70`) and `Review.client` then overwrites it back to `62`; guarding with `if camera.FieldOfView == FOV then camera.FieldOfView = savedFov end` avoids leaving the player stuck at FOV 62.
- `src/server/MatchSession.luau:538-545` - JUDGEMENT - `session.challenge()` checks `p == nil or not p.challengeable` without checking `session.finished` (and `stop()` does not clear `pending`) - If a client invokes `leave` and `challenge` in the same frame before `Match.server`'s next Heartbeat clears `byPlayer[player]`, `startReview` could fire `MatchReview` after `MatchEnded`; clearing `pending = nil` in `stop()` (or guarding `if session.finished`) closes that 1-frame window.
- `src/server/MatchSession.luau:419-424` - JUDGEMENT - On a successful challenge, `resolveReview()` updates `lastPoint` and `match` but leaves `lastCall` at the overturned official call until `startRally()` clears it - Currently harmless because `MatchHud` only reads `view.call.challengeable`, but setting `lastCall = p.truth` on overturn keeps `MatchView.call.verdict` accurate for any future consumer.

## Spec

- **Scoring correctness**: `OfficialsView.floorCall` matches `Rally.judgeFloor` (fires only on `"in"`, `"out"`, `"serve-fault"`). `MatchSession.endRally` lets `Officials.lineCall` decide the point, snapshots the immutable pre-point `MatchState` in `pointBefore`, and applies `Rules.awardRally(pointBefore, tp.winner)` on a successful challenge — restoring exact score, server, service court, games, interval flag, and winner before applying the corrected point.
- **Challenge guards & trust boundary**: A challenge cannot be made twice (`p.challengeable = false` in `startReview`), by the wrong side (`loser == "near"`), with none left (`challenges.near > 0` and `Officials.challenge` guard), after 5 s (`windowLeft` expires into `conclude`), or during a review. `Match.server.luau` validates `byPlayer[player]` and `req.kind == "challenge"` server-side with no client-supplied verdict or score.
- **Bot challenge path**: When `loser == "far"`, the call was wrong, and `challenges.far > 0`, the bot challenges with probability `0.5` (`botRng() < 0.5`), triggers the 3 s `MatchReview` for the player, and resolves through the same `resolveReview()` path.
- **Match end & rollover**: `currentPhase()` returns `"point"` while `pending ~= nil` and `endRally()` returns before `conclude()`, so a challengeable match point waits for the 5 s window (and any 3 s review) before `finishMatch()` fires. `Officials.rollover` runs in `conclude()` only when the point is final, preventing premature resets on an overturned game point.
- **Officials & Exhibition**: `OfficialsView.build` is idempotent per court, places all figures/chairs at `Venue.SPOTS_M` with no Humanoids, drives umpire speech bubbles (`2.5 s`) and line-judge arm signals (`1.5 s`) with token guards. `BotDemo` on Court 1 uses officials for calls/signals only (no challenges).
- **Client HUD & Review**: `MatchHud` fixes the V1 `UIScale` finding with per-corner containers (`left`, `right`, `bottom`) so top-right buttons stay pinned on small phones, shows `VAR N` in the scoreboard, fades the umpire subtitle after 3 s, offers `Challenge (N)` + `V` hotkey, and disconnects `ViewportSize` and `InputBegan` on `hud.Destroying`. `Review.client` draws the marker ring, highlights the nearest `Line` part and restores its colour/material, displays distance in mm and IN/OUT verdict after 1.5 s, overrides the camera via `BindToRenderStep` `Last` + `CFrame` changed signal, and cleans up all connections/instances on completion or `MatchEnded`.
- **Builder choices**: All seven choices (0.5 m challenge range, 5 s window with 0.4 s post-window delay, IN signalled only within 0.5 m, `V` keybind, `BindToRenderStep` `Last` camera override, nearest painted `Line` highlight, rollover in `conclude`) are sound and well-reasoned.

## Checks

All run in `/Users/knimf/BADMINTON-ROBLOX-wt/sonnet-W1` at `ced672a`:

- `lune run tests/run`: 296 passed, 0 failed
- `luau-lsp analyze src/shared tests`: 0 errors
- `rojo sourcemap -o sourcemap.json` + `luau-lsp analyze --platform=roblox --definitions=$HOME/.local/share/luau-lsp/globalTypes.d.luau --sourcemap=sourcemap.json --ignore='**/vendor/**' src/server src/client src/first`: 0 errors (sourcemap deleted)
- `rojo build -o /tmp/xw1.rbxl`: OK (output deleted)

APPROVE ced672a
