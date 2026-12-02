--!strict
-- Ported one to one from the web's src/input/intent.test.ts (key names are Roblox KeyCode names).
local T = require("./t")
local M = require("../src/shared/InputMap")

local press, release, build = M.press, M.release, M.buildIntent
local LMB, RMB, SENS = M.LMB, M.RMB, M.MOUSE_SENS

local function controls(keys: { [string]: { string } }, sensitivity: number?): M.Controls
	local merged: any = {}
	for k, v in M.DEFAULT_KEYS do
		merged[k] = v
	end
	for k, v in keys do
		merged[k] = v
	end
	return { mouseSensitivity = sensitivity or 1, keys = merged }
end

T.describe("InputMap.buildIntent", function()
	T.it("maps WASD to move axes (W = -z toward net, A = -x)", function()
		local k, m = M.newKeyState(), M.newMouseAccum()
		press(k, "W")
		press(k, "A")
		local a = build(k, m, 0.01, false).move
		T.eq(a.x, -1)
		T.eq(a.z, -1)
		release(k, "W")
		release(k, "A")
		press(k, "S")
		press(k, "D")
		local b = build(k, m, 0.01, false).move
		T.eq(b.x, 1)
		T.eq(b.z, 1)
	end)

	T.it("opposite keys cancel", function()
		local k, m = M.newKeyState(), M.newMouseAccum()
		press(k, "W")
		press(k, "S")
		T.eq(build(k, m, 0.01, false).move.z, 0)
	end)

	T.it("accumulates mouse into racket, derives racketVel, consumes deltas", function()
		local k, m = M.newKeyState(), M.newMouseAccum()
		m.dx, m.dy = 100, -50 -- mouse up = overhead
		local i = build(k, m, 0.5, false)
		T.near(i.racket.x, 100 * SENS, 1e-9)
		T.near(i.racket.y, 50 * SENS, 1e-9)
		T.near(i.racketVel.x, (100 * SENS) / 0.5, 1e-9)
		T.eq(m.dx, 0)
		local j = build(k, m, 0.5, false) -- no movement -> no velocity
		T.eq(j.racketVel.x, 0)
		T.eq(j.racketVel.y, 0)
		T.near(j.racket.x, i.racket.x, 1e-9)
	end)

	T.it("clamps racket to -1..1", function()
		local k, m = M.newKeyState(), M.newMouseAccum()
		m.dx, m.dy = 1e6, 1e6
		local a = build(k, m, 0.01, false).racket
		T.eq(a.x, 1)
		T.eq(a.y, -1)
		m.dx, m.dy = -1e6, -1e6
		local b = build(k, m, 0.01, false).racket
		T.eq(b.x, -1)
		T.eq(b.y, 1)
	end)

	T.it("LMB/RMB/Shift charge smash/drop/clear", function()
		local cases: { { string | any } } = { { LMB, "smash" }, { RMB, "drop" }, { "LeftShift", "clear" } }
		for _, c in cases do
			local k, m = M.newKeyState(), M.newMouseAccum()
			press(k, c[1] :: string)
			local i = build(k, m, 0.1, false)
			T.eq(i.charging :: string?, c[2] :: string)
			T.eq(i.release, nil)
		end
	end)

	T.it("serve remaps RMB and Shift", function()
		local k, m = M.newKeyState(), M.newMouseAccum()
		press(k, RMB)
		T.eq(build(k, m, 0.1, true).charging :: string?, "serveShort")
		release(k, RMB)
		press(k, "LeftShift")
		local i = build(k, m, 0.1, true)
		T.eq(i.release :: string?, "serveShort")
		T.eq(i.charging :: string?, "serveLong")
	end)

	T.it("chargeTime counts while held; release fires once with the held time", function()
		local k, m = M.newKeyState(), M.newMouseAccum()
		press(k, LMB)
		build(k, m, 0.1, false)
		local held = build(k, m, 0.1, false)
		T.near(held.chargeTime, 0.2, 1e-9)
		release(k, LMB)
		local rel = build(k, m, 0.1, false)
		T.eq(rel.release :: string?, "smash")
		T.eq(rel.charging, nil)
		T.near(rel.chargeTime, 0.2, 1e-9)
		local after = build(k, m, 0.1, false)
		T.eq(after.release, nil)
		T.eq(after.chargeTime, 0)
	end)

	T.it("Q/E do nothing; the gamepad basic swings (L1/Y) are edge only", function()
		local k, m = M.newKeyState(), M.newMouseAccum()
		press(k, "Q")
		press(k, "E")
		T.eq(build(k, m, 0.01, false).basicSwing, nil)
		local g = M.newKeyState()
		press(g, "ButtonL1")
		T.eq(build(g, m, 0.01, false).basicSwing :: string?, "backhand")
		T.eq(build(g, m, 0.01, false).basicSwing, nil) -- still held, no edge
		release(g, "ButtonL1")
		press(g, "ButtonY")
		T.eq(build(g, m, 0.01, false).basicSwing :: string?, "forehand")
	end)

	T.it("a short left click is a basic swing on the side the racket is aimed; a hold is a smash", function()
		local k, m = M.newKeyState(), M.newMouseAccum()
		m.x = 0.4 -- aimed right of the body: forehand
		press(k, LMB)
		build(k, m, 0.05, false)
		release(k, LMB)
		local tap = build(k, m, 0.05, false)
		T.eq(tap.basicSwing :: string?, "forehand")
		T.eq(tap.release, nil)
		m.x = -0.4 -- aimed left: backhand
		press(k, LMB)
		build(k, m, 0.05, false)
		release(k, LMB)
		T.eq(build(k, m, 0.05, false).basicSwing :: string?, "backhand")
		press(k, LMB)
		build(k, m, 0.15, false)
		build(k, m, 0.1, false)
		release(k, LMB)
		local hold = build(k, m, 0.05, false)
		T.eq(hold.release :: string?, "smash")
		T.eq(hold.basicSwing, nil)
	end)

	T.it("a short click while serving stays a serve-button release (no basic swing)", function()
		local k, m = M.newKeyState(), M.newMouseAccum()
		press(k, LMB)
		build(k, m, 0.05, true)
		release(k, LMB)
		local i = build(k, m, 0.05, true)
		T.eq(i.basicSwing, nil)
		T.eq(i.release :: string?, "smash")
	end)

	T.it("Space charges jump and releases", function()
		local k, m = M.newKeyState(), M.newMouseAccum()
		press(k, "Space")
		build(k, m, 0.1, false)
		local i = build(k, m, 0.1, false)
		T.near(i.jumpCharge, 0.2, 1e-9)
		T.eq(i.jumpRelease, false)
		release(k, "Space")
		local r = build(k, m, 0.1, false)
		T.eq(r.jumpRelease, true)
		T.eq(r.jumpCharge, 0)
	end)

	T.it("C and Alt are edge triggers", function()
		local k, m = M.newKeyState(), M.newMouseAccum()
		press(k, "C")
		press(k, "LeftAlt")
		local i = build(k, m, 0.01, false)
		T.eq(i.dive, true)
		T.eq(i.netShot, true)
		local j = build(k, m, 0.01, false)
		T.eq(j.dive, false)
		T.eq(j.netShot, false)
	end)

	T.it("touch and gamepad codes drive the same intents", function()
		local k, m = M.newKeyState(), M.newMouseAccum()
		press(k, "TouchSmash")
		press(k, "ButtonX")
		build(k, m, 0.1, false)
		local i = build(k, m, 0.1, false)
		T.eq(i.charging :: string?, "smash")
		T.near(i.chargeTime, 0.2, 1e-9)
		T.eq(i.netShot, false) -- edge was consumed by the first frame
		release(k, "TouchSmash")
		T.eq(build(k, m, 0.1, false).release :: string?, "smash")
	end)
end)

