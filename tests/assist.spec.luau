--!strict
-- Ported one to one from the web repo's src/sim/assist.test.ts.
local T = require("./t")
local Assist = require("../src/shared/Assist")
local Physics = require("../src/shared/Physics")
local Sim = require("../src/shared/Sim")
local Types = require("../src/shared/Types")

type Intent = Types.Intent
type ShuttleState = Types.ShuttleState
type Stats = Types.Stats
type Vec3 = Types.Vec3

local aimReach, aimView, applyAssist, autoRacket, moveToward, racketFromAim, racketInputFor, reachCentre =
	Assist.aimReach, Assist.aimView, Assist.applyAssist, Assist.autoRacket, Assist.moveToward, Assist.racketFromAim, Assist.racketInputFor, Assist.reachCentre
local createPlayer, racketHeadFor, stepPlayer = Sim.createPlayer, Sim.racketHeadFor, Sim.stepPlayer
local predictLanding, stepShuttle = Physics.predictLanding, Physics.stepShuttle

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

local stats: Stats = { gender = "male", body = "balanced", speed = 5, power = 5, recovery = 5, stamina = 5 }
local function intent(o: { [string]: any }?): Intent
	return merge({
		move = { x = 0, z = 0 },
		racket = { x = 0, y = 0 },
		racketVel = { x = 0.7, y = 0 },
		charging = nil,
		chargeTime = 0,
		release = nil,
		basicSwing = nil,
		jumpCharge = 0,
		jumpRelease = false,
		dive = false,
		netShot = false,
	}, o)
end
local function dist(a: Vec3, b: Vec3): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)
end
local function landingOf(s: ShuttleState): Vec3
	local l = predictLanding(s)
	if l == nil then
		error("expected a landing", 2)
	end
	return l
end
-- a clear coming from the far end, landing in the near half
local incoming: ShuttleState = { pos = { x = 0.5, y = 2.6, z = -2 }, vel = { x = 0.5, y = 4, z = 14 } }

T.describe("aimView", function()
	T.it("reports forehand/backhand from the racket side, for both players", function()
		for _, side in { "near", "far" } do
			local p = createPlayer(stats, side :: Types.Side, { x = 0, y = 0, z = if side == "near" then 3.5 else -3.5 })
			T.eq(aimView(merge(p, { racketHead = racketHeadFor(p, 0.8, 0, false, false) }), incoming, 0).side, "forehand")
			T.eq(aimView(merge(p, { racketHead = racketHeadFor(p, -0.8, 0, false, false) }), incoming, 0).side, "backhand")
		end
	end)

	T.it("marks the live shuttle while it heads toward the player, and onTarget when the racket can reach it now", function()
		local p = createPlayer(stats, "near", { x = 0, y = 0, z = 3.5 })
		local away = aimView(p, { pos = incoming.pos, vel = merge(incoming.vel, { z = -14 }) }, 0.7) -- the player's own shot leaving
		T.eq(away.target, nil)
		T.eq(away.onTarget, false)
		T.eq(aimView(p, { pos = incoming.pos, vel = { x = 0, y = 0, z = 0 } }, 0.7).target, nil, "held for a serve")
		T.eq(aimView(p, incoming, 0.7).target, incoming.pos, "where the shuttle is right now")
		T.eq(aimView(p, incoming, 0.7).onTarget, false, "still across the net")
		local atRacket: ShuttleState = { pos = merge(p.racketHead, { y = p.racketHead.y + 0.2 }), vel = { x = 0, y = -2, z = 3 } }
		T.eq(aimView(p, atRacket, 0).onTarget, true)
		local offRacket: ShuttleState = { pos = merge(atRacket.pos, { x = atRacket.pos.x + 1.5 }), vel = atRacket.vel }
		T.eq(aimView(p, offRacket, 0).onTarget, false)
	end)
end)

