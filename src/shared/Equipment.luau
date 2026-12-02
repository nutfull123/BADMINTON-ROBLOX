--!strict
-- Rackets, strings, tension, wear and snap, the bag of three and the shuttle's condition. Pure data and
-- state: every function returns new tables and never mutates its inputs. Randomness comes in as `rng`.
-- Call `hit` once per swing, `endRally` once per rally, `shuttleHit` once per shot.
local CustomRacket = require("./CustomRacket")
local Tuning = require("./EquipmentTuning")
local Types = require("./Types")

export type RacketId = Tuning.RacketId
export type StringId = Tuning.StringId
export type TensionLevel = Tuning.TensionLevel
export type Effects = Tuning.Effects
export type ShoeId = Tuning.ShoeId
export type ShoeEffects = Tuning.ShoeEffects
export type CustomMap = { [string]: CustomRacket.CustomRacket }
export type Quality = "perfect" | "normal" | "weak"
export type HitShot = Types.ShotType | "drive" | "lift"

-- A racket with its string. `loaner` marks the free club racket, which is never saved or sold.
export type Strung = {
	racket: string,
	string: StringId,
	tension: TensionLevel,
	condition: number, -- 100 new .. 0 worn out
	broken: boolean,
	loaner: boolean?,
}
export type Bag = { main: Strung?, spare1: Strung?, spare2: Strung? }
export type HitResult = { strung: Strung, snapped: boolean }
export type Shuttle = { condition: number }

local Equipment = {}

Equipment.REPULSION_BROKEN = Tuning.BROKEN_REPULSION

local function isIntact(s: Strung?): boolean
	return s ~= nil and not s.broken
end

-- ---------- strings and effects ----------

function Equipment.racketDef(id: string, customRackets: CustomMap?): { name: string, maxTension: number, effects: Effects }?
	local r = Tuning.RACKETS[id]
	if r ~= nil then
		return { name = r.name, maxTension = r.maxTension, effects = r.effects }
	end
	if customRackets ~= nil then
		local cr = customRackets[id]
		if cr ~= nil then
			return { name = cr.name, maxTension = cr.maxTension, effects = cr.effects }
		end
	end
	return nil
end

-- nil when the tension is above the racket's max (or an id is unknown).
function Equipment.strung(racket: string, str: StringId, tension: TensionLevel, customRackets: CustomMap?): Strung?
	local r, t = Equipment.racketDef(racket, customRackets), Tuning.TENSIONS[tension]
	if r == nil or t == nil or Tuning.STRINGS[str] == nil or t.lbs > r.maxTension then
		return nil
	end
	return { racket = racket, string = str, tension = tension, condition = Tuning.CONDITION_START, broken = false }
end

-- Racket + string + tension per key, clamped to +-EFFECT_CLAMP points.
function Equipment.effects(s: Strung, customRackets: CustomMap?): Effects
	local def = Equipment.racketDef(s.racket, customRackets)
	local r = if def ~= nil then def.effects else Tuning.RACKETS[Tuning.LOANER.racket].effects
	local st, t = Tuning.STRINGS[s.string].effects, Tuning.TENSIONS[s.tension].effects
	local out = { power = 0, control = 0, sweetSpot = 0, swing = 0, touch = 0 }
	for _, key: string in Tuning.KEYS do
		local sum = (r :: any)[key] + (st :: any)[key] + (t :: any)[key]
		;(out :: any)[key] = math.clamp(sum, -Tuning.EFFECT_CLAMP, Tuning.EFFECT_CLAMP)
	end
	return out
end

-- A point is 2%: effectPct(2) = 0.04. Multiply a base number by 1 + effectPct(points).
function Equipment.effectPct(points: number): number
	return points * Tuning.EFFECT_PCT_PER_POINT / 100
end

-- ---------- shoes ----------

function Equipment.shoeEffects(shoeId: ShoeId?, level: number?): ShoeEffects
	if shoeId == nil or Tuning.SHOES[shoeId] == nil then
		return table.freeze({ speed = 0, recovery = 0, stamina = 0, grip = 0 })
	end
	return Tuning.shoeEffectsAt(shoeId, level or 1)
end

function Equipment.shoeGear(shoeId: ShoeId?, level: number?): { moveSpeed: number, shoeRecovery: number, shoeStamina: number, shoeGrip: number }
	local e = Equipment.shoeEffects(shoeId, level)
	return {
		moveSpeed = Equipment.effectPct(e.speed),
		shoeRecovery = Equipment.effectPct(e.recovery),
		shoeStamina = Equipment.effectPct(e.stamina),
		shoeGrip = Equipment.effectPct(e.grip),
	}
end

-- Repulsion multiplier: 1 on an intact string, 0.4 on a broken one (until the rally ends).
function Equipment.repulsion(s: Strung): number
	return if s.broken then Tuning.BROKEN_REPULSION else 1
end

