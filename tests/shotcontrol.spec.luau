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

T.describe("ShotControl.buildHumanStepIntent", function()
	T.it("charges a serve while held and launches on button release", function()
		local server = playerAt("near", 1.3, 2.6)
		local shuttle: Types.ShuttleState = { pos = server.racketHead, vel = { x = 0, y = 0, z = 0 } }
		local armed = ShotControl.newArmed()
		ShotControl.press(armed, "soft", 1.0)

		local holdStep = ShotControl.buildHumanStepIntent({
			player = server,
			shuttle = shuttle,
			move = { x = 0, z = 0 },
			jumpCharge = 0,
			jumpRelease = false,
			dive = false,
			armed = armed,
			lastActiveAge = 0,
			now = 1.4,
			rttSeconds = 0.08,
			sweetSpot = 0,
			assist = 0.7,
			stage = "serve",
			isServer = true,
			ranked = false,
			allowAutoReturn = true,
		})
		T.eq(holdStep.swung, false)
		T.eq(holdStep.intent.charging, "serveShort")
		T.eq(holdStep.intent.release, nil)
		T.near(holdStep.intent.chargeTime, 0.4, 1e-9)

		ShotControl.release(armed, 1.5)
		local relStep = ShotControl.buildHumanStepIntent({
			player = server,
			shuttle = shuttle,
			move = { x = 1, z = 0 },
			jumpCharge = 0,
			jumpRelease = false,
			dive = false,
			armed = armed,
			lastActiveAge = 0,
			now = 1.5,
			rttSeconds = 0.08,
			sweetSpot = 0,
			assist = 0.7,
			stage = "serve",
			isServer = true,
			ranked = false,
			allowAutoReturn = true,
		})
		T.eq(relStep.swung, true)
		T.eq(relStep.intent.release, "serveShort")
		T.eq(relStep.intent.grade, "normal")
		T.near(relStep.intent.chargeTime, 0.5, 1e-9)
		T.eq(relStep.intent.racketVel.x, Tuning.FLICK_FULL)
	end)

	T.it("auto-swings within SWING_WINDOW using lag credit without changing charge duration", function()
		local near = playerAt("near", 0, 3.0)
		-- planeZ = 2.5; shuttle at z = 1.5 moving at +10 m/s arrives in ~0.10 s <= SWING_WINDOW (0.12)
		local incoming: Types.ShuttleState = { pos = { x = 0, y = 2.2, z = 1.5 }, vel = { x = 0, y = 0, z = 10 } }
		local armed = ShotControl.newArmed()
		ShotControl.press(armed, "attack", 1.0)
		ShotControl.release(armed, 1.4) -- 0.4 s hold
		-- Server time now = 1.52; contactTime ~ 1.62; without lag credit releaseLead = 0.22 (just past 0.20?),
		-- test with now = 1.58 (contactTime ~ 1.68, releaseLead = 0.28 without lag -> with 0.08 RTT credit 0.04s -> test 0.16):
		-- Better: press 1.00, release 1.38 (hold 0.38 >= 0.25), contact at now 1.48 + 0.10 = 1.58 => raw releaseLead = 0.20,
		-- or release at 1.48 (raw releaseLead = 0.10), press 1.00 (hold 0.48), lag RTT = 0.16 (credit 0.08 -> releaseLead = 0.18 in [0.04, 0.20] -> perfect!)
		local armed2 = ShotControl.newArmed()
		ShotControl.press(armed2, "attack", 1.00)
		ShotControl.release(armed2, 1.52) -- hold = 0.52 >= 0.25; if now=1.50 & ic.time=0.10 -> raw lead = 0.08; with credit 0.06 -> 0.14 perfect!
		local stepOut = ShotControl.buildHumanStepIntent({
			player = near,
			shuttle = incoming,
			move = { x = -0.5, z = 0 },
			jumpCharge = 0,
			jumpRelease = false,
			dive = false,
			armed = armed2,
			lastActiveAge = 0,
			now = 1.50,
			rttSeconds = 0.12, -- credit = 0.06
			sweetSpot = 0,
			assist = 0.7,
			stage = "rally",
			isServer = false,
			ranked = false,
			allowAutoReturn = true,
		})
		T.eq(stepOut.swung, true)
		T.eq(stepOut.intent.release, "smash")
		T.eq(stepOut.intent.grade, "perfect")
		T.near(stepOut.intent.chargeTime, 0.52, 1e-9) -- charge duration unaffected by lag credit
		T.near(stepOut.intent.racketVel.x, -0.5 * Tuning.FLICK_FULL, 1e-9)
	end)

	T.it("plays auto-return only when active within 2 s and never in ranked", function()
		local near = playerAt("near", 0, 3.0)
		local incoming: Types.ShuttleState = { pos = { x = 0.2, y = 1.2, z = 2.2 }, vel = { x = 0, y = 0, z = 10 } } -- 0.03 s from planeZ 2.5
		local idleArmed = ShotControl.newArmed()

		local active = ShotControl.buildHumanStepIntent({
			player = near,
			shuttle = incoming,
			move = { x = 0, z = 0 },
			jumpCharge = 0,
			jumpRelease = false,
			dive = false,
			armed = idleArmed,
			lastActiveAge = 1.5,
			now = 5.0,
			rttSeconds = 0,
			sweetSpot = 0,
			assist = 0.7,
			stage = "rally",
			isServer = false,
			ranked = false,
			allowAutoReturn = true,
		})
		T.eq(active.intent.basicSwing, "forehand")
		T.eq(active.intent.grade, "normal")
		T.eq(active.intent.chargeTime, 0)

		local stale = ShotControl.buildHumanStepIntent({
			player = near,
			shuttle = incoming,
			move = { x = 0, z = 0 },
			jumpCharge = 0,
			jumpRelease = false,
			dive = false,
			armed = idleArmed,
			lastActiveAge = 2.5,
			now = 5.0,
			rttSeconds = 0,
			sweetSpot = 0,
			assist = 0.7,
			stage = "rally",
			isServer = false,
			ranked = false,
			allowAutoReturn = true,
		})
		T.eq(stale.intent.basicSwing, nil)

		local inRanked = ShotControl.buildHumanStepIntent({
			player = near,
			shuttle = incoming,
			move = { x = 0, z = 0 },
			jumpCharge = 0,
			jumpRelease = false,
			dive = false,
			armed = idleArmed,
			lastActiveAge = 0.2,
			now = 5.0,
			rttSeconds = 0,
			sweetSpot = 0,
			assist = 0.7,
			stage = "rally",
			isServer = false,
			ranked = true,
			allowAutoReturn = true,
		})
		T.eq(inRanked.intent.basicSwing, nil)
	end)

	local function stepArgs(armed: ShotControl.ArmedState, shuttle: Types.ShuttleState, now: number): any
		return {
			player = playerAt("near", 0, 3.0), -- racket plane z = 2.5
			shuttle = shuttle,
			move = { x = 0, z = 0 },
			jumpCharge = 0,
			jumpRelease = false,
			dive = false,
			armed = armed,
			lastActiveAge = 0,
			now = now,
			rttSeconds = 0,
			sweetSpot = 0,
			assist = 0.7,
			stage = "rally",
			isServer = false,
			ranked = false,
			allowAutoReturn = true,
		}
	end

	T.it("swings only at a contact within reach and keeps the shot armed otherwise", function()
		local armed = ShotControl.newArmed()
		ShotControl.press(armed, "lift", 1.0)
		ShotControl.release(armed, 1.4)
		-- crosses the plane in ~0.1 s, 5 m up
		local high = ShotControl.buildHumanStepIntent(stepArgs(armed, { pos = { x = 0, y = 5.0, z = 1.5 }, vel = { x = 0, y = 0, z = 10 } }, 1.5))
		T.eq(high.swung, false)
		T.eq(high.intent.release, nil)
		T.eq(armed.button, "lift")
		-- past the plane the contact is the shuttle itself (time 0): still out of reach overhead
		local overhead: Types.ShuttleState = { pos = { x = 0, y = 4.5, z = 2.8 }, vel = { x = 0, y = -2, z = 6 } }
		T.eq(ShotControl.buildHumanStepIntent(stepArgs(armed, overhead, 1.6)).swung, false)
		T.eq(ShotControl.buildHumanStepIntent(stepArgs(ShotControl.newArmed(), overhead, 1.6)).intent.basicSwing, nil)
		-- low enough to reach: it swings
		local inReach = ShotControl.buildHumanStepIntent(stepArgs(armed, { pos = { x = 0, y = 1.8, z = 2.8 }, vel = { x = 0, y = -2, z = 6 } }, 1.7))
		T.eq(inReach.swung, true)
		T.eq(inReach.intent.release, "clear")
	end)

	T.it("lets a release 0.04-0.12 s before contact grade perfect and swings a held shot just before contact", function()
		local armed = ShotControl.newArmed()
		ShotControl.press(armed, "attack", 1.0)
		-- ~0.10 s from contact and still held: keeps charging instead of swinging
		local waiting = ShotControl.buildHumanStepIntent(stepArgs(armed, { pos = { x = 0, y = 2.2, z = 1.5 }, vel = { x = 0, y = 0, z = 10 } }, 1.50))
		T.eq(waiting.swung, false)
		T.eq(waiting.intent.charging, "smash")
		-- released 0.08 s before contact, seen on the next step ~0.06 s out
		ShotControl.release(armed, 1.52)
		local released = ShotControl.buildHumanStepIntent(stepArgs(armed, { pos = { x = 0, y = 2.2, z = 1.9 }, vel = { x = 0, y = 0, z = 10 } }, 1.54))
		T.eq(released.swung, true)
		T.eq(released.intent.grade, "perfect")
		-- held through contact: swings once contact is at most PERFECT_MIN away, graded normal
		local held = ShotControl.newArmed()
		ShotControl.press(held, "attack", 1.0)
		local through = ShotControl.buildHumanStepIntent(stepArgs(held, { pos = { x = 0, y = 2.2, z = 2.2 }, vel = { x = 0, y = 0, z = 10 } }, 1.57))
		T.eq(through.swung, true)
		T.eq(through.intent.grade, "normal")
	end)

	T.it("only charges power shots (smash, clear, serves); drive, drop and net have no charging and chargeTime 0", function()
		T.eq(ShotControl.isPowerShot("smash"), true)
		T.eq(ShotControl.isPowerShot("clear"), true)
		T.eq(ShotControl.isPowerShot("serveShort"), true)
		T.eq(ShotControl.isPowerShot("serveLong"), true)
		T.eq(ShotControl.isPowerShot("basic"), false)
		T.eq(ShotControl.isPowerShot("drop"), false)
		T.eq(ShotControl.isPowerShot("net"), false)

		-- Drive (Attack on low shuttle): no charging while held, chargeTime 0 on swing
		local driveArmed = ShotControl.newArmed()
		ShotControl.press(driveArmed, "attack", 1.0)
		local driveHold = ShotControl.buildHumanStepIntent(stepArgs(driveArmed, { pos = { x = 0.2, y = 1.2, z = 0.5 }, vel = { x = 0, y = 0, z = 10 } }, 1.4))
		T.eq(driveHold.swung, false)
		T.eq(driveHold.intent.charging, nil)
		T.eq(driveHold.intent.chargeTime, 0)
		ShotControl.release(driveArmed, 1.45)
		local driveSwing = ShotControl.buildHumanStepIntent(stepArgs(driveArmed, { pos = { x = 0.2, y = 1.2, z = 1.5 }, vel = { x = 0, y = 0, z = 10 } }, 1.50))
		T.eq(driveSwing.swung, true)
		T.eq(driveSwing.intent.basicSwing, "forehand")
		T.eq(driveSwing.intent.chargeTime, 0)
		T.eq(driveSwing.intent.grade, "perfect") -- hold time still counted for perfect!

		-- Drop (Soft on mid-court shuttle): no charging while held, chargeTime 0 on swing
		local dropArmed = ShotControl.newArmed()
		ShotControl.press(dropArmed, "soft", 1.0)
		local dropHold = ShotControl.buildHumanStepIntent(stepArgs(dropArmed, { pos = { x = 0, y = 2.0, z = 0.5 }, vel = { x = 0, y = 0, z = 10 } }, 1.4))
		T.eq(dropHold.swung, false)
		T.eq(dropHold.intent.charging, nil)
		T.eq(dropHold.intent.chargeTime, 0)
		ShotControl.release(dropArmed, 1.45)
		local dropSwing = ShotControl.buildHumanStepIntent(stepArgs(dropArmed, { pos = { x = 0, y = 2.0, z = 1.5 }, vel = { x = 0, y = 0, z = 10 } }, 1.50))
		T.eq(dropSwing.swung, true)
		T.eq(dropSwing.intent.release, "drop")
		T.eq(dropSwing.intent.chargeTime, 0)
		T.eq(dropSwing.intent.grade, "perfect")

		-- Net (Soft in front court below tape): no charging while held, chargeTime 0 on swing
		local frontArgs = stepArgs(ShotControl.newArmed(), { pos = { x = 0, y = 1.2, z = 0.2 }, vel = { x = 0, y = 0, z = 10 } }, 1.4)
		frontArgs.player = playerAt("near", 0, 1.7) -- planeZ = 1.2 <= 1.98
		ShotControl.press(frontArgs.armed, "soft", 1.0)
		local netHold = ShotControl.buildHumanStepIntent(frontArgs)
		T.eq(netHold.swung, false)
		T.eq(netHold.intent.charging, nil)
		T.eq(netHold.intent.chargeTime, 0)
		ShotControl.release(frontArgs.armed, 1.45)
		frontArgs.shuttle = { pos = { x = 0, y = 1.2, z = 0.7 }, vel = { x = 0, y = 0, z = 10 } }
		frontArgs.now = 1.50
		local netSwing = ShotControl.buildHumanStepIntent(frontArgs)
		T.eq(netSwing.swung, true)
		T.eq(netSwing.intent.release, "net")
		T.eq(netSwing.intent.chargeTime, 0)

		-- Clear (Lift): still charges and swings with chargeTime > 0
		local liftArmed = ShotControl.newArmed()
		ShotControl.press(liftArmed, "lift", 1.0)
		local liftHold = ShotControl.buildHumanStepIntent(stepArgs(liftArmed, { pos = { x = 0, y = 1.5, z = 0.5 }, vel = { x = 0, y = 0, z = 10 } }, 1.4))
		T.eq(liftHold.intent.charging, "clear")
		T.near(liftHold.intent.chargeTime, 0.4, 1e-9)
		ShotControl.release(liftArmed, 1.45)
		local liftSwing = ShotControl.buildHumanStepIntent(stepArgs(liftArmed, { pos = { x = 0, y = 1.5, z = 1.5 }, vel = { x = 0, y = 0, z = 10 } }, 1.50))
		T.eq(liftSwing.swung, true)
		T.eq(liftSwing.intent.release, "clear")
		T.near(liftSwing.intent.chargeTime, 0.45, 1e-9)
	end)
end)

