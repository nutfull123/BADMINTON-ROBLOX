--!strict
-- Ported one to one from the web repo's src/sim/index.test.ts.
local T = require("./t")
local Sim = require("../src/shared/Sim")
local Types = require("../src/shared/Types")

type Intent = Types.Intent
type PlayerState = Types.PlayerState
type ShuttleState = Types.ShuttleState
type Stats = Types.Stats
type BodyType = Types.BodyType

local STAT_BUDGET, createPlayer, stepPlayer, validateStats = Sim.STAT_BUDGET, Sim.createPlayer, Sim.stepPlayer, Sim.validateStats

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

-- Run `seconds` of the same intent; returns the final player.
local function run(p: PlayerState, intent: { [string]: any }, seconds: number, shuttle: ShuttleState?, assist: number?): PlayerState
	local i = merge(idle, intent)
	local t = 0
	while t < seconds - 1e-9 do
		p = stepPlayer(p, i, shuttle or farShuttle, DT, assist or 1).player
		t += DT
	end
	return p
end

local function spawn(body: BodyType, o: { [string]: any }?): PlayerState
	return createPlayer(stats(body, o), "near", { x = -3, y = 0, z = 5 })
end

local function hspeed(p: PlayerState): number
	return math.sqrt(p.vel.x ^ 2 + p.vel.z ^ 2)
end

T.describe("stats", function()
	T.it("budget is 20 and a spend within it is valid", function()
		T.eq(STAT_BUDGET, 20)
		T.eq(validateStats(stats("tall", { speed = 5, power = 5, recovery = 5, stamina = 5 })), nil)
		T.eq(validateStats(stats("short", { speed = 10, power = 10, recovery = 0, stamina = 0 })), nil)
	end)
	T.it("rejects overspend, out-of-range stats and an unknown body", function()
		local msg = validateStats(stats("tall", { speed = 6 }))
		T.truthy(msg ~= nil and string.find(msg, "20", 1, true) ~= nil, "message mentions 20")
		T.truthy(validateStats(stats("tall", { speed = 11, power = 0, recovery = 0, stamina = 0 })) ~= nil, "speed 11")
		T.truthy(validateStats(stats("tall", { speed = -1 })) ~= nil, "speed -1")
		T.truthy(validateStats(merge(stats(), { gender = "male", body = "giant" })) ~= nil, "unknown body")
	end)
	T.it("body fixes height", function()
		T.truthy(spawn("tall").racketHead.y > 0, "racketHead.y > 0")
	end)
end)

T.describe("racket plane", function()
	local function reach(body: BodyType, x: number, y: number)
		local p = run(spawn(body), { racket = { x = x, y = y } }, 0.05)
		return { x = p.racketHead.x - p.pos.x, y = p.racketHead.y, z = p.racketHead.z - p.pos.z }
	end
	T.it("tall reaches farther sideways than short", function()
		local t, s = reach("tall", 1, 0), reach("short", 1, 0)
		T.truthy(t.x - s.x > 0.2, "tall - short > 0.2")
	end)
	T.it("tall reaches higher than short", function()
		T.truthy(reach("tall", 0, 1).y - reach("short", 0, 1).y > 0.3, "tall - short > 0.3")
	end)
	T.it("forehand is +x for the near player and -x for the far player", function()
		local near = run(spawn("balanced"), { racket = { x = 1, y = 0 } }, 0.05)
		local far = run(createPlayer(stats(), "far", { x = 0, y = 0, z = -5 }), { racket = { x = 1, y = 0 } }, 0.05)
		T.truthy(near.racketHead.x - near.pos.x > 0.5, "near > 0.5")
		T.truthy(far.racketHead.x - far.pos.x < -0.5, "far < -0.5")
	end)
	T.it("the head is in front of the player, toward the net", function()
		T.truthy(reach("balanced", 0, 0).z < 0, "z < 0")
	end)
end)

