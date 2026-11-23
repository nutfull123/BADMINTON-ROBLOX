--!strict
-- Ported one to one from the web repo's src/game/rally.test.ts. Slots are 1-based, so the web's `1 - slot`
-- (the partner) is `3 - slot` here and the slot lists [0, 1] are { 1, 2 }.
local T = require("./t")
local Bot = require("../src/shared/Bot")
local Physics = require("../src/shared/Physics")
local Rally = require("../src/shared/Rally")
local Rules = require("../src/shared/Rules")
local Shots = require("../src/shared/Shots")
local Sim = require("../src/shared/Sim")
local Types = require("../src/shared/Types")

type Intent = Types.Intent
type PlayerState = Types.PlayerState
type Side = Types.Side
type Slot = Types.Slot
type Stats = Types.Stats
type Rally = Rally.Rally
type Players = { near: { PlayerState }, far: { PlayerState } }

local FORMAT_3X15, awardRally, createMatch, receiverSlot, serverSlot =
	Rules.FORMAT_3X15, Rules.awardRally, Rules.createMatch, Rules.receiverSlot, Rules.serverSlot
local createPlayer, setRandom = Sim.createPlayer, Sim.setRandom
local botIntent, createBot = Bot.botIntent, Bot.createBot
local serviceBox = Physics.serviceBox
local STEP, aimServe, botContext, judgeFloor, runRally, serveSpots, startRally, stepRally =
	Rally.STEP, Rally.aimServe, Rally.botContext, Rally.judgeFloor, Rally.runRally, Rally.serveSpots, Rally.startRally, Rally.stepRally

local stats: Stats = { gender = "male", body = "balanced", speed = 5, power = 5, recovery = 5, stamina = 5 }

local function idle(): Intent
	return {
		move = { x = 0, z = 0 },
		racket = { x = 0, y = 0 },
		racketVel = { x = 0, y = 0 },
		charging = nil,
		chargeTime = 0,
		release = nil,
		basicSwing = nil,
		jumpCharge = 0,
		jumpRelease = false,
		dive = false,
		netShot = false,
	}
end
local function idleWith(over: { [string]: any }): Intent
	local i: any = idle()
	for k, v in over do
		i[k] = v
	end
	return i
end

local function team(side: Side, n: number): { PlayerState }
	local out = {}
	for i = 1, n do
		table.insert(out, createPlayer(stats, side, { x = 0, y = 0, z = (if side == "near" then 1 else -1) * 3.5 }, i))
	end
	return out
end
local function singles(): Players
	return { near = team("near", 1), far = team("far", 1) }
end
local function doubles(): Players
	return { near = team("near", 2), far = team("far", 2) }
end
local function doublesMatch()
	return createMatch(FORMAT_3X15, "near", true)
end

-- Repeatable but varied randomness (LCG): a constant 0.5 makes bots never miss, so four of them can rally forever.
local function seeded(seed: number): () -> number
	return function()
		seed = (seed * 1664525 + 1013904223) % 4294967296
		return seed / 4294967296
	end
end

-- the same intent for every player of both sides
local function all(r: Rally, i: Intent): { near: { Intent }, far: { Intent } }
	local near, far = {}, {}
	for _ in r.players.near do
		table.insert(near, i)
	end
	for _ in r.players.far do
		table.insert(far, i)
	end
	return { near = near, far = far }
end

-- a human-like serve: hold the short serve for 0.3 s, then release
local function scriptedServe(t: number, p: PlayerState): Intent
	local i = idle()
	if t < 0.3 then
		i.charging = "serveShort"
		i.chargeTime = t
	elseif t < 0.3 + STEP * 1.5 then
		i.release = "serveShort"
		i.chargeTime = 0.3
	end
	return aimServe(i, p)
end

type Who = { side: Side, slot: Slot }

-- Doubles rally already in `stage`, with the shuttle resting at `who`'s racket so a swing hits it.
local function setUpHit(stage: "serveFlight" | "rally", lastHitter: Side, who: Who): Rally
	local r = startRally(doublesMatch(), doubles())
	r.stage = stage
	r.lastHitter = lastHitter
	local p = r.players[who.side][who.slot]
	r.shuttle = { pos = table.clone(p.racketHead), vel = { x = 0, y = 0, z = 0 } }
	return r
