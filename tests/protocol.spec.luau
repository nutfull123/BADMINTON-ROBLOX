--!strict
local T = require("./t")
local P = require("../src/shared/MatchProtocol")

local function good(): { [string]: any }
	local i: any = P.idleInput()
	i.move = { x = 0.5, z = -1 }
	i.held = "attack"
	i.pressed = "attack"
	return i
end

T.describe("MatchProtocol.sanitizeInput", function()
	T.it("keeps a valid ControlInput", function()
		local out = P.sanitizeInput(good())
		T.truthy(out ~= nil)
		local o = out :: P.ControlInput
		T.eq(o.move.x, 0.5)
		T.eq(o.move.z, -1)
		T.eq(o.held, "attack")
		T.eq(o.pressed, "attack")
		T.eq(o.released, false)
	end)

	T.it("clamps move axes into [-1, 1]", function()
		local raw = good()
		raw.move = { x = 9, z = -9 }
		local o = P.sanitizeInput(raw) :: P.ControlInput
		T.eq(o.move.x, 1)
		T.eq(o.move.z, -1)
	end)

	T.it("rejects bad shapes, NaN, infinity, out-of-range jump times, and unknown buttons", function()
		local bad: { any } = {}
		local a = good()
		a.move = "fast"
		table.insert(bad, a)
		local b = good()
		b.move = { x = 0 / 0, z = 0 }
		table.insert(bad, b)
		local c = good()
		c.move = { x = math.huge, z = 0 }
		table.insert(bad, c)
		local d = good()
		d.jumpCharge = -0.01
		table.insert(bad, d)
		local e = good()
		e.jumpCharge = P.MAX_JUMP_SECONDS + 0.01
		table.insert(bad, e)
		local f = good()
		f.jumpCharge = 0 / 0
		table.insert(bad, f)
		local g = good()
		g.held = "smash" -- legacy shot name rejected
		table.insert(bad, g)
		local h = good()
		h.pressed = "teleport"
		table.insert(bad, h)
		local i = good()
		i.released = "yes"
		table.insert(bad, i)
		local j = good()
		j.jumpRelease = 1
		table.insert(bad, j)
		local k = good()
		k.dive = "now"
		table.insert(bad, k)

		for idx, raw in bad do
			T.eq(P.sanitizeInput(raw), nil, `case {idx}`)
		end
		T.eq(P.sanitizeInput(nil), nil, "nil")
		T.eq(P.sanitizeInput(5), nil, "number")
		T.eq(P.sanitizeInput("attack"), nil, "string")
	end)

	T.it("drops unknown fields and returns fresh tables", function()
		local raw = good()
		raw.coins = 1e9
		raw.rttClaim = 999
		local o = P.sanitizeInput(raw) :: any
		T.eq(o.coins, nil)
		T.eq(o.rttClaim, nil)
		T.truthy(o ~= raw)
		T.truthy(o.move ~= raw.move)
	end)
end)

T.describe("MatchProtocol remotes and practice", function()
	T.it("names the expected remotes", function()
		T.eq(P.REMOTES.input, "MatchInput")
		T.eq(P.REMOTES.review, "MatchReview")
	end)

	T.it("defines Practice drill and request types", function()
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
	local function pkt(o: { [string]: any }?): { [string]: any }
		local p = P.idleInput() :: any
		if o then
			for k, v in o do
				p[k] = v
			end
		end
		return p
	end

	T.it("stamps press, shot switch, and release arrival times from the server clock", function()
		local now = 10.0
		local q = P.newInputQueue(function()
			return now
		end)
		q.feed(1, pkt({ held = "attack", pressed = "attack" }))
		T.eq(q.armed().button, "attack")
		T.eq(q.armed().pressedAt, 10.0)
		T.eq(q.armed().switchedAt, 10.0)

		now = 10.4
		q.feed(2, pkt({ held = "soft", pressed = "soft" }))
		T.eq(q.armed().button, "soft")
		T.eq(q.armed().switchedAt, 10.4)
		T.near(q.armed().pressedAt, 10.0, 1e-9)

		now = 10.6
		q.feed(3, pkt({ held = nil, released = true }))
		T.eq(q.armed().button, "soft")
		T.eq(q.armed().releasedAt, 10.6)
		T.near(q.armed().lockedHold :: number, 0.6, 1e-9)
	end)

	T.it("recovers missed press/release edges from held transitions and consumes jump/dive once per step", function()
		local now = 1.0
		local q = P.newInputQueue(function()
			return now
		end)
		q.feed(1, pkt({ held = "lift", move = { x = 0.4, z = 0 }, jumpCharge = 0.3, jumpRelease = true, dive = true }))
		T.eq(q.armed().button, "lift")
		local s1 = q.step(true)
		T.eq(s1.jumpRelease, true)
		T.eq(s1.dive, true)
		T.eq(s1.move.x, 0.4)
		local s2 = q.step(true)
		T.eq(s2.jumpRelease, false)
		T.eq(s2.dive, false)

		now = 1.3
		q.feed(2, pkt({ held = nil }))
		T.eq(q.armed().releasedAt, 1.3)
	end)

	T.it("ignores old sequence numbers and bad shapes, tracks activity age, and goes idle cleanly", function()
		local now = 5.0
		local q = P.newInputQueue(function()
			return now
		end)
		q.feed(5, pkt({ held = "attack", pressed = "attack", move = { x = 0.5, z = 0 } }))
		q.feed(4, pkt({ held = "soft", pressed = "soft" }))
		q.feed(6, "junk")
		q.feed("7", pkt({ held = "lift", pressed = "lift" }))
		T.eq(q.armed().button, "attack")

		now = 5.4
		q.feed(7, pkt({ move = { x = 0.5, z = 0 } }))
		T.near(q.step(true).lastActiveAge, 0, 1e-9)

		now = 6.2
		local st = q.step(true)
		T.eq(st.move.x, 0)
		T.near(st.lastActiveAge, 0.8, 1e-9)

		q.clear()
		T.eq(q.armed().button, nil)
	end)

	T.it("never re-arms a button still held after its shot was played or across a clear; a new press arms it", function()
		local now = 2.0
		local q = P.newInputQueue(function()
			return now
		end)
		q.feed(1, pkt({ held = "lift", pressed = "lift" }))
		T.eq(q.armed().button, "lift")
		q.consumeArmed() -- the server played the shot
		now = 2.1
		q.feed(2, pkt({ held = "lift" }))
		T.eq(q.armed().button, nil)

		now = 2.3
		q.feed(3, pkt({ held = "attack", pressed = "attack" }))
		T.eq(q.armed().button, "attack")
		T.eq(q.armed().pressedAt, 2.3)

		q.clear() -- a new rally or feed: a button held from before stays unarmed
		now = 2.5
		q.feed(4, pkt({ held = "attack" }))
		T.eq(q.armed().button, nil)
		now = 2.6
		q.feed(5, pkt({ released = true }))
		q.feed(6, pkt({ held = "attack", pressed = "attack" }))
		T.eq(q.armed().button, "attack")
		T.eq(q.armed().pressedAt, 2.6)
	end)
end)
