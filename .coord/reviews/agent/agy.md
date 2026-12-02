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

# O1 — agent/agy at 9f27918 (reviewer: opencode)

Client-side smooth rendering from court snapshots: `CourtRender.client.luau` (tagged-part/human overrides on
`RenderStepped`) and `Interp.luau` (pure buffer, interpolation, bounded extrapolation), tested by `tests/interp.spec.luau`.
Checked against `.orchestra/briefs/O1.md`, the `src/shared/Snapshot.luau` contract (not judged) and
`src/server/CourtView.luau`'s `v3`/`yawFor` conversion.

## Standards

- Scope: `git diff --stat main...agent/agy` touches exactly the three owned files (`src/client/CourtRender.client.luau` +132,
  `src/shared/Interp.luau` +235, `tests/interp.spec.luau` +157); `Snapshot.luau`, server files and other worktrees are untouched.
- `--!strict` on line 1 of all three files. `Interp.luau` is pure Luau (requires only `./Physics` and `./Snapshot`; `math`/`table`
  only, no `game`/`Instance`/services), and `CourtRender` is a `.client.luau` LocalScript under the Rojo client mapping.
- No deprecated APIs: `CollectionService:GetTagged/GetInstanceAddedSignal/GetInstanceRemovedSignal`,
  `RunService.RenderStepped`, `workspace:GetServerTimeNow`, `UnreliableRemoteEvent` (`IsA`), `table.create/clear/insert/remove`,
  `players:GetPlayerByUserId`. `Physics.stepShuttle(state, dt)` takes a `drag` field and does not mutate its input
  (`Physics.luau:42-72`, verified), so extrapolating from a buffered snapshot every frame is safe.
- No debug leftovers, no dead code; the tuning numbers are named module constants with comments.

Findings:
- `src/client/CourtRender.client.luau:10-13` - JUDGEMENT - every shared module, including the `Snapshot` contract and `Interp`,
  is required with `:: any`, so the renderer's use of `Pose`/`Player` fields and of the contract's constants is unchecked
  while `Interp.luau` exports real types - a mismatched field (`p.rz` for `p.ry`), a renamed contract field or a changed
  attribute name only fails at runtime, in a file that is all contract plumbing.
- `src/client/CourtRender.client.luau:16` - JUDGEMENT - `BOT_HALF_HEIGHT = 0.875 * SCALE` re-derives the actor body offset
  that `CourtView.drawActor` owns (`CourtView.luau:236`); `CourtView` is server-only so it cannot be required here, but the
  number now lives in two files and a body-size change there silently floats or sinks every bot body.
- `src/client/CourtRender.client.luau:22-38` - JUDGEMENT - `trackTag`'s Added/Removed connections live for the client's
  lifetime and entries are only dropped on `Destroy`; a part reparented out of the DataModel (`Parent == nil`) is skipped by
  `applyPose` but stays strongly referenced in the set. Bounded by the tagged part count, so it does not leak in practice, but
  an `AncestryChanged`/weak-table trim would make the sets exact.
- `src/client/CourtRender.client.luau:18` + `49-97` - JUDGEMENT - the comment claims "zero per-frame allocations", but
  `Interp.sample` allocates a `Pose` plus a `players` table (and `copyPlayer` tables for held/extrapolated players) every frame
  per court, and `applyPose` reads up to two attributes per tagged part per court. Bounded churn with no growing table is not a
  leak, but the comment is wrong and a per-court part index plus one reused pose table would make it true.
- `src/shared/Interp.luau:68,76-80` - JUDGEMENT - the "server clock jumped back (e.g. session reset): start fresh" branch is
  unreachable for the realistic reset: a new session's lower `seq` is rejected at line 68 before line 76 is reached, and even
  when it runs it keeps `lastSeq`, so the buffer and the ordering state disagree afterwards. See the Spec finding for the
  integration consequence; the recovery should be one `reset(buf)` that clears `snaps` *and* `lastSeq`.