end
local function swingAt(r: Rally, who: Who, framesArg: number?)
	local frames = framesArg or 120
	local other: Side = if who.side == "near" then "far" else "near"
	local k = 0
	while k < frames and not r.result and r.lastHitter == other and r.stage ~= "rally" do
		local intents = all(r, idle())
		intents[who.side][who.slot] = idleWith({ basicSwing = if k == 0 then "forehand" else nil })
		stepRally(r, intents, STEP, 1)
		k += 1
	end
end

local function sign(n: number): number
	return if n > 0 then 1 elseif n < 0 then -1 else 0
end
local function sameResult(a: Rally.RallyResult?, winner: Side, reason: Rally.RallyReason, label: string?)
	T.truthy(a ~= nil, label or "result")
	local x = a :: Rally.RallyResult
	T.eq(x.winner, winner, (label or "result") .. " winner")
	T.eq(x.reason, reason, (label or "result") .. " reason")
end

T.describe("judgeFloor", function()
	T.it("in on the opponent side wins for the hitter, out or own side loses", function()
		sameResult(judgeFloor({ x = 0, y = 0, z = -3 }, "near", false, "right"), "near", "in")
		sameResult(judgeFloor({ x = 3, y = 0, z = -3 }, "near", false, "right"), "far", "out")
		sameResult(judgeFloor({ x = 0, y = 0, z = 3 }, "near", false, "right"), "far", "out")
	end)
	T.it("a serve must land in the diagonal service box", function()
		sameResult(judgeFloor({ x = -1, y = 0, z = -4 }, "near", true, "right"), "near", "in")
		sameResult(judgeFloor({ x = 1, y = 0, z = -4 }, "near", true, "right"), "far", "serve-fault")
		sameResult(judgeFloor({ x = -1, y = 0, z = -1 }, "near", true, "right"), "far", "serve-fault")
	end)
	T.it("doubles rally uses the doubles width", function()
		sameResult(judgeFloor({ x = 2.9, y = 0, z = -3 }, "near", false, "right", true), "near", "in")
		sameResult(judgeFloor({ x = 2.9, y = 0, z = -3 }, "near", false, "right", false), "far", "out")
		sameResult(judgeFloor({ x = 3.2, y = 0, z = -3 }, "near", false, "right", true), "far", "out")
	end)
	T.it("a doubles serve 2.9 m wide is in; one past the doubles long service line is a fault", function()
		sameResult(judgeFloor({ x = -2.9, y = 0, z = -4 }, "near", true, "right", true), "near", "in")
		sameResult(judgeFloor({ x = -2.9, y = 0, z = -4 }, "near", true, "right", false), "far", "serve-fault")
		sameResult(judgeFloor({ x = -1, y = 0, z = -6.2 }, "near", true, "right", true), "far", "serve-fault")
		sameResult(judgeFloor({ x = -1, y = 0, z = -6.2 }, "near", true, "right", false), "near", "in")
	end)
end)

