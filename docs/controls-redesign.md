# Hitting controls redesign (spec)

Owner-approved 2026-12-03 after four rounds of questions and an agent discussion
(`docs/discussions/controls-redesign.md`). Why: `docs/adr/0001-auto-racket-and-auto-swing.md`. Words: `GLOSSARY.md`
(shot button, armed shot, shot switch, placement, auto-return, timing grade, mishit). This replaces the current
racket-aiming controls; the shots and their physics stay exactly as they are.

## 1. What must not change

- The shot set and every launch, charge, stamina, gear and shuttle number in `src/shared` (Shots, Physics, Tuning,
  EquipmentTuning), except the two rules in 6 and 7 below.
- Bots: `Bot.botIntent` keeps producing sim intents as today; bot swings keep the geometric perfect test.
- Economy, ranked, career, shop. `Economy` keeps accepting the legacy `settings.aimMode` (old saves have it) but
  nothing reads it any more.

## 2. Inputs (one scheme, mobile first)

| Action | Touch | PC | Gamepad |
|---|---|---|---|
| Move (and placement) | left stick | WASD / arrows | left stick |
| Attack | big button | left mouse | RT |
| Soft | button | right mouse | LT |
| Lift | button | Left Shift | RB |
| Jump (hold to charge, as today) | button | Space | A |
| Dive | button | C | B |
| Zoom | pinch | mouse wheel | D-pad up/down |
| First-person view | zoom fully in | zoom fully in, or F | zoom fully in |
| VAR challenge (unchanged) | HUD button | V | HUD button |

- The mouse is never locked; Ctrl no longer frees it. Movement is always court-relative (W/up = toward the net) in
  every camera view.
- Touch: a finger can slide from one shot button to another without lifting; that is a shot switch.

## 3. Armed shot (auto-swing)

- Pressing a shot button arms that shot. Charge = `Sim.chargeLevel` of the time held (full at 1.2 s, capped by
  stamina and fatigue). Releasing early locks the charge; the shot stays armed. Only power shots charge (16.2).
- Shot switch: pressing (or sliding to) another shot button changes the armed shot and keeps the charge.
- The server plays the armed shot itself: on the step where the predicted time until the shuttle crosses the
  player's racket plane is at most `SWING_WINDOW` (0.12 s), it starts the swing (sim `release`, or `basicSwing` for a
  drive). The racket stays placed by `Assist.autoRacket` as today; serves keep `Rally.aimServe`.
- An armed shot is cleared when it is played or when the rally ends.

## 4. Which shot a button makes (one pure function, shared by server, HUD and ring)

Contact point = the predicted intercept on the racket plane (the same prediction the auto racket uses).

- Serve: Soft → short serve; Lift and Attack → long serve.
- Attack: contact above head height (`Tuning.heightOf(stats)`) → smash (a smash while airborne is the jump smash);
  otherwise a basic drive. The forehand or backhand side comes from where the contact passes the body. Use 0.1 m
  hysteresis on the head-height test per player so the answer does not flicker.
- Soft: contact within the front court (no farther from the net than the short service line, 1.98 m) and below the
  net tape (1.524 m) → net shot; otherwise drop.
- Lift: clear (underhand when low; the sim already handles the height).

## 5. Placement

At swing start, the left/right part of the move input (analog on sticks) becomes the sim flick:
`flick.x = tilt * FLICK_FULL` mirrored for the side, so leaning right sends the shuttle to the right half of the
other court as seen by the hitter. No tilt = straight down the middle of the shot's natural line. Forward/back
input does not change placement; length comes from the shot.

## 6. Timing grade (sim change, human swings only)

Times are measured on the server with the lag credit in 8.

- Perfect: released 0.04 to 0.20 s before contact, after holding at least 0.25 s. The racket's `sweetSpot` gear
  effect widens this window by `(1 + sweetSpot)`. Perfect keeps today's perfect effects (tighter spread, flatter
  arc, smash x1.1).
- Mishit: armed (or switched) less than 0.10 s before contact, or contact beyond 85% of the reach, or zero stamina.
  A mishit is the sim's `weak` quality (weak launch, x3 string wear).
- Normal: everything else, including holding through contact and releasing early.
- The grade travels in the intent (for example `grade = "perfect" | "normal" | "mishit"`). When present, `Sim`
  uses it instead of the geometric sweet-spot test; when absent (bots) nothing changes. A wrong-side basic stays weak.

## 7. Strings (owner rule: frequent mishits can snap the string)

- Only mishits can snap a string (remove the high-charge smash rule). Max 2% a hit as today.
- Snap floor: condition 25, raised to 40 for a player who mishit 3 times within 10 s (per player, per match).

## 8. Lag fairness

