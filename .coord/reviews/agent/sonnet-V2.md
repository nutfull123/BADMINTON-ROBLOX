# Review: `agent/sonnet-V2` (`0a46005`)

## Standards

- Owned files only: `src/shared/Officials.luau`, `src/shared/Drills.luau`, `tests/officials.spec.luau`, `tests/drills.spec.luau`.
- `--!strict` at the top of every file; both `src/shared/` modules are pure Luau with no Roblox globals.
- No deprecated APIs.

Findings:

- `tests/officials.spec.luau:142-150` - JUDGEMENT - The 20,000-trial on-the-line error-rate test passes `Shots.defaultRandom` (unseeded `math.random`) - Tolerance is `0.015` (~7σ so flake probability is negligible), but using a deterministic LCG here would keep the test suite 100% reproducible across runs.
- `tests/officials.spec.luau:186-192` - JUDGEMENT - Input-state immutability is asserted for a successful challenge (`line 183`) but not for an unsuccessful challenge - `Officials.challenge` clones `state` (`Officials.luau:177`) before decrementing, so behaviour is correct; asserting `c.far == 2` on the unsuccessful case as well would directly lock in the non-mutation guarantee on the mutating branch.

## Spec

- Umpire calls (`Officials.opening`, `Officials.calls`, `Officials.scoreCall`): matches BWF umpire wording — `"Love all, play"` at opening and start of next game, server's score first, `"Love"` for 0, `"<n> all"` / `"Love all"` for ties, `"Service over"` on side-out, `"Game point"` / `"Match point"` via `Rules.awardRally` (correctly omitted at 20-all / deuce, and handles cap and 1×15 deciding game), `"Interval"` at 8 in games to 15 and 11 in games to 21 via `after.intervalNow` (once per game), `"Game won by <side>"`, `"Match won by <side>"`, `"Fault"` first for `"fault"` and `"serve-fault"`, and silent after `before.winner ~= nil`.
- Line-call error model (`Officials.lineCall`, `Officials.nearestLine`): always right at or beyond 4 cm (`LINE_SURE_M = 0.04`), linear probability up to 10% (`LINE_MAX_ERROR = 0.10`) at 0 cm, randomness injected via `rng` argument; uses `Physics.COURT` and `Physics.serviceBox` matching `Rally.judgeFloor` for singles, doubles, and service boxes (centre line, side line, short service line, back / long service line).
- VAR (`Officials.newChallenges`, `Officials.challenge`, `Officials.rollover`, `Officials.reviewView`): 2 challenges per side per game, successful challenge keeps count, unsuccessful loses 1 for that side only, 0 remaining cannot overturn, `rollover` resets counts on a new game, input state never mutated, `reviewView` returns `{ landing, line, distanceMm, verdict }`.
- Drills (`src/shared/Drills.luau`, `tests/drills.spec.luau`): faithful 1-to-1 port of `/Users/knimf/BADMINTONGAME/src/tutorial/{drills,state,tutorial.test}.ts` — identical 8 drill ids/order, `SUCCESSES_TO_PASS = 3`, `MOVE_SPOTS`, `FEED_STATS`, feed specs, pass predicates, state machine (`recordAttempt`, `skip`, `replay`, `target`, `current`) with 1-based drill index and 0-based `successes`, plus concise 1–2 line English coach `tip` on every drill. Tests are ported 1-to-1 (plus a tip/instruction check) and each test would fail if its underlying rule broke.

## Checks

All run in `/Users/knimf/BADMINTON-ROBLOX-wt/sonnet-V2` at `0a46005`:

- `lune run tests/run`: 295 passed, 0 failed
- `luau-lsp analyze src/shared tests`: 0 errors
- `rojo sourcemap -o sourcemap.json` + `luau-lsp analyze --platform=roblox --definitions=$HOME/.local/share/luau-lsp/globalTypes.d.luau --sourcemap=sourcemap.json --ignore='**/vendor/**' src/server src/client src/first`: 0 errors (sourcemap deleted)
- `rojo build -o /tmp/xv.rbxl`: OK (output deleted)

APPROVE 0a46005
