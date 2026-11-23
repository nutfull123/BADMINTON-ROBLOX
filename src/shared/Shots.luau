--!strict
-- Shot launch: turns a contact (shot, charge, flick, perfect) into a shuttle state by searching for the
-- launch speed (or angle) whose predicted landing is the target. Port of the web repo's src/sim/shots.ts.
-- Pure Luau, no Roblox globals.
local EquipmentTuning = require("./EquipmentTuning")
local Physics = require("./Physics")
local Tuning = require("./Tuning")
local Types = require("./Types")

type Gear = Types.Gear
type ShotType = Types.ShotType
type ShuttleState = Types.ShuttleState
type Side = Types.Side
type Stats = Types.Stats
type Vec3 = Types.Vec3

local COURT, predictLanding = Physics.COURT, Physics.predictLanding
local T = Tuning

local Shots = {}

-- The one source of randomness for the sim. nothing in src/shared calls the built-in Luau random, so the
-- default is a small clock-seeded LCG (the web used Math.random); the game or a test pins it with setRandom.
local lcgState = (os.time() * 1000003 + math.floor(os.clock() * 1e6)) % 4294967296
function Shots.defaultRandom(): number
	lcgState = (1664525 * lcgState + 1013904223) % 4294967296
	return lcgState / 4294967296
end

local rng: () -> number = Shots.defaultRandom
-- Tests (and replays) can pin the randomness. rng() = 0.5 means "no spread".
function Shots.setRandom(f: () -> number)
	rng = f
