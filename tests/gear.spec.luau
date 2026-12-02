--!strict
-- R1e-b: equipment in play. Shuttle drag, launch gear, wear in a rally, the next rally's equipment.
-- Without gear nothing changes (the other specs prove that); these cover what gear does.
local T = require("./t")
local Bot = require("../src/shared/Bot")
local Equipment = require("../src/shared/Equipment")
local Physics = require("../src/shared/Physics")
local Rally = require("../src/shared/Rally")
local Rules = require("../src/shared/Rules")
local Shots = require("../src/shared/Shots")
local Sim = require("../src/shared/Sim")
local Tuning = require("../src/shared/Tuning")
local Types = require("../src/shared/Types")

type Gear = Types.Gear
type Intent = Types.Intent
type Side = Types.Side
type Stats = Types.Stats
type Vec3 = Types.Vec3

local stats: Stats = { gender = "male", body = "balanced", speed = 5, power = 5, recovery = 5, stamina = 5 }
local pct = Equipment.effectPct

local function gear(over: { [string]: number }?): Gear
	local g: any = { power = 0, control = 0, sweetSpot = 0, swing = 0, touch = 0, repulsion = 1, wobble = 0, drag = 1 }
	for k, v in over or ({} :: { [string]: number }) do
		g[k] = v
	end
	return g
end

local function constant(v: number): () -> number
	return function()
		return v
	end
end
local function seeded(seed: number): () -> number
	return function()
		seed = (seed * 1664525 + 1013904223) % 4294967296
		return seed / 4294967296
	end
end

local function speed(v: Vec3): number
	return math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
end
-- the aim error of a near-side launch: the angle from the court axis
local function aimError(v: Vec3): number
	return math.abs(math.atan2(v.x, -v.z))
end

local function launch(shot: Types.ShotType, g: Gear?, charge: number?): Types.ShuttleState
	return Shots.launchShuttle({
		shot = shot,
		side = "near",
		contact = { x = 0, y = 2.4, z = 5.5 }, -- back court: a clear needs the full speed
		flick = { x = 0, y = 0 },
		charge = charge or 1,
		perfect = false,
		weak = false,
		stats = stats,
		gear = g,
	})
end

local CAP = Tuning.SPEED_CAP -- power 5

T.describe("shuttle drag", function()
	local start: Types.ShuttleState = { pos = { x = 0, y = 2.5, z = 3 }, vel = { x = 0, y = 9, z = -22 } }
	local worn: Types.ShuttleState = { pos = start.pos, vel = start.vel, drag = 1.15 }

	T.it("a worn shuttle lands shorter than a new one from the same launch", function()
		local fresh, old = Physics.predictLanding(start), Physics.predictLanding(worn)
		T.truthy(fresh ~= nil and old ~= nil, "both land")
		T.truthy(math.abs((old :: Vec3).z) < math.abs((fresh :: Vec3).z) - 0.3, "worn lands short")
	end)

	T.it("drag 1 is the same as no drag", function()
		local a = Physics.predictLanding(start) :: Vec3
		local b = Physics.predictLanding({ pos = start.pos, vel = start.vel, drag = 1 }) :: Vec3
		T.eq(a.z, b.z)
		T.eq(a.x, b.x)
	end)

	T.it("predictLanding agrees with stepShuttle for a worn shuttle, and the state keeps its drag", function()
		local s = worn
		local at: Vec3? = nil
		for _ = 1, 1200 do
			local r = Physics.stepShuttle(s, 1 / 240)
			T.eq(r.state.drag, 1.15)
			if r.event.kind == "floor" then
				at = r.event.at
				break
			end
			s = r.state
		end
		local p = Physics.predictLanding(worn)
		T.truthy(at ~= nil and p ~= nil, "lands")
		T.near((at :: Vec3).z, (p :: Vec3).z, 1e-9)
		T.near((at :: Vec3).x, (p :: Vec3).x, 1e-9)
	end)

	T.it("a launch carries the gear's drag", function()
		Shots.setRandom(constant(0.5))
		T.eq(launch("clear", gear({ drag = 1.1 })).drag, 1.1)
		T.eq(launch("clear", nil).drag, nil)
		Shots.setRandom(Shots.defaultRandom)
	end)
end)

