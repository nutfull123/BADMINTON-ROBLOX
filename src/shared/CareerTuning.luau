--!strict
-- Career numbers (port of the web repo's src/career/tuning.ts). Fictional tier names, no real events or brands.
local Types = require("./Types")

type TierId = Types.TierId

export type BotLevel = "easy" | "medium" | "hard"
export type Tier = {
	id: TierId,
	name: string,
	size: number, -- 8, 16 or 32
	botLevel: BotLevel,
	botPoints: number,
}

local CareerTuning = {}

local tiers: { Tier } = {
	table.freeze({ id = "club" :: TierId, name = "Club Open", size = 8, botLevel = "easy" :: BotLevel, botPoints = 20 }),
	table.freeze({ id = "regional" :: TierId, name = "Regional Cup", size = 16, botLevel = "medium" :: BotLevel, botPoints = 26 }),
	table.freeze({ id = "national" :: TierId, name = "National Championship", size = 16, botLevel = "hard" :: BotLevel, botPoints = 32 }),
	table.freeze({ id = "masters" :: TierId, name = "Grand Masters", size = 32, botLevel = "hard" :: BotLevel, botPoints = 38 }),
}
CareerTuning.TIERS = table.freeze(tiers)

CareerTuning.BOT_POINTS_SPREAD = 2 -- each bot's stat total is within +-2 of the tier's botPoints
CareerTuning.BOT_POINTS_MIN = 20
CareerTuning.BOT_POINTS_MAX = 40

CareerTuning.WIN_POINTS = table.freeze({ easy = 0.25, medium = 0.5, hard = 0.75 }) :: { [BotLevel]: number }
CareerTuning.LOSS_FRACTION = 0.25 -- a loss earns this share of the win points
CareerTuning.CHAMPION_BONUS = table.freeze({ club = 0.5, regional = 1, national = 1.5, masters = 2 }) :: { [TierId]: number }
CareerTuning.FINALIST_FRACTION = 0.5 -- of the champion bonus
CareerTuning.SEMI_FRACTION = 0.25
CareerTuning.MAX_EARNED_POINTS = 20 -- earned points cap (20 base + 20 = 40 total)

CareerTuning.BOT_BUDGET = 40
CareerTuning.ELO_SCALE = 8 -- win chance of A over B = 1 / (1 + 10^((totalB - totalA) / ELO_SCALE))

-- Syllables for generated names (fictional).
CareerTuning.FIRST_SYLLABLES = table.freeze({
	"Ka", "Ren", "Mi", "Tao", "Lu", "Sa", "Dev", "Nor", "Yu", "Ari",
	"Bo", "Cai", "Ela", "Fen", "Hi", "Ivo", "Jun", "Kel", "Lia", "Mar",
})
CareerTuning.FIRST_ENDINGS = table.freeze({ "n", "ra", "ko", "lo", "mi", "to", "na", "ri", "sen", "vi" })
CareerTuning.LAST_SYLLABLES = table.freeze({
	"Vor", "Han", "Zel", "Bran", "Quil", "Mor", "Tek", "Sund", "Pel", "Dax",
	"Wen", "Orl", "Fay", "Grim", "Lok",
})
CareerTuning.LAST_ENDINGS = table.freeze({ "son", "ley", "ova", "ard", "in", "ez", "sky", "ton", "wick", "o" })

return CareerTuning
