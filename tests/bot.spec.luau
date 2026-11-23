--!strict
-- Ported one to one from the web repo's src/sim/bot.test.ts. Slots are 1-based here (the web's 0 / 1 became 1 / 2).
local T = require("./t")
local Bot = require("../src/shared/Bot")
local Physics = require("../src/shared/Physics")
local Sim = require("../src/shared/Sim")
local Types = require("../src/shared/Types")

type BotT = Bot.Bot
type BotContext = Bot.BotContext
type HitResult = Types.HitResult
type Intent = Types.Intent
type PlayerState = Types.PlayerState
type ShuttleState = Types.ShuttleState
type Side = Types.Side
type Slot = Types.Slot
type Stats = Types.Stats
type Vec3 = Types.Vec3

local createBot, botIntent, BOT_TUNING, solo = Bot.createBot, Bot.botIntent, Bot.BOT_TUNING, Bot.solo
local createPlayer, stepPlayer, setRandom = Sim.createPlayer, Sim.stepPlayer, Sim.setRandom
local COURT, predictLanding, stepShuttle, isInServiceBox = Physics.COURT, Physics.predictLanding, Physics.stepShuttle, Physics.isInServiceBox

local function merge(base: any, over: any?): any
	local out: any = {}
	for k, v in base do
		out[k] = v
	end
	if over then
		for k, v in over do
			out[k] = v
		end
	end
	return out
end

local function sign(n: number): number
	return if n > 0 then 1 elseif n < 0 then -1 else 0
end

local balancedStats: Stats = { gender = "male", body = "balanced", speed = 5, power = 5, recovery = 5, stamina = 5 }

local function makeLcg(seed: number): () -> number
	local s = seed % 4294967296
	return function()
		s = (1664525 * s + 1013904223) % 4294967296
		return s / 4294967296
	end
end

local function constant(v: number): () -> number
	return function()
		return v
	end
end

local function landingOf(s: ShuttleState): Vec3
	local l = predictLanding(s)
	if l == nil then
		error("expected a landing", 2)
	end
	return l
end