- `src/shared/Interp.luau:97-116,168-196,215-235` - JUDGEMENT - the eight-field player table is spelled out four times
  (`copyPlayer`, interpolation, extrapolation), so a field added to `Snapshot.Player` needs four edits and a missed one is a
  silent nil; a `copyPlayer`/`lerpPlayer`/`extrapPlayer` trio would centralise it.

## Spec

Verified (all HARD items clean):

- **Ordering:** `Interp.push` (`Interp.luau:67-91`) drops nil/older/duplicate snapshots per court via `Snapshot.newer`, which
  implements the u16 half-range wrap; the test covers 65534 -> 0 and duplicates (`tests/interp.spec.luau:35-45`). Buffers are
  sorted by `t`, trimmed to `MAX_BUFFER = 16` keeping the newest (`Interp.luau:82-89`, tested 51-61).
- **Render delay:** `renderT = serverNow - RENDER_DELAY` with `RENDER_DELAY = 0.10`, `serverNow` from
  `workspace:GetServerTimeNow()` (`CourtRender.client.luau:100`, `Interp.luau:128`); `Snapshot.t` is documented as that same
  clock, so the 100 ms lag is real rather than assumed.
- **Interpolation:** between the pair around `renderT`, linear for shuttle/feet/racket and shortest-arc for facing
  (`Interp.luau:154-196`, `angleDelta` at 40-46); holds the oldest snapshot for `renderT` before the buffer start
  (141-152); both tested at a known midpoint and shortest-arc wrap (`interp.spec.luau:74-105`).
- **Extrapolation:** past the newest snapshot the shuttle is stepped with `Physics.stepShuttle` including `drag`
  (`Interp.luau:119-131`), clamped to `MAX_SHUTTLE_EXTRAP = 0.15`; players move linearly with `dt/span` clamped to
  `MAX_PLAYER_EXTRAP = 0.10` (`Interp.luau:204-232`). The tests compare the 100 ms result against a direct
  `Physics.stepShuttle` call with the same drag and check the 0.40 s request is capped at 0.15 s, and the 0.30 s player request
  at 0.10 s (`interp.spec.luau:110-150`) - they fail if drag is dropped or a cap changes.
- **Part and human mapping:** shuttle and actor parts come from `CollectionService` tags and `Court`/`Index`/`Kind` attributes
  exactly as the contract defines (`CourtRender.client.luau:22-41,52-80`); actor body uses the same `0.875 * SCALE` offset as
  `CourtView.drawActor`, the racket uses the racket-head snapshot fields; humans are resolved by `userId` to
  `HumanoidRootPart` with `HipHeight + Size.Y/2` and the same yaw as the server (`82-96`). Geometry is the CourtView
  conversion, `(court.x + x*SCALE, y*SCALE, court.z + z*SCALE)` (`45-47` vs `CourtView.luau:104-106`).
- **Facing inference is sound:** `Interp.yawFor` infers near/far from `z >= 0` because the sim clamps every player to its own
  half (`Sim.luau:391-395`, `"stay inside own half"`), so the sign never flips; the formulas match `CourtView.yawFor`
  (`-facing` near, `pi + facing` far) and are tested (`interp.spec.luau:152-156`).
- **Stale stop:** `Interp.isStale` stops the override after `STALE_AFTER = 0.5` s without an accepted snapshot or with an empty
  buffer (`Interp.luau:93-95`, tested at 0.4 s fresh / 0.51 s stale); the frame loop then simply stops calling `applyPose`
  (`CourtRender.client.luau:102-110`).
- **Missing remote/court:** the remote is awaited asynchronously with `WaitForChild` (no timeout, no error) and ignored unless it
  is an `UnreliableRemoteEvent`; `Snapshot.decode` nil is dropped; a snapshot for an unknown court is buffered but
  `Venue.court(courtId) == nil` skips it; missing `Humanoid`/`HumanoidRootPart`/dead humanoids are guarded
  (`CourtRender.client.luau:85-89,114-131`). No code path can throw on the render thread.
- **No growing allocations:** buffers are bounded (`MAX_BUFFER` per court, keyed by a u8 court id), the tag sets are bounded by
  the tagged instances, and no per-frame table is stored; the per-frame tables are transient (see the comment finding).
