--!strict
-- Custom racket crafting rules, options, swatches, and validators. Pure Luau, no Roblox globals.
local Tuning = require("./EquipmentTuning")

export type RGB = { r: number, g: number, b: number }
export type Colors = { primary: RGB, accent: RGB, grip: RGB }
export type Blueprint = { name: string, spec: Tuning.RacketSpec, colors: Colors }
export type CustomRacket = {
	id: string,
	name: string,
	spec: Tuning.RacketSpec,
	maxTension: number,
	effects: Tuning.Effects,
	colors: Colors,
}

export type Swatch = { name: string, rgb: RGB }

local CustomRacket = {}

CustomRacket.MAX_CUSTOM_RACKETS = 20
CustomRacket.MAX_NAME_LEN = 24
CustomRacket.TENSION_MIN = 25
CustomRacket.TENSION_MAX = 32
CustomRacket.SHAFT_MIN = 5.8
CustomRacket.SHAFT_MAX = 7.2

CustomRacket.WEIGHT_OPTIONS = table.freeze({ "3U", "4U", "5U" } :: { Tuning.WeightClass })
CustomRacket.BALANCE_OPTIONS = table.freeze({ "headHeavy", "even", "headLight" } :: { Tuning.Balance })
CustomRacket.FLEX_OPTIONS = table.freeze({ "extraStiff", "stiff", "medium", "flexible" } :: { Tuning.Flex })
CustomRacket.PROFILE_OPTIONS = table.freeze({ "box", "hybrid", "aero", "compactAero" } :: { Tuning.Profile })
CustomRacket.SHAFT_OPTIONS = table.freeze({ 5.8, 6.0, 6.5, 6.6, 6.8, 7.0, 7.2 })
CustomRacket.TENSION_OPTIONS = table.freeze({ 25, 26, 27, 28, 29, 30, 31, 32 })

local function rgb(r: number, g: number, b: number): RGB
	return table.freeze({ r = r, g = g, b = b })
end

CustomRacket.SWATCHES = table.freeze({
	table.freeze({ name = "Obsidian", rgb = rgb(28, 30, 38) }),
	table.freeze({ name = "Chalk White", rgb = rgb(242, 244, 248) }),
	table.freeze({ name = "Crimson Flare", rgb = rgb(214, 48, 56) }),
	table.freeze({ name = "Volt Lime", rgb = rgb(190, 238, 42) }),
	table.freeze({ name = "Cobalt Surge", rgb = rgb(36, 108, 232) }),
	table.freeze({ name = "Mint Aero", rgb = rgb(52, 211, 168) }),
	table.freeze({ name = "Sunburst Gold", rgb = rgb(245, 184, 38) }),
	table.freeze({ name = "Violet Pulse", rgb = rgb(142, 68, 224) }),
	table.freeze({ name = "Coral Ember", rgb = rgb(244, 108, 64) }),
	table.freeze({ name = "Ice Cyan", rgb = rgb(72, 204, 236) }),
	table.freeze({ name = "Titanium Slate", rgb = rgb(128, 138, 152) }),
	table.freeze({ name = "Rose Magenta", rgb = rgb(224, 56, 148) }),
} :: { Swatch })

local VALID_WEIGHT: { [string]: boolean } = { ["3U"] = true, ["4U"] = true, ["5U"] = true }
local VALID_BALANCE: { [string]: boolean } = { headHeavy = true, even = true, headLight = true }
local VALID_FLEX: { [string]: boolean } = { extraStiff = true, stiff = true, medium = true, flexible = true }
local VALID_PROFILE: { [string]: boolean } = { box = true, hybrid = true, aero = true, compactAero = true }

