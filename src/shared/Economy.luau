--!strict
-- Coins, rewards, prices and racket unlocks. Coins are a plain number, owned rackets a plain set; every
-- function returns new values and never mutates its inputs. No saving here (R4).
local Career = require("./Career")
local CareerTuning = require("./CareerTuning")
local CustomRacket = require("./CustomRacket")
local Equipment = require("./Equipment")
local Looks = require("./Looks")
local Ranking = require("./Ranking")
local Tuning = require("./EquipmentTuning")
local Sim = require("./Sim")
local Types = require("./Types")

type TierId = Types.TierId
type RacketId = Tuning.RacketId
type StringId = Tuning.StringId
type TensionLevel = Tuning.TensionLevel

export type Owned = { [string]: boolean }
export type Placement = "champion" | "finalist" | "out"
export type RacketPurchase = { ok: boolean, coins: number, owned: Owned, reason: string? }
export type Slot = "main" | "spare1" | "spare2"
-- The career character: stats within 20 + earnedPoints (earned in career matches, capped at 20); gender and body never change.
export type Character = { name: string, stats: Types.Stats, earnedPoints: number }
-- purchases: recent Robux PurchaseIds already granted (bounded, see RobuxStore), so a repeated receipt never grants twice
-- character / career / tournament: the career (CareerFlow); a save from before it has none of them, newProfile gives career
export type Profile = {
	coins: number,
	owned: Owned,
	bag: Equipment.Bag,
	purchases: { string },
	character: Character?,
	career: Types.CareerProgress?,
	tournament: Types.Tournament?, -- the tournament being played; the career's own `current` stays nil
	ratings: Ranking.Board?, -- ranked ratings per mode (K2); a save from before ranked play has none
	settings: { aimMode: AimMode? }?, -- the player's choices (only the aim mode so far); nil = the defaults
	ownedShoes: Owned?,
	equippedShoe: Tuning.ShoeId?,
	shoeLevels: { [string]: number }?,
	ownedKits: Owned?,
	equippedKit: string?,
	ownedSocks: Owned?,
	equippedSocks: string?,
	academyStars: { [string]: number }?,
	customRackets: { [string]: CustomRacket.CustomRacket }?,
	pendingCraft: CustomRacket.Blueprint?,
}
export type AimMode = "shoulder" | "cursor"
export type Action = { ok: boolean, reason: string?, profile: Profile }
export type Restring = { ok: boolean, coins: number, strung: Equipment.Strung, reason: string? }

local Economy = {}

-- The three free starters; the loaner Courtline is never owned.
function Economy.startingOwned(): Owned
	local owned: Owned = {}
	for _, id: RacketId in Tuning.STARTERS do
		owned[id] = true
	end
	return owned
end

-- Coins for one finished match, any mode.
function Economy.matchReward(won: boolean): number
	return if won then Tuning.WIN_COINS else Tuning.LOSS_COINS
end

-- Career bonus: the champion gets the tier's full bonus, the losing finalist half.
function Economy.placementBonus(tier: TierId, placement: Placement): number
	local full = Tuning.CHAMPION_COINS[tier]
	if placement == "champion" then
		return full
	end
	return if placement == "finalist" then full * Tuning.FINALIST_FRACTION else 0
end

function Economy.award(coins: number, amount: number): number
	return math.max(0, coins + math.max(0, amount))
end

-- Winning a tier's tournament unlocks its rackets (already owned ones stay as they are).
function Economy.unlock(owned: Owned, tier: TierId): Owned
	local out: Owned = table.clone(owned)
	for _, id: RacketId in Tuning.UNLOCKS[tier] do
		out[id] = true
	end
	return out
end

function Economy.racketPrice(id: RacketId): number?
	return Tuning.RACKETS[id].price
end