- **Tests bite:** removing the `Snapshot.newer` check breaks the wrap test, trimming the wrong end breaks the MAX_BUFFER test,
  a wrong delay or pair breaks the midpoint test, dropping drag or a cap breaks the extrapolation tests, and flipping the yaw
  breaks the yaw test.

Findings:
- `src/shared/Interp.luau:67-70` (with `CourtRender.client.luau:130`) - JUDGEMENT - per-court `lastSeq` never resets: if the
  parallel server restarts its per-court sequence with each session (a plausible M3 implementation - a counter created with the
  session), `Snapshot.newer`'s half-range rule rejects the new session's low seq against the old high one and the court's
  snapshots are dropped until the sequence passes the old value (~18 min at 30 Hz), after which the buffer is stale and the
  renderer stops overriding that court (parts fall back to jittery 20 Hz replication). Contract-compliant as written, but M3
  and O1 must agree that `seq` is monotonic per court for the whole server lifetime, or the client should reset a court's
  buffer when `t` jumps forward by more than ~2 s; flag this at merge time.
- `src/client/CourtRender.client.luau:53-60` - JUDGEMENT - `shuttleVisible` only skips writing: when a snapshot says the shuttle
  is hidden the part freezes at its last CFrame instead of being hidden/parked, so a dead shuttle can look stuck on court after
  a point. The contract exposes the flag; setting `Transparency`/`LocalTransparencyModifier` (or parking the part) would honour it.
- `src/shared/Interp.luau:160-167` - JUDGEMENT - when visibility differs across the pair, the whole interval uses the newer
  snapshot's flag and its un-lerped position, so the shuttle appears/disappears at the start of the interval and pops to the
  newer position instead of moving. One send interval (~33 ms), cosmetic.
- `src/client/CourtRender.client.luau:82-96` - JUDGEMENT - the human override includes the local player and keeps running for up
  to `STALE_AFTER` (0.5 s) after the last snapshot, so the `PivotTo` done by `MatchSession.stop` / practice stop (and any other
  teleport or respawn) can be pulled back to a stale court position for up to half a second. The timing is exactly what the
  brief asks for, but skipping the local player (whose avatar is client-owned anyway) or dropping a court's buffer on
  `MatchEnded` would remove the end-of-match snap.
- `src/client/CourtRender.client.luau:114-119` - JUDGEMENT - if `CourtSnapshot` exists but is not an `UnreliableRemoteEvent` (or
  another producer creates it with the wrong class), the task returns and smooth rendering silently never starts; a one-time
  `warn` would make that configuration error visible. (No error is thrown, so the "missing remote" requirement is met.)

## Checks

Run in `/Users/knimf/BADMINTON-ROBLOX-wt/agy` (clean tree, head `9f27918`) with `~/.local/bin` on `PATH`:
- `lune run tests/run`: `Tests: 322 passed, 0 failed`
- `luau-lsp analyze src/shared tests`: exit 0, 0 errors
- `rojo sourcemap -o sourcemap.json && luau-lsp analyze --platform=roblox --definitions=$HOME/.local/share/luau-lsp/globalTypes.d.luau --sourcemap=sourcemap.json --ignore='**/vendor/**' src/server src/client src/first`: exit 0, 0 errors (`sourcemap.json` deleted)
- `rojo build -o /tmp/xo1.rbxl`: built OK (`/tmp/xo1.rbxl` deleted)
- `git status --short` after the checks: clean
- Merge base with main touches none of the O1 files, so a merge is conflict-free.

APPROVE 9f27918

# L1 — agent/agy at 4343ea5 (reviewer: opencode)

Pure court lobby: `src/shared/Lobby.luau` (immutable state machine: seats, host, host-only settings, start
conditions per mode, 5 s countdown, `MatchOpts` output) and `tests/lobby.spec.luau`. Reviewed against
`.orchestra/briefs/L1.md` and `src/server/MatchSession.luau`'s `start(opts)`/`Options` validation.

## Standards

- Scope: `git diff --stat main...agent/agy` is exactly the two owned files (`Lobby.luau` +381,
  `tests/lobby.spec.luau` +267); no server/client/shared file is touched.
