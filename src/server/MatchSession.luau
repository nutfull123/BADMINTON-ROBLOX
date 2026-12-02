--!strict
-- One match on one court, run by the server with the shared Rally code: singles or doubles, 1 to 4 humans (near and
-- far, any slot), every empty seat a bot. Each human plays their own avatar (Avatar), gets their own MatchView and
-- MatchEnded, and may challenge a call that went against their side. A human who leaves mid-match (leave, death,
-- reset, quit) is replaced by a bot for the rest of the match, with no reward; the session ends when none is left.
-- MatchSession.start(opts) returns a session; opts.court is a CourtView handle, everything drawn or teleported is
-- offset to it. The caller calls session.step(dt) every Heartbeat until session.finished, and session.stop() to end it
-- early (no coins). Every frame also feeds SnapshotSender, so clients can draw the court smoothly.
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Bot = require(Shared:WaitForChild("Bot")) :: any
local Economy = require(Shared:WaitForChild("Economy")) :: any
local Equipment = require(Shared:WaitForChild("Equipment")) :: any
local Officials = require(Shared:WaitForChild("Officials")) :: any
local EquipmentTuning = require(Shared:WaitForChild("EquipmentTuning")) :: any
local MatchProtocol = require(Shared:WaitForChild("MatchProtocol")) :: any
local Rally = require(Shared:WaitForChild("Rally")) :: any
local Rules = require(Shared:WaitForChild("Rules")) :: any
local ShotControl = require(Shared:WaitForChild("ShotControl")) :: any
local Sim = require(Shared:WaitForChild("Sim")) :: any
local Snapshot = require(Shared:WaitForChild("Snapshot")) :: any
local SoundAssets = require(Shared:WaitForChild("SoundAssets")) :: any
local Teams = require(Shared:WaitForChild("Teams")) :: any
local Avatar = require(script.Parent:WaitForChild("Avatar")) :: any
local CourtView = require(script.Parent:WaitForChild("CourtView")) :: any
local OfficialsView = require(script.Parent:WaitForChild("OfficialsView")) :: any
local PlayerData = require(script.Parent:WaitForChild("PlayerData")) :: any
local SnapshotSender = require(script.Parent:WaitForChild("SnapshotSender")) :: any

local ASSIST = 0.7 -- hit radius assist, as in the demo and the web game
local POINT_DELAY = 1.2 -- s between a point and the next serve
local END_DELAY = 3.5 -- s the result stays before the players are moved off the court
local MAX_CATCHUP = 0.1 -- s of simulation per frame at most, so a lag spike cannot freeze the server
local SERVE_TIMEOUT, RALLY_TIMEOUT = 30, 60 -- s; a serve that never comes loses the point for the server
local CHALLENGE_WINDOW = 5 -- s after a challengeable line call in which the losing side's humans may challenge it
local REVIEW_SECONDS = 3 -- s the server waits while the players watch the review
local CHALLENGE_RANGE_M = 0.5 -- only a landing this close to a line can be challenged (else every out ball costs a 5 s pause)
local SIGNAL_IN_RANGE_M = 1.5 -- a line judge signals IN only for a close ball; OUT is always signalled
local BOT_CHALLENGE_CHANCE = 0.5 -- a bot side challenges a wrong call against it this often
local SIDES: { string } = { "near", "far" }

export type Spec = { player: Player, side: string, slot: number } -- a human's seat: side "near" | "far", slot 1 (or 2 in doubles)

export type Options = {
	court: any, -- CourtView handle
	format: any?, -- a Rules format, default Rules.FORMAT_1X15
	doubles: boolean?,
	botLevel: string?, -- "easy" | "medium" | "hard", default "medium"
	humans: { Spec }, -- 1 to 4; every other seat is a bot
	botNames: { near: { string }?, far: { string }? }?, -- by slot, default "Bot"
	stats: { near: { any }?, far: { any }? }?, -- Stats by slot for humans and bots, default the balanced preset (CareerTuning-style stats go here)
	rewards: boolean?, -- coins for a finished match, default false
	ranked: boolean?, -- true in ranked matches: disables auto-return
	resultCard: boolean?, -- false when the caller shows its own result screen (career); default true
	onEnd: ((result: Result) -> ())?,
}

