# Review: `agent/sonnet-L2` (`94a2942`)

## Standards

- Owned files only: `git diff main...agent/sonnet-L2 --name-only` is exactly `src/client/LobbyUI.client.luau` (+381), `src/server/CourtLobby.server.luau` (+338), `src/server/Match.server.luau` (27 lines, the Play pad only), `src/shared/Lobby.luau` (+21) and `tests/lobby.spec.luau` (+28). Nothing else is touched.
- `--!strict` on line 1 of all five files. `src/shared/Lobby.luau` stays pure Luau (only `./Rules`/`./Types`, no Roblox globals, every action returns a fresh state) so the Lune tests run it unchanged; the new `soloOpts`/`buildOpts` refactor keeps `matchOpts` behaviour.
- No deprecated APIs (`Heartbeat`, `BindActionAtPriority`, `TextButton.Activated`, `task.*`, `os.clock`, `table.clone`). No debug leftovers; `warn` is used only on a failed launch.

Findings:

- `src/server/Match.server.luau:111-117` - JUDGEMENT - The Play pad's `start` returns nil both when it "handled the trigger itself" and when it had "nothing to start", so `makePad`'s nil branch can no longer tell a successful lobby hand-off from a no-op; today the comment documents it, but a `false`/sentinel would keep the pad contract explicit if more systems use the pad later.
- `src/server/CourtLobby.server.luau:22-33` - JUDGEMENT - A fourth copy of the "wait for `ReplicatedStorage.Remotes`, else create it" bootstrap (Match.server:17-35, Shop.server, Career.server); the new remotes could come from one small shared helper so a future remotes change is one edit.
- `src/shared/Lobby.luau:149-177` - JUDGEMENT - `matchOpts` now returns `buildOpts` for *any* `started` state without the `canStart` check (the old early return applied only when not started). Safe today because `Lobby.tick` is the only producer of `started` and it only arms from a `canStart` state, but a `started and #humans == 0` guard in `buildOpts`/`matchOpts` would keep the invariant local.
- `src/client/LobbyUI.client.luau:331` - JUDGEMENT - `BindActionAtPriority(..., Enum.KeyCode.Escape, Enum.KeyCode.ButtonB)` at High priority while the panel is open also captures the Roblox menu key on desktop; the brief asked for Escape, so this is only worth revisiting if the menu stops opening for players.

## Spec