- `--!strict` on line 1 of both files; `Lobby.luau` requires only `./Rules` and `./Types` (both pure), no `game`,
  `Instance`, service or Roblox type is used, so it runs in Lune unchanged.
- No input mutation: every action clones (`cloneSeats` 69-75, `cloneSettings` 77-79, `table.clone(state.order)`) and
  returns a fresh `State`; failures return the input `state` by identity (`fail`, 99-101), which the tests assert
  (`tests/lobby.spec.luau:24,29,34,93`). `tests/lobby.spec.luau:235-266` walks eight successive states and checks the
  originals; I could not find a path that mutates a caller's table.
- No deprecated APIs (nothing Roblox or time-based; `tick` takes `dt` instead of reading a clock), no debug leftovers,
  no magic numbers beyond the documented `COUNTDOWN_SECONDS`/format table.

Findings:
- `src/shared/Lobby.luau:149-165` - JUDGEMENT - `matchOpts` returns `format = FORMATS[state.settings.format]`, i.e. the
  shared `Rules.FORMAT_3X21`-style table by reference: the wiring layer (or a HUD) mutating `opts.format` would corrupt
  the global tuning constants. A two-field copy (`pointsToWin`, `deuceAt`, `cap`, `gamesToWin`) or `table.clone` keeps
  the output as pure as the state.
- `src/shared/Lobby.luau:200-207,227-234,263-270,286-293,342-349,360-377` - JUDGEMENT - the same six-field `State`
  constructor (`settings = cloneSettings(...)`, `hostId`, `order = table.clone(...)`, `seats`, `countdown`, `started`) is
  written out in six places; a field added to `State` needs six consistent edits and the `countdown`/`started` defaults
  are implicit. A `with(state, patch)` helper would remove the duplication.
- `src/shared/Lobby.luau:320-340` - JUDGEMENT - the mode-change re-seat silently reassigns players whose seat no longer
  exists to "the first free seat", which can move a player to the *other side* (near 2 -> far 1 when switching
  2v2 -> 1v1) with no flag or reason; the caller cannot warn the player, and `order` still lists them as if nothing
  happened. `setSettings` could return the moves (or refuse and ask players to switch themselves).
- `src/shared/Lobby.luau:13,18,50-51` - JUDGEMENT - `FormatId`/`Mode`/`BotLevel` are string unions but `matchOpts`
  indexes `FORMATS[state.settings.format]` and returns `format: MatchConfig` without a nil guard; safe today because
  `create` and `setSettings` are the only producers, but a hand-built `State` (`:: any`) from the wiring layer yields a
  nil `format` in the opts instead of an error.

## Spec

- **Seats and joining (OK):** canonical order near 1, far 1, near 2, far 2 (`makeSeats`, 57-67); `join` with an explicit
  seat rejects unknown/taken seats and a duplicate user (`167-193`), auto-seat takes the first free one, and 1v1 lobbies
  have no slot-2 seat at all so slot 2 is rejected there (tested `tests/lobby.spec.luau:31-44`). `switchSeat` rejects an
  occupied/same seat, moves the player and clears readiness (`238-272`, tested 47-67).
- **Host (OK):** first joiner becomes host (`202`), non-host leave keeps the host, host leave passes to `order[1]`, last
  leave clears it (`211-236`, tested 71-94); only the host can change settings (`306-308`, tested 101-104).
- **Settings (OK):** mode/format/bot level validated against the `Rules` formats (`309-318`), 2v2 -> 1v1 refused while
  more players than seats remain (`315-318`, tested 118-120), re-seat into surviving seats otherwise (tested 122-126).
- **Start conditions (OK):** `canStart` requires every seated human ready plus exactly 1+1 for 1v1, 2+2 for 2v2 and at
  least one human per side for `2v2_bots` (`122-147`, tested 131-183); `started` short-circuits, and no action that adds
  or clears ready can reach `canStart` without passing through `setReady`, so the countdown cannot start invisibly.
- **Countdown (OK):** 5 s (`42`), armed only by the ready toggle that first satisfies `canStart` (`286-298`), cancelled by
  unready, leave, join, switch and settings change (`205,232,268,347`), decremented by `tick` and launched at zero with
  `started = true` (`353-379`); tested end to end (185-232).
