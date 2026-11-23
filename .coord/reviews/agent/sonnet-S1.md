# Review: `agent/sonnet-S1` (commit `c51ea84`)

Racket shop system (`Economy` profile actions, `PlayerData`, `Shop.server`, `ShopUI.client`, `Hud.client`, and `tests/economy.spec.luau`), reviewed against `.orchestra/briefs/S1.md` and the S2 `workspace.RacketShop` / `OpenShop` contract.

## Standards

- Scope: `git diff --stat main...agent/sonnet-S1` touches only the seven owned files (`src/shared/Economy.luau`, `src/shared/EquipmentTuning.luau`, `tests/economy.spec.luau`, `src/server/PlayerData.luau`, `src/server/Shop.server.luau`, `src/client/ShopUI.client.luau`, `src/client/Hud.client.luau`).
- `--!strict` at line 1 of all seven files.
- Pure Luau in `src/shared/` (no Roblox globals, no Lune libraries, no `math.random`).
- No deprecated APIs (`task.spawn`, `task.delay`, `os.clock` used throughout; no `wait`/`spawn`/`delay`).
- No alerts or blocking dialogs (`ShopUI` uses a `CanvasGroup` toast).

Findings:
- None (no HARD or JUDGEMENT standards issues).

## Spec

### 1. Trust boundary (`Shop.server.luau`, `PlayerData.luau`)
- Every client argument is type-checked (`action` string, `args` table or nil) and ID-checked against `EquipmentTuning.RACKETS`, `STRINGS`, `TENSIONS`, and the three valid slot names (`main`, `spare1`, `spare2`).
- Coins and prices are read strictly from server `PlayerData` and `EquipmentTuning`, never from client args.
- Per-player rate limit (`5` calls per `1` s window via `os.clock()`) runs before action dispatch (so invalid requests cannot bypass it) and cleans up on `Players.PlayerRemoving` (`calls[player] = nil`). `PlayerData` likewise drops profiles on `PlayerRemoving` and refuses to resurrect left players in `PlayerData.set`.
- `ShopAction.OnServerInvoke` guards every path and never throws back to the client.

### 2. Pure profile actions (`Economy.luau`, `EquipmentTuning.luau`, `tests/economy.spec.luau`)
- `Economy.newProfile()` starts with `STARTING_COINS = 500`, starter owned (`courtline`), and `courtline` + `allcourt68` at `medium` in `main` (spares `nil`).
- `buy`, `equip` (owned check, swap preserving strings when already in bag, fresh `allcourt68`/`medium` otherwise), `restring`, and `validProfile` follow the brief and R1e rules, never produce negative coins, and never mutate their inputs.
- Renaming the low-level helper from `Economy.restring` to `Economy.restringStrung` breaks nothing on `main` (grep confirmed no other callers exist outside `Economy.luau` and `tests/economy.spec.luau`).
- All 6 new profile test blocks genuinely prove their rules (including 16 negative cases for `validProfile`).

### 3. UI, HUD, and S2 contract (`ShopUI.client.luau`, `Hud.client.luau`)
- **S2 contract match:** `ShopUI` listens on `ProximityPromptService.PromptTriggered`, filters `who == player` and `prompt.Name == "OpenShop"`, looks up `workspace:FindFirstChild("RacketShop")` lazily at trigger time (`prompt:IsDescendantOf(shop)`), and reads the `RacketId` string attribute against `Tuning.RACKETS` — matching S2's `World.server.luau` exactly.
- Closes via close button, clicking the dim backdrop, `Enum.KeyCode.Escape`, and `Enum.KeyCode.ButtonB` (via `ContextActionService:BindActionAtPriority`, unbound on close).
- Server refusals and invoke failures display in a `CanvasGroup` toast.
- All buttons are `>= 44 px` tall (`BUTTON_H = 44`; tabs 44, close 44, buy/equip 44, slot buttons 52, tension/restring buttons 44, cards 78–104); `panel` scales at `0.94 × 0.9` with `UISizeConstraint` (`320×240` to `900×580`), fitting landscape phones cleanly.
- `Hud.client.luau` shows coins, equipped racket name, and string/tension/condition (or broken/loaner fallback) at top-right and updates on `ProfileChanged` (plus initial `ShopAction("get")`).

### 4. Runtime safety
- All Roblox service, property, and `Enum` names verified against current Roblox APIs (`CanvasGroup.GroupTransparency`, `Enum.ApplyStrokeMode.Border`, `Enum.ContextActionPriority.High.Value`, `Enum.TextTruncate.AtEnd`, etc.).
- Nil-safe before `profile` arrives (`refresh()` returns early if `profile == nil`; `Hud` only calls `show` with non-nil profiles).
- No piling connections: UI controls and button listeners are created once; `ContextActionService` binds/unbinds symmetrically; `openToken`/`toastToken` guard delayed hides.

Findings:
- `src/server/Shop.server.luau:94-100` - JUDGEMENT - `Shop.server` connects `Players.PlayerAdded:Connect(onJoin)` after `PlayerData` connects `add` - under Deferred signal behavior (LIFO) `onJoin` can run before `add`, finding `PlayerData.get(player) == nil` and skipping the initial `ProfileChanged` fire (mitigated because both `Hud` and `ShopUI` also call `ShopAction("get")` on startup, so not a runtime break).
- `src/shared/Economy.luau:176-206` - JUDGEMENT - `validProfile` comment states "no unknown keys", and it checks `owned` and `bag` keys, but does not reject unexpected extra top-level keys on `x` or inside a `Strung` table - worth tightening when DataStore saves land in R4.
- `src/client/ShopUI.client.luau:405-407` - JUDGEMENT - the rackets footer reserves a fixed `408 px` width for the four Buy/Equip buttons (`footName` width `1, -420`) - fits landscape phones cleanly as required, but would overflow on narrow portrait screens (`< 440 px`).

## Checks

Run in `/Users/knimf/BADMINTON-ROBLOX-wt/sonnet-S1` with `~/.local/bin` on `PATH`:
- `lune run tests/run`: `Tests: 234 passed, 0 failed`
- `luau-lsp analyze src/shared tests`: 0 errors
- `rojo build -o /tmp/xs1.rbxl` (deleted afterwards): succeeded

APPROVE c51ea84
