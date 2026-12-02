--!strict
local T = require("./t")
local Physics = require("../src/shared/Physics")
local ShotControl = require("../src/shared/ShotControl")
local Shots = require("../src/shared/Shots")
local Sim = require("../src/shared/Sim")
local Tuning = require("../src/shared/Tuning")
local Types = require("../src/shared/Types")

local stats: Types.Stats = { gender = "male", body = "balanced", speed = 5, power = 5, recovery = 5, stamina = 5 }
local headH = Tuning.heightOf(stats) -- 1.78 m

local function playerAt(side: Types.Side, x: number, z: number, stamina: number?): Types.PlayerState
	local p = Sim.createPlayer(stats, side, { x = x, y = 0, z = z })
	if stamina ~= nil then
		p.staminaNow = stamina
	end
	return p
end

T.describe("ShotControl.resolveShot", function()
	local near = playerAt("near", 0, 3.0)
	local far = playerAt("far", 0, -3.0)

	T.it("maps serve buttons to short and long serves", function()
		T.eq(ShotControl.resolveShot("soft", near, nil, true).shot, "serveShort")
		T.eq(ShotControl.resolveShot("lift", near, nil, true).shot, "serveLong")
		T.eq(ShotControl.resolveShot("attack", near, nil, true).shot, "serveLong")
	end)

	T.it("maps Lift to clear regardless of height or depth", function()
		T.eq(ShotControl.resolveShot("lift", near, { x = 0, y = 0.6, z = 1.0 }, false).shot, "clear")
		T.eq(ShotControl.resolveShot("lift", near, { x = 0, y = 2.6, z = 4.0 }, false).shot, "clear")
	end)

	T.it("maps Soft to net inside front court below tape, else drop", function()
		-- front court (|z| <= 1.98) and below net tape (y < 1.524) -> net
		T.eq(ShotControl.resolveShot("soft", near, { x = 0, y = 1.2, z = 1.5 }, false).shot, "net")
		T.eq(ShotControl.resolveShot("soft", far, { x = 0, y = 1.50, z = -1.98 }, false).shot, "net")
		-- above net tape -> drop even in front court
		T.eq(ShotControl.resolveShot("soft", near, { x = 0, y = 1.53, z = 1.2 }, false).shot, "drop")
		-- behind short service line -> drop even low
		T.eq(ShotControl.resolveShot("soft", near, { x = 0, y = 0.8, z = 2.1 }, false).shot, "drop")
	end)

	T.it("maps Attack to smash above head height and basic drive below, picking forehand/backhand per side", function()
		local high = ShotControl.resolveShot("attack", near, { x = 0.2, y = headH + 0.2, z = 2.5 }, false)
		T.eq(high.shot, "smash")

		-- Near player at x=0 facing -z: +x is forehand, -x is backhand
		local nearFh = ShotControl.resolveShot("attack", near, { x = 0.4, y = headH - 0.3, z = 2.5 }, false)
		T.eq(nearFh.shot, "basic")
		T.eq(nearFh.basicSide, "forehand")
		local nearBh = ShotControl.resolveShot("attack", near, { x = -0.4, y = headH - 0.3, z = 2.5 }, false)
		T.eq(nearBh.shot, "basic")
		T.eq(nearBh.basicSide, "backhand")

		-- Far player at x=0 facing +z: -x is forehand (own right), +x is backhand
		local farFh = ShotControl.resolveShot("attack", far, { x = -0.4, y = headH - 0.3, z = -2.5 }, false)
		T.eq(farFh.shot, "basic")
		T.eq(farFh.basicSide, "forehand")
		local farBh = ShotControl.resolveShot("attack", far, { x = 0.4, y = headH - 0.3, z = -2.5 }, false)
		T.eq(farBh.shot, "basic")
		T.eq(farBh.basicSide, "backhand")
	end)

	T.it("applies 0.1 m hysteresis around head height so borderline contacts do not flicker", function()
		-- Start from nil: strictly above headH -> smash; at/below -> basic
		local s0 = ShotControl.resolveShot("attack", near, { x = 0, y = headH + 0.02, z = 2.5 }, false, nil)
		T.eq(s0.shot, "smash")
		T.eq(s0.wasSmash, true)

		-- Drops slightly to headH - 0.02 (within 0.05 below headH): stays smash!
		local s1 = ShotControl.resolveShot("attack", near, { x = 0, y = headH - 0.02, z = 2.5 }, false, s0.wasSmash)
		T.eq(s1.shot, "smash")
		T.eq(s1.wasSmash, true)

		-- Drops past h - 0.05: becomes basic
		local s2 = ShotControl.resolveShot("attack", near, { x = 0, y = headH - 0.06, z = 2.5 }, false, s1.wasSmash)
		T.eq(s2.shot, "basic")
		T.eq(s2.wasSmash, false)

		-- Rises slightly to headH + 0.02 (within 0.05 above headH): stays basic!
		local s3 = ShotControl.resolveShot("attack", near, { x = 0, y = headH + 0.02, z = 2.5 }, false, s2.wasSmash)
		T.eq(s3.shot, "basic")
		T.eq(s3.wasSmash, false)

		-- Rises past h + 0.05: becomes smash!
		local s4 = ShotControl.resolveShot("attack", near, { x = 0, y = headH + 0.06, z = 2.5 }, false, s3.wasSmash)
		T.eq(s4.shot, "smash")
		T.eq(s4.wasSmash, true)
	end)
end)

