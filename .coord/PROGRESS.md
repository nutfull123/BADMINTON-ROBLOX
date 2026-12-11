# Progress

## In progress
<!-- - [agent] task — files owned — started YYYY-MM-DD -->
- [agy] Phase 0 (controls §16) + gear, stamina display, academy and outdoor courts (`docs/gear-academy-outdoor.md`) — `src/shared/{Looks,Economy,Venue,FreePlay,Academy}.luau`, `src/server/{Shop.server,PlayerData,Avatar,HeldRacket,HeldRacket.server,Courts,CourtView,Town,World.server,PracticeSession,FreePlaySession,FreePlay.server,Academy.server}.luau`, `src/client/{MatchAudio,ShopUI,BagUI,AcademyUI}.client.luau`, `tests/{run,looks,economy,freeplay,academy}.spec.luau` — started 2026-12-03 (ShotControl, Drills, MatchHud, CourtRender and the shotcontrol tests moved to openbot on 2026-12-12, lead-approved; agy inactive since 2026-12-03)
- [openbot] Play-test fixes on `agent/openbot-gear` (on top of agent/agy-gear d6adcf0): perfect cue from the newest server state, green only after the 0.25 s hold, thicker smash perfect ring, แรงต่ำ label (controls §16.4), clear locked preview between practice feeds — `src/shared/{Interp,ShotControl,Drills}.luau`, `src/server/PracticeSession.luau`, `src/client/{CourtRender,MatchHud,MatchInput}.client.luau`, `src/client/ControlState.luau`, `tests/{interp,shotcontrol}.spec.luau`, `docs/{controls-redesign,gear-academy-outdoor}.md`, `.coord/reviews/agent/agy-gear.md` — started 2026-12-12

