--!strict
-- Ported one to one from the web repo's src/sim/swing.test.ts.
local T = require("./t")
local Physics = require("../src/shared/Physics")
local Sim = require("../src/shared/Sim")
local Shots = require("../src/shared/Shots")
local Types = require("../src/shared/Types")

type BodyType = Types.BodyType
type HitResult = Types.HitResult
type Intent = Types.Intent
type PlayerState = Types.PlayerState
type ShuttleState = Types.ShuttleState
type Stats = Types.Stats
type Vec3 = Types.Vec3

local COURT, predictLanding, stepShuttle = Physics.COURT, Physics.predictLanding, Physics.stepShuttle
local createPlayer, setRandom, stepPlayer = Sim.createPlayer, Sim.setRandom, Sim.stepPlayer
local launchShuttle = Shots.launchShuttle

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
local zero: Vec3 = { x = 0, y = 0, z = 0 }

local function spawn(body: BodyType?, side: Types.Side?, z: number?, o: { [string]: any }?): PlayerState
	local sd: Types.Side = side or "near"
	local zz = z or 5
	return createPlayer(stats(body, o), sd, { x = 0, y = 0, z = if sd == "near" then zz else -zz })
end

local function hypot3(x: number, y: number, z: number): number
	return math.sqrt(x * x + y * y + z * z)
end

local function speedOf(h: HitResult): number
	return hypot3(h.launch.vel.x, h.launch.vel.y, h.launch.vel.z)
end

local function headFor(p: PlayerState, racket: { x: number, y: number }): Vec3
	return stepPlayer(p, merge(idle, { racket = racket }), farShuttle, DT, 1).player.racketHead
end

local function at(v: Vec3, d: { [string]: number }): Vec3
	return { x = v.x + (d.x or 0), y = v.y + (d.y or 0), z = v.z + (d.z or 0) }
end

-- Fire `first` on frame 0, then hold the racket still for 0.3 s; returns the first hit (and the player then).
-- Options (o): racket, racketVel, offset (shuttle position relative to the racket head), shuttleVel, assist,
-- player, serve (place the shuttle at the serve-clamped racket head).
local function swing(first: { [string]: any }, o: { [string]: any }?): { hit: HitResult?, player: PlayerState }
	local opts: { [string]: any } = o or {}
	local p: PlayerState = opts.player or spawn()
	local racket = opts.racket or { x = 0, y = 0 }
	local head: Vec3
	if opts.serve then
		head = stepPlayer(p, merge(idle, { racket = racket, charging = "serveShort", chargeTime = 0 }), farShuttle, DT, opts.assist or 1).player.racketHead
	else
		head = headFor(p, racket)
	end
	local s: ShuttleState = { pos = at(head, opts.offset or {}), vel = opts.shuttleVel or zero }
	local base = { racket = racket, racketVel = opts.racketVel or { x = 0, y = 0 } }
	for i = 0, 35 do
		local intent
		if i == 0 then
			intent = merge(merge(idle, base), first)
		else
			intent = merge(merge(idle, base), { chargeTime = first.chargeTime or 0 })
		end
		local r = stepPlayer(p, intent, s, DT, opts.assist or 1)
		p = r.player
		if r.hit then
			return { hit = r.hit, player = p }
		end
		s = { pos = at(s.pos, { x = s.vel.x * DT, y = s.vel.y * DT, z = s.vel.z * DT }), vel = s.vel }
	end
	return { hit = nil, player = p }
end

local function hitOf(r: { hit: HitResult?, player: PlayerState }): HitResult
	local h = r.hit
	if h == nil then
		error("expected a hit", 2)
	end
	return h
end

local function land(h: HitResult): Vec3
	local l = predictLanding(h.launch)
	if l == nil then
		error("expected a landing", 2)
	end
	return l
end

local function noSpread()
	setRandom(function()
		return 0.5
	end)
end

