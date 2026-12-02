--!strict
-- The Robux store, pure rules: what can be sold, the Pro Racket Box odds, the roll and the grant.
-- Paid random item rules (.coord/research/roblox-paid-items.md): the odds shown to the player are exactly
-- what roll() uses (weights over the rackets not yet owned); the shown percentages are rounded to 0.1% so
-- that they add up to exactly 100%. Nothing here touches Roblox: the server (RobuxStore.server) sells and saves.
local CustomRacket = require("./CustomRacket")
local Economy = require("./Economy")
local Tuning = require("./EquipmentTuning")
local Types = require("./Types")

type RacketId = Tuning.RacketId
type TierId = Types.TierId

-- A product is one racket bought directly, the box, a pro shoe, or a crafted custom racket.
export type Item =
	{ kind: "racket", racketId: RacketId }
	| { kind: "box" }
	| { kind: "shoe", shoeId: Tuning.ShoeId }
	| { kind: "craftRacket", blueprint: CustomRacket.Blueprint }
-- tenths: this racket's share in tenths of a percent; every list of odds adds up to exactly 1000.
export type Odd = { id: RacketId, weight: number, tenths: number }
export type Grant = {
	ok: boolean,
	duplicate: boolean,
	alreadyOwned: boolean,
	racket: RacketId?,
	shoe: Tuning.ShoeId?,
	customId: string?,
	profile: Economy.Profile,
}

local RobuxStore = {}

RobuxStore.BOX_WEIGHT = table.freeze({ national = 3, masters = 1 }) :: { [TierId]: number }

-- The Robux rackets in shop order.
function RobuxStore.racketIds(): { RacketId }
	local out: { RacketId } = {}
	for _, id: RacketId in Tuning.RACKET_ORDER do
		if Tuning.RACKETS[id].robux then
			table.insert(out, id)
		end
	end
	return out
end

-- The Robux shoes in shop order.
function RobuxStore.shoeIds(): { Tuning.ShoeId }
	local out: { Tuning.ShoeId } = {}
	for _, id: Tuning.ShoeId in Tuning.SHOE_ORDER do
		if Tuning.SHOES[id].robux then
			table.insert(out, id)
		end
	end
	return out
end

-- Every product the store can sell: the Robux rackets, then the box.
function RobuxStore.catalog(): { Item }
	local out: { Item } = {}
	for _, id: RacketId in RobuxStore.racketIds() do
		table.insert(out, { kind = "racket", racketId = id })
	end
	table.insert(out, { kind = "box" })
	return out
end

function RobuxStore.keyOf(item: Item): string
	if item.kind == "box" then
		return "box"
	elseif item.kind == "shoe" then
		return "shoe:" .. item.shoeId
	elseif item.kind == "craftRacket" then
		return "craftRacket"
	end
	return "racket:" .. item.racketId
end

-- The box odds over the Robux rackets this player does not own yet. Empty when they own them all.
function RobuxStore.odds(owned: Economy.Owned): { Odd }
	local out: { Odd } = {}
	local total = 0
	for _, id: RacketId in RobuxStore.racketIds() do
		if not owned[id] then
			local w = RobuxStore.BOX_WEIGHT[Tuning.RACKETS[id].tier :: TierId] or 0
			if w > 0 then
				total += w
				table.insert(out, { id = id, weight = w, tenths = 0 })
			end
		end
	end
	if total == 0 then
		return out
	end
	-- largest-remainder rounding to 0.1%: floors first, the leftover tenths go to the biggest remainders
	local order: { number } = {}
	local used = 0
	for i, o in out do
		o.tenths = (o.weight * 1000) // total
		used += o.tenths
		order[i] = i
	end
	table.sort(order, function(a: number, b: number): boolean
		local ra, rb = (out[a].weight * 1000) % total, (out[b].weight * 1000) % total
		return if ra ~= rb then ra > rb else a < b
	end)
	for k = 1, 1000 - used do
		out[order[k]].tenths += 1
	end
	return out
end

