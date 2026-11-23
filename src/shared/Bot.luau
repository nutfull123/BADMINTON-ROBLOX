--!strict
-- Bot AI: reads the shuttle and the other players and returns an Intent. Port of the web repo's src/sim/bot.ts.
-- Pure Luau: no Roblox globals. Slots are 1-based (1 or 2); the bot only compares them to break ties.
local Physics = require("./Physics")
local Shots = require("./Shots")
local Tuning = require("./Tuning")
local Types = require("./Types")

type Intent = Types.Intent
type PlayerState = Types.PlayerState
type ShotType = Types.ShotType
type ShuttleState = Types.ShuttleState
type Side = Types.Side
type Vec3 = Types.Vec3

local COURT, predictLanding, stepShuttle = Physics.COURT, Physics.predictLanding, Physics.stepShuttle
local T = Tuning

export type BotLevel = "easy" | "medium" | "hard"

type LevelTuning = {
	reactionDelay: number,
	missChance: number,
	flickSpeed: number,
	allowAllShots: boolean,
	smashChanceOnHigh: number,
}

local Bot = {}

Bot.BOT_TUNING = table.freeze({
	baseDepth = 3.5, -- m behind the net when drifting back to base
	chargeStartDist = 4.2, -- m distance to shuttle at which charging starts
	releaseDist = 0.72, -- m distance to racketHead at which charge releases / shot fires
	highShuttleY = 2.05, -- m shuttle height threshold for clear / smash
	backCourtDepth = 3.0, -- m depth from net considered back/mid-back court for high shots
	netShotDepth = 2.1, -- m depth from net considered near the net
	netShotMaxY = 1.75, -- m max shuttle height for a net shot
	serveChargeDuration = 0.45, -- s bot holds serve charge before releasing
	serveFlickSpeed = 1.6, -- fallback racketVel.x magnitude to aim cross-court into diagonal service box
	serveTargetBoxX = 0.9, -- m lateral target inside receiver's diagonal service box
	shortServeChance = 0.65, -- probability of picking serveShort over serveLong
	dropBasicSplit = 0.5, -- probability of picking drop over basic on mid-court shots
	arriveThreshold = 0.08, -- m distance below which bot stops moving
	slowDownRadius = 0.5, -- m distance inside which move vector scales down smoothly
	velEpsilon = 1e-4, -- m/s threshold below which velocity / speed counts as zero (dead shuttle)
	missRacketOffset = 1.8, -- racket offset when bot rolls a miss (aims off target)
	-- Doubles (only used when BotContext.partner is set)
	doublesShortServeChance = 0.85, -- probability of picking serveShort when serving in doubles
	doublesLiftVy = 5, -- m/s shuttle vel.y above which a hit counts as a lift (the hitter's side is defending)
	doublesFrontDepth = 2.4, -- m behind the net of the front player in front-and-back
	doublesBackDepth = 4.6, -- m behind the net of the back player in front-and-back
	doublesFrontBackX = 0.6, -- m sideways offset of each partner in front-and-back (opposite sides)
	doublesSideDepth = 3.6, -- m behind the net of both players in side-by-side
	doublesSideX = 1.5, -- m from the centre line of each player in side-by-side
	doublesFasterMargin = 0.5, -- s of arrival time by which one partner is clearly faster and takes any shuttle
	doublesFlightStep = 1 / 60, -- s step when timing the shuttle's flight to the floor
	doublesFlightMax = 6, -- s longest flight timed
	easy = table.freeze({
		reactionDelay = 0.45,
		missChance = 0.30,
		flickSpeed = 0,
		allowAllShots = false,
		smashChanceOnHigh = 0,
	}) :: LevelTuning,
	medium = table.freeze({
		reactionDelay = 0.25,
		missChance = 0.12,
		flickSpeed = 1.4,
		allowAllShots = true,
		smashChanceOnHigh = 0.45,
	}) :: LevelTuning,
	hard = table.freeze({
		reactionDelay = 0.12,
		missChance = 0.04,
		flickSpeed = 2.8,
		allowAllShots = true,
		smashChanceOnHigh = 0.85,
	}) :: LevelTuning,
})
local BOT_TUNING = Bot.BOT_TUNING

local function cfgOf(level: BotLevel): LevelTuning
	if level == "easy" then
		return BOT_TUNING.easy
	elseif level == "medium" then
		return BOT_TUNING.medium
	end
	return BOT_TUNING.hard
end

export type Bot = {
	level: BotLevel,
	rng: () -> number,
	lastVelZSign: number,
	cachedLanding: Vec3?,
	reactionTimer: number,
	willMiss: boolean,
	plannedShot: ShotType?,
	chargeTime: number,
	hasReleasedThisRally: boolean,
	serveTimer: number,
	serveChoice: ("serveShort" | "serveLong")?,
	-- doubles only (singles leaves these at their defaults)
	owns: boolean, -- this bot plays the incoming shuttle (decided once, when it is hit)
	attacking: boolean, -- this side is attacking (front-and-back) rather than defending (side-by-side)
	firstShot: boolean, -- no shuttle flight seen yet this rally, so the next incoming one is the serve
	receiverLatch: boolean, -- ctx.receiving as seen while the shuttle was held for the serve
	hold: boolean, -- stand still (serve stage, or sitting out the serve as the receiver's partner)
}

local function clamp(v: number, lo: number, hi: number): number
	return math.min(hi, math.max(lo, v))
end
local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end
local function sgnOf(s: Side): number
	return if s == "near" then 1 else -1
end
local function sign(n: number): number
	return if n > 0 then 1 elseif n < 0 then -1 else 0
end
local function hypot2(x: number, z: number): number
	return math.sqrt(x * x + z * z)
end
local function hypot3(x: number, y: number, z: number): number
	return math.sqrt(x * x + y * y + z * z)
end

-- rng defaults to a clock-seeded generator (the web's Math.random); tests pass a scripted one.
function Bot.createBot(level: BotLevel, rng: (() -> number)?): Bot
	return {
		level = level,
		rng = rng or Shots.defaultRandom,
		lastVelZSign = 0,
		cachedLanding = nil,
		reactionTimer = 0,
		willMiss = false,
		plannedShot = nil,
		chargeTime = 0,
		hasReleasedThisRally = false,
		serveTimer = 0,
		serveChoice = nil,
		owns = true,
		attacking = true,
		firstShot = true,
		receiverLatch = false,
		hold = false,
	}
end

local function emptyIntent(): Intent
	return {
		move = { x = 0, z = 0 },
		racket = { x = 0, y = 0 },
		racketVel = { x = 0, y = 0 },
		charging = nil,
		chargeTime = 0,
		release = nil,
		basicSwing = nil,
		jumpCharge = 0,
		jumpRelease = false,
		dive = false,
		netShot = false,
	}
end

local function computeRacketAim(me: PlayerState, target: Vec3, serving: boolean): { x: number, y: number }
	local sgn = sgnOf(me.side)
	local h = T.heightOf(me.stats)
	local lateral = T.REACH_LATERAL_BASE + T.REACH_LATERAL_PER_M * (h - T.HEIGHT_REF)
	local top = h * T.RACKET_TOP_FACTOR + T.RACKET_TOP_OFFSET
	local rx = clamp(((target.x - me.pos.x) * sgn) / lateral, -1, 1)
	local desiredY = if serving then math.min(target.y, T.SERVE_MAX_CONTACT) else target.y
	local ry = clamp(((desiredY - me.pos.y - T.RACKET_LOW) / (top - T.RACKET_LOW)) * 2 - 1, -1, 1)
	return { x = rx, y = ry }
end

local function chooseShotForSituation(bot: Bot, me: PlayerState, shuttle: ShuttleState, landing: Vec3?): ShotType
	local cfg = cfgOf(bot.level)
	local sgn = sgnOf(me.side)
	local refZ = if landing then sgn * landing.z else sgn * shuttle.pos.z
	local high = shuttle.pos.y >= BOT_TUNING.highShuttleY

	if not cfg.allowAllShots then
		-- Easy level: only clear and basic
		return if high or refZ >= BOT_TUNING.backCourtDepth then "clear" else "basic"
	end

	-- Low near net -> netShot
	if refZ < BOT_TUNING.netShotDepth and shuttle.pos.y <= BOT_TUNING.netShotMaxY then
		return "net"
	end

	-- High shuttle near back (or mid-back) -> smash or clear
	if high or refZ >= BOT_TUNING.backCourtDepth then
		return if bot.rng() < cfg.smashChanceOnHigh then "smash" else "clear"
	end

	-- Otherwise drop or basic
	return if bot.rng() < BOT_TUNING.dropBasicSplit then "drop" else "basic"
end

local function computeServeFlickX(me: PlayerState, shuttle: ShuttleState, serveChoice: "serveShort" | "serveLong", chargeTime: number): number
	local sgn = sgnOf(me.side)
	local charge = clamp(chargeTime / T.CHARGE_FULL_TIME, 0, 1)
	local targetDepth = if serveChoice == "serveShort"
		then COURT.shortServiceLine + lerp(T.SERVE_SHORT_PAST_LINE_MIN, T.SERVE_SHORT_PAST_LINE_MAX, charge)
		else COURT.halfLength - lerp(T.SERVE_LONG_FROM_LINE_MIN, T.SERVE_LONG_FROM_LINE_MAX, charge)
	local forwardDist = math.max(1, sgn * shuttle.pos.z + targetDepth)
	local targetWorldXDir = if me.pos.x >= 0 then -1 else 1
	local targetWorldX = targetWorldXDir * BOT_TUNING.serveTargetBoxX
	local dx = targetWorldX - shuttle.pos.x
	local az = math.atan2(sgn * dx, forwardDist)
	local flickX = clamp(az / T.FLICK_MAX_ANGLE, -1, 1) * T.FLICK_FULL
	if math.abs(flickX) > BOT_TUNING.velEpsilon then
		return flickX
	end
	return sgn * targetWorldXDir * BOT_TUNING.serveFlickSpeed
end

-- Where the incoming shuttle will come down (the shuttle itself if no landing is known on this side).
local function landingFor(bot: Bot, sgn: number, shuttle: ShuttleState): Vec3
	local c = bot.cachedLanding
	if c and sgn * c.z > 0 then
		return c
	end
	return shuttle.pos
end

-- ---------- doubles helpers ----------
-- Both partners run these on the same positions, so they take opposite roles and exactly one claims a shuttle.
-- shortcut: ties break by slot, so two partners with the same slot and position would both claim; upgrade if slots stop being unique.

local function topSpeedOf(p: PlayerState): number
	return T.BASE_TOP_SPEED * (1 + ((p.stats.speed - T.STAT_MAX / 2) / (T.STAT_MAX / 2)) * T.SPEED_STAT_SPAN) * T.BODY_SPEED[p.stats.body]
end

-- The lower-x partner of a pair (left in side-by-side).
local function isLow(a: PlayerState, b: PlayerState): boolean
	return a.pos.x < b.pos.x or (a.pos.x == b.pos.x and a.slot < b.slot)
end
-- The partner nearer the net (front in front-and-back).
local function isFront(a: PlayerState, b: PlayerState): boolean
	local za, zb = math.abs(a.pos.z), math.abs(b.pos.z)
	return za < zb or (za == zb and a.slot < b.slot)
end

-- Seconds the shuttle takes to reach the floor (or net) from `s`.
local function flightTime(s: ShuttleState): number
	local step = BOT_TUNING.doublesFlightStep
	local t = 0
	while t < BOT_TUNING.doublesFlightMax do
		local r = stepShuttle(s, step)
		if r.event.kind ~= "none" then
			return t + step
		end
		s = r.state
		t += step
	end
	return BOT_TUNING.doublesFlightMax
end

-- Where a partner stands while the other one plays the shuttle: front-and-back when attacking (opposite
-- sides, so the pair covers the open court), side-by-side when defending.
local function formationSpot(me: PlayerState, mate: PlayerState, attacking: boolean): Vec3
	local sgn = sgnOf(me.side)
	if not attacking then
		return { x = (if isLow(me, mate) then -1 else 1) * BOT_TUNING.doublesSideX, y = 0, z = sgn * BOT_TUNING.doublesSideDepth }
	end
	local front = isFront(me, mate)
	local side: number
	if math.abs(mate.pos.x) > BOT_TUNING.arriveThreshold then
		side = -sign(mate.pos.x)
	else
		side = if front then -1 else 1
	end
	return {
		x = side * BOT_TUNING.doublesFrontBackX,
		y = 0,
		z = sgn * (if front then BOT_TUNING.doublesFrontDepth else BOT_TUNING.doublesBackDepth),
	}
end

-- Should `me` play the shuttle coming down at `land`? Whoever can reach it in time and the other cannot; else the clearly
-- faster one; else the one whose zone it is (left/right in side-by-side, front/back in front-and-back).
local function claims(me: PlayerState, mate: PlayerState, land: Vec3, flight: number, frontBack: boolean): boolean
	local sgn = sgnOf(me.side)
	local contactZ = land.z + sgn * T.RACKET_FORWARD
	local function eta(p: PlayerState): number
		if p.action == "down" then
			return math.huge
		end
		return hypot2(land.x - p.pos.x, contactZ - p.pos.z) / topSpeedOf(p)
	end
	local tMe, tMate = eta(me), eta(mate)
	local canMe, canMate = tMe <= flight, tMate <= flight
	if canMe ~= canMate then
		return canMe
	end
	if math.abs(tMe - tMate) > BOT_TUNING.doublesFasterMargin then
		return tMe < tMate
	end
	if frontBack then
		local mid = (math.abs(me.pos.z) + math.abs(mate.pos.z)) / 2 -- zones split halfway between the partners
		return isFront(me, mate) == (sgn * land.z < mid)
	end
	return isLow(me, mate) == (land.x <= (me.pos.x + mate.pos.x) / 2)
end

-- World-x direction (-1, 0, 1) to flick from contact point `fromX`: away from the only opponent in singles;
-- in doubles toward the middle of the widest gap between the opponents and the side lines.
local function aimDirX(opps: { PlayerState }, fromX: number): number
	if #opps < 2 then
		return if opps[1].pos.x >= 0 then -1 else 1
	end
	local edge = COURT.halfWidthDoubles
	local inner: { number } = {}
	for _, o in opps do
		table.insert(inner, clamp(o.pos.x, -edge, edge))
	end
	table.sort(inner)
	local xs: { number } = { -edge }
	for _, x in inner do
		table.insert(xs, x)
	end
	table.insert(xs, edge)
	local widest, centre = 0, 0
	for i = 2, #xs do
		if xs[i] - xs[i - 1] > widest then
			widest = xs[i] - xs[i - 1]
			centre = (xs[i] + xs[i - 1]) / 2
		end
	end
	return sign(centre - fromX)
end

-- What the bot knows about the others on court. Singles: partner nil, one opponent.
-- receiving: this bot is the designated receiver of the current serve (only it may return the serve).
export type BotContext = {
	partner: PlayerState?,
	opponents: { PlayerState },
	serving: boolean,
	receiving: boolean,
}

-- Singles: no partner, one opponent; the bot receives every serve it does not make.
function Bot.solo(opponent: PlayerState, serving: boolean): BotContext
	return { partner = nil, opponents = { opponent }, serving = serving, receiving = not serving }
end

function Bot.botIntent(bot: Bot, me: PlayerState, ctx: BotContext, shuttle: ShuttleState, dt: number): Intent
	local mate = ctx.partner -- nil in singles: every doubles branch below is skipped
	local serving = ctx.serving
	local intent = emptyIntent()
	local sgn = sgnOf(me.side)
	local cfg = cfgOf(bot.level)

	-- If down after a dive, mash dive to get up
	if me.action == "down" then
		intent.dive = true
		return intent
	end

	-- ---------- SERVING ----------
	if serving then
		bot.lastVelZSign = 0
		bot.hasReleasedThisRally = false
		local choice: ("serveShort" | "serveLong")? = bot.serveChoice
		if not choice then
			local shortChance = if mate then BOT_TUNING.doublesShortServeChance else BOT_TUNING.shortServeChance
			choice = if not cfg.allowAllShots or bot.rng() < shortChance then "serveShort" else "serveLong"
			bot.serveChoice = choice
			bot.serveTimer = 0
		end
		local aim = computeRacketAim(me, shuttle.pos, true)
		intent.racket = aim
		bot.serveTimer += dt

		if bot.serveTimer >= BOT_TUNING.serveChargeDuration then
			local flickLocalX = computeServeFlickX(me, shuttle, choice :: "serveShort" | "serveLong", bot.serveTimer)
			intent.release = choice
			intent.chargeTime = bot.serveTimer
			intent.racketVel = { x = flickLocalX, y = 0 }
			bot.serveChoice = nil
			bot.serveTimer = 0
		else
			intent.charging = choice
			intent.chargeTime = bot.serveTimer
		end
		return intent
	end

	bot.serveChoice = nil
	bot.serveTimer = 0

	-- ---------- DEAD SHUTTLE RESET & NEW-HIT DETECTION ----------
	local speed = hypot3(shuttle.vel.x, shuttle.vel.y, shuttle.vel.z)
	if speed <= BOT_TUNING.velEpsilon then
		bot.lastVelZSign = 0
		bot.hasReleasedThisRally = false
		bot.cachedLanding = nil
		bot.plannedShot = nil
		bot.chargeTime = 0
		bot.firstShot = true -- the shuttle is held for a serve: the next flight is the serve
		bot.receiverLatch = ctx.receiving
		bot.hold = mate ~= nil
	end

	local velZSign = if math.abs(shuttle.vel.z) > BOT_TUNING.velEpsilon then sign(shuttle.vel.z) else 0
	-- Shuttle is coming toward `me` when sgn * shuttle.vel.z > 0
	local incoming = sgn * shuttle.vel.z > 0

	if velZSign ~= 0 and velZSign ~= bot.lastVelZSign then
		bot.lastVelZSign = velZSign
		bot.hold = false
		-- A lift (shuttle going up) hands the attack to the side that did not hit it.
		bot.attacking = (shuttle.vel.y > BOT_TUNING.doublesLiftVy) == incoming
		if incoming then
			bot.cachedLanding = predictLanding(shuttle)
			bot.reactionTimer = cfg.reactionDelay
			bot.willMiss = bot.rng() < cfg.missChance
			bot.plannedShot = chooseShotForSituation(bot, me, shuttle, bot.cachedLanding)
			bot.chargeTime = 0
			bot.hasReleasedThisRally = false
			if mate then
				-- Decided once, from one snapshot both partners see, so exactly one of two bots goes for it. The serve goes
				-- to the designated receiver only; its partner holds its spot.
				local mayReturn = ctx.receiving or bot.receiverLatch
				if bot.firstShot then
					bot.owns = mayReturn
				else
					bot.owns = claims(me, mate, landingFor(bot, sgn, shuttle), flightTime(shuttle), bot.attacking)
				end
				bot.hold = bot.firstShot and not mayReturn
			end
		else
			bot.cachedLanding = nil
			bot.plannedShot = nil
			bot.chargeTime = 0
			bot.hasReleasedThisRally = false
		end
		bot.firstShot = false
	end

	-- ---------- MOVEMENT ----------
	local basePos: Vec3 = if mate then formationSpot(me, mate, bot.attacking) else { x = 0, y = 0, z = sgn * BOT_TUNING.baseDepth }
	local moveTarget: Vec3 = if bot.hold then me.pos else basePos

	if incoming and not bot.hasReleasedThisRally and bot.owns then
		if bot.reactionTimer > 0 then
			bot.reactionTimer = math.max(0, bot.reactionTimer - dt)
		end
		if bot.reactionTimer <= 0 then
			local land = landingFor(bot, sgn, shuttle)
			-- Stand slightly behind the shuttle's contact point so the racket plane (RACKET_FORWARD in front) meets it
			moveTarget = {
				x = land.x,
				y = 0,
				z = land.z + sgn * T.RACKET_FORWARD,
			}
		else
			-- Still in reaction delay: stand still
			moveTarget = me.pos
		end
	end

	local dx = moveTarget.x - me.pos.x
	local dz = moveTarget.z - me.pos.z
	local distToTarget = hypot2(dx, dz)
	if distToTarget > BOT_TUNING.arriveThreshold then
		local scale = math.min(1, distToTarget / BOT_TUNING.slowDownRadius)
		intent.move = {
			x = clamp((dx / distToTarget) * scale, -1, 1),
			z = clamp((dz / distToTarget) * scale, -1, 1),
		}
	end

	-- ---------- RACKET AIM & SHOTS ----------
	local aim = computeRacketAim(me, shuttle.pos, false)
	if incoming and bot.willMiss then
		-- Aim racket off target so the swing misses
		intent.racket = {
			x = if aim.x >= 0 then clamp(aim.x - BOT_TUNING.missRacketOffset, -1, 1) else clamp(aim.x + BOT_TUNING.missRacketOffset, -1, 1),
			y = if aim.y >= 0 then clamp(aim.y - BOT_TUNING.missRacketOffset, -1, 1) else clamp(aim.y + BOT_TUNING.missRacketOffset, -1, 1),
		}
	else
		intent.racket = aim
	end

	if incoming and bot.owns and bot.reactionTimer <= 0 and not bot.hasReleasedThisRally then
		local shot: ShotType = bot.plannedShot or chooseShotForSituation(bot, me, shuttle, bot.cachedLanding)
		bot.plannedShot = shot

		-- Predict racket head world position for this frame's aim
		local h = T.heightOf(me.stats)
		local lateral = T.REACH_LATERAL_BASE + T.REACH_LATERAL_PER_M * (h - T.HEIGHT_REF)
		local top = h * T.RACKET_TOP_FACTOR + T.RACKET_TOP_OFFSET
		local expectedHead: Vec3 = {
			x = me.pos.x + sgn * intent.racket.x * lateral,
			y = T.RACKET_LOW + (top - T.RACKET_LOW) * ((intent.racket.y + 1) / 2) + me.pos.y,
			z = me.pos.z - sgn * T.RACKET_FORWARD,
		}

		local distToShuttle = hypot3(shuttle.pos.x - expectedHead.x, shuttle.pos.y - expectedHead.y, shuttle.pos.z - expectedHead.z)
		local nextPos: Vec3 = {
			x = shuttle.pos.x + shuttle.vel.x * dt,
			y = shuttle.pos.y + shuttle.vel.y * dt,
			z = shuttle.pos.z + shuttle.vel.z * dt,
		}
		local nextDist = hypot3(nextPos.x - expectedHead.x, nextPos.y - expectedHead.y, nextPos.z - expectedHead.z)

		local isChargeable = shot == "clear" or shot == "smash" or shot == "drop"
		local closeEnoughToSwing = distToShuttle <= BOT_TUNING.releaseDist or nextDist <= BOT_TUNING.releaseDist

		-- Flick away from the opponent (singles) or into the widest gap between the opponents (doubles)
		local awayWorldX = aimDirX(ctx.opponents, shuttle.pos.x)
		local flickX = if cfg.flickSpeed > 0 then sgn * awayWorldX * cfg.flickSpeed else 0

		if closeEnoughToSwing then
			intent.racketVel = { x = flickX, y = 0 }
			if isChargeable then
				local finalCharge = bot.chargeTime + dt
				intent.release = shot
				intent.chargeTime = finalCharge
				intent.charging = nil
			elseif shot == "net" then
				intent.netShot = true
			else
				intent.basicSwing = if intent.racket.x >= 0 then "forehand" else "backhand"
			end
			bot.hasReleasedThisRally = true
			bot.chargeTime = 0
		elseif isChargeable and distToShuttle <= BOT_TUNING.chargeStartDist then
			bot.chargeTime += dt
			intent.charging = shot
			intent.chargeTime = bot.chargeTime
		end
	end

	return intent
end

return Bot
