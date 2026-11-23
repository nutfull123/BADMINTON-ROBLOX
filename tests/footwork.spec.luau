--!strict
-- Ported one to one from the web repo's src/sim/footwork.test.ts.
local T = require("./t")
local Footwork = require("../src/shared/Footwork")
local Sim = require("../src/shared/Sim")
local Types = require("../src/shared/Types")

type Intent = Types.Intent
type PlayerState = Types.PlayerState
type ShuttleState = Types.ShuttleState
type Stats = Types.Stats

local createPlayer, racketHeadFor, stepPlayer = Sim.createPlayer, Sim.racketHeadFor, Sim.stepPlayer
local footworkOf = Footwork.footworkOf

local function merge(base: any, over: any?): any
	local out: any = {}
	for k, v in base do
		out[k] = v
	end
	if over then
		for k, v in over do
			out[k] = v
		end
	end
	return out
end

local DT = 1 / 120
local stats: Stats = { gender = "male", body = "balanced", speed = 5, power = 5, recovery = 5, stamina = 5 }
local function intent(o: { [string]: any }?): Intent
	return merge({
		move = { x = 0, z = 0 },
		racket = { x = 0, y = 0 },
		racketVel = { x = 0.7, y = 0 },
		charging = nil,
		chargeTime = 0,
		release = nil,
		basicSwing = nil,
		jumpCharge = 0,
		jumpRelease = false,
		dive = false,
		netShot = false,
	}, o)
end
local idle: ShuttleState = { pos = { x = 0, y = 3, z = -4 }, vel = { x = 0, y = 0, z = 0 } }
local awayShot: ShuttleState = { pos = { x = 0, y = 3, z = -4 }, vel = { x = 0, y = 0, z = -10 } }
local towardShot: ShuttleState = { pos = { x = 0, y = 3, z = -4 }, vel = { x = 0, y = 0, z = 10 } }
local start = { x = 0, y = 0, z = 3.5 }

local function run(p: PlayerState, i: Intent, s: ShuttleState, seconds: number, each: ((p: PlayerState) -> ())?): PlayerState
	local t = 0
	while t < seconds - 1e-9 do
		p = stepPlayer(p, i, s, DT, 0).player
		if each then
			each(p)
		end
		t += DT
	end
	return p
end

-- seconds the footwork kind stays `kind` once it has started
local function kindDuration(p: PlayerState, kind: string, i: Intent, s: ShuttleState): number
	local n, seen = 0, false
	for _ = 0, 599 do
		p = stepPlayer(p, i, s, DT, 0).player
		local on = footworkOf(p).kind == kind
		if on then
			seen = true
			n += 1
		elseif seen then
			break
		end
	end
	return n * DT
end

local function withRecovery(recovery: number): PlayerState
	return createPlayer(merge(stats, { recovery = recovery, speed = 5 }), "near", start)
end

