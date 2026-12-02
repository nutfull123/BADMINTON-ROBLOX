--!strict
-- The eight coach drills and the tutorial state machine. Port of the web repo's src/tutorial/{drills,state}.ts.
-- Pure Luau: a server coach NPC calls `feed` for the shuttle to hit and `recordAttempt` with what happened.
-- Successes are counts (0-based, as in the web); drill order is 1-based. Instructions stay in Thai as in the web,
-- `tip` is the coach's English line. The feed's spread comes from Shots' rng (Shots.setRandom pins it).
local Physics = require("./Physics")
local Shots = require("./Shots")
local Types = require("./Types")

type HitResult = Types.HitResult
type ServiceCourt = Types.ServiceCourt
type ShotType = Types.ShotType
type ShuttleState = Types.ShuttleState
type Stats = Types.Stats
type Vec3 = Types.Vec3
type PlayerState = Types.PlayerState

export type DrillId = "move" | "basic" | "clear" | "drop" | "smash" | "net" | "dive" | "serve"

export type Attempt = {
	hit: HitResult?,
	landing: Vec3?, -- Physics.predictLanding(hit.launch)
	airborne: boolean?, -- feet off the floor at contact
	basicSide: ("forehand" | "backhand")?, -- which side the basic swing was on
	reached: boolean?, -- move drill: the marked spot was reached
	dived: boolean?, -- dive drill
	gotUp: boolean?, -- dive drill: mashed and stood up
	court: ServiceCourt?, -- serve drill: the service court served from
}

export type FeedContext = { player: PlayerState } -- the human, always the near player

-- The coach's feed: a shuttle launched from the far side toward the human.
export type FeedSpec = { shot: ShotType, y: number, z: number, charge: number, flickX: number? }

export type Drill = {
	id: DrillId,
	title: string,
	instruction: string, -- Thai, HUD message line
	tip: string, -- the coach's English tip, one or two lines
	keys: string,
	successesNeeded: number,
	feedSpec: FeedSpec?, -- nil when the player serves or there is no shuttle
	feed: (ctx: FeedContext) -> ShuttleState?,
	target: ((successes: number) -> Vec3?)?, -- move drill: the spot to walk to
	hint: ((successes: number) -> string?)?, -- extra Thai hint for the next success
	passes: (attempt: Attempt, successes: number) -> boolean,
}

export type Progress = {
	index: number, -- 1-based drill number
	drillId: DrillId,
	successes: number,
	needed: number,
	attempts: number,
	passed: boolean, -- this attempt matched the drill's success test
	done: boolean, -- all eight drills finished
	message: string, -- Thai feedback for the HUD
}

export type Tutorial = {
	drills: { Drill },
	index: number,
	successes: number,
	attempts: number,
	done: boolean,
	current: () -> Drill,
	target: () -> Vec3?,
	recordAttempt: (attempt: Attempt) -> Progress,
	skip: () -> Progress,
	replay: (index: number) -> Progress, -- 1-based
}

local COURT, isInServiceBox, isInSingles = Physics.COURT, Physics.isInServiceBox, Physics.isInSingles

local Drills = {}

Drills.DRILL_IDS = { "move", "basic", "clear", "drop", "smash", "net", "dive", "serve" } :: { DrillId }
Drills.SUCCESSES_TO_PASS = 3
local SUCCESSES_TO_PASS = Drills.SUCCESSES_TO_PASS

-- ---------- feeder ----------

local FEED_STATS: Stats = { gender = "male", body = "balanced", speed = 5, power = 5, recovery = 5, stamina = 5 }

-- `contact.x` follows the player a little, so the feed stays reachable instead of always landing on the centre line.
local function feeder(o: FeedSpec): (FeedContext) -> ShuttleState?
	return function(ctx: FeedContext): ShuttleState?
		return Shots.launchShuttle({
			shot = o.shot,
			side = "far",
			contact = { x = ctx.player.pos.x * 0.25, y = o.y, z = o.z },
			flick = { x = o.flickX or 0, y = 0 },
			charge = o.charge,
			perfect = true,
			weak = false,
			stats = FEED_STATS,
		})
	end
end

local function noFeed(_ctx: FeedContext): ShuttleState?
	return nil
end

-- ---------- success helpers ----------

local function depth(p: Vec3): number -- metres past the net on the far side
	return -p.z
end
local function inFarCourt(p: Vec3?): boolean
	return p ~= nil and isInSingles(p, "far")
end

local function wantsForehand(successes: number): ("forehand" | "backhand")?
	if successes == 0 then
		return "forehand"
	elseif successes == 1 then
		return "backhand"
	end
	return nil
end

