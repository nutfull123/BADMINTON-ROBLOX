--!strict
-- Every equipment and coin number lives here (rackets, strings, tension, wear, snap, shuttle, coins).
-- An effect is in points; one point = 2% (EFFECT_PCT_PER_POINT). Sources: .coord/research/racket-specs.md and
-- strings.md (section 5 and 6), docs/design.md "Equipment" and "Robux".
local Types = require("./Types")

export type TierId = Types.TierId
export type RacketId =
	"courtline"
	| "starterAttack"
	| "starterControl"
	| "starterSpeed"
	| "firstRally"
	| "easyBreeze"
	| "rookieGlide"
	| "tidecaller"
	| "keelBalance"
	| "steadyAnchor"
	| "swiftwingPro"
	| "gustRunner"
	| "razorDraft"
	| "skyfallBreaker"
	| "emberFang"
	| "ironCrest"
export type StringId = "ironweave70" | "allcourt68" | "steelcore68" | "snapline65" | "silkweave63" | "gripduo6761"
export type TensionLevel = "low" | "medium" | "high"
-- power: smash and clear speed; control: smaller shot spread; sweetSpot: forgiveness for imperfect hits;
-- swing: racket recovery between hits; touch: net and drop accuracy.
export type Effects = { power: number, control: number, sweetSpot: number, swing: number, touch: number }
export type WeightClass = "3U" | "4U" | "5U"
export type Balance = "headHeavy" | "even" | "headLight"
export type Flex = "extraStiff" | "stiff" | "medium" | "flexible"
export type Profile = "box" | "hybrid" | "aero" | "compactAero"
-- A frame's physical spec: the effects and the 3D model are both derived from it.
export type RacketSpec = { weightClass: WeightClass, balance: Balance, flex: Flex, shaftMm: number, profile: Profile, maxTension: number }
export type Racket = {
	id: RacketId,
	name: string,
	role: string, -- one line for the shop
	tier: TierId?, -- the tournament that unlocks it; nil for the starter
	spec: RacketSpec,
	maxTension: number, -- lbs (spec.maxTension); a tension above this is refused
	effects: Effects, -- always effectsFromSpec(spec)
	price: number?, -- coins; nil when it cannot be bought with coins
	robux: boolean, -- only from winning its tier's tournament, or later with Robux (R4): never for coins
	premium: boolean, -- later paid-only rackets; none exist yet
}
export type StringSpec = { id: StringId, name: string, gauge: number, baseWear: number, restringCost: number, effects: Effects }
export type Tension = { lbs: number, wearMult: number, effects: Effects }
export type ShoeId = "courtBasic" | "strideClub" | "gripDash" | "aeroStep" | "phantomCourtPro" | "voltGlidePro"
export type ShoeEffects = { speed: number, recovery: number, stamina: number, grip: number }
export type Shoe = { id: ShoeId, name: string, role: string, baseEffects: ShoeEffects, perLevel: ShoeEffects, price: number?, robux: boolean }

local function fx(power: number, control: number, sweetSpot: number, swing: number, touch: number): Effects
	return table.freeze({ power = power, control = control, sweetSpot = sweetSpot, swing = swing, touch = touch })
end

local function sfx(speed: number, recovery: number, stamina: number, grip: number): ShoeEffects
	return table.freeze({ speed = speed, recovery = recovery, stamina = stamina, grip = grip })
end

local K = {
	SHOE_STARTER = "courtBasic" :: ShoeId,
}

K.EFFECT_PCT_PER_POINT = 2
K.EFFECT_CLAMP = 4 -- total points per key, racket + string + tension: +-4 points (+-8%)
K.KEYS = table.freeze({ "power", "control", "sweetSpot", "swing", "touch" })

