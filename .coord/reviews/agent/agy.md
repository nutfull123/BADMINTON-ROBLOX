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

# S2 — agent/agy at d78c677 (reviewer: Sonnet)

## Standards
- Only the four owned files changed (default.project.json, src/first/Loading.client.luau, src/server/RacketModel.luau, src/server/World.server.luau). `--!strict` on all three scripts. No wait/spawn/delay, no free models, asset ids or images; every part is anchored (RacketModel parts are also non-colliding).
- src/server/World.server.luau:236 - JUDGEMENT - `local spawn = ...` shadows the deprecated global `spawn`; rename (`shopSpawn`).
- src/server/World.server.luau:168-176 - JUDGEMENT - five PointLights with `Shadows = true` is costly on phones; drop shadows on the interior lamps.
- src/server/World.server.luau:97 - JUDGEMENT - the title `Position` if/else has identical branches; trivial smell.

## Spec
- Rojo: `ReplicatedFirst.First -> src/first` gives Loading.client.luau as a LocalScript in ReplicatedFirst. OK.
- Loading: RemoveDefaultLoadingScreen is called first; IgnoreGuiInset, DisplayOrder 1000; the loop is capped at 20 s and nil-safe if RacketShop never appears (FindFirstChild); the gui is destroyed after the fade. OK.
- Loading, src/first/Loading.client.luau:~226 - JUDGEMENT - the 2 s minimum is measured from script start, not from when RacketShop appeared (brief: "at least 2 seconds after it appeared"). It cannot hang, but the screen can drop the instant the shop shows up. Fix: record `shopSeenAt` when it first appears and test `os.clock() - shopSeenAt >= 2`.
- Prompts: Name "OpenShop", ActionText, ObjectText, KeyboardKeyCode E, RequiresLineOfSight false, MaxActivationDistance 10 exactly as spec; the counter has none, each stand pedestal has the `RacketId` attribute. OK.
- src/server/World.server.luau:14-19 - HARD - SpawnLocations are removed only once, at script start. The spec requires removing every other SpawnLocation "including one created after this script". Fix: add `workspace.DescendantAdded:Connect(function(d) if d:IsA("SpawnLocation") and d ~= shopSpawn then d:Destroy() end end)` after ShopSpawn is created (and still do the initial sweep, skipping ShopSpawn).
- Placement: shop z 62..86 (roof overhang to 60.5), x -19..19. The court floor ends at z=29, so the gap is 33 studs; the shop centre is 74 (about 51 beyond the court end line at about 23). The walkway (x +-4.3, z 29..59.8) is clear of the court and the shop. No overlap. JUDGEMENT whether "about 50 behind" means front wall or centre; acceptable.
- Racket: 5.2/1.75 studs per metre; 20 rim segments; cylinder axes (Angles(0,0,pi/2)) and the rim segment angles are correct; shaft length is positive (0.165 m). Stand orientation maths checked: plates face the aisle. No runtime errors found (EquipmentTuning.RACKETS keyed by id with name and optional price).
- Door gap: yes. A 10-stud-wide opening (posts at +-5.6, inner edge +-5.0), 9.5 studs high, with a 0.28 step, so players can walk through. ShopSpawn (6x4, at z 66.5, x 0) lies inside the shop, about 4.5 studs behind the door and in line with it. OK.
- Cannot verify without Studio: Baseplate removal timing, SurfaceGui legibility.

## Checks
- `lune run tests/run`: 228 passed, 0 failed.
- `rojo build -o /tmp/xs2.rbxl`: succeeded (file deleted).
- luau-lsp analyze of the Roblox-facing files was not meaningful here (no Roblox definitions loaded: "Unknown global 'game'").

CHANGES

## Round 2 (0767400)
- World.server.luau: DescendantAdded handler destroys any SpawnLocation except `shopSpawn` (connected after ShopSpawn is parented, initial sweep runs earlier); Destroy of the new instance inside the event is safe. HARD issue fixed.
- Loading.client.luau: `shopSeenAt` is set when RacketShop first appears; exit needs loaded AND now - shopSeenAt >= 2, or the 20 s cap; no hang if the shop never appears. Fixed. Tip timer now uses `now` consistently.
- `spawn` renamed `shopSpawn`; all PointLight shadows off (porch light too); identical if/else merged. No new problems found.
- `lune run tests/run`: 228 passed, 0 failed; `rojo build` succeeded (file deleted).