- **Opts output (brief-compliant):** `join`/`tick` never produce more than one seat per distinct user and never more than
  `maxPlayers` (`315-318`), so `humans` is unique and 1-4; in 1v1 the only seat is slot 1, so "slot 2 only in doubles"
  holds. `doubles = mode ~= "1v1"` (`53-55,160`) and `format` is a real `Rules` format, `botLevel` a valid level, all
  matching `MatchSession.start`'s expectations (`MatchSession.luau:139-155,170`).
- **Mergeability:** merge base `104eada`; main since then touches none of these paths, so this branch merges cleanly.

Findings:
- `src/shared/Lobby.luau:32-38` vs `src/server/MatchSession.luau:44-54,151` - JUDGEMENT - the seat shape is
  `{ userId, side, slot }` as the brief specifies, but `start(opts)` consumes `{ player: Player, side, slot }` and keys
  `seenPlayer` by `spec.player` and builds the actors folder from `opts.humans[1].player.Name`; the wiring task must map
  userId -> Player (and reject a player who left between lobby and launch) - that conversion is outside this task and
  untested here, worth an explicit integration test when the courts are wired.
- `src/shared/Lobby.luau:342-349` - JUDGEMENT - any settings change, even format-only, clears every `ready` and cancels
  a running countdown; a host fixing a typo in the format silently un-readies all four players. Documented in the comment,
  but the brief only asks for unready/leave to cancel.
- `src/shared/Lobby.luau:320-340` - JUDGEMENT - the silent side swap on 2v2 -> 1v1 described in Standards: a near-side
  pair can be split across the net without either player acting, which the spec's "switch seat" only ever does on request.
- `tests/lobby.spec.luau:47-67,96-127` - JUDGEMENT - the "invalid action returns the same state plus a reason" rule is
  asserted for duplicate/taken/full/not-in-lobby, but not for an unknown seat ref (e.g. `{ side = "near", slot = 9 }`),
  `matchOpts` before `canStart` (nil), or `tick` on an idle/started state (no-op); those branches are currently only
  reached by code review, and a regression there would not fail a test.
- `src/shared/Lobby.luau:233` - JUDGEMENT - `leave` copies `started = state.started`, so a leave after launch returns a
  started lobby with one fewer seat and a possible host handover, but nothing in the result tells the caller the live
  match must drop that player; harmless for the pure model (the courts own the live session), worth documenting when it
  is wired.

## Checks

Run in `/Users/knimf/BADMINTON-ROBLOX-wt/agy` (clean tree, head `4343ea5`) with `~/.local/bin` on `PATH`:
- `lune run tests/run`: `Tests: 335 passed, 0 failed`
- `luau-lsp analyze src/shared tests`: exit 0, no errors (only the usual "no definitions file" Roblox-platform warning)
- `rojo build -o /tmp/xl1.rbxl`: built OK (`/tmp/xl1.rbxl` deleted)
- `git status --short` after the checks: clean
- Merge base with main touches none of the two files, so a merge is conflict-free.

APPROVE 4343ea5

# K1 — agent/agy at aaf6023 (reviewer: Sonnet)

## Standards
- Only the four owned files changed; `--!strict`; no Roblox globals; inputs not mutated (Ranking returns copies, Matchmaker builds new tables). No HARD issue.
- JUDGEMENT: the Matchmaker tests skip several rules. There is no 2v2 widening test, no cap-at-600 test inside `pick`, no tie-break test, and no test that a 1v1 entry and a 2v2 entry never match. The double-booking test only asserts "no user twice", so it passes even if nothing matched. The determinism test never changes the input order.
- JUDGEMENT: a duo's rating is taken as `entry.rating` (the caller must send the party mean). This is undocumented.

