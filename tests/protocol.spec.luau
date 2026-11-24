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

T.describe("MatchProtocol practice", function()
	T.it("has a skip request and a practice view (checked by the type analyzer)", function()
		local req: P.Request = { kind = "skip" }
		T.eq(req.kind, "skip")
		local drill: P.Drill = {
			index = 2, total = 8, title = "Basic", instruction = "ตีพื้นฐาน", hint = nil, tip = "Forehand first",
			successes = 1, needed = 3, message = nil, done = false,
		}
		local view: P.MatchView = {
			matchId = "x", court = 1, you = { side = "near", slot = 1 }, score = { near = 0, far = 0 }, games = { near = 0, far = 0 },
			server = "near", phase = "rally", lastPoint = nil, racket = nil, spares = 0, shuttle = 100, caption = nil, call = nil,
			challenges = nil, mode = "practice", drill = drill,
		}
		T.eq(view.mode, "practice")
		T.eq((view.drill :: P.Drill).total, 8)
	end)
end)

T.describe("MatchProtocol.newInputQueue", function()
	local function press(shot: string?): { [string]: any }
		local i = good()
		i.release = shot
		return i
	end

	T.it("gives a press to the first step only", function()
		local now = 0
		local q = P.newInputQueue(function()
			return now
		end)
		q.feed(1, press("smash"))
		T.eq(q.get(true).release, "smash")
		T.eq(q.get(true).release, nil) -- consumed
		T.eq(q.get(true).move.x, 0.5) -- the held part stays
		q.feed(2, press("drop"))
		T.eq(q.get(false).release, nil) -- a later step of the same frame never repeats it
		T.eq(q.get(true).release, "drop")
	end)

	T.it("keeps a press that arrived before the last step consumed it", function()
		local q = P.newInputQueue(function()
			return 0
		end)
		q.feed(1, press("smash"))
		q.feed(2, press(nil))
		T.eq(q.get(true).release, "smash")
	end)

	T.it("ignores old sequence numbers and bad shapes", function()
		local q = P.newInputQueue(function()
			return 0
		end)
		q.feed(5, press("smash"))
		q.feed(4, press("drop"))
		q.feed(6, "junk")
		q.feed("7", press("clear"))
		T.eq(q.get(true).release, "smash")
	end)

	T.it("goes idle when the input is stale, and clear drops pending presses", function()
		local now = 0
		local q = P.newInputQueue(function()
			return now
		end)
		q.feed(1, press("smash"))
		q.clear()
		T.eq(q.get(true).release, nil)
		T.eq(q.get(true).move.x, 0.5)
		now = P.IDLE_AFTER + 0.01
		T.eq(q.get(true).move.x, 0)
	end)
end)