## Waiting on the owner
- Play-test the controls redesign in Studio (build/agy-controls.rbxl; close rojo builds with Don't Save): practice drills and a bot match on desktop, the smallest phone in the Device Simulator; the perfect cue and the charge change in agy's phase 0 (docs/controls-redesign.md §16), so re-check those after it lands (2026-12-03)
- Play-test build/badminton-preview.rbxl (main with R15 characters, AI mesh rackets and shuttle); owner to check the racket head/shuttle cork direction in Studio
- Publish the game, create 7 Developer Products (six rackets + Pro Racket Box), paste the ids into src/server/RobuxProducts.luau, declare Paid Random Items in the questionnaire, enable Studio Access to API Services (saves)

## Done
- [agy] Controls redesign per docs/controls-redesign.md, with lead fixes (swing only in reach, full perfect window, a held button never re-arms) — 2026-12-03
- [agy] Arena light rail hangers and walkway canopy/sign clearance — 2026-12-02
- [agy] Add Sim tests for sweetSpot and swing gear hooks — 2026-12-02
- [agy] Guard PlayerData OnSessionEnd kick on active session and live player — 2026-12-02
- [agy] Custom racket broadcast name filter and profile-persisted pendingCraft — 2026-12-02
- [agy] MatchAudio sound paths replaced with existing built-in Studio sounds — 2026-12-02
- [claude] Power bar uses the server formula with stamina and fatigue from the snapshot, tired cap marked — 2026-12-02
- [claude] The racket arm follows the aim between swings (all players, client-side from the snapshot) — 2026-12-02
- [owner] court-anim-shoes-craft (seated officials, swing animation, audio, shoes, hi-vis shuttle, wide lines, custom racket craft, stand seats); merged and reviewed by claude — 2026-12-02
- [claude] Power bar with the shot name in the match HUD; aim mode saved in the profile — 2026-12-02
- [claude] Q/E removed: short left click (< 0.2 s) = basic swing on the aimed side, hold = smash; drill 2 text updated — 2026-12-02
- [claude] Aim modes: shoulder (web default: mouse turns the view, crosshair aims the racket) and cursor (free mouse, racket follows the cursor), M or HUD button; racket-head marker; first spawn verified on the plaza — 2026-12-02
- [agy+claude] 12 per-racket AI models (MeshAssets.RACKET_BY_ID), all load and stand head-up — 2026-12-02
- [claude] Saves: RobuxStore.grant kept only 4 fields (a Robux purchase dropped career, character, tournament and ratings): fixed; PlayerData.set refuses profiles failing Economy.validSave; matchmaker edge-case tests; duo rating was already the party mean; relative requires work in Studio — 2026-12-02
- [claude] Studio checks 2026-12-02: mesh rackets stand head-up, practice HUD fits the smallest phone (Galaxy A06 705x338), no floating coach tag
- [claude] Town: shop moved out (Venue.SHOP), spawn on the plaza facing the shop, ring roads, buildings, lamps, trees, cars; scoreboards on the stands; pad labels painted on the pads — 2026-12-02
- [agy] M4 AI mesh rackets (4 tier meshes) and shuttle, bots 1.75 m, bots carry their own racket; reviewed and fixed by claude — 2026-11-30
- [agy] H1 R15 characters for bots, officials, coach (block fallback); reviewed by opencode — 2026-11-27
- [claude] AI-generated racket (4 roles) and shuttle models via Studio MCP, ids in src/server/MeshAssets.luau; career panel closes on match start — 2026-11-27
- [sonnet] L2 court lobby on every court (seats, 1v1/2v2/with bots, host settings, ready, countdown, solo vs bot); reviewed by opencode — 2026-11-27
- [sonnet] K2 ranked queue (MemoryStore + single coordinator + MessagingService), reserved-server matches via TeleportOptions.ReservedServerId, room codes, leaderboards, ratings in saves; reviewed by agy. Needs a published game to test — 2026-11-27
- [sonnet] C1 career mode (character card, tier tournaments with bracket, career matches on free courts via Courts.luau, points, coins, racket unlocks); reviewed by agy (opencode ran out of quota) — 2026-11-27
- [claude] Studio play-test via the Studio MCP: fixed match input waiting forever for a missing PlayerModule (no input reached the server) and the shop staying open over a match — 2026-11-27
- [agy] K1 pure ranking (Elo with placement, tiers) and matchmaker (widening gap, parties kept together); reviewed by Sonnet — 2026-11-24
- [agy] L1 pure court lobby (seats, host, ready, modes, countdown, MatchSession seats); reviewed by opencode — 2026-11-24
- [sonnet] M3 general match sessions (1-4 humans, doubles, options, leaver replaced by a bot), shared Avatar module, 30 Hz snapshot broadcast; reviewed by agy with the renderer integration — 2026-11-24
- [agy] O1 smooth client rendering from snapshots (interpolation 100 ms behind, capped extrapolation); reviewed by opencode — 2026-11-24
- [sonnet] W2 practice with the coach (pad per court, eight drills from the web tutorial, Thai instructions, coach tips, skip/leave); reviewed by opencode — 2026-11-24
- [claude] Snapshot lead contract (compact court snapshot for smooth rendering) with tests — 2026-11-24
- [sonnet] R4a Robux store: direct buy for the six national/masters rackets, Pro Racket Box (odds shown first, unowned only, hidden for restricted players), ProcessReceipt under pcall with PurchaseId de-dup; reviewed by agy in 2 rounds. Goes live when the owner fills src/server/RobuxProducts.luau — 2026-11-24
- [agy] RS3 online research (.coord/research/roblox-online.md) — 2026-11-24
- [sonnet] W1 officials on every court (umpire calls with captions, line judges whose calls decide points, VAR challenges with a 3 s top-down review, coach figure), per-corner HUD scaling; reviewed by agy; lead fixed two review points (no challenge after the match ends, FOV restore) — 2026-11-24
- [agy] V3 polish (doorway z-fight, light hangers, sign, stand steps); reviewed by Sonnet — 2026-11-24
- [sonnet] V1 four courts with a match per court, physical scoreboards, compact HUD; [sonnet] V2 umpire calls, line judges with near-line error, VAR challenges, coach drills (pure); [agy] V3 indoor arena dome; reviewed crosswise — 2026-11-24
- [sonnet] M1 match server (Play vs Bot pad, authoritative 1x15 vs medium bot, avatar and racket driven by the sim, bag wear saved, coins) and M2 match client (InputMap port with tests, keyboard/mouse/gamepad/touch, match camera, HUD and result card); reviewed together by agy — 2026-11-24
- [agy] D1 player saves with ProfileStore (session lock, validProfile reset with a log, Studio fallback), PlayerData.onLoaded for the shop; reviewed by Sonnet — 2026-11-24
- [sonnet] S3 twelve spec-based rackets (stats from real specs by one formula, fictional names, own colours), three free starters, high tiers by career or Robux, 15 stands; reviewed by agy — 2026-11-24
- [claude] MatchProtocol lead contract (remotes, MatchView, sanitizeIntent) with tests; ProfileStore vendored (owner approved); Roblox type check added to AGENTS — 2026-11-24
- [sonnet] S1 racket shop system: in-memory profiles (500 starting coins), server-checked ShopAction, shop UI (rackets, strings, bag), coin HUD; reviewed by agy — 2026-11-24
- [agy] S2 loading screen, racket shop building as the spawn, real-size racket models, walkway, lighting; reviewed by Sonnet in 2 rounds — 2026-11-24
- [sonnet] R1e-b equipment in the rally (gear on shots, sweet spot and swing, wear per counted hit, broken strings at 0.4, worn shuttle drag and wobble, nextEquipment), 228 tests, reviewed by agy — 2026-11-24
- [claude] Throwaway Studio demo: real-size court at avatar scale, two bots play 1x15 (src/server/BotDemo.server.luau, replaced in R2) — 2026-11-24
- [sonnet] R1e equipment and coins in Luau (7 rackets with frame tension limits, 6 strings, wear and snap, bag of three with loaner, shuttle wear, coins and unlocks), 214 tests, reviewed by agy — 2026-11-24
- [agy] RS1 research: Roblox paid random items and pay-to-win rules, checked by claude on the official page — `.coord/research/roblox-paid-items.md` — 2026-11-24
- [agy] R1d career core in Luau (CareerTuning, CareerEvents, Career with UTF-8 text checks and the web RNG golden vector), 180 tests, reviewed by Sonnet in 2 rounds, merged 724c5f2 — 2026-11-23
- [sonnet] R1c Rally (incl. the lag-compensation seen view) and Teams in Luau, 157 tests, reviewed by agy — 2026-11-23
- [sonnet] R1t type pass: luau-lsp analyze clean (34 -> 0), .luaurc alias for Lune types, reviewed by agy — 2026-11-23
- [sonnet] R1b player simulation in Luau (Tuning, Sim, Shots, Assist, Footwork, Bot), 130 tests total, reviewed by opencode — 2026-11-23
- [sonnet] R1a Types, Rules (BWF scoring, 1x15, doubles service) and Physics (shuttle drag, landing, lines) in Luau, 39 tests, reviewed by opencode — 2026-11-23
- [claude] R0 project scaffold: Rojo project, Lune test runner, AGENTS.md, design and collaboration docs — 2026-11-23

## Next (R1, the pure Luau port, is complete)
- R2 Studio: court and hall (friend), single-player match against a bot on desktop (docs/design.md)
- opencode joins the Roblox repo: worktree `/Users/knimf/BADMINTON-ROBLOX-wt/opencode` on branch `agent/opencode`, crew-oc restarted there on `opencode/deepseek-v4.1-flash-free#medium` (owner approved effort medium); its free quota resets at 07:15
- Lead moved on 2026-11-23 to a session started in this repo; agy runs Gemini 4 Neon medium since Argon ran out of quota

## Follow-ups
- Controls (review of agent/agy-controls): extra hit pulses right after a hard hit (SnapshotSender velocity-jump detection); drive and net drill feeds land 1-2 m in front of the start spot; nits in .coord/reviews/agent/agy-controls.md
- Owner's git user.email is a placeholder ("ใส่อีเมล-GitHub-ของคุณ")
- Meshes: every racket has its own model since 2026-12-02 (Gust Runner came out royal blue, not turquoise); shuttle cork direction only aligned by longest axis (xM4)
- Lobby: start the session after claiming the court; one shared remotes bootstrap (xL2). Countdown griefing fixed 2026-11-30 (no joining during a countdown)
- Ranked: quitter, stranger and stale-queue fixes merged 2026-11-30, untested until the game is published (xK2)
- Career (xC1): all fixed 2026-11-30 (forfeit on leave, pcall'd start, one result screen, every game's score); re-check in a play-test
- Studio play-test notes: fixed 2026-11-30 (Owned text, Max lbs bar, pad size and exits); re-check in the next play-test
- Practice: serve drill has no timeout; every session (practice and match) reseeds the shared Sim RNG (xW2 JUDGEMENT). The avatar code was already shared (Avatar.luau); seeded is Sim.seeded (2026-12-02)
- Venue polish (touches Arena/CourtView, after the owner's court-anim branch): exhibition one-frame flicker
- Match: exhibition hides up to 4 s late; (the 3.5 s on court after the result card is END_DELAY, by design); server-moved parts may look choppy (client interpolation if so); welded racket vs sim racketHead may not line up (xM JUDGEMENT)
- Shop: initial ProfileChanged can be skipped under deferred signals (clients also ask "get")
- Net kill ignores a broken string (fixed KILL_SPEED)
- serveSpots: an inline table-constructor form once returned z = 0; computing into locals fixed it. agy attributes it to a Lune 0.11.1 VM bug (unconfirmed); watch for the pattern