T.describe("assist", function()
	T.it("racketInputFor round-trips to within 5 cm for reachable targets", function()
		for _, body in { "tall", "balanced", "short" } do
			for _, side in { "near", "far" } do
				local p = createPlayer(merge(stats, { body = body }), side :: Types.Side, { x = 0.4, y = 0, z = if side == "near" then 3.5 else -3.5 })
				for _, rx in { -0.8, 0, 0.6 } do
					for _, ry in { -0.7, 0, 0.9 } do
						local target = racketHeadFor(p, rx, ry, false, false)
						local r = racketInputFor(p, target)
						T.truthy(dist(racketHeadFor(p, r.x, r.y, false, false), target) < 0.05, "round trip within 5 cm")
					end
				end
			end
		end
	end)

	T.it("autoRacket plus a swing hits a scripted incoming shot at assist 0.7", function()
		local p = createPlayer(stats, "near", { x = 0.2, y = 0, z = 3.5 })
		local s = incoming
		local hit = false
		local t = 0
		while t < 3 and not hit do
			local close = dist(p.racketHead, s.pos) < 1.2
			local out = stepPlayer(p, intent({ racket = autoRacket(p, s), basicSwing = if close then "forehand" else nil }), s, 1 / 120, 0.7)
			p = out.player
			hit = out.hit ~= nil
			s = stepShuttle(s, 1 / 120).state
			t += 1 / 120
		end
		T.eq(hit, true)
	end)

	T.it("timing mode ignores WASD and moves toward the landing spot", function()
		local p = createPlayer(stats, "near", { x = -1, y = 0, z = 3.5 })
		local landing = landingOf(incoming)
		local out = applyAssist(intent({ move = { x = -1, z = 0 } }), p, incoming, "timing")
		T.eq(sign(out.move.x), sign(landing.x - p.pos.x))
		local expected = moveToward(p, landing, 1)
		T.eq(out.move.x, expected.x)
		T.eq(out.move.z, expected.z)
	end)

	T.it("easy mode pulls toward the landing spot and keeps WASD", function()
		local p = createPlayer(stats, "near", { x = -1, y = 0, z = 3.5 })
		local landing = landingOf(incoming)
		local still = applyAssist(intent(), p, incoming, "easy")
		T.eq(sign(still.move.x), sign(landing.x - p.pos.x))
		local keyed = applyAssist(intent({ move = { x = 0, z = 1 } }), p, incoming, "easy")
		T.truthy(keyed.move.z > still.move.z, "keyed.z > still.z")
		T.eq(keyed.racketVel.x, 0.7)
		T.eq(keyed.racketVel.y, 0)
	end)

	T.it("normal automates only the racket; pro leaves the intent unchanged", function()
		local p = createPlayer(stats, "near", { x = 0, y = 0, z = 3.5 })
		local i = intent({ move = { x = 1, z = 0 }, racket = { x = 0.3, y = 0.3 } })
		T.eq(applyAssist(i, p, incoming, "pro"), i, "pro returns the same intent")
		local n = applyAssist(i, p, incoming, "normal")
		T.eq(n.move.x, i.move.x)
		T.eq(n.move.z, i.move.z)
		local auto = autoRacket(p, incoming)
		T.eq(n.racket.x, auto.x)
		T.eq(n.racket.y, auto.y)
	end)

	T.it("intercept returns nil when shuttle moves away, and point + time when incoming", function()
		local p = createPlayer(stats, "near", { x = 0, y = 0, z = 3.5 })
		T.eq(Assist.intercept(p, { pos = incoming.pos, vel = { x = 0, y = 0, z = -10 } }), nil)
		T.eq(Assist.intercept(p, { pos = incoming.pos, vel = { x = 0, y = 0, z = 0 } }), nil)
		local ic = Assist.intercept(p, incoming)
		T.truthy(ic ~= nil, "expected intercept for incoming shuttle")
		local hit = ic :: Assist.Intercept
		T.truthy(hit.time > 0, `expected positive time, got {hit.time}`)
		T.near(hit.pos.z, p.pos.z - 0.5, 1e-4, "crosses near racket plane")
		-- already at/past the racket plane: time is 0
		local past = Assist.intercept(p, { pos = { x = 0, y = 1.5, z = p.pos.z - 0.4 }, vel = { x = 0, y = -1, z = 8 } })
		T.truthy(past ~= nil)
		T.eq((past :: Assist.Intercept).time, 0)
	end)
end)

T.describe("racketFromAim", function()
	local p = createPlayer(stats, "near", { x = 0, y = 0, z = 3.5 })
	local c = reachCentre(p)
	local down = { x = 0, y = 0, z = -1 }

	T.it("a ray whose closest point is inside reach gives racketInputFor at that point", function()
		local point = { x = 0.5, y = c.y + 0.4, z = c.z } -- ray runs along -z through this point
		local r = racketFromAim(p, { x = 0.5, y = c.y + 0.4, z = 6 }, down)
		local expected = racketInputFor(p, point)
		T.eq(r.x, expected.x)
		T.eq(r.y, expected.y)
	end)

	T.it("aiming right gives x > 0, left x < 0, up y > 0, down y < 0 for a near-side player", function()
		T.truthy(racketFromAim(p, { x = 0.7, y = c.y, z = 6 }, down).x > 0, "right")
		T.truthy(racketFromAim(p, { x = -0.7, y = c.y, z = 6 }, down).x < 0, "left")
		T.truthy(racketFromAim(p, { x = 0, y = c.y + 0.7, z = 6 }, down).y > 0, "up")
		T.truthy(racketFromAim(p, { x = 0, y = c.y - 0.7, z = 6 }, down).y < 0, "down")
	end)

	T.it("a far-away aim is pulled back to the reach distance", function()
		local r = racketFromAim(p, { x = 10, y = c.y, z = 6 }, down)
		local expected = racketInputFor(p, { x = c.x + aimReach(p), y = c.y, z = c.z })
		T.eq(r.x, expected.x)
		T.eq(r.y, expected.y)
	end)

	T.it("works for the far side too (own right = world -x)", function()
		local f = createPlayer(stats, "far", { x = 0, y = 0, z = -3.5 })
		local fc = reachCentre(f)
		T.truthy(racketFromAim(f, { x = -0.7, y = fc.y, z = -6 }, { x = 0, y = 0, z = 1 }).x > 0, "far right")
	end)
end)