-- One box pull: rand is in [0, 1). The real weights are used, so the shown odds are the true odds up to rounding.
function RobuxStore.roll(owned: Economy.Owned, rand: number): RacketId?
	local list = RobuxStore.odds(owned)
	local total = 0
	for _, o in list do
		total += o.weight
	end
	local at = math.clamp(rand, 0, 1 - 1e-12) * total
	for _, o in list do
		if at < o.weight then
			return o.id
		end
		at -= o.weight
	end
	return nil
end

-- Grants a paid item and records its PurchaseId. Never mutates p. A PurchaseId seen before changes nothing.
-- A racket or shoe the player already owns is still recorded as paid, with nothing granted.
-- rand is only read for the box.
function RobuxStore.grant(p: Economy.Profile, purchaseId: string, item: Item, rand: number): Grant
	local seen = p.purchases or {}
	if table.find(seen, purchaseId) ~= nil then
		return { ok = true, duplicate = true, alreadyOwned = false, racket = nil, shoe = nil, customId = nil, profile = p }
	end
	local function appendPurchase(): { string }
		local purchases: { string } = table.clone(seen)
		table.insert(purchases, purchaseId)
		while #purchases > Economy.MAX_PURCHASES do
			table.remove(purchases, 1) -- shortcut: a receipt older than 100 purchases could repeat; Roblox retries within minutes
		end
		return purchases
	end
	local function fail(): Grant
		return { ok = false, duplicate = false, alreadyOwned = false, racket = nil, shoe = nil, customId = nil, profile = p }
	end

	if item.kind == "shoe" then
		local shoeDef = Tuning.SHOES[item.shoeId]
		if shoeDef == nil or not shoeDef.robux then
			return fail()
		end
		local ownedShoes: Economy.Owned = if p.ownedShoes then table.clone(p.ownedShoes) else { [Tuning.SHOE_STARTER] = true }
		local alreadyOwned = ownedShoes[item.shoeId] == true
		ownedShoes[item.shoeId] = true
		local shoeLevels: { [string]: number } = if p.shoeLevels then table.clone(p.shoeLevels) else { [Tuning.SHOE_STARTER] = 1 }
		if shoeLevels[item.shoeId] == nil then
			shoeLevels[item.shoeId] = 1
		end
		local out: Economy.Profile = table.clone(p)
		out.ownedShoes, out.shoeLevels, out.purchases = ownedShoes, shoeLevels, appendPurchase()
		if out.equippedShoe == nil then
			out.equippedShoe = Tuning.SHOE_STARTER
		end
		return { ok = true, duplicate = false, alreadyOwned = alreadyOwned, racket = nil, shoe = item.shoeId, customId = nil, profile = out }
	elseif item.kind == "craftRacket" then
		local existing: { [string]: CustomRacket.CustomRacket } = p.customRackets or {}
		local count = 0
		for _ in existing do
			count += 1
		end
		if count >= CustomRacket.MAX_CUSTOM_RACKETS then
			return fail()
		end
		local cid = CustomRacket.nextId(existing)
		local created = CustomRacket.create(cid, item.blueprint)
		if created == nil then
			return fail()
		end
		local customRackets = table.clone(existing)
		customRackets[cid] = created
		local owned: Economy.Owned = table.clone(p.owned)
		owned[cid] = true
		local out: Economy.Profile = table.clone(p)
		out.customRackets, out.owned, out.purchases = customRackets, owned, appendPurchase()
		return { ok = true, duplicate = false, alreadyOwned = false, racket = nil, shoe = nil, customId = cid, profile = out }
	end

	local id: RacketId? = nil
	if item.kind == "racket" then
		if Tuning.RACKETS[item.racketId] == nil or not Tuning.RACKETS[item.racketId].robux then
			return fail()
		end
		id = item.racketId
	else
		id = RobuxStore.roll(p.owned, rand)
	end
	local owned: Economy.Owned = table.clone(p.owned)
	local alreadyOwned = id == nil or owned[id] == true
	if id ~= nil then
		owned[id] = true
	end
	-- a copy of the whole profile: the career, the character, the tournament and the ratings ride along
	local out: Economy.Profile = table.clone(p)
	out.owned, out.purchases = owned, appendPurchase()
	return { ok = true, duplicate = false, alreadyOwned = alreadyOwned, racket = id, shoe = nil, customId = nil, profile = out }
end

return RobuxStore
