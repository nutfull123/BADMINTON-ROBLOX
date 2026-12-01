--!strict
local T = require("./t")
local Matchmaker = require("../src/shared/Matchmaker")

local function entry(id: string, mode: Matchmaker.Mode, rating: number, partyIds: { number }, since: number): Matchmaker.Entry
	return { id = id, mode = mode, rating = rating, partyIds = partyIds, since = since }
end

T.describe("Matchmaker widening", function()
	T.it("starts at 100, widens by 50 every 10 s, and caps at 600", function()
		T.eq(Matchmaker.allowedGap(0), 100)
		T.eq(Matchmaker.allowedGap(9.9), 100)
		T.eq(Matchmaker.allowedGap(10), 150)
		T.eq(Matchmaker.allowedGap(20), 200)
		T.eq(Matchmaker.allowedGap(100), 600)
		T.eq(Matchmaker.allowedGap(500), 600)
	end)
end)

T.describe("Matchmaker 1v1 pairing", function()
	T.it("prefers the closest rating gap and leaves unmatched entries remaining", function()
		local entries = {
			entry("a", "1v1", 1000, { 1 }, 100),
			entry("b", "1v1", 1090, { 2 }, 100),
			entry("c", "1v1", 1020, { 3 }, 100),
		}
		local res = Matchmaker.pick(entries, 100)
		T.eq(#res.matches, 1)
		T.eq(res.matches[1].mode, "1v1")
		T.eq(res.matches[1].gap, 20)
		T.eq(res.matches[1].seats[1].userId, 1)
		T.eq(res.matches[1].seats[1].side, "near")
		T.eq(res.matches[1].seats[1].slot, 1)
		T.eq(res.matches[1].seats[2].userId, 3)
		T.eq(res.matches[1].seats[2].side, "far")
		T.eq(res.matches[1].seats[2].slot, 1)
		T.eq(#res.remaining, 1)
		T.eq(res.remaining[1].id, "b")
	end)

	T.it("widens allowed gap by the longer waiter", function()
		local entries = {
			entry("old", "1v1", 1000, { 1 }, 80), -- waited 20 s at now=100 -> allowed 200
			entry("new", "1v1", 1180, { 2 }, 100), -- waited 0 s, gap 180
		}
		-- at now=95 (15 s wait -> allowed 150): gap 180 is too wide
		T.eq(#Matchmaker.pick(entries, 95).matches, 0)
		-- at now=100 (20 s wait -> allowed 200): paired!
		local res = Matchmaker.pick(entries, 100)
		T.eq(#res.matches, 1)
		T.eq(res.matches[1].gap, 180)
	end)

	T.it("never double-books a player across entries or matches", function()
		local entries = {
			entry("e1", "1v1", 1000, { 1 }, 100),
			entry("e2", "1v1", 1000, { 1 }, 100), -- same userId queued twice
			entry("e3", "1v1", 1005, { 2 }, 100),
			entry("e4", "1v1", 1005, { 3 }, 100),
		}
		local res = Matchmaker.pick(entries, 100)
		-- user 1 can only appear once across all matches
		local seen: { [number]: boolean } = {}
		for _, m in res.matches do
			for _, s in m.seats do
				T.eq(seen[s.userId] == nil, true, `user {s.userId} booked twice`)
				seen[s.userId] = true
			end
		end
	end)
end)

T.describe("Matchmaker 2v2 pairing", function()
	T.it("keeps a party of 2 together on the same side", function()
		local entries = {
			entry("p1", "2v2", 1100, { 10, 11 }, 100),
			entry("s1", "2v2", 1080, { 20 }, 100),
			entry("s2", "2v2", 1120, { 21 }, 100),
		}
		local res = Matchmaker.pick(entries, 100)
		T.eq(#res.matches, 1)
		T.eq(#res.remaining, 0)
		local m = res.matches[1]
		T.eq(m.mode, "2v2")
		T.eq(#m.seats, 4)
		T.eq(m.gap, 0) -- 1100 vs mean(1080, 1120) = 1100
		-- users 10 and 11 must share the same side
		local side10, side11 = "", ""
		for _, s in m.seats do
			if s.userId == 10 then
				side10 = s.side
			elseif s.userId == 11 then
				side11 = s.side
			end
		end
		T.eq(side10, side11)
		T.truthy(side10 == "near" or side10 == "far")
	end)

	T.it("pairs two parties of 2 and four solos cleanly", function()
		local entries = {
			entry("d1", "2v2", 1200, { 1, 2 }, 100),
			entry("d2", "2v2", 1240, { 3, 4 }, 100),
			entry("s1", "2v2", 900, { 5 }, 100),
			entry("s2", "2v2", 920, { 6 }, 100),
			entry("s3", "2v2", 910, { 7 }, 100),
			entry("s4", "2v2", 930, { 8 }, 100),
		}
		local res = Matchmaker.pick(entries, 100)
		T.eq(#res.matches, 2)
		T.eq(#res.remaining, 0)
	end)

	T.it("is deterministic for the same input order and does not mutate input", function()
		local entries = {
			entry("a", "1v1", 1000, { 1 }, 90),
			entry("b", "1v1", 1050, { 2 }, 95),
			entry("c", "1v1", 1050, { 3 }, 95),
			entry("d", "2v2", 1100, { 4, 5 }, 90),
			entry("e", "2v2", 1100, { 6, 7 }, 92),
		}
		local r1 = Matchmaker.pick(entries, 100)
		local r2 = Matchmaker.pick(entries, 100)
		T.eq(#r1.matches, #r2.matches)
		for i = 1, #r1.matches do
			T.eq(r1.matches[i].mode, r2.matches[i].mode)
			T.eq(table.concat(r1.matches[i].entryIds, ","), table.concat(r2.matches[i].entryIds, ","))
		end
		T.eq(#entries, 5)
	end)
end)

T.describe("Matchmaker edge cases", function()
	T.it("never mixes modes, even at the same rating", function()
		local entries = {
			entry("one", "1v1", 1000, { 1 }, 100),
			entry("two", "2v2", 1000, { 2 }, 100),
		}
		local res = Matchmaker.pick(entries, 100)
		T.eq(#res.matches, 0)
		T.eq(#res.remaining, 2)
	end)

	T.it("never pairs beyond the 600 cap, however long they waited", function()
		local entries = {
			entry("low", "1v1", 1000, { 1 }, 0),
			entry("high", "1v1", 1601, { 2 }, 0),
		}
		T.eq(#Matchmaker.pick(entries, 10000).matches, 0)
		entries[2].rating = 1600
		T.eq(#Matchmaker.pick(entries, 10000).matches, 1)
	end)

	T.it("breaks a 1v1 tie of equal gaps by the longest wait", function()
		local entries = {
			entry("a", "1v1", 1000, { 1 }, 100),
			entry("b", "1v1", 1050, { 2 }, 100),
			entry("c", "1v1", 1100, { 3 }, 50), -- waited longest; c-b is as close as a-b
		}
		local res = Matchmaker.pick(entries, 100)
		T.eq(#res.matches, 1)
		T.eq(table.concat(res.matches[1].entryIds, ","), "b,c")
	end)

	T.it("widens 2v2 by the longest waiter too", function()
		local entries = {
			entry("d1", "2v2", 1000, { 1, 2 }, 80),
			entry("d2", "2v2", 1180, { 3, 4 }, 100),
		}
		T.eq(#Matchmaker.pick(entries, 95).matches, 0) -- 15 s: allowed 150 < 180
		T.eq(#Matchmaker.pick(entries, 100).matches, 1) -- 20 s: allowed 200
	end)
end)