T.describe("ShotControl.placementFlick", function()
	T.it("sends the shuttle to the hitter's right when leaning right, on both sides", function()
		Shots.setRandom(function()
			return 0.5
		end)
		-- Near player leaning right in court coords (move.x = +1)
		local nearFlick = ShotControl.placementFlick(1, "near")
		T.eq(nearFlick.x, Tuning.FLICK_FULL)
		T.eq(nearFlick.y, 0)
		local nearLaunch = Shots.launchShuttle({
			shot = "drop",
			side = "near",
			contact = { x = 0, y = 2.0, z = 2.5 },
			flick = nearFlick,
			charge = 0.5,
			perfect = true,
			weak = false,
			stats = stats,
		})
		local nearLand = Physics.predictLanding(nearLaunch) :: Types.Vec3
		T.truthy(nearLand.x > 0.5, `near leaning right lands +x, got {nearLand.x}`)

		-- Far player leaning right (court-relative move mirrored by pi -> move.x = -1)
		local farFlick = ShotControl.placementFlick(-1, "far")
		T.eq(farFlick.x, Tuning.FLICK_FULL)
		T.eq(farFlick.y, 0)
		local farLaunch = Shots.launchShuttle({
			shot = "drop",
			side = "far",
			contact = { x = 0, y = 2.0, z = -2.5 },
			flick = farFlick,
			charge = 0.5,
			perfect = true,
			weak = false,
			stats = stats,
		})
		local farLand = Physics.predictLanding(farLaunch) :: Types.Vec3
		T.truthy(farLand.x < -0.5, `far leaning right lands -x (own right), got {farLand.x}`)

		-- No tilt goes straight down centre
		local zeroFlick = ShotControl.placementFlick(0, "near")
		T.eq(zeroFlick.x, 0)
		T.eq(zeroFlick.y, 0)
		Shots.setRandom(Shots.defaultRandom)
	end)
end)