-- ---------- rackets: spec -> effects (.coord/research/racket-specs.md, "Spec to game stat") ----------
-- Baseline frame is 4U, even balance, medium flex, 6.8 mm shaft, hybrid profile = all zero. Each spec part adds
-- its row, the sum is rounded half away from zero and clamped to +-SPEC_CLAMP so strings and tension keep headroom.
K.SPEC_CLAMP = 3
local WEIGHT_FX: { [WeightClass]: Effects } = {
	["3U"] = fx(1, 0, 0, -1, 0), ["4U"] = fx(0, 0, 0, 0, 0), ["5U"] = fx(-1, 0, 0, 1, 0),
}
local BALANCE_FX: { [Balance]: Effects } = {
	headHeavy = fx(1.5, 0, 0, -1.5, -0.5), even = fx(0, 0, 0, 0, 0), headLight = fx(-1.5, 0, 0, 1.5, 0.5),
}
local FLEX_FX: { [Flex]: Effects } = {
	extraStiff = fx(0.5, 1.5, -1.5, 0, 0), stiff = fx(0, 1, -1, 0, 0.5), medium = fx(0, 0, 0, 0, 0), flexible = fx(-0.5, -1, 1.5, 0, -0.5),
}
local PROFILE_FX: { [Profile]: Effects } = {
	box = fx(0, 1, 0.5, -0.5, 1), hybrid = fx(0, 0, 0, 0, 0), aero = fx(0, -0.5, 0, 1, 0), compactAero = fx(0.5, -0.5, -1, 1.5, 0),
}

local function shaftFx(mm: number): Effects
	if mm <= 6.0 then -- ultra-slim
		return fx(0, 0, -0.5, 1, 0)
	elseif mm < 6.7 then -- slim
		return fx(0, 0, 0, 0.5, 0)
	elseif mm >= 7.0 then -- thick
		return fx(0, 0, 0.5, -0.5, 0)
	end
	return fx(0, 0, 0, 0, 0)
end

local function roundAway(x: number): number
	return if x < 0 then -math.floor(-x + 0.5) else math.floor(x + 0.5)
end

function K.effectsFromSpec(spec: RacketSpec): Effects
	local parts = { WEIGHT_FX[spec.weightClass], BALANCE_FX[spec.balance], FLEX_FX[spec.flex], shaftFx(spec.shaftMm), PROFILE_FX[spec.profile] }
	local out = { power = 0, control = 0, sweetSpot = 0, swing = 0, touch = 0 }
	for _, key: string in K.KEYS do
		local sum = 0
		for _, p in parts do
			sum += (p :: any)[key]
		end
		;(out :: any)[key] = math.clamp(roundAway(sum), -K.SPEC_CLAMP, K.SPEC_CLAMP)
	end
	return table.freeze(out)
end

-- ---------- rackets: the loaner, three starters and twelve spec-based frames, three per tier ----------
-- Where a spec number was not published, the category default is used: slim shaft 6.5 mm, ultra-slim 6.0 mm,
-- baseline 6.8 mm. maxTension is the published limit for the weight class, but never below 25 lbs (medium)
-- so every racket takes the default medium string.
-- Club and regional frames can be bought with coins; national and masters frames only come from winning that
-- tier's tournament (or later Robux).
K.RACKET_PRICE = table.freeze({ club = 200, regional = 400 }) :: { [TierId]: number }
local function racket(id: RacketId, name: string, role: string, tier: TierId, spec: RacketSpec): Racket
	local price = K.RACKET_PRICE[tier]
	return {
		id = id, name = name, role = role, tier = tier, spec = table.freeze(spec), maxTension = spec.maxTension,
		effects = K.effectsFromSpec(spec), price = price, robux = price == nil, premium = false,
	}
end

-- The three free starters: a mild fixed lean each, not derived from the spec.
local function starter(id: RacketId, name: string, role: string, spec: RacketSpec, effects: Effects): Racket
	return {
		id = id, name = name, role = role, tier = nil, spec = table.freeze(spec), maxTension = spec.maxTension,
		effects = effects, price = nil, robux = false, premium = false,
	}
end