APPROVE 0767400

# RS2 — agent/agy at e3e2cfe: real racket specs (reviewer: claude)

- .coord/research/racket-specs.md — research only, no code. 12 models (4 per brand: power, speed, control, beginner), each value sourced or marked [retailer]/[uncertain]; no colourways or names, as asked. Spot-checked Yonex tension ranges (Astrox 100 ZZ 3U 21–29 / 4U 20–28) against the brand pages.
- The "Spec to game stat" table gives a usable formula; the lead decides the final rounding and clamp in the S3 brief.

APPROVE e3e2cfe


# D1 — agent/agy at 630e6e2 (reviewer: Sonnet)

## Standards
- Only src/server/PlayerData.luau and src/server/Shop.server.luau changed; both `--!strict`; no deprecated APIs.
- src/server/PlayerData.luau:122-127 - JUDGEMENT - OnSessionEnd also fires after our own EndSession in PlayerRemoving (Parent is still Players there), so a leaving player gets a harmless Kick("ended on another server"). Fix: guard with `sessions[player] ~= nil` before kicking.
- src/server/PlayerData.luau:76-87 - JUDGEMENT - in Studio any StartSessionAsync error (including a real DataStore error with API access on) falls into the in-memory fallback and prints the "not saving" notice. Safe (never written to a store) but the message may mislead. Acceptable.
- src/server/PlayerData.luau:6 - JUDGEMENT - `:: any` casts on the vendored module and Economy lose type checking; matches the rest of src/server.

## Spec
1. No data loss: Data is replaced only when Economy.validProfile fails, after a warn (line ~112). Fallback profiles live in a separate `fallback` table and are never put in a store. In production a failed/nil load kicks the player instead of making a fresh profile. OK.
2. Session locking: StartSessionAsync with Cancel on player.Parent; OnSessionEnd kicks with a clear message; EndSession on PlayerRemoving and when the player left during loading. The `loading` flag plus the sessions/fallback checks stop a double load when PlayerAdded and the GetPlayers loop both fire (the vendored module would error on a second session for the same key). OK.
3. set() on a player with no session or fallback is a no-op; after OnSessionEnd `sessions[player]` is nil so get returns nil and set does nothing. OK.
4. Studio fallback: the notice is printed once through `warnedNoSave`. With NoAccess the vendored ProfileStore uses its own in-memory MockStore (vendor lines 596, 1841), so sessions still work and nothing reaches a real store. The plain fallback is only reached on an error. OK.
5. onLoaded: every callback is run through task.spawn, so a callback error cannot break the loader. Replay for already-loaded players happens in the same non-yielding step as registration, so there is no duplicate and no gap. Once per load. OK.
6. Clients: Hud.client.luau:83-92 connects ProfileChanged before the "get" and ignores a reply without `profile`, so it shows the profile when the event arrives. ShopUI.client.luau:631-641 does the same, and `refresh` returns early while `profile == nil` (line 580), so selectRacket and opening the shop before the profile arrives do not error. act() at line 325 skips a nil profile and toasts "Loading". Both work with { ok = false, reason = "loading" } followed by ProfileChanged. OK.

## Checks
- `lune run tests/run`: 242 passed, 0 failed.
- `rojo build -o /tmp/xd1.rbxl`: succeeded (file deleted).
- Roblox type check (rojo sourcemap, luau-lsp analyze --platform=roblox, vendor ignored): no errors printed; sourcemap.json deleted; worktree clean.

APPROVE 630e6e2

# V3 — agent/agy at d5e72bb (reviewer: Sonnet)

