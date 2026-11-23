# Progress

## In progress
<!-- - [agent] task — files owned — started YYYY-MM-DD -->
- [sonnet] R1e equipment and coins — src/shared/{EquipmentTuning,Equipment,Economy}.luau, tests/{equipment,economy}.spec.luau — started 2026-11-23

## Waiting on the owner

## Done
- [agy] RS1 research: Roblox paid random items and pay-to-win rules, checked by claude on the official page — `.coord/research/roblox-paid-items.md` — 2026-11-24
- [agy] R1d career core in Luau (CareerTuning, CareerEvents, Career with UTF-8 text checks and the web RNG golden vector), 180 tests, reviewed by Sonnet in 2 rounds, merged 724c5f2 — 2026-11-23
- [sonnet] R1c Rally (incl. the lag-compensation seen view) and Teams in Luau, 157 tests, reviewed by agy — 2026-11-23
- [sonnet] R1t type pass: luau-lsp analyze clean (34 -> 0), .luaurc alias for Lune types, reviewed by agy — 2026-11-23
- [sonnet] R1b player simulation in Luau (Tuning, Sim, Shots, Assist, Footwork, Bot), 130 tests total, reviewed by opencode — 2026-11-23
- [sonnet] R1a Types, Rules (BWF scoring, 1x15, doubles service) and Physics (shuttle drag, landing, lines) in Luau, 39 tests, reviewed by opencode — 2026-11-23
- [claude] R0 project scaffold: Rojo project, Lune test runner, AGENTS.md, design and collaboration docs — 2026-11-23

## Next (R1, the pure Luau port, is complete)
- R1e equipment and economy, pure Luau, test first: the seven racket archetypes from `.coord/research/rackets.md` (unlocked by play), strings that wear and break with tension from `.coord/research/strings.md`, restringing with in-game coins (never Robux), no wear in ranked play
- R2 Studio: court and hall (friend), single-player match against a bot on desktop (docs/design.md)
- opencode joins the Roblox repo: worktree `/Users/knimf/BADMINTON-ROBLOX-wt/opencode` on branch `agent/opencode`, crew-oc restarted there on `opencode/deepseek-v4.1-flash-free#medium` (owner approved effort medium); its free quota resets at 07:15
- Lead moved on 2026-11-23 to a session started in this repo; agy runs Gemini 4 Neon medium since Argon ran out of quota

## Follow-ups
- serveSpots: an inline table-constructor form once returned z = 0; computing into locals fixed it. agy attributes it to a Lune 0.11.1 VM bug (unconfirmed); watch for the pattern
- Check that relative string requires (`require("./Rules")`) work inside Roblox Studio, not only in Lune
