--!strict
local T = require("./t")
local Economy = require("../src/shared/Economy")
local Equipment = require("../src/shared/Equipment")
local Tuning = require("../src/shared/EquipmentTuning")
local Types = require("../src/shared/Types")

type TierId = Types.TierId

local function count(t: { [string]: boolean }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

local TIERS: { TierId } = { "club", "regional", "national", "masters" }

T.describe("rewards", function()
	T.it("match coins and career bonuses", function()
		T.eq(Economy.matchReward(true), 40)
		T.eq(Economy.matchReward(false), 25)
		local want: { [TierId]: number } = { club = 50, regional = 100, national = 150, masters = 200 }
		for _, tier: TierId in TIERS do
			T.eq(Economy.placementBonus(tier, "champion"), want[tier], tier)
			T.eq(Economy.placementBonus(tier, "finalist"), want[tier] / 2, tier)
			T.eq(Economy.placementBonus(tier, "out"), 0, tier)
		end
	end)

	T.it("award never goes below zero", function()
		T.eq(Economy.award(10, 40), 50)
		T.eq(Economy.award(10, -500), 10)
	end)
end)

T.describe("unlocks", function()
	T.it("each tier unlocks its rackets, first time or again", function()
		local o0 = Economy.startingOwned()
		T.eq(count(o0 :: any), 3)
		T.truthy(o0.starterAttack and o0.starterControl and o0.starterSpeed and o0.courtline == nil)
		local c = Economy.unlock(o0, "club")
		T.truthy(c.firstRally and c.easyBreeze and c.rookieGlide and not c.tidecaller)
		T.eq(count(c :: any), 6)
		local r = Economy.unlock(c, "regional")
		T.truthy(r.tidecaller and r.keelBalance and r.steadyAnchor and r.firstRally)
		local n = Economy.unlock(r, "national")
		T.truthy(n.swiftwingPro and n.gustRunner and n.razorDraft and not n.emberFang)
		local m = Economy.unlock(n, "masters")
		T.truthy(m.skyfallBreaker and m.emberFang and m.ironCrest)
		T.eq(count(m :: any), 15)
		T.eq(count(Economy.unlock(m, "club") :: any), 15)
	end)

	T.it("no premium rackets exist yet", function()
		for _, r in Tuning.RACKETS do
			T.eq(r.premium, false, r.id)
		end
	end)
end)

T.describe("buying rackets", function()
	T.it("club and regional cost coins, national and masters are Robux-only, starters are free", function()
		local want: { [Tuning.RacketId]: number } = {
			firstRally = 200, easyBreeze = 200, rookieGlide = 200, tidecaller = 400, keelBalance = 400, steadyAnchor = 400,
		}
		for id: Tuning.RacketId, price in want do
			T.eq(Economy.racketPrice(id), price, id)
			T.eq(Tuning.RACKETS[id].robux, false, id)
		end
		local locked: { Tuning.RacketId } = { "swiftwingPro", "gustRunner", "razorDraft", "skyfallBreaker", "emberFang", "ironCrest" }
		for _, id: Tuning.RacketId in locked do
			T.eq(Economy.racketPrice(id), nil, id)
			T.eq(Tuning.RACKETS[id].robux, true, id)
		end
		local free: { Tuning.RacketId } = { "courtline", "starterAttack", "starterControl", "starterSpeed" }
		for _, id: Tuning.RacketId in free do
			T.eq(Economy.racketPrice(id), nil, id)
			T.eq(Tuning.RACKETS[id].robux, false, id)
		end
	end)

	T.it("buys with enough coins", function()
		local r = Economy.buyRacket(250, Economy.startingOwned(), "firstRally")
		T.eq(r.ok, true)
		T.eq(r.coins, 50)
		T.eq(r.owned.firstRally, true)
	end)

	T.it("fails without enough coins, balance never negative", function()
		local r = Economy.buyRacket(199, Economy.startingOwned(), "firstRally")
		T.eq(r.ok, false)
		T.eq(r.coins, 199)
		T.eq(r.owned.firstRally == nil, true)
		T.eq(Economy.buyRacket(0, Economy.startingOwned(), "tidecaller").coins, 0)
	end)

	T.it("refuses the loaner, a starter, a Robux-only racket and a racket already owned", function()
		T.eq(Economy.buyRacket(9999, Economy.startingOwned(), "courtline").ok, false)
		T.eq(Economy.buyRacket(9999, Economy.startingOwned(), "starterSpeed").ok, false)
		local robux = Economy.buyRacket(9999, Economy.startingOwned(), "emberFang")
		T.eq(robux.ok, false)
		T.eq(robux.coins, 9999)
		T.truthy(string.find(robux.reason or "", "Robux", 1, true) ~= nil, "reason names Robux")
		T.eq(Economy.buyRacket(9999, Economy.startingOwned(), "swiftwingPro").ok, false)
		local owned = Economy.unlock(Economy.startingOwned(), "club")
		local r = Economy.buyRacket(9999, owned, "firstRally")
		T.eq(r.ok, false)
		T.eq(r.coins, 9999)
	end)
end)

T.describe("restringing", function()
	local function racket(): Equipment.Strung
		local s = Equipment.strung("emberFang", "allcourt68", "medium")
		assert(s)
		s.condition = 12
		s.broken = true
		return s
	end

	T.it("costs per string and gives a fresh one", function()
		local want: { [Tuning.StringId]: number } =
			{ ironweave70 = 30, allcourt68 = 40, steelcore68 = 50, snapline65 = 50, silkweave63 = 60, gripduo6761 = 60 }
		for id: Tuning.StringId, cost in want do
			local r = Economy.restringStrung(100, racket(), id, "medium")
			T.eq(r.ok, true, id)
			T.eq(r.coins, 100 - cost, id)
			T.eq(r.strung.condition, 100)
			T.eq(r.strung.broken, false)
			T.eq(r.strung.string, id)
			T.eq(r.strung.racket, "emberFang")
		end
	end)

	T.it("fails when poor, over the racket's max tension or on a loaner; coins never negative", function()
		local poor = Economy.restringStrung(29, racket(), "ironweave70", "medium")
		T.eq(poor.ok, false)
		T.eq(poor.coins, 29)
		T.eq(poor.strung.broken, true)
		local low = Economy.restringStrung(0, racket(), "silkweave63", "high")
		T.eq(low.coins, 0)
		local gale = Equipment.strung("firstRally", "allcourt68", "low")
		assert(gale)
		T.eq(Economy.restringStrung(999, gale, "allcourt68", "high").ok, false)
		local loaner = Equipment.endRally({}).main :: Equipment.Strung
		T.eq(Economy.restringStrung(999, loaner, "allcourt68", "medium").ok, false)
	end)
end)

T.describe("inputs are never mutated", function()
	T.it("unlock, buyRacket and restring", function()
		local owned = Economy.startingOwned()
		Economy.unlock(owned, "club")
		Economy.buyRacket(1000, owned, "firstRally")
		T.eq(count(owned :: any), 3)
		local s = Equipment.strung("courtline", "ironweave70", "medium")
		assert(s)
		s.condition = 5
		Economy.restringStrung(1000, s, "allcourt68", "medium")
		T.eq(s.condition, 5)
		T.eq(s.string, "ironweave70")
	end)
end)

T.describe("profile", function()
	T.it("a new profile has the starting coins, the three starters owned and in the bag on Allcourt 68 at medium", function()
		local p = Economy.newProfile()
		T.eq(p.coins, Tuning.STARTING_COINS)
		T.eq(p.coins, 500)
		T.eq(count(p.owned :: any), 3)
		T.eq(p.owned.courtline == nil, true)
		local want: { Economy.Slot } = { "main", "spare1", "spare2" }
		local ids: { Tuning.RacketId } = { "starterAttack", "starterControl", "starterSpeed" }
		for i, slot: Economy.Slot in want do
			local m = p.bag[slot] :: Equipment.Strung
			T.eq(m.racket, ids[i], slot)
			T.eq(m.string, "allcourt68", slot)
			T.eq(m.tension, "medium", slot)
			T.eq(m.condition, 100, slot)
			T.eq(p.owned[ids[i]], true, slot)
		end
		T.eq(Economy.validProfile(p), true)
	end)

	T.it("buy spends coins and owns the racket; refusals keep the profile", function()
		local p = Economy.newProfile()
		local r = Economy.buy(p, "firstRally")
		T.eq(r.ok, true)
		T.eq(r.profile.coins, 300)
		T.eq(r.profile.owned.firstRally, true)
		T.eq(p.coins, 500) -- input untouched
		T.eq(Economy.buy(r.profile, "firstRally").ok, false)
		local poor = Economy.buy(r.profile, "tidecaller")
		T.eq(poor.ok, false)
		T.eq(poor.reason, "not enough coins")
		T.eq(poor.profile.coins, 300)
	end)

	T.it("equip needs an owned racket, strings it fresh at medium with Allcourt 68", function()
		local p = Economy.newProfile()
		local no = Economy.equip(p, "firstRally", "spare1")
		T.eq(no.ok, false)
		T.eq(no.reason, "not owned")
		local bought = Economy.buy(p, "firstRally").profile
		local r = Economy.equip(bought, "firstRally", "spare1")
		T.eq(r.ok, true)
		local s = r.profile.bag.spare1 :: Equipment.Strung
		T.eq(s.racket, "firstRally")
		T.eq(s.string, "allcourt68")
		T.eq(s.tension, "medium")
		T.eq(s.condition, 100)
		T.eq(Economy.validProfile(r.profile), true)
		T.eq((bought.bag.spare1 :: Equipment.Strung).racket, "starterControl") -- input untouched
	end)

	T.it("equipping a racket already in the bag swaps slots and keeps each racket's string", function()
		local p = Economy.buy(Economy.newProfile(), "firstRally").profile
		p = Economy.equip(p, "firstRally", "spare1").profile
		p = Economy.restring(p, "spare1", "silkweave63", "low").profile
		local r = Economy.equip(p, "firstRally", "main")
		T.eq(r.ok, true)
		T.eq((r.profile.bag.main :: Equipment.Strung).racket, "firstRally")
		T.eq((r.profile.bag.main :: Equipment.Strung).string, "silkweave63")
		T.eq((r.profile.bag.spare1 :: Equipment.Strung).racket, "starterAttack")
		local same = Economy.equip(r.profile, "firstRally", "main")
		T.eq(same.ok, true)
		T.eq((same.profile.bag.spare1 :: Equipment.Strung).racket, "starterAttack")
	end)

	T.it("equip and restring refuse bad slots; restring spends coins on the slot", function()
		local p = Economy.newProfile()
		T.eq(Economy.equip(p, "courtline", "bogus" :: any).ok, false)
		local noSpare = table.clone(p.bag)
		noSpare.spare2 = nil
		T.eq(Economy.restring({ coins = p.coins, owned = p.owned, bag = noSpare, purchases = {} }, "spare2", "allcourt68", "medium").reason, "empty slot")
		T.eq(Economy.restring(p, "bogus" :: any, "allcourt68", "medium").ok, false)
		local r = Economy.restring(p, "main", "steelcore68", "low")
		T.eq(r.ok, true)
		T.eq(r.profile.coins, 450)
		T.eq((r.profile.bag.main :: Equipment.Strung).string, "steelcore68")
		T.eq((r.profile.bag.main :: Equipment.Strung).tension, "low")
		T.eq((p.bag.main :: Equipment.Strung).string, "allcourt68") -- input untouched
		-- over the racket's max tension (First Rally takes up to 27 lbs, high is 29)
		local g = Economy.equip(Economy.buy(p, "firstRally").profile, "firstRally", "main").profile
		local over = Economy.restring(g, "main", "allcourt68", "high")
		T.eq(over.ok, false)
		T.eq(over.profile.coins, g.coins)
	end)

	T.it("validProfile accepts and bounds purchases; actions keep them", function()
		T.eq(#Economy.newProfile().purchases, 0)
		local function with(v: any): boolean
			local p: any = Economy.newProfile()
			p.purchases = v
			return Economy.validProfile(p)
		end
		T.eq(with({ "a", "b" }), true)
		T.eq(with(nil), true) -- an older save without the list
		T.eq(with("x"), false)
		T.eq(with({ 5 }), false)
		T.eq(with({ a = "x" }), false)
		T.eq(with({ [1] = "a", [3] = "c" }), false)
		T.eq(with({ string.rep("x", 65) }), false)
		local full: { string } = {}
		for i = 1, Economy.MAX_PURCHASES do
			table.insert(full, tostring(i))
		end
		T.eq(with(full), true)
		table.insert(full, "one more")
		T.eq(with(full), false)
		local p = Economy.newProfile()
		p.purchases = { "r1" }
		T.eq(Economy.buy(p, "firstRally").profile.purchases[1], "r1")
		T.eq(Economy.equip(p, "starterAttack", "spare1").profile.purchases[1], "r1")
		T.eq(Economy.restring(p, "main", "steelcore68", "low").profile.purchases[1], "r1")
	end)

	T.it("validProfile accepts good shapes and rejects bad ones", function()
		local good = Economy.newProfile()
		T.eq(Economy.validProfile(good), true)
		T.eq(Economy.validProfile(nil), false)
		T.eq(Economy.validProfile(5), false)
		T.eq(Economy.validProfile({}), false)
		local function mutate(f: (p: any) -> ()): boolean
			local p: any = Economy.newProfile()
			f(p)
			return Economy.validProfile(p)
		end
		T.eq(mutate(function(p) p.coins = -1 end), false)
		T.eq(mutate(function(p) p.coins = 0/0 end), false)
		T.eq(mutate(function(p) p.coins = 1.5 end), false)
		T.eq(mutate(function(p) p.coins = "5" end), false)
		T.eq(mutate(function(p) p.owned.nonsense = true end), false)
		T.eq(mutate(function(p) p.owned.courtline = true end), false) -- the loaner is never owned
		T.eq(mutate(function(p) p.owned.firstRally = false end), false)
		T.eq(mutate(function(p) p.bag.main.racket = "firstRally" end), false) -- not owned
		T.eq(mutate(function(p) p.bag.main.string = "nope" end), false)
		T.eq(mutate(function(p) p.bag.main.tension = "ultra" end), false)
		T.eq(mutate(function(p) p.bag.main.condition = 101 end), false)
		T.eq(mutate(function(p) p.bag.main.broken = "no" end), false)
		T.eq(mutate(function(p) p.bag.main.loaner = true end), false)
		T.eq(mutate(function(p) p.bag.extra = p.bag.main end), false)
		T.eq(mutate(function(p) p.bag.spare1 = 3 end), false)
		T.eq(mutate(function(p) p.bag.main = nil end), true) -- an empty main is allowed (the loaner comes in)
		T.eq(mutate(function(p) p.owned.firstRally = true; p.bag.main.racket = "firstRally"; p.bag.main.tension = "high" end), false) -- 29 lbs > 27
	end)
end)

T.describe("career fields of the profile", function()
	local function ok(f: (p: any) -> ()): boolean
		local p: any = Economy.newProfile()
		f(p)
		return Economy.validProfile(p)
	end
	local stats: Types.Stats = { gender = "male", body = "balanced", speed = 5, power = 5, recovery = 5, stamina = 5 }
	local function char(s: Types.Stats, earned: number): Economy.Character
		return { name = "A", stats = s, earnedPoints = earned }
	end

	T.it("a new profile has a fresh career and no character or tournament", function()
		local p = Economy.newProfile()
		T.eq(p.career ~= nil and p.career.unlocked, 1)
		T.eq(p.character == nil, true)
		T.eq(p.tournament == nil, true)
	end)

	T.it("a save from before the career is still valid", function()
		T.eq(ok(function(p) p.career = nil end), true)
	end)

	T.it("a character is checked against 20 + earned points", function()
		T.eq(ok(function(p) p.character = char(stats, 0) end), true)
		local more = table.clone(stats)
		more.speed = 6
		T.eq(ok(function(p) p.character = char(more, 0) end), false, "21 over a 20 budget")
		T.eq(ok(function(p) p.character = char(more, 1) end), true, "21 within 21")
		T.eq(ok(function(p) p.character = char(more, 21) end), false, "earned above the cap")
		T.eq(ok(function(p) p.character = char(more, -1) end), false)
		T.eq(ok(function(p) p.character = { name = "", stats = stats, earnedPoints = 0 } end), false)
		T.eq(ok(function(p) p.character = { name = string.rep("a", 41), stats = stats, earnedPoints = 0 } end), false)
		local frac = table.clone(stats)
		frac.power = 4.5
		T.eq(ok(function(p) p.character = char(frac, 0) end), false, "whole numbers only")
		T.eq(ok(function(p) p.character = { name = "A", stats = { gender = "x", body = "tall", speed = 1, power = 1, recovery = 1, stamina = 1 }, earnedPoints = 0 } end), false)
		T.eq(ok(function(p) p.character = 5 end), false)
		T.eq(Economy.characterBudget(char(stats, 7.5)), 27.5)
		T.eq(Economy.characterBudget(char(stats, 99)), 40)
	end)

	T.it("a tournament needs a character and a tier the career has unlocked", function()
		local Career = require("../src/shared/Career")
		local t = Career.createTournament("club", "MS", { name = "A", stats = stats } :: Types.TeamPlayer, 5)
		local c = char(stats, 0)
		T.eq(ok(function(p) p.character, p.tournament = c, t end), true)
		T.eq(ok(function(p) p.tournament = t end), false, "no character")
		local locked = Career.createTournament("regional", "MS", { name = "A", stats = stats } :: Types.TeamPlayer, 5)
		T.eq(ok(function(p) p.character, p.tournament = c, locked end), false, "locked tier")
		T.eq(ok(function(p) p.character, p.tournament, p.career = c, locked, { unlocked = 2, best = {}, current = nil } end), true)
		T.eq(ok(function(p) p.character, p.tournament = c, { tier = "club" } end), false)
		T.eq(ok(function(p) p.career = { unlocked = 9, best = {} } end), false)
	end)

	T.it("shop actions keep the career fields", function()
		local p = Economy.newProfile()
		p.character = char(stats, 2)
		p.career = { unlocked = 3, best = { club = 3 :: number } :: { [Types.TierId]: number }, current = nil }
		for _, r in { Economy.buy(p, "firstRally"), Economy.equip(p, "starterAttack", "spare1"), Economy.restring(p, "main", "steelcore68", "low") } do
			T.eq(r.ok, true)
			T.eq((r.profile.character :: Economy.Character).earnedPoints, 2)
			T.eq((r.profile.career :: any).unlocked, 3)
		end
	end)
end)

T.describe("Economy ratings (K2)", function()
	local function ok(change: (p: any) -> ()): boolean
		local p: any = Economy.newProfile()
		change(p)
		return Economy.validProfile(p)
	end

	T.it("a new profile has a fresh board, and an old save without ratings is still valid", function()
		T.eq((Economy.newProfile().ratings :: any)["1v1"].rating, 1000)
		T.eq(ok(function(p) p.ratings = nil end), true)
	end)

	T.it("rejects a malformed board", function()
		T.eq(ok(function(p) p.ratings = 5 end), false)
		T.eq(ok(function(p) p.ratings = { ["1v1"] = { rating = 1000, games = 0, wins = 0 } } end), false, "missing 2v2")
		T.eq(ok(function(p) p.ratings["1v1"].rating = 50 end), false, "below the floor")
		T.eq(ok(function(p) p.ratings["2v2"].wins = 3 end), false, "more wins than games")
		T.eq(ok(function(p) p.ratings["2v2"].rating = 0 / 0 end), false, "NaN")
	end)

	T.it("shop actions keep the ratings", function()
		local p = Economy.newProfile()
		p.ratings = { ["1v1"] = { rating = 1234, games = 12, wins = 7 }, ["2v2"] = { rating = 1000, games = 0, wins = 0 } }
		T.eq((Economy.buy(p, "firstRally").profile.ratings :: any)["1v1"].rating, 1234)
	end)
end)

T.describe("Economy.validSave", function()
	T.it("accepts a valid profile and refuses unknown top-level keys or a broken shape", function()
		local p: any = Economy.newProfile()
		T.truthy(Economy.validSave(p), "a new profile")
		local extra = table.clone(p)
		extra.coinz = 5
		T.eq(Economy.validSave(extra), false, "unknown key")
		local broken = table.clone(p)
		broken.coins = -1
		T.eq(Economy.validSave(broken), false, "bad coins")
		T.eq(Economy.validSave(nil), false, "nil")
	end)
end)

T.describe("Economy.setAimMode", function()
	T.it("saves shoulder or cursor in settings, refuses anything else, keeps the rest of the profile", function()
		local p: any = Economy.newProfile()
		local r = Economy.setAimMode(p, "cursor")
		T.truthy(r.ok)
		T.eq((r.profile :: any).settings.aimMode, "cursor")
		T.eq(r.profile.coins, p.coins)
		T.truthy(Economy.validSave(r.profile), "savable")
		T.eq(Economy.setAimMode(p, "fps").ok, false)
		T.eq(Economy.setAimMode(p, nil).ok, false)
		T.eq((Economy.setAimMode(r.profile, "shoulder").profile :: any).settings.aimMode, "shoulder")
	end)

	T.it("loading tolerates an odd settings value (never resets a save), saving does not", function()
		local p: any = Economy.newProfile()
		p.settings = { aimMode = "weird" }
		T.truthy(Economy.validProfile(p), "load keeps it")
		T.eq(Economy.validSave(p), false, "save refuses it")
		p.settings = "nope"
		T.eq(Economy.validProfile(p), false, "settings must be a table")
	end)
end)

T.describe("shoes and custom rackets in Economy", function()
	local function ok(change: (p: any) -> ()): boolean
		local p: any = Economy.newProfile()
		change(p)
		return Economy.validProfile(p)
	end

	T.it("newProfile initializes starter shoe and empty customRackets", function()
		local p = Economy.newProfile()
		T.eq((p.ownedShoes :: Economy.Owned).courtBasic, true)
		T.eq(p.equippedShoe, "courtBasic")
		T.eq((p.shoeLevels :: { [string]: number }).courtBasic, 1)
		T.eq(next(p.customRackets :: { [string]: any }), nil)
	end)

	T.it("buyShoe, upgradeShoe, and equipShoe work cleanly and refuse bad requests", function()
		local p = Economy.newProfile() -- 500 coins
		T.eq(Economy.buyShoe(p, "courtBasic").ok, false)
		T.eq(Economy.buyShoe(p, "phantomCourtPro").ok, false)
		T.eq(Economy.buyShoe(p, "bogus" :: any).ok, false)

		local b1 = Economy.buyShoe(p, "strideClub") -- 180 coins
		T.eq(b1.ok, true)
		T.eq(b1.profile.coins, 320)
		T.eq((b1.profile.ownedShoes :: Economy.Owned).strideClub, true)
		T.eq((b1.profile.shoeLevels :: { [string]: number }).strideClub, 1)
		T.eq((p.ownedShoes :: Economy.Owned).strideClub == nil, true) -- input untouched

		T.eq(Economy.buyShoe(b1.profile, "aeroStep").ok, false) -- 320 < 450
		T.eq(Economy.equipShoe(p, "strideClub").ok, false) -- not owned
		local eq = Economy.equipShoe(b1.profile, "strideClub")
		T.eq(eq.ok, true)
		T.eq(eq.profile.equippedShoe, "strideClub")

		-- upgrade strideClub from lv 1 to lv 5 (100 + 180 + 280 + 420 = 980)
		local rich = table.clone(eq.profile)
		rich.coins = 1000
		local cur = rich
		for lv = 2, Tuning.SHOE_MAX_LEVEL do
			local up = Economy.upgradeShoe(cur, "strideClub")
			T.eq(up.ok, true, `lv {lv}`)
			T.eq((up.profile.shoeLevels :: { [string]: number }).strideClub, lv)
			cur = up.profile
		end
		T.eq(cur.coins, 20)
		T.eq(Economy.upgradeShoe(cur, "strideClub").ok, false) -- max level
		T.eq(Economy.upgradeShoe(rich, "aeroStep").ok, false) -- not owned
		T.eq(Economy.upgradeShoe(eq.profile, "strideClub").ok, true) -- 320 >= 100
		local broke = table.clone(eq.profile)
		broke.coins = 50
		T.eq(Economy.upgradeShoe(broke, "strideClub").ok, false)
	end)

	T.it("equip and restring support custom rackets and enforce maxTension", function()
		local CustomRacket = require("../src/shared/CustomRacket")
		local cr = CustomRacket.create("custom_1", {
			name = "Forge Lite",
			spec = { weightClass = "5U", balance = "headLight", flex = "medium", shaftMm = 6.5, profile = "aero", maxTension = 27 },
			colors = {
				primary = { r = 28, g = 30, b = 38 },
				accent = { r = 52, g = 211, b = 168 },
				grip = { r = 242, g = 244, b = 248 },
			},
		}) :: CustomRacket.CustomRacket
		local p = Economy.newProfile()
		p.customRackets = { custom_1 = cr }
		p.owned.custom_1 = true

		local eq = Economy.equip(p, "custom_1", "main")
		T.eq(eq.ok, true)
		T.eq((eq.profile.bag.main :: Equipment.Strung).racket, "custom_1")
		T.eq(Economy.restring(eq.profile, "main", "allcourt68", "high").ok, false) -- 29 > 27
		local rs = Economy.restring(eq.profile, "main", "steelcore68", "low")
		T.eq(rs.ok, true)
		T.eq(Economy.validProfile(rs.profile), true)
		T.eq(Economy.validSave(rs.profile), true)
	end)

	T.it("validProfile allows legacy nil shoe/custom fields and rejects invalid ones", function()
		T.eq(ok(function(p) p.ownedShoes, p.equippedShoe, p.shoeLevels, p.customRackets = nil, nil, nil, nil end), true)
		T.eq(ok(function(p) p.ownedShoes.bogus = true end), false)
		T.eq(ok(function(p) p.ownedShoes.strideClub = false end), false)
		T.eq(ok(function(p) p.equippedShoe = "strideClub" end), false) -- unowned
		T.eq(ok(function(p) p.equippedShoe = "bogus" end), false)
		T.eq(ok(function(p) p.shoeLevels.courtBasic = 0 end), false)
		T.eq(ok(function(p) p.shoeLevels.courtBasic = 6 end), false)
		T.eq(ok(function(p) p.shoeLevels.courtBasic = 2.5 end), false)
		T.eq(ok(function(p) p.shoeLevels.strideClub = 1 end), false) -- unowned
		T.eq(ok(function(p) p.owned.custom_99 = true end), false) -- missing from customRackets
		local CustomRacket = require("../src/shared/CustomRacket")
		local cr = CustomRacket.create("custom_1", {
			name = "Test",
			spec = { weightClass = "4U", balance = "even", flex = "medium", shaftMm = 6.8, profile = "hybrid", maxTension = 28 },
			colors = {
				primary = { r = 0, g = 0, b = 0 },
				accent = { r = 255, g = 255, b = 255 },
				grip = { r = 128, g = 128, b = 128 },
			},
		}) :: CustomRacket.CustomRacket
		T.eq(ok(function(p) p.customRackets.custom_2 = cr end), false) -- key mismatch
		T.eq(ok(function(p)
			for i = 1, CustomRacket.MAX_CUSTOM_RACKETS + 1 do
				local id = "custom_" .. i
				p.customRackets[id] = CustomRacket.create(id, {
					name = "R" .. i,
					spec = cr.spec,
					colors = cr.colors,
				})
				p.owned[id] = true
			end
		end), false)
	end)

	T.it("validProfile and validSave validate pendingCraft using CustomRacket blueprint rules", function()
		local bp = {
			name = "Pending Flame",
			spec = { weightClass = "4U", balance = "even", flex = "stiff", shaftMm = 6.5, profile = "aero", maxTension = 29 },
			colors = {
				primary = { r = 200, g = 40, b = 40 },
				accent = { r = 240, g = 210, b = 80 },
				grip = { r = 30, g = 30, b = 36 },
			},
		}
		local withPending: any = Economy.newProfile()
		withPending.pendingCraft = bp
		T.eq(Economy.validProfile(withPending), true)
		T.eq(Economy.validSave(withPending), true)

		local withNil: any = Economy.newProfile()
		withNil.pendingCraft = nil
		T.eq(Economy.validProfile(withNil), true)
		T.eq(Economy.validSave(withNil), true)

		T.eq(ok(function(p) p.pendingCraft = "bad" end), false)
		-- a blueprint that breaks the rules never resets a save on load, but is never saved either
		local function savable(pending: any): (boolean, boolean)
			local p: any = Economy.newProfile()
			p.pendingCraft = pending
			return Economy.validProfile(p), Economy.validSave(p)
		end
		for _, bad in {
			{ name = "   ", spec = bp.spec, colors = bp.colors },
			{
				name = "Bad Spec",
				spec = { weightClass = "9U", balance = "even", flex = "stiff", shaftMm = 6.5, profile = "aero", maxTension = 29 },
				colors = bp.colors,
			},
			{
				name = "Bad RGB",
				spec = bp.spec,
				colors = { primary = { r = 300, g = 0, b = 0 }, accent = bp.colors.accent, grip = bp.colors.grip },
			},
		} :: { any } do
			local loads, saves = savable(bad)
			T.eq(loads, true, `load keeps {bad.name}`)
			T.eq(saves, false, `save refuses {bad.name}`)
		end
	end)

	T.it("buys, equips and refuses kits and socks without mutating input", function()
		local Looks = require("../src/shared/Looks")
		local p = Economy.newProfile()
		T.eq(p.equippedKit, Looks.KIT_STARTER)
		T.eq(p.equippedSocks, Looks.SOCKS_STARTER)
		T.eq(Economy.validProfile(p), true)
		T.eq(Economy.validSave(p), true)

		-- Refuses unknown, already owned, unowned equip, academy kit buy, and insufficient coins
		T.eq(Economy.buyKit(p, "nope").ok, false)
		T.eq(Economy.buyKit(p, Looks.KIT_STARTER).ok, false)
		T.eq(Economy.buyKit(p, Looks.ACADEMY_KIT.beginner).ok, false)
		T.eq(Economy.equipKit(p, "cobaltCourt").ok, false)

		local bk = Economy.buyKit(p, "cobaltCourt")
		T.eq(bk.ok, true)
		T.eq(bk.profile.coins, p.coins - (Looks.KITS.cobaltCourt.price :: number))
		T.eq((bk.profile.ownedKits :: any).cobaltCourt, true)
		T.eq((p.ownedKits :: any).cobaltCourt, nil) -- input not mutated

		local ek = Economy.equipKit(bk.profile, "cobaltCourt")
		T.eq(ek.ok, true)
		T.eq(ek.profile.equippedKit, "cobaltCourt")
		T.eq(Economy.validSave(ek.profile), true)

		-- Socks
		T.eq(Economy.buySocks(p, "nope").ok, false)
		T.eq(Economy.buySocks(p, Looks.SOCKS_STARTER).ok, false)
		T.eq(Economy.equipSocks(p, "navySocks").ok, false)

		local bs = Economy.buySocks(ek.profile, "navySocks")
		T.eq(bs.ok, true)
		T.eq(bs.profile.coins, ek.profile.coins - (Looks.SOCKS.navySocks.price :: number))
		local es = Economy.equipSocks(bs.profile, "navySocks")
		T.eq(es.ok, true)
		T.eq(es.profile.equippedSocks, "navySocks")
		T.eq(Economy.validSave(es.profile), true)

		-- Poor player refused
		local poor = table.clone(p)
		poor.coins = 10
		T.eq(Economy.buyKit(poor, "cobaltCourt").ok, false)
		T.eq(Economy.buySocks(poor, "navySocks").ok, false)
	end)

	T.it("leniently loads unknown kit/socks/lesson ids while validSave refuses them", function()
		local p1: any = Economy.newProfile()
		p1.ownedKits = { whiteClub = true, futureKit = true }
		T.eq(Economy.validProfile(p1), true)
		T.eq(Economy.validSave(p1), false)

		local p2: any = Economy.newProfile()
		p2.equippedKit = "futureKit"
		T.eq(Economy.validProfile(p2), true)
		T.eq(Economy.validSave(p2), false)

		local p3: any = Economy.newProfile()
		p3.ownedSocks = { whiteSocks = true, futureSocks = true }
		T.eq(Economy.validProfile(p3), true)
		T.eq(Economy.validSave(p3), false)

		local p4: any = Economy.newProfile()
		p4.equippedSocks = "futureSocks"
		T.eq(Economy.validProfile(p4), true)
		T.eq(Economy.validSave(p4), false)

		local p5: any = Economy.newProfile()
		p5.academyStars = { futureLesson = 2 }
		T.eq(Economy.validProfile(p5), true)
		-- Bad shapes are refused on both load and save
		local badShape: any = Economy.newProfile()
		badShape.ownedKits = "not a table"
		T.eq(Economy.validProfile(badShape), false)
		T.eq(Economy.validSave(badShape), false)
	end)

	T.it("cleanLoaded strips unknown kit/socks/lesson ids without mutating input so validSave passes", function()
		local Looks = require("../src/shared/Looks")
		local raw: any = Economy.newProfile()
		raw.coins = 777
		raw.purchases = { "p1" }
		raw.ownedKits = { cobaltCourt = true, retiredKit = true }
		raw.equippedKit = "retiredKit"
		raw.ownedSocks = { navySocks = true, retiredSocks = true }
		raw.equippedSocks = "retiredSocks"
		raw.academyStars = { futureLesson = 3, badZero = 0, badFour = 4, badFrac = 1.5 }

		local cleaned = Economy.cleanLoaded(raw)
		T.eq(Economy.validSave(cleaned), true, "cleaned profile passes validSave")
		T.eq(cleaned.coins, 777)
		T.eq(cleaned.purchases[1], "p1")
		T.eq((cleaned.ownedKits :: any)[Looks.KIT_STARTER], true)
		T.eq((cleaned.ownedKits :: any).cobaltCourt, true)
		T.eq((cleaned.ownedKits :: any).retiredKit, nil)
		T.eq(cleaned.equippedKit, Looks.KIT_STARTER)
		T.eq((cleaned.ownedSocks :: any)[Looks.SOCKS_STARTER], true)
		T.eq((cleaned.ownedSocks :: any).navySocks, true)
		T.eq((cleaned.ownedSocks :: any).retiredSocks, nil)
		T.eq(cleaned.equippedSocks, Looks.SOCKS_STARTER)
		T.eq(next(cleaned.academyStars :: any), nil)

		-- Input untouched
		T.eq(raw.equippedKit, "retiredKit")
		T.eq(raw.ownedKits.retiredKit, true)
		T.eq(raw.academyStars.futureLesson, 3)

		-- Starter equipped works in validSave even when ownedKits omits starter
		local starterCheck: any = Economy.newProfile()
		starterCheck.ownedKits = {}
		starterCheck.equippedKit = Looks.KIT_STARTER
		starterCheck.ownedSocks = {}
		starterCheck.equippedSocks = Looks.SOCKS_STARTER
		T.eq(Economy.validSave(starterCheck), true)
	end)
end)
