# Review: `agent/sonnet-R4a` (`0720a79`)

## Standards

- Owned files only: `src/shared/{RobuxStore,Economy}.luau`, `tests/{robuxstore,economy}.spec.luau`, `src/server/{RobuxProducts,RobuxStore.server}.luau`, `src/client/ShopUI.client.luau`.
- `--!strict` at the top of every changed file; `src/shared/{RobuxStore,Economy}.luau` remain pure Luau with no Roblox globals.
- No deprecated Roblox APIs (`GetProductInfoAsync`, `PromptProductPurchase`, `GetPolicyInfoForPlayerAsync`, `Random.new()`, `task.spawn`, `task.delay`, `os.clock`, `TextButton.Activated`).

Findings:

- `src/server/RobuxStore.server.luau:40-64` - HARD - `MarketplaceService.ProcessReceipt` has no `pcall` around its body - Payments code must never throw an uncaught error from `ProcessReceipt`; any unexpected error (e.g., malformed receipt table, `PlayerData` or `FireClient` error) will abort the callback instead of logging and returning `Enum.ProductPurchaseDecision.NotProcessedYet`. Wrap the handler body in `pcall` (and guard `info` fields) so any error logs a warning and returns `NotProcessedYet`.
- `src/server/RobuxStore.server.luau:122, 138-143` - JUDGEMENT - In `storeInfo.OnServerInvoke`, `profile` is read via `PlayerData.get(player)` before `restricted(player)` may yield on `PolicyService:GetPolicyInfoForPlayerAsync` - If the player's profile changes or they leave during that yield, `profile.owned` is stale; re-read `PlayerData.get(player)` after `restricted(player)` (or check `restricted` first).
- `src/server/RobuxStore.server.luau:60-63` - JUDGEMENT - `ProcessReceipt` returns `PurchaseGranted` right after `PlayerData.set` (in-memory `session.Data`), relying on ProfileStore's background/leave save - Matches the current `PlayerData` API and spec, but if the server crashes before ProfileStore flushes, a granted receipt could be lost from DataStore; consider exposing a `PlayerData.save(player)` hook later if ProfileStore immediate-flush is needed.
- `src/client/ShopUI.client.luau:779-808` - JUDGEMENT - `profileChanged` calls `fetchStore()`, which returns early if `fetching == true` - If a purchase arrives while an earlier `StoreInfo` `"get"` call is still in flight, the UI could keep the pre-purchase box odds until the shop is reopened; a `needsRefetch` flag would prevent stale odds.

## Spec

- **Server-side purchase prompting (builder choice)**: Having the client invoke `StoreInfo("buy", key)` and letting the server call `MarketplaceService:PromptProductPurchase` is a strong design choice — product IDs stay server-side, and restricted players, already-owned rackets, all-owned boxes, and unset (`0`) IDs are refused before a payment prompt ever opens, with a 1 s per-player cooldown.
- **ProcessReceipt & idempotency**: Handles every product ID from `RobuxProducts` via `RobuxStore.catalog()`; returns `NotProcessedYet` for unknown IDs or unloaded player/profile; de-duplicates by `PurchaseId` via `p.purchases` (bounded to `Economy.MAX_PURCHASES = 100`, oldest dropped); returns `PurchaseGranted` only after `PlayerData.set` (and on duplicates without re-granting). Needs the `pcall` wrapper noted above so it never errors.
- **Trust boundaries**: Neither `StoreInfo` nor `ShopAction` can grant a free item (`StoreInfo` only reads info or opens Roblox's payment prompt; `Economy.buyRacket` refuses `r.robux` rackets). `RobuxStore.grant` never modifies `coins` — Robux never buys coins.
- **Profile compatibility & persistence**: `Economy.buy`, `Economy.equip`, and `Economy.restring` (via `withBag`) all preserve `p.purchases` (no wipe that could re-enable double grants). `Economy.validProfile` accepts older saves without `purchases` (`nil`) and validates/bounds present lists (dense string array, length ≤ 100, each entry ≤ 64 chars).
- **Paid random item compliance**: `PolicyService:GetPolicyInfoForPlayerAsync` is `pcall`-wrapped, treats errors and missing `ArePaidRandomItemsRestricted` as restricted (`~= false`), and does not cache errors. When restricted, `StoreInfo` omits `box` and `ShopUI` hides the Pro Racket Box completely while keeping direct racket purchases available. For unrestricted players, the `"Details"` button sits before `"Buy"` and opens an odds modal listing every unowned Robux racket with largest-remainder `0.1%` percentages summing to exactly `100.0%` (verified across all 64 owned subsets), with a rounding note; `RobuxStore.roll` uses the exact same weights (`national = 3`, `masters = 1`) over unowned rackets; odds refresh via `fetchStore()` when `ProfileChanged` arrives; owning all Robux rackets disables the box with `"You own them all"`; unset (`0`) IDs show `"Coming soon"`.

## Checks

All run in `/Users/knimf/BADMINTON-ROBLOX-wt/sonnet-R4a` at `0720a79`:

- `lune run tests/run`: 310 passed, 0 failed
- `luau-lsp analyze src/shared tests`: 0 errors
- `rojo sourcemap -o sourcemap.json` + `luau-lsp analyze --platform=roblox --definitions=$HOME/.local/share/luau-lsp/globalTypes.d.luau --sourcemap=sourcemap.json --ignore='**/vendor/**' src/server src/client src/first`: 0 errors (sourcemap deleted)
- `rojo build -o /tmp/xr4a.rbxl`: OK (output deleted)

CHANGES

## Round 2 (bf74609)

- `ProcessReceipt` (`src/server/RobuxStore.server.luau:40-79`): wrapped in `pcall(process, info)`, validates `info` table and `ProductId`/`PlayerId`/`PurchaseId` fields, logs and returns `Enum.ProductPurchaseDecision.NotProcessedYet` on any error or malformed receipt. A retry after a partial failure past `PlayerData.set` hits `g.duplicate == true` and returns `PurchaseGranted` without double-granting.
- `StoreInfo` (`src/server/RobuxStore.server.luau:119-165`): all yielding calls (`restricted(player)`, `priceOf(...)`) run before `PlayerData.get(player)` in both `"get"` and `"buy"`, replying `{ ok = false, reason = "loading" }` if the profile is absent after yielding.
- `ShopUI.client.luau:232, 780-802`: `needsRefetch` re-runs `fetchStore()` when a second request arrives during an in-flight fetch (cleared before `InvokeServer`, so no loop).
- No new issues found.
- Checks in `/Users/knimf/BADMINTON-ROBLOX-wt/sonnet-R4a` at `bf74609`: `lune run tests/run` 310 passed / 0 failed, Roblox `luau-lsp analyze` 0 errors, `rojo build` OK (outputs and `sourcemap.json` deleted).

APPROVE bf74609
