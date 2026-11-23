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
		T.eq(count(o0 :: any), 1)
		local c = Economy.unlock(o0, "club")
		T.truthy(c.galeWhip and c.featherShield and not c.silkCompass)
		local r = Economy.unlock(c, "regional")
		T.truthy(r.silkCompass and r.breezeDart and r.galeWhip)
		local n = Economy.unlock(r, "national")
		T.truthy(n.thunderRear and not n.monsoonHammer)
		local m = Economy.unlock(n, "masters")
		T.truthy(m.monsoonHammer)
		T.eq(count(m :: any), 7)
		T.eq(count(Economy.unlock(m, "club") :: any), 7)
	end)

	T.it("no premium rackets exist yet", function()
		for _, r in Tuning.RACKETS do
			T.eq(r.premium, false, r.id)
		end
	end)
end)

T.describe("buying rackets", function()
	T.it("prices", function()
		T.eq(Economy.racketPrice("galeWhip"), 300)
		T.eq(Economy.racketPrice("featherShield"), 300)
		T.eq(Economy.racketPrice("silkCompass"), 500)
		T.eq(Economy.racketPrice("breezeDart"), 500)
		T.eq(Economy.racketPrice("thunderRear"), 800)
		T.eq(Economy.racketPrice("monsoonHammer"), 800)
		T.eq(Economy.racketPrice("courtline"), nil)
	end)

	T.it("buys with enough coins", function()
		local r = Economy.buyRacket(350, Economy.startingOwned(), "galeWhip")
		T.eq(r.ok, true)
		T.eq(r.coins, 50)
		T.eq(r.owned.galeWhip, true)
	end)

	T.it("fails without enough coins, balance never negative", function()
		local r = Economy.buyRacket(299, Economy.startingOwned(), "galeWhip")
		T.eq(r.ok, false)
		T.eq(r.coins, 299)
		T.eq(r.owned.galeWhip == nil, true)
		T.eq(Economy.buyRacket(0, Economy.startingOwned(), "monsoonHammer").coins, 0)
	end)

	T.it("refuses the starter and a racket already owned", function()
		T.eq(Economy.buyRacket(9999, Economy.startingOwned(), "courtline").ok, false)
		local owned = Economy.unlock(Economy.startingOwned(), "club")
		local r = Economy.buyRacket(9999, owned, "galeWhip")
		T.eq(r.ok, false)
		T.eq(r.coins, 9999)
	end)
end)

T.describe("restringing", function()
	local function racket(): Equipment.Strung
		local s = Equipment.strung("monsoonHammer", "allcourt68", "medium")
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
			T.eq(r.strung.racket, "monsoonHammer")
		end
	end)

	T.it("fails when poor, over the racket's max tension or on a loaner; coins never negative", function()
		local poor = Economy.restringStrung(29, racket(), "ironweave70", "medium")
		T.eq(poor.ok, false)
		T.eq(poor.coins, 29)
		T.eq(poor.strung.broken, true)
		local low = Economy.restringStrung(0, racket(), "silkweave63", "high")
		T.eq(low.coins, 0)
		local gale = Equipment.strung("galeWhip", "allcourt68", "low")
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
		Economy.buyRacket(1000, owned, "galeWhip")
		T.eq(count(owned :: any), 1)
		local s = Equipment.strung("courtline", "ironweave70", "medium")
		assert(s)
		s.condition = 5
		Economy.restringStrung(1000, s, "allcourt68", "medium")
		T.eq(s.condition, 5)
		T.eq(s.string, "ironweave70")
	end)
end)

