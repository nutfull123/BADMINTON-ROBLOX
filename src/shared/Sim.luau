--!strict
-- Player movement, stats, stamina, racket plane, swing, hits and dive. Port of the web repo's src/sim/index.ts.
-- Pure Luau: no Roblox globals. Slots are 1-based (1 or 2).
-- facing f points along (sin f, 0, netDir * cos f) where netDir = -1 for near, +1 for far.
local Footwork = require("./Footwork")
local Physics = require("./Physics")
local Shots = require("./Shots")
local Tuning = require("./Tuning")
local Types = require("./Types")

type FootworkView = Footwork.FootworkView
type HitResult = Types.HitResult
type Intent = Types.Intent
type PlayerAction = Types.PlayerAction
type PlayerState = Types.PlayerState
type ShotType = Types.ShotType
type ShuttleState = Types.ShuttleState
type Side = Types.Side
type Slot = Types.Slot
type Stats = Types.Stats
type TimingGrade = Types.TimingGrade
type Vec3 = Types.Vec3

local COURT, predictLanding = Physics.COURT, Physics.predictLanding
local launchShuttle = Shots.launchShuttle
local T = Tuning

local Sim = {}

Sim.STAT_BUDGET = T.STAT_BUDGET
Sim.setRandom = Shots.setRandom

-- A seeded random source for setRandom and the bots (a 32-bit linear congruential generator): numbers in [0, 1).
function Sim.seeded(seed: number): () -> number
	return function()
		seed = (seed * 1664525 + 1013904223) % 4294967296
		return seed / 4294967296
	end
end

local function clamp(v: number, lo: number, hi: number): number
	return math.min(hi, math.max(lo, v))
end
local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end
local function hypot2(x: number, z: number): number
	return math.sqrt(x * x + z * z)
end
local function sign(n: number): number
	return if n > 0 then 1 elseif n < 0 then -1 else 0
end
local function sgnOf(s: Side): number -- +1 when the player's right is +x and the net is at -z
	return if s == "near" then 1 else -1