## Spec
- Hand-computed: 1000 v 1000 in placement gives +20/-20 (K 40, expected 0.5), matches the test. A veteran team mean of 1100 v 1100 gives 1200 -> 1210 and 1000 -> 1010 (+10 each), also matches. Underdog 900 v 1300 with K 20: expected 0.0909, so +18.18 rounds to +18. A favorite win gives +2, so the upset test (18 > 2) is sound. Floor: 105 loses 20 -> 85, clamped to 100. Rounding is correct. Tiers 900/1100/1300/1500 and `validRating` (NaN, non-integer, wins > games, below floor) are correct.
- Matchmaker 2v2 pick by hand: duo 1100 v solos 1080 and 1120 (mean 1100) gives gap 0 and the duo stays on one side. Correct. Closest-gap 1v1 (1000 with 1020, not 1090) is correct. Widening by the longer waiter (180 gap, allowed 150 at 15 s and 200 at 20 s) is correct. The cap and step values are right in `allowedGap`.
- Would the tests fail if the rule broke? K placement: yes. Floor: yes. Team mean: yes. Tiers: yes. validRating: yes. allowedGap widening and cap: yes. 1v1 closest gap: yes. 1v1 widening: yes. Parties together: yes. 2v2 pick: only the count and the gap are checked, so a wrong side split (other than the duo) would not be caught. No double booking: weak, as above. Determinism: weak.

## Checks
- `lune run tests/run`: 348 passed, 0 failed.
- `luau-lsp analyze src/shared tests`: 0 errors (only the platform and definitions warning).
- `rojo build -o /tmp/xk1.rbxl`: OK, file deleted.

APPROVE aaf6023

# H1 — agent/agy at 4e19afa (reviewer: opencode)

## Standards
- Only the three owned files changed (`git diff --stat main...agent/agy`: `CourtView.luau` +41/-16, `OfficialsView.luau` +40/-16, new `Rigs.luau` 323; 3 files, +388/-16). No session, avatar, client, test or other file touched. `--!strict` in all three. No asset uploads and no free models: the only asset id is the default R15 walk `rbxassetid://507777826`, the one `Avatar.luau` already plays.
- JUDGEMENT `src/server/Rigs.luau:93` - `Players:CreateHumanoidModelFromDescription` is marked **deprecated** in the Roblox docs ("superseded by CreateHumanoidModelFromDescriptionAsync()"). Not HARD: the H1 brief names this exact function, and the Async variant takes the same arguments inside the pcall (it also stops blocking the caller). The lead should either switch to the Async call and update the brief, or knowingly accept the deprecation.
- JUDGEMENT `src/server/Rigs.luau:11` with `src/server/CourtView.luau:261` - the feet only stay on the floor while three magic numbers agree: `RIG_HEIGHT_SCALE = 0.87`, `0.875 * SCALE` in `drawActor`, and `BOT_HALF_HEIGHT = 0.875 * SCALE` in `src/client/CourtRender.client.luau` (a file H1 may not touch). Derive the rig scale from one target height so a later height change cannot float or sink the bots.
- JUDGEMENT - `WALK_ANIMATION` / `WALK_SPEED_STUDS` now exist in three places (`Avatar.luau:13-14`, `CourtView.luau:231`, `Rigs.luau:10`); one shared constants module would keep them honest.
- JUDGEMENT - small smells: `Rigs.createBot`'s `heightScale` parameter (`Rigs.luau:164`) is never passed by any caller; `export type Role` (`Rigs.luau:32`) is unused; `Figure.joints` is `any?` (`OfficialsView.luau:33`) where `Rigs.JointSet?` would type-check; the `OfficialsView` header still says "built from plain parts (no Humanoid)" (`OfficialsView.luau:2`) and is now false.
- No HARD standards issue.

