--!strict
local T = require("./t")
local P = require("../src/shared/MatchProtocol")

local function good(): { [string]: any }
	local i: any = P.idleIntent()
	i.move = { x = 0.5, z = -1 }
	i.release = "smash"
	return i
end

T.describe("MatchProtocol.sanitizeIntent", function()
	T.it("keeps a valid intent", function()
		local out = P.sanitizeIntent(good())
		T.truthy(out ~= nil)
		local o = out :: any
		T.eq(o.move.x, 0.5)
		T.eq(o.release, "smash")
	end)

	T.it("clamps numbers into range", function()
		local raw = good()
		raw.move = { x = 9, z = -9 }
		raw.chargeTime = 99
		raw.jumpCharge = -4
		local o = P.sanitizeIntent(raw) :: any
		T.eq(o.move.x, 1)
		T.eq(o.move.z, -1)
		T.eq(o.chargeTime, P.MAX_CHARGE_SECONDS)
		T.eq(o.jumpCharge, 0)
	end)

	T.it("rejects wrong shapes, NaN, infinity and unknown shots", function()
		local bad: { { [string]: any } } = {}
		local a = good()
		a.move = "fast"
		table.insert(bad, a)
		local b = good()
		b.racket = { x = 0 / 0, y = 0 }
		table.insert(bad, b)
		local c = good()
		c.chargeTime = math.huge
		table.insert(bad, c)
		local d = good()
		d.release = "teleport"
		table.insert(bad, d)
		local e = good()
		e.dive = "yes"
		table.insert(bad, e)
		local f = good()
		f.basicSwing = "both"
		table.insert(bad, f)
		for k, raw in bad do
			T.eq(P.sanitizeIntent(raw), nil, `case {k}`)
		end
		T.eq(P.sanitizeIntent(nil), nil, "nil")
		T.eq(P.sanitizeIntent(5), nil, "number")
	end)

	T.it("drops unknown fields and never returns the input table", function()
		local raw = good()
		raw.coins = 1e9
		local o = P.sanitizeIntent(raw) :: any
		T.eq(o.coins, nil)
		T.truthy(o ~= raw)
		T.truthy(o.move ~= raw.move)
	end)
end)

T.describe("MatchProtocol remotes", function()
	T.it("names the review remote", function()
		T.eq(P.REMOTES.review, "MatchReview")
	end)
end)
