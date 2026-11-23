# Review: `agent/sonnet-S3` (commit `782b9cd`)

Replaces the six fictional archetypes with three free starters, twelve spec-based rackets across four tiers (with national/masters marked `robux = true`), spec-derived 3D shapes in `RacketModel`, 15 tier-grouped stands in `World.server.luau`, and tier-grouped UI + `"Robux soon"` state in `ShopUI.client.luau`. Reviewed against `.orchestra/briefs/S3.md`, the owner's starter/Robux update, and `.coord/research/racket-specs.md`.

## Standards

- `--!strict` at line 1 of every modified file.
- Pure Luau in `src/shared/` (no Roblox globals, no Lune libraries, no `math.random`).
- Brand/model hygiene: case-insensitive grep across `src/`, `tests/`, and `docs/` for `Yonex|Victor|Li-Ning|Astrox|Nanoflare|Arcsaber|Thruster|Auraspeed|DriveX|Axforce|Halbertec|Bladex|Ryuga` returned **0 matches**.
- Colourways in `src/server/RacketModel.luau:37-134` are original role-based two-colour schemes (beginner soft blue/orange, control green/gold, speed cyan/white, power deep red/charcoal); none copies a real racket.
- No deprecated APIs (`wait`, `spawn`, `delay`).

Findings:
- None (no HARD or JUDGEMENT standards issues).

## Spec

### 1. `effectsFromSpec` & research parity (`EquipmentTuning.luau`)
- Every row of `WEIGHT_FX`, `BALANCE_FX`, `FLEX_FX`, `PROFILE_FX`, and `shaftFx` (`EquipmentTuning.luau:65-87`) matches `.coord/research/racket-specs.md` ("Spec to game stat") verbatim.
- `roundAway` implements half-away-from-zero rounding and clamps each key to `±3` (`SPEC_CLAMP = 3`).
- All 12 tier rackets' stored `RacketSpec` tables match their corresponding research rows (`firstRally`/`easyBreeze`/`rookieGlide` = beginner, `tidecaller`/`keelBalance`/`steadyAnchor` = control, `swiftwingPro`/`gustRunner`/`razorDraft` = speed, `skyfallBreaker`/`emberFang`/`ironCrest` = power), using documented category defaults (`6.5 mm` slim, `6.0 mm` ultra-slim, `6.8 mm` baseline) where the brand does not publish a shaft diameter.

### 2. Starters, loaner, unlocks, prices & `Economy`
- Three free starters (`starterAttack` `"Club Smash"`, `starterControl` `"Club Touch"`, `starterSpeed` `"Club Swift"`) have fixed mild leans (`+1/-1`), `price = nil`, `tier = nil`, `robux = false`, and are owned and bagged (`main`, `spare1`, `spare2`) in `Economy.newProfile()`.
- `courtline` (`"Courtline Standard"`) is loaner-only: absent from `RACKET_ORDER` and `startingOwned()`, rejected by `Economy.validProfile` if present in `owned`, and still spawned cleanly by `Equipment.endRally` when all bag rackets break.
- Unlocks per tier (`UNLOCKS` built dynamically: 3 per tier), coin prices (`club` 200, `regional` 400), and `robux = true` (`national`, `masters`, `price = nil`) match; `Economy.buy`/`buyRacket` refuse Robux-only rackets with `"win its tournament or get it with Robux (coming soon)"`.

### 3. `RacketModel`, `World.server.luau` & `ShopUI.client.luau`
- `RacketModel.build` derives shaft radius from `spec.shaftMm`, compact head (`0.95×`) for `compactAero`, rim section from `spec.profile` (`box` / `hybrid` / `aero`), and extended T-joint for `headHeavy` frames.
- `World.server.luau` builds 15 stands grouped by tier (`starter` + `club` on left wall, `regional` + `national` on right wall, `masters` on back wall left of counter) with tier signs, `OpenShop` prompts, and `RacketId` attributes intact. Checked all bounding boxes in the `38 × 36` interior (`z = 62..98`, `x = -19..19`): zero overlaps between stands, signs, counter (`x = -6.3..6.3`, `z = 91.35..94.25`), `ShopSpawn` (`x = -3..3`, `z = 64.5..68.5`), and walls.
- `ShopUI.client.luau` groups cards by tier with headers, scrolls via `yOf[id]`, and shows the disabled `"Robux soon"` button and unlock/Robux note for `r.robux` frames.

Findings:
- `src/shared/EquipmentTuning.luau:147` - JUDGEMENT - `easyBreeze` sets `maxTension = 25` instead of the research's 4U `24 lbs` - intentionally floored at 25 lbs (documented at L108–109) so every racket accepts the default `medium` (25 lbs) string; sensible pragmatic call.
- `src/server/World.server.luau:291` - JUDGEMENT - `masters` stand 3 (`x = -7.0`) sits `0.7` studs from the counter top (`x = -6.3`) and `1.3` studs behind `club` stand 3 (`z = 93.0` vs `94.3`) - no overlap, just slightly snug in the back-left corner.

## Checks

Run in `/Users/knimf/BADMINTON-ROBLOX-wt/sonnet-S3` with `~/.local/bin` on `PATH`:
- `lune run tests/run`: `Tests: 238 passed, 0 failed`
- `luau-lsp analyze src/shared tests`: 0 errors
- `rojo build -o /tmp/xs3.rbxl` (deleted afterwards): succeeded

APPROVE 782b9cd
