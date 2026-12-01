--!strict
-- Lead contract between the match server (src/server/Match*) and the match client (src/client/Match*).
-- Remote names, message shapes, and the server's check of client intents (a trust boundary).
local Officials = require("./Officials")
local Types = require("./Types")

type Intent = Types.Intent
type ShotType = Types.ShotType
type Side = Types.Side

local MatchProtocol = {}

-- Children of ReplicatedStorage.Remotes, created by the server.
MatchProtocol.REMOTES = table.freeze({
	input = "MatchInput", -- UnreliableRemoteEvent, client -> server: (seq: number, intent: Intent), sent every frame in a match
	state = "MatchState", -- RemoteEvent, server -> client: (MatchView), on every change of score, phase or gear
	ended = "MatchEnded", -- RemoteEvent, server -> client: (MatchResult)
	request = "MatchRequest", -- RemoteFunction, client -> server: (Request) -> { ok: boolean, reason: string? }
	review = "MatchReview", -- RemoteEvent, server -> client: (ReviewMessage), a 3 s video review after a challenge
})

MatchProtocol.INPUT_HZ = 60 -- client send rate
MatchProtocol.MAX_CHARGE_SECONDS = 3
MatchProtocol.MAX_JUMP_SECONDS = 1.5
MatchProtocol.IDLE_AFTER = 0.5 -- s without input before a player's intent is the idle one

export type Phase = "waiting" | "serve" | "rally" | "point" | "ended"

-- Practice with the coach: the current drill as the HUD shows it (Thai instruction and hint, English coach tip).
export type Drill = {
	index: number, -- 1-based
	total: number,
	title: string,
	instruction: string,
	hint: string?,
	tip: string,
	successes: number,
	needed: number,
	message: string?, -- feedback on the last attempt, for a moment
	done: boolean, -- all drills finished: the HUD shows the "Practice complete" card
}

-- What a client needs for the HUD. Positions travel through the replicated parts, not this message.
export type MatchView = {
	matchId: string,
	court: number?, -- Venue court id the match is on (the camera centres on it)
	you: { side: Side, slot: number, stats: Types.Stats? }, -- stats: your body (height) for aiming from the camera
	score: { near: number, far: number },
	games: { near: number, far: number },
	server: Side,
	phase: Phase,
	lastPoint: { winner: Side, reason: string }?,
	racket: { name: string, condition: number, broken: boolean }?, -- your active racket
	spares: number, -- intact spares left in your bag
	shuttle: number, -- shuttle condition 0..100
	caption: string?, -- the umpire's words for this change; sent once, the HUD shows it as a subtitle
	call: { verdict: "IN" | "OUT", challengeable: boolean }?, -- the official line call of the last point, until the next serve
	challenges: { near: number, far: number }?, -- challenges left this game
	mode: ("match" | "practice")?, -- nil means "match"; a practice view has no real score, the HUD shows `drill` instead
	drill: Drill?, -- practice only
	doubles: boolean?, -- nil means singles
	partner: string?, -- doubles: your partner's name
	opponents: { string }?, -- the other side's names (one in singles, two in doubles)
}

-- landing is in court metres (x across, z along, y = 0); the client places it with Venue.court(court) and Venue.SCALE
export type ReviewMessage = { court: number, review: Officials.ReviewView }

export type MatchResult = {
	matchId: string,
	won: boolean,
	score: { near: number, far: number }, -- final game score
	games: { near: number, far: number },
	coins: number, -- coins earned
	card: boolean?, -- false: another screen shows this result (the career card), the HUD shows none
}

-- "newShuttle": ask for a new shuttle before the next serve; "leave": forfeit and leave the court; "challenge": ask
-- for a review of the last line call (only within 5 s of a call whose `challengeable` was true); "skip": practice
-- only, skip the current drill.
export type Request = { kind: "newShuttle" } | { kind: "leave" } | { kind: "challenge" } | { kind: "skip" }

local SHOTS: { [string]: true } = {
	basic = true,
	smash = true,
	drop = true,
	clear = true,
	net = true,
	serveShort = true,
	serveLong = true,
}

local function num(v: any, lo: number, hi: number): number?
	if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then
		return nil
	end
	return math.clamp(v, lo, hi)
end

local function pair(v: any, keyA: string, keyB: string, lo: number, hi: number): { [string]: number }?
	if type(v) ~= "table" then
		return nil
	end
	local a, b = num(v[keyA], lo, hi), num(v[keyB], lo, hi)
	if a == nil or b == nil then
		return nil
	end
	return { [keyA] = a, [keyB] = b }