export type PlayerResult = { player: Player, side: string, slot: number, won: boolean, coins: number, left: boolean }
-- Reported once: when the match is decided (finished = true, winner set) or when the session ends early
-- (finished = false, winner nil: stopped, or the last human left).
export type Result = {
	matchId: string,
	finished: boolean,
	winner: string?,
	reason: string?, -- why an unfinished session ended: "leave", "gone", "playerLeft", "error", ...
	score: { near: number, far: number }, -- final game score
	gameScores: { { near: number, far: number } }, -- every completed game in order (the last one is `score`)
	games: { near: number, far: number },
	players: { PlayerResult },
}

export type Session = {
	player: Player, -- the first human
	matchId: string,
	finished: boolean,
	step: (dt: number) -> (),
	stop: (reason: string?) -> (),
	has: (player: Player) -> boolean, -- still playing in this session
	input: (player: Player, seq: any, raw: any) -> (),
	leave: (player: Player) -> (),
	newShuttle: (player: Player) -> (),
	challenge: (player: Player) -> (boolean, string?),
}

-- A line call that can still change: the losing side's humans may challenge it (windowLeft), or a review is running.
type Pending = {
	call: string, -- the official call: "in" | "out"
	truth: string, -- what really happened
	truthPoint: { winner: string, reason: string }, -- the point as the sim judged it
	at: any, -- landing point, court metres
	ctx: any,
	side: string, -- the side the call went against
	challengeable: boolean, -- a human of `side` may challenge now
	windowLeft: number,
	reviewSide: string?,
	reviewLeft: number?,
}

type Human = {
	player: Player,
	seat: any,
	avatar: any,
	queue: any,
	mishitTracker: any,
	rtt: number,
	left: boolean,
	won: boolean,
	coins: number,
	caption: string?, -- sent once, with the next view
	sentPhase: string,
	sentGear: string,
}

local function pingSeconds(player: Player): number
	local ok, v = pcall(player.GetNetworkPing, player)
	return if ok and type(v) == "number" and v == v and v >= 0 then v else 0
end

local function gradeIdOf(perfect: boolean, weak: boolean): number
	if perfect then
		return Snapshot.GRADES.perfect
	elseif weak then
		return Snapshot.GRADES.mishit
	end
	return Snapshot.GRADES.normal
end

local function other(s: string): string
	return if s == "near" then "far" else "near"
end

local MatchSession = {}

local seeded = Sim.seeded

local function copyBag(bag: any): any
	local out: any = {}
	for _, slot in { "main", "spare1", "spare2" } do
		if bag[slot] ~= nil then
			out[slot] = table.clone(bag[slot])
		end
	end
	return out
end

local function botBag(): any
	return {
		main = Equipment.strung("courtline", "allcourt68", "medium"),
		spare1 = Equipment.strung("courtline", "allcourt68", "medium"),
		spare2 = Equipment.strung("courtline", "allcourt68", "medium"),
	}
end

