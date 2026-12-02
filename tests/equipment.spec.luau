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
	T.it("the loaner and Allcourt are all zero", function()
		for _, key: string in Tuning.KEYS do
			T.eq((Tuning.RACKETS.courtline.effects :: any)[key], 0, key)
			T.eq((Tuning.STRINGS.allcourt68.effects :: any)[key], 0, key)
		end
	end)

	T.it("effectsFromSpec gives the research's sanity examples", function()
		local function check(spec: Tuning.RacketSpec, want: { number }, name: string)
			local e = Tuning.effectsFromSpec(spec)
			for i, key: string in Tuning.KEYS do
				T.eq((e :: any)[key], want[i], `{name} {key}`)
			end
		end
		-- keys: power, control, sweetSpot, swing, touch
		check({ weightClass = "3U", balance = "headHeavy", flex = "extraStiff", shaftMm = 6.0, profile = "hybrid", maxTension = 29 }, { 3, 2, -2, -2, -1 }, "heavy power")
		-- the research lists sweet spot -2 here, but its own sum is -2.5, which rounds half away from zero to -3
		check({ weightClass = "4U", balance = "headLight", flex = "extraStiff", shaftMm = 6.5, profile = "compactAero", maxTension = 28 }, { -1, 1, -3, 3, 1 }, "flagship speed")
		check({ weightClass = "4U", balance = "even", flex = "stiff", shaftMm = 6.5, profile = "box", maxTension = 27 }, { 0, 2, -1, 0, 2 }, "control all-round")
		check({ weightClass = "4U", balance = "even", flex = "flexible", shaftMm = 6.8, profile = "box", maxTension = 27 }, { -1, 0, 2, -1, 1 }, "beginner")
		check(Tuning.RACKETS.courtline.spec, { 0, 0, 0, 0, 0 }, "loaner")
	end)

	T.it("the three starters have fixed mild leans", function()
		local function lean(id: Tuning.RacketId, p: number, c: number, sw: number)
			local e = Tuning.RACKETS[id].effects
			T.eq(e.power, p, id)
			T.eq(e.control, c, id)
			T.eq(e.sweetSpot, 0, id)
			T.eq(e.swing, sw, id)
			T.eq(e.touch, 0, id)
		end
		lean("starterAttack", 1, 0, -1)
		lean("starterControl", -1, 1, 0)
		lean("starterSpeed", -1, 0, 1)
		T.eq(Tuning.RACKETS.starterAttack.name, "Club Smash")
		T.eq(Tuning.RACKETS.starterControl.name, "Club Touch")
		T.eq(Tuning.RACKETS.starterSpeed.name, "Club Swift")
		for _, id: Tuning.RacketId in Tuning.STARTERS do
			T.eq(Tuning.RACKETS[id].price, nil, id)
			T.eq(Tuning.RACKETS[id].tier, nil, id)
			T.eq(Tuning.RACKETS[id].maxTension, 28, id)
		end
	end)

	T.it("every tier racket's effects come from its spec and stay within +-3", function()
		for id: string, r in Tuning.RACKETS :: { [string]: Tuning.Racket } do
			if r.tier == nil and id ~= "courtline" then
				continue -- starters have fixed leans
			end
			local want = Tuning.effectsFromSpec(r.spec)
			for _, key: string in Tuning.KEYS do
				T.eq((r.effects :: any)[key], (want :: any)[key], `{id} {key}`)
				T.truthy(math.abs((r.effects :: any)[key]) <= Tuning.SPEC_CLAMP, `{id} {key} clamp`)
			end
			T.eq(r.maxTension, r.spec.maxTension, id)
			T.truthy(r.maxTension >= 25, `{id} takes medium`)
		end
	end)

	T.it("fifteen shop rackets (3 starters + 3 per tier), the loaner is not among them", function()
		T.eq(#Tuning.RACKET_ORDER, 15)
		T.eq(Tuning.RACKET_ORDER[1], "starterAttack")
		T.eq(table.find(Tuning.RACKET_ORDER :: any, "courtline"), nil)
		for _, tier: string in { "club", "regional", "national", "masters" } do
			T.eq(#(Tuning.UNLOCKS :: any)[tier], 3, tier)
		end
		for _, id in Tuning.RACKET_ORDER do
			T.truthy(Tuning.RACKETS[id] ~= nil, id)
		end
		T.eq(Tuning.LOANER.racket, "courtline")
	end)

	T.it("total effect is clamped to +-4 points", function()
		-- Skyfall Breaker power 3 + Silkweave 3 = 6 -> 4
		T.eq(Equipment.effects(strung("skyfallBreaker", "silkweave63", "medium")).power, 4)
		-- Rookie Glide power -2 + Ironweave -2 = -4; Easy Breeze power -1 + Ironweave -2 stays -3
		T.eq(Equipment.effects(strung("rookieGlide", "ironweave70", "medium")).power, -4)
		-- Skyfall Breaker sweet spot -2 + Steelcore -2 + low 1 = -3; Skyfall control 2 + Steelcore 1 + high 2 = 5 -> 4
		T.eq(Equipment.effects(strung("skyfallBreaker", "steelcore68", "high")).control, 4)
		-- below the clamp nothing changes: First Rally sweet spot 2 + low 1 = 3
		T.eq(Equipment.effects(strung("firstRally", "allcourt68", "low")).sweetSpot, 3)
		local sids: { Tuning.StringId } = { "ironweave70", "allcourt68", "steelcore68", "snapline65", "silkweave63", "gripduo6761" }
		local tids: { Tuning.TensionLevel } = { "low", "medium", "high" }
		for _, id: Tuning.RacketId in Tuning.RACKET_ORDER do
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
		T.eq(Equipment.strung("firstRally", "allcourt68", "high"), nil) -- 29 > 27
		T.eq(Equipment.strung("easyBreeze", "allcourt68", "high"), nil) -- 29 > 25
		T.eq(Equipment.strung("easyBreeze", "allcourt68", "medium") ~= nil, true) -- 25 <= 25
		T.eq(Equipment.strung("courtline", "allcourt68", "high"), nil) -- 29 > 28
		T.truthy(Equipment.strung("courtline", "allcourt68", "medium"))
		T.truthy(Equipment.strung("firstRally", "allcourt68", "medium"))
		local takesHigh: { Tuning.RacketId } = { "rookieGlide", "steadyAnchor", "gustRunner", "razorDraft", "skyfallBreaker", "ironCrest", "emberFang" }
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
		local hi = strung("emberFang", "silkweave63", "high") -- 0.18 x 1.5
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
		local silk = matchesLasted(strung("emberFang", "silkweave63", "high"))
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

	T.it("only weak hits (mishits) are at risk between 25 and 1; high-charge smashes no longer snap", function()
		T.eq(Equipment.hit(at(10), "clear", 0, "normal", zero).snapped, false)
		T.eq(Equipment.hit(at(10), "smash", 0.5, "normal", zero).snapped, false)
		T.eq(Equipment.hit(at(10), "smash", 1.0, "normal", zero).snapped, false)
		T.eq(Equipment.hit(at(10), "smash", 1.0, "perfect", zero).snapped, false)
		T.eq(Equipment.hit(at(10), "clear", 0, "weak", zero).snapped, true)
	end)

	T.it("raises the snap floor from 25 to 40 when safeAbove = 40 (mishit streak)", function()
		T.eq(Equipment.snapChance(at(40), "clear", 0, "weak", 40), 0)
		T.eq(Equipment.snapChance(at(35), "clear", 0, "weak", 25), 0)
		T.truthy(Equipment.snapChance(at(35), "clear", 0, "weak", 40) > 0, "weak snaps below 40")
		T.eq(Equipment.snapChance(at(35), "smash", 1, "normal", 40), 0, "normal smash never snaps even below 40")
		T.near(Equipment.snapChance(at(1), "clear", 0, "weak", 40), 0.02, 1e-12)
		T.eq(Equipment.hit(at(35), "clear", 0, "weak", zero, 40).snapped, true)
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
		local bag: Equipment.Bag = { main = s("firstRally", false), spare1 = s("tidecaller", false) }
		T.truthy(deepEq(Equipment.endRally(bag), bag))
	end)

	T.it("a broken main is swapped with the first intact spare", function()
		local bag: Equipment.Bag = { main = s("firstRally", true), spare1 = s("tidecaller", false), spare2 = s("swiftwingPro", false) }
		local out = Equipment.endRally(bag)
		T.eq((out.main :: Strung).racket, "tidecaller")
		T.eq((out.spare1 :: Strung).racket, "firstRally")
		T.eq((out.spare1 :: Strung).broken, true)
		T.eq((out.spare2 :: Strung).racket, "swiftwingPro")
	end)

	T.it("skips a broken spare and a missing one", function()
		local out = Equipment.endRally({ main = s("firstRally", true), spare1 = s("tidecaller", true), spare2 = s("swiftwingPro", false) })
		T.eq((out.main :: Strung).racket, "swiftwingPro")
		local out2 = Equipment.endRally({ main = nil, spare1 = nil, spare2 = s("swiftwingPro", false) })
		T.eq((out2.main :: Strung).racket, "swiftwingPro")
	end)

	T.it("with nothing intact the free loaner comes in, and is not saved", function()
		local bag: Equipment.Bag = { main = s("firstRally", true), spare1 = s("tidecaller", true) }
		local out = Equipment.endRally(bag)
		local m = out.main :: Strung
		T.eq(m.racket, "courtline")
		T.eq(m.string, "ironweave70")
		T.eq(m.tension, "medium")
		T.eq(m.condition, 100)
		T.eq(m.loaner, true)
		T.eq((out.spare1 :: Strung).racket, "tidecaller")
		T.eq(Equipment.forSave(out).main, nil)
		T.eq((Equipment.forSave(out).spare1 :: Strung).racket, "tidecaller")
		T.eq(Equipment.endRally({}).main ~= nil, true)
	end)

	T.it("a broken loaner is replaced by a fresh one, or dropped when a real racket returns", function()
		local lo = (Equipment.endRally({}).main :: Strung)
		lo = Equipment.hit(lo, "clear", 0, "normal", function() return 0 end).strung
		lo.broken = true
		local fresh = Equipment.endRally({ main = lo })
		T.eq((fresh.main :: Strung).broken, false)
		local back = Equipment.endRally({ main = lo, spare1 = s("firstRally", false) })
		T.eq((back.main :: Strung).racket, "firstRally")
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

T.describe("shoes and custom rackets", function()
	T.it("shoe catalog, order, and shoeEffectsAt match tuning and clamp", function()
		T.eq(#Tuning.SHOE_ORDER, 6)
		T.eq(Tuning.SHOE_STARTER, "courtBasic")
		T.eq(Tuning.SHOE_MAX_LEVEL, 5)
		T.eq(Tuning.SHOE_EFFECT_CLAMP, 5)
		T.eq(Tuning.SHOES.courtBasic.price, nil)
		T.eq(Tuning.SHOES.courtBasic.robux, false)
		T.eq(Tuning.SHOES.strideClub.price, 180)
		T.eq(Tuning.SHOES.gripDash.price, 320)
		T.eq(Tuning.SHOES.aeroStep.price, 450)
		T.eq(Tuning.SHOES.phantomCourtPro.robux, true)
		T.eq(Tuning.SHOES.voltGlidePro.robux, true)

		local cb1 = Tuning.shoeEffectsAt("courtBasic", 1)
		T.eq(cb1.speed, 0)
		T.eq(cb1.recovery, 0)
		T.eq(cb1.stamina, 0)
		T.eq(cb1.grip, 0)

		local cb2 = Tuning.shoeEffectsAt("courtBasic", 2)
		T.eq(cb2.speed, 1) -- roundAway(0.5) = 1
		local cb5 = Tuning.shoeEffectsAt("courtBasic", 99) -- clamped to level 5
		T.eq(cb5.speed, 2)

		local pro5 = Tuning.shoeEffectsAt("phantomCourtPro", 5)
		T.eq(pro5.speed, 4)
		T.eq(pro5.recovery, 4)
		T.eq(pro5.stamina, 3)
		T.eq(pro5.grip, 3)

		local gd1 = Tuning.shoeEffectsAt("gripDash", 0) -- clamped to level 1
		T.eq(gd1.speed, 0)
		T.eq(gd1.recovery, 1)
		T.eq(gd1.stamina, 0)
		T.eq(gd1.grip, 2)
	end)

	T.it("Equipment.shoeEffects and shoeGear scale by 2% per point and default to zero", function()
		local nilFx = Equipment.shoeEffects(nil, nil)
		T.eq(nilFx.speed, 0)
		local nilGear = Equipment.shoeGear(nil, nil)
		T.eq(nilGear.moveSpeed, 0)
		T.eq(nilGear.shoeRecovery, 0)
		T.eq(nilGear.shoeStamina, 0)
		T.eq(nilGear.shoeGrip, 0)

		local proGear = Equipment.shoeGear("phantomCourtPro", 5)
		T.near(proGear.moveSpeed, 0.08, 1e-12)
		T.near(proGear.shoeRecovery, 0.08, 1e-12)
		T.near(proGear.shoeStamina, 0.06, 1e-12)
		T.near(proGear.shoeGrip, 0.06, 1e-12)
	end)

	T.it("racketDef, strung, and effects support custom rackets", function()
		local CustomRacket = require("../src/shared/CustomRacket")
		local cr = CustomRacket.create("custom_1", {
			name = "Power Forge",
			spec = { weightClass = "3U", balance = "headHeavy", flex = "extraStiff", shaftMm = 6.0, profile = "hybrid", maxTension = 27 },
			colors = {
				primary = { r = 28, g = 30, b = 38 },
				accent = { r = 214, g = 48, b = 56 },
				grip = { r = 242, g = 244, b = 248 },
			},
		}) :: CustomRacket.CustomRacket
		local map: Equipment.CustomMap = { custom_1 = cr }

		T.eq(Equipment.racketDef("custom_1"), nil)
		local def = Equipment.racketDef("custom_1", map)
		T.truthy(def ~= nil)
		T.eq((def :: any).name, "Power Forge")
		T.eq((def :: any).maxTension, 27)

		T.eq(Equipment.strung("custom_1", "allcourt68", "high", map), nil) -- 29 > 27
		local s = Equipment.strung("custom_1", "silkweave63", "medium", map)
		T.truthy(s ~= nil)
		local fx = Equipment.effects(s :: Equipment.Strung, map)
		T.eq(fx.power, 4) -- 3 + 3 clamped to 4
		T.eq(fx.control, 2)
	end)

	T.it("Rally wires shoes and customRackets into gear and nextEquipment", function()
		local CustomRacket = require("../src/shared/CustomRacket")
		local Rally = require("../src/shared/Rally")
		local Rules = require("../src/shared/Rules")
		local Sim = require("../src/shared/Sim")
		local Types = require("../src/shared/Types")

		local cr = CustomRacket.create("custom_1", {
			name = "Rally Forge",
			spec = { weightClass = "3U", balance = "headHeavy", flex = "extraStiff", shaftMm = 6.0, profile = "hybrid", maxTension = 30 },
			colors = {
				primary = { r = 28, g = 30, b = 38 },
				accent = { r = 214, g = 48, b = 56 },
				grip = { r = 242, g = 244, b = 248 },
			},
		}) :: CustomRacket.CustomRacket
		local customMap: Equipment.CustomMap = { custom_1 = cr }
		local main = Equipment.strung("custom_1", "allcourt68", "medium", customMap) :: Equipment.Strung
		local stats: Types.Stats = { gender = "male", body = "balanced", speed = 5, power = 5, recovery = 5, stamina = 5 }
		local players = {
			near = { Sim.createPlayer(stats, "near", { x = 0, y = 0, z = 3.5 }, 1) },
			far = { Sim.createPlayer(stats, "far", { x = 0, y = 0, z = -3.5 }, 1) },
		}
		local eq: Rally.RallyEquipment = {
			bags = { near = { { main = main } }, far = { { main = strung("courtline", "ironweave70", "medium") } } },
			shuttle = Equipment.newShuttle(),
			shoes = { near = { { id = "phantomCourtPro" :: Tuning.ShoeId, level = 5 } } :: { Rally.ShoeSlot? } },
			customRackets = customMap,
		}
		local r = Rally.startRally(Rules.createMatch(Rules.FORMAT_3X15, "near"), players, eq)
		local ng = (r.gear :: any).near[1] :: Types.Gear
		local fg = (r.gear :: any).far[1] :: Types.Gear
		T.near(ng.power, Equipment.effectPct(3), 1e-12)
		T.near(ng.moveSpeed :: number, 0.08, 1e-12)
		T.near(ng.shoeRecovery :: number, 0.08, 1e-12)
		T.near(ng.shoeStamina :: number, 0.06, 1e-12)
		T.near(ng.shoeGrip :: number, 0.06, 1e-12)
		T.eq(fg.moveSpeed, nil)

		local nxt = Rally.nextEquipment(r) :: Rally.RallyEquipment
		T.truthy(nxt.shoes ~= nil and (nxt.shoes :: any).near[1].id == "phantomCourtPro")
		T.truthy(nxt.customRackets == customMap)
	end)
end)
