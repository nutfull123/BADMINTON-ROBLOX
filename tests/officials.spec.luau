--!strict
local T = require("./t")
local Officials = require("../src/shared/Officials")
local Rally = require("../src/shared/Rally")
local Rules = require("../src/shared/Rules")
local Sim = require("../src/shared/Sim")
local Types = require("../src/shared/Types")

type MatchState = Types.MatchState
type Side = Types.Side
type Vec3 = Types.Vec3

local function at(x: number, z: number): Vec3
	return { x = x, y = 0, z = z }
end

-- Play points in order; returns the state before the last point and after it.
local function play(m: MatchState, winners: { Side }): (MatchState, MatchState)
	local before = m
	for _, w: Side in winners do
		before = m
		m = Rules.awardRally(m, w)
	end
	return before, m
end
local function rep(side: Side, n: number): { Side }
	local out: { Side } = {}
	for i = 1, n do
		out[i] = side
	end
	return out
end
local function callsFor(m: MatchState, winners: { Side }, reason: Rally.RallyReason?): { string }
	local before, after = play(m, winners)
	return Officials.calls(before, after, { winner = winners[#winners], reason = reason or "in" })
end
local function join(l: { string }): string
	return table.concat(l, " | ")
end
local function fresh(): MatchState
	return Rules.createMatch(Rules.FORMAT_3X21, "near")
end
local function wonGame(): MatchState
	local m = fresh()
	for _ = 1, 21 do
		m = Rules.awardRally(m, "near")
	end
	return m
end

T.describe("umpire calls", function()
	T.it("opens the game", function()
		T.eq(Officials.opening(fresh()), "Love all, play")
	end)

	T.it("server keeps serving: server's score first, Love for 0", function()
		T.eq(join(callsFor(fresh(), { "near" })), "1, Love")
	end)

	T.it("service over, with the new server's score first", function()
		T.eq(join(callsFor(fresh(), { "far" })), "Service over | 1, Love")
		T.eq(join(callsFor(fresh(), { "near", "far" })), "Service over | 1 all")
		T.eq(join(callsFor(fresh(), { "near", "near", "far" })), "Service over | 1, 2")
	end)

	T.it("ties are called all", function()
		T.eq(join(callsFor(fresh(), { "near", "far", "near", "far" })), "Service over | 2 all")
	end)

	T.it("a fault is called first", function()
		T.eq(join(callsFor(fresh(), { "far" }, "fault")), "Fault | Service over | 1, Love")
		T.eq(callsFor(fresh(), { "far" }, "serve-fault")[1], "Fault")
	end)

	T.it("game point and match point", function()
		T.eq(join(callsFor(fresh(), rep("near", 19))), "19, Love")
		T.eq(join(callsFor(fresh(), rep("near", 20))), "20, Love | Game point")
		T.eq(wonGame().gamesWon.near, 1)
		T.eq(join(callsFor(wonGame(), rep("near", 20))), "20, Love | Match point")
	end)

	T.it("no game point at 20 all (win by two)", function()
		local winners: { Side } = {}
		for _ = 1, 20 do
			table.insert(winners, "near")
			table.insert(winners, "far")
		end
		T.eq(join(callsFor(fresh(), winners)), "Service over | 20 all")
	end)

	T.it("interval at 11 in a game to 21 and at 8 in a game to 15", function()
		T.eq(join(callsFor(fresh(), rep("near", 11))), "11, Love | Interval")
		local c = Rules.createMatch(Rules.FORMAT_3X15, "near")
		T.eq(join(callsFor(c, rep("near", 8))), "8, Love | Interval")
		T.eq(join(callsFor(c, rep("near", 7))), "7, Love")
		T.eq(join(callsFor(c, rep("near", 9))), "9, Love") -- only once per game
	end)

	T.it("game won, then the next game starts", function()
		T.eq(join(callsFor(fresh(), rep("near", 21))), "Game won by near | Love all, play")
	end)

	T.it("match won", function()
		T.eq(join(callsFor(wonGame(), rep("near", 21))), "Game won by near | Match won by near")
		T.eq(join(callsFor(wonGame(), rep("near", 21), "fault")), "Fault | Game won by near | Match won by near")
	end)

	T.it("silent once the match is over", function()
		local m = wonGame()
		for _ = 1, 21 do
			m = Rules.awardRally(m, "near")
		end
		T.truthy(m.winner ~= nil, "over")
		T.eq(#Officials.calls(m, Rules.awardRally(m, "far"), { winner = "far", reason = "in" }), 0)
	end)
end)

T.describe("line calls", function()
	local single = { doubles = false }
	local function always(v: number): () -> number
		return function()
			return v
		end
	end

	T.it("always right beyond 4 cm, whatever the roll", function()
		T.eq(Officials.lineCall(at(2.59 - 0.05, -3), "in", single, always(0)), "in")
		T.eq(Officials.lineCall(at(2.59 + 0.05, -3), "out", single, always(0)), "out")
		T.eq(Officials.lineCall(at(0, 6.7 + 0.5), "out", single, always(0)), "out")
		T.eq(Officials.lineCall(at(0, 6.7 - 0.5), "in", single, always(0)), "in")
		T.eq(Officials.lineCall(at(2.59 - 0.04, -3), "in", single, always(0)), "in") -- exactly 4 cm
	end)

	T.it("error probability is linear: 10% on the line, 5% at 2 cm", function()
		T.eq(Officials.lineCall(at(2.59, -3), "in", single, always(0.099)), "out")
		T.eq(Officials.lineCall(at(2.59, -3), "in", single, always(0.101)), "in")
		T.eq(Officials.lineCall(at(2.59 - 0.02, -3), "in", single, always(0.049)), "out")
		T.eq(Officials.lineCall(at(2.59 - 0.02, -3), "in", single, always(0.051)), "in")
		T.eq(Officials.lineCall(at(2.59 + 0.02, -3), "out", single, always(0.049)), "in")
	end)

	T.it("on the line, about 10% of calls are wrong", function()
		local seededRoll = Sim.seeded(20261202) -- a fixed seed: the same rolls every run, never a flaky test
		local wrong, n = 0, 20000
		for _ = 1, n do
			if Officials.lineCall(at(2.59, -3), "in", single, seededRoll) == "out" then
				wrong += 1
			end
		end
		T.near(wrong / n, 0.10, 0.015, "wrong rate")
	end)

	T.it("doubles use the wider side line", function()
		T.eq(Officials.lineCall(at(2.9, -3), "in", { doubles = true }, always(0)), "in")
		T.eq(Officials.lineCall(at(3.05, -3), "in", { doubles = true }, always(0)), "out") -- on the doubles line, roll 0
		T.eq(Officials.lineCall(at(3.05, -3), "in", single, always(0)), "in") -- far from the singles line
	end)

	T.it("serves are judged against the service box lines", function()
		local ctx = { doubles = false, side = "far" :: Side, serve = true, court = "right" :: Types.ServiceCourt }
		local d, name = Officials.nearestLine(at(-1, -1.99), ctx)
		T.near(d, 0.01, 1e-9, "distance")
		T.eq(name, "short service line")
		local _, n2 = Officials.nearestLine(at(-0.01, -4), ctx)
		T.eq(n2, "centre line")
		T.eq(Officials.lineCall(at(-1, -1.98), "in", ctx, always(0)), "out") -- on the line, roll 0: wrong
		T.eq(Officials.lineCall(at(-1, -3), "in", ctx, always(0)), "in")
	end)
end)

T.describe("VAR", function()
	T.it("gives each side two challenges", function()
		local c = Officials.newChallenges()
		T.eq(c.near, 2)
		T.eq(c.far, 2)
	end)

	T.it("a successful challenge keeps the count", function()
		local c = Officials.newChallenges()
		local r = Officials.challenge(c, "near", "out", "in")
		T.eq(r.overturned, true)
		T.eq(r.state.near, 2)
		T.eq(r.state.far, 2)
		T.eq(c.near, 2, "input untouched")
	end)

	T.it("an unsuccessful challenge loses one, only for that side", function()
		local r = Officials.challenge(Officials.newChallenges(), "far", "in", "in")
		T.eq(r.overturned, false)
		T.eq(r.state.far, 1)
		T.eq(r.state.near, 2)
		T.eq(Officials.challenge(r.state, "far", "out", "out").state.far, 0)
	end)

	T.it("with none left a side cannot challenge", function()
		local r = Officials.challenge({ near = 0, far = 2 }, "near", "out", "in")
		T.eq(r.overturned, false)
		T.eq(r.state.near, 0)
	end)

	T.it("counts reset each game", function()
		local spent = { near = 0, far = 1 }
		local before, after = play(fresh(), rep("near", 5))
		T.eq(Officials.rollover(spent, before, after).far, 1)
		local b2, a2 = play(fresh(), rep("near", 21))
		T.eq(Officials.rollover(spent, b2, a2).far, 2)
		T.eq(Officials.rollover(spent, b2, a2).near, 2)
	end)

	T.it("review view shows landing, nearest line, mm and verdict", function()
		local v = Officials.reviewView(at(2.59 + 0.0123, -3), "out")
		T.eq(v.verdict, "OUT")
		T.eq(v.line, "side line")
		T.eq(v.distanceMm, 12)
		T.near(v.landing.x, 2.6023, 1e-9)
		local w = Officials.reviewView(at(0, 6.7 - 0.037), "in")
		T.eq(w.verdict, "IN")
		T.eq(w.line, "back line")
		T.eq(w.distanceMm, 37)
	end)
end)
