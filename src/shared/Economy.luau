--!strict
-- Coins, rewards, prices and racket unlocks. Coins are a plain number, owned rackets a plain set; every
-- function returns new values and never mutates its inputs. No saving here (R4).
local Equipment = require("./Equipment")
local Tuning = require("./EquipmentTuning")
local Types = require("./Types")

type TierId = Types.TierId
type RacketId = Tuning.RacketId
type StringId = Tuning.StringId
type TensionLevel = Tuning.TensionLevel

export type Owned = { [string]: boolean }
export type Placement = "champion" | "finalist" | "out"
export type Purchase = { ok: boolean, coins: number, reason: string? }
export type RacketPurchase = { ok: boolean, coins: number, owned: Owned, reason: string? }
export type Restring = { ok: boolean, coins: number, strung: Equipment.Strung, reason: string? }

local Economy = {}

function Economy.startingOwned(): Owned
	return { courtline = true }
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
	local reason: string? = if price == nil or Tuning.RACKETS[id].premium
		then "not for sale"
		elseif owned[id] then "already owned"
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
function Economy.restring(coins: number, s: Equipment.Strung, str: StringId, tension: TensionLevel): Restring
	local fresh = Equipment.strung(s.racket, str, tension)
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

return Economy
