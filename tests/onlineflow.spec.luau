--!strict
local T = require("./t")
local Matchmaker = require("../src/shared/Matchmaker")
local OnlineFlow = require("../src/shared/OnlineFlow")
local Ranking = require("../src/shared/Ranking")

local function seeded(seed: number): () -> number
	return function()
		seed = (seed * 1664525 + 1013904223) % 4294967296
		return seed / 4294967296
	end
end

local function entry(id: string, mode: Matchmaker.Mode, rating: number, partyIds: { number }): Matchmaker.Entry
	return { id = id, mode = mode, rating = rating, partyIds = partyIds, since = 0 }
end

local function matchTicket(mode: Matchmaker.Mode): OnlineFlow.Ticket
	local entries = if mode == "1v1"
		then { entry("a", mode, 1000, { 11 }), entry("b", mode, 1010, { 22 }) }
		else { entry("a", mode, 1000, { 11, 12 }), entry("b", mode, 1010, { 21, 22 }) }
	local m = Matchmaker.pick(entries, 0).matches[1]
	return OnlineFlow.ticketFromMatch("t1", m)
end

T.describe("OnlineFlow room codes", function()
	T.it("makes 6 characters from the unambiguous alphabet", function()
		local rand = seeded(7)
		for _ = 1, 200 do
			local code = OnlineFlow.newCode(rand)
			T.eq(#code, 6)
			T.eq(OnlineFlow.normalizeCode(code), code)
		end
		T.eq(#OnlineFlow.newCode(function() return 0.9999999 end), 6, "the top of the range stays inside the alphabet")
		T.eq(#OnlineFlow.newCode(function() return 0 end), 6)
	end)

	T.it("normalizes what a player typed and rejects the rest", function()
		T.eq(OnlineFlow.normalizeCode(" abc-23k "), "ABC23K")
		T.eq(OnlineFlow.normalizeCode("ABC23"), nil, "too short")
		T.eq(OnlineFlow.normalizeCode("ABC23KK"), nil, "too long")
		T.eq(OnlineFlow.normalizeCode("ABC0OK"), nil, "0 and O are not in the alphabet")
		T.eq(OnlineFlow.normalizeCode("ABC23!"), nil)
		T.eq(OnlineFlow.normalizeCode(123456), nil)
		T.eq(OnlineFlow.normalizeCode(nil), nil)
		T.eq(OnlineFlow.normalizeCode(string.rep("A", 5000)), nil)
	end)

	T.it("validRoom checks the shape and drops extra keys", function()
		local r = OnlineFlow.validRoom({ reservedServerId = "g", mode = "2v2", host = 5, junk = 1 })
		T.truthy(r)
		T.eq((r :: any).junk, nil)
		T.eq(OnlineFlow.validRoom({ reservedServerId = "g", mode = "3v3", host = 5 }), nil)
		T.eq(OnlineFlow.validRoom({ reservedServerId = "", mode = "1v1", host = 5 }), nil)
		T.eq(OnlineFlow.validRoom({ reservedServerId = "g", mode = "1v1", host = -1 }), nil)
		T.eq(OnlineFlow.validRoom("x"), nil)
	end)
end)

T.describe("OnlineFlow tickets", function()
	T.it("a queue match becomes a valid ticket in both modes", function()
		local modes: { Matchmaker.Mode } = { "1v1", "2v2" }
		for _, mode: Matchmaker.Mode in modes do
			local t = matchTicket(mode)
			T.eq(t.ranked, true)
			local v = OnlineFlow.validTicket(t)
			T.truthy(v)
			T.eq(#(v :: OnlineFlow.Ticket).seats, if mode == "1v1" then 2 else 4)
		end
		T.eq((OnlineFlow.seatOf(matchTicket("1v1"), 22) :: OnlineFlow.Seat).side, "far")
		T.eq(OnlineFlow.seatOf(matchTicket("1v1"), 99), nil)
	end)

	T.it("rejects a bad roster", function()
		local function bad(change: (t: any) -> ()): boolean
			local t: any = matchTicket("2v2")
			change(t)
			return OnlineFlow.validTicket(t) == nil
		end
		T.eq(bad(function(t) t.seats[2].userId = t.seats[1].userId end), true, "same player twice")
		T.eq(bad(function(t) t.seats[2].side, t.seats[2].slot = t.seats[1].side, t.seats[1].slot end), true, "same seat twice")
		T.eq(bad(function(t) table.remove(t.seats) end), true, "short roster")
		T.eq(bad(function(t) t.seats[1].slot = 3 end), true)
		T.eq(bad(function(t) t.seats[1].side = "left" end), true)
		T.eq(bad(function(t) t.kind = "other" end), true)
		T.eq(bad(function(t) t.ranked = "yes" end), true)
		T.eq(bad(function(t) t.mode = "1v1" end), true, "four seats in a singles ticket")
		T.eq(bad(function(t) t.id = string.rep("x", 100) end), true)
		T.eq(OnlineFlow.validTicket(nil), nil)
		T.eq(OnlineFlow.validTicket({}), nil)
	end)

	T.it("a room ticket has no seats and is never ranked", function()
		T.truthy(OnlineFlow.validTicket(OnlineFlow.roomTicket("r", "2v2", 5, "ABC23K")))
		local t: any = OnlineFlow.roomTicket("r", "2v2", 5, "ABC23K")
		t.ranked = true
		T.eq(OnlineFlow.validTicket(t), nil)
		t = OnlineFlow.roomTicket("r", "2v2", 5, "ABC23K")
		t.seats = { { userId = 1, side = "near", slot = 1 } }
		T.eq(OnlineFlow.validTicket(t), nil)
		t = OnlineFlow.roomTicket("r", "2v2", 5, "ABC23K")
		T.eq((OnlineFlow.validTicket(t) :: OnlineFlow.Ticket).code, "ABC23K")
		t.code = "nope"
		T.eq(OnlineFlow.validTicket(t), nil, "a room needs a well-formed code")
	end)

	T.it("roomSeats puts the host near 1 and fills far 1, near 2, far 2", function()
		local s = OnlineFlow.roomSeats("2v2", { 1, 2, 3, 4 }) :: { OnlineFlow.Seat }
		T.eq(s[1].side .. s[1].slot, "near1")
		T.eq(s[2].side .. s[2].slot, "far1")
		T.eq(s[3].side .. s[3].slot, "near2")
		T.eq(s[4].side .. s[4].slot, "far2")
		T.eq(#(OnlineFlow.roomSeats("2v2", { 1, 2 }) :: { OnlineFlow.Seat }), 2, "bots fill the rest")
		T.eq(OnlineFlow.roomSeats("1v1", { 1 }), nil, "needs two players")
		T.eq(OnlineFlow.roomSeats("1v1", { 1, 2, 3 }), nil, "too many")
		T.eq(OnlineFlow.roomSeats("2v2", { 1, 1 }), nil, "repeated player")
	end)
end)

T.describe("OnlineFlow ratings", function()
	T.it("applies a singles result to the ticket's mode only", function()
		local t = matchTicket("1v1")
		local boards = { [11] = Ranking.newBoard(), [22] = Ranking.newBoard() }
		local out = OnlineFlow.applyRatings(t, boards, "near")
		T.eq(out[11]["1v1"].rating, 1020) -- K 40, even match: +20
		T.eq(out[22]["1v1"].rating, 980)
		T.eq(out[11]["1v1"].games, 1)
		T.eq(out[11]["1v1"].wins, 1)
		T.eq(out[11]["2v2"].games, 0, "the other mode is untouched")
		T.eq(boards[11]["1v1"].rating, 1000, "inputs are not mutated")
	end)

	T.it("applies a doubles result to all four, a missing board starts fresh", function()
		local t = matchTicket("2v2")
		local out = OnlineFlow.applyRatings(t, { [11] = Ranking.newBoard() }, "far")
		for _, uid in { 11, 12, 21, 22 } do
			T.truthy(out[uid], `board for {uid}`)
			T.eq(out[uid]["2v2"].games, 1)
		end
		T.eq(out[21]["2v2"].wins, 1)
		T.eq(out[11]["2v2"].wins, 0)
		T.truthy(out[21]["2v2"].rating > 1000)
		T.truthy(out[11]["2v2"].rating < 1000)
	end)

	T.it("summary gives rating and tier per mode", function()
		local b = Ranking.newBoard()
		b["2v2"].rating = 1350
		local s = OnlineFlow.summary(b)
		T.eq(s["1v1"].tier, "Silver")
		T.eq(s["2v2"].tier, "Platinum")
		T.eq(OnlineFlow.summary(nil)["1v1"].rating, 1000)
	end)
end)

T.describe("OnlineFlow queue entries and rate limit", function()
	T.it("validQueueEntry sanitizes what another server wrote", function()
		local e = OnlineFlow.validQueueEntry({ id = "a", mode = "2v2", rating = 1100, partyIds = { 1, 2 }, since = 5, junk = true })
		T.truthy(e)
		T.eq((e :: any).junk, nil)
		T.eq(OnlineFlow.validQueueEntry({ id = "a", mode = "1v1", rating = 1100, partyIds = { 1, 2 }, since = 5 }), nil, "a duo in singles")
		T.eq(OnlineFlow.validQueueEntry({ id = "a", mode = "2v2", rating = 1100, partyIds = { 1, 1 }, since = 5 }), nil, "same player twice")
		T.eq(OnlineFlow.validQueueEntry({ id = "a", mode = "2v2", rating = 1100, partyIds = {}, since = 5 }), nil)
		T.eq(OnlineFlow.validQueueEntry({ id = "a", mode = "2v2", rating = 5, partyIds = { 1 }, since = 5 }), nil, "below the floor")
		T.eq(OnlineFlow.validQueueEntry({ id = "a", mode = "2v2", rating = 1100.5, partyIds = { 1 }, since = 5 }), nil)
		T.eq(OnlineFlow.validQueueEntry({ id = "a", mode = "2v2", rating = 1100, partyIds = { 1 }, since = 0 / 0 }), nil)
		T.eq(OnlineFlow.validQueueEntry(7), nil)
	end)

	T.it("allow lets `max` hits through per window", function()
		local log: { number } = {}
		T.eq(OnlineFlow.allow(log, 0, 2, 10), true)
		T.eq(OnlineFlow.allow(log, 1, 2, 10), true)
		T.eq(OnlineFlow.allow(log, 2, 2, 10), false)
		T.eq(OnlineFlow.allow(log, 10, 2, 10), true, "the first hit left the window")
	end)
end)
