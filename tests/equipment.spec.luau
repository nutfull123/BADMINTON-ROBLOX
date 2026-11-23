--!strict
local T = require("./t")
local Equipment = require("../src/shared/Equipment")
local Tuning = require("../src/shared/EquipmentTuning")

type Strung = Equipment.Strung
type Quality = Equipment.Quality

local function deepCopy(v: any): any
	if type(v) ~= "table" then
		return v
	end
	local out = {}
	for k, x in v do
		out[k] = deepCopy(x)
	end
	return out
end

local function deepEq(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for k, v in a do
		if not deepEq(v, b[k]) then
			return false
		end
	end
	for k in b do
		if a[k] == nil then
			return false
		end
	end
	return true
end

local function strung(r: Tuning.RacketId, s: Tuning.StringId, t: Tuning.TensionLevel): Strung
	local x = Equipment.strung(r, s, t)
	assert(x, "valid combination")
	return x
end

local function never(): number
	return 0.999
end

local function zero(): number
	return 0
end

T.describe("effects", function()
	T.it("every racket is zero-sum, the starter and Allcourt are all zero", function()
		for id: string, r in Tuning.RACKETS :: { [string]: Tuning.Racket } do
			local sum = 0
			for _, key: string in Tuning.KEYS do
				sum += (r.effects :: any)[key]
			end
			T.eq(sum, 0, id)
		end
		for _, key: string in Tuning.KEYS do
			T.eq((Tuning.RACKETS.courtline.effects :: any)[key], 0, key)
			T.eq((Tuning.STRINGS.allcourt68.effects :: any)[key], 0, key)
		end
	end)

	T.it("total effect is clamped to +-4 points", function()
		-- Thunder Rear power 2 + Silkweave 3 = 5 -> 4
		local e = Equipment.effects(strung("thunderRear", "silkweave63", "medium"))
		T.eq(e.power, 4)
		-- Breeze Dart power -3 + Ironweave -2 = -5 -> -4
		T.eq(Equipment.effects(strung("breezeDart", "ironweave70", "medium")).power, -4)
		-- below the clamp nothing changes: Gale Whip sweet spot 2 + low 1 = 3
		T.eq(Equipment.effects(strung("galeWhip", "allcourt68", "low")).sweetSpot, 3)
		local ids: { Tuning.RacketId } = { "courtline", "galeWhip", "featherShield", "silkCompass", "breezeDart", "thunderRear", "monsoonHammer" }
		local sids: { Tuning.StringId } = { "ironweave70", "allcourt68", "steelcore68", "snapline65", "silkweave63", "gripduo6761" }
		local tids: { Tuning.TensionLevel } = { "low", "medium", "high" }
		for _, id: Tuning.RacketId in ids do
			for _, sid: Tuning.StringId in sids do
				for _, tid: Tuning.TensionLevel in tids do
					local r = Tuning.RACKETS[id]
					if Tuning.TENSIONS[tid].lbs <= r.maxTension then
						local e2 = Equipment.effects(strung(id, sid, tid))
						for _, key: string in Tuning.KEYS do
							T.truthy(math.abs((e2 :: any)[key]) <= 4, `{id}/{sid}/{tid}/{key}`)
						end
					end
				end
			end
		end
	end)

	T.it("a point is 2%", function()
		T.near(Equipment.effectPct(4), 0.08, 1e-12)
		T.near(Equipment.effectPct(-3), -0.06, 1e-12)
	end)

	T.it("the starter with Allcourt at medium is all zero", function()
		local e = Equipment.effects(strung("courtline", "allcourt68", "medium"))
		T.eq(e.power, 0)
		T.eq(e.control, 0)
		T.eq(e.sweetSpot, 0)
		T.eq(e.swing, 0)
		T.eq(e.touch, 0)
	end)
end)

T.describe("tension", function()
	T.it("a tension above the racket max is refused", function()
		T.eq(Equipment.strung("galeWhip", "allcourt68", "high"), nil) -- 29 > 27
		T.eq(Equipment.strung("featherShield", "allcourt68", "high"), nil) -- 29 > 27
		T.eq(Equipment.strung("courtline", "allcourt68", "high"), nil) -- 29 > 28
		T.truthy(Equipment.strung("courtline", "allcourt68", "medium"))
		T.truthy(Equipment.strung("galeWhip", "allcourt68", "medium"))
		local takesHigh: { Tuning.RacketId } = { "silkCompass", "breezeDart", "thunderRear", "monsoonHammer" }
		for _, id: Tuning.RacketId in takesHigh do
			T.truthy(Equipment.strung(id, "allcourt68", "high"), id)
		end
	end)

	T.it("drifts down 1.5 lbs linearly with lost condition", function()
		local s = strung("courtline", "allcourt68", "medium")
		T.near(Equipment.currentTension(s), 25, 1e-9)
		s.condition = 50
		T.near(Equipment.currentTension(s), 24.25, 1e-9)
		s.condition = 0
		T.near(Equipment.currentTension(s), 23.5, 1e-9)
	end)
end)

T.describe("wear", function()
	local function wear(shot: Equipment.HitShot, charge: number, q: Quality): number
		local s = strung("courtline", "allcourt68", "medium") -- baseWear 0.09, medium 1.0
		return 100 - Equipment.hit(s, shot, charge, q, never).strung.condition
	end

	T.it("one hit of each kind", function()
		T.near(wear("clear", 0, "normal"), 0.09, 1e-9, "clear")
		T.near(wear("drive", 0, "perfect"), 0.09, 1e-9, "drive perfect")
		T.near(wear("lift", 0, "normal"), 0.09, 1e-9, "lift")
		T.near(wear("net", 0, "normal"), 0.054, 1e-9, "net")
		T.near(wear("drop", 0, "normal"), 0.054, 1e-9, "drop")
		T.near(wear("smash", 1, "normal"), 0.162, 1e-9, "smash full")
		T.near(wear("smash", 0, "normal"), 0.09, 1e-9, "smash no charge")
		T.near(wear("clear", 0, "weak"), 0.27, 1e-9, "weak clear")
		T.near(wear("smash", 1, "weak"), 0.486, 1e-9, "weak smash")
	end)

	T.it("tension and string change the wear", function()
		local hi = strung("monsoonHammer", "silkweave63", "high") -- 0.18 x 1.5
		T.near(100 - Equipment.hit(hi, "clear", 0, "normal", never).strung.condition, 0.27, 1e-9)
		local lo = strung("courtline", "ironweave70", "low") -- 0.06 x 0.75
		T.near(100 - Equipment.hit(lo, "clear", 0, "normal", never).strung.condition, 0.045, 1e-9)
	end)

	T.it("Ironweave 70 at medium outlasts Silkweave 63 at high", function()
		local function matchHits(i: number): (Equipment.HitShot, number, Quality)
			if i % 10 == 0 then
				return "clear", 0, "weak"
			elseif i % 7 == 0 then
				return "smash", 0.6, "normal"
			elseif i % 5 == 0 then
				return "drop", 0, "perfect"
			end
			return "clear", 0, "normal"
		end
		local function matchesLasted(s0: Strung): number
			local s = s0
			local n = 0
			while not s.broken do
				n += 1
				local shot: Equipment.HitShot, charge: number, q: Quality = matchHits(n % 150 + 1)
				s = Equipment.hit(s, shot, charge, q, never).strung
			end
			return n / 150
		end
		local iron = matchesLasted(strung("courtline", "ironweave70", "medium"))
		local silk = matchesLasted(strung("monsoonHammer", "silkweave63", "high"))
		T.truthy(iron > silk, "iron lasts longer")
		T.truthy(iron > 6 and iron < 14, `iron {iron} matches`)
		T.truthy(silk > 1 and silk < 4, `silk {silk} matches`)
	end)
end)

T.describe("snap", function()
	local function at(c: number): Strung
		local s = strung("courtline", "allcourt68", "medium")
		s.condition = c
		return s
	end

	T.it("never snaps while condition is above 25, even with rng 0", function()
		for _, c in { 100, 60, 26, 25.5 } do
			T.eq(Equipment.hit(at(c), "smash", 1, "weak", zero).snapped, false, `c={c}`)
		end
		T.eq(Equipment.hit(at(25), "smash", 1, "weak", zero).snapped, false, "chance is 0 at 25")
	end)

	T.it("chance rises linearly from 0 at 25 to 2% at 1", function()
		T.near(Equipment.snapChance(at(1), "clear", 0, "weak"), 0.02, 1e-12)
		T.near(Equipment.snapChance(at(13), "clear", 0, "weak"), 0.01, 1e-12)
		T.near(Equipment.snapChance(at(0.5), "clear", 0, "weak"), 0.02, 1e-12)
		T.eq(Equipment.hit(at(1), "clear", 0, "weak", function() return 0.019 end).snapped, true)
		T.eq(Equipment.hit(at(1), "clear", 0, "weak", function() return 0.021 end).snapped, false)
	end)

	T.it("only weak hits and smashes above 0.5 charge are at risk between 25 and 1", function()
		T.eq(Equipment.hit(at(10), "clear", 0, "normal", zero).snapped, false)
		T.eq(Equipment.hit(at(10), "smash", 0.5, "normal", zero).snapped, false)
		T.eq(Equipment.hit(at(10), "smash", 0.6, "normal", zero).snapped, true)
		T.eq(Equipment.hit(at(10), "clear", 0, "weak", zero).snapped, true)
	end)

	T.it("at condition 0 the next hit snaps, whatever it is", function()
		local r = Equipment.hit(at(0), "net", 0, "perfect", never)
		T.eq(r.snapped, true)
		T.eq(r.strung.broken, true)
	end)

	T.it("a snapped string repulses at 0.4 and stays as it is", function()
		local r = Equipment.hit(at(0), "clear", 0, "normal", never)
		T.eq(Equipment.repulsion(r.strung), Equipment.REPULSION_BROKEN)
		T.eq(Equipment.REPULSION_BROKEN, 0.4)
		T.eq(Equipment.repulsion(at(50)), 1)
		local again = Equipment.hit(r.strung, "smash", 1, "weak", zero)
		T.eq(again.snapped, false)
		T.eq(again.strung.condition, r.strung.condition)
	end)
end)

T.describe("bag", function()
	local function s(r: Tuning.RacketId, broken: boolean): Strung
		local x = strung(r, "allcourt68", "low")
		x.broken = broken
		return x
	end

	T.it("an intact main stays", function()
		local bag: Equipment.Bag = { main = s("galeWhip", false), spare1 = s("silkCompass", false) }
		T.truthy(deepEq(Equipment.endRally(bag), bag))
	end)

	T.it("a broken main is swapped with the first intact spare", function()
		local bag: Equipment.Bag = { main = s("galeWhip", true), spare1 = s("silkCompass", false), spare2 = s("breezeDart", false) }
		local out = Equipment.endRally(bag)
		T.eq((out.main :: Strung).racket, "silkCompass")
		T.eq((out.spare1 :: Strung).racket, "galeWhip")
		T.eq((out.spare1 :: Strung).broken, true)
		T.eq((out.spare2 :: Strung).racket, "breezeDart")
	end)

	T.it("skips a broken spare and a missing one", function()
		local out = Equipment.endRally({ main = s("galeWhip", true), spare1 = s("silkCompass", true), spare2 = s("breezeDart", false) })
		T.eq((out.main :: Strung).racket, "breezeDart")
		local out2 = Equipment.endRally({ main = nil, spare1 = nil, spare2 = s("breezeDart", false) })
		T.eq((out2.main :: Strung).racket, "breezeDart")
	end)

	T.it("with nothing intact the free loaner comes in, and is not saved", function()
		local bag: Equipment.Bag = { main = s("galeWhip", true), spare1 = s("silkCompass", true) }
		local out = Equipment.endRally(bag)
		local m = out.main :: Strung
		T.eq(m.racket, "courtline")
		T.eq(m.string, "ironweave70")
		T.eq(m.tension, "medium")
		T.eq(m.condition, 100)
		T.eq(m.loaner, true)
		T.eq((out.spare1 :: Strung).racket, "silkCompass")
		T.eq(Equipment.forSave(out).main, nil)
		T.eq((Equipment.forSave(out).spare1 :: Strung).racket, "silkCompass")
		T.eq(Equipment.endRally({}).main ~= nil, true)
	end)

	T.it("a broken loaner is replaced by a fresh one, or dropped when a real racket returns", function()
		local lo = (Equipment.endRally({}).main :: Strung)
		lo = Equipment.hit(lo, "clear", 0, "normal", function() return 0 end).strung
		lo.broken = true
		local fresh = Equipment.endRally({ main = lo })
		T.eq((fresh.main :: Strung).broken, false)
		local back = Equipment.endRally({ main = lo, spare1 = s("galeWhip", false) })
		T.eq((back.main :: Strung).racket, "galeWhip")
		T.eq(back.spare1, nil)
	end)
end)

T.describe("shuttle", function()
	local function sh(c: number): Equipment.Shuttle
		return { condition = c }
	end

	T.it("drag and wobble at 100, 50 and 0", function()
		T.near(Equipment.shuttleDrag(sh(100)), 1.0, 1e-12)
		T.near(Equipment.shuttleDrag(sh(50)), 1.075, 1e-12)
		T.near(Equipment.shuttleDrag(sh(0)), 1.15, 1e-12)
		T.near(Equipment.shuttleWobble(sh(100)), 0, 1e-12)
		T.near(Equipment.shuttleWobble(sh(50)), 0.5, 1e-12)
		T.near(Equipment.shuttleWobble(sh(0)), 1, 1e-12)
		T.eq(Equipment.newShuttle().condition, 100)
	end)

	T.it("weak hit 8, normal 1, perfect 0, never below 0", function()
		T.eq(Equipment.shuttleHit(sh(100), "weak").condition, 92)
		T.eq(Equipment.shuttleHit(sh(100), "normal").condition, 99)
		T.eq(Equipment.shuttleHit(sh(100), "perfect").condition, 100)
		T.eq(Equipment.shuttleHit(sh(3), "weak").condition, 0)
	end)

	T.it("a bot asks for a new shuttle below 40", function()
		T.eq(Equipment.botWantsNewShuttle(sh(40)), false)
		T.eq(Equipment.botWantsNewShuttle(sh(39.9)), true)
	end)
end)

T.describe("inputs are never mutated", function()
	T.it("hit, endRally, forSave, shuttleHit, effects", function()
		local s = strung("courtline", "allcourt68", "medium")
		s.condition = 10
		local before = deepCopy(s)
		Equipment.hit(s, "smash", 1, "weak", zero)
		Equipment.effects(s)
		Equipment.currentTension(s)
		T.truthy(deepEq(s, before))
		local bag: Equipment.Bag = { main = deepCopy(s), spare1 = nil }
		;(bag.main :: Strung).broken = true
		local bagBefore = deepCopy(bag)
		Equipment.endRally(bag)
		Equipment.forSave(bag)
		T.truthy(deepEq(bag, bagBefore))
		local sh: Equipment.Shuttle = { condition = 80 }
		Equipment.shuttleHit(sh, "weak")
		T.eq(sh.condition, 80)
	end)
end)