end
local function isFiniteNumber(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

-- budget: STAT_BUDGET for a new character; app code passes 20 + earned points for a grown one.
function Sim.validateStats(s: Stats, budget: number?): string?
	local limit = budget or T.STAT_BUDGET
	if T.HEIGHT[s.gender] == nil then
		return `unknown gender "{s.gender}"`
	end
	if T.HEIGHT[s.gender][s.body] == nil then
		return `unknown body "{s.body}"`
	end
	for _, k in { "speed", "power", "recovery", "stamina" } do
		local v = (s :: any)[k]
		if not isFiniteNumber(v) or v < 0 or v > T.STAT_MAX then
			return `{k} must be between 0 and {T.STAT_MAX}`
		end
	end
	local total = s.speed + s.power + s.recovery + s.stamina
	if total > limit then
		return `stats total {total}, the budget is {limit}`
	end
	return nil
end

export type Contact = { d: number, pos: Vec3, flick: { x: number, y: number }, rx: number }
export type Swing = {
	lungeBest: Contact?, -- closest approach of the lunge-extended racket, used only if the normal reach misses
	t: number, -- seconds since release
	shot: ShotType,
	charge: number, -- 0..1, fixed at release
	basic: ("forehand" | "backhand")?,
	lift: boolean, -- the one-chance lift from a dive
	best: Contact?, -- closest approach inside the hit radius so far
	grade: TimingGrade?, -- explicit timing grade from server for human swings; nil uses geometric sweet spot
}

-- Hidden bookkeeping carried on the player between frames. Optional so a plain PlayerState still works.
export type SimPlayer = {
	side: Side,
	slot: Slot,
	stats: Stats,
	pos: Vec3,
	vel: Vec3,
	facing: number,
	racketHead: Vec3,
	action: PlayerAction,
	staminaNow: number,
	fatigue: number,
	getUpPressesLeft: number,
	swing: Swing?,
	swingCooldown: number?,
	diveT: number?,
	diveDir: { x: number, z: number }?,
	diveSwung: boolean?,
	-- footwork (see Footwork.luau): view for render plus the timers behind it
	fw: FootworkView?,
	fwCycle: number?, -- 0..1 chasse/crossover step cycle
	fwIncoming: boolean?, -- the shuttle was heading at this player last frame
	splitT: number?, -- s of split hop left
	splitDur: number?, -- length of the current hop
	boostT: number?, -- s of reaction boost left
	lungeT: number?, -- s of lunge delay left (no movement)
	lungeDur: number?, -- length of the current lunge delay
	recoverT: number?, -- s of "recover" label left after a swing
}

-- 0..1 charge reached after holding `chargeTime` seconds; low stamina and fatigue lower the ceiling.
function Sim.chargeLevel(p: { staminaNow: number, fatigue: number }, chargeTime: number): number
	local cap = lerp(T.LOW_STAMINA_CHARGE_CAP, 1, clamp(p.staminaNow / T.STAMINA_FULL_CHARGE, 0, 1))
		* (1 - T.FATIGUE_CHARGE_LOSS * p.fatigue)
	return math.min(clamp(chargeTime / T.CHARGE_FULL_TIME, 0, 1), cap)
end
local chargeLevel = Sim.chargeLevel

-- Closest point of segment a-b to c, so a fast shuttle cannot tunnel through the hit radius between frames.
local function nearest(c: Vec3, a: Vec3, b: Vec3): (number, Vec3)
	local abx, aby, abz = b.x - a.x, b.y - a.y, b.z - a.z
	local len2 = abx * abx + aby * aby + abz * abz
	local t = if len2 > 0 then clamp(((c.x - a.x) * abx + (c.y - a.y) * aby + (c.z - a.z) * abz) / len2, 0, 1) else 1
	local point = { x = a.x + abx * t, y = a.y + aby * t, z = a.z + abz * t }
	local dx, dy, dz = c.x - point.x, c.y - point.y, c.z - point.z
	return math.sqrt(dx * dx + dy * dy + dz * dz), point
end

local function isServe(s: ShotType?): boolean
	return s == "serveShort" or s == "serveLong"
end

function Sim.racketHeadFor(p: PlayerState, rx: number, ry: number, serve: boolean, diving: boolean): Vec3
	local h = T.heightOf(p.stats)
	local lateral = T.REACH_LATERAL_BASE + T.REACH_LATERAL_PER_M * (h - T.HEIGHT_REF)
	local top = h * T.RACKET_TOP_FACTOR + T.RACKET_TOP_OFFSET
	local y = lerp(T.RACKET_LOW, top, (clamp(ry, -1, 1) + 1) / 2) + p.pos.y
	if serve then
		y = math.min(y, T.SERVE_MAX_CONTACT)
	end
	if diving then
		y = math.min(y, T.DIVE_RACKET_MAX_Y)
	end
	local sgn = sgnOf(p.side)
	return { x = p.pos.x + sgn * clamp(rx, -1, 1) * lateral, y = y, z = p.pos.z - sgn * T.RACKET_FORWARD }
end
local racketHeadFor = Sim.racketHeadFor

function Sim.createPlayer(stats: Stats, side: Side, at: Vec3, slot: Slot?): PlayerState
	local p: SimPlayer = {
		side = side,
		slot = slot or 1,
		stats = stats,
		pos = { x = at.x, y = at.y, z = at.z },
		vel = { x = 0, y = 0, z = 0 },
		facing = 0,
		racketHead = { x = at.x, y = 0, z = at.z },
		action = "idle",
		staminaNow = 1,
		fatigue = 0,
		getUpPressesLeft = 0,
	}
	p.racketHead = racketHeadFor(p, 0, 0, false, false)
	return p
end

local function costScale(stat: number): number
	return 1 + (T.STAT_MAX / 2 - stat) * T.STAMINA_COST_SPAN
end
local function jumpHeight(s: Stats, charge: number): number
	return lerp(T.JUMP_MIN, T.JUMP_MAX, clamp(charge / T.JUMP_CHARGE_FULL, 0, 1))
		* T.BODY_JUMP[s.body]
		* (1 + (s.power - T.STAT_MAX / 2) * T.JUMP_POWER_SPAN)
end
local function regenPerSecond(s: Stats, fatigue: number): number
	return T.STAMINA_REGEN * (1 + (s.stamina - T.STAT_MAX / 2) * T.STAMINA_REGEN_SPAN) * (1 - T.FATIGUE_REGEN_LOSS * fatigue)
end

-- Between points: part of the stamina and fatigue comes back, any dive or swing state is cleared, and the player is
-- put back at `at` (the game picks the serve/receive spot).
function Sim.recoverBetweenPoints(p: PlayerState, at: Vec3): PlayerState
	local q: SimPlayer = table.clone(p :: any)
	q.pos = { x = at.x, y = at.y, z = at.z }
	q.vel = { x = 0, y = 0, z = 0 }
	q.facing = 0
	q.action = "idle"
	q.getUpPressesLeft = 0
	q.staminaNow = math.min(1, p.staminaNow + T.BETWEEN_POINTS_STAMINA)
	q.fatigue = math.max(0, p.fatigue - T.BETWEEN_POINTS_FATIGUE)
	q.swing = nil
	q.swingCooldown = 0
	q.diveT = 0
	q.diveSwung = false
	q.fw = { kind = "none", phase = 0, dir = { x = 0, z = -sgnOf(p.side) } }
	q.fwIncoming = false
	q.splitT = 0
	q.boostT = 0
	q.lungeT = 0
	q.recoverT = 0
	q.racketHead = racketHeadFor(q, 0, 0, false, false)
	return q
end

local function makeHit(p: PlayerState, swing: Swing, c: Contact, doubles: boolean, gear: Types.Gear?): HitResult
	local wrongSide = (swing.basic == "forehand" and c.rx < -T.WRONG_SIDE_DEADZONE)
		or (swing.basic == "backhand" and c.rx > T.WRONG_SIDE_DEADZONE)
	local weak = wrongSide
	local perfect: boolean
	if swing.grade ~= nil then
		weak = wrongSide or swing.grade == "mishit"
		perfect = not weak and not swing.lift and swing.grade == "perfect"
	else
		perfect = not wrongSide and not swing.lift and c.d < T.SWEET_RADIUS * (if gear then 1 + gear.sweetSpot else 1)
	end
	local shot: ShotType = if swing.lift then "clear" else swing.shot
	-- BWF Law 9.1.6: a serve must be struck with the whole shuttle below SERVE_MAX_CONTACT. The racket head is
	-- clamped for a serve, but the contact is wherever the shuttle is inside the hit radius (larger with hit assist),
	-- so cap the launch contact as well. Non-serve shots keep their contact height.
	local contact: Vec3 = if isServe(shot) then { x = c.pos.x, y = math.min(c.pos.y, T.SERVE_MAX_CONTACT), z = c.pos.z } else c.pos
	local launch = launchShuttle({
		shot = shot,
		side = p.side,
		contact = contact,
		flick = c.flick,
		charge = swing.charge,
		perfect = perfect,
		weak = weak,
		stats = p.stats,
		doubles = doubles,
		gear = gear,
	})
	return { shot = shot, perfect = perfect, launch = launch, charge = swing.charge, weak = weak }
end

function Sim.stepPlayer(
	p0: PlayerState,
	intent: Intent,
	shuttle: ShuttleState,
	dt: number,
	assist: number,
	doublesArg: boolean?,
	gear: Types.Gear? -- the player's equipment; nil = none
): { player: PlayerState, hit: HitResult? }
	local doubles = doublesArg == true
	local p: SimPlayer = table.clone(p0 :: any)
	local stats = p.stats
	local sgn = sgnOf(p.side)
	local staminaCostMul = if gear ~= nil and gear.shoeStamina ~= nil then 1 - gear.shoeStamina else 1
	local staminaRegenMul = if gear ~= nil and gear.shoeStamina ~= nil then 1 + gear.shoeStamina else 1
	local cost = costScale(stats.stamina) * staminaCostMul

	-- ----- down after a dive: only get-up presses count -----
	if p.action == "down" then
		p.getUpPressesLeft = math.max(0, p.getUpPressesLeft - (if intent.dive then 1 else 0))
		p.action = if p.getUpPressesLeft == 0 then "idle" else "down"
		p.vel = { x = 0, y = 0, z = 0 }
		p.staminaNow = clamp(p.staminaNow + regenPerSecond(stats, p.fatigue) * staminaRegenMul * dt, 0, 1)
		p.fatigue = clamp(p.fatigue - T.FATIGUE_DECAY * dt, 0, 1)
		p.swing = nil
		p.fw = { kind = "none", phase = 0, dir = { x = 0, z = -sgn } }
		p.racketHead = { x = p.pos.x, y = T.DOWN_RACKET_Y, z = p.pos.z }
		return { player = p, hit = nil }
	end

	local pos: Vec3 = { x = p.pos.x, y = p.pos.y, z = p.pos.z }
	local vel: Vec3 = { x = p.vel.x, y = p.vel.y, z = p.vel.z }
	local grounded = pos.y <= 0
	local stamina = p.staminaNow
	local fatigue = p.fatigue
	local charging = intent.charging ~= nil
	local swing: Swing? = if p.swing then table.clone(p.swing) else nil
	local cooldown = math.max(0, (p.swingCooldown or 0) - dt)
	local diveT = p.diveT or 0
	local diveDir = p.diveDir or { x = 0, z = 0 }
	local diveSwung = p.diveSwung or false
	local hadSwing = p.swing ~= nil
	local recShoeMul = if gear ~= nil and gear.shoeRecovery ~= nil then 1 - gear.shoeRecovery else 1
	local recMul = (1 + ((T.STAT_MAX / 2 - stats.recovery) / (T.STAT_MAX / 2)) * T.FOOTWORK_RECOVERY_SPAN) * recShoeMul
	local splitDur = p.splitDur or 0
	local splitT = p.splitT or 0
	local boostT = math.max(0, (p.boostT or 0) - dt)
	local lungeT = math.max(0, (p.lungeT or 0) - dt)
	local lungeDur = p.lungeDur or 0
	local recoverT = math.max(0, (p.recoverT or 0) - dt)
	if splitT > 0 then -- landing inside the window after the opponent's contact earns the reaction boost
		splitT = math.max(0, splitT - dt)
		if splitT == 0 and splitDur <= T.SPLIT_WINDOW then
			boostT = T.SPLIT_BOOST_TIME
		end
	end

	local mx, mz = clamp(intent.move.x, -1, 1), clamp(intent.move.z, -1, 1)
	local mlen = hypot2(mx, mz)
	if mlen < T.MOVE_DEADZONE then
		mx, mz = 0, 0
	elseif mlen > 1 then
		mx /= mlen
		mz /= mlen
	end

	-- ----- dive start: lunge along the move input, or toward the shuttle's landing spot -----
	if intent.dive and diveT <= 0 and grounded and stamina > 0 then
		local dx, dz = mx, mz
		if mx == 0 and mz == 0 then
			local to = predictLanding(shuttle) or shuttle.pos
			dx = to.x - pos.x
			dz = to.z - pos.z
		end
		local len = hypot2(dx, dz)
		diveDir = if len > 1e-6 then { x = dx / len, z = dz / len } else { x = 0, z = -sgn }
		diveT = T.DIVE_TIME
		diveSwung = false
		swing = nil
		cooldown = 0
		stamina -= T.DIVE_COST * cost
	end
	local diving = diveT > 0

	-- ----- split step: a new shot heading at this player starts an automatic hop (not if already running or airborne) -----
	local incomingNow = sgn * shuttle.vel.z > T.SPLIT_INCOMING_SPEED
	if incomingNow and not p.fwIncoming and grounded and not diving and swing == nil and lungeT <= 0 and hypot2(vel.x, vel.z) <= T.SPLIT_MAX_SPEED then
		splitDur = T.SPLIT_HOP_TIME * recMul
		splitT = splitDur
	end

	-- ----- jump: charge sets the height; takes off when Space is released -----
	if intent.jumpRelease and grounded and not diving and stamina > 0 then
		vel.y = math.sqrt(2 * T.GRAVITY * jumpHeight(stats, intent.jumpCharge))
		stamina -= T.JUMP_COST * cost
	end
	if vel.y > 0 or pos.y > 0 then
		vel.y -= T.GRAVITY * dt
		pos.y += vel.y * dt
		if pos.y <= 0 then
			pos.y = 0
			vel.y = 0
		end
	end

	-- ----- horizontal movement -----
	if diving then
		local step = math.min(dt, diveT)
		vel.x = (diveDir.x * T.DIVE_DISTANCE) / T.DIVE_TIME
		vel.z = (diveDir.z * T.DIVE_DISTANCE) / T.DIVE_TIME
		pos.x += vel.x * step
		pos.z += vel.z * step
		diveT -= step
		if diveT < 1e-9 then
			diveT = 0
		end
	else
		local moveMul = if gear ~= nil and gear.moveSpeed ~= nil then 1 + gear.moveSpeed else 1
		local gripMul = if grounded and gear ~= nil and gear.shoeGrip ~= nil then 1 + gear.shoeGrip else 1
		local speedMul = (1 + ((stats.speed - T.STAT_MAX / 2) / (T.STAT_MAX / 2)) * T.SPEED_STAT_SPAN) * moveMul
		local tiredMul = lerp(T.LOW_STAMINA_SPEED, 1, clamp(stamina / T.LOW_STAMINA, 0, 1))
		local top = T.BASE_TOP_SPEED
			* speedMul
			* T.BODY_SPEED[stats.body]
			* tiredMul
			* (1 - T.FATIGUE_SPEED_LOSS * fatigue)
			* (if charging then T.CHARGE_MOVE_FACTOR else 1)
		local accel = T.BASE_ACCEL
			* speedMul
			* T.BODY_ACCEL[stats.body]
			* (if grounded then 1 else T.AIR_CONTROL)
			* (if boostT > 0 then T.SPLIT_BOOST_ACCEL else 1)
			* gripMul
		local turnAccel = accel * T.BODY_TURN[stats.body]
		local frozen = lungeT > 0 -- a lunge leaves the player stuck for a moment
		local crossing = sgn * vel.z > T.CROSSOVER_MIN_SPEED and mz * sgn > 0 -- crossover steps run a little faster backward
		local tx = if frozen then 0 else mx
		local tz = if frozen then 0 else mz * (if crossing then T.CROSSOVER_SPEED_MUL else 1)
		local dvx, dvz = tx * top - vel.x, tz * top - vel.z
		local sp = hypot2(vel.x, vel.z)
		if sp > 0.5 then
			-- speeding up/braking along the current heading uses accel; changing heading is slower for heavy bodies
			local ux, uz = vel.x / sp, vel.z / sp
			local along = dvx * ux + dvz * uz
			local px, pz = dvx - along * ux, dvz - along * uz
			local plen = hypot2(px, pz)
			if plen > turnAccel * dt then
				px *= (turnAccel * dt) / plen
				pz *= (turnAccel * dt) / plen
			end
			local a = clamp(along, -accel * dt, accel * dt)
			dvx = a * ux + px
			dvz = a * uz + pz
		else
			local len = hypot2(dvx, dvz)
			if len > accel * dt then
				dvx *= (accel * dt) / len
				dvz *= (accel * dt) / len
			end
		end
		vel.x += dvx
		vel.z += dvz
		pos.x += vel.x * dt
		pos.z += vel.z * dt
	end

	-- stay inside own half
	local depth = clamp(sgn * pos.z, T.NET_CLEARANCE, COURT.halfLength + T.HALF_MARGIN_BACK)
	if depth ~= sgn * pos.z then
		pos.z = sgn * depth
		vel.z = 0
	end
	local wide = COURT.halfWidthSingles + T.HALF_MARGIN_X
	if math.abs(pos.x) > wide then
		pos.x = sign(pos.x) * wide
		vel.x = 0
	end

	-- ----- stamina and fatigue -----
	local running = hypot2(vel.x, vel.z)
	if not diving then
		if charging then
			stamina -= T.CHARGE_DRAIN * cost * dt
		else
			stamina += regenPerSecond(stats, fatigue) * staminaRegenMul * dt
		end
	end
	if running > T.MOVING_SPEED then
		fatigue += T.FATIGUE_BUILD * (running / T.BASE_TOP_SPEED) * cost * dt
	else
		fatigue -= T.FATIGUE_DECAY * dt
	end

	-- ----- facing: turn toward the shuttle when it is on this side, else toward the net -----
	local onMySide = sgn * shuttle.pos.z > 0
	local want = if onMySide then clamp(math.atan2(shuttle.pos.x - pos.x, (shuttle.pos.z - pos.z) * -sgn), -T.FACING_LIMIT, T.FACING_LIMIT) else 0
	local turn = T.TURN_RATE * T.BODY_TURN[stats.body] * dt

	p.pos = pos
	p.vel = vel
	p.facing += clamp(want - p.facing, -turn, turn)
	p.staminaNow = clamp(stamina, 0, 1)
	p.fatigue = clamp(fatigue, 0, 1)

	-- ----- swing: starts on release / net shot / basic swing, lasts SWING_WINDOW; a dive gets one lift -----
	if swing == nil and cooldown <= 0 and not (diving and diveSwung) then
		local shot: ShotType? = intent.release
		if shot == nil then
			if intent.netShot then
				shot = "net"
			elseif intent.basicSwing then
				shot = "basic"
			end
		end
		if shot then
			local flat = shot == "basic" or shot == "net"
			local started: Swing = {
				t = 0,
				shot = if diving then "clear" else shot,
				lift = diving,
				best = nil,
				charge = if diving then T.DIVE_LIFT_CHARGE elseif flat then 0 else chargeLevel(p, intent.chargeTime),
				basic = if shot == "basic" and not diving then intent.basicSwing else nil,
				grade = if diving then nil else intent.grade,
			}
			swing = started
			if diving then
				diveSwung = true
			end
			cooldown = T.SWING_COOLDOWN * (if gear then 1 - gear.swing else 1)
		end
	end
	local serving = isServe(if swing then swing.shot else nil) or isServe(intent.charging) or isServe(intent.release)
	p.racketHead = racketHeadFor(p, intent.racket.x, intent.racket.y, serving, diving)

	local hit: HitResult? = nil
	if swing then
		local prev: Vec3 = {
			x = shuttle.pos.x - shuttle.vel.x * dt,
			y = shuttle.pos.y - shuttle.vel.y * dt,
			z = shuttle.pos.z - shuttle.vel.z * dt,
		}
		local d, point = nearest(p.racketHead, prev, shuttle.pos)
		local radius = T.HIT_RADIUS_BASE + clamp(assist, 0, 1) * T.HIT_RADIUS_ASSIST + (if diving then T.DIVE_RADIUS_BONUS else 0)
		-- lunge: running at the net, a racket that reaches further forward may catch what the normal reach misses
		local lungeHead: Vec3 = {
			x = p.racketHead.x,
			y = p.racketHead.y,
			z = p.racketHead.z - sgn * T.LUNGE_REACH * (T.heightOf(stats) / T.HEIGHT_REF),
		}
		if not diving and -sgn * vel.z > T.LUNGE_MIN_SPEED then
			local ld, lpoint = nearest(lungeHead, prev, shuttle.pos)
			if ld <= radius and (swing.lungeBest == nil or ld < swing.lungeBest.d) then
				swing.lungeBest = { d = ld, pos = lpoint, flick = { x = intent.racketVel.x, y = intent.racketVel.y }, rx = intent.racket.x }
			end
		end
		local resolve = false
		if d <= radius then
			-- contact is the closest approach: keep the best frame and resolve once the shuttle starts moving away
			if swing.best == nil or d < swing.best.d then
				swing.best = { d = d, pos = point, flick = { x = intent.racketVel.x, y = intent.racketVel.y }, rx = intent.racket.x }
			else
				resolve = true
			end
		elseif swing.best then
			resolve = true
		end
		swing.t += dt
		if swing.t >= T.SWING_WINDOW then
			resolve = true
		end
		if resolve then
			if swing.best == nil and swing.lungeBest then -- only the lunge reached it: take the hit, pay the recovery delay
				swing.best = swing.lungeBest
				lungeDur = T.SWING_WINDOW + T.LUNGE_RECOVERY * recMul
				lungeT = lungeDur
				p.racketHead = lungeHead
			end
			if swing.best then
				hit = makeHit(p, swing, swing.best, doubles, gear)
			end
			swing = nil
		end
	end

	-- the dive is over: down, with get-up presses set by recovery
	local fellDown = p0.action ~= "down" and (p.diveT or 0) > 0 and diveT == 0
	local action: PlayerAction = if charging then "charging" elseif running > T.MOVING_SPEED or mlen >= T.MOVE_DEADZONE then "moving" else "idle"
	if pos.y > 0 then
		action = "airborne"
	end
	if swing then
		action = "swinging"
	end
	if diving then
		action = "diving"
	end
	if fellDown then
		action = "down"
		p.getUpPressesLeft = math.max(T.GET_UP_MIN, math.floor(T.GET_UP_BASE - T.GET_UP_PER_RECOVERY * stats.recovery + 0.5))
		p.vel = { x = 0, y = 0, z = 0 }
		swing = nil
	end
	if hadSwing and swing == nil then
		recoverT = T.RECOVER_TIME
	end

	-- ----- footwork label for animation: lunge > split > chasse/crossover > recover -----
	local spd = hypot2(p.vel.x, p.vel.z)
	local kind: Footwork.Footwork = "none"
	local phase = 0
	local cycle = p.fwCycle or 0
	if action == "diving" or action == "down" then
		-- no footwork while diving or down
	elseif lungeT > 0 then
		kind = "lunge"
		phase = 1 - lungeT / lungeDur
	elseif splitT > 0 then
		kind = "split"
		phase = 1 - splitT / splitDur
	elseif spd > T.FOOTWORK_MIN_SPEED then
		if sgn * p.vel.z > T.CROSSOVER_MIN_SPEED then
			kind = "crossover"
		elseif spd <= T.CHASSE_MAX_SPEED and math.abs(p.vel.x) / spd >= T.CHASSE_SIDEWAYS then
			kind = "chasse"
		end
		if kind ~= "none" then
			cycle = (cycle + (spd * dt) / T.CHASSE_STEP_LENGTH) % 1
			phase = cycle
		end
	end
	if kind == "none" and recoverT > 0 and mlen < T.MOVE_DEADZONE and action ~= "down" then
		kind = "recover"
		phase = 1 - recoverT / T.RECOVER_TIME
	end
	local aim: { x: number, z: number }
	if kind == "recover" then
		aim = { x = 0 - pos.x, z = sgn * T.ASSIST_HOME_DEPTH - pos.z }
	elseif spd > 0.3 then
		aim = { x = p.vel.x, z = p.vel.z }
	else
		aim = { x = 0, z = -sgn }
	end
	local aimLen = hypot2(aim.x, aim.z)
	if aimLen == 0 then
		aimLen = 1
	end
	p.fw = { kind = kind, phase = clamp(phase, 0, 1), dir = { x = aim.x / aimLen, z = aim.z / aimLen } }
	p.fwCycle = cycle
	p.fwIncoming = incomingNow
	p.splitT = splitT
	p.splitDur = splitDur
	p.boostT = boostT
	p.lungeT = lungeT
	p.lungeDur = lungeDur
	p.recoverT = recoverT

	p.action = action
	p.swing = swing
	p.swingCooldown = cooldown
	p.diveT = diveT
	p.diveDir = diveDir
	p.diveSwung = diveSwung
	return { player = p, hit = hit }
end

return Sim
