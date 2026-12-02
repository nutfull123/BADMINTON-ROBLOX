--!strict
local T = require("./t")
local CustomRacket = require("../src/shared/CustomRacket")
local Tuning = require("../src/shared/EquipmentTuning")

local function bp(over: { [string]: any }?): CustomRacket.Blueprint
	local base: any = {
		name = "Apex Custom",
		spec = {
			weightClass = "4U",
			balance = "headHeavy",
			flex = "stiff",
			shaftMm = 6.5,
			profile = "aero",
			maxTension = 30,
		},
		colors = {
			primary = { r = 28, g = 30, b = 38 },
			accent = { r = 190, g = 238, b = 42 },
			grip = { r = 242, g = 244, b = 248 },
		},
	}
	if over then
		for k, v in over do
			base[k] = v
		end
	end
	return base
end

T.describe("CustomRacket constants and swatches", function()
	T.it("limits and option lists match spec", function()
		T.eq(CustomRacket.MAX_CUSTOM_RACKETS, 20)
		T.eq(CustomRacket.MAX_NAME_LEN, 24)
		T.eq(CustomRacket.TENSION_MIN, 25)
		T.eq(CustomRacket.TENSION_MAX, 32)
		T.near(CustomRacket.SHAFT_MIN, 5.8, 1e-12)
		T.near(CustomRacket.SHAFT_MAX, 7.2, 1e-12)
		T.eq(#CustomRacket.WEIGHT_OPTIONS, 3)
		T.eq(#CustomRacket.BALANCE_OPTIONS, 3)
		T.eq(#CustomRacket.FLEX_OPTIONS, 4)
		T.eq(#CustomRacket.PROFILE_OPTIONS, 4)
		T.eq(#CustomRacket.SWATCHES, 12)
		local names: { [string]: boolean } = {}
		for _, sw in CustomRacket.SWATCHES do
			T.eq(names[sw.name] == nil, true, sw.name)
			names[sw.name] = true
			for _, ch in { sw.rgb.r, sw.rgb.g, sw.rgb.b } do
				T.truthy(ch >= 0 and ch <= 255 and ch % 1 == 0, sw.name)
			end
		end
	end)
end)

T.describe("CustomRacket ids and validation", function()
	T.it("isCustomId accepts custom_<digits> only", function()
		T.eq(CustomRacket.isCustomId("custom_1"), true)
		T.eq(CustomRacket.isCustomId("custom_20"), true)
		T.eq(CustomRacket.isCustomId("custom_999"), true)
		T.eq(CustomRacket.isCustomId("custom_"), false)
		T.eq(CustomRacket.isCustomId("custom_a"), false)
		T.eq(CustomRacket.isCustomId("custom_1_2"), false)
		T.eq(CustomRacket.isCustomId("firstRally"), false)
		T.eq(CustomRacket.isCustomId(1), false)
		T.eq(CustomRacket.isCustomId(nil), false)
	end)

	T.it("validateBlueprint accepts valid blueprints and rejects invalid fields", function()
		T.eq((CustomRacket.validateBlueprint(bp())), true)
		T.eq((CustomRacket.validateBlueprint(bp({ name = "  Trim Me  " }))), true)
		T.eq((CustomRacket.validateBlueprint(nil)), false)
		T.eq((CustomRacket.validateBlueprint(bp({ name = "" }))), false)
		T.eq((CustomRacket.validateBlueprint(bp({ name = "   " }))), false)
		T.eq((CustomRacket.validateBlueprint(bp({ name = string.rep("a", 25) }))), false)
		T.eq((CustomRacket.validateBlueprint(bp({ name = string.rep("a", 24) }))), true)

		local badWeight = table.clone(bp().spec) :: any
		badWeight.weightClass = "2U"
		T.eq((CustomRacket.validateBlueprint(bp({ spec = badWeight }))), false)

		local badBal = table.clone(bp().spec) :: any
		badBal.balance = "tailHeavy"
		T.eq((CustomRacket.validateBlueprint(bp({ spec = badBal }))), false)

		local badFlex = table.clone(bp().spec) :: any
		badFlex.flex = "ultra"
		T.eq((CustomRacket.validateBlueprint(bp({ spec = badFlex }))), false)

		local badProfile = table.clone(bp().spec) :: any
		badProfile.profile = "oval"
		T.eq((CustomRacket.validateBlueprint(bp({ spec = badProfile }))), false)

		for _, s in { 5.79, 7.21, 0 / 0, math.huge } do
			local badShaft = table.clone(bp().spec) :: any
			badShaft.shaftMm = s
			T.eq((CustomRacket.validateBlueprint(bp({ spec = badShaft }))), false)
		end

		for _, ten in { 24, 33, 28.5, 0 / 0 } do
			local badTen = table.clone(bp().spec) :: any
			badTen.maxTension = ten
			T.eq((CustomRacket.validateBlueprint(bp({ spec = badTen }))), false)
		end

		local badColor: any = { primary = { r = 256, g = 0, b = 0 }, accent = bp().colors.accent, grip = bp().colors.grip }
		T.eq((CustomRacket.validateBlueprint(bp({ colors = badColor }))), false)
		local fracColor: any = { primary = { r = 10.5, g = 0, b = 0 }, accent = bp().colors.accent, grip = bp().colors.grip }
		T.eq((CustomRacket.validateBlueprint(bp({ colors = fracColor }))), false)
	end)
end)

T.describe("CustomRacket create, nextId, valid", function()
	T.it("create trims name, derives effects via effectsFromSpec, and freezes", function()
		local r = CustomRacket.create("custom_1", bp({ name = "  Sky Blade  " }))
		T.truthy(r ~= nil, "created")
		local cr = r :: CustomRacket.CustomRacket
		T.eq(cr.id, "custom_1")
		T.eq(cr.name, "Sky Blade")
		T.eq(cr.maxTension, 30)
		local want = Tuning.effectsFromSpec(cr.spec)
		for _, k: string in Tuning.KEYS do
			T.eq((cr.effects :: any)[k], (want :: any)[k], k)
		end
		T.eq(table.isfrozen(cr), true)
		T.eq(table.isfrozen(cr.spec), true)
		T.eq(table.isfrozen(cr.colors), true)
		T.eq(CustomRacket.create("bad_id", bp()), nil)
		T.eq(CustomRacket.create("custom_1", bp({ name = "   " })), nil)
	end)

	T.it("nextId picks the lowest unused custom_<n>", function()
		T.eq(CustomRacket.nextId(nil), "custom_1")
		T.eq(CustomRacket.nextId({}), "custom_1")
		local c1 = CustomRacket.create("custom_1", bp()) :: CustomRacket.CustomRacket
		local c3 = CustomRacket.create("custom_3", bp()) :: CustomRacket.CustomRacket
		T.eq(CustomRacket.nextId({ custom_1 = c1, custom_3 = c3 }), "custom_2")
		T.eq(CustomRacket.nextId({ custom_1 = c1 }), "custom_2")
	end)

	T.it("valid checks id, blueprint, maxTension and effects", function()
		local cr = CustomRacket.create("custom_1", bp()) :: CustomRacket.CustomRacket
		T.eq(CustomRacket.valid(cr), true)
		T.eq(CustomRacket.valid(nil), false)

		local function cloneMutable(src: any): any
			if type(src) ~= "table" then
				return src
			end
			local out = {}
			for k, v in src do
				out[k] = cloneMutable(v)
			end
			return out
		end

		local badTen = cloneMutable(cr)
		badTen.maxTension = 31
		T.eq(CustomRacket.valid(badTen), false)

		local badFx = cloneMutable(cr)
		badFx.effects.power = 99
		T.eq(CustomRacket.valid(badFx), false)

		local badId = cloneMutable(cr)
		badId.id = "custom_x"
		T.eq(CustomRacket.valid(badId), false)
	end)
end)