## Standards
- Only src/server/Arena.luau (new) and World.server.luau changed. `--!strict` present, no deprecated APIs, no assets or free models, everything anchored (part helper). Part count estimated at about 190 (trusses 60, roof 12, gables 16, stands 33, rest small): well under 600.
- JUDGEMENT: court light rails and lamps (Arena.luau:228-250) float at y = 42 with no hangers to the roof at 58+. Cosmetic.
- JUDGEMENT: the walkway Canopy (Arena.luau:358) abuts the DoorBeam's outer face and covers the middle of the "BADMINTON ARENA" sign (beam y 14..16.2, canopy 14.4..15.2).
- JUDGEMENT: ArenaFloor (z to 57) and ShopPlaza (from z 55) overlap with the same top at y = 0 and different colours: z-fighting in a 2-stud strip at the doorway (Arena.luau:136, 140).
- JUDGEMENT: stand tiers rise 2.1 studs (Arena.luau:260), above the 2-stud step rule; they are not on the main route and are jumpable.
- JUDGEMENT: the officials desk comment says monitors face -Z while the chairs sit on the -Z side (Arena.luau:302-307). Cosmetic.
- No real brands (COURTLINE PRO, FEATHERFLIGHT, SHUTTLELAB, APEX GRIP, ... all fictional).

## Spec
- Floor slab at y = 0 (top) covers the dome (224 x 114, 2 thick); Baseplate destroyed through FindFirstChild (safe if absent); ShopPlaza gives ground under the walkway and shop.
- No overlap with court floors (x +-15, z +-28.8 around each court) or the SPOTS_M spots: the arena builds only the slab under them; boards sit at z = +-31.8, desk at z -35.2, side boards at x = +-93.
- Stands start at z = 39.5 (beyond +-38) on both sides, max height 10.5, below the roof (about 43+ there). Near stands leave x -14..14 clear.
- Doorway at z = 55, x 0, 16 wide, 14 high, matches Venue.DOME. The walkway (z 55..62, 16 wide, pavement top 0.16) reaches the shop front, whose doorway is 10 wide with a 0.28 step; no wall blocks it (glass and curbs sit at x = +-7.5, outside the walkable 14). Shop SpawnLocation kept at z = 66.5; the shop SignBoard (y up to about 14) clears the canopy (14.4).
- Route shop -> walkway -> doorway -> aisle (x -14..14) -> courts is free of blocking parts; steps are at most 0.28.
- Lights: SurfaceLight on the Bottom face, Shadows = false, on 12 court lamps and the walkway. Atmosphere plus indoor ambient set.

## Checks
- lune run tests/run: 263 passed, 0 failed.
- rojo build: OK (output deleted).
- Roblox type check (src/server src/client src/first): no errors or warnings; sourcemap.json deleted. Worktree clean.

APPROVE d5e72bb

## V3 round 2 (1e8dd5c)
Arena.luau diff d5e72bb..1e8dd5c read against the four JUDGEMENT points:
- Doorway z-fight: ShopPlaza now spans z 57..113, flush with the ArenaFloor edge at 57. Fixed.
- Light hangers: two 0.25 rods per court at z = +-18 from the rail to the roof arch; they clear the lamps (z +-14.8..17.2). Fixed.
- Arena sign: moved to a separate ArenaSign plate at z 56.2, y 12..14, x +-7.5, below the canopy (14.4); CanCollide false, so the doorway stays clear (14 high, sign is above avatar height). Fixed.
- Stands: tierRise 1.6, seat strip 0.4, so every step is at most 1.6 (seat to next tier 1.2). The 2.6 front rail is a deliberate barrier, jumpable. Fixed.
- No new problems found; only Arena.luau changed in code.
Checks: lune 0 failed (see run), rojo build OK, Roblox type check clean, sourcemap and output deleted, worktree clean.

APPROVE 1e8dd5c

# RS3 — agent/agy at 9eb8c15: online research (reviewer: claude)

- .coord/research/roblox-online.md — research only. Sources are official docs pages; unconfirmed numbers are marked [uncertain]. The claim that ReserveServer/ReservedServerAccessCode are deprecated in favour of TeleportOptions.ReservedServerId is not confirmed by me; treat it as [uncertain] until a build task reads the current TeleportService page.
- The design bullets (same-server play first, client interpolation, MemoryStore queues, room codes with TTL, ProfileStore + OrderedDataStore ranking) are adopted as the plan.

APPROVE 9eb8c15