T.describe("ShotControl.perfectSeenWindow", function()
	T.it("maps server perfect window to drawn shuttle time at rtt 0, 0.2 s, and past the 0.12 s credit cap", function()
		local lo0, hi0 = ShotControl.perfectSeenWindow(0, 0)
		T.near(lo0, 0.14, 1e-9)
		T.near(hi0, 0.30, 1e-9)

		local lo2, hi2 = ShotControl.perfectSeenWindow(0, 0.2)
		T.near(lo2, 0.20, 1e-9)
		T.near(hi2, 0.30, 1e-9)

		-- Past the 0.12 s credit cap (rtt = 0.4 -> u = 0.20, c = 0.12): [0.10+0.20+0, 0.20+0.10+0.20-0.12] = [0.30, 0.38]
		local lo4, hi4 = ShotControl.perfectSeenWindow(0, 0.4)
		T.near(lo4, 0.30, 1e-9)
		T.near(hi4, 0.38, 1e-9)

		-- With sweetSpot = 0.25 (lo=0.02, hi=0.22): at rtt 0 -> [0.12, 0.32]; at rtt 0.2 -> [0.20, 0.32]
		local los0, his0 = ShotControl.perfectSeenWindow(0.25, 0)
		T.near(los0, 0.12, 1e-9)
		T.near(his0, 0.32, 1e-9)
		local los2, his2 = ShotControl.perfectSeenWindow(0.25, 0.2)
		T.near(los2, 0.20, 1e-9)
		T.near(his2, 0.32, 1e-9)
	end)
end)