## Spec
- API: every public function keeps its name and signature - `CourtView.part/build/newActor/yawFor/drawActor/handles` and `OfficialsView.build/floorCall/umpireWords` are unchanged; `Actor` only gains optional fields (`model`, `walkTrack`). The callers (`MatchSession.luau:200,289`, `PracticeSession.luau:105,134`, `BotDemo.server.luau:32,78`, `Match.server.luau:132`) type-check unchanged.
- Body and tagging: `newActor` returns `body = rig.root` (the HumanoidRootPart); `SnapshotSender.tagActor` still writes Court/Index/Kind="body" on it, and `drawActor` still moves it to `h.v3(p.pos) + 0.875*SCALE` (`CourtView.luau:261`), the same offset the client uses, so server and renderer agree. The HRP is the only anchored part, every part gets `CanCollide = false` (`Rigs.luau:114-119`), and name/health display are off (`Rigs.luau:121-124`).
- Racket: welded to `RightHand` with `WeldConstraint`s at the same `inHand` CFrame as `Avatar.wear` (`Rigs.luau:133-160`). The invisible proxy part keeps `SnapshotSender.tagActor` and BotDemo's `racket.Color` write working without the client's per-frame racket CFrame fighting the weld. JUDGEMENT: the proxy is a stray invisible 0.2-stud part at the world origin (`CourtView.luau:239`), and the exhibition loses the "racket turns red when the string snaps" cue plus the bot's real racket model - the welded one is always `courtline`.
- Fallback: the create call is inside a pcall and a half-built model is destroyed (`Rigs.luau:92-101, 104-110`); `createBot`/`createSeated` return nil and `CourtView.newActor` / `OfficialsView.figure` fall back to exactly the old block body+racket / block figure. JUDGEMENT: nothing requires CourtView or OfficialsView, so the fallback (the path Lune would take) is only reachable in Studio and is untested.
- Officials: built at the Venue spots (`Venue.at` via `world()`, unchanged), seated by Motor6D C0 hip/knee angles (`Rigs.luau:283-297`), with rest/in/out poses (`Rigs.luau:206-252`); `signal()` re-poses under a token, so a newer call cancels the old 1.5 s timer and the judge always returns to rest (`OfficialsView.luau:150-160`).
- Walk animation: same id and speed constant as `Avatar.luau`, loaded on the rig's Animator (created if absent), guarded by `IsPlaying`, faded out over 0.15 s, played server-side like `Avatar.draw` so it replicates.
- Lifecycle and cost: Rigs creates no connections; the rig, its welded racket and its Animation sit under the actors folder and go with `actors:Destroy()` in `MatchSession.stop` (`MatchSession.luau:622`) and `PracticeSession.stop` (`PracticeSession.luau:362`), while BotDemo keeps its folder across pauses on purpose. `drawActor` allocates nothing per frame beyond the CFrames it already made. 4 courts x 9 officials = 36 rigs (~16 parts each) at `Match.server` startup, plus up to 4 bots per court with a ~20-part racket each - sensible.
- JUDGEMENT `src/server/Rigs.luau:11` - height. The comment says "~5.2 studs tall"; the arithmetic says ~4.5. A default R15 puts the HRP centre `0.5 * HRP.Size.Y + HipHeight` = 3.0 studs above the feet (Roblox Humanoid docs) and this repo treats a default R15 as 5.2 studs (Venue.luau:6), so HeightScale 0.87 gives an HRP centre at 2.61 (feet flush with the shared 0.875*SCALE offset - good) but a total height of ~4.5 studs: ~1.52 m against the old 5.2-stud block body and a 1.75 m human avatar. To keep 1.75 m, use HeightScale 1.0 and lower the HRP ~0.4 studs inside the rig (RootJoint C0) so it still sits at 0.875*SCALE; otherwise accept visibly shorter bots. Please confirm in Studio, including that HeightScale scales HipHeight with the body (if it does not, the feet sink ~0.27 studs).
- JUDGEMENT `src/server/Rigs.luau:283-297` - the seated pose puts the hips at `seatY + 0.65 - ~0.87` (about `seatY - 0.22`) and then drops 0.87-scaled shins (~1.74 studs) straight down from the knees, so the six line judges and the coach (seat 0.45 m ~ 1.34 studs) end with their feet ~0.6 studs under the floor and their torso bottom ~0.2 studs into the seat; only the umpire's high chair clears the floor. Bend the knees less, raise the hips, or add a footrest, and check in Studio.
- JUDGEMENT `src/server/Rigs.luau:206-252` - "out" is a +/-90 deg rotation about each shoulder's local Z and the hips/knees are +/-85 deg about local X; whether that reads as arms straight sideways (not forward) and thighs forward (not backward) is only verifiable in Studio. The "in" pose staying close to a hanging arm is right.
- No HARD spec issue.

