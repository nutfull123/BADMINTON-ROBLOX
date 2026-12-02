--!strict
local T = require("./t")
local Economy = require("../src/shared/Economy")
local RobuxStore = require("../src/shared/RobuxStore")
local Tuning = require("../src/shared/EquipmentTuning")

type RacketId = Tuning.RacketId

local IDS: { RacketId } = RobuxStore.racketIds()

-- every subset of the six Robux rackets, as an owned set (on top of the starters)
local function subsets(): { Economy.Owned }
	local out: { Economy.Owned } = {}
	for mask = 0, 2 ^ #IDS - 1 do
		local owned = Economy.startingOwned()
		for i, id: RacketId in IDS do
			if (mask // 2 ^ (i - 1)) % 2 == 1 then
				owned[id] = true
			end
		end
		table.insert(out, owned)
	end
	return out
end

local function sum(list: { RobuxStore.Odd }): number
	local n = 0
	for _, o in list do
		n += o.tenths
	end
	return n
end

T.describe("catalog", function()
	T.it("the Robux rackets are the three national and three masters ones; the box comes last", function()
		T.eq(#IDS, 6)
		for _, id: RacketId in IDS do
			local tier = Tuning.RACKETS[id].tier
			T.eq(tier == "national" or tier == "masters", true, id)
		end
		local cat = RobuxStore.catalog()
		T.eq(#cat, 7)
		T.eq(cat[7].kind, "box")
		T.eq(RobuxStore.keyOf(cat[7]), "box")
		T.eq(RobuxStore.keyOf(cat[1]), "racket:" .. IDS[1])
	end)
end)

T.describe("odds", function()
	T.it("nothing owned: national 3 weight, masters 1 weight, adds up to exactly 100%", function()
		local list = RobuxStore.odds(Economy.startingOwned())
		T.eq(#list, 6)
		T.eq(sum(list), 1000)
		for _, o in list do
			local national = Tuning.RACKETS[o.id].tier == "national"
			T.eq(o.weight, if national then 3 else 1, o.id)
			T.eq(o.tenths, if national then 250 else 83 + (if o.id == "skyfallBreaker" then 1 else 0), o.id)
		end
	end)

	T.it("odds add up to exactly 100% for every owned subset and never list an owned racket", function()
		local n = 0
		for _, owned in subsets() do
			n += 1
			local list = RobuxStore.odds(owned)
			local left = 0
			for _, id: RacketId in IDS do
				if not owned[id] then
					left += 1
				end
			end
			T.eq(#list, left)
			T.eq(sum(list), if left == 0 then 0 else 1000)
			for _, o in list do
				T.eq(owned[o.id] == nil, true)
			end
		end
		T.eq(n, 64)
	end)

	T.it("a lone racket gets 100%", function()
		local owned = Economy.startingOwned()
		for _, id: RacketId in IDS do
			owned[id] = true
		end
		(owned :: any).ironCrest = nil
		local list = RobuxStore.odds(owned)
		T.eq(#list, 1)
		T.eq(list[1].tenths, 1000)
	end)
end)

T.describe("roll", function()
	T.it("only returns unowned Robux rackets, for every subset and every rand", function()
		for _, owned in subsets() do
			local unowned = #RobuxStore.odds(owned)
			for _, rand in { 0, 0.001, 0.25, 0.5, 0.74, 0.9, 0.9999999, 1, 5, -1 } do
				local r = RobuxStore.roll(owned, rand)
				if unowned == 0 then
					T.eq(r == nil, true)
				else
					local id = r :: RacketId
					T.eq(Tuning.RACKETS[id].robux, true)
					T.eq(owned[id] == nil, true)
				end
			end
		end
	end)

	T.it("follows the weights: a deterministic sweep hits national three times as often as masters", function()
		local national, masters = 0, 0
		local steps = 1200
		for i = 0, steps - 1 do
			local id = RobuxStore.roll(Economy.startingOwned(), (i + 0.5) / steps) :: RacketId
			if Tuning.RACKETS[id].tier == "national" then
				national += 1
			else
				masters += 1
			end
		end
		T.eq(national, 900)
		T.eq(masters, 300)
	end)
end)

T.describe("grant", function()
	T.it("a direct purchase owns the racket, records the id and does not touch the input", function()
		local p = Economy.newProfile()
		local g = RobuxStore.grant(p, "pid-1", { kind = "racket", racketId = "ironCrest" }, 0)
		T.eq(g.ok, true)
		T.eq(g.racket, "ironCrest")
		T.eq(g.profile.owned.ironCrest, true)
		T.eq(g.profile.purchases[1], "pid-1")
		T.eq(g.profile.coins, p.coins)
		T.eq(p.owned.ironCrest == nil, true)
		T.eq(#p.purchases, 0)
		T.eq(Economy.validProfile(g.profile), true)
	end)

	T.it("a box grants one unowned Robux racket", function()
		local p = Economy.newProfile()
		local g = RobuxStore.grant(p, "pid-2", { kind = "box" }, 0.99)
		T.eq(g.ok, true)
		T.eq(g.alreadyOwned, false)
		T.eq(g.racket, "ironCrest")
		T.eq(g.profile.owned.ironCrest, true)
		T.eq(p.owned.ironCrest == nil, true)
	end)

	T.it("the same PurchaseId never grants twice", function()
		local p = Economy.newProfile()
		local a = RobuxStore.grant(p, "pid-3", { kind = "box" }, 0.1)
		local b = RobuxStore.grant(a.profile, "pid-3", { kind = "box" }, 0.9)
		T.eq(b.ok, true)
		T.eq(b.duplicate, true)
		T.eq(b.profile, a.profile)
		T.eq(#b.profile.purchases, 1)
		local c = RobuxStore.grant(a.profile, "pid-3", { kind = "racket", racketId = "ironCrest" }, 0)
		T.eq(c.duplicate, true)
		T.eq(c.profile.owned.ironCrest == nil, true)
	end)

	T.it("a box bought with everything owned, or a racket owned already, is recorded and grants nothing", function()
		local p = Economy.newProfile()
		for _, id: RacketId in IDS do
			p.owned[id] = true
		end
		local box = RobuxStore.grant(p, "pid-4", { kind = "box" }, 0.5)
		T.eq(box.ok, true)
		T.eq(box.racket == nil, true)
		T.eq(box.alreadyOwned, true)
		T.eq(box.profile.purchases[1], "pid-4")
		local again = RobuxStore.grant(p, "pid-5", { kind = "racket", racketId = "ironCrest" }, 0)
		T.eq(again.alreadyOwned, true)
		T.eq(again.profile.purchases[1], "pid-5")
	end)

	T.it("refuses a racket that is not a Robux racket", function()
		local p = Economy.newProfile()
		T.eq(RobuxStore.grant(p, "x", { kind = "racket", racketId = "firstRally" }, 0).ok, false)
		T.eq(RobuxStore.grant(p, "x", { kind = "racket", racketId = "bogus" :: any }, 0).ok, false)
		T.eq(RobuxStore.grant(p, "x", { kind = "racket", racketId = "firstRally" }, 0).profile, p)
	end)

	T.it("the purchase list stays bounded, oldest dropped, and stays a valid profile", function()
		local p = Economy.newProfile()
		for i = 1, Economy.MAX_PURCHASES + 5 do
			p = RobuxStore.grant(p, "pid-" .. i, { kind = "racket", racketId = "ironCrest" }, 0).profile
		end
		T.eq(#p.purchases, Economy.MAX_PURCHASES)
		T.eq(p.purchases[1], "pid-6")
		T.eq(p.purchases[Economy.MAX_PURCHASES], "pid-" .. Economy.MAX_PURCHASES + 5)
		T.eq(Economy.validProfile(p), true)
	end)

	T.it("an older profile without a purchase list still takes a grant", function()
		local p: any = Economy.newProfile()
		p.purchases = nil
		local g = RobuxStore.grant(p, "old", { kind = "box" }, 0)
		T.eq(g.ok, true)
		T.eq(#g.profile.purchases, 1)
	end)
end)

T.describe("RobuxStore.grant keeps the rest of the profile", function()
	T.it("a Robux purchase never drops the career, the character, the tournament or the ratings", function()
		local p: any = Economy.newProfile()
		p.character = { name = "Keep", stats = { speed = 5 } }
		p.tournament = { marker = true }
		p.ratings = { ["1v1"] = { rating = 1234 } }
		for _, item in { { kind = "racket", racketId = "ironCrest" }, { kind = "box" } } :: { any } do
			local g = RobuxStore.grant(p, `pid-keep-{item.kind}`, item, 0.5)
			T.truthy(g.ok, item.kind)
			T.eq(g.profile.career, p.career, `career kept ({item.kind})`)
			T.eq(g.profile.character, p.character, `character kept ({item.kind})`)
			T.eq(g.profile.tournament, p.tournament, `tournament kept ({item.kind})`)
			T.eq(g.profile.ratings, p.ratings, `ratings kept ({item.kind})`)
		end
	end)
end)

T.describe("RobuxStore shoes and craftRacket", function()
	local CustomRacket = require("../src/shared/CustomRacket")
	local function sampleBp(name: string?): CustomRacket.Blueprint
		return {
			name = name or "Volt Custom",
			spec = { weightClass = "4U", balance = "headLight", flex = "stiff", shaftMm = 6.5, profile = "aero", maxTension = 30 },
			colors = {
				primary = { r = 28, g = 30, b = 38 },
				accent = { r = 190, g = 238, b = 42 },
				grip = { r = 242, g = 244, b = 248 },
			},
		}
	end

	T.it("shoeIds lists only Robux shoes and keyOf formats shoe and craftRacket", function()
		local shoes = RobuxStore.shoeIds()
		T.eq(#shoes, 2)
		T.eq(shoes[1], "phantomCourtPro")
		T.eq(shoes[2], "voltGlidePro")
		T.eq(RobuxStore.keyOf({ kind = "shoe", shoeId = "phantomCourtPro" }), "shoe:phantomCourtPro")
		T.eq(RobuxStore.keyOf({ kind = "craftRacket", blueprint = sampleBp() }), "craftRacket")
	end)

	T.it("grants Robux shoes, deduplicates PurchaseId, and rejects non-Robux shoes", function()
		local p = Economy.newProfile()
		T.eq(RobuxStore.grant(p, "s0", { kind = "shoe", shoeId = "strideClub" }, 0).ok, false)
		T.eq(RobuxStore.grant(p, "s0", { kind = "shoe", shoeId = "courtBasic" }, 0).ok, false)

		local g = RobuxStore.grant(p, "s1", { kind = "shoe", shoeId = "phantomCourtPro" }, 0)
		T.eq(g.ok, true)
		T.eq(g.alreadyOwned, false)
		T.eq(g.shoe, "phantomCourtPro")
		T.eq((g.profile.ownedShoes :: Economy.Owned).phantomCourtPro, true)
		T.eq((g.profile.shoeLevels :: { [string]: number }).phantomCourtPro, 1)
		T.eq(Economy.validProfile(g.profile), true)

		local dup = RobuxStore.grant(g.profile, "s1", { kind = "shoe", shoeId = "phantomCourtPro" }, 0)
		T.eq(dup.duplicate, true)
		T.eq(dup.profile, g.profile)

		local again = RobuxStore.grant(g.profile, "s2", { kind = "shoe", shoeId = "phantomCourtPro" }, 0)
		T.eq(again.ok, true)
		T.eq(again.alreadyOwned, true)
	end)

	T.it("grants craftRacket up to MAX_CUSTOM_RACKETS, deduplicates PurchaseId, and rejects bad blueprints", function()
		local p = Economy.newProfile()
		local bad = RobuxStore.grant(p, "c0", { kind = "craftRacket", blueprint = sampleBp("   ") }, 0)
		T.eq(bad.ok, false)

		local g1 = RobuxStore.grant(p, "c1", { kind = "craftRacket", blueprint = sampleBp("One") }, 0)
		T.eq(g1.ok, true)
		T.eq(g1.customId, "custom_1")
		T.eq(g1.profile.owned.custom_1, true)
		T.eq((g1.profile.customRackets :: any).custom_1.name, "One")
		T.eq(Economy.validProfile(g1.profile), true)
		T.eq(Economy.validSave(g1.profile), true)

		local dup = RobuxStore.grant(g1.profile, "c1", { kind = "craftRacket", blueprint = sampleBp("Dup") }, 0)
		T.eq(dup.duplicate, true)
		T.eq((dup.profile.customRackets :: any).custom_2, nil)

		local cur = g1.profile
		for i = 2, CustomRacket.MAX_CUSTOM_RACKETS do
			local gi = RobuxStore.grant(cur, "c" .. i, { kind = "craftRacket", blueprint = sampleBp("R" .. i) }, 0)
			T.eq(gi.ok, true, "craft " .. i)
			T.eq(gi.customId, "custom_" .. i)
			cur = gi.profile
		end
		local over = RobuxStore.grant(cur, "c-over", { kind = "craftRacket", blueprint = sampleBp("Over") }, 0)
		T.eq(over.ok, false)
	end)
end)