function Economy.buyRacket(coins: number, owned: Owned, id: RacketId): RacketPurchase
	local price = Economy.racketPrice(id)
	local r = Tuning.RACKETS[id]
	local reason: string? = if owned[id] then "already owned"
		elseif r.robux then "win its tournament or get it with Robux"
		elseif price == nil or r.premium then "not for sale"
		elseif coins < price then "not enough coins"
		else nil
	if reason ~= nil or price == nil then
		return { ok = false, coins = coins, owned = table.clone(owned), reason = reason }
	end
	local out: Owned = table.clone(owned)
	out[id] = true
	return { ok = true, coins = coins - price, owned = out, reason = nil }
end

-- Fresh string (condition 100, not broken) in the same racket; refused when poor or above the racket's max.
function Economy.restringStrung(coins: number, s: Equipment.Strung, str: StringId, tension: TensionLevel, customRackets: Equipment.CustomMap?): Restring
	local fresh = Equipment.strung(s.racket, str, tension, customRackets)
	local cost = Tuning.STRINGS[str].restringCost
	local reason: string? = if s.loaner then "loaner cannot be restrung"
		elseif fresh == nil then "tension above racket max"
		elseif coins < cost then "not enough coins"
		else nil
	if reason ~= nil or fresh == nil then
		return { ok = false, coins = coins, strung = table.clone(s), reason = reason }
	end
	return { ok = true, coins = coins - cost, strung = fresh, reason = nil }
end

-- ---------- the player's profile (coins + owned rackets + bag) and its shop actions ----------
-- Each action returns { ok, reason?, profile }; on a refusal the profile is the input unchanged. Inputs are
-- never mutated. Used by the server (Shop) and, later, saved by R4.

local SLOTS: { Slot } = { "main", "spare1", "spare2" }

local function isSlot(x: any): boolean
	return x == "main" or x == "spare1" or x == "spare2"
end

-- Fresh Allcourt 68 at medium, the default string for a racket that comes out of the shop.
local function fresh(racket: string, customRackets: Equipment.CustomMap?): Equipment.Strung
	local s = Equipment.strung(racket, "allcourt68", "medium", customRackets)
	assert(s, "medium Allcourt 68 fits every racket")
	return s
end

function Economy.newProfile(): Profile
	return {
		coins = Tuning.STARTING_COINS,
		owned = Economy.startingOwned(),
		bag = { main = fresh("starterAttack"), spare1 = fresh("starterControl"), spare2 = fresh("starterSpeed") },
		purchases = {},
		career = Career.newCareer(),
		ratings = Ranking.newBoard(),
		ownedShoes = { [Tuning.SHOE_STARTER] = true } :: Owned,
		equippedShoe = Tuning.SHOE_STARTER,
		shoeLevels = { [Tuning.SHOE_STARTER] = 1 } :: { [string]: number },
		ownedKits = { [Looks.KIT_STARTER] = true } :: Owned,
		equippedKit = Looks.KIT_STARTER,
		ownedSocks = { [Looks.SOCKS_STARTER] = true } :: Owned,
		equippedSocks = Looks.SOCKS_STARTER,
		academyStars = {},
		customRackets = {},
	}
end

local function refuse(p: Profile, reason: string): Action
	return { ok = false, reason = reason, profile = p }
end

-- a copy of p with some fields replaced (the career fields ride along)
local function with(p: Profile, coins: number, owned: Owned, bag: Equipment.Bag): Profile
	local out = table.clone(p)
	out.coins, out.owned, out.bag = coins, owned, bag
	return out
end

local function withBag(p: Profile, bag: Equipment.Bag, coins: number?): Action
	return { ok = true, reason = nil, profile = with(p, coins or p.coins, p.owned, bag) }
end

function Economy.buy(p: Profile, id: RacketId): Action
	if Tuning.RACKETS[id] == nil then
		return refuse(p, "unknown racket")
	end
	local r = Economy.buyRacket(p.coins, p.owned, id)
	if not r.ok then
		return refuse(p, r.reason or "refused")
	end
	return { ok = true, reason = nil, profile = with(p, r.coins, r.owned, p.bag) }
end

