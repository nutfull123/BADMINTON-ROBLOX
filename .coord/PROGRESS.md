# Progress

## In progress
<!-- - [agent] task — files owned — started YYYY-MM-DD -->
- [agy] R1d career — src/shared/{Career,CareerTuning,CareerEvents}.luau, tests/career.spec.luau — started 2026-11-23

## Waiting on the owner

## Done
- [sonnet] R1c Rally (incl. the lag-compensation seen view) and Teams in Luau, 157 tests, reviewed by agy — 2026-11-23
- [sonnet] R1t type pass: luau-lsp analyze clean (34 -> 0), .luaurc alias for Lune types, reviewed by agy — 2026-11-23
- [sonnet] R1b player simulation in Luau (Tuning, Sim, Shots, Assist, Footwork, Bot), 130 tests total, reviewed by opencode — 2026-11-23
- [sonnet] R1a Types, Rules (BWF scoring, 1x15, doubles service) and Physics (shuttle drag, landing, lines) in Luau, 39 tests, reviewed by opencode — 2026-11-23
- [claude] R0 project scaffold: Rojo project, Lune test runner, AGENTS.md, design and collaboration docs — 2026-11-23

## Follow-ups
- serveSpots: an inline table-constructor form once returned z = 0; computing into locals fixed it. agy attributes it to a Lune 0.11.1 VM bug (unconfirmed); watch for the pattern
- Check that relative string requires (`require("./Rules")`) work inside Roblox Studio, not only in Lune
