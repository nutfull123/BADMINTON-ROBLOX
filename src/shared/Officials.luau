--!strict
-- The umpire's calls, line judges with human error and VAR (instant review). Pure Luau, no Roblox globals.
-- Wording follows BWF umpire calls. All randomness comes through an rng argument (() -> 0..1).
local Physics = require("./Physics")
local Rally = require("./Rally")
local Rules = require("./Rules")
local Types = require("./Types")

type MatchState = Types.MatchState
type RallyResult = Rally.RallyResult
type ServiceCourt = Types.ServiceCourt
type Side = Types.Side
type Vec3 = Types.Vec3

export type Call = "in" | "out"
-- Where the shuttle landed: `side` is the half it landed in (default: from the sign of z); `serve` + `court` judge it
-- against that side's service box instead of the whole court (court = the SERVER's court, as Rally.judgeFloor takes it).
export type LineCtx = { doubles: boolean, side: Side?, serve: boolean?, court: ServiceCourt? }
export type Challenges = { near: number, far: number }
export type ReviewView = { landing: Vec3, line: string, distanceMm: number, verdict: "IN" | "OUT" }

local Officials = {}

-- Numbers kept here, not in Tuning, because this module owns its own file only.
Officials.LINE_SURE_M = 0.04 -- a line judge is never wrong beyond 4 cm from the line
Officials.LINE_MAX_ERROR = 0.10 -- chance of a wrong call with the shuttle right on the line
Officials.CHALLENGES_PER_GAME = 2

local function other(s: Side): Side
	return if s == "near" then "far" else "near"
end

-- ---------- umpire ----------

local function word(n: number): string
	return if n == 0 then "Love" else tostring(n)
end

-- Server's score first: "11, 9", "Love, 3", "5 all", "Love all".
local function scoreCall(m: MatchState): string
	local s, r = m.score[m.server], m.score[other(m.server)]
	if s == r then
		return if s == 0 then "Love all" else `{s} all`
	end
	return `{word(s)}, {word(r)}`
end

Officials.scoreCall = scoreCall

function Officials.opening(_match: MatchState): string
	return "Love all, play"
end

local SIDES: { Side } = { "near", "far" }

-- "Match point" if either side would win the match with the next point, else "Game point" if it would win the game.
local function pointCall(m: MatchState): string?
	local game = false
	for _, side: Side in SIDES do
		local n = Rules.awardRally(m, side)
		if #n.completedGames > #m.completedGames then
			if n.winner ~= nil then
				return "Match point"
			end
			game = true
		end
	end
	return if game then "Game point" else nil
end

function Officials.calls(before: MatchState, after: MatchState, result: RallyResult): { string }
	local out: { string } = {}
	if before.winner ~= nil then
		return out
	end
	if result.reason == "fault" or result.reason == "serve-fault" then
		table.insert(out, "Fault")
	end
	if #after.completedGames > #before.completedGames then
		table.insert(out, `Game won by {result.winner}`)
		table.insert(out, if after.winner ~= nil then `Match won by {after.winner}` else "Love all, play")
		return out
	end
	if after.server ~= before.server then
		table.insert(out, "Service over")
	end
	table.insert(out, scoreCall(after))
	local p = pointCall(after)
	if p then
		table.insert(out, p)
	end
	if after.intervalNow then
		table.insert(out, "Interval")
	end
	return out
end

-- ---------- lines ----------

type Edge = { name: string, x1: number, z1: number, x2: number, z2: number }