T.describe("movement", function()
	T.it("short accelerates faster than tall", function()
		local t = run(spawn("tall"), { move = { x = 1, z = 0 } }, 0.1)
		local s = run(spawn("short"), { move = { x = 1, z = 0 } }, 0.1)
		T.truthy(hspeed(s) > hspeed(t) * 1.2, "short > tall * 1.2")
	end)
	T.it("top speed is about 4 m/s, scaled by the speed stat and body", function()
		local base = hspeed(run(spawn("balanced"), { move = { x = 1, z = 0 } }, 1.2))
		T.truthy(base > 3.8, "base > 3.8")
		T.truthy(base < 4.2, "base < 4.2")
		local fast = hspeed(run(spawn("balanced", { speed = 10 }), { move = { x = 1, z = 0 } }, 1.2))
		local slow = hspeed(run(spawn("balanced", { speed = 0 }), { move = { x = 1, z = 0 } }, 1.2))
		T.near(fast / base, 1.25, 0.05, "fast / base")
		T.near(slow / base, 0.75, 0.05, "slow / base")
		T.truthy(hspeed(run(spawn("tall"), { move = { x = 1, z = 0 } }, 1.2)) < base, "tall < base")
		T.truthy(hspeed(run(spawn("short"), { move = { x = 1, z = 0 } }, 1.2)) > base, "short > base")
	end)
	T.it("moving while charging is 60% speed", function()
		local free = hspeed(run(spawn("balanced"), { move = { x = 1, z = 0 } }, 1.2))
		local charging = hspeed(run(spawn("balanced"), { move = { x = 1, z = 0 }, charging = "clear", chargeTime = 0.3 }, 1.2))
		T.near(charging / free, 0.6, 0.05, "charging / free")
	end)
	T.it("stays inside its own half", function()
		local toNet = run(spawn("balanced"), { move = { x = 0, z = -1 } }, 3)
		T.truthy(toNet.pos.z > 0, "toNet.z > 0")
		local back = run(spawn("balanced"), { move = { x = 0, z = 1 } }, 5)
		T.truthy(back.pos.z < 8, "back.z < 8")
		local farToNet = run(createPlayer(stats(), "far", { x = 0, y = 0, z = -5 }), { move = { x = 0, z = 1 } }, 3)
		T.truthy(farToNet.pos.z < 0, "farToNet.z < 0")
	end)
end)

T.describe("Sim.seeded", function()
	T.it("gives the same numbers in [0, 1) for the same seed, other numbers for another seed", function()
		local a, b, c = Sim.seeded(42), Sim.seeded(42), Sim.seeded(43)
		local same, differ = true, false
		for _ = 1, 50 do
			local x, y, z = a(), b(), c()
			T.truthy(x >= 0 and x < 1, `range {x}`)
			same = same and x == y
			differ = differ or x ~= z
		end
		T.truthy(same, "same seed, same numbers")
		T.truthy(differ, "another seed, other numbers")
	end)
end)

T.describe("shoe gear in Sim", function()
	local function runGear(p: PlayerState, intent: { [string]: any }, seconds: number, gear: Types.Gear?, shuttle: ShuttleState?): PlayerState
		local i = merge(idle, intent)
		local t = 0
		while t < seconds - 1e-9 do
			p = stepPlayer(p, i, shuttle or farShuttle, DT, 1, false, gear).player
			t += DT
		end
		return p
	end

	local function makeGear(over: { [string]: number }?): Types.Gear
		local g: any = { power = 0, control = 0, sweetSpot = 0, swing = 0, touch = 0, repulsion = 1, wobble = 0, drag = 1 }
		if over then
			for k, v in over do
				g[k] = v
			end
		end
		return g
	end

	T.it("zero shoe gear matches nil gear", function()
		local a = runGear(spawn("balanced"), { move = { x = 1, z = 0 } }, 0.5, nil)
		local b = runGear(spawn("balanced"), { move = { x = 1, z = 0 } }, 0.5, makeGear({ moveSpeed = 0, shoeRecovery = 0, shoeStamina = 0, shoeGrip = 0 }))
		T.eq(a.pos.x, b.pos.x)
		T.eq(a.vel.x, b.vel.x)
		T.eq(a.staminaNow, b.staminaNow)
	end)

	T.it("moveSpeed raises top speed and shoeGrip raises ground acceleration without changing top speed", function()
		local base = hspeed(runGear(spawn("balanced"), { move = { x = 1, z = 0 } }, 1.2, makeGear()))
		local fast = hspeed(runGear(spawn("balanced"), { move = { x = 1, z = 0 } }, 1.2, makeGear({ moveSpeed = 0.08 })))
		T.near(fast / base, 1.08, 0.01, "moveSpeed +8%")

		local accelBase = hspeed(runGear(spawn("balanced"), { move = { x = 1, z = 0 } }, 0.1, makeGear()))
		local accelGrip = hspeed(runGear(spawn("balanced"), { move = { x = 1, z = 0 } }, 0.1, makeGear({ shoeGrip = 0.08 })))
		T.truthy(accelGrip > accelBase * 1.05, "shoeGrip increases early acceleration")
		local topGrip = hspeed(runGear(spawn("balanced"), { move = { x = 1, z = 0 } }, 1.2, makeGear({ shoeGrip = 0.08 })))
		T.near(topGrip, base, 1e-4, "shoeGrip keeps top speed")
	end)

	T.it("shoeStamina reduces drain and fatigue and boosts regen", function()
		local baseDrain = runGear(spawn("balanced"), { move = { x = 1, z = 0 }, charging = "clear", chargeTime = 0.5 }, 1.0, makeGear())
		local shoeDrain = runGear(spawn("balanced"), { move = { x = 1, z = 0 }, charging = "clear", chargeTime = 0.5 }, 1.0, makeGear({ shoeStamina = 0.10 }))
		T.truthy(shoeDrain.staminaNow > baseDrain.staminaNow, "less stamina drained")
		T.truthy(shoeDrain.fatigue < baseDrain.fatigue, "less fatigue built")

		local lowP = spawn("balanced")
		lowP.staminaNow = 0.5
		local baseRegen = runGear(lowP, {}, 1.0, makeGear())
		local shoeRegen = runGear(lowP, {}, 1.0, makeGear({ shoeStamina = 0.10 }))
		T.truthy(shoeRegen.staminaNow > baseRegen.staminaNow, "faster stamina regen")
	end)

	T.it("shoeRecovery shortens split-step hop duration", function()
		local incoming: ShuttleState = { pos = { x = 0, y = 2, z = 0 }, vel = { x = 0, y = 0, z = 10 } }
		local base = stepPlayer(spawn("balanced"), idle, incoming, DT, 1, false, makeGear()).player :: Sim.SimPlayer
		local shoe = stepPlayer(spawn("balanced"), idle, incoming, DT, 1, false, makeGear({ shoeRecovery = 0.10 })).player :: Sim.SimPlayer
		T.truthy((base.splitDur :: number) > 0 and (shoe.splitDur :: number) > 0, "split step started")
		T.near((shoe.splitDur :: number) / (base.splitDur :: number), 0.9, 1e-9)
	end)
end)