T.describe("profile", function()
	T.it("a new profile has the starting coins, the starter owned and Courtline + Allcourt 68 as main", function()
		local p = Economy.newProfile()
		T.eq(p.coins, Tuning.STARTING_COINS)
		T.eq(p.coins, 500)
		T.eq(count(p.owned :: any), 1)
		T.eq(p.owned.courtline, true)
		local m = p.bag.main :: Equipment.Strung
		T.eq(m.racket, "courtline")
		T.eq(m.string, "allcourt68")
		T.eq(m.tension, "medium")
		T.eq(p.bag.spare1, nil)
		T.eq(p.bag.spare2, nil)
		T.eq(Economy.validProfile(p), true)
	end)

	T.it("buy spends coins and owns the racket; refusals keep the profile", function()
		local p = Economy.newProfile()
		local r = Economy.buy(p, "galeWhip")
		T.eq(r.ok, true)
		T.eq(r.profile.coins, 200)
		T.eq(r.profile.owned.galeWhip, true)
		T.eq(p.coins, 500) -- input untouched
		T.eq(Economy.buy(r.profile, "galeWhip").ok, false)
		local poor = Economy.buy(r.profile, "monsoonHammer")
		T.eq(poor.ok, false)
		T.eq(poor.reason, "not enough coins")
		T.eq(poor.profile.coins, 200)
	end)

	T.it("equip needs an owned racket, strings it fresh at medium with Allcourt 68", function()
		local p = Economy.newProfile()
		local no = Economy.equip(p, "galeWhip", "spare1")
		T.eq(no.ok, false)
		T.eq(no.reason, "not owned")
		local bought = Economy.buy(p, "galeWhip").profile
		local r = Economy.equip(bought, "galeWhip", "spare1")
		T.eq(r.ok, true)
		local s = r.profile.bag.spare1 :: Equipment.Strung
		T.eq(s.racket, "galeWhip")
		T.eq(s.string, "allcourt68")
		T.eq(s.tension, "medium")
		T.eq(s.condition, 100)
		T.eq(Economy.validProfile(r.profile), true)
		T.eq(bought.bag.spare1, nil) -- input untouched
	end)

	T.it("equipping a racket already in the bag swaps slots and keeps each racket's string", function()
		local p = Economy.buy(Economy.newProfile(), "galeWhip").profile
		p = Economy.equip(p, "galeWhip", "spare1").profile
		p = Economy.restring(p, "spare1", "silkweave63", "low").profile
		local r = Economy.equip(p, "galeWhip", "main")
		T.eq(r.ok, true)
		T.eq((r.profile.bag.main :: Equipment.Strung).racket, "galeWhip")
		T.eq((r.profile.bag.main :: Equipment.Strung).string, "silkweave63")
		T.eq((r.profile.bag.spare1 :: Equipment.Strung).racket, "courtline")
		local same = Economy.equip(r.profile, "galeWhip", "main")
		T.eq(same.ok, true)
		T.eq((same.profile.bag.spare1 :: Equipment.Strung).racket, "courtline")
	end)

	T.it("equip and restring refuse bad slots; restring spends coins on the slot", function()
		local p = Economy.newProfile()
		T.eq(Economy.equip(p, "courtline", "bogus" :: any).ok, false)
		T.eq(Economy.restring(p, "spare2", "allcourt68", "medium").reason, "empty slot")
		T.eq(Economy.restring(p, "bogus" :: any, "allcourt68", "medium").ok, false)
		local r = Economy.restring(p, "main", "steelcore68", "low")
		T.eq(r.ok, true)
		T.eq(r.profile.coins, 450)
		T.eq((r.profile.bag.main :: Equipment.Strung).string, "steelcore68")
		T.eq((r.profile.bag.main :: Equipment.Strung).tension, "low")
		T.eq((p.bag.main :: Equipment.Strung).string, "allcourt68") -- input untouched
		-- over the racket's max tension (Gale Whip takes up to 27 lbs, high is 29)
		local g = Economy.equip(Economy.buy(p, "galeWhip").profile, "galeWhip", "main").profile
		local over = Economy.restring(g, "main", "allcourt68", "high")
		T.eq(over.ok, false)
		T.eq(over.profile.coins, g.coins)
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
		T.eq(mutate(function(p) p.owned.galeWhip = false end), false)
		T.eq(mutate(function(p) p.bag.main.racket = "galeWhip" end), false) -- not owned
		T.eq(mutate(function(p) p.bag.main.string = "nope" end), false)
		T.eq(mutate(function(p) p.bag.main.tension = "ultra" end), false)
		T.eq(mutate(function(p) p.bag.main.condition = 101 end), false)
		T.eq(mutate(function(p) p.bag.main.broken = "no" end), false)
		T.eq(mutate(function(p) p.bag.main.loaner = true end), false)
		T.eq(mutate(function(p) p.bag.extra = p.bag.main end), false)
		T.eq(mutate(function(p) p.bag.spare1 = 3 end), false)
		T.eq(mutate(function(p) p.bag.main = nil end), true) -- an empty main is allowed (the loaner comes in)
		T.eq(mutate(function(p) p.owned.galeWhip = true; p.bag.main.racket = "galeWhip"; p.bag.main.tension = "high" end), false) -- 29 lbs > 27
	end)
end)