The server stamps press and release when they arrive and credits both back by the same amount,
`min(RTT / 2, 0.12 s)`, with the player's round trip from Roblox (check the units of `Player:GetNetworkPing` in the
docs first). The charge length is unaffected; a client can never claim more credit than that.

## 9. Auto-return

If nothing is armed when the shuttle reaches the player, the server plays a basic drive with zero charge and a
normal grade, but only if the player moved or pressed a button in the last 2 s, and never in ranked
(`MatchSession` gets an explicit `ranked` option; `ReservedMatch` passes it for ranked tickets).

## 10. Feedback

- Shuttle ring (client, local only): while the shuttle is incoming, a ring on it shows what Attack would play now:
  red = smash, white = drive (same function as 4, same hysteresis).
- Power bar: names the armed shot as it resolves now ("ตบ Smash", "ไดร์ฟ", "หยอด Drop", "หน้าเน็ต Net",
  "เคลียร์ Clear", serves) with the charge and the existing tired cap line.
- Timing marker on the power bar: the time left until contact, with the perfect zone marked, so the 0.04-0.20 s
  window can be learned. The zone and the ring's perfect cue follow what the player sees (16.1).
- Hit grade feedback: the snapshot carries the grade of the last hit (next to `hitSeq`/`hitKind`); the client plays
  a bright sound and a short `HapticService` pulse on touch for perfect, and a dull sound for a mishit.

## 11. Camera

- Default: the current follow camera (high, behind the baseline, following the player sideways).
- Zoom in and out within sensible limits (wheel, pinch, D-pad). Zooming fully in, or F, switches to first-person:
  eye height, turning smoothly toward the shuttle by itself (no mouse look), the player's own body hidden locally.
  Zooming out or F returns to the follow camera.

## 12. Practice drills

Same eight drills and pass rules; texts, key names and coach tips for the new buttons: basic → Attack on a low
shuttle (side chosen for you), clear → Lift, drop → Soft, smash → Attack on a high shuttle, net → Soft in the front
court, serve → Soft short / Lift long, move and dive unchanged. Tips mention the perfect release (the green ring, 16.1).

## 13. Remove

Shoulder and cursor aim modes (M key, Aim button), the crosshair, the aim marker ball, the see-through body, mouse
lock and Ctrl, `src/shared/ShoulderCam.luau` and its tests, the aim and look code in `InputMap`, `MatchInput`,
`MatchCamera`, `ControlState` and `MatchHud`. Keep `CourtRender`'s arm pose (it follows the server's racket head).

## 14. Where it lands (expected touch points)

Shared (pure, tested): a new controls module for 3-9 (shot resolution, grade, placement, auto-return rules),
`Assist` (expose the intercept time and point), `Sim` (grade from the intent), `Equipment`/`EquipmentTuning` (snap
rule), `MatchProtocol` (the new client message and its sanitizer), `Snapshot`/`Interp` (hit grade), `Drills`,
`InputMap` (new key map), `GLOSSARY.md` stays in step. Server: `MatchSession`, `PracticeSession`, `SnapshotSender`,
`ReservedMatch.server` (ranked flag). Client: `MatchInput`, `ControlState`, `MatchHud`, `MatchCamera`,
`CourtRender` (ring), `MatchAudio` (grade sounds).

## 15. Acceptance

- Lune tests cover: every button-to-shot case in 4 (including serves, front-court net, hysteresis), placement sign
  for both sides, each grade rule and boundary, the sweet-spot widening, auto-return eligibility (moved, idle,
  ranked), snap only on mishit and the 25/40 floor, the lag credit cap, and the protocol sanitizer rejecting bad
  shapes, NaN, out-of-range times and unknown buttons.
- All AGENTS.md checks pass (Lune, both luau-lsp runs, rojo build).
- Studio play-test (MCP): a practice session and a match against a bot on desktop and on the smallest phone in the
  Device Simulator: each button plays the expected shots, the ring and power bar names agree with what is played,
  perfect and mishit give their feedback, zoom and first-person work, the mouse is never locked, no script errors.

## 16. Fixes after the first play-test (owner-approved 2026-12-03)

These change only what they name in 3, 6, 10 and 12; every tuning number stays as it is.

### 16.1 The perfect cue follows what the player sees

Why: the client draws every court `Interp.RENDER_DELAY` (0.10 s) behind the server clock, while the server grades a
release against its own shuttle (6) and the lag credit (8) covers only the input's trip. The timing marker measured
the drawn shuttle, so most of its green zone could never be perfect (a still-held shot is already played when the
drawn shuttle is 0.14 s away), and the hit sounds played 0.1 s before the drawn contact.

