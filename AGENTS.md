# BADMINTON-ROBLOX — shared rules for every agent and teammate

The Roblox version of the badminton game. The web version stays in `/Users/knimf/BADMINTONGAME`
(github.com/nutfull123/BADMINTONGAME) as the reference: when porting, read its TypeScript and its tests.
Read `.coord/PROGRESS.md` before any task.

## Team

| Who | Role | Where | Branch |
|---|---|---|---|
| owner (human) | design, game feel, final say, play-tests | Roblox Studio + this repo | `main` via pull requests |
| friend (human) | Studio work: court and hall, UI, animations, sound, mobile play-tests | Team Create + this repo | `friend/<topic>` |
| claude | lead: plans, splits, reviews, merges | `/Users/knimf/BADMINTON-ROBLOX` | `main` |
| opencode | worker | `/Users/knimf/BADMINTON-ROBLOX-wt/opencode` | `agent/opencode` |
| agy | worker, research | `/Users/knimf/BADMINTON-ROBLOX-wt/agy` | `agent/agy` |
| Sonnet subagents | workers | isolated worktrees | `agent/sonnet-<task>` |

The workflow is the same as in the web repo (`/Users/knimf/BADMINTONGAME/AGENTS.md`): claim files in
`.coord/PROGRESS.md`, one owner per file, work on your own branch, cross-review into
`.coord/reviews/<branch>.md` ending with `APPROVE <commit>` or `CHANGES`, claude merges. Humans follow it
too: open a pull request, the other human or an agent reviews it.

## Code layout (Rojo, `default.project.json`)

- `src/shared/` → ReplicatedStorage.Shared — **pure Luau**: the game rules, shuttle physics, players,
  bots, rally, career. No Roblox globals (`game`, `workspace`, `Instance`, services), so the same code
  runs in Studio and in Lune tests. Port these from the web repo's `src/rules`, `src/physics`, `src/sim`,
  `src/game/rally.ts`, `src/career`, keeping behaviour and numbers.
- `src/server/` → ServerScriptService.Server — the authoritative match loop, rooms, DataStore saves.
- `src/client/` → StarterPlayerScripts.Client — input (keyboard + mouse AND touch), camera, HUD.
- `tests/*.spec.luau` — Lune tests for `src/shared`, run with `lune run tests/run` (helper: `tests/t.luau`).

Checks for every task (all must pass): `lune run tests/run`, `luau-lsp analyze src/shared tests` (0
errors; run `lune setup` once per machine so the `.luaurc` alias finds Lune's types; annotate loop
variables over Side/ServiceCourt/event arrays explicitly, the analyzer widens them to string) and
`rojo build -o /tmp/check.rbxl`. For src/server, src/client and src/first also run `rojo sourcemap -o sourcemap.json` then
`luau-lsp analyze --platform=roblox --definitions=$HOME/.local/share/luau-lsp/globalTypes.d.luau --sourcemap=sourcemap.json --ignore='**/vendor/**' src/server src/client src/first`
(0 errors; the definitions file comes from github.com/JohnnyMorganz/luau-lsp `scripts/globalTypes.d.luau`, one copy per machine).
src/server/vendor holds third-party code (see licenses/README.md): never edit it.

Rules: `--!strict` at the top of every file; shared modules require each other with relative string
paths (`require("./Rules")`); every ported module brings its ported tests; numbers live in one tuning
module, as in the web version.

## Platform decisions

- Desktop **and mobile**: every control has a touch version; test on a phone before calling a
  feature done.
- Roblox provides accounts, servers, saves (DataStore), private servers and matchmaking: no Supabase,
  Fly.io or Cloudflare here.
- Original game: our own names, art and rules; no copied games, brands or real players.

## Not getting in each other's way

1. Work only in your own worktree and branch; never edit another agent's worktree.
2. Studio work (places, models, UI made in Studio) is the humans' area: agents change only files under
   `src/`, `tests/`, `docs/` and `.coord/` unless a task says otherwise.
3. Commit small and often on your own branch; never push `main` yourself (claude merges).
4. Secrets: none are needed; never put cookies, API keys or passwords in the repo or a prompt.

Every task sent to a worker ends with: "When finished, print exactly `DONE <commit-hash> <one-line
summary>` (or `BLOCKED <reason>`)." When a model runs out of quota, print `BLOCKED quota <model>` and
stop; claude asks the owner before switching models.