-- Puts an owned racket in a slot. One already in the bag swaps places and keeps its string; a new one comes
-- in strung fresh at medium with Allcourt 68 (the racket it replaces leaves the bag with its string).
function Economy.equip(p: Profile, id: string, slot: Slot): Action
	if Equipment.racketDef(id, p.customRackets) == nil or not isSlot(slot) then
		return refuse(p, "unknown racket or slot")
	end
	if not p.owned[id] then
		return refuse(p, "not owned")
	end
	local bag: Equipment.Bag = table.clone(p.bag)
	local from: Slot? = nil
	for _, s: Slot in SLOTS do
		local x = bag[s]
		if x ~= nil and x.racket == id then
			from = s
		end
	end
	if from == slot then
		return withBag(p, bag)
	end
	if from ~= nil then
		bag[from], bag[slot] = bag[slot], bag[from]
	else
		bag[slot] = fresh(id, p.customRackets)
	end
	return withBag(p, bag)
end

function Economy.restring(p: Profile, slot: Slot, str: StringId, tension: TensionLevel): Action
	if not isSlot(slot) or Tuning.STRINGS[str] == nil or Tuning.TENSIONS[tension] == nil then
		return refuse(p, "unknown slot, string or tension")
	end
	local s = p.bag[slot]
	if s == nil then
		return refuse(p, "empty slot")
	end
	local r = Economy.restringStrung(p.coins, s, str, tension, p.customRackets)
	if not r.ok then
		return refuse(p, r.reason or "refused")
	end
	local bag: Equipment.Bag = table.clone(p.bag)
	bag[slot] = r.strung
	return withBag(p, bag, r.coins)
end

-- ---------- shoes ----------

local function ownedShoesOrDefault(p: Profile): Owned
	return p.ownedShoes or ({ [Tuning.SHOE_STARTER] = true } :: Owned)
end

local function shoeLevelsOrDefault(p: Profile): { [string]: number }
	return p.shoeLevels or ({ [Tuning.SHOE_STARTER] = 1 } :: { [string]: number })
end

function Economy.buyShoe(p: Profile, id: Tuning.ShoeId): Action
	local shoe = Tuning.SHOES[id]
	if shoe == nil then
		return refuse(p, "unknown shoe")
	end
	local ownedShoes = ownedShoesOrDefault(p)
	if ownedShoes[id] then
		return refuse(p, "already owned")
	end
	if shoe.robux then
		return refuse(p, "get it with Robux")
	end
	if shoe.price == nil then
		return refuse(p, "not for sale")
	end
	if p.coins < shoe.price then
		return refuse(p, "not enough coins")
	end
	local nextOwned = table.clone(ownedShoes)
	nextOwned[id] = true
	local nextLevels = table.clone(shoeLevelsOrDefault(p))
	nextLevels[id] = 1
	local out = table.clone(p)
	out.coins = p.coins - shoe.price
	out.ownedShoes = nextOwned
	out.shoeLevels = nextLevels
	if out.equippedShoe == nil then
		out.equippedShoe = Tuning.SHOE_STARTER
	end
	return { ok = true, reason = nil, profile = out }
end

function Economy.upgradeShoe(p: Profile, id: Tuning.ShoeId): Action
	if Tuning.SHOES[id] == nil then
		return refuse(p, "unknown shoe")
	end
	local ownedShoes = ownedShoesOrDefault(p)
	if not ownedShoes[id] then
		return refuse(p, "not owned")
	end
	local levels = shoeLevelsOrDefault(p)
	local lv = levels[id] or 1
	if lv >= Tuning.SHOE_MAX_LEVEL then
		return refuse(p, "max level")
	end
	local cost = Tuning.SHOE_UPGRADE_COSTS[lv]
	if cost == nil then
		return refuse(p, "max level")
	end
	if p.coins < cost then
		return refuse(p, "not enough coins")
	end
	local nextLevels = table.clone(levels)
	nextLevels[id] = lv + 1
	local out = table.clone(p)
	out.coins = p.coins - cost
	out.shoeLevels = nextLevels
	if out.ownedShoes == nil then
		out.ownedShoes = table.clone(ownedShoes)
	end
	if out.equippedShoe == nil then
		out.equippedShoe = Tuning.SHOE_STARTER
	end
	return { ok = true, reason = nil, profile = out }
