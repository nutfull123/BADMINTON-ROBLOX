--!strict
-- Career glue on a profile, pure: make and grow the character, enter a tournament, plan the next match for
-- MatchSession, record a finished match, finish or abandon the tournament (career points, coins, rackets).
-- Every function returns a new profile and never mutates its input; a refusal returns the input unchanged.
-- The server (Career.server) checks who may ask; this module checks what is allowed.
local Career = require("./Career")
local CareerEvents = require("./CareerEvents")
local CareerTuning = require("./CareerTuning")
local Economy = require("./Economy")
local Rules = require("./Rules")
local Sim = require("./Sim")
local Types = require("./Types")

type Entrant = Types.Entrant
type MatchEvent = Types.MatchEvent
type Profile = Economy.Profile
type Stats = Types.Stats
type TierId = Types.TierId
type Tournament = Types.Tournament

-- What a client sends to make or change a character.
export type Spec = { gender: string, body: string, speed: number, power: number, recovery: number, stamina: number }
export type Result = { ok: boolean, reason: string?, profile: Profile }
-- Who plays whom on which court, in MatchSession.start terms (court, humans and onEnd are added by the caller).
export type Plan = {
	match: Career.HumanMatch,
	format: any,
	doubles: boolean,
	botLevel: string,
	stats: { near: { Stats }, far: { Stats } },
	botNames: { near: { [number]: string }, far: { [number]: string } },
}
-- What happened, for the result card.
export type Report = {
	won: boolean,
	score: string,
	roundName: string,
	pointsEarned: number, -- stat points for this match
	totalPoints: number, -- the character's earned points after it
	finished: boolean, -- the tournament is over
	status: string, -- "playing" | "won" | "out"
	bonus: number, -- placement stat points (finished only)
	coins: number, -- placement coins (finished only)
	unlockedTier: TierId?, -- the next tier this opened
	rackets: { string }, -- rackets newly unlocked by winning the tournament
	abandoned: boolean,
}

local CareerFlow = {}

CareerFlow.NAME_MAX = 24

local FULL_FORMAT: Career.FullFormat = "3x15" -- semi-finals and final; earlier rounds are one game to 15
local MAX_EARNED = CareerTuning.MAX_EARNED_POINTS
local FORMATS: { [string]: any } = { ["1x15"] = Rules.FORMAT_1X15, ["3x15"] = Rules.FORMAT_3X15, ["3x21"] = Rules.FORMAT_3X21 }

local function refuse(p: Profile, reason: string): Result
	return { ok = false, reason = reason, profile = p }
end

local function isInt(x: any): boolean
	return type(x) == "number" and x == x and x % 1 == 0 and x >= 0 and x <= 10
end

-- The shape of a spec: known gender and body, four whole-number stats (the budget is checked against the character).
local function specStats(spec: any): (Stats?, string?)
	if type(spec) ~= "table" then
		return nil, "bad character"
	end
	for _, k in { "speed", "power", "recovery", "stamina" } do
		if not isInt(spec[k]) then
			return nil, `{k} must be a whole number from 0 to 10`
		end
	end
	local s: Stats = { gender = spec.gender, body = spec.body, speed = spec.speed, power = spec.power, recovery = spec.recovery, stamina = spec.stamina }
	local err = Sim.validateStats(s, 40) -- gender and body; the real budget comes after
	if err ~= nil then
		return nil, err
	end
	return s, nil
end

local function cleanName(name: string): string
	if utf8.len(name) == nil then
		return "Player"
	end
	local cut = utf8.offset(name, CareerFlow.NAME_MAX + 1)
	if cut ~= nil then
		name = string.sub(name, 1, cut - 1)
	end
	return if name == "" then "Player" else name
end

local function career(p: Profile): Types.CareerProgress
	return p.career or Career.newCareer()
end

function CareerFlow.budget(p: Profile): number
	local c = p.character
	return if c ~= nil then Economy.characterBudget(c) else Sim.STAT_BUDGET
end