- **Every argument validated and rate-limited (`CourtLobby.server.luau:228-302`):** `kind` must be a string and `args` a table or nil; `seat` checks `side`/`slot`, `ready` requires a boolean, `settings` only accepts `mode`/`format`/`botLevel` as strings (values then validated by `Lobby.setSettings:319-321`), `solo` takes no input. Per-player sliding window `MAX_CALLS = 8 / 1 s` (`228-240`), cleaned on `PlayerRemoving` (`335-338`).
- **No impersonation (`251-302`):** every action uses `player.UserId`; there is no seat/ready/settings argument for another player. `Lobby.setSettings` refuses a non-host (`Lobby.luau:306-308`). The host's settings change resets everyone's Ready server-side (`CourtLobby.server.luau:288-291`, and `Lobby.setSettings` rebuilds seats unready).
- **Start rules / one match at a time:** a lobby launch needs the server-side countdown from `Lobby.canStart`+`tick` (all seated Ready and the mode's seat condition), or `Lobby.soloOpts` for a player alone (`Lobby.luau:173-177`: `#order == 1`, caller seated, not started). The match is claimed through `Courts.claim(id, session, who)` exactly once (`CourtLobby.server.luau:181-184`), so a busy court (`open` refuses at `143`) or a player already in a session fails the claim and stops the session; a court that becomes busy closes its lobby (`202-218`).
- **Results are not client-controlled:** there is no result/score action at all; the lobby only passes seats/settings to `MatchSession.start` (`170-177`), whose own `onEnd`/coins logic stays server-side.
- **Players removed on leave, death and distance (`306-338`):** `PlayerRemoving` → `leaveSeat`; the 0.5 s sweep drops any seated player whose character is gone/dead or whose root is more than 40 studs from the pad.
- **Panel closes on match start:** `Courts.claim` notifies synchronously, `dissolve` empties the lobby and fires `{ closed = true }` to every seated player (`96-103`, `578`/`onChanged`); the client closes but does not send a redundant `leave` for a server close (`LobbyUI.client.luau:369-372`).
- **Practice pad untouched:** only the Play pad closure changed in `Match.server`; the Practice pad, match remotes and routing are byte-identical, so Play vs Bot's replacement and Practice keep working (both still claim through Courts).
- **Old behaviour / smoke:** `open` also refuses a player already in a session or standing nowhere, and `push` is only ever sent to seated players.
- **Tests:** `tests/lobby.spec.luau:269-295` prove `soloOpts` starts only for a lone, seated, non-started player without Ready, and that doubles/bot level follow the settings; each assertion would fail if that part of the rule broke.

Findings:

- `src/server/CourtLobby.server.luau:159-184` - JUDGEMENT - `MatchSession.start` (which takes/teleports avatars and builds actors) runs before `Courts.claim`; if the court was claimed in between, the players are moved and then `session.stop` puts them back. It is the same order as the old `Match.server` pad and the claim still succeeds at most once, but claim-then-start (or a `Courts.reserve`) would avoid the visible round trip. `tryLaunch`'s `pcall` also cannot release avatars if `MatchSession.start` throws after `Avatar.take` (no session handle is returned).
- `src/server/CourtLobby.server.luau:106-113` - JUDGEMENT - Any nearby player can re-trigger the pad (auto-seat cancels the countdown, `Lobby.join:207`) and then close the panel (leave, then `resumeCountdown` restarts the full 5 s), so a griefer can keep a ready lobby from ever starting. Restarting at the remaining time, or rate-limiting pad joins per player, would close that.
- `src/server/CourtLobby.server.luau:159-166` - JUDGEMENT - A seated player whose `PlayerData` profile has not finished loading makes the *whole* lobby fail ("The match could not start. Check that everyone is loaded..."), because seating does not wait for the profile; refusing the seat (or showing "loading") at `open`/join time gives a better result than a failed launch.
- `src/shared/Lobby.luau:173-177` - JUDGEMENT - A lone host in the humans-only `2v2` mode also gets "Play vs Bot now" and it starts a doubles match against three bots, which contradicts the mode label ("2v2" implies four humans). Restricting solo to `1v1`/`2v2_bots` (or relabeling the button) would keep the mode honest.
- `src/client/LobbyUI.client.luau:294-307` - JUDGEMENT - When alone, the panel shows "Play vs Bot now" *and* a still-enabled Ready button whose toggle can never satisfy `canStart` (`2v2_bots` alone has no far-side human); pressing it looks broken. Disabling Ready while `canSolo` (or hinting "waiting for a second player") would be clearer.
- `tests/lobby.spec.luau:269-295` - JUDGEMENT - Tests cover the new pure `soloOpts` only; the 338-line trust boundary (per-argument checks, rate limit, 40-stud removal, busy-court dissolve, single claim) has no automated test, so a regression there would pass the suite. The pure rules it delegates to are already tested by L1.

## Checks

All run in `/Users/knimf/BADMINTON-ROBLOX-wt/sonnet-L2` at `94a2942`:

- `lune run tests/run`: 371 passed, 0 failed
- `luau-lsp analyze src/shared tests`: 0 errors
- `rojo sourcemap -o sourcemap.json` + `luau-lsp analyze --platform=roblox --definitions=$HOME/.local/share/luau-lsp/globalTypes.d.luau --sourcemap=sourcemap.json --ignore='**/vendor/**' src/server src/client src/first`: 0 errors (sourcemap deleted)
- `rojo build -o /tmp/xl2.rbxl`: OK (output deleted)

APPROVE 94a2942
