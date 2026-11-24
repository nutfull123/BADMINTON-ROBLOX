# Review: `agent/sonnet-W2` (commit `b0766a2`)

Practice with the coach: a per-court "Practice with Coach" pad, `PracticeSession` driving `Drills.createTutorial()` the
way the web game's `src/game/tutorial.ts` did, a practice HUD panel, and the protocol additions. Reviewed against
`.orchestra/briefs/W2.md` (and `.orchestra/briefs/xW2.md`) and the read-only web loop
`/Users/knimf/BADMINTONGAME/src/game/tutorial.ts`.

## Standards

- Scope: `git diff --stat main...agent/sonnet-W2` touches only the five owned paths - `src/server/PracticeSession.luau` (new),
  `src/server/Match.server.luau`, `src/client/MatchHud.client.luau`, `src/shared/MatchProtocol.luau`, `tests/protocol.spec.luau`.
  No worktree/stray files, no edits to `MatchSession`, `CourtView`, `Venue` or `docs`.
- `--!strict` on line 1 of all five changed files.
- `MatchProtocol` is additive only: new `Drill` export, two optional `MatchView` fields, one new `Request` variant, one comment
  corrected. Nothing removed or re-typed.
- No deprecated APIs: `task.delay`, `os.clock`, `HttpService:GenerateGUID`, `PivotTo`, `AssemblyLinearVelocity`,
  `Animator:LoadAnimation`, `Humanoid.JumpPower/JumpHeight`, `Enum.PartType.Cylinder`; every shared call checked against the
  real signatures (`Sim.stepPlayer(p, intent, shuttle, dt, assist)`, `Sim.recoverBetweenPoints(p, at)`,
  `Assist.applyAssist(intent, p, shuttle, mode)`, `Rally.aimServe(intent, me)`, `Rally.serveStance(p, before, court, intent)`,
  `Rally.serveSpots(server, court)`, `CourtView.newActor/part/v3/yawFor/drawActor`, `Equipment.endRally`, `RacketModel.build`).
- No debug leftovers (`print`/`warn`/TODO) in the new code; the client `request`/`busy` extraction and the `scaffold()` split
  keep the existing match HUD behaviour (same corner order, `fit()` still called after the last corner, `hud.Destroying` still
  disconnects the viewport signal).