T.describe("InputMap.buildIntent with rebound controls", function()
	T.it("jump on J, smash on K; old keys no longer work", function()
		local c = controls({ jump = { "J" }, smash = { "K" } })
		local k, m = M.newKeyState(), M.newMouseAccum()
		press(k, "J")
		press(k, "K")
		press(k, "Space")
		press(k, LMB)
		build(k, m, 0.1, false, c)
		local i = build(k, m, 0.1, false, c)
		T.near(i.jumpCharge, 0.2, 1e-9)
		T.eq(i.charging :: string?, "smash")
		T.near(i.chargeTime, 0.2, 1e-9)
		release(k, "J")
		release(k, "K")
		local r = build(k, m, 0.1, false, c)
		T.eq(r.jumpRelease, true)
		T.eq(r.release :: string?, "smash")
		local k2 = M.newKeyState()
		press(k2, "Space")
		press(k2, LMB)
		local o = build(k2, M.newMouseAccum(), 0.1, false, c)
		T.eq(o.jumpCharge, 0)
		T.eq(o.charging, nil)
	end)

	T.it("movement, swings, dive and net use the rebound keys; any code in a list triggers", function()
		local c = controls({ up = { "Up" }, left = { "Left", "A" }, backhand = { "U" }, dive = { "V" }, net = { "N" } })
		local k, m = M.newKeyState(), M.newMouseAccum()
		for _, code in { "Up", "A", "U", "V", "N" } do
			press(k, code)
		end
		local i = build(k, m, 0.01, false, c)
		T.eq(i.move.x, -1)
		T.eq(i.move.z, -1)
		T.eq(i.basicSwing :: string?, "backhand")
		T.eq(i.dive, true)
		T.eq(i.netShot, true)
	end)

	T.it("serve remap follows the drop and clear bindings", function()
		local c = controls({ drop = { "X" }, clear = { "Z" } })
		local k, m = M.newKeyState(), M.newMouseAccum()
		press(k, "X")
		T.eq(build(k, m, 0.1, true, c).charging :: string?, "serveShort")
		release(k, "X")
		press(k, "Z")
		T.eq(build(k, m, 0.1, true, c).charging :: string?, "serveLong")
	end)

	T.it("mouse sensitivity scales racket movement", function()
		local k = M.newKeyState()
		local m = M.newMouseAccum()
		m.dx, m.dy = 50, -50
		local i = build(k, m, 0.1, false, controls({}, 2))
		T.near(i.racket.x, 50 * SENS * 2, 1e-9)
		T.near(i.racket.y, 50 * SENS * 2, 1e-9)
	end)

	T.it("does not mutate the frozen defaults", function()
		local k = M.newKeyState()
		press(k, "W")
		local ok = pcall(build, k, M.newMouseAccum(), 0.1, false)
		T.truthy(ok)
		T.truthy(table.isfrozen(M.DEFAULT_KEYS))
	end)
end)