end

function Economy.equipShoe(p: Profile, id: Tuning.ShoeId): Action
	if Tuning.SHOES[id] == nil then
		return refuse(p, "unknown shoe")
	end
	local ownedShoes = ownedShoesOrDefault(p)
	if not ownedShoes[id] then
		return refuse(p, "not owned")
	end
	local out = table.clone(p)
	out.equippedShoe = id
	if out.ownedShoes == nil then
		out.ownedShoes = table.clone(ownedShoes)
	end
	if out.shoeLevels == nil then
		out.shoeLevels = { [Tuning.SHOE_STARTER] = 1 } :: { [string]: number }
	end
	return { ok = true, reason = nil, profile = out }
end

-- ---------- kits and socks (looks only) ----------

local function ownedKitsClean(p: Profile): Owned
	local out: Owned = { [Looks.KIT_STARTER] = true }
	if type(p.ownedKits) == "table" then
		for id, v in p.ownedKits do
			if type(id) == "string" and v == true and Looks.KITS[id] ~= nil then
				out[id] = true
			end
		end
	end
	return out
end

local function ownedSocksClean(p: Profile): Owned
	local out: Owned = { [Looks.SOCKS_STARTER] = true }
	if type(p.ownedSocks) == "table" then
		for id, v in p.ownedSocks do
			if type(id) == "string" and v == true and Looks.SOCKS[id] ~= nil then
				out[id] = true
			end
		end
	end
	return out
end

function Economy.buyKit(p: Profile, id: string): Action
	local kit = Looks.KITS[id]
	if kit == nil then
		return refuse(p, "unknown kit")
	end
	local ownedKits = ownedKitsClean(p)
	if ownedKits[id] then
		return refuse(p, "already owned")
	end
	if kit.price == nil then
		return refuse(p, if kit.academyLevel ~= nil then "earned in the academy" else "not for sale")
	end
	if p.coins < kit.price then
		return refuse(p, "not enough coins")
	end
	ownedKits[id] = true
	local out = table.clone(p)
	out.coins = p.coins - kit.price
	out.ownedKits = ownedKits
	if type(out.equippedKit) ~= "string" or not ownedKits[out.equippedKit] then
		out.equippedKit = Looks.KIT_STARTER
	end
	return { ok = true, reason = nil, profile = out }
end

function Economy.equipKit(p: Profile, id: string): Action
	if Looks.KITS[id] == nil then
		return refuse(p, "unknown kit")
	end
	local ownedKits = ownedKitsClean(p)
	if not ownedKits[id] then
		return refuse(p, "not owned")
	end
	local out = table.clone(p)
	out.ownedKits = ownedKits
	out.equippedKit = id
	return { ok = true, reason = nil, profile = out }
end

function Economy.buySocks(p: Profile, id: string): Action
	local s = Looks.SOCKS[id]
	if s == nil then
		return refuse(p, "unknown socks")
	end
	local ownedSocks = ownedSocksClean(p)
	if ownedSocks[id] then
		return refuse(p, "already owned")
	end
	if s.price == nil then
		return refuse(p, "not for sale")
	end
	if p.coins < s.price then
		return refuse(p, "not enough coins")
	end
	ownedSocks[id] = true
	local out = table.clone(p)
	out.coins = p.coins - s.price
	out.ownedSocks = ownedSocks
	if type(out.equippedSocks) ~= "string" or not ownedSocks[out.equippedSocks] then
		out.equippedSocks = Looks.SOCKS_STARTER
	end
	return { ok = true, reason = nil, profile = out }
end

function Economy.equipSocks(p: Profile, id: string): Action
	if Looks.SOCKS[id] == nil then
		return refuse(p, "unknown socks")
	end
	local ownedSocks = ownedSocksClean(p)
	if not ownedSocks[id] then
		return refuse(p, "not owned")
	end
	local out = table.clone(p)
	out.ownedSocks = ownedSocks
	out.equippedSocks = id
	return { ok = true, reason = nil, profile = out }
