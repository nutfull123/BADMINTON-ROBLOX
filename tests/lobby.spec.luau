--!strict
local T = require("./t")
local Lobby = require("../src/shared/Lobby")
local Rules = require("../src/shared/Rules")

local function okState(r: Lobby.ActionResult, msg: string?): Lobby.State
	T.eq(r.ok, true, msg or tostring(r.reason))
	return r.state
end

T.describe("Lobby seats and joining", function()
	T.it("joins a chosen seat or the first free seat, rejects taken/duplicate/invalid seats", function()
		local s0 = Lobby.create()
		local r1 = Lobby.join(s0, 101, { side = "near", slot = 1 })
		local s1 = okState(r1)
		T.eq(s1.hostId, 101)
		T.eq(#s1.seats, 2)
		T.eq(s1.seats[1].userId, 101)

		-- duplicate user
		local dup = Lobby.join(s1, 101, { side = "far", slot = 1 })
		T.eq(dup.ok, false)
		T.truthy(dup.reason ~= nil)
		T.eq(dup.state, s1)

		-- taken seat
		local taken = Lobby.join(s1, 202, { side = "near", slot = 1 })
		T.eq(taken.ok, false)
		T.eq(taken.state, s1)

		-- slot 2 rejected in 1v1
		local badSlot = Lobby.join(s1, 202, { side = "near", slot = 2 })
		T.eq(badSlot.ok, false)
		T.eq(badSlot.state, s1)

		-- auto-seat picks far 1
		local s2 = okState(Lobby.join(s1, 202))
		T.eq(s2.seats[2].userId, 202)
		T.eq(s2.seats[2].side, "far")

		-- lobby full
		local full = Lobby.join(s2, 303)
		T.eq(full.ok, false)
		T.eq(full.state, s2)
	end)

	T.it("switchSeat moves to an empty seat, clears ready, and rejects occupied or invalid seats", function()
		local s = Lobby.create({ mode = "2v2", format = "1x15", botLevel = "medium" })
		s = okState(Lobby.join(s, 1, { side = "near", slot = 1 }))
		s = okState(Lobby.join(s, 2, { side = "far", slot = 1 }))
		s = okState(Lobby.setReady(s, 1, true))

		-- occupied seat rejected
		local busy = Lobby.switchSeat(s, 1, { side = "far", slot = 1 })
		T.eq(busy.ok, false)
		T.eq(busy.state, s)

		-- same seat rejected
		local same = Lobby.switchSeat(s, 1, { side = "near", slot = 1 })
		T.eq(same.ok, false)

		-- empty seat succeeds and clears ready
		local moved = okState(Lobby.switchSeat(s, 1, { side = "near", slot = 2 }))
		T.eq(moved.seats[1].userId == nil, true)
		T.eq(moved.seats[3].userId, 1)
		T.eq(moved.seats[3].ready, false)
	end)
end)

T.describe("Lobby host and settings", function()
	T.it("passes host to the next earliest joiner when host leaves, and clears when empty", function()
		local s = Lobby.create({ mode = "2v2", format = "1x15", botLevel = "medium" })
		s = okState(Lobby.join(s, 10))
		s = okState(Lobby.join(s, 20))
		s = okState(Lobby.join(s, 30))
		T.eq(s.hostId, 10)

		-- non-host leaving keeps host
		local s2 = okState(Lobby.leave(s, 20))
		T.eq(s2.hostId, 10)

		-- host leaving passes to 30
		local s3 = okState(Lobby.leave(s2, 10))
		T.eq(s3.hostId, 30)

		-- last player leaving clears host
		local s4 = okState(Lobby.leave(s3, 30))
		T.eq(s4.hostId == nil, true)

		-- leaving when not in lobby is refused
		local bad = Lobby.leave(s4, 999)
		T.eq(bad.ok, false)
		T.eq(bad.state, s4)
	end)

	T.it("allows only host to change settings, validates values, and re-seats on 2v2 -> 1v1", function()
		local s = Lobby.create({ mode = "2v2", format = "1x15", botLevel = "medium" })
		s = okState(Lobby.join(s, 1, { side = "near", slot = 2 }))
		s = okState(Lobby.join(s, 2, { side = "far", slot = 2 }))

		-- non-host refused
		local denied = Lobby.setSettings(s, 2, { format = "3x21" })
		T.eq(denied.ok, false)
		T.eq(denied.state, s)

		-- invalid values refused
		T.eq(Lobby.setSettings(s, 1, { mode = "3v3" :: any }).ok, false)
		T.eq(Lobby.setSettings(s, 1, { format = "5x11" :: any }).ok, false)
		T.eq(Lobby.setSettings(s, 1, { botLevel = "impossible" :: any }).ok, false)

		-- valid host change updates format and botLevel and resets ready
		s = okState(Lobby.setReady(s, 1, true))
		s = okState(Lobby.setSettings(s, 1, { format = "3x15", botLevel = "hard" }))
		T.eq(s.settings.format, "3x15")
		T.eq(s.settings.botLevel, "hard")
		T.eq(s.seats[3].ready, false)

		-- switching to 1v1 with 3 players is refused
		local s3 = okState(Lobby.join(s, 3, { side = "near", slot = 1 }))
		T.eq(Lobby.setSettings(s3, 1, { mode = "1v1" }).ok, false)

		-- switching to 1v1 with 2 players in slot 2 re-seats them into slot 1
		local s1v1 = okState(Lobby.setSettings(s, 1, { mode = "1v1" }))
		T.eq(#s1v1.seats, 2)
		T.eq(s1v1.seats[1].userId, 1)
		T.eq(s1v1.seats[2].userId, 2)
	end)
end)

T.describe("Lobby start conditions and countdown", function()
	T.it("1v1 requires both seats filled and ready", function()
		local s = Lobby.create({ mode = "1v1", format = "1x15", botLevel = "medium" })
		s = okState(Lobby.join(s, 1, { side = "near", slot = 1 }))
		s = okState(Lobby.setReady(s, 1, true))
		T.eq(Lobby.canStart(s), false)
		T.eq(s.countdown == nil, true)

		s = okState(Lobby.join(s, 2, { side = "far", slot = 1 }))
		T.eq(Lobby.canStart(s), false)
		s = okState(Lobby.setReady(s, 2, true))
		T.eq(Lobby.canStart(s), true)
		T.eq(s.countdown, Lobby.COUNTDOWN_SECONDS)
	end)

	T.it("2v2 requires all four seats filled and ready", function()
		local s = Lobby.create({ mode = "2v2", format = "3x21", botLevel = "medium" })
		for i = 1, 4 do
			s = okState(Lobby.join(s, i))
			if i < 4 then
				s = okState(Lobby.setReady(s, i, true))
				T.eq(Lobby.canStart(s), false)
			end
		end
		s = okState(Lobby.setReady(s, 4, true))
		T.eq(Lobby.canStart(s), true)
		T.eq(s.countdown, 5)
	end)

	T.it("2v2_bots starts when at least one human per side is ready (and all seated humans are ready)", function()
		local s = Lobby.create({ mode = "2v2_bots", format = "3x15", botLevel = "hard" })
		s = okState(Lobby.join(s, 1, { side = "near", slot = 1 }))
		s = okState(Lobby.join(s, 2, { side = "near", slot = 2 }))
		s = okState(Lobby.setReady(s, 1, true))
		s = okState(Lobby.setReady(s, 2, true))
		-- two humans on near, none on far -> cannot start
		T.eq(Lobby.canStart(s), false)
		T.eq(s.countdown == nil, true)

		-- move player 2 to far and ready -> one human per side -> countdown starts
		s = okState(Lobby.switchSeat(s, 2, { side = "far", slot = 1 }))
		T.eq(Lobby.canStart(s), false)
		s = okState(Lobby.setReady(s, 2, true))
		T.eq(Lobby.canStart(s), true)
		T.eq(s.countdown, 5)

		-- nobody can join a running countdown (a passer-by re-triggering the pad would restart it forever)
		local blocked = Lobby.join(s, 3, { side = "near", slot = 2 })
		T.eq(blocked.ok, false)
		T.eq(blocked.reason, "match starting")
		T.eq(blocked.state.countdown, 5)
		T.eq(Lobby.join(s, 3).ok, false)

		-- once the countdown is stopped (someone unreadies), a 3rd player may join; they must ready before it restarts
		s = okState(Lobby.setReady(s, 1, false))
		s = okState(Lobby.join(s, 3, { side = "near", slot = 2 }))
		s = okState(Lobby.setReady(s, 1, true))
		T.eq(Lobby.canStart(s), false)
		T.eq(s.countdown == nil, true)
		s = okState(Lobby.setReady(s, 3, true))
		T.eq(Lobby.canStart(s), true)
		T.eq(s.countdown, 5)
	end)

	T.it("cancels countdown on unready or leave, and launches with MatchSession opts when countdown ends", function()
		local s = Lobby.create({ mode = "2v2_bots", format = "3x21", botLevel = "hard" })
		s = okState(Lobby.join(s, 10, { side = "near", slot = 1 }))
		s = okState(Lobby.join(s, 20, { side = "far", slot = 2 }))
		s = okState(Lobby.setReady(s, 10))
		s = okState(Lobby.setReady(s, 20))
		T.eq(s.countdown, 5)

		-- tick 2 s
		local t1 = Lobby.tick(s, 2)
		T.eq(t1.launch == nil, true)
		T.near(t1.state.countdown :: number, 3, 1e-9)

		-- unready cancels countdown
		local unreadied = okState(Lobby.setReady(t1.state, 10))
		T.eq(unreadied.countdown == nil, true)

		-- ready restarts countdown at 5
		local restarted = okState(Lobby.setReady(unreadied, 10))
		T.eq(restarted.countdown, 5)

		-- leave cancels countdown
		local left = okState(Lobby.leave(restarted, 20))
		T.eq(left.countdown == nil, true)

		-- tick to completion launches match opts
		local t2 = Lobby.tick(restarted, 4.5)
		T.eq(t2.launch == nil, true)
		local t3 = Lobby.tick(t2.state, 0.5)
		T.eq(t3.state.started, true)
		T.eq(t3.state.countdown == nil, true)
		T.truthy(t3.launch ~= nil)
		local opts = t3.launch :: Lobby.MatchOpts
		T.eq(opts.doubles, true)
		T.eq(opts.format, Rules.FORMAT_3X21)
		T.eq(opts.botLevel, "hard")
		T.eq(#opts.humans, 2)
		T.eq(opts.humans[1].userId, 10)
		T.eq(opts.humans[1].side, "near")
		T.eq(opts.humans[1].slot, 1)
		T.eq(opts.humans[2].userId, 20)
		T.eq(opts.humans[2].side, "far")
		T.eq(opts.humans[2].slot, 2)

		-- no actions allowed once started
		T.eq(Lobby.join(t3.state, 30).ok, false)
		T.eq(Lobby.setReady(t3.state, 10, false).ok, false)
	end)
end)

T.describe("Lobby immutability", function()
	T.it("never mutates input state across join, ready, settings, switch, leave, and tick", function()
		local s0 = Lobby.create({ mode = "2v2_bots", format = "1x15", botLevel = "easy" })
		local s1 = okState(Lobby.join(s0, 1, { side = "near", slot = 1 }))
		local s2 = okState(Lobby.join(s1, 2, { side = "far", slot = 1 }))
		local s3 = okState(Lobby.setReady(s2, 1, true))
		local s4 = okState(Lobby.setReady(s3, 2, true))
		local s5 = Lobby.tick(s4, 1.5).state
		local s6 = okState(Lobby.setSettings(s5, 1, { format = "3x21" }))
		local s7 = okState(Lobby.switchSeat(s6, 2, { side = "far", slot = 2 }))
		local s8 = okState(Lobby.leave(s7, 1))

		T.eq(s0.hostId == nil, true)
		T.eq(#s0.order, 0)
		T.eq(s0.seats[1].userId == nil, true)

		T.eq(s1.hostId, 1)
		T.eq(#s1.order, 1)
		T.eq(s1.seats[2].userId == nil, true)

		T.eq(s2.seats[1].ready, false)
		T.eq(s3.seats[1].ready, true)
		T.eq(s3.countdown == nil, true)
		T.eq(s4.countdown, 5)
		T.near(s5.countdown :: number, 3.5, 1e-9)
		T.eq(s5.settings.format, "1x15")
		T.eq(s6.settings.format, "3x21")
		T.eq(s6.seats[2].userId, 2)
		T.eq(s7.seats[4].userId, 2)
		T.eq(s7.hostId, 1)
		T.eq(s8.hostId, 2)
	end)
end)

T.describe("Lobby solo start", function()
	T.it("starts for a lone player without ready, with doubles only in a doubles mode", function()
		local s1 = okState(Lobby.join(Lobby.create(), 7))
		local solo = Lobby.soloOpts(s1, 7) :: Lobby.MatchOpts
		T.eq(solo.doubles, false)
		T.eq(#solo.humans, 1)
		T.eq(solo.humans[1].userId, 7)
		T.eq(solo.format, Rules.FORMAT_1X15)
		local s2 = okState(Lobby.setSettings(s1, 7, { mode = "2v2_bots", botLevel = "hard" }))
		local d = Lobby.soloOpts(s2, 7) :: Lobby.MatchOpts
		T.eq(d.doubles, true)
		T.eq(d.botLevel, "hard")
	end)

	T.it("is refused when not alone, not seated or already started", function()
		local s1 = okState(Lobby.join(Lobby.create(), 7))
		local s2 = okState(Lobby.join(s1, 8))
		T.eq(Lobby.soloOpts(s2, 7) == nil, true)
		T.eq(Lobby.soloOpts(s1, 99) == nil, true)
		T.eq(Lobby.soloOpts(Lobby.create(), 7) == nil, true)
		local s3 = okState(Lobby.setReady(s2, 7, true))
		local s4 = okState(Lobby.setReady(s3, 8, true))
		local started = Lobby.tick(Lobby.tick(s4, 4).state, 2).state
		T.eq(started.started, true)
		T.eq(Lobby.soloOpts(started, 7) == nil, true)
	end)
end)