T.describe("bot AI", function()
	T.it("moves toward the predicted landing point after reaction delay and drifts back to base after shuttle leaves", function()
		local bot = createBot("hard", constant(0.99))
		local me = createPlayer(balancedStats, "far", { x = 0, y = 0, z = -3.5 })
		local opp = createPlayer(balancedStats, "near", { x = -1, y = 0, z = 3.5 })
		local shuttle: ShuttleState = {
			pos = { x = 0.5, y = 2.5, z = 1.0 },
			vel = { x = 1.5, y = 3.0, z = -10.0 },
		}
		local landing = landingOf(shuttle)
		T.truthy(landing.z < 0, "landing.z < 0")

		local intent = botIntent(bot, me, solo(opp, false), shuttle, BOT_TUNING.hard.reactionDelay + 0.05)
		T.eq(sign(intent.move.x), sign(landing.x - me.pos.x))

		-- When shuttle travels back toward opponent (vel.z > 0), bot drifts back to base (x=0, z=-3.5)
		local offCourtMe = createPlayer(balancedStats, "far", { x = 1.8, y = 0, z = -5.5 })
		local outgoing: ShuttleState = {
			pos = { x = 1.5, y = 2.0, z = -2.0 },
			vel = { x = -1.0, y = 4.0, z = 12.0 },
		}
		local returnIntent = botIntent(bot, offCourtMe, solo(opp, false), outgoing, 0.05)
		T.truthy(returnIntent.move.x < 0, "moving back toward x = 0")
		T.truthy(returnIntent.move.z > 0, "moving from -5.5 toward -3.5")
	end)

	T.it("hard reacts faster than easy to an incoming shuttle", function()
		local easyBot = createBot("easy", constant(0.99))
		local hardBot = createBot("hard", constant(0.99))
		local me = createPlayer(balancedStats, "far", { x = 0, y = 0, z = -3.5 })
		local opp = createPlayer(balancedStats, "near", { x = 0, y = 0, z = 3.5 })
		local shuttle: ShuttleState = {
			pos = { x = 1.2, y = 2.5, z = 0.5 },
			vel = { x = 1.0, y = 2.0, z = -9.0 },
		}

		-- At t = 0.20 s (past hard's 0.12 s delay, but before easy's 0.45 s delay):
		local dt = 0.20
		local hardIntent = botIntent(hardBot, me, solo(opp, false), shuttle, dt)
		local easyIntent = botIntent(easyBot, me, solo(opp, false), shuttle, dt)

		T.truthy(math.sqrt(hardIntent.move.x ^ 2 + hardIntent.move.z ^ 2) > 0, "hard moves")
		T.eq(math.sqrt(easyIntent.move.x ^ 2 + easyIntent.move.z ^ 2), 0, "easy stands still")
	end)

	T.it("easy never smashes even on high shuttles near the back court (only clear and basic)", function()
		local rng = makeLcg(42)
		local easyBot = createBot("easy", rng)
		local opp = createPlayer(balancedStats, "near", { x = 0.5, y = 0, z = 3.5 })

		local seenShots: { [string]: boolean } = {}
		for trial = 0, 29 do
			-- Alternate velocity sign so each trial triggers a fresh incoming shot evaluation
			botIntent(
				easyBot,
				createPlayer(balancedStats, "far", { x = 0, y = 0, z = -4.2 }),
				solo(opp, false),
				{ pos = { x = 0, y = 2, z = -2 }, vel = { x = 0, y = 2, z = 8 } },
				0.05
			)

			local me = createPlayer(balancedStats, "far", { x = 0, y = 0, z = -4.5 })
			local highShuttle: ShuttleState = {
				pos = { x = 0, y = if trial % 2 == 0 then 2.4 else 1.4, z = -4.0 },
				vel = { x = 0, y = -1.0, z = -2.0 },
			}

			-- Step past easy reaction delay and right up to contact
			local intent = botIntent(easyBot, me, solo(opp, false), highShuttle, 0.5)
			if intent.charging then
				seenShots[intent.charging] = true
			end
			if intent.release then
				seenShots[intent.release] = true
			end
			if intent.basicSwing then
				seenShots["basic"] = true
			end
			if intent.netShot then
				seenShots["net"] = true
			end
			T.eq(intent.racketVel.x, 0, "easy has no flick")
		end

		T.eq(seenShots["smash"] == true, false)
		T.eq(seenShots["drop"] == true, false)
		T.eq(seenShots["net"] == true, false)
		T.eq(seenShots["clear"] == true or seenShots["basic"] == true, true)
	end)

	T.it("hard smashes on high shuttles and uses cross-court flicks away from the opponent", function()
		local hardBot = createBot("hard", constant(0.1)) -- < smashChanceOnHigh (0.85) and >= missChance (0.04)
		local me = createPlayer(balancedStats, "far", { x = 0, y = 0, z = -4.5 })
		local opp = createPlayer(balancedStats, "near", { x = 1.5, y = 0, z = 3.5 })
		local highAtRacket: ShuttleState = {
			pos = { x = 0, y = 2.3, z = -4.0 },
			vel = { x = 0, y = -0.5, z = -2.0 },
		}

		local intent = botIntent(hardBot, me, solo(opp, false), highAtRacket, 0.2)
		T.eq(intent.release, "smash")
		T.truthy(intent.racketVel.x ~= 0, "flicks")
	end)

	T.it("serving produces charging followed by a release of serveShort or serveLong with cross-court flick", function()
		local bot = createBot("medium", constant(0.2))
		local me = createPlayer(balancedStats, "far", { x = -1.0, y = 0, z = -2.5 })
		local opp = createPlayer(balancedStats, "near", { x = 1.0, y = 0, z = 3.0 })
		local heldShuttle: ShuttleState = {
			pos = { x = -1.0, y = 1.0, z = -2.0 },
			vel = { x = 0, y = 0, z = 0 },
		}

		local chargingFrame = botIntent(bot, me, solo(opp, true), heldShuttle, 0.1)
		T.eq(chargingFrame.charging == "serveShort" or chargingFrame.charging == "serveLong", true)
		T.eq(chargingFrame.release, nil)

		local releaseFrame = botIntent(bot, me, solo(opp, true), heldShuttle, BOT_TUNING.serveChargeDuration)
		T.eq(releaseFrame.release == "serveShort" or releaseFrame.release == "serveLong", true)
		T.truthy(releaseFrame.chargeTime > 0, "chargeTime > 0")
		T.truthy(releaseFrame.racketVel.x ~= 0, "flicks cross-court")
	end)

	T.it("can return an incoming shot through stepPlayer in a live rally step", function()
		local bot = createBot("hard", constant(0.5))
		local me = createPlayer(balancedStats, "far", { x = 0, y = 0, z = -3.5 })
		local opp = createPlayer(balancedStats, "near", { x = 0, y = 0, z = 3.5 })
		local shuttle: ShuttleState = {
			pos = { x = 0.2, y = 1.8, z = 1.5 },
			vel = { x = 0.2, y = 5.5, z = -13.0 },
		}

		local dt = 1 / 120
		local hitOccurred = false
		for _ = 0, 239 do
			local intent = botIntent(bot, me, solo(opp, false), shuttle, dt)
			-- Put racket on forehand side when shuttle is on forehand side
			if shuttle.pos.x < me.pos.x - 0.1 then
				-- For 'far' side (sgn = -1), world x < me.pos.x is forehand (+racket.x)
				T.truthy(intent.racket.x > 0, "racket.x > 0")
			end
			local stepped = stepPlayer(me, intent, shuttle, dt, 0.7)
			me = stepped.player
			if stepped.hit then
				hitOccurred = true
				shuttle = stepped.hit.launch
				break
			end
			shuttle = stepShuttle(shuttle, dt).state
		end

		T.eq(hitOccurred, true)
		T.truthy(shuttle.vel.z > 0, "returned back toward near side")
	end)

	T.it("does not freeze after swinging and missing when a new serve comes from the same direction after a dead shuttle", function()
		local bot = createBot("hard", constant(0.5))
		local me = createPlayer(balancedStats, "far", { x = 0, y = 0, z = -3.5 })
		local opp = createPlayer(balancedStats, "near", { x = 0, y = 0, z = 3.5 })

		-- Point 1: incoming shuttle toward far court (vel.z < 0), close enough that the bot releases a swing (and misses/rally ends)
		local incoming1: ShuttleState = {
			pos = { x = 0, y = 2.2, z = -3.1 },
			vel = { x = 0, y = -1.0, z = -4.0 },
		}
		local firstSwing = botIntent(bot, me, solo(opp, false), incoming1, 0.2)
		T.eq(firstSwing.release ~= nil or firstSwing.basicSwing ~= nil or firstSwing.netShot, true)

		-- Point ends: shuttle is dead (speed ~ 0) between points
		local deadShuttle: ShuttleState = {
			pos = { x = 0.8, y = 1.0, z = 2.0 },
			vel = { x = 0, y = 0, z = 0 },
		}
		botIntent(bot, me, solo(opp, false), deadShuttle, 0.05)

		-- Point 2: opponent serves again from the same direction (vel.z < 0)
		local incoming2: ShuttleState = {
			pos = { x = 0.8, y = 2.2, z = 0.5 },
			vel = { x = 0.4, y = 2.5, z = -9.0 },
		}
		local afterDelay = botIntent(bot, me, solo(opp, false), incoming2, BOT_TUNING.hard.reactionDelay + 0.05)
		T.truthy(math.sqrt(afterDelay.move.x ^ 2 + afterDelay.move.z ^ 2) > 0, "moves again")

		-- When the second shuttle reaches the racket head, the bot releases a swing again
		local atRacket2: ShuttleState = {
			pos = { x = 0, y = 2.2, z = -3.1 },
			vel = { x = 0, y = -1.0, z = -4.0 },
		}
		local secondSwing = botIntent(bot, me, solo(opp, false), atRacket2, 0.05)
		T.eq(secondSwing.release ~= nil or secondSwing.basicSwing ~= nil or secondSwing.netShot, true)
	end)

	T.it("bot serve launched via stepPlayer lands inside the receiver diagonal service box for both service courts", function()
		setRandom(constant(0.5))
		local courts: { Types.ServiceCourt } = { "right", "left" }
		for _, court: Types.ServiceCourt in courts do
			for _, serveRoll in { 0.1, 0.9 } do
				-- For far side: right service court is x < 0, left service court is x > 0
				local serverX = if court == "right" then -1.1 else 1.1
				local bot = createBot("medium", constant(serveRoll))
				local me = createPlayer(balancedStats, "far", { x = serverX, y = 0, z = -2.4 })
				local opp = createPlayer(balancedStats, "near", { x = -serverX, y = 0, z = 3.0 })
				local shuttleAtRacket: ShuttleState = {
					pos = { x = serverX, y = 1.05, z = -1.9 },
					vel = { x = 0, y = 0, z = 0 },
				}

				-- Charge frame then release frame
				local dt = 0.05
				local hitLaunch: ShuttleState? = nil
				for _ = 0, 19 do
					local intent = botIntent(bot, me, solo(opp, true), shuttleAtRacket, dt)
					local res = stepPlayer(me, intent, shuttleAtRacket, dt, 1.0)
					me = res.player
					if res.hit then
						hitLaunch = res.hit.launch
						break
					end
				end

				T.truthy(hitLaunch ~= nil, "serve was hit")
				local launch = hitLaunch :: ShuttleState
				T.truthy(launch.pos.y <= 1.15, "BWF Law 9.1.6: serve contact below 1.15 m")
				local landing = predictLanding(launch)
				T.truthy(landing ~= nil, "landing")
				T.eq(isInServiceBox(landing :: Vec3, "near", court), true)
			end
		end
	end)
end)

