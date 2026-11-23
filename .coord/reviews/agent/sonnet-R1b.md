# Review: agent/sonnet-R1b @ c6ce59c (reviewer: opencode)

Port of the web repo's `src/sim` (`index`, `shots`, `assist`, `footwork`, `bot`, `tuning`) to Luau,
plus the matching specs. The diff against the merge-base with `main` (4f54794) is exactly the stated
13 paths: `A src/shared/{Tuning,Sim,Shots,Assist,Footwork,Bot}.luau`, `A tests/{sim,swing,body,assist,footwork,bot}.spec.luau`,
`M src/shared/Types.luau` (+9 lines, `AimView` only, additions only) — 3,378 insertions, 0 deletions.
The branch is four commits behind `main` (owner decisions in `docs/design.md`, `.coord` research and the
R1a review), so plain `git diff main HEAD` also shows those paths as reverted; that is branch age, not a
change made here. Read-only review: no file edited, no commit created.

## Standards

- src/shared/Sim.luau:85-109 - JUDGEMENT - `SimPlayer` repeats all 11 `PlayerState` fields instead of
  `PlayerState & { swing: Swing?, ... }` - the web's `interface SimPlayer extends PlayerState` keeps one
  list, and every `createPlayer`/`stepPlayer` path returns the duplicated type; a field added to
  `Types.PlayerState` alone would still type-check, so the copy is the one place the two can drift.
- src/shared/Sim.luau:155 - JUDGEMENT - `slot = slot or 1` only replaces `nil`: an explicit `0` passes
  straight through, because `0` is truthy in Luau - the web default was `0`, so `createPlayer` is exactly
  the function most likely to be handed a stale 0-based slot, and it would then create slot 0 silently and
  break the invariant `Bot.luau:242,247` sorts on; `if slot == nil then slot = 1 end` (or an assert)
  fails loudly instead. No caller in the tree passes 0 today.
- src/shared/Sim.luau:137,439,469 and src/shared/Assist.luau:31,45,48 and src/shared/Bot.luau:171,383,389 -
  JUDGEMENT - the new `--!strict` modules do not pass `luau-lsp analyze` (10 unique locations, reported
  twice each) - seven of them are the same exact-table mismatch in `T.heightOf(s: { body: string, gender:
  string })`: Luau has no `Pick<Stats, ...>`, so passing a `Stats` is rejected; `Swing.lift: boolean` gets
  `false | true` from `lift = diving` (Sim:439); `local choice = bot.serveChoice` widens to `string` after the
  nil guard and no longer fits `release/charging: ShotType?` (Bot:383,389). None change runtime behaviour
  (the suite is green), and `main`'s own `Rules.luau` already reports 5 of the same class, so this is not a
  regression - but `docs/design.md` on `main` now lists `luau-lsp analyze` as a check for every task, and
  `heightOf(s: Stats)` alone fixes seven of the ten.
- tests/bot.spec.luau:290,348,349 and tests/swing.spec.luau:58 - JUDGEMENT - five more analyzer errors, all
  string-literal widening (`court` out of `{ "right", "left" }`, the `{ -8, true } / { 8, false }` cases,
  `local sd = side or "near"`) - no behavioural effect; annotate the locals if the `luau-lsp` gate is
  enforced on tests.
- tests/run.luau:9-13 with tests/body.spec.luau:189 - JUDGEMENT - every spec is required into one Lune VM,
  so body.spec's `Sim.setRandom(() -> 0.5)` is still in force for bot/footwork/sim/swing, whereas vitest
  isolates each test file - nothing today reads the default RNG (every `createBot` in the specs passes an
  explicit rng), so the run is deterministic, but a later spec that leans on real randomness would silently
  play at 0.5; reset the RNG after that test or run each spec in its own process.
- tests/t.luau:34 - JUDGEMENT - `T.near` fails only when `|diff| > eps`, so a diff exactly equal to `eps`
  passes while `toBeCloseTo(digits)` requires `< 0.5*10^-digits` - the translated eps values (0.05, 0.5,
  5e-6, 5e-7) are exactly those thresholds, so only the boundary differs; harmless, noted for the record.
- src/shared/Bot.luau:83-90 - JUDGEMENT - `cfgOf` returns the `hard` tuning for any level that is not
  `"easy"`/`"medium"`, where the web's `BOT_TUNING[level]` would be `undefined` and throw - a typo'd level
  plays at hard strength instead of failing; an assert is the louder translation.