local function finite(n: number): boolean
	return n == n and math.abs(n) ~= math.huge
end

T.describe("exchange", function()
	T.it("a clear flies across with real shuttle physics and the far player returns it", function()
		noSpread()
		local first = hitOf(swing({ release = "clear", chargeTime = 1 }, { racket = { x = 0, y = 1 } }))
		local down = land(first)
		local far = createPlayer(stats(), "far", { x = down.x, y = 0, z = down.z - 0.5 })
		local s = first.launch
		local fired = false
		local ret: HitResult? = nil
		local i = 0
		while i < 120 * 4 and not ret do
			local lowEnough = s.pos.y < 1.2 and s.vel.y < 0
			local r = stepPlayer(far, merge(idle, { racket = { x = 0, y = -1 }, release = if lowEnough and not fired then "clear" else nil }), s, DT, 1)
			far = r.player
			fired = fired or lowEnough
			ret = r.hit
			local f = stepShuttle(s, DT)
			s = f.state
			T.eq(f.event.kind == "floor" and not ret, false, "it must be hit before it lands")
			i += 1
		end
		T.truthy(ret ~= nil, "returned")
		local rv = (ret :: HitResult).launch.vel
		T.truthy(finite(rv.x) and finite(rv.y) and finite(rv.z), "finite velocity")
		T.truthy(land(ret :: HitResult).z > 4, "cleared back deep into the near half")
	end)
end)

T.describe("hit detection", function()
	local E = { basicSwing = "forehand" }
	T.it("hits when the shuttle is within the radius and misses outside it", function()
		T.truthy(swing(E, { offset = { x = 0.2 } }).hit ~= nil, "0.2 hits")
		T.eq(swing(E, { offset = { x = 1.5 } }).hit, nil, "1.5 misses")
	end)
	T.it("hit assist enlarges the radius", function()
		T.eq(swing(E, { offset = { x = 0.55 }, assist = 0 }).hit, nil, "assist 0 misses")
		T.truthy(swing(E, { offset = { x = 0.55 }, assist = 1 }).hit ~= nil, "assist 1 hits")
	end)
	T.it("no swing, no hit", function()
		T.eq(swing({}, { offset = { x = 0 } }).hit, nil)
	end)
	T.it("a very fast shuttle cannot skip through the radius between frames", function()
		local r = swing(E, { offset = { z = -3 }, shuttleVel = { x = 0, y = 0, z = 90 }, assist = 0 })
		T.truthy(r.hit ~= nil, "hit")
	end)
	T.it("one swing hits once; a re-swing inside the cooldown does nothing", function()
		local first = swing(E, { offset = { x = 0 } })
		local still: ShuttleState = { pos = hitOf(first).launch.pos, vel = zero }
		local p = first.player
		local hit: HitResult? = nil
		for i = 0, 9 do
			local r = stepPlayer(p, merge(idle, { basicSwing = if i == 0 then "forehand" else nil }), still, DT, 1)
			p = r.player
			hit = hit or r.hit
		end
		T.eq(hit, nil)
	end)
end)

T.describe("perfect", function()
	T.it("contact in the sweet spot is perfect, a looser contact is not", function()
		T.eq(hitOf(swing({ basicSwing = "forehand" }, { offset = { x = 0.05 } })).perfect, true)
		T.eq(hitOf(swing({ basicSwing = "forehand" }, { offset = { x = 0.3 } })).perfect, false)
	end)
	T.it("a perfect smash is faster than a loose one", function()
		noSpread()
		local smash = { release = "smash", chargeTime = 0.8 }
		local racket = { x = 0, y = 1 }
		local a = hitOf(swing(smash, { racket = racket, offset = { x = 0.02 } }))
		local b = hitOf(swing(smash, { racket = racket, offset = { x = 0.3 } }))
		T.eq(a.perfect, true)
		T.eq(b.perfect, false)
		T.truthy(speedOf(a) > speedOf(b), "perfect faster")
	end)
	T.it("a non-perfect shot has more spread than a perfect one", function()
		setRandom(function()
			return 1
		end)
		local clear = { release = "clear", chargeTime = 0.6 }
		local racket = { x = 0, y = 1 }
		local perfect = land(hitOf(swing(clear, { racket = racket, offset = { x = 0.02 } })))
		local loose = land(hitOf(swing(clear, { racket = racket, offset = { x = 0.3 } })))
		T.truthy(math.abs(loose.x) > math.abs(perfect.x) * 3, "loose spread > 3x perfect")
	end)
end)