local loanerSpec: RacketSpec = { weightClass = "4U", balance = "even", flex = "medium", shaftMm = 6.8, profile = "hybrid", maxTension = 28 }
local rackets: { Racket } = {
	-- the free loaner: never owned, never in the shop; all zero
	{
		id = "courtline", name = "Courtline Standard", role = "Balanced all-rounder with no weak spots.", tier = nil,
		spec = table.freeze(loanerSpec), maxTension = 28, effects = K.effectsFromSpec(loanerSpec), price = nil, robux = false, premium = false,
	},
	-- starters: every new player owns all three
	starter("starterAttack", "Club Smash", "Free starter: a little extra smash power, a slower swing.",
		{ weightClass = "4U", balance = "headHeavy", flex = "medium", shaftMm = 6.8, profile = "hybrid", maxTension = 28 }, fx(1, 0, 0, -1, 0)),
	starter("starterControl", "Club Touch", "Free starter: tighter shots, a little less power.",
		{ weightClass = "4U", balance = "even", flex = "medium", shaftMm = 6.8, profile = "box", maxTension = 28 }, fx(-1, 1, 0, 0, 0)),
	starter("starterSpeed", "Club Swift", "Free starter: a quicker swing, a little less power.",
		{ weightClass = "4U", balance = "headLight", flex = "medium", shaftMm = 6.8, profile = "hybrid", maxTension = 28 }, fx(-1, 0, 0, 1, 0)),
	-- club: beginner frames
	racket("firstRally", "First Rally", "Forgiving and easy to swing; a steady first frame.", "club",
		{ weightClass = "4U", balance = "even", flex = "flexible", shaftMm = 6.8, profile = "box", maxTension = 27 }),
	racket("easyBreeze", "Easy Breeze", "Light and quick to swing; soft on the arm.", "club",
		{ weightClass = "4U", balance = "even", flex = "flexible", shaftMm = 6.8, profile = "aero", maxTension = 25 }),
	racket("rookieGlide", "Rookie Glide", "Very light, easy power with a big sweet spot.", "club",
		{ weightClass = "5U", balance = "even", flex = "flexible", shaftMm = 6.8, profile = "hybrid", maxTension = 30 }),
	-- regional: control frames
	racket("tidecaller", "Tidecaller", "Box frame that holds the shuttle; precise nets.", "regional",
		{ weightClass = "4U", balance = "even", flex = "stiff", shaftMm = 6.5, profile = "box", maxTension = 27 }),
	racket("keelBalance", "Keel Balance", "Stable all-court placement and crisp transitions.", "regional",
		{ weightClass = "4U", balance = "even", flex = "stiff", shaftMm = 6.6, profile = "hybrid", maxTension = 28 }),
	racket("steadyAnchor", "Steady Anchor", "Solid rally frame with a little extra weight up front.", "regional",
		{ weightClass = "4U", balance = "headHeavy", flex = "stiff", shaftMm = 6.6, profile = "hybrid", maxTension = 30 }),
	-- national: speed frames
	racket("swiftwingPro", "Swiftwing Pro", "Compact head and slim shaft: the fastest swing.", "national",
		{ weightClass = "4U", balance = "headLight", flex = "extraStiff", shaftMm = 6.5, profile = "compactAero", maxTension = 28 }),
	racket("gustRunner", "Gust Runner", "Ultra-slim aero frame for rapid drives.", "national",
		{ weightClass = "4U", balance = "even", flex = "stiff", shaftMm = 5.8, profile = "aero", maxTension = 30 }),
	racket("razorDraft", "Razor Draft", "Sharp, snappy frame for flat exchanges.", "national",
		{ weightClass = "4U", balance = "even", flex = "stiff", shaftMm = 6.6, profile = "aero", maxTension = 30 }),
	-- masters: power frames
	racket("skyfallBreaker", "Skyfall Breaker", "Heavy head, extra-stiff shaft: steep, hard smashes.", "masters",
		{ weightClass = "3U", balance = "headHeavy", flex = "extraStiff", shaftMm = 6.0, profile = "hybrid", maxTension = 29 }),
	racket("emberFang", "Ember Fang", "Thick box frame that drives the shuttle down hard.", "masters",
		{ weightClass = "3U", balance = "headHeavy", flex = "stiff", shaftMm = 6.8, profile = "box", maxTension = 32 }),
	racket("ironCrest", "Iron Crest", "Slim shaft, heavy head: rear-court attacker.", "masters",
		{ weightClass = "3U", balance = "headHeavy", flex = "stiff", shaftMm = 6.0, profile = "hybrid", maxTension = 31 }),
}