T.describe("racket gear hooks in Sim", function()
	local function makeGear(over: { [string]: number }?): Types.Gear
		local g: any = { power = 0, control = 0, sweetSpot = 0, swing = 0, touch = 0, repulsion = 1, wobble = 0, drag = 1 }
		if over then
			for k, v in over do
				g[k] = v
			end
		end
		return g
	end

	local function hitQualityAt(offsetM: number, gear: Types.Gear?): Types.HitResult
		local p = spawn("balanced")
		local rh = Sim.racketHeadFor(p, 0, 0, false, false)
		local shuttle: ShuttleState = { pos = { x = rh.x + offsetM, y = rh.y, z = rh.z }, vel = { x = 0, y = 0, z = 0 } }
		local releaseIntent = merge(idle, { release = "clear" })
		local stepRes = stepPlayer(p, releaseIntent, shuttle, DT, 1, false, gear)
		p = stepRes.player
		local hit = stepRes.hit
		local steps = 0
		while hit == nil and steps < 30 do
			stepRes = stepPlayer(p, idle, shuttle, DT, 1, false, gear)
			p = stepRes.player
			hit = stepRes.hit
			steps += 1
		end
		assert(hit ~= nil, "swing produced a hit")
		return hit
	end

	local function canSecondSwingAfter(waitSeconds: number, gear: Types.Gear?): boolean
		local p = stepPlayer(spawn("balanced"), merge(idle, { release = "clear" }), farShuttle, DT, 1, false, gear).player
		local elapsed = 0
		while elapsed < waitSeconds - 1e-9 do
			p = stepPlayer(p, idle, farShuttle, DT, 1, false, gear).player
			elapsed += DT
		end
		local second = stepPlayer(p, merge(idle, { release = "clear" }), farShuttle, DT, 1, false, gear)
		return second.player.action == "swinging"
	end

	T.it("sweetSpot scales the perfect-hit threshold around SWEET_RADIUS (0.12 m)", function()
		-- d = 0.125 m is outside base 0.12 m, inside +8% (0.1296 m)
		T.eq(hitQualityAt(0.125, nil).perfect, false)
		T.eq(hitQualityAt(0.125, makeGear({ sweetSpot = 0 })).perfect, false)
		T.eq(hitQualityAt(0.125, makeGear({ sweetSpot = 0.08 })).perfect, true)

		-- d = 0.114 m is inside base 0.12 m, outside -8% (0.1104 m)
		T.eq(hitQualityAt(0.114, nil).perfect, true)
		T.eq(hitQualityAt(0.114, makeGear({ sweetSpot = 0 })).perfect, true)
		T.eq(hitQualityAt(0.114, makeGear({ sweetSpot = -0.08 })).perfect, false)
	end)

	T.it("swing scales swing recovery cooldown between swings", function()
		-- Note: stepPlayer decrements cooldown by DT on each step before checking `cooldown <= 0`.
		-- SWING_COOLDOWN = 0.35 s: +8% swing (~0.322 s) can start by ~0.333 s, while 0/-8% are still cooling down
		T.eq(canSecondSwingAfter(0.325, makeGear({ swing = 0.08 })), true)
		T.eq(canSecondSwingAfter(0.325, nil), false)
		T.eq(canSecondSwingAfter(0.325, makeGear({ swing = 0 })), false)

		-- Between 0.35 s and 0.378 s (1.08 * 0.35): baseline can swing, -8% swing is still cooling down
		T.eq(canSecondSwingAfter(0.355, makeGear({ swing = 0 })), true)
		T.eq(canSecondSwingAfter(0.355, makeGear({ swing = -0.08 })), false)
		T.eq(canSecondSwingAfter(0.385, makeGear({ swing = -0.08 })), true)
	end)
end)
