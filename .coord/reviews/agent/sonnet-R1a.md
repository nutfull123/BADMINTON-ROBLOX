# Cross-review — agent/sonnet-R1a @ 4f54794

Task R1a: port `src/types.ts`, `src/rules/index.ts` (+ tests) and `src/physics/index.ts` (+ test) from the web
reference (`/Users/knimf/BADMINTONGAME`) to pure Luau in `src/shared`, with ported tests.

Reviewer: opencode (read-only: no source file edited, nothing committed). Reference read at the same time:
`src/types.ts`, `src/rules/index.ts`, `src/rules/index.test.ts`, `src/rules/format1x15.test.ts`,
`src/physics/index.ts`, `src/physics/index.test.ts`.

Verdict: no HARD issue on either axis, no missing module or test case, all checks pass — see the last line.

## Standards

No HARD findings: exactly the five allowed files changed (`Types.luau`, `Rules.luau`, `Physics.luau`,
`tests/rules.spec.luau`, `tests/physics.spec.luau`), the two Smoke files deleted, the `.gitkeep` merge added
nothing else; `--!strict` is the first line of all five; `src/shared` contains no Roblox globals and no Lune
libraries; requires are relative strings (`require("./Types")`, `require("./t")`,
`require("../src/shared/Rules")`).

- tests/rules.spec.luau:17-40 — JUDGEMENT — deep equality is done by serialising both tables to a sorted-key
  string and comparing strings — a mismatch prints one unreadable line instead of the differing key, and the
  numeric/string key fallback (`val = v[tonumber(k)]`, line 30) cannot tell key `1` from key `"1"`. A real
  structural compare belongs in `tests/t.luau` (shared file: claim it through claude).
- src/shared/Types.luau:15 — JUDGEMENT — `export type Slot = number` documents 1|2 only in a comment — Luau
  cannot express the literal union, but nothing then stops a future 0 leaking in from a copied web snippet and
  type-checking clean. Two named constants (`Slot.one = 1`) or an assert in `serverSlot`/`receiverSlot` would
  make the one rule this port turns on fail loudly.
- src/shared/Physics.luau:42-79 — JUDGEMENT — `stepShuttle` allocates two fresh tables (`nv`, `np`) per
  substep, and `predictLanding` runs 1200 substeps per call — invisible in the browser, but this is on the
  Roblox server tick path per shuttle, where allocation pressure shows up as GC spikes. Keep the port faithful
  now; add a scratch/reuse variant when the authoritative match loop (R4) lands.
- src/shared/Rules.luau:14-37 — JUDGEMENT — `FORMAT_3X15/3X21/1X15` are exported unfrozen while
  `Physics.COURT` is frozen — asymmetric hardening; `createMatch` clones the config anyway, so freezing the
  three formats costs nothing and stops a client module from editing the default format in place.
- src/shared/Rules.luau:85-88 — JUDGEMENT — `completedGames` is copied element by element right above
  `table.clone(state.score)` / `table.clone(state.gamesWon)` — behaviour matches the TS spread (shallow), so
  not a bug, just one function using two idioms for the same thing; `table.clone` reads better and is the
  pattern the port notes claim.
- tests/rules.spec.luau:14,339-353 and tests/physics.spec.luau:10-11 — JUDGEMENT — up to 143 characters on
  data-table lines — the repo carries no `stylua`/`selene` config, so this breaks no rule; it is only harder to
  scan the worked-example table next to its comments.

## Spec

No HARD findings and nothing missing: `Rules.luau` and `Physics.luau` are line-for-line equivalents of the
TypeScript, and every TS `it` exists with the same inputs and numbers (27 rules cases: 24 in
`index.test.ts` + 3 in `format1x15.test.ts`; 12 physics cases — 39 total, which is what the runner reports).

Checked item by item against the reference:

- Deuce and cap (`Rules.luau:50-62`): cap tested first on the raw score, then `own >= pointsToWin and
  own - other >= 2`, loop order near→far — identical, including that `deuceAt` stays declarative only.
- Interval (`Rules.luau:119-129`): fired on the rally where `leadBefore < intervalAt` and the new maximum
  reaches `intervalAt`, so once per game; identical.
- Change of ends in the deciding game (`Rules.luau:123-129,141-142`): `#completedGames == gamesToWin*2-2`
  flips ends at the interval and every game always flips them — identical for 3x15, 3x21 and 1x15.
- 1x15 (`Rules.luau:30-37`): `gamesToWin = 1` makes the single game the deciding one, so ends change at 8 and
  the match ends 15-0/16-14/21-x exactly as `format1x15.test.ts` expects.
- Doubles service courts and partner swaps (`Rules.luau:110-117,135-139,150-166`): swap only when the serving
  side wins, serve from the right on an even own score, `rightCourt` reset to slot 1 each side on a new game,
  `serverSlot`/`receiverSlot` return the same-named diagonal partner — identical, and the 8-rally Law 11 worked
  example plus the N1→F2→N2→F1 cycle are both ported with the same rallies.
