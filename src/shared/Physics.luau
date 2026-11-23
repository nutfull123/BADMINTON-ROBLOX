--!strict
-- Pure shuttle physics and court geometry. Port of the web repo's src/physics/index.ts. No Roblox globals.
local Types = require("./Types")

type ServiceCourt = Types.ServiceCourt
type ShuttleEvent = Types.ShuttleEvent
type ShuttleState = Types.ShuttleState
type Side = Types.Side
type Vec3 = Types.Vec3

local Physics = {}

Physics.COURT = table.freeze({
	halfLength = 6.7,
	halfWidthSingles = 2.59,
	halfWidthDoubles = 3.05,
	shortServiceLine = 1.98,
	longServiceLineDoubles = 5.94, -- doubles serve must land in front of this (0.76 m inside the back line)
	netHeightCentre = 1.524,
	netHeightPost = 1.55,
})
local COURT = Physics.COURT

local G = 9.81
local VT = 6.8 -- real shuttle terminal speed
local K = G / (VT * VT)
local MAX_SUB = 1 / 240
local NET_HALF_WIDTH = 3.05

local function netTop(x: number): number
	return COURT.netHeightCentre + ((COURT.netHeightPost - COURT.netHeightCentre) * math.abs(x)) / NET_HALF_WIDTH
end

local function lerp(a: Vec3, b: Vec3, t: number): Vec3
	return {
		x = a.x + (b.x - a.x) * t,
		y = a.y + (b.y - a.y) * t,
		z = a.z + (b.z - a.z) * t,
	}
end

function Physics.stepShuttle(s: ShuttleState, dt: number): { state: ShuttleState, event: ShuttleEvent }
	local n = math.max(1, math.ceil(dt / MAX_SUB - 1e-9))
	local h = dt / n
	local pos, vel = s.pos, s.vel
	local drag = s.drag
	local k = K * (drag or 1)
	for _ = 1, n do
		local sp = math.sqrt(vel.x * vel.x + vel.y * vel.y + vel.z * vel.z)
		-- semi-implicit Euler: update velocity first, then position with the new velocity
		local nv: Vec3 = {
			x = vel.x - k * sp * vel.x * h,
			y = vel.y - (G + k * sp * vel.y) * h,
			z = vel.z - k * sp * vel.z * h,
		}
		local np: Vec3 = { x = pos.x + nv.x * h, y = pos.y + nv.y * h, z = pos.z + nv.z * h }

		if (pos.z > 0 and np.z <= 0) or (pos.z < 0 and np.z >= 0) then
			local c = lerp(pos, np, pos.z / (pos.z - np.z))
			if math.abs(c.x) <= NET_HALF_WIDTH and c.y > 0 and c.y < netTop(c.x) then
				return { state = { pos = c, vel = nv, drag = drag }, event = { kind = "net" } }
			end
		end
		if np.y <= 0 then
			local at = lerp(pos, np, pos.y / (pos.y - np.y))
			at.y = 0
			return { state = { pos = at, vel = nv, drag = drag }, event = { kind = "floor", at = at } }
		end
		pos = np
		vel = nv
	end
	return { state = { pos = pos, vel = vel, drag = drag }, event = { kind = "none" } }
end

-- nil if it hits the net (or has not landed within 5 s).
function Physics.predictLanding(s: ShuttleState): Vec3?
	local t = 0
	while t < 5 do
		local r = Physics.stepShuttle(s, MAX_SUB)
		if r.event.kind == "floor" then
			return r.event.at
		end
		if r.event.kind == "net" then
			return nil
		end
		s = r.state
		t += MAX_SUB
	end
	return nil
end

-- Positive z-distance from the net into `side`'s half, so near and far share one check.
local function depth(at: Vec3, side: Side): number
	return if side == "near" then at.z else -at.z
end

function Physics.isInCourt(at: Vec3, side: Side, doubles: boolean): boolean
	local d = depth(at, side)
	local halfW = if doubles then COURT.halfWidthDoubles else COURT.halfWidthSingles
	return d >= 0 and d <= COURT.halfLength and math.abs(at.x) <= halfW
end

function Physics.isInSingles(at: Vec3, side: Side): boolean
	local d = depth(at, side)
	return d >= 0 and d <= COURT.halfLength and math.abs(at.x) <= COURT.halfWidthSingles
end

-- World-axis bounds of `side`'s singles service court (lines included). Own right is +x for near, -x for far.
-- Doubles: full doubles width but only back to the doubles long service line (BWF Law 1, Diagram A).
function Physics.serviceBox(
	side: Side,
	court: ServiceCourt,
	doubles: boolean?
): { xMin: number, xMax: number, zMin: number, zMax: number }
	local isDoubles = doubles == true
	local plusX = (side == "near") == (court == "right")
	local halfW = if isDoubles then COURT.halfWidthDoubles else COURT.halfWidthSingles
	local back = if isDoubles then COURT.longServiceLineDoubles else COURT.halfLength
	local xMin, xMax = if plusX then 0 else -halfW, if plusX then halfW else 0
	local zMin, zMax = if side == "near" then COURT.shortServiceLine else -back, if side == "near" then back else -COURT.shortServiceLine
	return { xMin = xMin, xMax = xMax, zMin = zMin, zMax = zMax }
end

function Physics.isInServiceBox(at: Vec3, receiverSide: Side, court: ServiceCourt, doubles: boolean?): boolean
	local b = Physics.serviceBox(receiverSide, court, doubles)
	return at.x >= b.xMin and at.x <= b.xMax and at.z >= b.zMin and at.z <= b.zMax
end

return Physics