- `Drills.index` is 1-based in the Roblox port (`src/shared/Drills.luau:51`), unlike the web's 0-based index, and the HUD uses
  it directly - `Drill {d.index}/{d.total}` is correct here (the web's `tut.index + 1` is not needed and was not copied).

Findings:
- `src/server/PracticeSession.luau:56-77,158-184,413-452` - JUDGEMENT - ~150 lines are near-verbatim copies of
  `MatchSession` (`seeded`, `dropEdges`, `hasEdges`, `still`, `wearRacket`, the input/step scaffolding and the whole `stop`
  cleanup) - the brief forbids editing `MatchSession` and asks for "avatar and racket handling exactly as MatchSession", so
  this is the sanctioned shape, but the two copies will drift (a racket or cleanup fix now has to be made twice); a small
  shared `SessionAvatar`/`InputQueue` module would be the clean follow-up.
- `src/server/Match.server.luau:49` - JUDGEMENT - `makePad` takes 8 positional parameters and uses one `name` for both the
  part and the `ProximityPrompt` - a call-site reorder silently swaps colour/label/action, and renaming the prompt also
  renames the part (this is exactly how `PlayVsBot`/`PlayVsBotPad` got conflated); a props table (or two names) would be safer.
- `src/server/Match.server.luau:114-115` - JUDGEMENT - the practice pad position re-implements `Venue.at` inline
  (`court.x + spot.x * SCALE`, `court.z + spot.z * SCALE`) and hardcodes the `0.35` pad height that `CourtView` owns -
  `Venue.at(h.court, practice)` plus `h.padPosition.Y` would keep one source of truth.
- `src/server/Match.server.luau:134-136` - JUDGEMENT - the shared step pcall now also covers practice, but warns
  "match step failed" and says "the player keeps their coins" in a mode that has no coins - misleading diagnostics only.
- `src/server/PracticeSession.luau:90` - JUDGEMENT - practice reseeds the shared `Shots`/`Sim` RNG at start, so walking onto
  a practice pad on court 2 re-rolls the feeds/line calls of a match already running on court 1; `MatchSession` has the same
  global-RNG pattern, so this is pre-existing rather than new, but practice makes it much easier to trigger.
- `src/server/PracticeSession.luau:405-406` - JUDGEMENT - the dive attempt calls `finishAttempt(..., false)` while the feed may
  still be airborne, marking `settled = true`, so the shuttle hangs in mid-air for the 1.2 s reset (the web loop keeps
  stepping it); visual only, the next feed replaces it.
- `src/server/PracticeSession.luau:448-451` - JUDGEMENT - the end-of-practice put-back is `pad.z - 2.4` m, i.e. 2.4 m
  *inside* the far half of the court 6 studs up, rather than beside the practice pad (`MatchSession` uses `court.exitCFrame`);
  the court is free by then, so it is cosmetic, but the player lands on the playing surface.
- `src/server/PracticeSession.luau:370-380` - JUDGEMENT - the serve drill has no timeout (faithful to the web), so a player who
  never serves waits until they press Leave; acceptable parity, worth a timeout if practice is ever scored.

## Spec

- **Per-court lock (HARD item):** both pads go through one `prompt.Triggered` guard, `Match.server.luau:79-82`
  (`sessions[h.court.id] ~= nil or byPlayer[player] ~= nil`), then claim `sessions[h.court.id], byPlayer[player] = s, s`
  (line 91) and `setBusy(true)` -> `folder:SetAttribute("InUse", true)` (lines 105-113), which is what `BotDemo` already
  watches (`src/server/BotDemo.server.luau:93`). A match and a practice share the same `sessions`/`byPlayer` tables, so no two
  sessions on a court and no player in two sessions; both pads read "Court N busy" while either runs, and the per-court
  Heartbeat (lines 128-142) clears both tables and `InUse` on `finished`.
- **Request validation (HARD item):** `request.OnServerInvoke` resolves the sender's session first
  (`Match.server.luau:157-161`) and only then dispatches: `newShuttle` -> practice no-op (`PracticeSession.luau:459`),
  `challenge` -> `false, "nothing to challenge"` (460-462), `skip` -> refused unless the session has `skip`
  (`Match.server.luau:169-174`, so a match client gets "only in practice"), `leave` -> `stop("leave")`, anything else ->
  "bad request". `skip` itself is guarded by `session.finished or tut.done` (`PracticeSession.luau:463-466`), so a repeated
  or late skip cannot corrupt the drill state; the practice still ends normally.
- **Attempt fields match the web loop:** move reached `{ reached = true }` / timeout `{ reached = false }`
  (`PracticeSession.luau:356,364`); serve `{ hit, landing, court }` (375, court = "right" = the web's constant `serveCourt`);
  flight `{ hit, landing, airborne = near.pos.y > 0.05, basicSide, court }` (391-397); dive `{ dived, gotUp }` (406);
  missed feed `{ hit = nil, landing = nil }` (409). Same `recordAttempt` call sites, same order, same `pendingBasic` window
  (0.3 s) and same dive/got-up tracking as `tutorial.ts:84-262`.
- **Session always ends and the avatar is restored (HARD item):** one idempotent `stop` (`PracticeSession.luau:415-452`)
  disconnects the connections, tells the client (`MatchEnded` unless the player is leaving), stops/destroys the walk track,
  racket model and actor folder, clears the scoreboard, unanchors the root, restores `WalkSpeed/JumpPower/JumpHeight` and
  puts a living player back on the ground. Reached from `leave`, `Died` (521-523), `CharacterRemoving` (524-526),
  `Players.PlayerRemoving` (527-531), the missing/dead-character guard (498-500), the Heartbeat's step-error pcall
  (`Match.server.luau:133-137`) and the `complete` timer after the last drill (324-330, 5 s card). No path leaves the court
  locked or the avatar anchored.
- **No connection leaks:** exactly three server connections, all in `connections` and all disconnected by `stop`; the
  client practice panel adds only button `Activated` connections (owned by the destroyed `ScreenGui`), the `scaffold`
  viewport connection is dropped by `hud.Destroying`, and the `task.delay` toast callback re-checks `toast.Parent`.
  No new `RunService`/service connections were added.
- **HUD switches panels and back:** the first view decides the panel (`MatchHud.client.luau:430-433`,
  `view.mode == "practice"`), a new `matchId` calls `stop()` and rebuilds (425-428), and `MatchEnded` tears the HUD down
  first and removes the `practiceMode` flag for practice (441-450) so the next match builds the scoreboard again and no
  result card is shown for practice. `MatchCamera`/`MatchInput` only need `you.side`, `court`, `phase`, `server`, which the
  practice view sends (`PracticeSession.luau:217-240`), so camera, controls and serving work unchanged.
- **Prompt rename:** the match pad part keeps its name `PlayVsBotPad` and its prompt is now also named `PlayVsBotPad`
  (`Match.server.luau:116`); `rg PlayVsBot` finds no other reference in `src/`, `tests/` or `docs/`, and nothing looks pads up
  by name (only the court folder's `InUse` attribute), so nothing breaks.
- **Brief details:** eight drills in `Drills` order from `Drills.createTutorial()`; coach figure on the far side at the feed
  start with a "Coach" tag (`PracticeSession.luau:121-136`); ring at `tut.target()` scaled by `REACH_M * SCALE` (138-140);
  serve drill from the right service court (`275-277`); feeds stepped with `Physics.stepShuttle`; next feed 1.2 s after the
  last shuttle lands (`287-296,308-318`); HUD shows title, Thai instruction, hint, coach tip, `successes/needed`, feedback,
  Skip/Leave and the "Practice complete" card (`MatchHud.client.luau:340-410`); no coins, no score, no racket wear
  (`view.spares = 0`, `stop` sends `coins = 0`).
- **Mergeability:** the merge base is `fb281ed`; main since then only touches `.coord/` and `.gitignore`, so this branch
  merges without conflicts.

## Checks

Run in `/Users/knimf/BADMINTON-ROBLOX-wt/sonnet-W2` (clean tree, head `b0766a2`) with `~/.local/bin` on `PATH`:
- `lune run tests/run`: `Tests: 297 passed, 0 failed`
- `luau-lsp analyze src/shared tests`: exit 0, 0 errors
- `rojo sourcemap -o sourcemap.json && luau-lsp analyze --platform=roblox --definitions=$HOME/.local/share/luau-lsp/globalTypes.d.luau --sourcemap=sourcemap.json --ignore='**/vendor/**' src/server src/client src/first`: exit 0, 0 errors (`sourcemap.json` deleted)
- `rojo build -o /tmp/xw2.rbxl`: built OK (`/tmp/xw2.rbxl` deleted)
- `git status --short` after the checks: clean

APPROVE b0766a2
