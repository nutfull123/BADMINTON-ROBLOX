# Cross-review: agy branch (a3ad4d4) — R1d career port to Luau — by Sonnet

## Standards
- Scope OK: only src/shared/Career.luau, CareerTuning.luau, CareerEvents.luau and tests/career.spec.luau; --!strict; pure Luau, no math.random; relative requires. No HARD standards issue.
- Career.luau:50-52 — JUDGEMENT — many `:: RoundName` / `:: MatchEvent` casts on literal arrays (needed for strict mode, noisy).
- Career.luau:175 — JUDGEMENT — createTournament takes `human: TeamPlayer` instead of the web's Character (only name and stats are read; fine).
- Career.luau:82-85 — JUDGEMENT — canEnter returns false for an unknown tier where the TS returns true; the type forbids it.
- tests/career.spec.luau:38-60 — JUDGEMENT — hand-rolled string comparison skips nil fields; weak but works.
- tests/career.spec.luau — JUDGEMENT — no pinned golden vector guards RNG parity (the reviewer checked parity by hand: five seeds, byte-identical to the TS with indices +1); pin one case, e.g. club/MS seed 7.

## Spec
- Function by function the port matches the TS (RNG, simulation, rules, formats, settle, non-mutating record/abandon, points, bonus, finish).
- Career.luau:555, 563, 582 — HARD — `#` counts bytes but the TS `.length` counts characters: a valid save whose human name is 17 Thai characters (51 bytes) is rejected by parseCareer and the whole career is lost (reproduced). Use utf8.len (nil for invalid UTF-8 = reject) at all three places and add a test with a multibyte name over 40 bytes but at most 40 characters that must be accepted.

## Checks
- lune 151 passed, 0 failed; luau-lsp no errors; rojo build OK (at a3ad4d4).

CHANGES

# Round 2 — agent/agy at b262013 (reviewer: Sonnet; final check: claude)

## Standards
- No HARD issues. The diff against main touches only src/shared/Career.luau, CareerTuning.luau, CareerEvents.luau and tests/career.spec.luau.
- Career.luau:554-560 — the new `textOk` helper is strict and pure. It rejects non-strings, invalid UTF-8 (utf8.len nil) and text over MAX_TEXT (40 characters). It is used for the entrant id, the player name and the match score.
- Career.luau — no `#` is applied to text any more. All 21 uses count arrays.
- JUDGEMENT, unchanged from round 1 and accepted: the `:: RoundName`/`:: MatchEvent` casts, `human: TeamPlayer`, and canEnter returning false for an unknown tier.

## Spec
- The round 1 HARD issue is fixed. A 17-character Thai name (51 bytes) is accepted and round-trips. "\255\255" is rejected, and 41 characters are still rejected (tests/career.spec.luau:453-463, :506).
- tests/career.spec.luau:237-247 — golden RNG vector (club, MS, seed 7). claude ran the web createTournament with the same hero. It returns `Renvi Wenez`, male, balanced, 7/6/4/3, the same as the Luau.

## Checks
- `lune run tests/run`: 180 passed, 0 failed. `luau-lsp analyze src/shared tests`: no errors. `rojo build`: OK.

APPROVE b262013

# RS1 — agent/agy at fde321a: research on Roblox paid random items (reviewer: claude, checked against the official page)

- .coord/research/roblox-paid-items.md §1 — the odds rule (exact percentages summing to 100%, shown before purchase, also for random items bought with Robux-bought currency) matches create.roblox.com/docs/production/monetization/paid-random-items.
- §1 — the "Info"/"Details" button is required only when the outcomes don't fit in the view; the note below the research records this.
- §1/§3 — the page says to *use* PolicyService (ArePaidRandomItemsRestricted) and that restricted users *must* get one of its listed treatments. It names no penalty and no countries; those claims stay [uncertain] and are noted.
- Research only, no code; acceptable with the lead's note added on main.

APPROVE fde321a
