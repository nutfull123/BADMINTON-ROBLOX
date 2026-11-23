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