T.describe("launch gear", function()
	T.it("a smash with power +4 points flies faster than with none", function()
		Shots.setRandom(constant(0.5))
		local plain = speed(launch("smash", nil).vel)
		local strong = speed(launch("smash", gear({ power = pct(4) })).vel)
		T.truthy(strong > plain * 1.05, `smash {strong} vs {plain}`)
		Shots.setRandom(Shots.defaultRandom)
	end)

	T.it("a broken string launches at no more than 0.4 of the speed cap", function()
		Shots.setRandom(constant(0.5))
		local broken = gear({ repulsion = Equipment.REPULSION_BROKEN })
		local shots: { Types.ShotType } = { "clear", "drop", "basic" }
		for _, shot: Types.ShotType in shots do
			T.truthy(speed(launch(shot, broken).vel) <= CAP * 0.4 + 1e-6, `{shot} within 0.4 of the cap`)
		end
		T.near(speed(launch("clear", broken).vel), CAP * 0.4, 1e-6, "a deep clear uses the whole 0.4 cap")
		T.truthy(speed(launch("clear", broken).vel) < speed(launch("clear", nil).vel) - 5, "clear is slower")
		T.truthy(speed(launch("smash", broken).vel) < speed(launch("smash", nil).vel) * 0.5, "smash is slower")
		Shots.setRandom(Shots.defaultRandom)
	end)

	T.it("the random spread shrinks with control (pinned source: always the full error)", function()
		Shots.setRandom(constant(1))
		local base = aimError(launch("clear", nil).vel)
		T.near(base, (3 * math.pi) / 180, 1e-9, "no gear")
		T.near(aimError(launch("clear", gear({ control = pct(4) })).vel), base * 0.92, 1e-9, "control +4")
		Shots.setRandom(Shots.defaultRandom)
	end)

	T.it("touch shrinks the spread of net and drop shots only", function()
		Shots.setRandom(constant(1))
		local g = gear({ touch = pct(4) })
		local base = aimError(launch("drop", nil).vel)
		T.near(aimError(launch("drop", g).vel), base * 0.92, 1e-9, "drop")
		T.near(aimError(launch("clear", g).vel), aimError(launch("clear", nil).vel), 1e-9, "clear")
		Shots.setRandom(Shots.defaultRandom)
	end)

	T.it("a worn shuttle's wobble adds up to 50% to the spread", function()
		Shots.setRandom(constant(1))
		local base = aimError(launch("clear", nil).vel)
		T.near(aimError(launch("clear", gear({ wobble = 1 })).vel), base * 1.5, 1e-9, "full wobble")
		T.near(aimError(launch("clear", gear({ wobble = 0.5 })).vel), base * 1.25, 1e-9, "half wobble")
		Shots.setRandom(Shots.defaultRandom)
	end)
end)

-- ---------- rally ----------

local function idle(): Intent
	return {
		move = { x = 0, z = 0 }, racket = { x = 0, y = 0 }, racketVel = { x = 0, y = 0 }, charging = nil, chargeTime = 0,
		release = nil, basicSwing = nil, jumpCharge = 0, jumpRelease = false, dive = false, netShot = false,
	}
end
local function scriptedServe(t: number, p: Types.PlayerState): Intent
	local i = idle()
	if t < 0.3 then
		i.charging = "serveShort"
		i.chargeTime = t
	elseif t < 0.3 + Rally.STEP * 1.5 then
		i.release = "serveShort"
		i.chargeTime = 0.3
	end
	return Rally.aimServe(i, p)
end
local function team(side: Side, n: number): { Types.PlayerState }
	local out = {}
	for i = 1, n do
		table.insert(out, Sim.createPlayer(stats, side, { x = 0, y = 0, z = (if side == "near" then 1 else -1) * 3.5 }, i))
	end
	return out
end
local function singles(): { near: { Types.PlayerState }, far: { Types.PlayerState } }
	return { near = team("near", 1), far = team("far", 1) }