T.describe("shots", function()
	local racket = { x = 0, y = 1 } -- overhead
	T.it("wrong-side basic swing is weaker and slower than the right side", function()
		noSpread()
		local right = hitOf(swing({ basicSwing = "forehand" }, { racket = { x = 1, y = 0 } }))
		local wrong = hitOf(swing({ basicSwing = "forehand" }, { racket = { x = -1, y = 0 } }))
		T.truthy(speedOf(wrong) < speedOf(right) * 0.7, "wrong slower")
		T.truthy(land(wrong).z > land(right).z + 1, "shorter: lands nearer the net")
		T.eq(wrong.perfect, false)
	end)
	T.it("a basic shot is a flat drive over the net into the far court", function()
		noSpread()
		local h = hitOf(swing({ basicSwing = "backhand" }, { racket = { x = -1, y = 0 } }))
		T.eq(h.shot, "basic")
		T.truthy(land(h).z < -3, "lands far")
		T.truthy(math.abs(h.launch.vel.y) < math.sqrt(h.launch.vel.x ^ 2 + h.launch.vel.z ^ 2), "flat")
	end)
	T.it("a clear lands deep in the far court, deeper with charge", function()
		noSpread()
		local light = land(hitOf(swing({ release = "clear", chargeTime = 0 }, { racket = racket })))
		local full = land(hitOf(swing({ release = "clear", chargeTime = 5 }, { racket = racket })))
		T.truthy(light.z < -5.0, "light < -5")
		T.truthy(light.z > -6.7, "light > -6.7")
		T.truthy(full.z < light.z, "full deeper than light")
		T.truthy(full.z > -6.7, "full > -6.7")
		T.truthy(full.z < -6.2, "full < -6.2")
	end)
	T.it("a drop lands short past the net, further with charge", function()
		noSpread()
		local light = land(hitOf(swing({ release = "drop", chargeTime = 0 }, { racket = racket })))
		local full = land(hitOf(swing({ release = "drop", chargeTime = 5 }, { racket = racket })))
		T.truthy(light.z < 0, "light < 0")
		T.truthy(light.z > -1.2, "light > -1.2")
		T.truthy(full.z < light.z, "full further")
		T.truthy(full.z > -3.5, "full > -3.5")
	end)
	T.it("a smash is fast and downward; charge and power add speed", function()
		noSpread()
		local function hit(chargeTime: number, power: number?): HitResult
			return hitOf(swing({ release = "smash", chargeTime = chargeTime }, { racket = racket, player = spawn("balanced", "near", 5, { power = power or 5 }) }))
		end
		local a, b, c, d = hit(0), hit(5), hit(5, 10), hit(5, 0)
		T.truthy(a.launch.vel.y < 0, "downward")
		T.truthy(speedOf(b) > speedOf(a), "charge adds speed")
		T.truthy(speedOf(c) > speedOf(d), "power adds speed")
		T.truthy(speedOf(b) > 50, "b > 50")
		T.truthy(land(b).z < -1, "lands past the net")
	end)
	T.it("a smash from a tall player is steeper than from a short one", function()
		noSpread()
		local function steep(h: HitResult): number
			return math.atan2(-h.launch.vel.y, math.sqrt(h.launch.vel.x ^ 2 + h.launch.vel.z ^ 2))
		end
		local tall = hitOf(swing({ release = "smash", chargeTime = 5 }, { racket = racket, player = spawn("tall") }))
		local short = hitOf(swing({ release = "smash", chargeTime = 5 }, { racket = racket, player = spawn("short") }))
		T.truthy(steep(tall) > steep(short), "tall steeper")
	end)
	T.it("the flick aims left and right up to about 25 degrees", function()
		noSpread()
		local drop = { release = "drop", chargeTime = 1 }
		local right = hitOf(swing(drop, { racket = racket, racketVel = { x = 3, y = 0 } }))
		local left = hitOf(swing(drop, { racket = racket, racketVel = { x = -3, y = 0 } }))
		local straight = hitOf(swing(drop, { racket = racket }))
		T.truthy(land(right).x > land(straight).x + 0.5, "right")
		T.truthy(land(left).x < land(straight).x - 0.5, "left")
		local function angle(h: HitResult): number
			return (math.atan2(h.launch.vel.x, -h.launch.vel.z) * 180) / math.pi
		end
		T.near(angle(right), 25, 0.5, "angle right") -- toBeCloseTo(25, 0)
		T.near(angle(hitOf(swing(drop, { racket = racket, racketVel = { x = 30, y = 0 } }))), 25, 0.5, "angle capped")
	end)
	T.it("the far player hits toward +z and flicks to their own right (-x)", function()
		noSpread()
		local h = hitOf(swing({ release = "drop", chargeTime = 1 }, { racket = racket, racketVel = { x = 3, y = 0 }, player = spawn("balanced", "far") }))
		T.truthy(land(h).z > 0, "toward +z")
		T.truthy(land(h).x < -0.5, "own right is -x")
	end)
	T.it("net shot: above the tape kills, below tumbles just over, an upward flick pushes deep", function()
		noSpread()
		local function p(): PlayerState
			return spawn("balanced", "near", 1.4)
		end
		local kill = hitOf(swing({ netShot = true }, { racket = { x = 0, y = 0.8 }, player = p() }))
		local tumble = hitOf(swing({ netShot = true }, { racket = { x = 0, y = -0.6 }, player = p() }))
		local push = hitOf(swing({ netShot = true }, { racket = { x = 0, y = -0.6 }, racketVel = { x = 0, y = 3.5 }, player = p() }))
		T.eq(kill.shot, "net")
		T.truthy(kill.launch.vel.y < 0, "kill goes down")
		T.truthy(land(kill).z < -1, "kill z")
		T.truthy(land(tumble).z < 0, "tumble < 0")
		T.truthy(land(tumble).z > -1.2, "tumble > -1.2")
		T.truthy(land(push).z < -4, "push deep")
	end)
	T.it("short serve lands just past the short service line, long serve near the back line", function()
		noSpread()
		local function p(): PlayerState
			return spawn("balanced", "near", 2.2)
		end
		local sracket = { x = 0, y = -0.3 }
		local shortS = hitOf(swing({ release = "serveShort", chargeTime = 0.4 }, { racket = sracket, player = p() }))
		local longS = hitOf(swing({ release = "serveLong", chargeTime = 0.4 }, { racket = sracket, player = p() }))
		T.truthy(land(shortS).z < -1.98, "short < -1.98")
		T.truthy(land(shortS).z > -2.9, "short > -2.9")
		T.truthy(land(longS).z < -5.8, "long < -5.8")
		T.truthy(land(longS).z > -6.7, "long > -6.7")
	end)
	T.it("serve contact stays below 1.15 m even with the racket held high", function()
		local held = stepPlayer(spawn("tall", "near", 2.2), merge(idle, { racket = { x = 0, y = 1 }, charging = "serveShort", chargeTime = 0.2 }), farShuttle, DT, 1).player
		T.truthy(held.racketHead.y <= 1.15, "racketHead.y <= 1.15")
	end)
	T.it("a serve is struck at or below 1.15 m when a high assist reaches a shuttle above the limit", function()
		-- BWF Law 9.1.6: the whole shuttle must be below 1.15 m when the server's racket hits it. The racket head is
		-- clamped for a serve, but hit assist 1 has a 0.8 m radius, so a high shuttle can still be inside the radius.
		noSpread()
		local out = swing({ release = "serveShort", chargeTime = 0.3 }, { racket = { x = 0, y = 1 }, offset = { y = 0.5 }, assist = 1, serve = true })
		T.truthy(hitOf(out).launch.pos.y <= 1.15, "launch.pos.y <= 1.15")
	end)
	T.it("does not lower a non-serve contact: only serves are capped at 1.15 m", function()
		noSpread()
		local out = swing({ release = "smash", chargeTime = 0.3 }, { racket = { x = 0, y = 1 }, offset = { y = 0.5 }, assist = 1 })
		T.truthy(hitOf(out).launch.pos.y > 1.15, "launch.pos.y > 1.15")
	end)
end)