T.describe("runRally", function()
	T.it("a diagonal serve the receiver never touches scores for the server", function()
		setRandom(function()
			return 0.5
		end)
		local out = runRally({
			match = createMatch(FORMAT_3X15, "near"),
			players = singles(),
			intent = function(side, _slot, r, t)
				return if side == "near" then scriptedServe(t, r.players.near[1]) else idle()
			end,
		})
		sameResult(out.result, "near", "in")
		setRandom(Shots.defaultRandom)
	end)

	T.it("places the server and receiver in the diagonal courts", function()
		local r = startRally(awardRally(createMatch(FORMAT_3X15, "near"), "near"), singles())
		T.eq(r.court, "left")
		T.truthy(r.players.near[1].pos.x < 0, "server x < 0")
		T.truthy(r.players.far[1].pos.x > 0, "receiver x > 0")
		T.truthy(serveSpots("far", "right").server.x < 0, "far right server x < 0")
	end)

	T.it("during the serve both players stay inside their own service court, off the lines", function()
		local r = startRally(createMatch(FORMAT_3X15, "near"), singles()) -- near serves from the right (+x)
		local function walk(x: number, z: number): Intent
			return idleWith({ move = { x = x, z = z } })
		end
		-- the server walks hard toward the left court and the net; the receiver walks toward the far left court and back
		for _ = 1, 360 do
			stepRally(r, { near = { walk(-1, -1) }, far = { walk(1, -1) } }, STEP, 0.7)
		end
		T.eq(r.stage, "serve")
		local nb, fb = serviceBox("near", "right"), serviceBox("far", "right")
		T.truthy(r.players.near[1].pos.x > nb.xMin, "near x")
		T.truthy(r.players.near[1].pos.z > nb.zMin, "near z")
		T.truthy(r.players.far[1].pos.x < fb.xMax, "far x")
		T.truthy(r.players.far[1].pos.z > fb.zMin, "far z")
	end)

	T.it("feet are stationary once the server starts the serve", function()
		local r = startRally(createMatch(FORMAT_3X15, "near"), singles())
		local nearAt, farAt = table.clone(r.players.near[1].pos), table.clone(r.players.far[1].pos)
		local charge = idleWith({ move = { x = 1, z = 1 }, charging = "serveShort", chargeTime = 0.2 })
		for _ = 1, 60 do
			stepRally(r, { near = { charge }, far = { idleWith({ move = { x = -1, z = 1 } }) } }, STEP, 0.7)
		end
		T.near(r.players.near[1].pos.x, nearAt.x, 5e-7, "near x")
		T.near(r.players.near[1].pos.z, nearAt.z, 5e-7, "near z")
		T.near(r.players.far[1].pos.x, farAt.x, 5e-7, "far x")
		T.near(r.players.far[1].pos.z, farAt.z, 5e-7, "far z")
	end)

	T.it("a full rally against the bot ends with a point", function()
		setRandom(function()
			return 0.5
		end)
		local bot = createBot("medium", function()
			return 0.5
		end)
		local match = createMatch(FORMAT_3X15, "near")
		local out = runRally({
			match = match,
			players = singles(),
			intent = function(side, slot, r, t)
				return if side == "near"
					then scriptedServe(t, r.players.near[1])
					else botIntent(bot, r.players.far[slot], botContext(r, "far", slot), r.shuttle, STEP)
			end,
		})
		T.truthy(out.result ~= nil, "result")
		match = awardRally(match, (out.result :: Rally.RallyResult).winner)
		T.eq(match.score.near + match.score.far, 1)
		setRandom(Shots.defaultRandom)
	end)
end)

