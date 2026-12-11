# Gear, stamina display, academy and outdoor courts (spec)

Owner request 2026-12-03: a bag to keep things in, match kits, shoes and socks, fatigue, items saved in the bag, the
character holding the racket at all times, a cue for when to hit, an academy, and an outdoor court for casual hitting.
"Check first and skip what is done." The owner asked the lead to pick the design ("recommend the best"), so every
choice below is the lead's call; the owner can change any of it. Words: `GLOSSARY.md` (Gear and places).
This builds on the new hitting controls (`docs/controls-redesign.md`); start only after that work is merged.

## 0. Why, and the one balance rule

- Identity: players show who they are (kit, socks, shoe colour, their own racket in hand everywhere).
- Learning: the new controls reward timing; the academy teaches it step by step and pays for it.
- Casual play: walk onto a court and hit with anyone, with no lobby, score or stakes.
- Readable effort: stamina and fatigue already shape every rally; players should see them.
- Balance rule: what you hold and stand on changes play (racket, string, shoes); what you wear only changes looks
  (kit, socks). No energy timers or rest requirements anywhere.

## 1. Already done: do not rebuild

- Racket bag: three match slots (main, spare 1, spare 2) with strings, saved (`Economy`, `Equipment.Bag`).
- Shoes: six models with levels 1-5 and speed, recovery, stamina and grip effects (`EquipmentTuning`, `Economy`).
- Saves: ProfileStore, lenient load, strict `Economy.validSave`.
- Stamina and fatigue inside a match: `Sim` and `Tuning` (charge drain, jump and dive cost, regen, low-stamina speed
  loss, fatigue build and decay, recovery between points, shoe effects); the snapshot carries both per player.
- The hit cue: the shuttle ring, the timing marker with the perfect zone and the grade feedback (controls work).
  Academy and outdoor sessions must show the same cue; nothing new is needed for it.
- Practice with the coach on the court pads (eight drills): stays as it is.

## 2. Bag screen

- One screen with everything the player owns, opened anywhere outside a court session: B on PC, a bag button on the
  town HUD (touch and mouse), a gamepad button that is free in town (for example Y). It never covers the coin card or
  the touch jump button.
- Tabs: Rackets (every owned racket; the three match slots with string and tension; equipping uses `Economy.equip`),
  Shoes (level and effects; `Economy.equipShoe`), Socks, Kits. Equipped items are marked. Only owned items are listed;
  buying stays in the shop.
- Every change applies at once and is saved. During a court session the bag button is hidden: gear is fixed for the
  session (sessions read the profile when they start, as today).
- The shop gets two more tabs, Kits and Socks, each with a simple colour preview (shirt, shorts, socks).

## 3. Kits and socks (looks only)

- Kit: a shirt colour and a shorts colour. Socks: one colour. Each shoe model also gets a display colour.
- Catalogue in a tuning module: 8 kits (150-400 coins), 6 socks (60-150 coins), coins only, fictional names and our
  own colour pairs (no real teams, national kits, brands or colourways). Free and owned from the start: one white kit
  and white socks. Three academy kits (one per academy level) are never sold; they are earned (section 6).
- Worn on court only. When a session takes the avatar (`Avatar.take`) the player's clothing (shirt, pants, t-shirt
  graphic, layered clothing) is hidden and R15 parts are painted: shirt on the upper torso and upper arms, shorts on
  the lower torso and upper legs, socks on the lower legs, shoes on the feet; head, lower arms and hands keep the
  avatar's own colours. Body parts with textures must still show the colours. `Avatar.release` restores the avatar
  exactly (clothing, textures, colours). In town the avatar is the player's own.
- Everyone sees it (server side). Bots, officials and coaches stay as they are.

## 4. Racket in hand everywhere

- The character holds the main racket from the bag at all times: on spawn, after a respawn, and right after the main
  slot changes. Same model and grip as on court (`RacketModel`, the grip in `Avatar.wear`); welded, massless, no
  collisions, no touch or query hits (it must never press a pad), visible to everyone. Empty main slot: empty hand.
- When a court session takes the avatar, the session's racket replaces it (never two rackets); after release the
  held racket comes back.

## 5. Stamina and fatigue on screen (the sim does not change)

- A stamina bar for the local player in every court session (match, practice, academy, outdoor): green, yellow below
  half, red below `Tuning.LOW_STAMINA`, flashing at zero; a thin fatigue line under it labelled "ล้า". Below
  `Tuning.LOW_STAMINA` the bar also says "แรงต่ำ" in its empty part, so low stamina does not rely on colour alone
  (designer, 2026-12-12). It never overlaps the power bar or the timing marker and fits the smallest phone. Recovery
  between points shows as it happens.
- Tired look, seen by everyone: a player below `Tuning.LOW_STAMINA` shows sweat drops (client side, from the
  snapshot, no uploaded textures). The local player hears a short heavy breath when dropping below that line if a
  fitting built-in sound exists; otherwise no sound.
- Non-goals: fatigue never carries over between sessions; no energy, timers or rest outside a match.

## 6. Academy

- A building in town on the grass west of the plaza (x < 0), between the plaza, the dome and ring road 1, clear of
  roads, sidewalks and lamps (remove the trees inside its footprint), entrance facing the plaza, sign
  "ACADEMY / อะคาเดมี". Inside: a reception desk with a head coach (the coach rig) and at least two lesson courts
  (more only if they fit). Lit like the arena. A signpost on the plaza points to it.