T.describe("ShotControl.timingGrade and lagCredit", function()
	T.it("awards perfect inside 0.04-0.20 s before contact after holding >= 0.25 s", function()
		T.eq(ShotControl.timingGrade({ armedLead = 0.4, holdDuration = 0.25, releaseLead = 0.04, reachRatio = 0.2, staminaNow = 0.5 }), "perfect")
		T.eq(ShotControl.timingGrade({ armedLead = 0.5, holdDuration = 0.30, releaseLead = 0.20, reachRatio = 0.2, staminaNow = 0.5 }), "perfect")
		T.eq(ShotControl.timingGrade({ armedLead = 0.4, holdDuration = 0.25, releaseLead = 0.039, reachRatio = 0.2, staminaNow = 0.5 }), "normal")
		T.eq(ShotControl.timingGrade({ armedLead = 0.5, holdDuration = 0.30, releaseLead = 0.201, reachRatio = 0.2, staminaNow = 0.5 }), "normal")
		T.eq(ShotControl.timingGrade({ armedLead = 0.4, holdDuration = 0.249, releaseLead = 0.12, reachRatio = 0.2, staminaNow = 0.5 }), "normal")
	end)

	T.it("grades holding through contact or early release as normal", function()
		T.eq(ShotControl.timingGrade({ armedLead = 0.6, holdDuration = 0.6, releaseLead = nil, reachRatio = 0.2, staminaNow = 0.8 }), "normal")
		T.eq(ShotControl.timingGrade({ armedLead = 1.0, holdDuration = 0.4, releaseLead = 0.6, reachRatio = 0.2, staminaNow = 0.8 }), "normal")
	end)

	T.it("widens the perfect window by (1 + sweetSpot)", function()
		local lo0, hi0 = ShotControl.perfectWindow(0)
		T.near(hi0 - lo0, 0.16, 1e-9)
		local lo, hi = ShotControl.perfectWindow(0.25) -- +25% width = 0.20 (half 0.10 around 0.12 -> [0.02, 0.22])
		T.near(lo, 0.02, 1e-9)
		T.near(hi, 0.22, 1e-9)
		T.eq(ShotControl.timingGrade({ armedLead = 0.5, holdDuration = 0.3, releaseLead = 0.025, reachRatio = 0.1, staminaNow = 1, sweetSpot = 0.25 }), "perfect")
		T.eq(ShotControl.timingGrade({ armedLead = 0.5, holdDuration = 0.3, releaseLead = 0.215, reachRatio = 0.1, staminaNow = 1, sweetSpot = 0.25 }), "perfect")
	end)

	T.it("marks late arm/switch (< 0.10 s), stretched reach (> 85%), or zero stamina as mishit", function()
		T.eq(ShotControl.timingGrade({ armedLead = 0.099, holdDuration = 0.3, releaseLead = 0.10, reachRatio = 0.1, staminaNow = 1 }), "mishit")
		T.eq(ShotControl.timingGrade({ armedLead = 0.10, holdDuration = 0.3, releaseLead = 0.10, reachRatio = 0.1, staminaNow = 1 }), "perfect")
		T.eq(ShotControl.timingGrade({ armedLead = 0.5, holdDuration = 0.3, releaseLead = 0.10, reachRatio = 0.851, staminaNow = 1 }), "mishit")
		T.eq(ShotControl.timingGrade({ armedLead = 0.5, holdDuration = 0.3, releaseLead = 0.10, reachRatio = 0.85, staminaNow = 1 }), "perfect")
		T.eq(ShotControl.timingGrade({ armedLead = 0.5, holdDuration = 0.3, releaseLead = 0.10, reachRatio = 0.1, staminaNow = 0 }), "mishit")
	end)

	T.it("caps lag credit at min(RTT / 2, 0.12 s) and rejects negative/NaN RTT", function()
		T.eq(ShotControl.lagCredit(0), 0)
		T.near(ShotControl.lagCredit(0.10), 0.05, 1e-9)
		T.near(ShotControl.lagCredit(0.24), 0.12, 1e-9)
		T.near(ShotControl.lagCredit(1.00), 0.12, 1e-9)
		T.eq(ShotControl.lagCredit(-0.5), 0)
		T.eq(ShotControl.lagCredit(0 / 0), 0)
	end)
end)

T.describe("ShotControl armed state, auto-return and mishit streak", function()
	T.it("locks charge on early release and preserves charge + updates switch time on shot switch", function()
		local s = ShotControl.newArmed()
		ShotControl.press(s, "attack", 1.0)
		T.eq(s.button, "attack")
		T.near(ShotControl.holdSeconds(s, 1.5), 0.5, 1e-9)

		-- Release early at 1.5 -> locks 0.5 s hold, stays armed
		ShotControl.release(s, 1.5)
		T.eq(s.button, "attack")
		T.near(ShotControl.holdSeconds(s, 2.0), 0.5, 1e-9)

		-- Shot switch at 2.0 while locked -> becomes soft, keeps 0.5 s hold, updates switchedAt
		ShotControl.press(s, "soft", 2.0)
		T.eq(s.button, "soft")
		T.eq(s.switchedAt, 2.0)
		T.near(ShotControl.holdSeconds(s, 2.3), 0.8, 1e-9)

		ShotControl.clearArmed(s)
		T.eq(s.button, nil)
	end)

	T.it("computes auto-return eligibility from recent activity and ranked flag", function()
		T.eq(ShotControl.canAutoReturn(0, false), true)
		T.eq(ShotControl.canAutoReturn(2.0, false), true)
		T.eq(ShotControl.canAutoReturn(2.01, false), false)
		T.eq(ShotControl.canAutoReturn(0.5, true), false)
		T.eq(ShotControl.canAutoReturn(0, nil), true)
	end)

	T.it("raises string snap floor from 25 to 40 after 3 mishits within 10 s", function()
		local tr = ShotControl.newMishitTracker()
		T.eq(ShotControl.snapFloor(tr, 10), 25)
		T.eq(ShotControl.recordHitGrade(tr, "mishit", 10), 25)
		T.eq(ShotControl.recordHitGrade(tr, "normal", 11), 25)
		T.eq(ShotControl.recordHitGrade(tr, "mishit", 12), 25)
		T.eq(ShotControl.recordHitGrade(tr, "mishit", 19), 40) -- 10, 12, 19 all within 10 s
		-- At t=21, the mishit at t=10 is 11 s old -> drops below 3 active mishits
		T.eq(ShotControl.snapFloor(tr, 21), 25)
	end)
end)
