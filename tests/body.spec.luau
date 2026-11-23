--!strict
-- Ported one to one from the web repo's src/sim/body.test.ts.
local T = require("./t")
local Sim = require("../src/shared/Sim")
local Types = require("../src/shared/Types")

type BodyType = Types.BodyType
type HitResult = Types.HitResult
type Intent = Types.Intent
type PlayerState = Types.PlayerState
type ShuttleState = Types.ShuttleState
type Stats = Types.Stats

local chargeLevel, createPlayer, recoverBetweenPoints, setRandom, stepPlayer =
	Sim.chargeLevel, Sim.createPlayer, Sim.recoverBetweenPoints, Sim.setRandom, Sim.stepPlayer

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

local function stats(body: BodyType?, o: { [string]: any }?): Stats
	return merge({ gender = "male", body = body or "balanced", speed = 5, power = 5, recovery = 5, stamina = 5 }, o)
end

local idle: Intent = {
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
local farShuttle: ShuttleState = { pos = { x = 0, y = 3, z = -5 }, vel = { x = 0, y = 0, z = 0 } }
local DT = 1 / 120

local function spawn(body: BodyType?, o: { [string]: any }?): PlayerState
	return createPlayer(stats(body, o), "near", { x = 0, y = 0, z = 5 })
end

local function run(p: PlayerState, intent: { [string]: any }, seconds: number, shuttle: ShuttleState?): PlayerState
	local i = merge(idle, intent)
	local t = 0
	while t < seconds - 1e-9 do
		p = stepPlayer(p, i, shuttle or farShuttle, DT, 1).player
		t += DT
	end
	return p
end

local function step(p: PlayerState, intent: { [string]: any }, shuttle: ShuttleState?): { player: PlayerState, hit: HitResult? }
	return stepPlayer(p, merge(idle, intent), shuttle or farShuttle, DT, 1)
end

T.describe("stamina and fatigue", function()
	T.it("charging drains stamina", function()
		local p = run(spawn(), { charging = "clear", chargeTime = 0.5 }, 1)
		T.truthy(p.staminaNow < 0.97, "< 0.97")
		T.truthy(p.staminaNow > 0.8, "> 0.8")
	end)
	T.it("stamina regenerates slowly when not charging", function()
		local tired = merge(spawn(), { staminaNow = 0.3 })
		local p = run(tired, {}, 2)
		T.truthy(p.staminaNow > 0.3, "> 0.3")
		T.truthy(p.staminaNow < 0.45, "< 0.45")
	end)
	T.it("a high stamina stat drains less and regenerates faster", function()
		local lo = run(spawn("balanced", { stamina = 0 }), { charging = "clear", chargeTime = 0.5 }, 1)
		local hi = run(spawn("balanced", { stamina = 10 }), { charging = "clear", chargeTime = 0.5 }, 1)
		T.truthy(hi.staminaNow > lo.staminaNow, "hi > lo")
	end)
	T.it("low stamina lowers the maximum charge and the speed", function()
		local full = spawn()
		local empty = merge(spawn(), { staminaNow = 0 })
		T.eq(chargeLevel(full, 5), 1)
		T.truthy(chargeLevel(empty, 5) < 0.6, "empty charge < 0.6")
		local function sprint(p: PlayerState): number
			local v = run(p, { move = { x = 1, z = 0 } }, 0.8).vel
			return math.sqrt(v.x ^ 2 + v.z ^ 2)
		end
		T.truthy(
			sprint(merge(empty, { pos = { x = -3, y = 0, z = 5 } })) < sprint(merge(full, { pos = { x = -3, y = 0, z = 5 } })) * 0.9,
			"empty sprints slower"
		)
	end)
	T.it("fatigue builds over a long run and eases when standing still", function()
		local p = spawn()
		local t = 0
		while t < 40 do
			p = run(merge(p, { pos = { x = -2, y = 0, z = 5 } }), { move = { x = 1, z = 0 } }, 0.5)
			t += 0.5
		end
		T.truthy(p.fatigue > 0.1, "fatigue > 0.1")
		local rested = run(p, {}, 5)
		T.truthy(rested.fatigue < p.fatigue, "rested < p")
	end)
	T.it("recoverBetweenPoints restores part of stamina and fatigue and resets the stance", function()
		local p = recoverBetweenPoints(merge(spawn(), { staminaNow = 0.2, fatigue = 0.6, action = "down", getUpPressesLeft = 5 }), { x = 1, y = 0, z = 6 })
		T.truthy(p.staminaNow > 0.2, "stamina up")
		T.truthy(p.fatigue < 0.6, "fatigue down")
		T.eq(p.action, "idle")
		T.eq(p.pos.x, 1)
		T.eq(p.pos.y, 0)
		T.eq(p.pos.z, 6)
	end)
end)

T.describe("jump", function()
	local function peak(p: PlayerState, jumpCharge: number): { top: number, q: PlayerState }
		local q = step(p, { jumpRelease = true, jumpCharge = jumpCharge }).player
		local top = q.pos.y
		T.eq(q.action, "airborne")
		local i = 0
		while i < 240 and q.pos.y > 0 do
			q = step(q, {}).player
			top = math.max(top, q.pos.y)
			i += 1
		end
		return { top = top, q = q }
	end
	T.it("charge sets the height between 0.3 and 0.7 m, then you land", function()
		T.near(peak(spawn(), 0).top, 0.3, 0.05, "min jump")
		local full = peak(spawn(), 1)
		T.near(full.top, 0.7, 0.05, "max jump")
		T.eq(full.q.pos.y, 0)
		T.truthy(full.q.action ~= "airborne", "landed")
	end)
	T.it("body and power change the height", function()
		local base = peak(spawn(), 1).top
		T.truthy(peak(spawn("short"), 1).top > base, "short higher")
		T.truthy(peak(spawn("tall"), 1).top < base, "tall lower")
		T.truthy(peak(spawn("balanced", { power = 10 }), 1).top > base, "power higher")
	end)
	T.it("jumping lifts the racket head and costs stamina", function()
		local ground = spawn().racketHead.y
		local p = step(spawn(), { jumpRelease = true, jumpCharge = 1 }).player
		p = run(p, {}, 0.15)
		T.truthy(p.racketHead.y > ground + 0.2, "head lifted")
		T.truthy(p.staminaNow < 1, "stamina spent")
	end)
	T.it("cannot jump again in the air", function()
		local p = run(step(spawn(), { jumpRelease = true, jumpCharge = 0 }).player, {}, 0.05)
		local v = p.vel.y
		T.truthy(step(p, { jumpRelease = true, jumpCharge = 1 }).player.vel.y < v, "no second jump")
	end)
end)

T.describe("dive and get up", function()
	local function dive(p: PlayerState, intent: { [string]: any }?, shuttle: ShuttleState?): PlayerState
		local it = intent or {}
		local sh = shuttle or farShuttle
		local q = step(p, merge(it, { dive = true }), sh).player
		T.eq(q.action, "diving")
		while q.action == "diving" do
			q = step(q, merge(it, {}), sh).player
		end
		return q
	end
	T.it("lunges about 1.8 m in the move direction, then you are down", function()
		local start = merge(spawn(), { pos = { x = -1, y = 0, z = 5 } })
		local q = dive(start, { move = { x = 1, z = 0 } })
		T.truthy(q.pos.x - -1 > 1.7, "> 1.7")
		T.truthy(q.pos.x - -1 < 1.9, "< 1.9")
		T.eq(q.action, "down")
	end)
	T.it("without move input it lunges toward the shuttle", function()
		local shuttle: ShuttleState = { pos = { x = 2, y = 0.4, z = 5 }, vel = { x = 0, y = 0, z = 0 } }
		local q = dive(merge(spawn(), { pos = { x = 0, y = 0, z = 5 } }), {}, shuttle)
		T.truthy(q.pos.x > 1.5, "x > 1.5")
	end)
	T.it("a dive costs stamina and is ignored with no stamina", function()
		T.truthy(step(spawn(), { dive = true }).player.staminaNow < 0.95, "costs stamina")
		T.truthy(step(merge(spawn(), { staminaNow = 0 }), { dive = true }).player.action ~= "diving", "ignored at 0 stamina")
	end)
	T.it("gives one chance to lift the shuttle back, as a clear", function()
		setRandom(function()
			return 0.5
		end)
		local low: ShuttleState = { pos = { x = 1.2, y = 0.3, z = 4.6 }, vel = { x = 0, y = 0, z = 0 } }
		local p = step(spawn(), { dive = true, move = { x = 1, z = 0 } }, low).player
		local first: HitResult? = nil
		local i = 0
		while i < 30 and not first do
			local r = step(p, { move = { x = 1, z = 0 }, basicSwing = if i == 0 then "forehand" else nil, racket = { x = 1, y = -1 } }, low)
			p = r.player
			first = r.hit
			i += 1
		end
		T.eq(if first then first.shot else nil, "clear")
		T.eq(if first then first.perfect else nil, false)
		-- the lift is used up: a second swing during the same dive does nothing
		local second: HitResult? = nil
		local j = 0
		while j < 30 and p.action == "diving" do
			local r = step(p, { move = { x = 1, z = 0 }, basicSwing = "forehand", racket = { x = 1, y = -1 } }, low)
			p = r.player
			second = second or r.hit
			j += 1
		end
		T.eq(second, nil)
	end)
	T.it("get-up presses depend on recovery: max(4, round(12 - 0.8 * recovery))", function()
		local function downFor(recovery: number): number
			return dive(spawn("balanced", { recovery = recovery })).getUpPressesLeft
		end
		T.eq(downFor(0), 12)
		T.eq(downFor(5), 8)
		T.eq(downFor(10), 4)
	end)
	T.it("each dive press while down counts, and at 0 you get up", function()
		local p = dive(spawn("balanced", { recovery = 10 }))
		T.eq(p.getUpPressesLeft, 4)
		for n = 3, 0, -1 do
			p = step(p, { dive = true }).player
			T.eq(p.getUpPressesLeft, n)
			T.eq(p.action, if n == 0 then "idle" else "down")
		end
	end)
	T.it("while down you cannot move or swing", function()
		local p = dive(spawn())
		local q = run(p, { move = { x = 1, z = 0 }, basicSwing = "forehand" }, 0.3, { pos = { x = p.racketHead.x, y = p.racketHead.y, z = p.racketHead.z }, vel = { x = 0, y = 0, z = 0 } })
		T.eq(q.pos.x, p.pos.x)
		T.eq(q.pos.y, p.pos.y)
		T.eq(q.pos.z, p.pos.z)
		T.eq(q.action, "down")
	end)
end)
