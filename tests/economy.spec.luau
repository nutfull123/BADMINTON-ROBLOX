--!strict
local T = require("../tests/t")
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
			local r = Economy.restring(100, racket(), id, "medium")
			T.eq(r.ok, true, id)
			T.eq(r.coins, 100 - cost, id)
			T.eq(r.strung.condition, 100)
			T.eq(r.strung.broken, false)
			T.eq(r.strung.string, id)
			T.eq(r.strung.racket, "monsoonHammer")
		end
	end)

	T.it("fails when poor, over the racket's max tension or on a loaner; coins never negative", function()
		local poor = Economy.restring(29, racket(), "ironweave70", "medium")
		T.eq(poor.ok, false)
		T.eq(poor.coins, 29)
		T.eq(poor.strung.broken, true)
		local low = Economy.restring(0, racket(), "silkweave63", "high")
		T.eq(low.coins, 0)
		local gale = Equipment.strung("galeWhip", "allcourt68", "low")
		assert(gale)
		T.eq(Economy.restring(999, gale, "allcourt68", "high").ok, false)
		local loaner = Equipment.endRally({}).main :: Equipment.Strung
		T.eq(Economy.restring(999, loaner, "allcourt68", "medium").ok, false)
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
		Economy.restring(1000, s, "allcourt68", "medium")
		T.eq(s.condition, 5)
		T.eq(s.string, "ironweave70")
	end)
end)