T.describe("ShotControl.perfectCue (16.4)", function()
	T.it("is green only inside the seen window and after the 0.25 s minimum hold", function()
		-- rtt 0: window 0.14-0.30 s of drawn time to contact
		T.eq(ShotControl.perfectCue(0.2, 0, 0, 0.4), true)
		T.eq(ShotControl.perfectCue(0.2, 0, 0, ShotControl.PERFECT_MIN_HOLD), true)
		T.eq(ShotControl.perfectCue(0.2, 0, 0, 0.2), false) -- a release now locks 0.2 s: normal
		T.eq(ShotControl.perfectCue(0.2, 0, 0, nil), false) -- nothing held, or already released
		T.eq(ShotControl.perfectCue(0.13, 0, 0, 0.4), false)
		T.eq(ShotControl.perfectCue(0.31, 0, 0, 0.4), false)
		T.eq(ShotControl.perfectCue(nil, 0, 0, 0.4), false)
		T.eq(ShotControl.perfectCue(0 / 0, 0, 0, 0.4), false)
		-- ping moves the window like perfectSeenWindow (rtt 0.2: 0.20-0.30)
		T.eq(ShotControl.perfectCue(0.18, 0, 0.2, 0.4), false)
		T.eq(ShotControl.perfectCue(0.25, 0, 0.2, 0.4), true)
	end)
end)