## Spec

- src/shared/Sim.luau:565-567 and src/shared/Assist.luau:57-60 - JUDGEMENT - the zero-length guard is
  `if len == 0` where the web writes `Math.hypot(...) || 1` - with a NaN direction the web falls back to 1
  and the port keeps NaN; unreachable from any finite intent or shuttle (and no test constructs one), so
  every defined input matches, but `|| 1` is the faithful form.

Everything else matched the TypeScript:

- `Tuning.luau` carries every `tuning.ts` constant with the identical name and value (script-compared, 135
  entries, no extras or missing); `heightOf` is the only function, as upstream.
- `Shots`, `Sim`, `Assist`, `Footwork`, `Bot` line up loop-for-loop and guard-for-guard with
  `shots.ts` / `index.ts` / `assist.ts` / `footwork.ts` / `bot.ts`: same `recoverBetweenPoints`, swing
  table, dive/get-up, footwork timers, lunge, assist modes, `aimView`, serve flick and doubles formation
  logic, and the same constants (`AIM_REACH_EXTRA = 0.3`, `SHOULDER_FACTOR = 0.82`, …) where the web keeps
  them local. `BOT_TUNING` has the identical shape (flat base plus `easy`/`medium`/`hard`) and values.
- Port notes judged: slots are 1/2 throughout (`createPlayer` default 1, `Bot.luau` sorts on `slot`, the
  only array subscript in the new modules is `opps[1]`; no `[0]` anywhere); `null` became `nil` and every
  other `??` became `or` with the left side a table, string or number, so the only boolean case
  (`diveSwung ?? false`) still yields `false`; `Math.round` is used just for the 4..12 get-up presses, where
  `floor(x + 0.5)` is exact and no `-0` case exists; hidden state (`swing`, `swingCooldown`, `diveT`,
  `diveDir`, `diveSwung`, `fw`, `fwCycle`, `fwIncoming`, `splitT`, `splitDur`, `boostT`, `lungeT`,
  `lungeDur`, `recoverT`) sits on the player as in the web's `SimPlayer`; `Shots.defaultRandom` is a
  clock-seeded LCG with the same 1664525/1013904223/2^32 constants as the spec's `makeLcg`, and the product
  stays below 2^53 so double arithmetic is exact.

## Checks

- `lune run tests/run` in `/Users/knimf/BADMINTON-ROBLOX-wt/sonnet-R1b` - `Tests: 130 passed, 0 failed`
  (91 here + R1a's 39).
- `rojo build -o /tmp/xr1b.rbxl` in the same worktree - `Built project to xr1b.rbxl`, 40,929 bytes; the file
  was deleted afterwards.
- Reference suite for comparison: `npx vitest run src/sim` in the web repo - 6 files, 91 passed, so the
  Luau specs cover 100% of the ported sim tests.
- Test-case parity - extracted the `it(...)` names from each TS file and the `T.it("...")` names from the
  matching spec: sim 11/11, swing 24/24, body 17/17, assist 11/11, footwork 12/12, bot 16/16; both
  set differences are empty, so nothing was dropped or invented, and the runner's 130 = 91 + 39.
- Numbers per test - a number-multiset diff per `it` was reviewed; the only differences are the intended
  0→1 slot renumbering in the doubles specs, `i < N` loops written as `for 0, N-1` (same iteration count),
  and the `toBeCloseTo(digits)` → `5*10^-(digits+1)` eps; no test moved a threshold or an input.
- Headers and purity - `head -1` on all 12 new files: `--!strict`. `grep` for `@lune`, `game`,
  `workspace`, `Instance`, `Enum`, `Vector3`, `CFrame`, `script`, `tick(`, `math.random`, `Random.new` in
  the six modules: no match (the only hits were the words "game" inside comments). `Shots.luau:22` uses
  `os.time`/`os.clock`, which are plain Luau, not Roblox globals.
- Requires - all relative strings (`require("./Tuning")`, `require("../src/shared/Sim")`); no aliases, no
  absolute paths, no Lune libraries in the modules (only the pre-existing `tests/run.luau` uses `@lune/*`).
- Scope - `git diff --name-status main...HEAD` lists exactly the 13 files above; `src/shared/Types.luau` is
  additions only (`+9`, the `AimView` type); `git status --porcelain` in the worktree was empty before and
  after the review.

APPROVE c6ce59c