end

local function shot(v: any): (boolean, ShotType?)
	if v == nil then
		return true, nil
	end
	if type(v) == "string" and SHOTS[v] then
		return true, v :: ShotType
	end
	return false, nil
end

-- Rebuilds an Intent from untrusted client data: every field typed and clamped, unknown fields dropped.
-- Returns nil when the shape is wrong, so the server keeps the player's previous (or idle) intent.
function MatchProtocol.sanitizeIntent(raw: any): Intent?
	if type(raw) ~= "table" then
		return nil
	end
	local move = pair(raw.move, "x", "z", -1, 1)
	local racket = pair(raw.racket, "x", "y", -1, 1)
	local racketVel = pair(raw.racketVel, "x", "y", -50, 50)
	local okC, charging = shot(raw.charging)
	local okR, release = shot(raw.release)
	local chargeTime = num(raw.chargeTime, 0, MatchProtocol.MAX_CHARGE_SECONDS)
	local jumpCharge = num(raw.jumpCharge, 0, MatchProtocol.MAX_JUMP_SECONDS)
	local basic = raw.basicSwing
	if basic ~= nil and basic ~= "forehand" and basic ~= "backhand" then
		return nil
	end
	if
		move == nil
		or racket == nil
		or racketVel == nil
		or not okC
		or not okR
		or chargeTime == nil
		or jumpCharge == nil
		or type(raw.jumpRelease) ~= "boolean"
		or type(raw.dive) ~= "boolean"
		or type(raw.netShot) ~= "boolean"
	then
		return nil
	end
	-- every field below was checked above; the cast only narrows the analyzer's widened string unions
	local out: any = {
		move = { x = move.x, z = move.z },
		racket = { x = racket.x, y = racket.y },
		racketVel = { x = racketVel.x, y = racketVel.y },
		charging = charging,
		chargeTime = chargeTime,
		release = release,
		basicSwing = basic,
		jumpCharge = jumpCharge,
		jumpRelease = raw.jumpRelease,
		dive = raw.dive,
		netShot = raw.netShot,
	}
	return out :: Intent
end

function MatchProtocol.idleIntent(): Intent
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

local function dropEdges(i: Intent): Intent
	local c = table.clone(i)
	c.release, c.basicSwing, c.jumpRelease, c.dive, c.netShot = nil, nil, false, false, false
	return c
end

local function hasEdges(i: Intent): boolean
	return i.release ~= nil or i.basicSwing ~= nil or i.jumpRelease or i.dive or i.netShot
end

export type InputQueue = {
	feed: (seq: any, raw: any) -> (), -- untrusted client message: stale seq or a bad shape is ignored
	get: (first: boolean) -> Intent, -- the intent for one simulation step; `first` of this frame's steps consumes the edge presses
	clear: () -> (), -- drop pending edge presses (a press from a pause must not act at once)
}

-- One player's input between frames and simulation steps. Edge presses (release, basic swing, jump release, dive, net
-- shot) act in the first step after they arrive and are not repeated; a held intent goes stale after IDLE_AFTER.
function MatchProtocol.newInputQueue(clock: (() -> number)?): InputQueue
	local now = clock or os.clock
	local intent: Intent = MatchProtocol.idleIntent()
	local edgesPending = false
	local lastSeq, lastInput = -math.huge, now()
	return {
		feed = function(seq: any, raw: any)
			if type(seq) ~= "number" or seq ~= seq or seq <= lastSeq then
				return
			end
			local new = MatchProtocol.sanitizeIntent(raw)
			if new == nil then
				return
			end
			lastSeq, lastInput = seq, now()
			if edgesPending then -- keep presses that arrived since the last simulation step
				new.release = new.release or intent.release
				new.basicSwing = new.basicSwing or intent.basicSwing
				new.jumpRelease = new.jumpRelease or intent.jumpRelease
				new.dive = new.dive or intent.dive
				new.netShot = new.netShot or intent.netShot
			end
			intent, edgesPending = new, hasEdges(new)
		end,
		get = function(first: boolean): Intent
			local cur = if now() - lastInput > MatchProtocol.IDLE_AFTER then MatchProtocol.idleIntent() else intent
			if first then
				intent, edgesPending = dropEdges(intent), false
				return cur
			end
			return dropEdges(cur)
		end,
		clear = function()
			intent, edgesPending = dropEdges(intent), false
		end,
	}
end

return MatchProtocol