local MOVE_SPOTS: { Vec3 } = {
	{ x = -2.1, y = 0, z = 2.8 },
	{ x = 2.1, y = 0, z = 4.6 },
	{ x = 0, y = 0, z = 1.6 },
}

local function hintOf(a: string, b: string, c: string): (number) -> string?
	return function(n: number): string?
		return if n == 0 then a elseif n == 1 then b else c
	end
end

-- ---------- the drills ----------

local function drill(d: {
	id: DrillId,
	title: string,
	instruction: string,
	tip: string,
	keys: string,
	feedSpec: FeedSpec?,
	target: ((number) -> Vec3?)?,
	hint: ((number) -> string?)?,
	passes: (Attempt, number) -> boolean,
}): Drill
	return {
		id = d.id,
		title = d.title,
		instruction = d.instruction,
		tip = d.tip,
		keys = d.keys,
		successesNeeded = SUCCESSES_TO_PASS,
		feedSpec = d.feedSpec,
		feed = if d.feedSpec then feeder(d.feedSpec) else noFeed,
		target = d.target,
		hint = d.hint,
		passes = d.passes,
	}
end

Drills.DRILLS = {
	drill({
		id = "move",
		title = "เคลื่อนที่ (Move)",
		instruction = "เดินไปแตะจุดที่ทำเครื่องหมายไว้ด้วย WASD ให้ครบ 3 จุด",
		tip = "Stay light on your feet. Move early, then split-step so you can go either way.",
		keys = "WASD",
		target = function(successes: number): Vec3?
			return MOVE_SPOTS[successes + 1]
		end,
		passes = function(a: Attempt): boolean
			return a.reached == true
		end,
	}),
	drill({
		id = "basic",
		title = "ตีพื้นฐาน (Basic)",
		instruction = "คลิกซ้ายสั้นๆ ตีลูกพื้นฐานให้ลงคอร์ตฝั่งตรงข้าม: เล็งขวาตัว = ฟอร์แฮนด์, เล็งซ้ายตัว = แบ็คแฮนด์",
		tip = "Forehand when the shuttle is on your racket side, backhand when it is on the other. The wrong side gives a weak shot.",
		keys = "LMB tap",
		feedSpec = { shot = "drop", y = 2, z = -2, charge = 0.8 },
		hint = hintOf("เล็งไปทางขวาตัว (ฟอร์แฮนด์)", "เล็งไปทางซ้ายตัว (แบ็คแฮนด์)", "ใช้ได้ทั้งสองข้าง"),
		passes = function(a: Attempt, successes: number): boolean
			local want = wantsForehand(successes)
			return a.hit ~= nil and a.hit.shot == "basic" and inFarCourt(a.landing) and (want == nil or a.basicSide == want)
		end,
	}),
	drill({
		id = "clear",
		title = "ลูกเคลียร์ (Clear)",
		instruction = "กด Shift ค้างแล้วปล่อย เพื่อตีลูกเคลียร์ให้ลอยลึกไปท้ายคอร์ตฝั่งตรงข้าม",
		tip = "Hold the button a little longer for more power. Aim for the back two metres of their court.",
		keys = "Shift",
		feedSpec = { shot = "clear", y = 1.9, z = -2.5, charge = 0.5 },
		passes = function(a: Attempt): boolean
			return a.hit ~= nil and a.hit.shot == "clear" and a.landing ~= nil and inFarCourt(a.landing) and depth(a.landing) >= COURT.halfLength - 2
		end,
	}),
	drill({
		id = "drop",
		title = "ลูกหยอด (Drop)",
		instruction = "คลิกขวาค้างแล้วปล่อย เพื่อตีลูกหยอดให้ตกลงใกล้เน็ตฝั่งตรงข้าม",
		tip = "A drop is soft: a short charge, then let go. It should die just over the net.",
		keys = "Right click",
		feedSpec = { shot = "clear", y = 1.9, z = -2, charge = 0.4 },
		passes = function(a: Attempt): boolean
			return a.hit ~= nil and a.hit.shot == "drop" and a.landing ~= nil and inFarCourt(a.landing) and depth(a.landing) <= 3.2
		end,
	}),
	drill({
		id = "smash",
		title = "กระโดดตบ (Jump Smash)",
		instruction = "กด Space ค้างแล้วปล่อยเพื่อกระโดด แล้วคลิกซ้ายค้างปล่อยเพื่อตบ",
		tip = "Jump first, hit at the top. A smash from the ground is just a push.",
		keys = "Space + Left click",
		feedSpec = { shot = "clear", y = 1.9, z = -1.5, charge = 0.2 },
		passes = function(a: Attempt): boolean
			return a.hit ~= nil and a.hit.shot == "smash" and a.airborne == true and inFarCourt(a.landing)
		end,
	}),
	drill({
		id = "net",
		title = "ลูกหน้าเน็ต (Net Shot)",
		instruction = "กด Alt เพื่อตีลูกหน้าเน็ต ให้ลูกลงในคอร์ตฝั่งตรงข้าม",
		tip = "Reach forward and just kiss the shuttle over the tape. Gentle hands win the net.",
		keys = "Alt",
		feedSpec = { shot = "drop", y = 1.8, z = -0.8, charge = 0 },
		passes = function(a: Attempt): boolean
			return a.hit ~= nil and a.hit.shot == "net" and inFarCourt(a.landing)
		end,
	}),
	drill({
		id = "dive",
		title = "พุ่งรับและลุก (Dive & Get Up)",
		instruction = "กด C เพื่อพุ่งรับ แล้วกด C รัว ๆ เพื่อลุกขึ้น",
		tip = "Dive only for shuttles you cannot reach by running. Then mash the button to get back up fast.",
		keys = "C (mash)",
		feedSpec = { shot = "drop", y = 1.8, z = -1.5, charge = 0.3, flickX = -2.2 },
		passes = function(a: Attempt): boolean
			return a.dived == true and a.gotUp == true
		end,
	}),
	drill({
		id = "serve",
		title = "เสิร์ฟ (Serve)",
		instruction = "เสิร์ฟให้ลงกล่องทแยงมุม: คลิกขวา = เสิร์ฟสั้น, Shift = เสิร์ฟยาว",
		tip = "Serve to the diagonal box. Short serves stay low over the net, long serves go deep to the back line.",
		keys = "Right click / Shift",
		hint = hintOf("เสิร์ฟสั้นก่อน (คลิกขวา)", "เสิร์ฟยาว (Shift)", "เสิร์ฟได้ทั้งสองแบบ"),
		passes = function(a: Attempt, successes: number): boolean
			local shot: ShotType? = if a.hit then a.hit.shot else nil
			local short, long = shot == "serveShort", shot == "serveLong"
			if a.landing == nil or not (short or long) then
				return false
			end
			if (successes == 0 and not short) or (successes == 1 and not long) then
				return false
			end
			return isInServiceBox(a.landing, "far", a.court or "right")
		end,
	}),
} :: { Drill }