end
local function strung(racket: Equipment.RacketId, str: Equipment.StringId, tension: Equipment.TensionLevel): Equipment.Strung
	return Equipment.strung(racket, str, tension) :: Equipment.Strung
end
local function newEquipment(): Rally.RallyEquipment
	local main = strung("courtline", "ironweave70", "medium")
	return { bags = { near = { { main = main } }, far = { { main = main } } }, shuttle = Equipment.newShuttle() }
end

T.describe("equipment in a rally", function()
	T.it("the rally gets its own copy and without equipment has none", function()
		local eq = newEquipment()
		local r = Rally.startRally(Rules.createMatch(Rules.FORMAT_3X15, "near"), singles(), eq)
		T.truthy(r.equipment ~= nil and r.gear ~= nil, "has equipment")
		T.truthy((r.equipment :: Rally.RallyEquipment).bags.near[1] ~= eq.bags.near[1], "bag copied")
		T.eq(Rally.startRally(Rules.createMatch(Rules.FORMAT_3X15, "near"), singles()).equipment, nil)
		T.eq(Rally.nextEquipment(Rally.startRally(Rules.createMatch(Rules.FORMAT_3X15, "near"), singles())), nil)
	end)

	T.it("a snapped string drops that player's repulsion to 0.4 for the rest of the rally", function()
		Shots.setRandom(constant(0.5))
		local eq = newEquipment()
		local dead = strung("courtline", "ironweave70", "medium")
		dead.condition = 0 -- worn out: the next hit snaps it for sure
		eq.bags.near[1] = { main = dead }
		local out = Rally.runRally({
			match = Rules.createMatch(Rules.FORMAT_3X15, "near"),
			players = singles(),
			equipment = eq,
			maxSeconds = 1,
			intent = function(side, _, r, t)
				return if side == "near" then scriptedServe(t, r.players.near[1]) else idle()
			end,
		})
		local r = out.rally
		local g = (r.gear :: any).near[1] :: Gear
		T.eq(g.repulsion, Equipment.REPULSION_BROKEN)
		T.eq(((r.equipment :: Rally.RallyEquipment).bags.near[1].main :: Equipment.Strung).broken, true)
		T.eq(((r.gear :: any).far[1] :: Gear).repulsion, 1)
		T.truthy(speed(launch("clear", g).vel) <= CAP * 0.4 + 1e-6, "the next hit is capped at 0.4")
		T.eq(dead.broken, false, "the caller's racket is untouched")
		Shots.setRandom(Shots.defaultRandom)
	end)

	T.it("respects per-player snapFloors (40 on mishit streak) on weak hits in a rally", function()
		Shots.setRandom(constant(0))
		local eq = newEquipment()
		local weakRacket = strung("courtline", "ironweave70", "medium")
		weakRacket.condition = 35 -- safe under 25, vulnerable under 40
		eq.bags.near[1] = { main = weakRacket }
		eq.snapFloors = { near = { [1] = 40 } }
		local out = Rally.runRally({
			match = Rules.createMatch(Rules.FORMAT_3X15, "near"),
			players = singles(),
			equipment = eq,
			maxSeconds = 1,
			intent = function(side, _, r, t)
				if side == "near" then
					local i = scriptedServe(t, r.players.near[1])
					i.grade = "mishit"
					return i
				end
				return idle()
			end,
		})
		T.eq(((out.rally.equipment :: Rally.RallyEquipment).bags.near[1].main :: Equipment.Strung).broken, true)
		Shots.setRandom(Shots.defaultRandom)
	end)

	local function bots(): { near: Bot.Bot, far: Bot.Bot }
		return { near = Bot.createBot("medium", seeded(2)), far = Bot.createBot("medium", seeded(3)) }
	end

	T.it("hits lower the racket's and the shuttle's condition", function()
		Shots.setRandom(seeded(1))
		local b = bots()
		local eq = newEquipment()
		local out = Rally.runRally({
			match = Rules.createMatch(Rules.FORMAT_3X15, "near"),
			players = singles(),
			equipment = eq,
			maxSeconds = 90,
			intent = function(side, slot, r)
				return Bot.botIntent(b[side], r.players[side][slot], Rally.botContext(r, side, slot), r.shuttle, Rally.STEP)
			end,
		})
		local after = (out.rally.equipment :: Rally.RallyEquipment)
		T.truthy((after.bags.near[1].main :: Equipment.Strung).condition < 100, "near racket")
		T.truthy((after.bags.far[1].main :: Equipment.Strung).condition < 100, "far racket")
		T.truthy(after.shuttle.condition < 100, "shuttle")
		T.eq((eq.bags.near[1].main :: Equipment.Strung).condition, 100, "input untouched")
		T.eq(eq.shuttle.condition, 100, "input shuttle untouched")
		Shots.setRandom(Shots.defaultRandom)
	end)

	T.it("nextEquipment swaps a broken main for a spare and keeps the shuttle unless someone wants a new one", function()
		local eq = newEquipment()
		local broken = strung("courtline", "ironweave70", "medium")
		broken.broken = true
		local spare = strung("firstRally", "allcourt68", "low")
		eq.bags.near[1] = { main = broken, spare1 = spare }
		eq.shuttle = { condition = 30 }
		local r = Rally.startRally(Rules.createMatch(Rules.FORMAT_3X15, "near"), singles(), eq)
		local nxt = Rally.nextEquipment(r) :: Rally.RallyEquipment
		T.eq((nxt.bags.near[1].main :: Equipment.Strung).racket, "firstRally")
		T.eq((nxt.bags.near[1].spare1 :: Equipment.Strung).broken, true)
		T.eq(nxt.shuttle.condition, 30, "same shuttle")
		T.eq((Rally.nextEquipment(r, { near = true, far = false }) :: Rally.RallyEquipment).shuttle.condition, 100, "asked for")
		T.eq((Rally.nextEquipment(r, { near = false, far = false }, { near = false, far = true }) :: Rally.RallyEquipment).shuttle.condition, 100, "a bot side wants one (below 40)")
		T.eq((Rally.nextEquipment(r, { near = false, far = false }, { near = false, far = false }) :: Rally.RallyEquipment).shuttle.condition, 30, "no bot side")
		r.equipment = { bags = (r.equipment :: Rally.RallyEquipment).bags, shuttle = { condition = 60 } }
		T.eq((Rally.nextEquipment(r, nil, { near = true, far = true }) :: Rally.RallyEquipment).shuttle.condition, 60, "a bot keeps a shuttle above 40")
	end)

	local function playTen(seed: number): string
		Shots.setRandom(seeded(seed))
		local bs = {
			near = { Bot.createBot("medium", seeded(seed + 1)), Bot.createBot("medium", seeded(seed + 2)) },
			far = { Bot.createBot("medium", seeded(seed + 3)), Bot.createBot("medium", seeded(seed + 4)) },
		}
		local match = Rules.createMatch(Rules.FORMAT_3X15, "near", true)
		local players = { near = team("near", 2), far = team("far", 2) }
		local eq = newEquipment()
		eq.bags.near[2] = eq.bags.near[1]
		eq.bags.far[2] = eq.bags.far[1]
		local log = ""
		for _ = 1, 10 do
			local out = Rally.runRally({
				match = match,
				players = players,
				equipment = eq,
				maxSeconds = 90,
				intent = function(side, slot, r)
					return Bot.botIntent(bs[side][slot], r.players[side][slot], Rally.botContext(r, side, slot), r.shuttle, Rally.STEP)
				end,
			})
			local result = out.result :: Rally.RallyResult
			match = Rules.awardRally(match, result.winner)
			players = out.rally.players
			eq = Rally.nextEquipment(out.rally, nil, { near = true, far = true }) :: Rally.RallyEquipment
			log ..= `{result.winner}:{result.reason}:{eq.shuttle.condition};`
		end
		Shots.setRandom(Shots.defaultRandom)
		return `{match.score.near}-{match.score.far} {log}`
	end

	T.it("four seeded bots play ten points with equipment, the same way twice", function()
		local a, b = playTen(7), playTen(7)
		T.eq(a, b)
		T.truthy(a ~= playTen(8), "another seed plays another game")
	end)
end)