T.describe("footwork", function()
	T.it("a plain player reports none", function()
		local f = footworkOf(createPlayer(stats, "near", start))
		T.eq(f.kind, "none")
		T.eq(f.phase, 0)
	end)

	T.it("split step triggers when the opponent hits toward the player", function()
		local p = run(createPlayer(stats, "near", start), intent(), idle, 0.1)
		T.eq(footworkOf(p).kind, "none")
		p = run(p, intent(), towardShot, 0.05)
		T.eq(footworkOf(p).kind, "split")
		p = run(createPlayer(stats, "near", start), intent(), awayShot, 0.1)
		T.eq(footworkOf(p).kind, "none")
	end)

	T.it("a player already moving fast skips the split", function()
		local p = run(createPlayer(stats, "near", start), intent({ move = { x = 1, z = 0 } }), idle, 0.3)
		p = run(p, intent({ move = { x = 1, z = 0 } }), towardShot, 0.05)
		T.truthy(footworkOf(p).kind ~= "split", "not split")
	end)

	T.it("a well-timed split accelerates faster than no split", function()
		local function vxAfter(s: ShuttleState, recovery: number?): number
			local p = run(withRecovery(recovery or 5), intent(), s, 0.3) -- hop lands, boost starts
			p = run(p, intent({ move = { x = 1, z = 0 } }), s, 0.1)
			return p.vel.x
		end
		T.truthy(vxAfter(towardShot) > vxAfter(awayShot) * 1.2, "split boost")
		T.near(vxAfter(towardShot, 0), vxAfter(awayShot, 0), 5e-7, "hop too slow to land in the window: no boost") -- toBeCloseTo(.., 6)
	end)

	T.it("sideways move reports chasse and fast backward move reports crossover", function()
		local p = run(createPlayer(stats, "near", start), intent({ move = { x = 1, z = 0 } }), idle, 0.5)
		T.eq(footworkOf(p).kind, "chasse")
		T.truthy(footworkOf(p).dir.x > 0.9, "dir.x > 0.9")
		p = run(createPlayer(stats, "near", start), intent({ move = { x = 0, z = 1 } }), idle, 0.6)
		T.eq(footworkOf(p).kind, "crossover")
		T.truthy(footworkOf(p).dir.z > 0.9, "dir.z > 0.9")
	end)

	T.it("crossover is faster backward than the same run forward", function()
		local back = run(createPlayer(stats, "near", start), intent({ move = { x = 0, z = 1 } }), idle, 0.6)
		local fwd = run(createPlayer(stats, "near", start), intent({ move = { x = 0, z = -1 } }), idle, 0.6)
		T.truthy(math.abs(back.vel.z) > math.abs(fwd.vel.z), "back faster")
	end)

	T.it("recover shows after a swing and gives way to movement", function()
		local p = run(createPlayer(stats, "near", start), intent({ basicSwing = "forehand" }), idle, DT)
		p = run(p, intent(), idle, 0.2)
		T.eq(footworkOf(p).kind, "recover")
		p = run(p, intent({ move = { x = 1, z = 0 } }), idle, 0.3)
		T.eq(footworkOf(p).kind, "chasse")
	end)

	T.describe("lunge", function()
		-- plane z = 3.0; the shuttle hangs 0.9 m beyond it, out of normal reach (radius 0.35)
		local function target(p: PlayerState): ShuttleState
			local head = racketHeadFor(p, 0, 0, false, false)
			return { pos = { x = head.x, y = head.y, z = head.z - 0.9 }, vel = { x = 0, y = 0, z = 0 } }
		end
		local function runningForward(recovery: number?): PlayerState
			local p = withRecovery(recovery or 5)
			p = run(p, intent({ move = { x = 0, z = -1 } }), idle, 0.2)
			return p
		end
		local function swingNow(p: PlayerState, shuttle: ShuttleState)
			local hit = false
			local kind = "none"
			for k = 0, 19 do
				local out = stepPlayer(p, intent({ move = { x = 0, z = -1 }, basicSwing = if k == 0 then "forehand" else nil }), shuttle, DT, 0)
				p = out.player
				hit = hit or out.hit ~= nil
				if footworkOf(p).kind == "lunge" then
					kind = "lunge"
				end
			end
			return { hit = hit, kind = kind, p = p }
		end

		T.it("extends forward reach by 0.3 m", function()
			local p = runningForward()
			local shuttle = target(p)
			local k = 0
			while k < 30 and footworkOf(p).kind ~= "lunge" do
				p = stepPlayer(p, intent({ move = { x = 0, z = -1 }, basicSwing = if k == 0 then "forehand" else nil }), shuttle, DT, 0).player
				k += 1
			end
			T.eq(footworkOf(p).kind, "lunge")
			T.near(p.racketHead.z, racketHeadFor(p, 0, 0, false, false).z - 0.3, 5e-7, "racketHead.z") -- toBeCloseTo(.., 6)
		end)

		T.it("hits a ball a standing player cannot reach", function()
			local p = runningForward()
			T.eq(swingNow(p, target(p)).hit, true)
			local still = withRecovery(5)
			local hit = false
			for k = 0, 19 do
				hit = hit or stepPlayer(still, intent({ basicSwing = if k == 0 then "forehand" else nil }), target(still), DT, 0).hit ~= nil
			end
			T.eq(hit, false)
		end)

		T.it("blocks movement for a recovery delay that the recovery stat shortens", function()
			local function dur(recovery: number): number
				local p = runningForward(recovery)
				return kindDuration(p, "lunge", intent({ move = { x = 0, z = -1 }, basicSwing = "forehand" }), target(p))
			end
			T.truthy(dur(5) > 0.25, "dur(5) > 0.25")
			T.truthy(dur(10) < dur(5), "dur(10) < dur(5)")
			T.truthy(dur(0) > dur(5), "dur(0) > dur(5)")
		end)
	end)

	T.it("recovery stat shortens the split hop", function()
		local function hop(r: number): number
			return kindDuration(withRecovery(r), "split", intent(), towardShot)
		end
		T.truthy(hop(10) < hop(5), "hop(10) < hop(5)")
		T.truthy(hop(0) > hop(5), "hop(0) > hop(5)")
	end)

	T.it("phase stays within 0..1", function()
		local function check(p: PlayerState)
			local f = footworkOf(p)
			T.truthy(f.phase >= 0, "phase >= 0")
			T.truthy(f.phase <= 1, "phase <= 1")
		end
		run(createPlayer(stats, "near", start), intent({ move = { x = 1, z = 0 } }), towardShot, 2, check)
		run(createPlayer(stats, "near", start), intent({ move = { x = 0, z = 1 } }), idle, 2, check)
		run(createPlayer(stats, "near", start), intent({ basicSwing = "forehand", move = { x = 0, z = -1 } }), towardShot, 2, check)
	end)
end)
