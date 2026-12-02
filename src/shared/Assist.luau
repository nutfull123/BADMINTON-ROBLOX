--!strict
-- Demo assists: auto racket, move pull and full auto-move. Port of the web repo's src/sim/assist.ts.
-- Pure Luau: no Roblox globals.
local Physics = require("./Physics")
local Tuning = require("./Tuning")
local Types = require("./Types")

type AimView = Types.AimView
type Intent = Types.Intent
type PlayerState = Types.PlayerState
type ShuttleState = Types.ShuttleState
type Side = Types.Side
type Vec3 = Types.Vec3

local predictLanding, stepShuttle = Physics.predictLanding, Physics.stepShuttle
local T = Tuning

export type AssistMode = "easy" | "normal" | "pro" | "timing"
export type Intercept = { pos: Vec3, time: number }

local Assist = {}

local function clamp(v: number, lo: number, hi: number): number
	return math.min(hi, math.max(lo, v))
end
local function sgnOf(s: Side): number
	return if s == "near" then 1 else -1
end

-- Inverse of racketHeadFor in Sim: the racket input that puts the head closest to `target`.
function Assist.racketInputFor(p: PlayerState, target: Vec3): { x: number, y: number }
	local h = T.heightOf(p.stats)
	local lateral = T.REACH_LATERAL_BASE + T.REACH_LATERAL_PER_M * (h - T.HEIGHT_REF)
	local top = h * T.RACKET_TOP_FACTOR + T.RACKET_TOP_OFFSET
	return {
		x = clamp(((target.x - p.pos.x) * sgnOf(p.side)) / lateral, -1, 1),
		y = clamp(((target.y - p.pos.y - T.RACKET_LOW) / (top - T.RACKET_LOW)) * 2 - 1, -1, 1),
	}
end
local racketInputFor = Assist.racketInputFor

-- The racket reaches about this far from the shoulder (sideways reach plus a bit of forward and vertical play).
local AIM_REACH_EXTRA = 0.3
local SHOULDER_FACTOR = 0.82 -- shoulder height as a fraction of body height
function Assist.reachCentre(p: PlayerState): Vec3
	return { x = p.pos.x, y = p.pos.y + T.heightOf(p.stats) * SHOULDER_FACTOR, z = p.pos.z }
end
function Assist.aimReach(p: PlayerState): number
	return T.REACH_LATERAL_BASE + T.REACH_LATERAL_PER_M * (T.heightOf(p.stats) - T.HEIGHT_REF) + AIM_REACH_EXTRA
end

-- FPS-style aim: the point on the camera ray closest to the reach centre, pulled back to the reach if it is farther.
-- With the crosshair on the shuttle and the shuttle in reach, the racket head ends up at (or right next to) the shuttle.
function Assist.racketFromAim(p: PlayerState, origin: Vec3, dir: Vec3): { x: number, y: number }
	local c = Assist.reachCentre(p)
	local t = math.max(0, (c.x - origin.x) * dir.x + (c.y - origin.y) * dir.y + (c.z - origin.z) * dir.z)
	local px, py, pz = origin.x + dir.x * t - c.x, origin.y + dir.y * t - c.y, origin.z + dir.z * t - c.z
	local len = math.sqrt(px * px + py * py + pz * pz)
	if len == 0 then
		len = 1
	end
	local k = math.min(1, Assist.aimReach(p) / len)
	return racketInputFor(p, { x = c.x + px * k, y = c.y + py * k, z = c.z + pz * k })
end

local function incoming(p: PlayerState, s: ShuttleState): boolean
	return sgnOf(p.side) * s.vel.z > T.ASSIST_INCOMING_SPEED
end

