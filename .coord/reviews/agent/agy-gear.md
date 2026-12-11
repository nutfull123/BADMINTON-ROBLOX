# Review: controls §16 + gear/bag/kit + stamina HUD (agent/agy-gear d6adcf0 -> agent/openbot-gear 97ecffb) — openbot, 2026-12-12

Spec: `docs/controls-redesign.md` (§16) and `docs/gear-academy-outdoor.md` (§2–§5, §8).
Base: `origin/main` (`22306e6`). Reviewed commits: `9a5b731`, `d2bcc82`, `e733539`, `d6adcf0`, `6abfcf8`, `97ecffb`.

## Local checks (re-verified after all fixes)

- `lune run tests/run`: **448 passed, 0 failed**
- `luau-lsp analyze src/shared tests`: **0 errors**
- `luau-lsp analyze --platform=roblox ... src/server src/client src/first`: **0 errors**
- `rojo build -o /tmp/check.rbxl`: **OK**

## Studio play-test evidence (on `BADMINTON-ROBLOX-openbot-gear-6abfcf8.rbxl`)

1. **Case 1 — Perfect cue & timing window (§16.1, §16.4)**:
   - Play-test of `d6adcf0` found the ring mixing drawn shuttle position with newest velocity and drawn (0.1 s old) player, turning green too early/late. Fixed in `6abfcf8` (`Interp` pose velocity/time/delay, `ShotControl.drawnTimeToContact`, `ShotControl.perfectCue` requiring `>= 0.25 s` hold).
   - Verified on live Studio with real `LeftShift` input: ring turns green at `ttc = 0.165 s` and stays green for `0.200 s`; `MatchHudGui` timing pip turns green inside the green band; quick taps (`0.05 s`) never turn the ring green and never grade `perfect`.
   - Releasing inside the green window grades `perfect` on the server: Drive 3/3 `perfect`, Clear 3/3 `perfect`, Jump Smash 6/6 `perfect`, full bot match 46 `perfect` / 25 `normal` / 2 `mishit`.
2. **Case 2 — Power-shot-only charge (§16.2)**:
   - Low Drive feed (`chargeProbe`): `none` 2.74 m/s (stamina 1.000->1.000), `soft` 2.53 m/s (1.000->1.000), `attack` (Drive, non-power) 2.80 m/s (1.000->1.000), `lift` (power) 2.00 m/s (0.996->0.965).
   - Overhead Smash feed (`chargeProbe`): `none` 3.13 m/s (1.000->1.000), `soft` (Drop, non-power) 2.91 m/s (1.000->1.000), `attack` (Smash, power) 1.97 m/s (0.996->0.965).
3. **Case 3 — Coach 8 drills**:
   - Move (1/8), Drive (2/8), Clear (3/8), Drop (4/8), Net Shot (6/8), Dive & Get Up (7/8), Serve (8/8) all passed 3/3 (`Practice complete`).
   - Jump Smash (5/8) re-verified with jump-then-release timing: 6/6 `perfect`, 2/3 passes cleanly.
4. **Case 4 — Mobile layout & touch controls**:
   - `MatchInput.client.luau` clamps touch scale `0.9..1.4` (smallest button `54 * 0.9 = 48.6 px >= 44 px`), slide-to-switch via `InputMap.switchTouch`.
   - `BagHudGui` (`108x44`), `BagGui` (4 tabs, verified visually at `1077x294` ultra-short viewport), `ShopGui`, and `LobbyGui` use responsive `UIScale`.
   - Real physical phone haptic / multi-touch / FPS remain unverified in Studio.
5. **Case 5 — Full 1x15 bot match**:
   - Completed Court 2 solo bot match to `MatchEnded`: won **15–11** (`games 1-0`, `+40` coins `350 -> 390`, result card shown, string wear persisted `100% -> 91%`).
6. **Bag, kit, held racket, stamina, legacy save**:
   - Bought and equipped `cobaltCourt` kit (`500 -> 350` coins).
   - Off-court avatar kept original Roblox torso color (`180,58,52`); on-court painted Cobalt Court (`42,108,214`); restored (`180,58,52`) after exiting court.
   - Single racket verified everywhere: `HeldRacket(Model)` off-court, `Racket_starterAttack(Model)` on-court, `HeldRacket(Model)` restored after match.
   - Stamina bar (`แรง`), fatigue line (`ล้า`), and `แรงต่ำ` label verified in `MatchHudGui`; `maxFatigue = 0.118`, `minStamina = 0.784` in normal play (low-stamina `< 0.30` sweat particle emitter verified in code, not triggered during normal rallies).
   - Legacy save without `ownedKits`/`equippedKit`/`ownedSocks`/`equippedSocks` passes `Economy.validSave` and reconciles cleanly via `PlayerData` (`ProfileStore:Reconcile()` + `Economy.cleanLoaded`).

## Finding fixed in this pass

- `src/server/PracticeSession.luau`: during `stage == "reset"` / `"complete"`, `view.phase` stayed `"rally"`, so a missed locked shot kept `(Lock)` visible on `MatchHudGui` until the next swing or press. Changed `phase` to `"point"` during `reset`/`complete` so `MatchInput` clears `previewArmed` cleanly between feeds.

## Remaining / out of scope for this branch

- Two-player Studio server test, live DataStore save test on a published place, and physical phone test (haptics, multi-touch, FPS).
- Outdoor courts, Academy, and court-type separation (`Courts.freeCourt` / `Match.server.luau` / `Venue.freeMatchCourt`) stay in Gate C on a separate branch.

APPROVE 97ecffb