function MatchSession.start(opts: Options): Session?
	local court = opts.court
	local doubles = opts.doubles == true
	local slots = if doubles then 2 else 1
	local botLevel = opts.botLevel or "medium"
	if #opts.humans < 1 then
		return nil
	end
	local taken: { [string]: boolean } = {}
	local seenPlayer: { [Player]: boolean } = {}
	for _, spec in opts.humans do
		local key = `{spec.side}{spec.slot}`
		if (spec.side ~= "near" and spec.side ~= "far") or spec.slot ~= math.floor(spec.slot) or spec.slot < 1 or spec.slot > slots or taken[key] or seenPlayer[spec.player] then
			return nil
		end
		taken[key], seenPlayer[spec.player] = true, true
	end

	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local stateRemote = remotes:WaitForChild(MatchProtocol.REMOTES.state) :: RemoteEvent
	local endedRemote = remotes:WaitForChild(MatchProtocol.REMOTES.ended) :: RemoteEvent
	local profileChanged = remotes:WaitForChild("ProfileChanged") :: RemoteEvent
	local reviewRemote = remotes:WaitForChild(MatchProtocol.REMOTES.review) :: RemoteEvent
	local officials = OfficialsView.build(court)

	local seed = math.floor(os.clock() * 1e6) % 4294967296
	Sim.setRandom(seeded(seed))
	local botRng = seeded(seed + 1)
	local lineRng = seeded(seed + 2)

	local matchId = HttpService:GenerateGUID(false)
	local match = Rules.createMatch(opts.format or Rules.FORMAT_1X15, "near", doubles)
	local session: Session
	local dropHuman: (h: Human, reason: string) -> ()

	local actors = Instance.new("Folder")
	actors.Name = "Match_" .. opts.humans[1].player.Name
	actors.Parent = court.folder

	-- ---------- seats: near 1, far 1, near 2, far 2 (the snapshot order) ----------
	local seats: { any } = {}
	local seatAt: any = { near = {}, far = {} }
	local players: any = { near = {}, far = {} }
	local bags: any = { near = {}, far = {} }
	local shoes: any = { near = {}, far = {} }
	local customRackets: { [string]: any } = {}
	for slot = 1, slots do
		for _, side in SIDES do
			local given = opts.stats and (opts.stats :: any)[side]
			local stats = table.clone((given and given[slot]) or Teams.PRESETS.balanced)
			local seat: any = { side = side, slot = slot, key = SnapshotSender.index(side, slot), human = nil, bot = nil, actor = nil, name = "Bot" }
			table.insert(seats, seat)
			seatAt[side][slot] = seat
			players[side][slot] = Sim.createPlayer(stats, side, { x = (slot - 1) * 2, y = 0, z = if side == "near" then 3.5 else -3.5 }, slot)
			bags[side][slot] = botBag() -- humans' bags replace theirs below
			shoes[side][slot] = { id = EquipmentTuning.SHOE_STARTER, level = 1 }
		end
	end

	-- a seat played by a bot: its own Bot (made fresh each rally) and a block player with a racket
	local function botSeat(seat: any)
		local given = opts.botNames and (opts.botNames :: any)[seat.side]
		seat.human, seat.name = nil, (given and given[seat.slot]) or "Bot"
		if seat.actor == nil then
			seat.actor = CourtView.newActor(actors, `Bot{seat.side}{seat.slot}`, if seat.side == "far" then Color3.fromRGB(60, 110, 220) else Color3.fromRGB(220, 70, 60))
			SnapshotSender.tagActor(court, seat.actor, seat.key)
		end
		seat.bot = Bot.createBot(botLevel, botRng)
	end

	local humans: { Human } = {}
	for _, spec in opts.humans do
		local seat = seatAt[spec.side][spec.slot]
		local h: Human = {
			player = spec.player,
			seat = seat,
			avatar = nil :: any,
			queue = MatchProtocol.newInputQueue(),
			mishitTracker = ShotControl.newMishitTracker(),
			rtt = pingSeconds(spec.player),
			left = false,
			won = false,
			coins = 0,
			caption = nil,
			sentPhase = "",
			sentGear = "",
		}
		local avatar = Avatar.take(spec.player, function(reason: string)
			dropHuman(h, reason)
		end)
		if avatar == nil then
			for _, done in humans do
				done.avatar.release("playerLeft") -- nobody was moved yet: put back, no teleport
			end
			actors:Destroy()
			return nil
		end
		h.avatar = avatar
		seat.human, seat.name = h, spec.player.DisplayName
		local profile = PlayerData.get(spec.player)
		-- endRally puts the loaner in as main when the bag has no intact racket, so a short bag still plays
		bags[spec.side][spec.slot] = Equipment.endRally(copyBag((profile and profile.bag) or {}))
		local shoeId = (profile and profile.equippedShoe) or EquipmentTuning.SHOE_STARTER
		local shoeLv = (profile and profile.shoeLevels and profile.shoeLevels[shoeId]) or 1
		shoes[spec.side][spec.slot] = { id = shoeId, level = shoeLv }
		if profile and type(profile.customRackets) == "table" then
			for cid, cdef in profile.customRackets do
				customRackets[cid] = cdef
			end
		end
		table.insert(humans, h)
	end
	for _, seat in seats do
		if seat.human == nil then
			botSeat(seat)
		end
	end

	local ranked = opts.ranked == true
	local equipment: any = { bags = bags, shoes = shoes, shuttle = Equipment.newShuttle(), customRackets = customRackets, snapFloors = { near = {}, far = {} } }
	local prevBroken: { [number]: boolean } = {}
	local r: any = nil -- the rally in play (nil between a point and the next serve)
	local lastRecordedHitSeq = 0
	local rallyTime, acc = 0, 0
	local pointTimer: number? = nil
	local endTimer: number? = nil
	local endedSent, reported = false, false
	local wantsNewShuttle = false
	local lastPoint: { winner: string, reason: string }? = nil
	local challenges = Officials.newChallenges()
	local pending: Pending? = nil
	local pointBefore: any = match -- the match state before the last point, to re-score it after a challenge
	local lastCall: string? = nil
	local lastShuttle: any = nil -- where the shuttle was last, for the snapshots between rallies
	local finishMatch: () -> () -- defined with the rally loop

	local function sideName(side: string): string
		local out: { string } = {}
		for slot = 1, slots do
			table.insert(out, seatAt[side][slot].name)
		end
		return table.concat(out, " / ")
	end
	local function names(): { near: string, far: string }
		return { near = sideName("near"), far = sideName("far") }
	end
	local function present(): { Human }
		local out: { Human } = {}
		for _, h in humans do
			if not h.left then
				table.insert(out, h)
			end
		end
		return out
	end

	-- ---------- drawing and snapshots ----------
	local function draw()
		local ps = if r then r.players else players
		local entries: { [number]: any } = {}
		for _, seat in seats do
			local p = ps[seat.side][seat.slot]
			local h: Human? = seat.human
			if h then
				h.avatar.draw(court, p)
			else
				CourtView.drawActor(court, seat.actor, p)
			end
			entries[seat.key] = { state = p, userId = if h then h.player.UserId else 0 }
		end
		if r then
			lastShuttle = r.shuttle
			court.shuttle.Position = court.v3(r.shuttle.pos)
		end
		SnapshotSender.publish(court, lastShuttle, entries, r == nil or r.result ~= nil)
	end

	-- ---------- messages ----------
	local function bagOf(h: Human): any
		local eq = if r then r.equipment else equipment
		return eq.bags[h.seat.side][h.seat.slot]
	end

	local function view(h: Human, phase: string): any
		local eq = if r then r.equipment else equipment
		local bag = bagOf(h)
		local main = bag.main
		local spares = 0
		for _, slot in { "spare1", "spare2" } do
			local s = bag[slot]
			if s ~= nil and not s.broken then
				spares += 1
			end
		end
		local seat = h.seat
		local score = if match.winner then (match.completedGames[#match.completedGames] or match.score) else match.score
		local opponents: { string } = {}
		for slot = 1, slots do
			table.insert(opponents, seatAt[other(seat.side)][slot].name)
		end
		local def = if main then Equipment.racketDef(main.racket, eq.customRackets) else nil
		local racketName = if def then def.name elseif main then main.racket else nil
		local sweetSpot = if main ~= nil then Equipment.effectPct(Equipment.effects(main, eq.customRackets).sweetSpot) else 0
		return {
			matchId = matchId,
			court = court.court.id,
			you = { side = seat.side, slot = seat.slot, stats = players[seat.side][seat.slot].stats, sweetSpot = sweetSpot },
			score = { near = score.near, far = score.far },
			games = { near = match.gamesWon.near, far = match.gamesWon.far },
			server = match.server,
			phase = phase,
			lastPoint = lastPoint,
			racket = if main then { name = racketName, condition = main.condition, broken = main.broken } else nil,
			spares = spares,
			shuttle = eq.shuttle.condition,
			caption = h.caption,
			call = if lastCall then { verdict = if lastCall == "in" then "IN" else "OUT", challengeable = pending ~= nil and pending.challengeable and pending.side == seat.side } else nil,
			challenges = { near = challenges.near, far = challenges.far },
			doubles = if doubles then true else nil,
			partner = if doubles then seatAt[seat.side][3 - seat.slot].name else nil,
			opponents = opponents,
		}
	end

	local function say(text: string)
		for _, h in humans do
			h.caption = text
		end
		officials.say(text)
	end

	local function currentPhase(): string
		if pending ~= nil then
			return "point"
		elseif match.winner then
			return "ended"
		elseif r == nil then
			return "point"
		end
		return if r.stage == "serve" then "serve" else "rally"
	end

	local function gearKey(h: Human): string
		local bag = bagOf(h)
		local main = bag.main
		local n = 0
		for _, slot in { "spare1", "spare2" } do
			n += if bag[slot] ~= nil and not bag[slot].broken then 1 else 0
		end
		return `{if main then main.racket else "-"}|{if main and main.broken then 1 else 0}|{n}`
	end

	-- a view goes to each human whose phase or gear changed (all of them when forced); the scoreboard follows
	local function sendView(force: boolean?)
		local phase = currentPhase()
		local sent = false
		for _, h in present() do
			local gear = gearKey(h)
			if force or phase ~= h.sentPhase or gear ~= h.sentGear then
				h.sentPhase, h.sentGear = phase, gear
				stateRemote:FireClient(h.player, view(h, phase))
				h.caption = nil
				sent = true
			end
		end
		if sent then
			local score = if match.winner then (match.completedGames[#match.completedGames] or match.score) else match.score
			court.setBoard({
				names = names(),
				score = { near = score.near, far = score.far },
				games = { near = match.gamesWon.near, far = match.gamesWon.far },
				server = match.server,
			})
		end
	end

	-- the human's bag back into their profile (loaner left out), so wear persists and the coin HUD's string condition updates
	local function saveProfile(h: Human, extraCoins: number?)
		local cur = PlayerData.get(h.player)
		if cur == nil then
			return
		end
		local updated = table.clone(cur)
		updated.bag = Equipment.forSave(equipment.bags[h.seat.side][h.seat.slot])
		updated.coins = Economy.award(cur.coins, extraCoins or 0)
		PlayerData.set(h.player, updated)
		profileChanged:FireClient(h.player, updated)
	end

	local function report(finished: boolean, reason: string?)
		if reported then
			return
		end
		reported = true
		local final = match.completedGames[#match.completedGames] or match.score
		local gameScores: { { near: number, far: number } } = {}
		for _, g in match.completedGames do
			table.insert(gameScores, { near = g.near, far = g.far })
		end
		local out: { PlayerResult } = {}
		for _, h in humans do
			table.insert(out, { player = h.player, side = h.seat.side, slot = h.seat.slot, won = h.won, coins = h.coins, left = h.left })
		end
		if opts.onEnd then
			local ok, err = (pcall :: any)(opts.onEnd, {
				matchId = matchId,
				finished = finished,
				winner = if finished then match.winner else nil,
				reason = if finished then nil else reason,
				score = { near = final.near, far = final.far },
				gameScores = gameScores,
				games = { near = match.gamesWon.near, far = match.gamesWon.far },
				players = out,
			})
			if not ok then
				warn("match onEnd failed: " .. tostring(err))
			end
		end
	end

	local function checkSnaps()
		if r == nil or r.equipment == nil then
			return
		end
		for _, seat in seats do
			local bag = r.equipment.bags[seat.side][seat.slot]
			local main = if bag then bag.main else nil
			local brokenNow = main ~= nil and main.broken == true
			if brokenNow and not prevBroken[seat.key] then
				prevBroken[seat.key] = true
				SnapshotSender.emitHit(court.court.id, SoundAssets.HIT_KIND.SNAP)
			end
		end
	end

	-- ---------- the rally loop ----------
	local function syncSnapFloors(now: number)
		local floors = if r and r.equipment then r.equipment.snapFloors else equipment.snapFloors
		if floors == nil then
			return
		end
		for _, h in present() do
			if floors[h.seat.side] == nil then
				floors[h.seat.side] = {}
			end
			floors[h.seat.side][h.seat.slot] = ShotControl.snapFloor(h.mishitTracker, now)
		end
	end

	local function startRally()
		local now = os.clock()
		if wantsNewShuttle then -- asked during the pause after the point
			wantsNewShuttle = false
			equipment = {
				bags = equipment.bags,
				shoes = equipment.shoes,
				shuttle = Equipment.newShuttle(),
				customRackets = equipment.customRackets,
				snapFloors = equipment.snapFloors,
			}
		end
		syncSnapFloors(now)
		for _, seat in seats do
			if seat.human == nil then
				seat.bot = Bot.createBot(botLevel, botRng)
			end
		end
		r = Rally.startRally(match, players, equipment)
		lastRecordedHitSeq = 0
		rallyTime, acc = 0, 0
		pointTimer, lastCall = nil, nil
		table.clear(prevBroken)
		for _, seat in seats do
			local bag = equipment.bags[seat.side][seat.slot]
			local main = if bag then bag.main else nil
			prevBroken[seat.key] = main ~= nil and main.broken == true
		end
		for _, h in present() do
			h.queue.clear() -- a press from the pause must not serve at once
			local main = bagOf(h).main
			local customDef = if main and equipment.customRackets then equipment.customRackets[main.racket] else nil
			h.avatar.wear(if main then main.racket else nil, customDef) -- a snapped string swaps the racket between rallies
		end
		for _, side in SIDES do
			local sideBag: any = equipment.bags[side][1]
			for _, h in present() do
				if h.seat.side == side then
					sideBag = bagOf(h)
					break
				end
			end
			local spareList: { any } = {}
			if sideBag ~= nil then
				for _, slotName in { "spare1", "spare2" } do
					local s = sideBag[slotName]
					if s ~= nil then
						table.insert(spareList, {
							id = s.racket,
							custom = if equipment.customRackets then equipment.customRackets[s.racket] else nil,
						})
					end
				end
			end
			officials.setSideBox(side :: "near" | "far", spareList)
		end
		sendView(true)
	end

	local function stepOnce(first: boolean)
		local now = os.clock()
		syncSnapFloors(now)
		local intents: any = { near = {}, far = {} }
		for _, seat in seats do
			local me = r.players[seat.side][seat.slot]
			local h: Human? = seat.human
			if h then
				local qs = h.queue.step(first)
				local serving = r.stage == "serve" and r.server == seat.side and r.serverSlot == seat.slot
				local eq = r.equipment or equipment
				local bag = eq.bags[seat.side][seat.slot]
				local main = if bag then bag.main else nil
				local sweetSpot = if main ~= nil then Equipment.effectPct(Equipment.effects(main, eq.customRackets).sweetSpot) else 0
				local built = ShotControl.buildHumanStepIntent({
					player = me,
					shuttle = r.shuttle,
					move = qs.move,
					jumpCharge = qs.jumpCharge,
					jumpRelease = qs.jumpRelease,
					dive = qs.dive,
					armed = qs.armed,
					lastActiveAge = qs.lastActiveAge,
					now = now,
					rttSeconds = h.rtt,
					sweetSpot = sweetSpot,
					assist = ASSIST,
					stage = r.stage,
					isServer = serving,
					ranked = ranked,
					allowAutoReturn = true,
				})
				if built.swung then
					h.queue.consumeArmed()
				end
				intents[seat.side][seat.slot] = if serving then Rally.aimServe(built.intent, me) else built.intent
			else
				intents[seat.side][seat.slot] = Bot.botIntent(seat.bot, me, Rally.botContext(r, seat.side, seat.slot), r.shuttle, Rally.STEP)
			end
		end
		Rally.stepRally(r, intents, Rally.STEP, ASSIST)
		if r.lastHit ~= nil and r.lastHit.seq ~= lastRecordedHitSeq then
			local lh = r.lastHit
			lastRecordedHitSeq = lh.seq
			SnapshotSender.emitHitGrade(court.court.id, gradeIdOf(lh.perfect, lh.weak))
			local hitterSeat = seatAt[lh.side][lh.slot]
			local hh: Human? = if hitterSeat then hitterSeat.human else nil
			if hh ~= nil then
				local gStr = if lh.perfect then "perfect" elseif lh.weak then "mishit" else "normal"
				ShotControl.recordHitGrade(hh.mishitTracker, gStr, now)
				syncSnapFloors(now)
			end
		end
		checkSnaps()
		rallyTime += Rally.STEP
	end

	function finishMatch()
		for _, h in present() do
			h.won = h.seat.side == match.winner
			h.coins = if opts.rewards then Economy.matchReward(h.won) else 0
			saveProfile(h, h.coins)
		end
		local final = match.completedGames[#match.completedGames] or match.score
		endedSent = true
		sendView(true)
		for _, h in present() do
			endedRemote:FireClient(h.player, {
				matchId = matchId,
				won = h.won,
				score = { near = final.near, far = final.far },
				games = { near = match.gamesWon.near, far = match.gamesWon.far },
				coins = h.coins,
				card = opts.resultCard ~= false,
			})
		end
		endTimer = END_DELAY
		report(true)
	end

	-- the point is final: challenges roll over with a new game, then the next serve or the end of the match
	local function conclude(delay: number)
		challenges = Officials.rollover(challenges, pointBefore, match)
		pending = nil
		if match.winner then
			finishMatch()
		else
			pointTimer = delay
			sendView(true)
		end
	end

	local function startReview(side: string)
		local p = pending :: Pending
		p.reviewSide, p.reviewLeft, p.challengeable = side, REVIEW_SECONDS, false
		local msg = { court = court.court.id, review = Officials.reviewView(p.at, p.truth, p.ctx) }
		for _, h in present() do
			reviewRemote:FireClient(h.player, msg)
		end
		sendView(true)
	end

	local function resolveReview()
		local p = pending :: Pending
		local side = p.reviewSide :: string
		local res = Officials.challenge(challenges, side, p.call, p.truth)
		challenges = res.state
		if res.overturned then
			local tp = p.truthPoint
			lastPoint = { winner = tp.winner, reason = tp.reason }
			match = Rules.awardRally(pointBefore, tp.winner)
			say(`Challenge successful, the shuttle was {p.truth}. {OfficialsView.umpireWords(pointBefore, match, tp.winner, tp.reason, nil, names())}`)
		else
			say("Challenge unsuccessful")
		end
		conclude(POINT_DELAY)
	end

	local function endRally()
		checkSnaps()
		if r and r.result and r.result.reason == "net" then
			SnapshotSender.emitHit(court.court.id, SoundAssets.HIT_KIND.NET)
		end
		local winner: string, reason: string
		local floor: any = nil
		if r.result then
			winner, reason = r.result.winner, r.result.reason
			floor = OfficialsView.floorCall(r)
		else
			-- a serve that never came loses the point for the server; nothing else can time out in practice
			winner, reason = other(if r.stage == "serve" then r.server else (r.lastHitter or r.server)), "timeout"
		end
		local truthPoint = { winner = winner, reason = reason }
		local call: string? = nil
		local dist = math.huge
		if floor then
			-- the line judge's call decides the point; near a line it can be wrong
			local c: string = Officials.lineCall(floor.at, floor.truth, floor.ctx, lineRng)
			call, dist = c, Officials.nearestLine(floor.at, floor.ctx)
			if c ~= floor.truth then
				winner = if c == "in" then floor.hitter else other(floor.hitter)
				reason = if c == "in" then "in" elseif floor.ctx.serve then "serve-fault" else "out"
			end
			if c == "out" or dist <= SIGNAL_IN_RANGE_M then
				officials.signalNearest(floor.at, c)
			end
		end
		pointBefore = match
		lastPoint = { winner = winner, reason = reason }
		match = Rules.awardRally(match, winner)
		players = r.players
		local want = wantsNewShuttle
		wantsNewShuttle = false
		local botSide = { near = true, far = true } -- a side with no human left: its bots judge the shuttle and the challenge
		for _, h in present() do
			botSide[h.seat.side] = false
		end
		equipment = Rally.nextEquipment(r, { near = want, far = false }, botSide) or equipment
		r = nil
		for _, h in present() do
			h.queue.clear()
			saveProfile(h, nil)
		end
		lastCall = call
		say(OfficialsView.umpireWords(pointBefore, match, winner, reason, call, names()))
		pending = nil
		if floor then
			local loser = other(winner)
			local wrong = call ~= floor.truth
			local humanMay = not (botSide :: any)[loser] and challenges[loser] > 0 and dist <= CHALLENGE_RANGE_M
			local botMay = (botSide :: any)[loser] and wrong and challenges[loser] > 0 and botRng() < BOT_CHALLENGE_CHANCE
			if humanMay or botMay then
				local p: Pending = {
					call = call :: string, truth = floor.truth, truthPoint = truthPoint, at = floor.at, ctx = floor.ctx,
					side = loser, challengeable = humanMay, windowLeft = CHALLENGE_WINDOW,
				}
				pending = p
				sendView(true)
				if botMay then
					startReview(loser)
				end
				return
			end
		end
		conclude(POINT_DELAY)
	end

	-- ---------- leaving and the end of the session ----------
	local function forfeit(h: Human)
		endedRemote:FireClient(h.player, {
			matchId = matchId,
			won = false,
			score = { near = match.score.near, far = match.score.far },
			games = { near = match.gamesWon.near, far = match.gamesWon.far },
			coins = 0,
			card = opts.resultCard ~= false,
		})
	end

	local function stop(reason: string?)
		if session.finished then
			return
		end
		session.finished = true
		for _, h in present() do
			if not endedSent then -- forfeit, death or reset: no coins
				forfeit(h)
			end
			h.left = true
			h.avatar.release(reason, court.exitCFrame)
		end
		endedSent = true
		report(false, reason)
		actors:Destroy()
		court.setBoard(nil)
	end

	function dropHuman(h: Human, reason: string)
		if h.left or session.finished then
			return
		end
		if not endedSent and reason ~= "playerLeft" then
			forfeit(h)
		end
		h.left = true
		h.avatar.release(reason, court.exitCFrame)
		if #present() == 0 then
			stop(reason)
		else
			botSeat(h.seat) -- the bot plays on from where the human stood
		end
	end

	session = {
		player = humans[1].player,
		matchId = matchId,
		finished = false,
		stop = stop,
		has = function(player: Player): boolean
			for _, h in present() do
				if h.player == player then
					return true
				end
			end
			return false
		end,
		leave = function(player: Player)
			for _, h in present() do
				if h.player == player then
					dropHuman(h, "leave")
				end
			end
		end,
		newShuttle = function(_: Player)
			wantsNewShuttle = true
		end,
		challenge = function(player: Player): (boolean, string?)
			local p = pending
			if session.finished or p == nil or not p.challengeable then
				return false, "nothing to challenge"
			end
			for _, h in present() do
				if h.player == player and h.seat.side == p.side then
					startReview(p.side)
					return true, nil
				end
			end
			return false, "nothing to challenge"
		end,
		input = function(player: Player, seq: any, raw: any)
			for _, h in present() do
				if h.player == player then
					h.queue.feed(seq, raw)
				end
			end
		end,
		step = function(dt: number)
			if session.finished then
				return
			end
			for _, h in present() do
				if not h.avatar.alive() then
					dropHuman(h, "gone")
				else
					h.rtt = pingSeconds(h.player)
				end
			end
			if session.finished then
				return
			end
			if endTimer then
				endTimer -= dt
				if endTimer <= 0 then
					return stop("done")
				end
			elseif pending then
				local p: Pending = pending
				if p.reviewLeft then
					p.reviewLeft -= dt
					if p.reviewLeft <= 0 then
						resolveReview()
					end
				else
					p.windowLeft -= dt
					if p.windowLeft <= 0 then
						conclude(0.4) -- the window was the pause
					end
				end
			elseif pointTimer then
				pointTimer -= dt
				if pointTimer <= 0 then
					startRally()
				end
			elseif r then
				acc = math.min(acc + dt, MAX_CATCHUP)
				local first = true
				while acc >= Rally.STEP and not r.result do
					stepOnce(first)
					first = false
					acc -= Rally.STEP
				end
				if r.result or rallyTime > (if r.stage == "serve" then SERVE_TIMEOUT else RALLY_TIMEOUT) then
					draw()
					endRally()
				else
					sendView(false)
				end
			end
			draw()
		end,
	}

	say(Officials.opening(match))
	startRally()
	draw()
	return session
end

return MatchSession