-- Tension in lbs now: the set tension minus up to 1.5 lbs as the condition drops.
function Equipment.currentTension(s: Strung): number
	local lost = 1 - s.condition / Tuning.CONDITION_START
	return Tuning.TENSIONS[s.tension].lbs - Tuning.TENSION_DRIFT_LBS * lost
end

-- ---------- wear and snap ----------

function Equipment.wearFor(s: Strung, shot: HitShot, charge: number, quality: Quality): number
	local shotMult = if shot == "smash"
		then Tuning.SMASH_BASE_WEAR + Tuning.SMASH_CHARGE_WEAR * charge
		else Tuning.SHOT_WEAR[shot] or 1
	return Tuning.STRINGS[s.string].baseWear * Tuning.TENSIONS[s.tension].wearMult * shotMult * Tuning.QUALITY_WEAR[quality]
end

-- Chance this hit snaps the string, from the condition before the hit.
-- Spec §7: only mishits (weak quality) can snap a string; safeAbove defaults to SNAP_SAFE_ABOVE (25),
-- raised to 40 when a player mishit 3 times within 10 s.
function Equipment.snapChance(s: Strung, _shot: HitShot, _charge: number, quality: Quality, safeAbove: number?): number
	local c = s.condition
	local floor = safeAbove or Tuning.SNAP_SAFE_ABOVE
	if c > floor then
		return 0
	end
	if c <= 0 then
		return 1
	end
	if quality ~= "weak" then
		return 0
	end
	-- 0 at condition `floor` rising linearly to SNAP_MAX_CHANCE at condition 1
	local denom = math.max(1, floor - 1)
	local t = math.min((floor - c) / denom, 1)
	return Tuning.SNAP_MAX_CHANCE * t
end

-- One swing: the string may snap (rolled before the wear), then loses condition. A broken string stays
-- as it is. `charge` is 0..1 (only smashes use it).
function Equipment.hit(s: Strung, shot: HitShot, charge: number, quality: Quality, rng: () -> number, safeAbove: number?): HitResult
	if s.broken then
		return { strung = table.clone(s), snapped = false }
	end
	local snapped = rng() < Equipment.snapChance(s, shot, charge, quality, safeAbove)
	local out = table.clone(s)
	out.condition = math.max(0, s.condition - Equipment.wearFor(s, shot, charge, quality))
	out.broken = snapped
	return { strung = out, snapped = snapped }
end

-- ---------- the bag ----------

local function loaner(): Strung
	local s = Equipment.strung(Tuning.LOANER.racket, Tuning.LOANER.string, Tuning.LOANER.tension)
	assert(s, "loaner is valid")
	s.loaner = true
	return s
end

-- After a rally: an intact main stays; otherwise the first intact spare (spare1, then spare2) swaps in and
-- the broken main takes its slot; with none left, a free loaner comes in as main.
function Equipment.endRally(bag: Bag): Bag
	local out: Bag = table.clone(bag)
	if isIntact(out.main) then
		return out
	end
	local old = out.main
	local from: "spare1" | "spare2"? = if isIntact(out.spare1) then "spare1" elseif isIntact(out.spare2) then "spare2" else nil
	if from == nil then
		out.main = loaner()
		return out
	end
	out.main = out[from]
	-- a loaner that broke is dropped, not kept in the bag
	out[from] = if old ~= nil and old.loaner then nil else old
	return out
end

-- The bag as it should be saved: no loaner.
function Equipment.forSave(bag: Bag): Bag
	local out: Bag = table.clone(bag)
	local slots: { "main" | "spare1" | "spare2" } = { "main", "spare1", "spare2" }
	for _, slot in slots do
		local s = out[slot]
		if s ~= nil and s.loaner then
			out[slot] = nil
		end
	end
	return out
end

-- ---------- the shuttle ----------

function Equipment.newShuttle(): Shuttle
	return { condition = Tuning.CONDITION_START }
end

function Equipment.shuttleHit(sh: Shuttle, quality: Quality): Shuttle
	return { condition = math.max(0, sh.condition - Tuning.SHUTTLE_COST[quality]) }
end

-- Multiplier on the shuttle's drag: 1.0 new, rising linearly to 1.15 at condition 0.
function Equipment.shuttleDrag(sh: Shuttle): number
	return 1 + (Tuning.SHUTTLE_DRAG_MAX - 1) * (1 - sh.condition / Tuning.CONDITION_START)
end

-- 0 (new) to 1 (worn out); R1e-b turns it into extra shot spread.
function Equipment.shuttleWobble(sh: Shuttle): number
	return 1 - sh.condition / Tuning.CONDITION_START
end

-- A bot asks for a new shuttle between points once it is below 40.
function Equipment.botWantsNewShuttle(sh: Shuttle): boolean
	return sh.condition < Tuning.BOT_NEW_SHUTTLE_BELOW
end

return Equipment
