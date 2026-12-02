# Review: hitting controls redesign (agent/agy-controls, 0f401c8) — claude (lead), 2026-12-03

Spec: `docs/controls-redesign.md`. Diff: origin/main...0f401c8, 34 files. Play-test in Studio (MCP) on
`build/agy-controls.rbxl`.

## Scope and standards

- Forbidden modules untouched (Shots, Physics, Tuning, Bot, Economy, Ranked, Career, Shop, server/vendor).
  EquipmentTuning only gains `SNAP_STREAK_SAFE_ABOVE = 40`. Economy still accepts the legacy `settings.aimMode`.
- ShoulderCam and its tests are removed; CourtRender keeps the arm pose (§13). `--!strict` everywhere; ShotControl is
  pure and has Lune tests for each item in §15.

## Spec check (§2-§13)

OK: key map; armed shot, early-release lock, switch keeping the charge; one resolver for server, power bar and ring
with 0.1 m hysteresis; placement sign on both sides (checked against Shots: x = sgn*h*sin(az)); grade rules and the
sweet-spot widening; snap only on mishit with the 25/40 floor; lag credit from `GetNetworkPing` (seconds) capped at
0.12; auto-return (2 s activity, never ranked, `ReservedMatch` passes `ranked`); hit grade byte with perfect/mishit
sounds and haptics; zoom, F and zoom-in first-person with the body hidden locally; mouse never locked; drill texts.

## Findings

1. CHANGES, fixed by the lead (see below): an armed shot swung at contacts it could not reach. `Assist.intercept`
   returns time 0 once the shuttle is past the racket plane and the landing point when it lands short, so on every
   high shuttle the armed swing fired while the shuttle was 4-5 m up. The input queue re-armed a still-held button
   right after the swing (input arrives every frame), so a held Lift/Soft/Attack swung every 0.35 s until the shuttle
   landed: in Studio, 4 swings per feed and stamina 0.93 -> 0.84 with no hit (clear, drop and jump smash drills).
   The re-arm also broke §3 ("cleared when it is played") and let a held button play every shot at full charge in
   ranked, where auto-return is off.
2. CHANGES, fixed by the lead: the perfect window was 0.12-0.20 s, not 0.04-0.20. The swing started at
   `SWING_WINDOW` (0.12 s) with the grade fixed at that moment, so a release 0.04-0.12 s before contact (inside the
   band the timing marker shows) could only be normal.
3. Nits, not blocking: `ShotControl.SNAP_FLOOR_STREAK` repeats 40 instead of using
   `EquipmentTuning.SNAP_STREAK_SAFE_ABOVE`; the controls numbers live in ShotControl, not Tuning; the power bar shows
   a charge % while a drive (charge 0) is armed.
4. Follow-up, already on main: SnapshotSender's velocity-jump hit detection adds 2-3 hit pulses right after a hard
   hit (drag slows the shuttle by more than 6 m/s between sends), so extra hit sounds play.
5. Follow-up, drill feel: the drive and net feeds land 1-2 m in front of the start spot and the player is put back
   there on every feed, so standing still always misses; the net feed is barely reachable from there.

## Merge

SoundAssets conflict: main's working sound paths plus this branch's `hitPerfect` and `hitMishit`.

APPROVE 0f401c8
