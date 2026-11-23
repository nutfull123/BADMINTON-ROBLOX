# Badminton on Roblox — design

Decided 2026-11-23 by the owner: rebuild the game on Roblox in this new repo, keep the web version as the
reference, support desktop and mobile, and develop together with a friend.

## What carries over from the web version

The web design (`/Users/knimf/BADMINTONGAME/docs/superpowers/specs/2026-11-20-badminton-full-game-design.md`)
still holds for the game itself:
- BWF rules: 3x15 (default) and 3x21 scoring, deuce and caps, intervals, change of ends, singles and
  doubles service rules (Law 9-11), the five events MS, WS, MD, WD, XD.
- Shuttle flight with drag (terminal speed 6.8 m/s), landing prediction, net and line calls.
- Characters with gender, body type and height, 20 stat points (speed, power, recovery, stamina), up to
  40 with points earned offline; footwork (split step, chasse, crossover, lunge); shot types and
  charging; assist modes; bots by level; doubles partner bot.
- Career: four tiers (Club Open 8, Regional Cup 16, National Championship 16, Grand Masters 32),
  unlocked by reaching the semi-finals; one-game early rounds, full matches from the semi-finals;
  points 0.25/0.5/0.75 per win by bot level, a quarter for a loss, placement bonuses, cap 20.
- Online ideas: the server decides, the client predicts its own movement, hits are judged against what
  the player saw.

## What Roblox replaces

Accounts and cloud saves (Supabase) → Roblox accounts and DataStore; the game server, rooms and room codes
(Fly.io) → Roblox servers, private/reserved servers and teleports; hosting (Cloudflare) → the Roblox
platform; Three.js rendering and CC0 models → Roblox Studio, R15 avatars and animations.

## New for Roblox

- Mobile controls: movement thumbstick, shot buttons, and a touch way to place the racket (to design and
  play-test with the friend).
- Publishing: start as 16+ (free); opening to all ages later needs the refundable 1,000 Robux fee or two
  months of Roblox Plus/Premium (see `.coord/research/roblox-costs.md` in the web repo).

## Build order

- R1 Port the pure modules to `src/shared` with their tests: Rules, Physics, Sim (tuning, players,
  shots, assist, bots, footwork), Rally, Career.
- R2 Studio: court and hall (friend), a single-player match against a bot on desktop.
- R3 Mobile controls and play-tests on phones.
- R4 Server-authoritative online matches with friends (private servers), then career saves in DataStore.
- R5 Matchmaking and ranking; R6 tournaments with friends.

## Owner decisions (2026-11-23)

- Characters: the player's own R15 avatar, scaled to the character's height (body type and gender as
  in the web version), oversized accessories hidden in matches; stats and career stay as designed.
- Mobile default: left virtual thumbstick + right-side shot buttons (smash, drop, clear, net, jump,
  dive) with the racket placed automatically; an optional drag pad for manual aiming.
- Saves: ProfileStore (Apache-2.0) on DataStoreService, downloaded only with the owner's approval when
  R4 starts.
- Rackets: seven fictional archetypes from `.coord/research/rackets.md` (starter Courtline Standard plus
  six trade-off rackets, effects about ±4-8%), all unlocked by playing or the career, never sold for
  real money; what is sold is cosmetic only (frame finish, grip and string colours, swing trails), usable
  on any archetype. Ranked play stays fair. No real brand, series name, logo or product image anywhere.
- Strings: they can break during play; players restring with in-game coins earned by playing (never real
  money). String types and the breakage/economy model come from `.coord/research/strings.md`.
- Equipment (2026-11-23, second round): rackets unlock through the career and can be bought with coins. Strings wear
  and can break in every mode, ranked included. A player brings a bag of three rackets (main + two spares). A string
  that breaks mid-rally keeps playing at reduced repulsion until the rally ends (BWF Law 16 style), then the next intact
  racket comes in; when all three are broken a free loaner (Courtline Standard + Ironweave 70) is used. Mishits damage
  the shuttle, which flies a little slower and less steady as it wears; anyone (bots too) can ask for a new shuttle
  between points.
- Robux (owner's call, against the lead's advice on fairness): stronger "premium" rackets and random racket boxes sold
  for Robux, usable in every mode. Built server-side in R4; before that, check Roblox's paid random items rules (odds
  shown before purchase, regional limits).
- Rackets (2026-11-24): twelve rackets with stats computed from real spec sheets (weight class, balance, flex,
  shaft, frame profile; `.coord/research/racket-specs.md`), fictional names and our own colours. New players get three
  free starters (attack, control, speed) with only mild leans. Club and regional rackets cost coins or are won in
  the career; national and masters rackets are won in the career or bought with Robux (R4), never with coins.
  Courtline Standard is only the free loaner.
- Type checking: `luau-lsp analyze` (luau-lsp 1.70.1) joins `lune run tests/run` as a check for every task.
- Research behind these: `.coord/research/roblox-play.md`. Still open: monetization (later, if ever).
