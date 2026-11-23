# Review: `agent/sonnet-R1c` (commit `1260697`)

Port of `Rally` (`src/game/rally.ts`) and `Teams` (`src/game/teams.ts` + `PRESETS` from `src/ui/model.ts`) with their tests.

## Standards

- Scope: `git diff --stat main...agent/sonnet-R1c` touches only the four expected new files (`src/shared/Rally.luau`, `src/shared/Teams.luau`, `tests/rally.spec.luau`, `tests/teams.spec.luau`).
- `--!strict` is present at line 1 of all four files.
- Pure Luau in `src/shared/`: no Roblox globals, no Lune libraries, no `math.random` (`Teams.buildTeams` defaults to `Shots.defaultRandom`).
- All module imports use relative string `require` paths (`./...` in `src/shared`, `../src/shared/...` and `./t` in `tests`).

Findings:
- `src/shared/Rally.luau:80-81` - JUDGEMENT - `receiverPartnerZ` and `serverPartnerZ` are computed into locals before the return table with no explanatory comment - without a brief note explaining that this works around a Lune 0.11.1 / Luau bytecode compiler bug on nested table constructors, a future cleanup could inline them back and silently re-introduce the bug.

## Spec

All exported functions and constants match the TypeScript reference one-to-one with consistent 1-based slots (`3 - slot` for doubles partner, `nil` in singles):

- `src/shared/Rally.luau`: `STEP` (`1/120`), `SERVE_FEET_MARGIN` (`0.12`), `serveSpots`, `startRally`, `aimServe`, `judgeFloor`, `placeFeet`, `serveStance`, `stepRally` (with and without optional `seen` `ShuttleView` lag compensation), `botContext`, `runRally`.
- `src/shared/Teams.luau`: `PRESETS` (`tall` 3/8/3/6, `balanced` 5/5/5/5, `short` 8/3/4/5), `isDoubles`, `buildTeams` (fixed `BODIES` order matching `Object.keys(PRESETS)`, `human` preserved by reference in `near[1]`, `given.partner` and `given.opponents` cloned when provided).
- `tests/rally.spec.luau`: all 20 test cases from `src/game/rally.test.ts` ported with identical numbers (and 1-based slots), plus 1 added test covering the optional `seen` view (21 tests total).
- `tests/teams.spec.luau`: all 6 test cases from `src/game/teams.test.ts` ported with identical numbers.

### Investigation of the `serveSpots` oddity

- **Real cause:** It is a Luau bytecode compiler / VM register-allocation bug in **Lune 0.11.1**, NOT a Luau syntax, precedence, shadowing, nil/string, or `setRandom` issue.
  - When `rz = 3.5` and `PARTNER_BEHIND = 1.8` are both compile-time constants, `rz + PARTNER_BEHIND` constant-folds to `5.3`, so `-s * (rz + PARTNER_BEHIND)` compiles to unary negation + constant multiply (`MULK`) inside the 4th nested table constructor (`receiverPartner = { x = x, y = 0, z = -s * (rz + PARTNER_BEHIND) }`).
  - Reproduced directly in Lune 0.11.1: when `rz` is a local constant (`local rz = 3.5`), the inline nested table constructor clobbers the operand register of `-s * 5.3` so it multiplies `5.3` by whatever stale value happens to occupy that register — producing `0` (`0 * 5.3 = 0`, matching what the builder observed), `13.78` (`2.6 * 5.3`), or `-5.3` (`-1 * 5.3` regardless of `s`) depending on surrounding locals. Making `rz` a non-constant parameter or evaluating `receiverPartnerZ` outside the nested table constructor eliminates the clobbering.
- **Is the current code correct for every input?** Yes. Computing `receiverPartnerZ` and `serverPartnerZ` into locals before `return { ... }` evaluates the arithmetic outside the nested table-constructor register stack. Verified directly by calling `Rally.serveSpots(server, court, doubles)` across all 8 `(server, court, doubles)` combinations repeated 5 times each (40 calls): **0 failures**.

## Checks

Run in `/Users/knimf/BADMINTON-ROBLOX-wt/sonnet-R1c`:
- `lune run tests/run` (run 1): `Tests: 157 passed, 0 failed`
- `lune run tests/run` (run 2): `Tests: 157 passed, 0 failed`
- `lune run tests/run` (run 3): `Tests: 157 passed, 0 failed`
- `luau-lsp analyze src/shared tests`: 0 errors
- `rojo build -o /tmp/xr1c.rbxl` (deleted afterwards): succeeded

APPROVE 1260697