-- The first character: 20 points. Refused when one exists already.
function CareerFlow.createCharacter(p: Profile, name: string, spec: any): Result
	if p.character ~= nil then
		return refuse(p, "you already have a character")
	end
	local stats, err = specStats(spec)
	if stats == nil then
		return refuse(p, err or "bad character")
	end
	err = Sim.validateStats(stats, Sim.STAT_BUDGET)
	if err ~= nil then
		return refuse(p, err)
	end
	local out = table.clone(p)
	out.character = { name = cleanName(name), stats = stats, earnedPoints = 0 }
	out.career = career(p)
	return { ok = true, reason = nil, profile = out }
end

-- Moves the character's stat points around (gender and body stay): within 20 + earned. Not during a tournament,
-- whose bracket holds the stats it started with.
function CareerFlow.updateStats(p: Profile, spec: any): Result
	local c = p.character
	if c == nil then
		return refuse(p, "make a character first")
	end
	if p.tournament ~= nil then
		return refuse(p, "finish or abandon the tournament first")
	end
	local stats, err = specStats(spec)
	if stats == nil then
		return refuse(p, err or "bad stats")
	end
	stats.gender, stats.body = c.stats.gender, c.stats.body
	err = Sim.validateStats(stats, Economy.characterBudget(c))
	if err ~= nil then
		return refuse(p, err)
	end
	local out = table.clone(p)
	out.character = { name = c.name, stats = stats, earnedPoints = c.earnedPoints }
	return { ok = true, reason = nil, profile = out }
end

-- Enters a tier in an event that fits the character; `seed` (from the server) draws the bracket and the bots.
function CareerFlow.enter(p: Profile, tier: any, event: any, seed: number): Result
	local c = p.character
	if c == nil then
		return refuse(p, "make a character first")
	end
	if p.tournament ~= nil then
		return refuse(p, "a tournament is already in progress")
	end
	local tierId: TierId? = nil
	for _, t in CareerTuning.TIERS do
		if t.id == tier then
			tierId = t.id
		end
	end
	if tierId == nil then
		return refuse(p, "unknown tier")
	end
	if not Career.canEnter(career(p), tierId) then
		return refuse(p, "that tier is locked: reach the semi-finals of the one before it")
	end
	local ev: MatchEvent? = nil
	for _, e: MatchEvent in CareerEvents.eventsFor(c.stats.gender) do
		if e == event then
			ev = e
		end
	end
	if ev == nil then
		return refuse(p, "that event does not fit your character")
	end
	if type(seed) ~= "number" or seed % 1 ~= 0 or seed < 0 or seed > 2 ^ 31 then
		return refuse(p, "bad seed")
	end
	local out = table.clone(p)
	out.tournament = Career.createTournament(tierId, ev, { name = c.name, stats = table.clone(c.stats) }, seed)
	out.career = career(p)
	return { ok = true, reason = nil, profile = out }
end

function CareerFlow.nextMatch(p: Profile): Career.HumanMatch?
	local t = p.tournament
	if t == nil then
		return nil
	end
	return Career.humanMatch(t, FULL_FORMAT)
end

-- Who is on court for the next match: the character (and the bot partner) near, the opponents far, with the
-- format of the round and the tier's bot level.
function CareerFlow.plan(p: Profile): Plan?
	local t = p.tournament
	local m = CareerFlow.nextMatch(p)
	if t == nil or m == nil then
		return nil
	end
	local mine: Entrant? = nil
	for _, e in t.entrants do
		if e.human then
			mine = e
		end
	end
	if mine == nil then
		return nil
	end
	local plan: Plan = {
		match = m,
		format = FORMATS[m.format],
		doubles = CareerEvents.isDoubles(t.event),
		botLevel = m.botLevel,
		stats = { near = {}, far = {} },
		botNames = { near = {}, far = {} },
	}
	for i, pl in mine.players do
		plan.stats.near[i] = table.clone(pl.stats)
		plan.botNames.near[i] = pl.name
	end
	for i, pl in m.opponent.players do
		plan.stats.far[i] = table.clone(pl.stats)
		plan.botNames.far[i] = pl.name
	end
	return plan
end

-- The bracket score from the character's side: every game when the result lists them (`gameScores`, near/far per
-- game), else just the last game.
export type MatchScore = { score: { near: number, far: number }, gameScores: { { near: number, far: number } }? }
function CareerFlow.scoreString(r: MatchScore, side: string): string
	local list: { { near: number, far: number } } = r.gameScores or { r.score }
	local parts: { string } = {}
	for _, g in list do
		table.insert(parts, if side == "near" then `{g.near}-{g.far}` else `{g.far}-{g.near}`)
	end
	return table.concat(parts, " ")