end

-- Stat budget of a career character: 20 new points plus what its career earned (cap 20).
function Economy.characterBudget(c: Character): number
	return Sim.STAT_BUDGET + math.min(CareerTuning.MAX_EARNED_POINTS, math.max(0, c.earnedPoints))
end

local function isInt(x: any): boolean
	return type(x) == "number" and x == x and x % 1 == 0 and x >= 0 and x <= 10
end

-- A saved or submitted character: a short name, whole-number stats inside the budget, earned points in range.
function Economy.validCharacter(x: any): boolean
	if type(x) ~= "table" or type(x.name) ~= "string" or type(x.stats) ~= "table" or type(x.earnedPoints) ~= "number" then
		return false
	end
	local len = utf8.len(x.name)
	local e = x.earnedPoints
	if len == nil or len < 1 or len > 40 or not (e >= 0 and e <= CareerTuning.MAX_EARNED_POINTS) then
		return false
	end
	local s = x.stats
	if type(s.gender) ~= "string" or type(s.body) ~= "string" then
		return false
	end
	for _, k in { "speed", "power", "recovery", "stamina" } do
		if not isInt(s[k]) then
			return false
		end
	end
	return Sim.validateStats(s, Economy.characterBudget(x)) == nil
end

Economy.MAX_PURCHASES = 100 -- the profile keeps only this many recent PurchaseIds

local function isCount(x: any): boolean
	return type(x) == "number" and x == x and x >= 0 and x % 1 == 0 and x < 2 ^ 53
end

