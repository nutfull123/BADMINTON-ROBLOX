--!strict
-- Pure looks catalogue: match kits (shirt + shorts), socks, and shoe display colours (Gear spec §3).
-- Looks only: kits and socks never change gameplay stats. All names and colours are original.
local EquipmentTuning = require("./EquipmentTuning")

export type RGB = { r: number, g: number, b: number }
export type AcademyLevelId = "beginner" | "intermediate" | "advanced"

export type Kit = {
	id: string,
	name: string,
	shirt: RGB,
	shorts: RGB,
	price: number?, -- nil for free starter and academy-earned kits
	academyLevel: AcademyLevelId?, -- non-nil = earned by finishing this academy level, never sold
}

export type Socks = {
	id: string,
	name: string,
	color: RGB,
	price: number?, -- nil for free starter socks
}

local function rgb(r: number, g: number, b: number): RGB
	return table.freeze({ r = r, g = g, b = b })
end

local function kit(id: string, name: string, shirt: RGB, shorts: RGB, price: number?, academyLevel: AcademyLevelId?): Kit
	return table.freeze({
		id = id,
		name = name,
		shirt = shirt,
		shorts = shorts,
		price = price,
		academyLevel = academyLevel,
	})
end

local function socks(id: string, name: string, color: RGB, price: number?): Socks
	return table.freeze({
		id = id,
		name = name,
		color = color,
		price = price,
	})
end

local Looks = {}

Looks.KIT_STARTER = "whiteClub"
Looks.SOCKS_STARTER = "whiteSocks"

local kitList: { Kit } = {
	-- Free starter kit (owned from start)
	kit("whiteClub", "Club White", rgb(242, 245, 250), rgb(36, 44, 58), nil, nil),
	-- 8 shop kits (150-400 coins)
	kit("cobaltCourt", "Cobalt Court", rgb(42, 108, 214), rgb(24, 34, 58), 150, nil),
	kit("crimsonRally", "Crimson Rally", rgb(204, 48, 62), rgb(30, 32, 42), 180, nil),
	kit("mintBreeze", "Mint Breeze", rgb(54, 186, 152), rgb(28, 46, 54), 200, nil),
	kit("amberFlash", "Amber Flash", rgb(238, 162, 34), rgb(34, 32, 40), 240, nil),
	kit("plumVelocity", "Plum Velocity", rgb(126, 66, 178), rgb(28, 24, 44), 280, nil),
	kit("forestDrop", "Forest Drop", rgb(36, 134, 78), rgb(24, 38, 32), 300, nil),
	kit("slateApex", "Slate Apex", rgb(74, 88, 112), rgb(22, 26, 36), 350, nil),
	kit("coralSun", "Coral Sun", rgb(236, 98, 76), rgb(38, 30, 48), 400, nil),
	-- 3 academy kits (earned by finishing each level, never sold)
	kit("academyBeginner", "Academy Dawn", rgb(84, 174, 232), rgb(26, 48, 74), nil, "beginner"),
	kit("academyIntermediate", "Academy Crest", rgb(46, 168, 134), rgb(22, 46, 44), nil, "intermediate"),
	kit("academyAdvanced", "Academy Gold", rgb(244, 190, 56), rgb(32, 28, 44), nil, "advanced"),
}

local kitMap: { [string]: Kit } = {}
local kitOrder: { string } = {}
local shopKitOrder: { string } = {}
local academyKitByLevel: { [string]: string } = {}
for _, k in kitList do
	kitMap[k.id] = k
	table.insert(kitOrder, k.id)
	if k.academyLevel == nil then
		table.insert(shopKitOrder, k.id)
	else
		academyKitByLevel[k.academyLevel] = k.id
	end
end

Looks.KITS = table.freeze(kitMap)
Looks.KIT_ORDER = table.freeze(kitOrder)
Looks.SHOP_KIT_ORDER = table.freeze(shopKitOrder)
Looks.ACADEMY_KIT = table.freeze(academyKitByLevel)

local socksList: { Socks } = {
	-- Free starter socks (owned from start)
	socks("whiteSocks", "White Crew", rgb(242, 245, 250), nil),
	-- 6 shop socks (60-150 coins)
	socks("charcoalSocks", "Charcoal Crew", rgb(42, 46, 56), 60),
	socks("navySocks", "Navy Stripe", rgb(34, 62, 128), 80),
	socks("crimsonSocks", "Crimson Pulse", rgb(200, 48, 64), 100),
	socks("mintSocks", "Mint Step", rgb(56, 184, 148), 110),
	socks("goldSocks", "Amber Spark", rgb(244, 178, 42), 130),
	socks("violetSocks", "Violet Dash", rgb(132, 74, 186), 150),
}

local socksMap: { [string]: Socks } = {}
local socksOrder: { string } = {}
for _, s in socksList do
	socksMap[s.id] = s
	table.insert(socksOrder, s.id)
end

Looks.SOCKS = table.freeze(socksMap)
Looks.SOCKS_ORDER = table.freeze(socksOrder)

local DEFAULT_SHOE_COLOR = rgb(230, 234, 240)
Looks.SHOE_COLORS = table.freeze({
	courtBasic = DEFAULT_SHOE_COLOR,
	strideClub = rgb(56, 144, 224),
	gripDash = rgb(216, 142, 48),
	aeroStep = rgb(52, 192, 148),
	phantomCourtPro = rgb(44, 48, 62),
	voltGlidePro = rgb(224, 214, 46),
}) :: { [string]: RGB }

function Looks.shoeColor(shoeId: string?): RGB
	if type(shoeId) == "string" and Looks.SHOE_COLORS[shoeId] ~= nil then
		return Looks.SHOE_COLORS[shoeId]
	end
	return Looks.SHOE_COLORS[EquipmentTuning.SHOE_STARTER] or DEFAULT_SHOE_COLOR
end

return table.freeze(Looks)
