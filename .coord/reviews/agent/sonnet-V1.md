# Review: `agent/sonnet-V1` (`c65ae59`)

## Standards

- Owned files only: `src/server/{CourtView,MatchSession,Match.server,BotDemo.server}.luau`, `src/client/{MatchHud,MatchCamera}.client.luau`, and `src/shared/MatchProtocol.luau` (+1 line adding `court: number?` to `MatchView`).
- `--!strict` at the top of every changed file; `src/shared/MatchProtocol.luau` remains pure Luau.
- No deprecated Roblox APIs (`task.wait`, `task.spawn`, `task.delay`, `os.clock`, `CFrame.lookAt`, `Model:PivotTo`, `AssemblyLinearVelocity`, `TextButton.Activated`).

Findings:

- `src/client/MatchHud.client.luau:92-98` - JUDGEMENT - `UIScale` is parented to a full-screen `root` (`Size = UDim2.fromScale(1, 1)`), which shrinks `root`'s rendered bounding box from the top-left instead of keeping the top-right controls pinned to the right edge - On a 568×320 landscape phone (`Scale ≈ 0.789`), `root` becomes ~448 px wide so the top-right `New shuttle` / `Leave` buttons sit ~120 px inward from the right edge of the screen; setting `root.Size = UDim2.fromScale(1 / s, 1 / s)` inside `fit()` (or putting `UIScale` on each corner container) keeps the right-hand controls pinned to the corner.
- `src/server/BotDemo.server.luau:116-124` - JUDGEMENT - `paused()` is checked in the `while` header and after `draw(r)` but not immediately after `RunService.Heartbeat:Wait()` - If a player starts a match on Court 1 while `BotDemo` is yielded at `Heartbeat:Wait()`, the exhibition runs one extra sim tick and writes `court.shuttle.Position` for a single frame before pausing; adding `if paused() then break end` right after `Heartbeat:Wait()` avoids that one-frame flicker.

## Spec

- Four independent sessions (`sessions[id]`), one per `Venue.COURTS` entry, with `byPlayer[player]` ensuring a player can join at most one session at a time (`Match.server.luau:38-39, 81`).
- Exhibition on Court 1 (`BotDemo.server.luau:16, 89-105`) pauses and hides `BotExhibition` when `InUse` is set on Court 1's folder, and resumes with a fresh match and scoreboard updates once Court 1 is free.
- `CourtView.build(court)` builds each court under `workspace.Courts.<name>` with `Venue.COURT_FLOOR_M` floor + run-off (bottom flush at `y = 0`, no Baseplate assumptions), court lines, net, posts, painted court numbers on both run-offs, `v3` / `padPosition` / `exitCFrame`, and two-sided physical scoreboards (`1.2 * SCALE` tall) at `Venue.SPOTS_M.scoreboardNear` and `scoreboardFar`. Floating billboard above the net is completely removed.
- `MatchSession` takes the court handle and offsets avatar, bot actor, shuttle, and exit teleport to it, sends `court = court.court.id` in `MatchView`, and updates/clears the court's physical scoreboards.
- `MatchHud` uses a compact top-left TV-style scoreboard (two rows of serve dot / name / games / score), compact gear & message lines underneath, top-right buttons with `New shuttle` acceptance toast (`"New shuttle on the next serve"`), and `UIScale` for small landscape phones.
- `MatchCamera` reads `Venue.court(view.court)` to centre on the active court instead of assuming the origin.
- Dome fit check against `agent/agy` (`src/server/Arena.luau`): all four courts (`x ∈ [-87.01, 87.01]`, `z ∈ [-28.82, 28.82]`), scoreboards (`z ∈ [-28.15, 28.15]`), pads (`x = -88.67..-82.67` on Court 1), exit CFrames (`x = -85.67, z = 12.48` on Court 1), and camera (`y = 17, z ≤ 34`) sit cleanly inside `Venue.DOME` (`±110, ±55, height 60`) with no collisions against the floor slab (`y = 0`), ad boards (`z = ±31.8`, `x = ±93`), officials' desk (`z = -35.2`), or spectator stands (`z = ±39.5`).

## Checks

All run in `/Users/knimf/BADMINTON-ROBLOX-wt/sonnet-V1` at `c65ae59`:

- `lune run tests/run`: 263 passed, 0 failed
- `luau-lsp analyze src/shared tests`: 0 errors
- `rojo sourcemap -o sourcemap.json` + `luau-lsp analyze --platform=roblox --definitions=$HOME/.local/share/luau-lsp/globalTypes.d.luau --sourcemap=sourcemap.json --ignore='**/vendor/**' src/server src/client src/first`: 0 errors (sourcemap deleted)
- `rojo build -o /tmp/xv.rbxl`: OK (output deleted)

APPROVE c65ae59