-- ---------- state machine ----------

function Drills.createTutorial(): Tutorial
	local drills = Drills.DRILLS
	local last = #drills
	local t: Tutorial
	local function progress(passed: boolean, message: string): Progress
		local d = t.current()
		return {
			index = t.index,
			drillId = d.id,
			successes = t.successes,
			needed = d.successesNeeded,
			attempts = t.attempts,
			passed = passed,
			done = t.done,
			message = message,
		}
	end
	local function advance()
		t.index += 1
		t.successes = 0
		t.attempts = 0
	end
	t = {
		drills = drills,
		index = 1,
		successes = 0,
		attempts = 0,
		done = false,
		current = function(): Drill
			return drills[math.min(t.index, last)]
		end,
		-- only the move drill marks a spot to walk to
		target = function(): Vec3?
			if t.done then
				return nil
			end
			local f = t.current().target
			return if f then f(t.successes) else nil
		end,
		recordAttempt = function(attempt: Attempt): Progress
			if t.done then
				return progress(false, "จบการฝึกแล้ว")
			end
			local d = t.current()
			t.attempts += 1
			if not d.passes(attempt, t.successes) then
				return progress(false, "ยังไม่ผ่าน ลองอีกครั้ง")
			end
			t.successes += 1
			if t.successes < d.successesNeeded then
				return progress(true, `ดีมาก! {t.successes}/{d.successesNeeded}`)
			end
			if t.index >= last then
				t.done = true
				return progress(true, "เยี่ยม! ผ่านครบทั้ง 8 ท่า")
			end
			advance()
			return progress(true, `ผ่านท่า {d.title}! ไปท่าต่อไป`)
		end,
		skip = function(): Progress
			if t.done then
				return progress(false, "จบการฝึกแล้ว")
			end
			local d = t.current()
			if t.index >= last then
				t.done = true
				return progress(false, `ข้ามท่า {d.title} — จบการฝึก`)
			end
			advance()
			return progress(false, `ข้ามท่า {d.title}`)
		end,
		replay = function(index: number): Progress
			t.index = math.max(1, math.min(last, math.floor(index)))
			t.successes = 0
			t.attempts = 0
			t.done = false
			return progress(false, `เริ่มท่า {t.current().title} ใหม่`)
		end,
	}
	return t
end

return Drills