end
-- The current source, for the rare caller that needs a roll of its own (Rally's string snap).
function Shots.random(): number
	return rng()
end
local function jitter(): number
	return rng() * 2 - 1
end

local function clamp(v: number, lo: number, hi: number): number
	return math.min(hi, math.max(lo, v))
end
local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end
local function rad(d: number): number
	return (d * math.pi) / 180
end

export type LaunchInput = {
	shot: ShotType,
	side: Side,
	contact: Vec3,
	flick: { x: number, y: number }, -- racketVel at contact
	charge: number, -- 0..1
	perfect: boolean,
	weak: boolean, -- wrong-side basic swing
	stats: Stats,
	doubles: boolean?, -- a doubles serve must land in front of the doubles long service line
	gear: Gear?, -- equipment and shuttle wear; nil = none (every number below stays as it was)
}

function Shots.launchShuttle(i: LaunchInput): ShuttleState
	local side, contact, charge, stats = i.side, i.contact, i.charge, i.stats
	local sgn = if side == "near" then 1 else -1 -- player's right is +x for near; the net is at -sgn * z
	local spread = if i.perfect then T.PERFECT_SPREAD else 1
	local gear = i.gear
	-- gear: power and a broken string scale the speed, control (and touch on net and drop) shrink the random
	-- spread, a worn shuttle widens it
	local speedMul = 1
	local drag: number? = nil
	if gear then
		speedMul = (1 + gear.power) * gear.repulsion
		local touchy = i.shot == "net" or i.shot == "drop"
		spread *= (1 - gear.control) * (if touchy then 1 - gear.touch else 1) * (1 + EquipmentTuning.WOBBLE_SPREAD_MAX * gear.wobble)
		drag = gear.drag
	end
	local cap = T.SPEED_CAP * (1 + (stats.power - T.STAT_MAX / 2) * T.SPEED_CAP_POWER_SPAN) * speedMul
	local az = clamp(i.flick.x / T.FLICK_FULL, -1, 1) * T.FLICK_MAX_ANGLE + jitter() * T.RANDOM_SPREAD_ANGLE * spread
	local mine = sgn * contact.z -- contact depth on the hitter's own side of the net
	local serve = i.shot == "serveShort" or i.shot == "serveLong"
	local back = if i.doubles == true and serve then COURT.longServiceLineDoubles else COURT.halfLength -- deepest legal landing
	local flatten = if i.perfect then T.PERFECT_FLATTEN else 0
	local function deg(list: { number }): { number }
		local out = {}
		for k, d in list do
			out[k] = rad(d) - flatten
		end
		return out
	end

	local function velocity(speed: number, elev: number): Vec3
		local h = speed * math.cos(elev)
		return { x = sgn * h * math.sin(az), y = speed * math.sin(elev), z = -sgn * h * math.cos(az) }
	end
	-- forward distance (toward the opponent, along z) the shuttle covers before landing; -Infinity if the net stops it
	local function reach(speed: number, elev: number): number
		local l = predictLanding({ pos = contact, vel = velocity(speed, elev), drag = drag })
		return if l then sgn * (contact.z - l.z) else -math.huge
	end
	-- forward distance needed to land `depth` metres past the net (the jitter is the non-perfect depth error)
	local function target(depth: number): number
		return mine + clamp(depth + jitter() * T.RANDOM_SPREAD_DEPTH * spread, 0.2, back)
	end

	local function bisect(f: (number) -> number, lo: number, hi: number, want: number): number
		for _ = 1, T.SOLVE_ITERATIONS do
			local mid = (lo + hi) / 2
			if f(mid) < want then
				lo = mid
			else
				hi = mid
			end
		end
		return hi -- hi always satisfies f(hi) >= want (or is the bound), so it never lands on the net side of the jump
	end
	-- try each launch angle, solve the speed; the first within tolerance wins, else the closest
	local function bySpeed(elevs: { number }, want: number): ShuttleState
		local best = { err = math.huge, speed = cap / 2, elev = elevs[#elevs] }
		for _, elev in elevs do
			local speed = bisect(function(v)
				return reach(v, elev)
			end, T.SPEED_MIN, cap, want)
			local err = math.abs(reach(speed, elev) - want)
			if err < T.SOLVE_TOLERANCE then
				best = { err = err, speed = speed, elev = elev }
				break
			end
			if err < best.err then
				best = { err = err, speed = speed, elev = elev }
			end
		end
		return { pos = contact, vel = velocity(best.speed, best.elev), drag = drag }
	end
	-- fixed speed, solve the angle (smash, kill)
	local function byAngle(speed: number, want: number): ShuttleState
		local elev = bisect(function(e)
			return reach(speed, e)
		end, rad(T.ANGLE_SEARCH_MIN_DEG), rad(T.ANGLE_SEARCH_MAX_DEG), want)
		return { pos = contact, vel = velocity(speed, elev), drag = drag }
	end

	local shot = i.shot
	if shot == "clear" then
		return bySpeed(deg(T.CLEAR_ELEVATIONS_DEG), target(COURT.halfLength - lerp(T.CLEAR_DEPTH_NEAR, T.CLEAR_DEPTH_FAR, charge)))
	elseif shot == "drop" then
		return bySpeed(deg(T.DROP_ELEVATIONS_DEG), target(lerp(T.DROP_DEPTH_MIN, T.DROP_DEPTH_MAX, charge)))
	elseif shot == "smash" then
		local speed = math.min(
			T.SMASH_SPEED_HARD_CAP,
			lerp(T.SMASH_SPEED_MIN, T.SMASH_SPEED_MAX, charge)
				* (1 + (stats.power - T.STAT_MAX / 2) * T.SMASH_POWER_SPAN)
				* (if i.perfect then T.SMASH_PERFECT_BONUS else 1)
				* speedMul
		)
		local steep = clamp((contact.y - T.SMASH_STEEP_FROM) / (T.SMASH_STEEP_TO - T.SMASH_STEEP_FROM), 0, 1)
		return byAngle(speed, target(lerp(T.SMASH_DEPTH_FLAT, T.SMASH_DEPTH_STEEP, steep)))
	elseif shot == "basic" then
		if i.weak then
			return bySpeed(deg(T.WEAK_ELEVATIONS_DEG), target(T.WEAK_DEPTH))
		end
		return bySpeed(deg(T.BASIC_ELEVATIONS_DEG), target(T.BASIC_DEPTH))
	elseif shot == "net" then
		if i.flick.y >= T.PUSH_FLICK_UP then
			return bySpeed(deg(T.PUSH_ELEVATIONS_DEG), target(T.PUSH_DEPTH))
		end
		if contact.y > T.NET_TAPE_HEIGHT then
			return byAngle(T.KILL_SPEED, target(T.KILL_DEPTH))
		end
		return bySpeed(deg(T.TUMBLE_ELEVATIONS_DEG), target(T.TUMBLE_DEPTH))
	elseif shot == "serveShort" then
		return bySpeed(deg(T.SERVE_SHORT_ELEVATIONS_DEG), target(COURT.shortServiceLine + lerp(T.SERVE_SHORT_PAST_LINE_MIN, T.SERVE_SHORT_PAST_LINE_MAX, charge)))
	end
	-- serveLong
	return bySpeed(deg(T.SERVE_LONG_ELEVATIONS_DEG), target(back - lerp(T.SERVE_LONG_FROM_LINE_MIN, T.SERVE_LONG_FROM_LINE_MAX, charge)))
end

return Shots