T.describe("doubles long serve", function()
	-- BWF Law 1: a doubles serve must land in front of the doubles long service line (5.94 m from the net).
	local function depthOf(doubles: boolean, charge: number, r: number): number
		setRandom(function()
			return r
		end)
		local launch = launchShuttle({
			shot = "serveLong",
			side = "near",
			contact = { x = 1.2, y = 1.1, z = 2.2 },
			flick = { x = -2.4, y = 0 },
			charge = charge,
			perfect = false,
			weak = false,
			stats = stats(),
			doubles = doubles,
		})
		local l = predictLanding(launch)
		if l == nil then
			error("expected a landing")
		end
		return -l.z
	end

	T.it("lands inside the doubles service box at every charge and aim error", function()
		for _, charge in { 0, 0.5, 1 } do
			for _, r in { 0, 0.5, 0.999 } do
				local d = depthOf(true, charge, r)
				T.truthy(d > COURT.shortServiceLine, "d > shortServiceLine")
				T.truthy(d <= COURT.longServiceLineDoubles + 0.05, "d <= longServiceLineDoubles + 0.05")
			end
		end
		setRandom(Shots.defaultRandom)
	end)

	T.it("still goes deep past the doubles line in singles", function()
		T.truthy(depthOf(false, 1, 0.5) > COURT.longServiceLineDoubles, "past the doubles line")
		setRandom(Shots.defaultRandom)
	end)
end)

