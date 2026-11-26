# Review: `agent/sonnet-C1` (`db6a2d5`)

## Standards

- Owned files only: `src/server/{Courts,Match.server,Career.server}.luau`, `src/client/CareerUI.client.luau`, `src/shared/{Economy,CareerFlow}.luau`, `tests/{economy,careerflow}.spec.luau`.
- `--!strict` at the top of every changed file; `src/shared/{Economy,CareerFlow}.luau` remain pure Luau with no Roblox globals.
- No deprecated Roblox APIs (`task.spawn`, `task.delay`, `os.clock`, `Random.new()`, `TextButton.Activated`, `ContextActionService:BindActionAtPriority`).

Findings:

- `src/server/Career.server.luau:128-131` - JUDGEMENT - Unfinished career matches are not recorded (allowing a player to leave mid-match and replay a losing round) - Acceptable for v1 as a disconnect-safe default (and clearly messaged to the player), though once competitive integrity matters for career unlocks, leaving a career match intentionally should count as a loss or forfeit.
- `src/client/CareerUI.client.luau:686-702` - JUDGEMENT - After a career match finishes, `MatchSession` fires `MatchEnded` (opening `MatchResultGui` at `DisplayOrder = 6`), and 3.5 s later `CareerChanged` opens `CareerGui` (`DisplayOrder = 11`) with the career result card - Works without blocking (`CareerGui` sits cleanly above `MatchResultGui`), though suppressing or auto-closing `MatchResultGui` for career matches would avoid showing two victory cards back-to-back.
- `src/server/Career.server.luau:194-199` - JUDGEMENT - `play()` does not wrap `MatchSession.start(...)` in `pcall` (unlike `Match.server.luau:82`) - If `MatchSession.start` ever threw unexpectedly, `careerAction.OnServerInvoke` would propagate the error to the client (handled by `CareerUI`'s `pcall`, so no state corruption, but wrapping `MatchSession.start` in `pcall` keeps server error logging consistent with `Match.server`).

## Spec

- **Security & validation (`Career.server.luau`, `CareerFlow.luau`)**: `CareerAction` enforces per-player rate limiting (`4 req / 1 s`, cleaned on `PlayerRemoving`), rejects unloaded profiles (`"loading"`), validates argument types, and blocks all mutating actions (`create`, `stats`, `enter`, `abandon`, `play`) while `active[player] ~= nil or Courts.sessionOf(player) ~= nil` (cannot play two matches at once or edit career mid-match). `create` uses `player.DisplayName` (never client-supplied names) and validates stats against `Sim.STAT_BUDGET` (`20`, integers `0..10`); `stats` locks gender/body and validates against `20 + earnedPoints`; `enter` verifies unlocked tier (`Career.canEnter`), gender-compatible event (`CareerEvents.eventsFor`), and server-generated seed. No client action can submit or alter match results — results come exclusively from `MatchSession`'s server-side `onEnd` callback (`onMatchEnd`).
- **Profile preservation & validation (`Economy.luau`)**: `Economy.buy`/`equip`/`restring` (`with()`) and every `CareerFlow` transition use `table.clone(p)`, preserving `coins`, `owned`, `bag`, `purchases`, and career fields with no wipes. `Economy.validProfile` accepts older saves without `character`/`career`/`tournament` (`nil`) and rejects malformed characters (out-of-budget stats, floats, NaN, out-of-range `earnedPoints`, bad gender/body/name), invalid `career`, or a `tournament` without a character or for a locked tier.
- **`Courts.luau` & `Match.server.luau`**: Cleanly extracts `sessions`, `byPlayer`, `InUse` attribute, `Heartbeat` loop with `pcall` safety and per-player leaver cleanup, `claim`/`release`/`sessionOf`/`sessionAt`/`freeCourt`/`onChanged`. Keeps existing `Play vs Bot` and `Practice with Coach` behaviour intact and ensures a player can be in only one session at a time across all entry points.
- **Kiosk placement (`Career.server.luau:41-76`)**: `CareerDesk` sits at `x = 5.2, z = 58.5` (`y = 0.16`) on the east side of the covered walkway (`x ∈ [3.85, 6.2]`, `z ∈ [56.3, 60.7]`, height `7.385`), clearing the east curb/glass (`x = 7.15`), pillar (`z = 61.2`), and canopy (`y = 14.4`), leaving 11 studs of open walkway (`x = -7.15..+3.85`).
- **Builder decisions**: Unfinished matches not recorded (noted above); `CareerFlow.scoreString` gracefully supports future `gameScores` while working with today's single-score `MatchSession.Result`; blocking stat edits during an active tournament keeps the bracket snapshot consistent; idempotent `Economy.unlock` with diff-based `report.rackets` handles repeat tier wins cleanly.
- **Tests**: `tests/careerflow.spec.luau` and `tests/economy.spec.luau` thoroughly cover every rule and edge case; each test asserts concrete invariants that would fail if its rule broke.

## Checks

All run in `/Users/knimf/BADMINTON-ROBLOX-wt/sonnet-C1` at `db6a2d5`:

- `lune run tests/run`: 347 passed, 0 failed
- `luau-lsp analyze src/shared tests`: 0 errors
- `rojo sourcemap -o sourcemap.json` + `luau-lsp analyze --platform=roblox --definitions=$HOME/.local/share/luau-lsp/globalTypes.d.luau --sourcemap=sourcemap.json --ignore='**/vendor/**' src/server src/client src/first`: 0 errors (sourcemap deleted)
- `rojo build -o /tmp/xc1.rbxl`: OK (output deleted)

APPROVE db6a2d5
