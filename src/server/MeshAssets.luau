--!strict
-- Models made with Roblox Studio's AI mesh generator (owner approved, 2026-11-27) and saved to the owner's account.
-- InsertService:LoadAsset works for these because the game's creator owns them; code must fall back to the
-- part-built models when loading fails (Lune, a different owner, or no network).
local MeshAssets = {}

-- by racket role (EquipmentTuning racket tiers: club = beginner, regional = control, national = speed, masters = power)
MeshAssets.RACKET = table.freeze({
	power = 140154884621454, -- red and charcoal
	speed = 87988830157567, -- cyan and white
	control = 112445691261817, -- green and gold
	beginner = 137828079000142, -- soft blue and orange
})

-- one model per racket (agy, 2026-12-02): its own colours and frame shape. The four rackets these colours were first
-- made for (skyfallBreaker, swiftwingPro, tidecaller, firstRally) use the role models above.
MeshAssets.RACKET_BY_ID = table.freeze({
	courtline = 79896151510056,
	starterAttack = 82496005796533,
	starterControl = 121598118562646,
	starterSpeed = 90844038325995,
	easyBreeze = 99308072485723,
	rookieGlide = 122766260610417,
	keelBalance = 121582649834577,
	steadyAnchor = 114864315183723,
	gustRunner = 133203194263294,
	razorDraft = 122821854050207,
	emberFang = 99160642424013,
	ironCrest = 127925805879040,
})

MeshAssets.SHUTTLE = 104854751522083 -- white feather skirt, cork base
MeshAssets.SHUTTLE_HIVIS = 132780276965651 -- size 0.437, 0.524, 0.450

MeshAssets.PROPS = table.freeze({
	umpireChair = 71468019616192,
	courtChair = 130850865671396,
	stringingMachine = 133026071252609,
	shuttleTube = 109988885083028,
	racketBag = 96776394111509,
	proRacketBox = 101849306649828,
	townTreeRound = 71702592265341,
	townTreeTall = 136884327556566,
	parkedCarSedan = 95174539344705,
	parkedCarSuv = 126106597702878,
	streetLamp = 96111669649371,
	trophyGold = 79689561114745,
	trophySilver = 110580214354329,
	planterPot = 119067698091409,
	plazaBench = 121827058626968,
	netPost = 123959285739103,
	officialsMonitor = 73132202065254,
})

return MeshAssets
