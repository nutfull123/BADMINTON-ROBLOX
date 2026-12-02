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

## Check the knowledge graph first (save tokens)

Before starting any task, look the subject up in the graphify knowledge graph instead of opening files one by one:
`graphify query "<question about the code>"` (or `graphify path "A" "B"`, `graphify explain "Node"`), run from
`/Users/knimf/BADMINTON-ROBLOX` (the graph lives in its git-ignored `graphify-out/`; worktrees use that same path).
Read only the files and line ranges the graph points to. If the graph has no answer or looks stale, say so and fall
back to targeted `grep`/reads. After merges into `main`, claude refreshes it with `graphify update .` (code-only
changes need no model tokens). Every task sent to a worker starts with this step.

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
5. Closing a place file built by rojo (`build/*.rbxl`, `local-test.rbxl`): choose **Don't Save**. The code lives in git;
   saving writes the old session over the fresh build. Something made in Studio that must be kept (court, model, UI):
   right-click it → Save to File (`.rbxm`) into the repo, or build it in Team Create, before closing. Anyone (agent or
   human) who asks a teammate to close or reopen a place says this every time.

## Human AI sessions (owner & friend in VS Code)

When a human prompts an AI directly in VS Code to change code (`src/`, `tests/`, `default.project.json`):

1. **Check first & confirm every time before editing (never guess)**: On EVERY prompt to change code (`src/`, `tests/`, `default.project.json`), do NOT edit yet:
   - First check: run `git fetch origin`, check whether `origin/main` has newer commits, check `.coord/PROGRESS.md` and open PRs (`gh pr list --state open --json number,title,headRefName,files` if `gh` is installed) for overlap, and inspect the target files.
   - Then present a short confirmation summary and **always ask the user to confirm before branching or editing**:
     - **Exact target / keywords**: which subsystem/files you found (refer to the Scope Map in `docs/friend-setup.md`).
     - **Exact behavior & out-of-scope**: what specifically will change and what must stay untouched.
     - **Sync & overlap check**: whether `origin/main` needs pulling/merging and whether any file overlaps an open PR or active claim.
     - **Confirmed file list**: the exact files you plan to touch.
   Wait for explicit confirmation from the user every time before making any edit (never guess or skip asking).
2. **Always keep code synced (pull latest before work, push often)**:
   - **Before every task or resume**: always run `git fetch origin` first. On `main`, run `git pull --ff-only origin main` (when working tree is clean) before branching; on an existing `friend/...` or `owner/...` branch, if `origin/main` is ahead, merge `origin/main` into the branch (stop and inform the user if any conflict occurs) so you always work on everyone's latest code.
   - **Push often (never leave work local-only)**: commit small after each working step and `git push` to your branch (updating the Draft PR) so teammates and the live task board always see the latest code, especially before stopping or closing VS Code.
3. **Auto-branch before editing**: If currently on `main`, NEVER edit code on `main` (blocked by `.claude/hooks/guard-main.sh`). After pulling latest `main`, create a new branch `friend/<short-topic>` (for friend) or `owner/<short-topic>` (for owner). If unsure which prefix to use on a new machine, check `git config user.name` or ask once.
4. **Check overlap & obey declared scope**: Before editing, check `.coord/PROGRESS.md` and open PRs (`gh pr list --state open --json number,title,headRefName,files` if `gh` is installed). Warn immediately if any file in the confirmed scope overlaps an open PR or active claim. Never edit files outside the confirmed scope without asking first.
5. **Auto-open PR for live board tracking**: After the first commit (or once ready), push (`git push -u origin HEAD`) and open a Draft PR (`gh pr create --draft`) using `.github/PULL_REQUEST_TEMPLATE.md` with the exact `<!-- scope-files:start -->` ... `<!-- scope-files:end -->` file list filled in so `.github/workflows/pr-board-and-scope.yml` automatically updates the live task board and checks scope/overlap. When the user says they are done, run all checks, push, and mark the PR ready (`gh pr ready`).
6. **Claude multi-model orchestration (for machines without `opencode`/`agy`)**: On the friend's machine (or any machine running Claude Code alone), split multi-part work using the bundled `/orchestrate` skill (`.claude/skills/orchestrate`) with the project's `.claude/agents/` (`researcher` Haiku · xhigh, `builder` Sonnet · high, `reviewer` Opus · medium) rather than `opencode` or `agy`.
7. **Mandatory project skills (bundled in `.claude/skills/`)**: Always use these project skills when they apply:
   - `orchestrate` + `prompt-master`: break multi-step work into a model-tiered task graph, write briefs + plain-Thai summaries, get user approval before dispatching workers.
   - `ponytail`: keep every change minimal, direct, and strictly inside the confirmed scope (no unrequested refactors or bloat).
   - `systematic-debugging`: diagnose root causes with evidence before editing code when fixing bugs or errors.
   - `test-driven-development`: write/update Lune tests alongside `src/shared/` changes.
   - `verification-before-completion`: never claim work is done or passing until running the required checks (`lune run tests/run`, `luau-lsp analyze`, `rojo build`) and verifying 0 errors.

Every task sent to a worker ends with: "When finished, print exactly `DONE <commit-hash> <one-line
summary>` (or `BLOCKED <reason>`)." When a model runs out of quota, print `BLOCKED quota <model>` and
stop; claude asks the owner before switching models.