end

-- One to three games, each "15-11": what the bracket and its parser expect.
function CareerFlow.validScore(score: any): boolean
	if type(score) ~= "string" or #score > 40 then
		return false
	end
	local games = string.split(score, " ")
	if #games > 3 then
		return false
	end
	for _, g in games do
		if string.match(g, "^%d+%-%d+$") == nil then
			return false
		end
	end
	return true
end

local function placement(reached: number, rounds: number): Economy.Placement
	if reached >= rounds then
		return "champion"
	end
	return if reached == rounds - 1 then "finalist" else "out"
end

-- Ends a finished or abandoned tournament: career points, coins for the placement, rackets for a win, the next tier.
local function finish(p: Profile, t: Tournament, base: Report): (Profile, Report)
	local c = p.character :: Economy.Character
	local fin = Career.finishTournament(career(p), t)
	local owned = p.owned
	local rackets: { string } = {}
	if t.status == "won" then
		owned = Economy.unlock(p.owned, t.tier)
		for id in owned do
			if not p.owned[id] then
				table.insert(rackets, id)
			end
		end
		table.sort(rackets)
	end
	local coins = 0
	if fin.bonus > 0 then -- an abandoned tournament has no bonus, in points or coins
		coins = Economy.placementBonus(t.tier, placement(Career.roundReached(t), Career.roundCount(t)))
	end
	local earned = math.min(MAX_EARNED, c.earnedPoints + fin.bonus)
	local out = table.clone(p)
	out.character = { name = c.name, stats = c.stats, earnedPoints = earned }
	out.career = fin.career
	out.tournament = nil
	out.coins = Economy.award(p.coins, coins)
	out.owned = owned
	base.finished, base.status, base.bonus, base.coins = true, t.status, fin.bonus, coins
	base.unlockedTier, base.rackets, base.totalPoints = fin.unlocked, rackets, earned
	return out, base
end

-- Records the character's finished match in the bracket (`score` from their side, "15-11" or "13-15 15-9 15-12").
function CareerFlow.applyResult(p: Profile, won: boolean, score: string): (Result, Report?)
	local t, c = p.tournament, p.character
	local m = CareerFlow.nextMatch(p)
	if t == nil or c == nil or m == nil then
		return refuse(p, "no match to record"), nil
	end
	if not CareerFlow.validScore(score) then
		return refuse(p, "bad score"), nil
	end
	local earned = Career.matchPoints(m.botLevel, won)
	local total = math.min(MAX_EARNED, c.earnedPoints + earned)
	local recorded = Career.recordHumanResult(t, won, score)
	local report: Report = {
		won = won, score = score, roundName = m.roundName, pointsEarned = total - c.earnedPoints, totalPoints = total,
		finished = false, status = recorded.status, bonus = 0, coins = 0, unlockedTier = nil, rackets = {}, abandoned = false,
	}
	local out = table.clone(p)
	out.character = { name = c.name, stats = c.stats, earnedPoints = total }
	if recorded.status == "playing" then
		out.tournament = recorded
		return { ok = true, reason = nil, profile = out }, report
	end
	local finished, full = finish(out, recorded, report)
	return { ok = true, reason = nil, profile = finished }, full
end

-- Leaves the tournament: the round counts as lost, no bonus. The rest of the bracket is played out.
function CareerFlow.abandon(p: Profile): (Result, Report?)
	local t, c = p.tournament, p.character
	if t == nil or c == nil then
		return refuse(p, "no tournament"), nil
	end
	local m = CareerFlow.nextMatch(p)
	local report: Report = {
		won = false, score = "", roundName = if m then m.roundName else "", pointsEarned = 0, totalPoints = c.earnedPoints,
		finished = false, status = t.status, bonus = 0, coins = 0, unlockedTier = nil, rackets = {}, abandoned = true,
	}
	local finished, full = finish(p, Career.abandonTournament(t), report)
	return { ok = true, reason = nil, profile = finished }, full
end

return CareerFlow
