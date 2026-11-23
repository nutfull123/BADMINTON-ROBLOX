# Review: `agent/sonnet-R1e` (commit `3bba65d`)

Pure Luau equipment and coin economy layer (`EquipmentTuning`, `Equipment`, `Economy`) and tests, reviewed against `.orchestra/briefs/R1e.md` (with the lead's frame-limit `maxTension` values), `docs/design.md`, `.coord/research/rackets.md` section 5, and `.coord/research/strings.md` sections 5–6.

## Standards

- Scope: `git diff --stat main...agent/sonnet-R1e` adds only the five expected files (`src/shared/EquipmentTuning.luau`, `src/shared/Equipment.luau`, `src/shared/Economy.luau`, `tests/equipment.spec.luau`, `tests/economy.spec.luau`).
- `--!strict` at line 1 of every file.
- Pure Luau in `src/shared/`: no Roblox globals, no Lune libraries, no `math.random` (randomness enters only via `rng: () -> number` in `Equipment.hit`).
- All numbers and tables live in `EquipmentTuning.luau` and are recursively `table.freeze`d.
- Relative string `require`s throughout; no function mutates its inputs.

Findings:
- `src/shared/Economy.luau:15` - JUDGEMENT - `export type Purchase` is declared and exported but unused anywhere - minor dead type; remove or use it.
- `tests/equipment.spec.luau:2` - JUDGEMENT - uses `require("../tests/t")` (also `tests/economy.spec.luau:2`) instead of `require("./t")` used by the other specs - works, just inconsistent with the rest of `tests/`.

## Spec

Checked rules 1–8 against the brief and research tables:
1. **Effects & clamp:** Five keys (`power`, `control`, `sweetSpot`, `swing`, `touch`), 1 point = 2% (`effectPct`), total = `racket + string + tension` clamped to `±4` (`±8%`). All 7 racket archetypes are zero-sum; `courtline` and `allcourt68` are all zero; one-line mapping comment on every entry in `EquipmentTuning.luau`.
2. **Rackets, max tension, unlocks, prices, `premium`:** All 7 archetypes match `rackets.md` section 5; `maxTension` matches the lead's frame limits (`courtline` 28, `galeWhip` 27, `featherShield` 27, `silkCompass` 29, `breezeDart` 29, `thunderRear` 30, `monsoonHammer` 31); unlocks per tier (`club`: Gale Whip/Feather Shield, `regional`: Silk Compass/Breeze Dart, `national`: Thunder Rear, `masters`: Monsoon Hammer) and coin prices (`nil`/300/300/500/500/800/800) match; `premium = false` on all entries.
3. **Strings & tension:** All 6 strings match `strings.md` sections 5–6 for gauge, `baseWear` (0.06/0.09/0.09/0.13/0.18/0.11), and restring cost (30/40/50/50/60/60). Tensions (`low` 22 / 0.75× / `sweetSpot +1, control -1`; `medium` 25 / 1.0× / all 0; `high` 29 / 1.5× / `control +2, sweetSpot -1`) match, and `Equipment.strung` refuses `t.lbs > r.maxTension`.
4. **Wear, drift, snap:** `baseWear * tensionMult * shotMult * qualityMult` matches (`net`/`drop`/`serveShort` 0.6, `clear`/`drive`/`lift`/`basic`/`serveLong` 1.0, `smash` `1.0 + 0.8 * charge`; `perfect`/`normal` 1.0, `weak` 3.0); condition starts at 100 and clamps at 0; tension drifts down 1.5 lbs linearly with lost condition. Snap is 0 while `condition > 25`, rises linearly from 0 (at 25) to 2% (at 1) on `weak` hits and `smash` with `charge > 0.5`, and is 100% at `condition <= 0`.
5. **Broken string & bag:** `REPULSION_BROKEN = 0.4` and `repulsion(s)` returns `0.4` when broken, `1` when intact. Bag swap order (`main` intact -> stay; else `spare1`, else `spare2`, else free loaner `courtline` + `ironweave70` at `medium`, condition 100) and `forSave` stripping loaners match.
6. **Shuttle:** Starts at 100; hit costs `weak` 8, `normal` 1, `perfect` 0 (clamped at 0); `shuttleDrag` 1.0 → 1.15; `shuttleWobble` 0 → 1; `botWantsNewShuttle` true strictly below 40.
7. **Coins:** Win +40, loss +25; placement bonus 50/100/150/200 (champion) and half (finalist); failed `buyRacket`/`restring` never make balance negative; loaner cannot be restrung.
8. **Immutability:** Plain tables throughout; inputs cloned before any update.

Findings:
- `src/shared/Equipment.luau:131-134` - JUDGEMENT - when no intact spare remains, `endRally` overwrites `out.main = loaner()`, discarding the broken racket that was in `main` (even if `spare2` was empty) - when `forSave(out)` later strips the loaner, the player's broken `main` racket is lost from the bag instead of remaining available to restring in the lobby. Worth addressing before R4 saves (e.g. track active/loaner separately or preserve the displaced broken racket).
- `tests/equipment.spec.luau:97-100` - JUDGEMENT - `"the starter with Allcourt at medium is all zero"` checks only `e.power + e.control + e.sweetSpot + e.swing + e.touch == 0` - a zero-sum non-zero bug in `TENSIONS.medium.effects` (e.g. `power = 1, control = -1`) would still pass all tests; checking each key equals `0` would actually prove the rule. Every other test in `equipment.spec.luau` and `economy.spec.luau` genuinely exercises and proves its rule.

## Checks

Run in `/Users/knimf/BADMINTON-ROBLOX-wt/sonnet-R1e` with `~/.local/bin` on `PATH`:
- `lune run tests/run`: `Tests: 214 passed, 0 failed`
- `luau-lsp analyze src/shared tests`: 0 errors
- `rojo build -o /tmp/xr1e.rbxl` (deleted afterwards): succeeded

APPROVE 3bba65d

Lead note (claude): the Equipment.luau:131 point loses only the broken strung instance; ownership lives in Economy's `Owned` set, so the racket can be restrung later. Kept for R4 saves. The other three JUDGEMENT points (unused Purchase type, `../tests/t` requires, medium-tension test checking only the sum) go into R1e-b.

APPROVE 3bba65d