-- Shape and range check of a table (a save, or anything from outside): no unknown keys, every id known,
-- bag rackets owned and strung within their max tension, no loaner (it is never saved).
function Economy.validProfile(x: any): boolean
	if type(x) ~= "table" or not isCount(x.coins) or type(x.owned) ~= "table" or type(x.bag) ~= "table" then
		return false
	end
	-- a save from before the Robux store has no list yet (ProfileStore fills it in); when present it is a short list of strings
	local pur = x.purchases
	if pur ~= nil then
		if type(pur) ~= "table" or #pur > Economy.MAX_PURCHASES then
			return false
		end
		local n = 0
		for k, v in pur do
			n += 1
			if type(k) ~= "number" or type(v) ~= "string" or #v > 64 then
				return false
			end
		end
		if n ~= #pur then
			return false
		end
	end
	-- custom rackets: a save from before custom crafting has none
	local custom = x.customRackets
	if custom ~= nil then
		if type(custom) ~= "table" then
			return false
		end
		local count = 0
		for id, cr in custom do
			count += 1
			if
				count > CustomRacket.MAX_CUSTOM_RACKETS
				or type(id) ~= "string"
				or not CustomRacket.isCustomId(id)
				or not CustomRacket.valid(cr)
				or cr.id ~= id
			then
				return false
			end
		end
	end
	for id, v in x.owned do
		local isStd = Tuning.RACKETS[id] ~= nil and id ~= Tuning.LOANER.racket
		local isCustom = custom ~= nil and custom[id] ~= nil
		if type(id) ~= "string" or v ~= true or (not isStd and not isCustom) then
			return false
		end
	end
	for k, s in x.bag do
		if not isSlot(k) or type(s) ~= "table" then
			return false
		end
		local c = s.condition
		if
			x.owned[s.racket] ~= true
			or type(s.string) ~= "string"
			or type(s.tension) ~= "string"
			or Equipment.strung(s.racket, s.string :: any, s.tension :: any, custom) == nil
			or type(c) ~= "number"
			or not (c >= 0 and c <= Tuning.CONDITION_START)
			or type(s.broken) ~= "boolean"
			or s.loaner ~= nil
		then
			return false
		end
	end
	-- shoes: a save from before shoes has none of them
	if x.ownedShoes ~= nil then
		if type(x.ownedShoes) ~= "table" then
			return false
		end
		for id, v in x.ownedShoes do
			if type(id) ~= "string" or Tuning.SHOES[id] == nil or v ~= true then
				return false
			end
		end
	end
	if x.equippedShoe ~= nil then
		if type(x.equippedShoe) ~= "string" or Tuning.SHOES[x.equippedShoe] == nil then
			return false
		end
		if x.ownedShoes ~= nil then
			if x.ownedShoes[x.equippedShoe] ~= true then
				return false
			end
		elseif x.equippedShoe ~= Tuning.SHOE_STARTER then
			return false
		end
	end
	if x.shoeLevels ~= nil then
		if type(x.shoeLevels) ~= "table" then
			return false
		end
		for id, lv in x.shoeLevels do
			if
				type(id) ~= "string"
				or Tuning.SHOES[id] == nil
				or type(lv) ~= "number"
				or lv ~= lv
				or lv % 1 ~= 0
				or lv < 1
				or lv > Tuning.SHOE_MAX_LEVEL
			then
				return false
			end
			if x.ownedShoes ~= nil then
				if x.ownedShoes[id] ~= true then
					return false
				end
			elseif id ~= Tuning.SHOE_STARTER then
				return false
			end
		end
	end
	-- kits, socks, academy stars: lenient on load (unknown ids are ignored so a profile is never reset for them);
	-- validSave checks known ids and shapes strictly (Gear spec §8).
	if x.ownedKits ~= nil and type(x.ownedKits) ~= "table" then
		return false
	end
	if x.equippedKit ~= nil and type(x.equippedKit) ~= "string" then
		return false
	end
	if x.ownedSocks ~= nil and type(x.ownedSocks) ~= "table" then
		return false
	end
	if x.equippedSocks ~= nil and type(x.equippedSocks) ~= "string" then
		return false
	end
	if x.academyStars ~= nil and type(x.academyStars) ~= "table" then
		return false
	end
	-- ranked ratings: a save from before ranked play has none
	if x.ratings ~= nil then
		if type(x.ratings) ~= "table" or not Ranking.validRating(x.ratings["1v1"]) or not Ranking.validRating(x.ratings["2v2"]) then
			return false
		end
	end
	-- settings: loading only needs a table (an odd value must never reset a whole save); validSave checks the values
	if x.settings ~= nil and type(x.settings) ~= "table" then
		return false
	end
	-- a waiting craft: loading only needs a table (stricter blueprint rules later must never reset a whole save);
	-- validSave checks the blueprint, and the store validates it again before using it
	if x.pendingCraft ~= nil and type(x.pendingCraft) ~= "table" then
		return false
	end
	-- the career fields: a save from before the career has none of them
	if x.character ~= nil and not Economy.validCharacter(x.character) then
		return false
	end
	local unlocked = 1
	if x.career ~= nil then
		local c = Career.parseCareer(x.career)
		if c == nil then
			return false
		end
		unlocked = c.unlocked
	end
	if x.tournament ~= nil then -- needs a character, and a tier the career has unlocked
		if x.character == nil or Career.parseCareer({ unlocked = unlocked, best = {}, current = x.tournament }) == nil then
			return false
		end
	end
	return true
end


-- The top-level keys of a Profile (keep in step with the type above).
local PROFILE_KEYS: { [string]: true } = {
	coins = true,
	owned = true,
	bag = true,
	purchases = true,
	character = true,
	career = true,
	tournament = true,
	ratings = true,
	ownedShoes = true,
	equippedShoe = true,
	shoeLevels = true,
	ownedKits = true,
	equippedKit = true,
	ownedSocks = true,
	equippedSocks = true,
	academyStars = true,
	customRackets = true,
	pendingCraft = true,
	settings = true,
}
local AIM_MODES: { [string]: true } = { shoulder = true, cursor = true }

local function validSettings(s: any): boolean
	if s == nil then
		return true
	end
	if type(s) ~= "table" then
		return false
	end
	for k, v in s do
		if k ~= "aimMode" or not AIM_MODES[v] then
			return false
		end
	end
	return true