T.describe("ShotControl.drawnTimeToContact (16.4)", function()
	local Assist = require("../src/shared/Assist")
	local Drills = require("../src/shared/Drills")
	local Interp = require("../src/shared/Interp")
	local Snapshot = require("../src/shared/Snapshot")

	-- A feed flies to a near player while the server publishes 30 Hz snapshots that reach the client 30 ms later.
	-- At every client frame from the first feed snapshot on, the time to contact from the newest state must equal
	-- the server's own intercept time plus RENDER_DELAY (the drawn shuttle is that far behind), and the cue (a long
	-- hold, rtt 0) may be green only while a release would reach the server inside the perfect window (0.04-0.20 s).
	local function run(walk: number, feed: Types.ShuttleState): (number, number, number)
		local STEP = 1 / 120
		local player = playerAt("near", 0.4, 3.2)
		local shuttle = feed
		local buf = Interp.newBuffer()
		local pending: { { at: number, snap: Snapshot.Snap } } = {}
		local seq, nextSend, serverT, worst, checked = 0, 0, 0, 0, 0
		local greenLo, greenHi = math.huge, -math.huge
		local function snapNow(): Snapshot.Snap
			seq += 1
			return {
				court = 1, seq = seq, t = serverT, shuttleVisible = true,
				sx = shuttle.pos.x, sy = shuttle.pos.y, sz = shuttle.pos.z,
				vx = shuttle.vel.x, vy = shuttle.vel.y, vz = shuttle.vel.z, drag = shuttle.drag or 1,
				players = { { userId = 7, x = player.pos.x, y = 0, z = player.pos.z, facing = 0, rx = player.pos.x, ry = 1.2, rz = player.pos.z - 0.5 } },
			}
		end
		-- before the feed the shuttle rested at the far baseline (an old position still in the buffer)
		local rest = snapNow()
		rest.t, rest.sx, rest.sy, rest.sz, rest.vx, rest.vy, rest.vz = -0.2, 0, 0.1, -5.5, 0, 0, 0
		Interp.push(buf, rest, -0.17)
		while serverT < 2 do
			if serverT >= nextSend - 1e-9 then
				table.insert(pending, { at = serverT + 0.03, snap = snapNow() })
				nextSend += 1 / 30
			end
			for i = #pending, 1, -1 do
				if pending[i].at <= serverT + 1e-9 then
					Interp.push(buf, pending[i].snap, pending[i].at)
					table.remove(pending, i)
				end
			end
			local truth = Assist.intercept(player, shuttle)
			if truth == nil or truth.time <= 0 then
				break
			end
			if serverT >= 0.03 then -- the first feed snapshot has arrived
				local pose = Interp.sample(buf, serverT, serverT, 0) :: Interp.Pose
				local me: any = nil
				for _, p in pose.players do
					if p.userId == 7 then
						me = playerAt("near", p.x, p.z)
					end
				end
				local st: Types.ShuttleState = { pos = { x = pose.sx, y = pose.sy, z = pose.sz }, vel = { x = pose.svx, y = pose.svy, z = pose.svz }, drag = pose.sdrag }
				local ttc = ShotControl.drawnTimeToContact(me, st, pose.t, serverT)
				T.truthy(ttc ~= nil, "an intercept while the feed is incoming")
				worst = math.max(worst, math.abs((ttc :: number) - (truth.time + Interp.RENDER_DELAY)))
				checked += 1
				if ShotControl.perfectCue(ttc, 0, 0, 1) then
					greenLo, greenHi = math.min(greenLo, truth.time), math.max(greenHi, truth.time)
				end
			end
			shuttle = Physics.stepShuttle(shuttle, STEP).state
			player.pos.z -= walk * STEP -- walking in to meet the feed
			serverT += STEP
		end
		T.truthy(checked > 20, "checked the whole flight")
		return worst, greenLo, greenHi
	end

	local drive: Types.ShuttleState = { pos = { x = 0, y = 2.0, z = -2.0 }, vel = { x = 0.3, y = 1.5, z = 9.0 }, drag = 1 }

	T.it("matches the server's time to contact plus RENDER_DELAY for a standing player", function()
		local worst = run(0, drive)
		T.truthy(worst < 0.005, `standing: off by {worst}`)
	end)

	T.it("stays within 10 ms while the player walks in at 3 m/s (the drawn player was 0.1 s late)", function()
		local worst = run(3, drive)
		T.truthy(worst < 0.01, `walking: off by {worst}`)
	end)

	T.it("turns green only where a release is perfect, for the coach's drive-drill feed", function()
		Shots.setRandom(function()
			return 0.5
		end)
		local tut = Drills.createTutorial()
		tut.skip()
		local d = tut.current()
		T.eq(d.id, "basic")
		local feed = d.feed({ player = playerAt("near", 0, 3.5) }) :: Types.ShuttleState
		for _, walk in { 0, 2 } do
			local worst, lo, hi = run(walk, feed)
			T.truthy(worst < 0.01, `drill feed walk {walk}: off by {worst}`)
			T.truthy(lo <= hi, `drill feed walk {walk}: the cue turned green`)
			T.truthy(lo >= ShotControl.PERFECT_MIN - 0.01 and hi <= ShotControl.PERFECT_MAX + 0.01, `green at server time {lo}-{hi}`)
		end
	end)
end)