T.describe("doubles", function()
	T.it("startRally puts server and receiver in the doubles boxes and partners behind in their own half", function()
		local m = doublesMatch()
		local winners: { Side } = { "near", "far", "far", "near" }
		for _, winner: Side in winners do -- walks through different slots and courts
			local r = startRally(m, doubles())
			T.eq(r.doubles, true)
			T.eq(r.serverSlot, serverSlot(m))
			T.eq(r.receiverSlot, receiverSlot(m))
			local recvSide: Side = if m.server == "near" then "far" else "near"
			local server, receiver = r.players[m.server][r.serverSlot], r.players[recvSide][r.receiverSlot]
			local function inBox(p: PlayerState): boolean
				local b = serviceBox(p.side, m.serviceCourt, true)
				return p.pos.x > b.xMin and p.pos.x < b.xMax and p.pos.z > b.zMin and p.pos.z < b.zMax
			end
			T.eq(inBox(server), true, "server in box")
			T.eq(inBox(receiver), true, "receiver in box")
			T.truthy(math.abs(server.pos.z) < 3, "near the short service line")
			local sides: { Side } = { "near", "far" }
			for _, side: Side in sides do
				local a, b = r.players[side][1], r.players[side][2]
				local sgn = if side == "near" then 1 else -1
				local front = if side == m.server then server else receiver
				local back = if a == front then b else a
				T.truthy(back.slot ~= front.slot, "different slots")
				T.eq(sign(back.pos.x), -sign(front.pos.x), "other half of its own court")
				T.truthy(sgn * back.pos.z > sgn * front.pos.z, "behind its teammate")
				T.truthy(sgn * back.pos.z < 6.7, "inside its own half")
				T.truthy(math.abs(back.pos.x) < 3.05, "inside the width")
			end
			m = awardRally(m, winner)
		end
	end)

	T.it("during the serve the server and receiver stay in their doubles boxes, partners roam their half", function()
		local r = startRally(doublesMatch(), doubles())
		local partnerBefore = table.clone(r.players.far[3 - r.receiverSlot].pos)
		local intents = all(r, idleWith({ move = { x = -1, z = -1 } })) -- everyone walks toward the left and the net
		for _ = 1, 600 do
			stepRally(r, intents, STEP, 0.7)
		end
		T.eq(r.stage, "serve")
		local nb, fb = serviceBox("near", "right", true), serviceBox("far", "right", true)
		local s, rc = r.players.near[r.serverSlot].pos, r.players.far[r.receiverSlot].pos
		T.truthy(s.x > nb.xMin, "server x")
		T.truthy(s.z > nb.zMin, "server z")
		T.truthy(rc.z < fb.zMax, "receiver z")
		T.truthy(rc.x > fb.xMin, "receiver x")
		-- partners are not boxed in: they moved, but never across the net
		local partner = r.players.far[3 - r.receiverSlot].pos
		T.truthy(math.sqrt((partner.x - partnerBefore.x) ^ 2 + (partner.z - partnerBefore.z) ^ 2) > 1, "partner moved")
		T.truthy(partner.z < 0, "far partner stays on its side")
		T.truthy(r.players.near[3 - r.serverSlot].pos.z > 0, "near partner stays on its side")
	end)

	T.it("feet of server and receiver freeze once the serve starts, partners keep moving", function()
		local r = startRally(doublesMatch(), doubles())
		local function at(side: Side, slot: Slot)
			return table.clone(r.players[side][slot].pos)
		end
		local s0, rc0, p0 = at("near", r.serverSlot), at("far", r.receiverSlot), at("far", 3 - r.receiverSlot)
		local charge = idleWith({ move = { x = 1, z = 1 }, charging = "serveShort", chargeTime = 0.2 })
		local intents = all(r, idleWith({ move = { x = 1, z = 1 } }))
		intents.near[r.serverSlot] = charge
		for _ = 1, 60 do
			stepRally(r, intents, STEP, 0.7)
		end
		T.near(r.players.near[r.serverSlot].pos.x, s0.x, 5e-7, "server x")
		T.near(r.players.near[r.serverSlot].pos.z, s0.z, 5e-7, "server z")
		T.near(r.players.far[r.receiverSlot].pos.x, rc0.x, 5e-7, "receiver x")
		T.near(r.players.far[r.receiverSlot].pos.z, rc0.z, 5e-7, "receiver z")
		T.truthy(math.abs(r.players.far[3 - r.receiverSlot].pos.x - p0.x) >= 0.005, "partner keeps moving")
	end)

	T.it("the designated receiver may return the serve", function()
		local who: Who = { side = "far", slot = doublesMatch().rightCourt.far }
		local r = setUpHit("serveFlight", "near", who)
		T.eq(r.receiverSlot, who.slot)
		swingAt(r, who)
		T.eq(r.result, nil)
		T.eq(r.stage, "rally")
		T.eq(r.lastHitter, "far")
	end)

	T.it("the receiver's partner hitting the serve is a fault: the serving side gets the point", function()
		local who: Who = { side = "far", slot = 3 - doublesMatch().rightCourt.far }
		local r = setUpHit("serveFlight", "near", who)
		T.truthy(r.receiverSlot ~= who.slot, "not the designated receiver")
		swingAt(r, who)
		sameResult(r.result, "near", "fault")
	end)

	T.it("after the return either partner may hit, but the same side twice in a row is a fault", function()
		local rightSlot = doublesMatch().rightCourt.near
		-- far hit last, so either near partner may play it
		for _, slot: Slot in { 1, 2 } do
			local r = setUpHit("rally", "far", { side = "near", slot = slot })
			local intents = all(r, idle())
			intents.near[slot] = idleWith({ basicSwing = "forehand" })
			stepRally(r, intents, STEP, 1)
			local k = 0
			while k < 60 and r.lastHitter == "far" and not r.result do
				stepRally(r, all(r, idle()), STEP, 1)
				k += 1
			end
			T.eq(r.result, nil)
			T.eq(r.lastHitter, "near")
		end
		-- near hit last: the partner (or the same player) hitting again is a double hit
		local r = setUpHit("rally", "near", { side = "near", slot = 3 - rightSlot })
		local intents = all(r, idle())
		intents.near[3 - rightSlot] = idleWith({ basicSwing = "forehand" })
		stepRally(r, intents, STEP, 1)
		local k = 0
		while k < 60 and not r.result do
			stepRally(r, all(r, idle()), STEP, 1)
			k += 1
		end
		sameResult(r.result, "far", "fault")
	end)

	T.it("a long doubles serve lands in the doubles service box, not past the doubles long service line", function()
		local function longServe(t: number, p: PlayerState): Intent
			local i = idle()
			if t < 0.6 then
				i.charging = "serveLong"
				i.chargeTime = t
			elseif t < 0.6 + STEP * 1.5 then
				i.release = "serveLong"
				i.chargeTime = 0.6
			end
			return aimServe(i, p)
		end
		for _, v in { 0, 0.5, 0.999 } do
			setRandom(function()
				return v
			end)
			local out = runRally({
				match = doublesMatch(),
				players = doubles(),
				intent = function(side, slot, rr, t)
					return if side == "near" and slot == rr.serverSlot then longServe(t, rr.players.near[slot]) else idle()
				end,
			})
			sameResult(out.result, "near", "in", `random {v}`)
		end
		setRandom(Shots.defaultRandom)
	end)

	T.it("a short doubles serve lands in the doubles service box", function()
		setRandom(function()
			return 0.5
		end)
		local out = runRally({
			match = doublesMatch(),
			players = doubles(),
			intent = function(side, slot, r, t)
				return if side == "near" and slot == r.serverSlot then scriptedServe(t, r.players.near[slot]) else idle()
			end,
		})
		sameResult(out.result, "near", "in")
		setRandom(Shots.defaultRandom)
	end)

	local function fourBots()
		return {
			near = { createBot("medium", seeded(2)), createBot("medium", seeded(3)) },
			far = { createBot("medium", seeded(4)), createBot("medium", seeded(5)) },
		}
	end

	T.it("a rally with four bots ends with a point", function()
		setRandom(seeded(1))
		local bots = fourBots()
		local out = runRally({
			match = doublesMatch(),
			players = doubles(),
			maxSeconds = 90,
			intent = function(side, slot, r)
				return botIntent(bots[side][slot], r.players[side][slot], botContext(r, side, slot), r.shuttle, STEP)
			end,
		})
		T.truthy(out.result ~= nil, "result")
		setRandom(Shots.defaultRandom)
	end)

	T.it("four bots play ten points in a row, carrying the players from rally to rally", function()
		setRandom(seeded(1))
		local bots = fourBots()
		local match = doublesMatch()
		local players = doubles()
		for n = 1, 10 do
			local out = runRally({
				match = match,
				players = players,
				maxSeconds = 90,
				intent = function(side, slot, r)
					return botIntent(bots[side][slot], r.players[side][slot], botContext(r, side, slot), r.shuttle, STEP)
				end,
			})
			T.truthy(out.result ~= nil, `rally {n} result`)
			T.eq(out.rally.serverSlot, serverSlot(match))
			match = awardRally(match, (out.result :: Rally.RallyResult).winner)
			T.eq(match.score.near + match.score.far, n)
			players = out.rally.players
			T.eq(players.near[1].slot, 1)
			T.eq(players.near[2].slot, 2)
		end
		setRandom(Shots.defaultRandom)
	end)

	-- Not in the web tests: the optional lag-compensation view judges the swing against the shuttle the player saw.
	T.it("a seen shuttle view lets a swing hit where the real shuttle no longer is", function()
		local who: Who = { side = "near", slot = 1 }
		local r = setUpHit("rally", "far", who)
		local seenShuttle = r.shuttle
		r.shuttle = { pos = { x = 0, y = 5, z = -4 }, vel = { x = 0, y = 0, z = 0 } } -- far out of reach now
		local view = { shuttle = seenShuttle, ticks = 0 }
		local function seen(side: Side, slot: Slot)
			return if side == "near" and slot == 1 then view else nil
		end
		local intents = all(r, idle())
		intents.near[1] = idleWith({ basicSwing = "forehand" })
		stepRally(r, intents, STEP, 1, seen)
		local k = 0
		while k < 60 and r.lastHitter == "far" and not r.result do
			stepRally(r, all(r, idle()), STEP, 1, seen)
			k += 1
		end
		T.eq(r.lastHitter, "near")
		T.eq(r.result, nil)
	end)

	T.it("botContext names the partner, the opponents, the server and the designated receiver", function()
		local r = startRally(doublesMatch(), doubles())
		local c = botContext(r, "far", r.receiverSlot)
		T.eq(c.receiving, true)
		T.eq(c.serving, false)
		T.truthy(c.partner == r.players.far[3 - r.receiverSlot], "partner")
		T.truthy(c.opponents == r.players.near, "opponents")
		T.eq(botContext(r, "far", 3 - r.receiverSlot).receiving, false)
		T.eq(botContext(r, "near", r.serverSlot).serving, true)
		T.eq(botContext(r, "near", 3 - r.serverSlot).serving, false)
		local s = startRally(createMatch(FORMAT_3X15, "near"), singles())
		local sc = botContext(s, "far", 1)
		T.eq(sc.partner, nil)
		T.eq(sc.serving, false)
		T.eq(sc.receiving, true)
	end)
end)