-- ---------- strings (strings.md sections 5 and 6) ----------
-- Durability is not an effect: it is baseWear. Tension hold and sound have no effect key and are ignored.
local strings: { StringSpec } = {
	-- starter, durable: repulsion -2 (power)
	{ id = "ironweave70", name = "Ironweave 70", gauge = 0.70, baseWear = 0.06, restringCost = 30, effects = fx(-2, 0, 0, 0, 0) },
	-- baseline: zero
	{ id = "allcourt68", name = "Allcourt 68", gauge = 0.68, baseWear = 0.09, restringCost = 40, effects = fx(0, 0, 0, 0, 0) },
	-- hard attack: smash bite power +2, crisp control +1; sweet spot -2
	{ id = "steelcore68", name = "Steelcore 68", gauge = 0.68, baseWear = 0.09, restringCost = 50, effects = fx(2, 1, -2, 0, 0) },
	-- repulsion: power +2
	{ id = "snapline65", name = "Snapline 65", gauge = 0.65, baseWear = 0.13, restringCost = 50, effects = fx(2, 0, 0, 0, 0) },
	-- max power: power +3
	{ id = "silkweave63", name = "Silkweave 63", gauge = 0.63, baseWear = 0.18, restringCost = 60, effects = fx(3, 0, 0, 0, 0) },
	-- hybrid: net and drop touch +2, slice bite control +1; raw repulsion power -1
	{ id = "gripduo6761", name = "Gripduo 67/61", gauge = 0.67, baseWear = 0.11, restringCost = 60, effects = fx(-1, 1, 0, 0, 2) },
}

-- ---------- tension ----------
K.TENSION_ORDER = table.freeze({ "low", "medium", "high" } :: { TensionLevel })
local tension: { [string]: Tension } = {
	-- forgiving: sweet spot +1; placement precision as control -1
	low = { lbs = 22, wearMult = 0.75, effects = fx(0, -1, 1, 0, 0) },
	-- baseline
	medium = { lbs = 25, wearMult = 1.0, effects = fx(0, 0, 0, 0, 0) },
	-- precise: control +2; sweet spot -1
	high = { lbs = 29, wearMult = 1.5, effects = fx(0, 2, -1, 0, 0) },
}

-- ---------- wear and snap ----------
K.CONDITION_START = 100
K.SHOT_WEAR = table.freeze({ -- shotMult (smash is special: 1 + SMASH_CHARGE_WEAR x charge)
	net = 0.6, drop = 0.6, serveShort = 0.6,
	clear = 1.0, drive = 1.0, lift = 1.0, basic = 1.0, serveLong = 1.0,
}) :: { [string]: number }
K.SMASH_BASE_WEAR = 1.0
K.SMASH_CHARGE_WEAR = 0.8
K.QUALITY_WEAR = table.freeze({ perfect = 1.0, normal = 1.0, weak = 3.0 }) :: { [string]: number }
K.TENSION_DRIFT_LBS = 1.5 -- lost over the string's life, linear with lost condition
K.SNAP_SAFE_ABOVE = 25 -- no snap while condition > 25
K.SNAP_STREAK_SAFE_ABOVE = 40 -- raised snap floor after 3 mishits within 10 s
K.SNAP_MAX_CHANCE = 0.02 -- per eligible hit at condition 1
K.SNAP_SMASH_CHARGE = 0.5 -- smashes above this charge (and weak hits) can snap
K.BROKEN_REPULSION = 0.4 -- repulsion multiplier of a broken string until the rally ends
K.WOBBLE_SPREAD_MAX = 0.5 -- a fully worn shuttle (wobble 1) adds this share to the random shot spread

-- ---------- shuttle ----------
K.SHUTTLE_COST = table.freeze({ perfect = 0, normal = 1, weak = 8 }) :: { [string]: number }
K.SHUTTLE_DRAG_MAX = 1.15 -- drag multiplier at condition 0 (1.0 when new)
K.BOT_NEW_SHUTTLE_BELOW = 40

-- ---------- coins ----------
K.WIN_COINS = 40
K.LOSS_COINS = 25
K.FINALIST_FRACTION = 0.5
K.STARTING_COINS = 500 -- a new profile starts with these so the shop works before matches give coins
K.CHAMPION_COINS = table.freeze({ club = 50, regional = 100, national = 150, masters = 200 }) :: { [TierId]: number }
K.UNLOCKS = (function(): { [TierId]: { RacketId } }
	local out: { [TierId]: { RacketId } } = { club = {}, regional = {}, national = {}, masters = {} }
	for _, r in rackets do
		if r.tier ~= nil then
			table.insert(out[r.tier], r.id)
		end
	end
	for _, ids in out do
		table.freeze(ids)
	end
	return table.freeze(out)
end)()