local function isFinite(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function isIntIn(n: any, lo: number, hi: number): boolean
	return type(n) == "number" and n == n and n % 1 == 0 and n >= lo and n <= hi
end

local function validRgb(c: any): boolean
	return type(c) == "table" and isIntIn(c.r, 0, 255) and isIntIn(c.g, 0, 255) and isIntIn(c.b, 0, 255)
end

local function trim(s: string): string
	return string.match(s, "^%s*(.-)%s*$") or ""
end

function CustomRacket.isCustomId(id: any): boolean
	return type(id) == "string" and string.match(id, "^custom_%d+$") ~= nil
end

function CustomRacket.validateBlueprint(bp: any): (boolean, string?)
	if type(bp) ~= "table" then
		return false, "blueprint must be a table"
	end
	if type(bp.name) ~= "string" or #bp.name > 128 then
		return false, "invalid name"
	end
	local trimmed = trim(bp.name)
	local len = utf8.len(trimmed)
	if len == nil or len < 1 or len > CustomRacket.MAX_NAME_LEN then
		return false, "name must be 1 to 24 characters"
	end
	local spec = bp.spec
	if type(spec) ~= "table" then
		return false, "spec must be a table"
	end
	if type(spec.weightClass) ~= "string" or not VALID_WEIGHT[spec.weightClass] then
		return false, "invalid weightClass"
	end
	if type(spec.balance) ~= "string" or not VALID_BALANCE[spec.balance] then
		return false, "invalid balance"
	end
	if type(spec.flex) ~= "string" or not VALID_FLEX[spec.flex] then
		return false, "invalid flex"
	end
	if type(spec.profile) ~= "string" or not VALID_PROFILE[spec.profile] then
		return false, "invalid profile"
	end
	if not isFinite(spec.shaftMm) or spec.shaftMm < CustomRacket.SHAFT_MIN or spec.shaftMm > CustomRacket.SHAFT_MAX then
		return false, "invalid shaftMm"
	end
	if not isIntIn(spec.maxTension, CustomRacket.TENSION_MIN, CustomRacket.TENSION_MAX) then
		return false, "invalid maxTension"
	end
	local colors = bp.colors
	if type(colors) ~= "table" or not validRgb(colors.primary) or not validRgb(colors.accent) or not validRgb(colors.grip) then
		return false, "invalid colors"
	end
	return true, nil
end

function CustomRacket.create(id: string, bp: Blueprint): CustomRacket?
	if not CustomRacket.isCustomId(id) then
		return nil
	end
	local ok = CustomRacket.validateBlueprint(bp)
	if not ok then
		return nil
	end
	local name = trim(bp.name)
	local spec: Tuning.RacketSpec = table.freeze({
		weightClass = bp.spec.weightClass,
		balance = bp.spec.balance,
		flex = bp.spec.flex,
		shaftMm = bp.spec.shaftMm,
		profile = bp.spec.profile,
		maxTension = bp.spec.maxTension,
	})
	local colors: Colors = table.freeze({
		primary = rgb(bp.colors.primary.r, bp.colors.primary.g, bp.colors.primary.b),
		accent = rgb(bp.colors.accent.r, bp.colors.accent.g, bp.colors.accent.b),
		grip = rgb(bp.colors.grip.r, bp.colors.grip.g, bp.colors.grip.b),
	})
	local effects = Tuning.effectsFromSpec(spec)
	return table.freeze({
		id = id,
		name = name,
		spec = spec,
		maxTension = spec.maxTension,
		effects = effects,
		colors = colors,
	})
end

function CustomRacket.nextId(map: { [string]: CustomRacket }?): string
	local n = 1
	while map ~= nil and map["custom_" .. n] ~= nil do
		n += 1
	end
	return "custom_" .. n
end

function CustomRacket.valid(r: any): boolean
	if type(r) ~= "table" or not CustomRacket.isCustomId(r.id) then
		return false
	end
	local ok = CustomRacket.validateBlueprint(r)
	if not ok then
		return false
	end
	if r.maxTension ~= r.spec.maxTension or type(r.effects) ~= "table" then
		return false
	end
	local want = Tuning.effectsFromSpec(r.spec)
	for _, key: string in Tuning.KEYS do
		if (r.effects :: any)[key] ~= (want :: any)[key] then
			return false
		end
	end
	return true
end

return table.freeze(CustomRacket)