- Talking to the head coach (ProximityPrompt, works on touch and gamepad) opens the academy menu: three levels
  (เริ่มต้น Beginner, กลาง Intermediate, สูง Advanced), each with five lessons, the stars earned per lesson (0-3),
  locked lessons greyed with the reason.
- Starting a lesson takes the player to a free lesson court; if none is free, say so ("คอร์ดเต็ม รอสักครู่") and keep
  the menu open with a retry. The lesson runs like practice with the coach (the `PracticeSession` and `Drills`
  machinery): the coach feeds, the HUD shows the instruction, progress and the hit cue. The player can leave any time.
- Lessons (outline; the builder writes the Thai texts, feeds and numbers as data in a pure module, all tested):
  - Beginner: move to the marked spot; Attack a low shuttle (drive); Lift to the back (clear); Soft (drop); serve
    short and long.
  - Intermediate: smash a high shuttle; net shot in the front court; three perfect hits; placement left and right on
    call; dive to a wide shuttle.
  - Advanced: jump smash; five perfect hits in a row; the coach's pattern clear, drop, smash without a mishit; an
    eight-shot rally that ends with stamina still above the low line (not every shot at full charge); final test:
    win 5 rallies before the coach does (the coach plays as a medium bot, using the free-play rally machinery from
    section 7).
- Stars: one for passing; the second and third for the quality goals the lesson defines (perfect share, no mishit,
  time). The end screen shows the stars and what to improve.
- Rewards, first time only: 10 coins per new star. Finishing every lesson of a level with at least one star gives a
  certificate (shown in the academy menu and the bag) and that level's academy kit.
- Unlocks: lessons in order within a level; the next level opens when every lesson of the previous one has a star.
- Progress is saved in the profile (stars per lesson). Academy courts are never used by the lobby, career or ranked.

## 7. Outdoor courts (free play)

- Two courts in a park on the grass east of the plaza (x > 0), placed like the academy (clear of roads, sidewalks and
  lamps, trees removed inside): court surface, white lines, net and posts, low fence, benches, lamps, sign
  "OUTDOOR COURTS / สนามกลางแจ้ง", open air. A signpost on the plaza points to it.
- Walk on: each side of each court has a join pad ("ตีเล่น"); stepping on it puts you on that side, one player per
  side. A side held by another player shows as taken.
- Alone on a court, an easy bot plays the other side. When a second player steps on that side's pad, they take over
  from the bot at the end of the current rally. A player who steps off the pad before then cancels; nothing changes
  for the players on court.
- No score, officials, coins, rating or career effects, and no wear (string and shuttle condition never change).
  A rally counter above the net shows the current rally's hits and the session's best.
- Serving: always from the right service court; the winner of the last rally serves; the first serve is the first
  player's.
- Leave with the HUD leave button (as in practice), or by dying, resetting or leaving the game: the player is put
  beside the court. A player left alone gets the bot back. The session ends when no player is left.
- Same controls, camera, HUD, hit cue and stamina bar as a match.
- Non-goals now: wind, doubles, scoring. (Wind would need the shot prediction to include it.)

## 8. Saves

- New optional profile fields with defaults from `Economy.newProfile`: owned kits, equipped kit, owned socks,
  equipped socks, academy stars per lesson. Certificates come from the stars; earned academy kits go into owned kits.
- Lenient on load: a save with an unknown kit, socks or lesson id still loads (the unknown id is ignored, the
  profile is never reset for it). Strict in `Economy.validSave`: unknown ids and bad shapes are refused, so
  `PlayerData.set` keeps the last good profile. Every profile write keeps every other field (as `RobuxStore.grant`
  does since 2026-12-02).

## 9. Where it lands (expected touch points)

- Shared (pure, Lune-tested): a looks catalogue (kits, socks, shoe colours); `Economy` (fields, buy and equip
  actions, academy rewards, validation); a new academy module (levels, lessons, unlocks, stars, rewards); free-play
  rules (join, bot hand-over at rally end, who serves, rally counter) if they are more than session glue; `Venue`
  (academy and outdoor courts). Invariant: `Venue.court(id)` finds every court (the camera and renderer need it),
  while `Courts.freeCourt` and everything that seats matches only ever return the four dome courts.
- Server: `Shop.server` (new actions), `PlayerData`, `Avatar` (kit paint and restore, held-racket hand-off), the
  held racket, `Town`/`World` (academy building, park, signposts), `Courts`/`CourtView` (extra courts),
  `PracticeSession` (lesson mode), a free-play session, `SnapshotSender` if needed.
- Client: the bag screen, `ShopUI` (kits, socks), the academy menu, `MatchHud` (stamina bar, rally counter),
  `CourtRender` (sweat drops), `MatchAudio` (breath).
- `GLOSSARY.md` stays in step.

## 10. Acceptance

- Lune tests cover: buying, equipping and refusing kits and socks; lesson unlock order, stars, first-time rewards,
  level completion with certificate and kit; lenient load with unknown ids and strict save refusing bad shapes;
  free-play rules (bot replaced at rally end, winner serves, no score, counter); `Courts.freeCourt` never returning an
  academy or outdoor court (or the pure helper behind it).
- All AGENTS.md checks pass (Lune, both luau-lsp runs, rojo build).
- Studio play-test (MCP) on desktop and on the smallest phone in the Device Simulator: the racket in hand in town,
  swapped on court and back; the bag screen equips and the choice survives a rejoin; kit, socks and shoe colour on
  court and the own look restored afterwards; stamina bar and fatigue line in a match, sweat below the low line; one
  academy lesson from the menu to stars and coins; an outdoor rally against the bot with no coins and no wear; no
  script errors.