-- ---------- doubles ----------

local function at(side: Side, slot: Slot, x: number, z: number): PlayerState
	return createPlayer(balancedStats, side, { x = x, y = 0, z = z }, slot)
end
local function swings(i: Intent): boolean
	return i.release ~= nil or i.basicSwing ~= nil or i.netShot
end
local function dblCtx(mate: PlayerState, opps: { PlayerState }, receiving: boolean?, serving: boolean?): BotContext
	return { partner = mate, opponents = opps, serving = serving or false, receiving = receiving or false }
end
local function oppsNear(): { PlayerState }
	return { at("near", 1, -1.5, 3.6), at("near", 2, 1.5, 3.6) }
end
-- Shuttle the far side has just hit away from itself: a smash (vy < 0) or a lift (vy > 0).
local function outgoing(vy: number): ShuttleState
	return { pos = { x = 0, y = 3, z = 1 }, vel = { x = 0, y = vy, z = 8 } }
end

-- Two bots on the far side, both intents read from the same pre-step state (as the game loop does).
type Pair = { p: { PlayerState }, bots: { BotT } }
local function newPair(a: PlayerState, b: PlayerState, level: Bot.BotLevel?): Pair
	local lv: Bot.BotLevel = level or "hard"
	return { p = { a, b }, bots = { createBot(lv, constant(0.5)), createBot(lv, constant(0.5)) } }