-- The lines that matter for this call, as world-axis segments. The net edge of the court is not a line.
local function edges(at: Vec3, ctx: LineCtx): { Edge }
	local side: Side = ctx.side or (if at.z >= 0 then "near" else "far")
	local sgn = if side == "near" then 1 else -1
	local doubles = ctx.doubles
	if ctx.serve == true then
		local b = Physics.serviceBox(side, ctx.court or "right", doubles)
		local outerX = if b.xMin == 0 then b.xMax else b.xMin
		local shortZ = if side == "near" then b.zMin else b.zMax
		local backZ = if side == "near" then b.zMax else b.zMin
		return {
			{ name = "centre line", x1 = 0, z1 = b.zMin, x2 = 0, z2 = b.zMax },
			{ name = "side line", x1 = outerX, z1 = b.zMin, x2 = outerX, z2 = b.zMax },
			{ name = "short service line", x1 = b.xMin, z1 = shortZ, x2 = b.xMax, z2 = shortZ },
			{ name = if doubles then "long service line" else "back line", x1 = b.xMin, z1 = backZ, x2 = b.xMax, z2 = backZ },
		}
	end
	local c = Physics.COURT
	local w = if doubles then c.halfWidthDoubles else c.halfWidthSingles
	local back = sgn * c.halfLength
	return {
		{ name = "side line", x1 = -w, z1 = 0, x2 = -w, z2 = back },
		{ name = "side line", x1 = w, z1 = 0, x2 = w, z2 = back },
		{ name = "back line", x1 = -w, z1 = back, x2 = w, z2 = back },
	}
end

local function clamp(v: number, lo: number, hi: number): number
	return math.min(hi, math.max(lo, v))
end

-- Distance in metres from the landing point to the nearest relevant line, and that line's name.
function Officials.nearestLine(at: Vec3, ctx: LineCtx): (number, string)
	local best, name = math.huge, ""
	for _, e in edges(at, ctx) do
		local px = clamp(at.x, math.min(e.x1, e.x2), math.max(e.x1, e.x2))
		local pz = clamp(at.z, math.min(e.z1, e.z2), math.max(e.z1, e.z2))
		local d = math.sqrt((at.x - px) ^ 2 + (at.z - pz) ^ 2)
		if d < best then
			best, name = d, e.name
		end
	end
	return best, name
end

-- Always right beyond LINE_SURE_M from the line; wrong with a probability rising linearly to LINE_MAX_ERROR at 0 cm.
function Officials.lineCall(at: Vec3, truth: Call, ctx: LineCtx, rng: () -> number): Call
	local d = Officials.nearestLine(at, ctx)
	if d >= Officials.LINE_SURE_M then
		return truth
	end
	local pWrong = Officials.LINE_MAX_ERROR * (1 - d / Officials.LINE_SURE_M)
	if rng() < pWrong then
		return if truth == "in" then "out" else "in"
	end
	return truth
end

-- ---------- VAR ----------

function Officials.newChallenges(): Challenges
	return { near = Officials.CHALLENGES_PER_GAME, far = Officials.CHALLENGES_PER_GAME }
end

-- A new game gives both sides their challenges back; otherwise the counts carry on.
function Officials.rollover(state: Challenges, before: MatchState, after: MatchState): Challenges
	return if #after.completedGames > #before.completedGames then Officials.newChallenges() else state
end

-- A side with no challenges left cannot challenge: the state is returned unchanged and nothing is overturned.
function Officials.challenge(state: Challenges, side: Side, call: Call, truth: Call): { state: Challenges, overturned: boolean }
	if state[side] <= 0 then
		return { state = state, overturned = false }
	end
	local overturned = call ~= truth
	local n: Challenges = table.clone(state)
	if not overturned then
		n[side] -= 1
	end
	return { state = n, overturned = overturned }
end

-- What the replay screen shows. ctx defaults to a singles, whole-court call on the half the shuttle landed in.
function Officials.reviewView(at: Vec3, truth: Call, ctx: LineCtx?): ReviewView
	local d, line = Officials.nearestLine(at, ctx or { doubles = false })
	return {
		landing = { x = at.x, y = at.y, z = at.z },
		line = line,
		distanceMm = math.floor(d * 1000 + 0.5),
		verdict = if truth == "in" then "IN" else "OUT",
	}
end

return Officials
