--!strict
local T = require("./t")
local M = require("../src/shared/InputMap")
local P = require("../src/shared/MatchProtocol")

local press, release, step = M.press, M.release, M.stepInput

T.describe("InputMap.stepInput movement", function()
	T.it("maps WASD and Arrows court-relatively for near side (W/Up = -z toward net, D/Right = +x)", function()
		local k = M.newKeyState()
		press(k, "W")
		press(k, "A")
		local a = step(k, 0.01, "near")
		T.eq(a.move.x, -1)
		T.eq(a.move.z, -1)
		release(k, "W")
		release(k, "A")
		press(k, "Down")
		press(k, "Right")
		local b = step(k, 0.01, "near")
		T.eq(b.move.x, 1)
		T.eq(b.move.z, 1)
	end)

	T.it("mirrors WASD and analog stick for far side so W/up still moves toward the net (+z) and D/right to own right (-x)", function()
		local k = M.newKeyState()
		press(k, "W")
		press(k, "D")
		local a = step(k, 0.01, "far")
		T.near(a.move.x, -1, 1e-9)
		T.near(a.move.z, 1, 1e-9)

		M.clear(k)
		local stick = step(k, 0.01, "far", { x = 0.6, z = -0.8 })
		T.near(stick.move.x, -0.6, 1e-9)
		T.near(stick.move.z, 0.8, 1e-9)
	end)

	T.it("cancels opposite movement keys", function()
		local k = M.newKeyState()
		press(k, "W")
		press(k, "S")
		T.eq(step(k, 0.01, "near").move.z, 0)
	end)
end)

T.describe("InputMap.stepInput shot buttons, jump, dive, and shot switch", function()
	T.it("maps LMB/RT/TouchAttack -> attack, RMB/LT/TouchSoft -> soft, Shift/RB/TouchLift -> lift", function()
		local cases: { { string } } = {
			{ M.LMB, "attack" },
			{ "ButtonR2", "attack" },
			{ "TouchAttack", "attack" },
			{ M.RMB, "soft" },
			{ "ButtonL2", "soft" },
			{ "TouchSoft", "soft" },
			{ "LeftShift", "lift" },
			{ "ButtonR1", "lift" },
			{ "TouchLift", "lift" },
		}
		for _, c in cases do
			local k = M.newKeyState()
			press(k, c[1])
			local i1 = step(k, 0.05, "near")
			T.eq(i1.held, c[2] :: any, `{c[1]} held`)
			T.eq(i1.pressed, c[2] :: any, `{c[1]} pressed`)
			T.eq(i1.released, false)

			local i2 = step(k, 0.05, "near")
			T.eq(i2.held, c[2] :: any)
			T.eq(i2.pressed, nil, `{c[1]} pressed consumed`)

			release(k, c[1])
			local i3 = step(k, 0.05, "near")
			T.eq(i3.held, nil)
			T.eq(i3.released, true, `{c[1]} released`)
		end
	end)

	T.it("switches to a newly pressed shot button cleanly without emitting a release", function()
		local k = M.newKeyState()
		press(k, M.LMB)
		local s1 = step(k, 0.1, "near")
		T.eq(s1.pressed, "attack")

		-- Hold Attack and press Soft (or slide TouchAttack -> TouchSoft)
		press(k, M.RMB)
		local s2 = step(k, 0.1, "near")
		T.eq(s2.held, "soft")
		T.eq(s2.pressed, "soft")
		T.eq(s2.released, false)

		-- Slide switch helper directly swaps held touch button without a spurious release
		M.switchTouch(k, M.RMB, "TouchLift")
		local s3 = step(k, 0.1, "near")
		T.eq(s3.held, "lift")
		T.eq(s3.pressed, "lift")
		T.eq(s3.released, false)
	end)

	T.it("charges Jump (Space/A/TouchJump) up to MAX_JUMP_SECONDS and fires jumpRelease on release", function()
		local k = M.newKeyState()
		press(k, "Space")
		step(k, 0.2, "near")
		local i = step(k, 0.2, "near")
		T.near(i.jumpCharge, 0.4, 1e-9)
		T.eq(i.jumpRelease, false)

		local clamped = step(k, 5.0, "near")
		T.eq(clamped.jumpCharge, P.MAX_JUMP_SECONDS)

		release(k, "Space")
		local r = step(k, 0.05, "near")
		T.eq(r.jumpRelease, true)
		T.eq(r.jumpCharge, 0)
	end)

	T.it("fires Dive (C/B/TouchDive) on press edge only", function()
		local k = M.newKeyState()
		press(k, "ButtonB")
		T.eq(step(k, 0.05, "near").dive, true)
		T.eq(step(k, 0.05, "near").dive, false)
	end)

	T.it("clear drops all keys without firing releases", function()
		local k = M.newKeyState()
		press(k, M.LMB)
		step(k, 0.1, "near")
		M.clear(k)
		local i = step(k, 0.1, "near")
		T.eq(i.held, nil)
		T.eq(i.pressed, nil)
		T.eq(i.released, false)
	end)
end)