- Physics (`Physics.luau:17-21,42-79,84-105,108-127`): same constants (6.7 / 2.59 / 3.05 / 1.98 / 5.94 /
  1.524 / 1.55, G 9.81, VT 6.8, MAX_SUB 1/240, net half width 3.05), same substep count `ceil(dt/MAX_SUB-1e-9)`,
  same semi-implicit step, same net-then-floor test order, same interpolation, same `predictLanding` 5 s cap,
  same inclusive line calls and the same `plusX` service-box geometry including the doubles long service line.
- Deliberate differences, each applied consistently: `Slot` 1|2 (`otherSlot` 1↔2, `rightCourt` `{1,1}`,
  singles slots 1, tests assert 1/2 and never 0 — no 0-based slot survives anywhere); null→nil
  (`winner`, `score`, `winner`/`string?` fields); nil-as-false for the optional `doubles` arguments
  (`doubles == true` in `createMatch`, `serviceBox`, used through `isInServiceBox`); `Math.hypot` →
  `math.sqrt` of the sum of squares (equal to double precision for these inputs); `COURT` frozen; shallow
  `table.clone`/manual copy wherever the TS spread; ids/counts (`CareerProgress.unlocked`, `best`) keep the web
  numbers and 1-based indexing is documented on `BracketMatch`, `Tournament.rounds[1]`, `Entrant.players[1]`.

- src/shared/Types.luau:135 — JUDGEMENT — `best: { [TierId]: number }` claims every tier key exists, but the
  web type is `Partial<Record<TierId, number>>` and an unplayed tier must read as absent — `{ [TierId]: number? }`
  is the faithful translation. Nothing consumes it yet, so fix it before the career port rather than after.
- src/shared/Types.luau:1-13 — JUDGEMENT — `types.ts` also holds `Character`, `SaveData`, `WorldView`,
  `AimView`, `MatchSettings` and the settings/account types; dropping them is stated in the header and correct
  for R1a (pure game modules only), but `Character`/`SaveData` are needed by the career + DataStore work (R4)
  and `WorldView` by the client (R2) — keep them on the follow-up list so they are not re-invented separately.
- tests/physics.spec.luau:26-41 — JUDGEMENT — the only numeric guards on flight are the loose bounds inherited
  from the TS test (6.7–6.9 m/s, `z < -4`, "within 1 cm") — a future constant or integrator tweak would drift
  and still pass. My differential run today (see Checks) proves parity now, but it is not in the repo; pin one
  golden landing, e.g. `predictLanding({pos={0.5,2.2,5}, vel={1,12,-14}}) = {x = 1.041662807714, y = 0,
  z = -2.583279307997}`, so the port cannot silently diverge.
- src/shared/Rules.luau:43-45 — JUDGEMENT — `otherSlot` returns 1 for any input that is not 1 (the web returns
  0 for anything that is not 0) — harmless for valid slots, but it silently repairs a 0-based leak instead of
  failing, which is exactly the mistake this port is most exposed to; a `Slot` assert would be louder.

## Checks

- `git -C /Users/knimf/BADMINTON-ROBLOX diff --name-status main...agent/sonnet-R1a` — `A src/shared/{Types,
  Rules,Physics}.luau`, `A tests/{rules,physics}.spec.luau`, `D src/shared/Smoke.luau`, `D tests/smoke.spec.luau`;
  `git diff main agent/sonnet-R1a --stat` shows the same seven paths, so the branch is main + this port only.
  Commit 4f54794 (merge of main) adds only `src/client/.gitkeep` and `src/server/.gitkeep`; no dangling `Smoke`
  reference is left anywhere.
- Headers/purity — `head -1` on the five files: `--!strict` everywhere. `grep` for
  `game`/`workspace`/`Instance`/`Enum`/`Vector3`/`CFrame`/`task.`/`@lune`/`@roblox`/`script`/`tick(` in
  `src/shared/*.luau`: no match.
- `lune run tests/run` in `/Users/knimf/BADMINTON-ROBLOX-wt/sonnet-R1a` — `Tests: 39 passed, 0 failed`.
- `rojo build -o /tmp/xr1a.rbxl` in the same worktree — `Built project to xr1a.rbxl`; the file was deleted
  afterwards.
- Differential run (temporary, outside both repos, deleted): node 26 type-stripping executed the reference
  `src/physics/index.ts` and `src/rules/index.ts`, and Lune executed the branch's `Physics.luau`/`Rules.luau`,
  over the same inputs — 5 `predictLanding` states, a 36-step 80 m/s smash trace, 4 `serviceBox` results, and 4
  match simulations (8-rally doubles worked example, 30-rally doubles, 16-rally 1x15, 48-rally 3x21 mixed, plus
  the same mixed run in singles), comparing score, server, serviceCourt, serverSlot, receiverSlot, rightCourt,
  endsSwapped, intervalNow and winner with the TS slots shifted +1. Outputs are identical to 12 decimal places,
  including the three landing points, so the "exactly like the TypeScript" requirement is verified numerically
  as well as by reading.
- Test-case parity — each TS `it` maps to one Luau `T.it` with the same setup and numbers (rules 27/27,
  physics 12/12); counts match the runner's 39, so nothing was dropped or invented.
- Repo untouched — `git status --porcelain` in the worktree was empty before and after the review; no source
  file edited, no commit created.

APPROVE 4f54794
