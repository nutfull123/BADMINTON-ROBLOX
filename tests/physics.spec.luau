--!strict
-- Ported one to one from the web repo's src/physics/index.test.ts.
local T = require("./t")
local Physics = require("../src/shared/Physics")
local Types = require("../src/shared/Types")

type ShuttleState = Types.ShuttleState
type ShuttleEvent = Types.ShuttleEvent

local COURT, isInCourt, isInServiceBox, isInSingles, predictLanding, serviceBox, stepShuttle =
	Physics.COURT, Physics.isInCourt, Physics.isInServiceBox, Physics.isInSingles, Physics.predictLanding, Physics.serviceBox, Physics.stepShuttle

local function speed(s: ShuttleState): number
	return math.sqrt(s.vel.x ^ 2 + s.vel.y ^ 2 + s.vel.z ^ 2)
end

local function v(x: number, y: number, z: number)
	return { x = x, y = y, z = z }
end

local function fly(s: ShuttleState, maxT: number?, dt: number?): (ShuttleState, ShuttleEvent)
	local limit = maxT or 10
	local h = dt or 1 / 120
	local t = 0
	while t < limit do
		local r = stepShuttle(s, h)
		s = r.state
		if r.event.kind ~= "none" then
			return s, r.event
		end
		t += h
	end
	return s, { kind = "none" }
end

T.describe("flight", function()
	T.it("speed approaches 6.8 m/s falling from rest", function()
		local s: ShuttleState = { pos = v(0, 500, 3), vel = v(0, 0, 0) }
		for _ = 1, 120 * 5 do
			s = stepShuttle(s, 1 / 120).state
		end
		T.truthy(speed(s) > 6.7, "speed > 6.7")
		T.truthy(speed(s) < 6.9, "speed < 6.9")
	end)
	T.it("an 80 m/s smash is below 40 m/s after 0.3 s", function()
		local s: ShuttleState = { pos = v(0, 3, 3), vel = v(0, 0, -80) }
		for _ = 1, 36 do
			s = stepShuttle(s, 1 / 120).state
		end
		T.truthy(speed(s) < 40, "speed < 40")
	end)
	-- 25 m/s only reaches z ~ -2 with vt = 6.8 (checked with a 1e-5 s reference); 50 m/s is a real clear.
	T.it("a 50 m/s 50-degree clear from z = 6 lands at z < -4", function()
		local a = (50 * math.pi) / 180
		local s, event = fly({ pos = v(0, 2.5, 6), vel = v(0, 50 * math.sin(a), -50 * math.cos(a)) })
		T.eq(event.kind, "floor")
		T.truthy(s.pos.z < -4, "z < -4")
	end)
end)

T.describe("net and floor", function()
	T.it("a low shot hits the net", function()
		local _, event = fly({ pos = v(0, 1, 3), vel = v(0, 2, -12) })
		T.eq(event.kind, "net")
	end)
	T.it("passes over the net and outside the posts", function()
		local _, e1 = fly({ pos = v(0, 3, 3), vel = v(0, 0, -10) })
		T.eq(e1.kind, "floor")
		local _, e2 = fly({ pos = v(3.5, 1, 3), vel = v(0, 0, -10) })
		T.eq(e2.kind, "floor")
	end)
	T.it("floor contact is interpolated inside the substep", function()
		local r = stepShuttle({ pos = v(1, 0.01, 2), vel = v(0, -6, -3) }, 1 / 60)
		T.eq(r.event.kind, "floor")
		if r.event.kind == "floor" then
			T.near(r.event.at.y, 0, 5e-7, "at.y") -- toBeCloseTo(0, 6)
			T.truthy(r.event.at.z < 2, "z < 2")
			T.truthy(r.event.at.z > 1.99, "z > 1.99")
		end
	end)
end)

T.describe("predictLanding", function()
	T.it("matches the simulated floor point within 1 cm", function()
		local start: ShuttleState = { pos = v(0.5, 2.2, 5), vel = v(1, 12, -14) }
		local p = predictLanding(start)
		T.truthy(p ~= nil, "prediction")
		local _, event = fly(start, 10, 1 / 60)
		T.eq(event.kind, "floor")
		if event.kind == "floor" and p ~= nil then
			T.truthy(math.sqrt((p.x - event.at.x) ^ 2 + (p.z - event.at.z) ^ 2) < 0.01, "within 1 cm")
		end
	end)
	T.it("is null when the shuttle hits the net", function()
		T.eq(predictLanding({ pos = v(0, 1, 3), vel = v(0, 2, -12) }), nil)
	end)
end)

T.describe("court", function()
	T.it("singles: lines are in, per side", function()
		T.eq(isInSingles(v(2.59, 0, 6.7), "near"), true)
		T.eq(isInSingles(v(-2.59, 0, -6.7), "far"), true)
		T.eq(isInSingles(v(2.6, 0, 3), "near"), false)
		T.eq(isInSingles(v(0, 0, 6.71), "near"), false)
		T.eq(isInSingles(v(0, 0, -3), "near"), false)
		T.eq(isInSingles(v(0, 0, 3), "far"), false)
	end)
	T.it("service box, near receiver: right is +x", function()
		T.eq(isInServiceBox(v(1, 0, 4), "near", "right"), true)
		T.eq(isInServiceBox(v(-1, 0, 4), "near", "right"), false)
		T.eq(isInServiceBox(v(-1, 0, 4), "near", "left"), true)
		T.eq(isInServiceBox(v(1, 0, 4), "near", "left"), false)
		T.eq(isInServiceBox(v(1, 0, 1.97), "near", "right"), false)
		T.eq(isInServiceBox(v(1, 0, 1.98), "near", "right"), true)
		T.eq(isInServiceBox(v(1, 0, -4), "near", "right"), false)
	end)
	T.it("service box, far receiver: right is -x", function()
		T.eq(isInServiceBox(v(-1, 0, -4), "far", "right"), true)
		T.eq(isInServiceBox(v(1, 0, -4), "far", "right"), false)
		T.eq(isInServiceBox(v(1, 0, -4), "far", "left"), true)
		T.eq(isInServiceBox(v(-1, 0, -4), "far", "left"), false)
		T.eq(isInServiceBox(v(-1, 0, -1.97), "far", "right"), false)
		T.eq(isInServiceBox(v(-1, 0, -6.71), "far", "right"), false)
		T.eq(COURT.shortServiceLine, 1.98)
	end)
end)

T.describe("doubles court", function()
	T.it("rally court is the full doubles width; serve box is wider but ends at the doubles long service line", function()
		T.eq(isInCourt(v(2.9, 0, -4), "far", true), true)
		T.eq(isInCourt(v(2.9, 0, -4), "far", false), false)
		T.eq(isInCourt(v(0, 0, 6.5), "near", true), true)
		-- serve: 6.3 m deep is in for singles, out (long) for doubles; 2.9 m wide is out for singles, in for doubles
		T.eq(isInServiceBox(v(-1, 0, -6.3), "far", "right", false), true)
		T.eq(isInServiceBox(v(-1, 0, -6.3), "far", "right", true), false)
		T.eq(isInServiceBox(v(-2.9, 0, -4), "far", "right", true), true)
		T.eq(isInServiceBox(v(-2.9, 0, -4), "far", "right", false), false)
		local b = serviceBox("near", "left", true)
		T.eq(b.xMin, -3.05)
		T.eq(b.xMax, 0)
		T.eq(b.zMin, 1.98)
		T.eq(b.zMax, 5.94)
	end)
end)