-- Where the incoming shuttle crosses the racket plane (stepShuttle look-ahead) and predicted seconds until
-- crossing, or nil when nothing is coming.
function Assist.intercept(p: PlayerState, shuttle: ShuttleState): Intercept?
	if not incoming(p, shuttle) then
		return nil
	end
	local sgn = sgnOf(p.side)
	local planeZ = p.pos.z - sgn * T.RACKET_FORWARD -- fixed in front of the feet whatever the racket input
	local function gap(z: number): number -- > 0 while the plane is still ahead of the shuttle
		return sgn * (planeZ - z)
	end
	if gap(shuttle.pos.z) <= 0 then
		return { pos = shuttle.pos, time = 0 }
	end
	local s = shuttle
	local t = 0
	while t < T.ASSIST_LOOKAHEAD do
		local r = stepShuttle(s, T.ASSIST_LOOKAHEAD_STEP)
		local state = r.state
		if r.event.kind ~= "none" then
			return { pos = state.pos, time = t + T.ASSIST_LOOKAHEAD_STEP } -- shortcut: lands or hits the net first
		end
		if gap(state.pos.z) <= 0 then
			local f = gap(s.pos.z) / (gap(s.pos.z) - gap(state.pos.z))
			return {
				pos = {
					x = s.pos.x + (state.pos.x - s.pos.x) * f,
					y = s.pos.y + (state.pos.y - s.pos.y) * f,
					z = planeZ,
				},
				time = t + f * T.ASSIST_LOOKAHEAD_STEP,
			}
		end
		s = state
		t += T.ASSIST_LOOKAHEAD_STEP
	end
	return { pos = s.pos, time = t }
end
local intercept = Assist.intercept

-- On-screen racket aid: racket.x > 0 (own right for near, own right for far) is the forehand side. The target is
-- the live shuttle while it travels toward this player (not a prediction), so it can be met anywhere in the air.
function Assist.aimView(p: PlayerState, shuttle: ShuttleState, assist: number): AimView
	local target: Vec3? = if sgnOf(p.side) * shuttle.vel.z > 0 then shuttle.pos else nil
	local h = p.racketHead
	local reach = T.HIT_RADIUS_BASE + clamp(assist, 0, 1) * T.HIT_RADIUS_ASSIST -- same radius as the sim's hit test
	local onTarget = false
	if target then
		local dx, dy, dz = target.x - h.x, target.y - h.y, target.z - h.z
		onTarget = math.sqrt(dx * dx + dy * dy + dz * dz) <= reach
	end
	return {
		racket = h,
		target = target,
		side = if sgnOf(p.side) * (h.x - p.pos.x) >= 0 then "forehand" else "backhand",
		onTarget = onTarget,
	}
end

function Assist.autoRacket(p: PlayerState, shuttle: ShuttleState): { x: number, y: number }
	local hit = intercept(p, shuttle)
	return if hit then racketInputFor(p, hit.pos) else { x = 0, y = 0 }
end

function Assist.moveToward(p: PlayerState, target: Vec3, strength: number): { x: number, z: number }
	local dx, dz = target.x - p.pos.x, target.z - p.pos.z
	local d = math.sqrt(dx * dx + dz * dz)
	if d < 1e-6 then
		return { x = 0, z = 0 }
	end
	local mag = clamp(strength, 0, 1) * math.min(1, d / T.ASSIST_SLOW_RADIUS)
	return { x = (dx / d) * mag, z = (dz / d) * mag }
end

-- pro: unchanged. Others: racket position is automatic (the human's flick still aims the shot).
function Assist.applyAssist(intent: Intent, p: PlayerState, shuttle: ShuttleState, mode: AssistMode): Intent
	if mode == "pro" then
		return intent
	end
	local nextIntent: Intent = table.clone(intent)
	nextIntent.racket = Assist.autoRacket(p, shuttle)
	if mode == "normal" then
		return nextIntent
	end
	local landing = if incoming(p, shuttle) then predictLanding(shuttle) else nil
	if mode == "timing" then
		local home: Vec3 = { x = 0, y = 0, z = sgnOf(p.side) * T.ASSIST_HOME_DEPTH }
		nextIntent.move = Assist.moveToward(p, landing or home, 1)
	elseif landing then
		local pull = Assist.moveToward(p, landing, T.ASSIST_PULL)
		nextIntent.move = { x = intent.move.x + pull.x, z = intent.move.z + pull.z }
	end
	return nextIntent
end

return Assist
