# Review: `agent/sonnet-M2` (commit `e327f16`)

Client-side match controls (`InputMap` + tests, `MatchInput.client`), match camera (`MatchCamera.client`), and match HUD + result card (`MatchHud.client`), reviewed against `.orchestra/briefs/M2.md`, `src/shared/MatchProtocol.luau`, `/Users/knimf/BADMINTONGAME/src/input/intent.ts`, and integration with `agent/sonnet-M1`.

## Standards

- Scope: `git diff --stat main...agent/sonnet-M2` adds only the five owned files (`src/shared/InputMap.luau`, `tests/inputmap.spec.luau`, `src/client/MatchInput.client.luau`, `src/client/MatchCamera.client.luau`, `src/client/MatchHud.client.luau`).
- `--!strict` at line 1 of all five files.
- Pure Luau in `src/shared/InputMap.luau` (no Roblox globals, no Lune libraries, no `math.random`).
- No deprecated APIs (`task.delay`, `os.clock`, `Enum.CameraType`, `PlayerModule:GetControls()` used cleanly).

Findings:
- None (no HARD or JUDGEMENT standards issues).

## Spec

- **`InputMap.luau` & `tests/inputmap.spec.luau`:** Faithful 1-to-1 port of `/Users/knimf/BADMINTONGAME/src/input/intent.ts` (`MOUSE_SENS = 0.004`, `LMB`/`RMB`, `buildIntent`, `moveRelativeToYaw`, `clear`, hold timers, edge consumption, serve remapping, shot priority `smash > drop/serveShort > clear/serveLong`), with 18 unit tests covering every web case plus touch/gamepad codes and `clear`.
- **`MatchInput.client.luau`:** Feeds keyboard, mouse, gamepad, and touch (left virtual thumbstick + 6 right-side buttons `Smash`/`Drop`/`Clear`/`Net`/`Jump`/`Dive`, all `>= 56 px` with `UIScale` `1..1.6`) into `InputMap.buildIntent` and sends at `Protocol.INPUT_HZ`. Disables `PlayerModule:GetControls()` and hides `HudGui` during the match; restores controls, `HudGui`, `MouseBehavior.Default`, clears held state, and disconnects all connections on `MatchEnded`.
- **`MatchCamera.client.luau`:** Fixed-height (`17` studs) `Scriptable` camera behind and above the player's baseline (`BEHIND = 11`, clamped `18..34`, `LOOK_Z = 9`, `FOV = 62`), smoothing sideways and depth follow on `RenderStepped`; restores `CameraType.Custom`, `FieldOfView`, `CameraSubject`, and disconnects `RenderStepped` on `MatchEnded`.
- **`MatchHud.client.luau`:** Dark theme + accent matching `ShopUI`; displays server-driven score, serving indicator, games, phase/point message, active racket name & string condition (or broken/loaner), intact spares, shuttle condition, `"New shuttle"` button (`44 px`, enabled on `serve`/`point`), 2-tap `"Leave"` button (`44 px`), and `MatchResultGui` card on `MatchEnded` (no alerts).

Findings:
- `src/client/MatchHud.client.luau:91-95` - JUDGEMENT - comment states "the whole HUD scales on small landscape phones", but `root` has no `UIScale` attached - on a 667 px landscape phone the top-left gear card (`12..202`), top-centre score card (`223..443`), and top-right buttons (`505..655`) fit cleanly, but on a narrow 568 px landscape phone the gear and score cards overlap by ~28 px.
- `src/client/MatchHud.client.luau:176-182` - JUDGEMENT - clicking `"New shuttle"` when accepted (`ask("newShuttle") == true`) gives no confirmation toast - minor UX polish, especially if clicked during `"serve"` when it applies to the next rally.

## Integration

Verified against `agent/sonnet-M1` (`d7d7851`) and `src/shared/MatchProtocol.luau`:
- **Remotes & arguments:** `MatchInput` (`FireServer(seq, intent)`), `MatchState`, `MatchEnded`, and `MatchRequest` (`InvokeServer({ kind = ... })`) match M1's remote names, types, and argument order.
- **`MatchView` & `MatchResult`:** Every field read by `MatchHud`, `MatchInput`, and `MatchCamera` is populated by M1; `endedId` guards against late `MatchState` packets restarting a finished match.
- **Camera & CourtView alignment:** `MatchCamera` assumes net at `z = 0`, near half at `+z` (~3 studs/m), and tracks `player.Character.HumanoidRootPart.Position` — matching M1's `CourtView` (`SCALE = 5.2 / 1.75`, baseline at `±19.9` studs) and `MatchSession`'s anchored `HumanoidRootPart`.
- **Movement & serving convention:** Near side (`yaw = 0`) maps W / thumbstick up / gamepad stick up to `move.z = -1` (toward the net) and D / right to `move.x = +1` (right); far side (`yaw = pi`) flips both. `serving = view.phase == "serve" and view.server == view.you.side` matches M1's `currentPhase()`.

## Checks

Run in `/Users/knimf/BADMINTON-ROBLOX-wt/sonnet-M2` with `~/.local/bin` on `PATH`:
- `lune run tests/run`: `Tests: 260 passed, 0 failed`
- `luau-lsp analyze src/shared tests`: 0 errors
- `rojo build -o /tmp/xm2.rbxl` (deleted afterwards): succeeded
- `rojo sourcemap -o sourcemap.json && luau-lsp analyze --platform=roblox --definitions=$HOME/.local/share/luau-lsp/globalTypes.d.luau --sourcemap=sourcemap.json --ignore='**/vendor/**' src/server src/client src/first` (`sourcemap.json` deleted afterwards): 0 errors

APPROVE e327f16