- The server's grade rules (6, 8) do not change.
- `ShotControl.perfectSeenWindow(sweetSpot, rttSeconds)` (pure, tested) returns the range of the drawn shuttle's time
  to contact in which a release is graded perfect. With D = `Interp.RENDER_DELAY`, (lo, hi) =
  `perfectWindow(sweetSpot)`, c = `lagCredit(rtt)` and u = rtt / 2: from `D + u + max(0, lo - c)` (the release must
  reach the server before a still-held shot is played) to `hi + D + u - c`. rtt 0 gives 0.14-0.30 s; rtt 0.2 s gives
  0.20-0.30 s.
- Timing marker (MatchHud): its green zone is that window for the player's own ping
  (`Players.LocalPlayer:GetNetworkPing()`, the same reading the server uses).
- Perfect cue: the ring on the incoming shuttle (10) turns green while the drawn time to contact is inside that
  window, and shows red/white (what Attack would play) the rest of the time.
- Hit sounds and the perfect haptic (MatchAudio) play when the drawn shuttle reaches the hit: at the server time of
  the snapshot that reports the hit plus D, on `workspace:GetServerTimeNow()`, not when the snapshot arrives.
- Practice drill texts and coach tips say "release when the ring turns green" instead of seconds.

### 16.2 Only power shots charge

- Power shots are the smash (and jump smash), clear, short serve and long serve. They charge as in 3, and while one
  is held the player moves at `CHARGE_MOVE_FACTOR` and drains stamina, as today.
- A basic drive, drop or net shot has no charge. While the armed shot resolves to one of them (4), the human intent
  carries no `charging` (full speed, no stamina drain), and at the swing its `chargeTime` is 0, so a human drop always
  lands short (the zero-charge depth, `DROP_DEPTH_MIN`). The hold time keeps counting for the 0.25 s perfect rule and
  for a power shot if the resolution changes before contact (Attack: drive to smash).
- Power bar: for a drive, drop or net shot it shows the shot name with an empty bar and no percent, as the
  after-swing badge already does for drive and net.
- Timing grades (6) do not change for any shot. Bots are unchanged (they build their own intents).

### 16.3 Acceptance

- Lune tests: `perfectSeenWindow` at rtt 0, 0.2 s and past the 0.12 s credit cap, with and without sweetSpot; a held
  drive, drop and net shot give an intent without `charging` and a swing with `chargeTime` 0; smash, clear and
  serves are unchanged.
- Studio play-test: releasing on the green ring gives perfect and the timing marker agrees; the hit sound plays as
  the racket meets the drawn shuttle; holding Soft, or Attack on a low shuttle, no longer slows the player; drops
  land short; smash, clear and serves charge as before.

### 16.4 Fixes after the second play-test (lead-approved 2026-12-12)

Why: in Studio on agent/agy-gear d6adcf0 (practice drive drill, the server's grade logged next to the client's
ring), the ring turned green only 0.05-0.10 s before the server's contact and stayed green past it, so a release on
green reached the server after the 0.04 s edge and was graded normal (a tap there was a mishit); on 5 of 8 feeds it
also flashed green 0.3-0.4 s before contact. Causes: the ring mixed the drawn shuttle position with the newest
snapshot's velocity (a falling feed then "hit the net" in the prediction), and it measured from the drawn local
player, 0.1 s behind while the player walks in. Releasing on green almost never gave perfect.

- The ring's timing comes from the newest server state, not the drawn pose: `Interp.sample(buffer, serverNow,
  arrivalNow, 0)` is the newest snapshot advanced to now with the same capped extrapolation (poses now carry the
  shuttle velocity and drag that match their position, and the server time they stand for), and
  `ShotControl.drawnTimeToContact` is the server's intercept time from that state plus D. The drawn shuttle follows
  the same path D behind, so this is still the drawn time to contact of 16.1 and the window does not change. The
  ring is still drawn on the drawn shuttle.
- Green means "release now and it is perfect": inside the window and the held shot has charged at least
  `PERFECT_MIN_HOLD` (0.25 s). A tap, a shot already released (locked) or no button held shows no green
  (`ShotControl.perfectCue`). The timing marker's pip uses the same cue (green and wider).
- Smash ring: perfect is green and thicker (outer stroke 6, inner 3.5 instead of 3.5 and 2), so it does not rely on
  red to green alone (green is about 2.3:1 against the court).
- Drill texts for the drive, drop and smash say to hold the button before releasing on green.
- Acceptance: Lune tests for the pose velocity, time and delay; the cue's window and hold rule; the time to contact
  within 5 ms of the server's for a standing player and 10 ms for one walking in at 3 m/s, and green only while a
  release would reach the server 0.04-0.20 s before contact on the coach's drive feed. Studio: releasing on green
  after holding at least 0.25 s gives perfect; taps give normal.