T.describe("timing grade override (Intent.grade)", function()
	local racket = { x = 0, y = 1 }
	T.it("uses perfect from intent.grade even away from sweet radius", function()
		noSpread()
		local h = hitOf(swing({ release = "smash", chargeTime = 0.8, grade = "perfect" }, { racket = racket, offset = { x = 0.3 } }))
		T.eq(h.perfect, true)
		T.eq(h.weak, false)
	end)

	T.it("uses normal from intent.grade even dead on the racket head", function()
		noSpread()
		local h = hitOf(swing({ release = "smash", chargeTime = 0.8, grade = "normal" }, { racket = racket, offset = { x = 0 } }))
		T.eq(h.perfect, false)
		T.eq(h.weak, false)
	end)

	T.it("marks intent.grade = mishit as weak (not perfect) even dead on target", function()
		noSpread()
		local h = hitOf(swing({ release = "smash", chargeTime = 0.8, grade = "mishit" }, { racket = racket, offset = { x = 0 } }))
		T.eq(h.perfect, false)
		T.eq(h.weak, true)
	end)

	T.it("keeps a wrong-side basic swing weak even when intent.grade = perfect", function()
		noSpread()
		local h = hitOf(swing({ basicSwing = "forehand", grade = "perfect" }, { racket = { x = -1, y = 0 } }))
		T.eq(h.weak, true)
		T.eq(h.perfect, false)
	end)
end)
