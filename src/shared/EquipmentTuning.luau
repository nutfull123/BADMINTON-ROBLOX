--!strict
-- Every equipment and coin number lives here (rackets, strings, tension, wear, snap, shuttle, coins).
-- An effect is in points; one point = 2% (EFFECT_PCT_PER_POINT). Sources: .coord/research/rackets.md and
-- strings.md (sections 5 and 6), docs/design.md "Equipment" and "Robux".
local Types = require("./Types")

export type TierId = Types.TierId
export type RacketId =
	"courtline"
	| "galeWhip"
	| "featherShield"
	| "silkCompass"
	| "breezeDart"
	| "thunderRear"
	| "monsoonHammer"
export type StringId = "ironweave70" | "allcourt68" | "steelcore68" | "snapline65" | "silkweave63" | "gripduo6761"
export type TensionLevel = "low" | "medium" | "high"
-- power: smash and clear speed; control: smaller shot spread; sweetSpot: forgiveness for imperfect hits;
-- swing: racket recovery between hits; touch: net and drop accuracy.
export type Effects = { power: number, control: number, sweetSpot: number, swing: number, touch: number }
export type Racket = {
	id: RacketId,
	name: string,
	role: string, -- one line for the shop
	maxTension: number, -- lbs; a tension above this is refused
	effects: Effects,
	price: number?, -- coins; nil for the starter
	premium: boolean, -- later Robux rackets; none exist yet
}
export type StringSpec = { id: StringId, name: string, gauge: number, baseWear: number, restringCost: number, effects: Effects }
export type Tension = { lbs: number, wearMult: number, effects: Effects }

local function fx(power: number, control: number, sweetSpot: number, swing: number, touch: number): Effects
	return table.freeze({ power = power, control = control, sweetSpot = sweetSpot, swing = swing, touch = touch })
end

local K = {}

K.EFFECT_PCT_PER_POINT = 2
K.EFFECT_CLAMP = 4 -- total points per key, racket + string + tension: +-4 points (+-8%)
K.KEYS = table.freeze({ "power", "control", "sweetSpot", "swing", "touch" })

-- ---------- rackets (rackets.md section 5) ----------
-- Each racket is zero-sum across the five keys. maxTension is the frame limit, not the research "lbs" figure
-- (that is each archetype's typical stringing): beginner/light frames refuse high 29 lbs, the rest take it.
local rackets: { Racket } = {
	-- balanced all-rounder: all zero
	{ id = "courtline", name = "Courtline Standard", role = "Balanced all-rounder with no weak spots.", maxTension = 28, effects = fx(0, 0, 0, 0, 0), price = nil, premium = false },
	-- beginner clears: sweet spot +2, clear-depth assist as control +1; smash power -2, high-charge precision as touch -1
	{ id = "galeWhip", name = "Gale Whip", role = "Forgiving clears for beginners; weak smashes.", maxTension = 27, effects = fx(-2, 1, 2, 0, -1), price = 300, premium = false },
	-- defensive wall: lunge recovery and swing speed as swing +3; smash power -2, off-centre stability as sweet spot -1
	{ id = "featherShield", name = "Feather Shield", role = "Fast recovery for defence; low power.", maxTension = 27, effects = fx(-2, 0, -1, 3, 0), price = 300, premium = false },
	-- placement: shot accuracy control +2, net touch +1; raw power -2, sweet spot margin -1
	{ id = "silkCompass", name = "Silk Compass", role = "Pinpoint placement; little margin for error.", maxTension = 29, effects = fx(-2, 2, -1, 0, 1), price = 500, premium = false },
	-- front-court interceptor: swing speed +2, net and kill reflex touch +1; smash power -2 and deep clear effort -1
	{ id = "breezeDart", name = "Breeze Dart", role = "Quick at the net; little punch.", maxTension = 29, effects = fx(-3, 0, 0, 2, 1), price = 500, premium = false },
	-- doubles smasher: power +2, drive follow-through control +1; swing -1 and recovery -1, net touch -1
	{ id = "thunderRear", name = "Thunder Rear", role = "Doubles smasher; slower to recover.", maxTension = 30, effects = fx(2, 1, 0, -2, -1), price = 800, premium = false },
	-- heavy singles attacker: power +2, steep angle control +1; swing -2 and stamina cost per swing folded into swing -3
	{ id = "monsoonHammer", name = "Monsoon Hammer", role = "Heavy singles attacker; very slow swing.", maxTension = 31, effects = fx(2, 1, 0, -3, 0), price = 800, premium = false },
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
K.UNLOCKS = table.freeze({
	club = table.freeze({ "galeWhip", "featherShield" }),
	regional = table.freeze({ "silkCompass", "breezeDart" }),
	national = table.freeze({ "thunderRear" }),
	masters = table.freeze({ "monsoonHammer" }),
}) :: { [TierId]: { RacketId } }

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
K.STRINGS = table.freeze(stringMap)
K.TENSIONS = table.freeze(tension)
for _, t in tension do
	table.freeze(t)
end

return table.freeze(K)