end

local function validLooksAndAcademy(x: any): boolean
	if x.ownedKits ~= nil then
		if type(x.ownedKits) ~= "table" then
			return false
		end
		for id, v in x.ownedKits do
			if type(id) ~= "string" or Looks.KITS[id] == nil or v ~= true then
				return false
			end
		end
	end
	if x.equippedKit ~= nil then
		if type(x.equippedKit) ~= "string" or Looks.KITS[x.equippedKit] == nil then
			return false
		end
		if x.equippedKit ~= Looks.KIT_STARTER then
			if x.ownedKits == nil or x.ownedKits[x.equippedKit] ~= true then
				return false
			end
		end
	end
	if x.ownedSocks ~= nil then
		if type(x.ownedSocks) ~= "table" then
			return false
		end
		for id, v in x.ownedSocks do
			if type(id) ~= "string" or Looks.SOCKS[id] == nil or v ~= true then
				return false
			end
		end
	end
	if x.equippedSocks ~= nil then
		if type(x.equippedSocks) ~= "string" or Looks.SOCKS[x.equippedSocks] == nil then
			return false
		end
		if x.equippedSocks ~= Looks.SOCKS_STARTER then
			if x.ownedSocks == nil or x.ownedSocks[x.equippedSocks] ~= true then
				return false
			end
		end
	end
	if x.academyStars ~= nil then
		if type(x.academyStars) ~= "table" then
			return false
		end
		for id, stars in x.academyStars do
			if
				type(id) ~= "string"
				or #id == 0
				or type(stars) ~= "number"
				or stars ~= stars
				or stars % 1 ~= 0
				or stars < 0
				or stars > 3
			then
				return false
			end
		end
	end
	return true
end

local KNOWN_LESSONS: { [string]: true } = {}

-- Strips unknown kit, socks, and lesson ids after a lenient load so subsequent saves pass validSave (Gear spec §8).
function Economy.cleanLoaded(p: Profile): Profile
	local out = table.clone(p)
	local kits = ownedKitsClean(p)
	out.ownedKits = kits
	out.equippedKit = if type(p.equippedKit) == "string" and kits[p.equippedKit] then p.equippedKit else Looks.KIT_STARTER

	local socks = ownedSocksClean(p)
	out.ownedSocks = socks
	out.equippedSocks = if type(p.equippedSocks) == "string" and socks[p.equippedSocks]
		then p.equippedSocks
		else Looks.SOCKS_STARTER

	local starsOut: { [string]: number } = {}
	if type(p.academyStars) == "table" then
		for id, stars in p.academyStars do
			if
				type(id) == "string"
				and KNOWN_LESSONS[id]
				and type(stars) == "number"
				and stars == stars
				and stars % 1 == 0
				and stars >= 1
				and stars <= 3
			then
				starsOut[id] = stars
			end
		end
	end
	out.academyStars = starsOut
	return out
end

-- Checks a profile the server is about to save: valid, and no key outside the Profile type (only a code bug adds
-- one). Loading uses validProfile alone, so a field added later can never get an old save reset.
function Economy.validSave(x: any): boolean
	if not Economy.validProfile(x) or not validSettings(x.settings) or not validLooksAndAcademy(x) then
		return false
	end
	if x.pendingCraft ~= nil and not CustomRacket.validateBlueprint(x.pendingCraft) then
		return false
	end
	for k in x do
		if PROFILE_KEYS[k] == nil then
			return false
		end
	end
	return true
end


-- The aim mode the match controls start in (ControlState): "shoulder" or "cursor".
function Economy.setAimMode(p: Profile, mode: any): Action
	if type(mode) ~= "string" or not AIM_MODES[mode] then
		return refuse(p, "unknown aim mode")
	end
	local out = table.clone(p)
	out.settings = { aimMode = mode :: AimMode }
	return { ok = true, reason = nil, profile = out }
end

return Economy