T.describe("InputMap.moveRelativeToYaw", function()
	T.it("yaw 0 is the court mapping, yaw 90 deg turns W sideways, yaw 180 deg flips both axes", function()
		local straight = M.moveRelativeToYaw({ x = 0, z = -1 }, 0)
		T.near(straight.x, 0, 1e-9)
		T.near(straight.z, -1, 1e-9)
		local side = M.moveRelativeToYaw({ x = 0, z = -1 }, math.pi / 2)
		T.near(side.x, 1, 1e-9) -- looking right: forward is +x
		T.near(side.z, 0, 1e-9)
		T.near(M.moveRelativeToYaw({ x = 1, z = 0 }, math.pi / 2).z, 1, 1e-9) -- D while looking right = toward the camera
		local far = M.moveRelativeToYaw({ x = 1, z = -1 }, math.pi) -- far end: forward is +z, right is -x
		T.near(far.x, -1, 1e-9)
		T.near(far.z, 1, 1e-9)
	end)
end)

T.describe("InputMap.clear", function()
	T.it("drops held keys without firing releases", function()
		local k, m = M.newKeyState(), M.newMouseAccum()
		press(k, LMB)
		build(k, m, 0.1, false)
		M.clear(k)
		local i = build(k, m, 0.1, false)
		T.eq(i.charging, nil)
		T.eq(i.release, nil)
		T.eq(i.chargeTime, 0)
	end)
end)

-- Ported from the web's intent.test.ts "shoulder look".
T.describe("InputMap shoulder look", function()
	T.it("yaw and pitch accumulate from the mouse (right = turn right, up = look up) and clamp", function()
		local look = M.newLook()
		M.stepLook(look, 100, -40, M.LOOK_SENS)
		T.near(look.yaw, 100 * M.LOOK_SENS, 1e-9)
		T.near(look.pitch, 40 * M.LOOK_SENS, 1e-9)
		M.stepLook(look, 100, -40, M.LOOK_SENS)
		T.near(look.yaw, 200 * M.LOOK_SENS, 1e-9)
		M.stepLook(look, 1e6, -1e6, M.LOOK_SENS)
		T.near(look.yaw, M.YAW_LIMIT, 1e-9)
		T.near(look.pitch, M.PITCH_MAX, 1e-9)
		M.stepLook(look, -1e6, 1e6, M.LOOK_SENS)
		T.near(look.yaw, -M.YAW_LIMIT, 1e-9)
		T.near(look.pitch, M.PITCH_MIN, 1e-9)
		T.near(M.YAW_LIMIT, 100 * math.pi / 180, 1e-9)
		T.near(M.PITCH_MIN, -15 * math.pi / 180, 1e-9)
		T.near(M.PITCH_MAX, 70 * math.pi / 180, 1e-9)
	end)

	T.it("buildIntent with a look turns the view, scaled by mouseSensitivity, and leaves the racket alone", function()
		local k, m, look = M.newKeyState(), M.newMouseAccum(), M.newLook()
		m.dx, m.dy = 50, 20
		local i = build(k, m, 0.01, false, controls({}, 2), look)
		T.near(look.yaw, 50 * M.LOOK_SENS * 2, 1e-9)
		T.near(look.pitch, -20 * M.LOOK_SENS * 2, 1e-9)
		T.eq(i.racket.x, 0)
		T.eq(i.racket.y, 0)
		T.eq(m.dx, 0)
	end)

	T.it("movement rotates with yaw: yaw 0 is the court mapping, yaw 90 deg turns W sideways", function()
		local k, m, look = M.newKeyState(), M.newMouseAccum(), M.newLook()
		press(k, "W")
		local straight = build(k, m, 0.01, false, nil, look).move
		T.near(straight.x, 0, 1e-9)
		T.near(straight.z, -1, 1e-9)
		look.yaw = math.pi / 2
		local side = build(k, m, 0.01, false, nil, look).move
		T.near(side.x, 1, 1e-9) -- looking right: forward is +x
		T.near(side.z, 0, 1e-9)
	end)

	T.it("without a look buildIntent is unchanged: mouse moves the racket, keys are court axes", function()
		local k, m = M.newKeyState(), M.newMouseAccum()
		press(k, "W")
		m.dx = 100
		local i = build(k, m, 0.5, false)
		T.eq(i.move.z, -1)
		T.near(i.racket.x, 100 * SENS, 1e-9)
	end)
end)