end
local function pairStep(
	pair: Pair,
	shuttle: ShuttleState,
	dt: number,
	opps: { PlayerState },
	receiving: { boolean }?
): { intents: { Intent }, hit: HitResult? }
	local rcv = receiving or { false, false }
	local intents: { Intent } = {}
	for k = 1, 2 do
		intents[k] = botIntent(pair.bots[k], pair.p[k], dblCtx(pair.p[3 - k], opps, rcv[k]), shuttle, dt)
	end
	local stepped = {}
	for k = 1, 2 do
		stepped[k] = stepPlayer(pair.p[k], intents[k], shuttle, dt, 0.7)
	end
	pair.p = { stepped[1].player, stepped[2].player }
	return { intents = intents, hit = stepped[1].hit or stepped[2].hit }
end
local function pairHold(pair: Pair, shuttle: ShuttleState, seconds: number, opps: { PlayerState })
	for _ = 0, seconds * 60 - 1 do
		pairStep(pair, shuttle, 1 / 60, opps)
	end
end

T.describe("doubles bot", function()
	T.it("stands front-and-back when attacking and side-by-side when defending", function()
		for _, case in ({ { -8, true }, { 8, false } } :: { { number | boolean } }) do
			local vy, frontBack = case[1] :: number, case[2] :: boolean
			local pair = newPair(at("far", 1, -0.5, -3.5), at("far", 2, 0.5, -3.5))
			pairHold(pair, outgoing(vy), 5, oppsNear())
			local a, b = pair.p[1], pair.p[2]
			if frontBack then
				T.truthy(math.abs(math.abs(a.pos.z) - math.abs(b.pos.z)) > 1.5, "front and back")
			else
				T.truthy(math.abs(math.abs(a.pos.z) - math.abs(b.pos.z)) < 0.3, "same depth")
				T.truthy(math.abs(a.pos.x - b.pos.x) > 2.5, "side by side")
			end
		end
	end)

	T.it("switches formation when the opponents lift the shuttle versus when they hit it down", function()
		local opps = oppsNear()
		-- Both settle side by side after our lift; the frame after the opponents hit, the owner is still in its
		-- reaction delay, so any movement is the other partner changing formation.
		local function firstMove(incoming: ShuttleState): number
			local pair = newPair(at("far", 1, -1.5, -3.6), at("far", 2, 1.5, -3.6))
			pairHold(pair, outgoing(8), 3, opps)
			local r = pairStep(pair, incoming, 1 / 120, opps)
			local best = 0
			for _, i in r.intents do
				best = math.max(best, math.sqrt(i.move.x ^ 2 + i.move.z ^ 2))
			end
			return best
		end
		T.truthy(firstMove({ pos = { x = 0, y = 2.6, z = 3 }, vel = { x = 0, y = 9, z = -12 } }) > 0.5, "lift: attack")
		T.eq(firstMove({ pos = { x = 0, y = 2.6, z = 3 }, vel = { x = 0, y = -6, z = -30 } }), 0, "smash: stay side by side")
	end)

	T.it("never has both partners swing at the same incoming shuttle over a scripted rally", function()
		local opps = oppsNear()
		local raw = {
			{ 0, 0, 9, -12 }, { 0, -2, 9, -12 }, { 0, 3, 9, -12 }, { 0, 0, 12, -16 }, { 0, -4, 5, -14 },
			{ 0, 5, 6, -10 }, { 1, 0, 4, -9 }, { -1, 0, 3, -8 }, { 0, 0, 2, -6 }, { 2, -3, 6, -9 },
			{ 0.5, 1, 2, -22 }, { 1.5, -3, 0, -24 }, { 0, 0, 3, -18 }, { 0, 0, 0, -16 },
		}
		local launches: { ShuttleState } = {}
		for _, r in raw do
			table.insert(launches, { pos = { x = r[1], y = 2.6, z = 3 }, vel = { x = r[2], y = r[3], z = r[4] } })
		end
		local pair = newPair(at("far", 1, -1.5, -3.6), at("far", 2, 1.5, -3.6))
		local handled = 0
		local everSwung: { [number]: boolean } = {}
		for n0, launch in launches do
			local n = n0 - 1 -- the web's 0-based launch number
			pairHold(pair, outgoing(if n % 2 == 1 then 8 else -8), 1.5, opps) -- recover to formation after our last shot
			local swingers: { [number]: boolean } = {}
			local shuttle = launch
			for _ = 0, 399 do
				local r = pairStep(pair, shuttle, 1 / 120, opps)
				for k, it in r.intents do
					if swings(it) then
						swingers[k] = true
						everSwung[k] = true
					end
				end
				if r.hit then
					handled += 1
					break
				end
				local s = stepShuttle(shuttle, 1 / 120)
				if s.event.kind ~= "none" then
					break
				end
				shuttle = s.state
			end
			local count = 0
			for _ in swingers do
				count += 1
			end
			T.truthy(count <= 1, `launch {n}`)
		end
		T.truthy(handled >= #launches - 3, "handled >= launches - 3")
		local everCount = 0
		for _ in everSwung do
			everCount += 1
		end
		T.eq(everCount, 2, "the work is shared, not left to one partner")
	end)

	T.it("the receiver plays the serve and the receiving partner holds its spot without swinging", function()
		local opps = { at("near", 1, 1.0, 2.4), at("near", 2, -1.5, 5) }
		local receiver = at("far", 1, -1.2, -4.4)
		local partner = at("far", 2, 0.5, -3.0) -- nearer to where the serve lands (x 0.27, z -3.3)
		local pair = newPair(receiver, partner)
		local serve: ShuttleState = { pos = { x = 1.0, y = 1.1, z = 2.2 }, vel = { x = -1.2, y = 8, z = -9 } }
		local landing = landingOf(serve)
		T.truthy(landing.z < -COURT.shortServiceLine, "serve lands in the far court")
		local rest: ShuttleState = { pos = serve.pos, vel = { x = 0, y = 0, z = 0 } }
		for _ = 0, 29 do
			pairStep(pair, rest, 1 / 60, opps, { true, false }) -- serve stage: shuttle held
		end
		local startPos = { x = pair.p[2].pos.x, y = pair.p[2].pos.y, z = pair.p[2].pos.z }
		local shuttle = serve
		local receiverSwung = false
		for _ = 0, 399 do
			local r = pairStep(pair, shuttle, 1 / 120, opps, { false, false }) -- receiving flag drops once the serve is in the air
			T.eq(swings(r.intents[2]), false)
			T.eq(r.intents[2].charging, nil)
			if swings(r.intents[1]) then
				receiverSwung = true
			end
			if r.hit then
				break
			end
			shuttle = stepShuttle(shuttle, 1 / 120).state
		end
		T.eq(receiverSwung, true)
		T.near(pair.p[2].pos.x, startPos.x, 5e-6, "partner x") -- toBeCloseTo(.., 5)
		T.near(pair.p[2].pos.z, startPos.z, 5e-6, "partner z")
	end)

	-- Plays one incoming shuttle with a bot whose partner never moves (a human we cannot see into).
	local function playWithStaticMate(mate: PlayerState): { swung: boolean, me: PlayerState }
		local bot = createBot("hard", constant(0.5))
		local me = at("far", 1, -1.5, -3.6)
		local ctx = dblCtx(mate, oppsNear())
		botIntent(bot, me, ctx, outgoing(-8), 0.05)
		local shuttle: ShuttleState = { pos = { x = 0, y = 2.6, z = 3 }, vel = { x = 3, y = 9, z = -12 } } -- lands about x = 1.7
		local swung = false
		for _ = 0, 399 do
			local intent = botIntent(bot, me, ctx, shuttle, 1 / 120)
			if swings(intent) then
				swung = true
			end
			local r = stepPlayer(me, intent, shuttle, 1 / 120, 0.7)
			me = r.player
			if r.hit then
				break
			end
			local s = stepShuttle(shuttle, 1 / 120)
			if s.event.kind ~= "none" then
				break
			end
			shuttle = s.state
		end
		return { swung = swung, me = me }
	end

	T.it("with a partner it cannot see into (human), leaves shuttles in the partner zone", function()
		local r = playWithStaticMate(at("far", 2, 1.5, -3.6))
		T.eq(r.swung, false)
		T.truthy(r.me.pos.x < 0, "stayed on its own half")
	end)

	T.it("takes a shuttle in the partner zone when the partner cannot reach it", function()
		local r = playWithStaticMate(merge(at("far", 2, 1.5, -3.6), { action = "down" }))
		T.eq(r.swung, true)
	end)

	T.it("doubles serves are mostly short", function()
		local rng = makeLcg(7)
		local server = at("far", 1, -1.0, -2.5)
		local mate = at("far", 2, 1.0, -4.5)
		local opps = oppsNear()
		local held: ShuttleState = { pos = { x = -1.0, y = 1.0, z = -2.0 }, vel = { x = 0, y = 0, z = 0 } }
		local function share(ctxOf: () -> BotContext): number
			local short = 0
			for _ = 1, 400 do
				local intent = botIntent(createBot("medium", rng), server, ctxOf(), held, 0.01)
				if intent.charging == "serveShort" then
					short += 1
				end
			end
			return short / 400
		end
		local doubles = share(function()
			return dblCtx(mate, opps, false, true)
		end)
		T.truthy(doubles > 0.75, "doubles > 0.75")
		T.truthy(doubles < 0.95, "doubles < 0.95")
		T.truthy(
			doubles > share(function()
				return solo(opps[1], true)
			end),
			"doubles shorter than singles"
		)
	end)

	T.it("flicks toward the widest gap between the opponents", function()
		local function flick(x1: number, x2: number, contactX: number): number
			local bot = createBot("hard", constant(0.1))
			local me = at("far", 1, contactX, -4.5)
			local mate = at("far", 2, contactX + 2.2, -4.5)
			local opps = { at("near", 1, x1, 3.6), at("near", 2, x2, 3.6) }
			local ctx = dblCtx(mate, opps)
			botIntent(bot, me, ctx, outgoing(-8), 0.05)
			local shuttle: ShuttleState = { pos = { x = contactX, y = 2.3, z = -4.0 }, vel = { x = 0, y = -0.5, z = -2.0 } }
			local intent = botIntent(bot, me, ctx, shuttle, 0.2)
			T.truthy(intent.release ~= nil, "releases")
			return intent.racketVel.x
		end
		-- the far side looks toward +z, so a world-x move toward -x is a positive racketVel.x
		T.truthy(flick(2, 2.5, 0.2) > 0, "opponents right: the widest gap is left of them")
		T.truthy(flick(-2.5, -2, -0.2) < 0, "opponents left: the gap is right of them")
		T.truthy(flick(-1.5, 1.5, 0.4) > 0, "widest gap is the middle (x = 0)")
		T.truthy(flick(-1, 2.5, -0.5) < 0, "widest gap is the middle, centred at 0.75")
	end)
end)