-- ---------- loaner ----------
K.LOANER = table.freeze({ racket = "courtline" :: RacketId, string = "ironweave70" :: StringId, tension = "medium" :: TensionLevel })

local racketMap: { [string]: Racket } = {}
for _, r in rackets do
	racketMap[r.id] = table.freeze(r)
end
local stringMap: { [string]: StringSpec } = {}
for _, s in strings do
	stringMap[s.id] = table.freeze(s)
end
K.RACKETS = table.freeze(racketMap)
K.STARTERS = table.freeze({ "starterAttack", "starterControl", "starterSpeed" } :: { RacketId })
-- Shop and stand order: the three starters, then each tier's three; the loaner is not in the shop.
K.RACKET_ORDER = table.freeze((function(): { RacketId }
	local ids: { RacketId } = {}
	for _, r in rackets do
		if r.id ~= "courtline" then
			table.insert(ids, r.id)
		end
	end
	return ids
end)())
K.STRINGS = table.freeze(stringMap)
K.TENSIONS = table.freeze(tension)
for _, t in tension do
	table.freeze(t)
end

-- ---------- shoes ----------
K.SHOE_KEYS = table.freeze({ "speed", "recovery", "stamina", "grip" })
K.SHOE_MAX_LEVEL = 5
K.SHOE_EFFECT_CLAMP = 5
K.SHOE_UPGRADE_COSTS = table.freeze({ 100, 180, 280, 420 }) -- lv1->2, 2->3, 3->4, 4->5

local function shoe(id: ShoeId, name: string, role: string, price: number?, robux: boolean, baseEffects: ShoeEffects, perLevel: ShoeEffects): Shoe
	return table.freeze({
		id = id,
		name = name,
		role = role,
		baseEffects = baseEffects,
		perLevel = perLevel,
		price = price,
		robux = robux,
	})
end

local shoes: { Shoe } = {
	shoe("courtBasic", "Court Basic", "Reliable starter indoor court shoe.", nil, false, sfx(0, 0, 0, 0), sfx(0.5, 0.5, 0.5, 0.5)),
	shoe("strideClub", "Stride Club", "Light breathable mesh built for steady rallies.", 180, false, sfx(1, 0, 1, 0), sfx(0.5, 0.25, 0.5, 0.25)),
	shoe("gripDash", "Grip Dash", "High-traction gum sole for sharp split steps and cuts.", 320, false, sfx(0, 1, 0, 2), sfx(0.25, 0.5, 0.25, 0.5)),
	shoe("aeroStep", "Aero Step", "Featherweight racer for fast court coverage.", 450, false, sfx(2, 1, 0, 1), sfx(0.5, 0.5, 0.25, 0.5)),
	shoe("phantomCourtPro", "Phantom Court Pro", "Pro carbon-plate court shoe with rapid recovery.", nil, true, sfx(2, 2, 1, 1), sfx(0.5, 0.5, 0.5, 0.5)),
	shoe("voltGlidePro", "Volt Glide Pro", "Pro cushioned endurance runner built for long sets.", nil, true, sfx(2, 1, 2, 1), sfx(0.5, 0.5, 0.5, 0.5)),
}

local shoeMap: { [string]: Shoe } = {}
local shoeOrder: { ShoeId } = {}
for _, sh in shoes do
	shoeMap[sh.id] = sh
	table.insert(shoeOrder, sh.id)
end
K.SHOES = table.freeze(shoeMap)
K.SHOE_ORDER = table.freeze(shoeOrder)

function K.shoeEffectsAt(id: ShoeId, level: number): ShoeEffects
	local sh = K.SHOES[id]
	if sh == nil then
		return sfx(0, 0, 0, 0)
	end
	local lv = math.clamp(math.floor(level), 1, K.SHOE_MAX_LEVEL)
	local steps = lv - 1
	local out = { speed = 0, recovery = 0, stamina = 0, grip = 0 }
	for _, key: string in K.SHOE_KEYS do
		local raw = (sh.baseEffects :: any)[key] + (sh.perLevel :: any)[key] * steps
		;(out :: any)[key] = math.clamp(roundAway(raw), -K.SHOE_EFFECT_CLAMP, K.SHOE_EFFECT_CLAMP)
	end
	return table.freeze(out) :: ShoeEffects
end

return table.freeze(K)