## Checks
Run in `/Users/knimf/BADMINTON-ROBLOX-wt/agy` (clean tree, head `4e19afa`) with `~/.local/bin` on `PATH`; `git merge main` first in `/Users/knimf/BADMINTON-ROBLOX-wt/opencode` (already up to date at `62bbed4`):
- `lune run tests/run`: `Tests: 386 passed, 0 failed`
- Roblox type check (`rojo sourcemap` + `luau-lsp analyze --platform=roblox --definitions=... src/server src/client src/first`): exit 0, 0 diagnostics; `sourcemap.json` deleted
- `luau-lsp analyze src/shared tests`: exit 0 (only the usual platform/definitions warning)
- `rojo build -o /tmp/xh1.rbxl`: built OK; file deleted
- `git status --short` in the agy worktree after the checks: clean

APPROVE 4e19afa

---

# Review: M4 mesh rackets and shuttle (agent/agy bb0e2d9) — claude (lead), 2026-11-30

opencode's review was stopped by the owner and workers are paused for code, so the lead reviewed it.

Findings
1. CHANGES (fixed by lead on claude/m4, 5099e0c): RankedUI checked `workspace:GetAttribute("ReservedMatch")`, which
   nothing sets, so a reserved server never fetched its room lobby. Restored `game.PrivateServerId ~= "" and
   game.PrivateServerOwnerId == 0` (the same test ReservedMatch.server uses).
2. CHANGES (fixed by lead, 5099e0c): CourtRender set the shuttle to `CFrame.new(pos)`, dropping the upright rotation
   CourtView gives the mesh. It now keeps `part.CFrame.Rotation`.
3. OK: Rigs Root C0 shift (rigFootOffset - BOT_HALF_HEIGHT) puts feet at y = 0; BOT_HALF_HEIGHT equals
   CourtRender's 0.875 * SCALE; RacketModel SCALE = Venue.SCALE is the same value as before.
4. OK: MeshCache pcall + retry + failure cache; every caller falls back to part-built geometry.
5. Follow-up (not blocking): all rackets of a tier share one mesh, so per-racket colour schemes no longer show when
   meshes load; mesh head/cork direction still needs a look in Studio (only the longest axis is aligned).

Checks on bb0e2d9 + 5099e0c: lune 386 passed; luau-lsp shared/tests 0 errors; roblox analyze 0 errors; rojo build OK.
Merged through claude/m4 so the fixes land with it.

APPROVE bb0e2d9

---

# Review: five follow-ups (f8dd085) — claude (lead), 2026-12-03

1. Sound paths (2779418): OK. Every rbxasset path in SoundAssets now exists in Studio's content/sounds
   (volume_slider.ogg, action_jump_land.mp3, action_get_up.mp3, action_footsteps_plastic.mp3, action_jump.mp3).
   Placeholder sounds; real uploaded sounds can replace them later.
2. Craft name + pendingCraft (92a3b52): broadcast filter OK; pendingCraft stored in the profile before the prompt and
   cleared after the grant OK. CHANGES (fixed by lead in edd4570): validProfile rejected a profile whose pendingCraft
   failed CustomRacket.validateBlueprint, and validProfile runs on load where a failure resets the whole profile;
   a stricter blueprint rule later would wipe players with a craft waiting. Loading now only needs a table;
   validSave (and the store) check the blueprint. Tests adjusted: bad blueprints load but are never saved.
3. OnSessionEnd guard (42086a7): OK; PlayerRemoving clears sessions[player] before EndSession, so no kick and no leak.
4. Sim gear hook tests (f667d03): OK, observable behaviour only, no source change.
5. Arena (f8dd085): OK; the sign sits above the door beam, the canopy starts 12 studs out, three hangers per rail;
   spawn (z = 87) still under the canopy, kiosks still on the pavement.

Checks on f8dd085 + edd4570: lune 433 passed; luau-lsp shared/tests 0 errors; Roblox analyze 0 errors; rojo build OK.

APPROVE f8dd085
