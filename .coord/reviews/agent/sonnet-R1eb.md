# Review: `agent/sonnet-R1eb` (commit `ad58f2a`)

Hooks the R1e equipment model into `Types`, `Physics`, `Shots`, `Sim`, and `Rally`, fixes the three R1e review points, and adds `tests/gear.spec.luau`. Reviewed against `.orchestra/briefs/R1e-b.md`.

## Standards

- `--!strict` at line 1 of every touched/added file.
- Pure Luau in `src/shared/`: no Roblox globals, no Lune libraries, no `math.random` (snap rolls go through `Shots.random`).
- Relative string `require`s throughout (`./...` in `src/shared`, `./t` and `../src/shared/...` in `tests`).
- Only one new tuning constant (`WOBBLE_SPREAD_MAX = 0.5`), placed in `src/shared/EquipmentTuning.luau`.
- No input mutation where old code did not mutate: `Rally.startRally` clones each `Bag`, `Equipment.hit`/`shuttleHit` return new tables, and `Rally.nextEquipment` returns a new `RallyEquipment` without mutating `r.equipment`.

Findings:
- None (no HARD or JUDGEMENT standards issues).

## Spec

### Zero-change guarantee without equipment
Checked every modified line when `drag`/`gear`/`equipment` are `nil`:
- `Physics.luau:46-47`: `k = K * (drag or 1)` evaluates `K * 1 == K` bit-for-bit in IEEE-754 double precision; `drag = nil` omits the key on returned `ShuttleState` tables.
- `Shots.luau:314-322, 356`: `speedMul = 1`, `drag = nil`, `spread` untouched, `cap * 1 == cap` and smash speed `* 1` are bit-for-bit unchanged; zero extra `rng()` draws.
- `Sim.luau:210, 453`: `T.SWEET_RADIUS * 1` and `T.SWING_COOLDOWN * 1` are bit-for-bit unchanged; `HitResult` gains additive `charge` and `weak` fields only.
- `Rally.luau:148, 170, 292`: when `equipment == nil`, `r.equipment` and `r.gear` are `nil`, `stepPlayer` gets `gear = nil`, and `wear(r, hit)` returns immediately without calling `Shots.random()`. All 214 existing tests pass unchanged with identical seeded results.

### Design points 1–5 & builder choices
1. **Shuttle drag (`Physics.luau`, `Types.luau`):** `ShuttleState.drag: number?` carried through all returns in `stepShuttle` and used by `predictLanding` automatically. Clean.
2. **Launch gear & Sim hooks (`Shots.luau`, `Sim.luau`, `EquipmentTuning.luau`):**
   - Smash speed scaled by `(1 + power) * repulsion` inside `math.min(T.SMASH_SPEED_HARD_CAP, ...)` and other shots scaling `cap`: sound choice; preserves the 90 m/s hard cap while letting `+power` and broken-string `0.4` repulsion work naturally.
   - Single spread multiplier `(1 - control) * (1 - touch for net/drop) * (1 + WOBBLE_SPREAD_MAX * wobble)` applied to both angle and depth jitter: clean and matches the brief.
   - Widening only `T.SWEET_RADIUS` with `sweetSpot` and shortening `T.SWING_COOLDOWN` with `swing`: matches the brief directly.
3. **Rally wear & multi-hit broken-string path (`Rally.luau`):**
   - Applying `wear(r, hit)` after fault checks matches "on each counted hit".
   - Using `Shots.random` for `Equipment.hit`'s snap roll keeps all randomness under `Shots.setRandom` for deterministic tests.
   - Active racket as `bag.main` matches `Equipment.endRally`.
   - **Multi-hit broken-string trace:** Confirmed that later hits by the snapped player in the same rally **do** use repulsion `0.4` — `wear(r, hit)` writes `gear[h.side][h.slot].repulsion = Equipment.repulsion(res.strung)` (`0.4`) on `Rally.luau:179`; subsequent `stepRally` ticks pass `r.gear[side][i]` into `stepPlayer` → `makeHit` → `Shots.launchShuttle` where `speedMul = (1 + gear.power) * 0.4` scales `cap` and smash speed, while `Equipment.hit` leaves an already-broken string broken (`snapped = false`) so repulsion remains `0.4` for that player and `1` for everyone else. (Exception: fixed-speed net kills noted below.)
4. **`nextEquipment` & `runRally`:** Adding optional `bots: { near: boolean, far: boolean }?` to `nextEquipment` is a clean solution since `Rally` does not track which sides are bots; `runRally` passes optional `equipment` through.
5. **Three R1e review fixes:** All three applied cleanly (`Economy.luau` removes `Purchase`, `tests/{economy,equipment}.spec.luau` use `require("./t")`, and the starter+Allcourt+medium test checks all five keys individually).

### Tests audit
Every test listed in the brief is present in `tests/gear.spec.luau` and would fail if its underlying rule were broken (drag landing distance & `predictLanding`/`stepShuttle` agreement, smash power speed, broken-string `0.4` cap, control/touch/wobble spread multipliers, rally wear + input immutability, `nextEquipment` bag swap & bot shuttle threshold, and deterministic 10-point 4-bot doubles replay).

Findings:
- `src/shared/Shots.luau:171` - JUDGEMENT - net kill (`byAngle(T.KILL_SPEED, ...)`) does not apply `speedMul` (or `gear.repulsion`) - a player with a snapped string hitting a net kill still launches at full 22 m/s instead of 0.4× repulsion; rare, but scaling `T.KILL_SPEED` by `speedMul` (or `gear.repulsion`) would make broken strings consistent across every shot type.
- `tests/gear.spec.luau` - JUDGEMENT - `Sim.luau`'s `sweetSpot` (`T.SWEET_RADIUS * (1 + gear.sweetSpot)`) and `swing` (`T.SWING_COOLDOWN * (1 - gear.swing)`) hooks have no direct unit tests (nor does a multi-hit snapped-string rally) - not required by the brief's test list, so non-blocking, but adding direct tests for `sweetSpot` and `swing` would catch sign/formula regressions in `Sim.luau`.

## Checks

Run in `/Users/knimf/BADMINTON-ROBLOX-wt/sonnet-R1eb` with `~/.local/bin` on `PATH`:
- `lune run tests/run` (run 1): `Tests: 228 passed, 0 failed`
- `lune run tests/run` (run 2): `Tests: 228 passed, 0 failed`
- `luau-lsp analyze src/shared tests`: 0 errors
- `rojo build -o /tmp/xr1eb.rbxl` (deleted afterwards): succeeded

APPROVE ad58f2a
