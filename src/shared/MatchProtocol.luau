--!strict
-- Lead contract between the match server (src/server/Match*) and the match client (src/client/Match*).
-- Remote names, message shapes, and the server's check of client intents (a trust boundary).
local Officials = require("./Officials")
local ShotControl = require("./ShotControl")
local Tuning = require("./Tuning")
local Types = require("./Types")

type Intent = Types.Intent
type ShotButton = Types.ShotButton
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
	you: { side: Side, slot: number, stats: Types.Stats?, sweetSpot: number? }, -- stats: body height, sweetSpot: racket timing window widening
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

local BUTTONS: { [string]: true } = {
	attack = true,
	soft = true,
	lift = true,
}

export type ControlInput = {
	move: { x: number, z: number },
	held: ShotButton?,
	pressed: ShotButton?,
	released: boolean,
	jumpCharge: number,
	jumpRelease: boolean,
	dive: boolean,
}

export type QueueStep = {
	move: { x: number, z: number },
	jumpCharge: number,
	jumpRelease: boolean,
	dive: boolean,
	armed: ShotControl.ArmedState,
	lastActiveAge: number,
}

local function finiteNum(v: any): number?
	if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then
		return nil
	end
	return v
end

local function num(v: any, lo: number, hi: number): number?
	local n = finiteNum(v)
	return if n ~= nil then math.clamp(n, lo, hi) else nil
end

local function exactNum(v: any, lo: number, hi: number): number?
	local n = finiteNum(v)
	if n == nil or n < lo or n > hi then
		return nil
	end
	return n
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

local function button(v: any): (boolean, ShotButton?)
	if v == nil then
		return true, nil
	end
	if type(v) == "string" and BUTTONS[v] then
		return true, v :: ShotButton
	end
	return false, nil
end

-- Rebuilds a ControlInput from untrusted client data: every field typed and bounded, unknown fields dropped.
-- Returns nil when the shape, types, range, or button names are invalid.
function MatchProtocol.sanitizeInput(raw: any): ControlInput?
	if type(raw) ~= "table" then
		return nil
	end
	local move = pair(raw.move, "x", "z", -1, 1)
	local okHeld, held = button(raw.held)
	local okPressed, pressed = button(raw.pressed)
	local jumpCharge = exactNum(raw.jumpCharge, 0, MatchProtocol.MAX_JUMP_SECONDS)
	if
		move == nil
		or not okHeld
		or not okPressed
		or type(raw.released) ~= "boolean"
		or jumpCharge == nil
		or type(raw.jumpRelease) ~= "boolean"
		or type(raw.dive) ~= "boolean"
	then
		return nil
	end
	local out: any = {
		move = { x = move.x, z = move.z },
		held = held,
		pressed = pressed,
		released = raw.released,
		jumpCharge = jumpCharge,
		jumpRelease = raw.jumpRelease,
		dive = raw.dive,
	}
	return out :: ControlInput
end

function MatchProtocol.idleInput(): ControlInput
	return {
		move = { x = 0, z = 0 },
		held = nil,
		pressed = nil,
		released = false,
		jumpCharge = 0,
		jumpRelease = false,
		dive = false,
	}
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
		grade = nil,
	}
end

export type InputQueue = {
	feed: (seq: any, raw: any) -> (), -- untrusted client message: stale seq or invalid shape is ignored
	step: (first: boolean) -> QueueStep, -- state for one simulation step; `first` consumes jumpRelease/dive edges
	armed: () -> ShotControl.ArmedState,
	consumeArmed: () -> (),
	clear: () -> (), -- drop pending edges and armed state between rallies/drills
}

-- Server-side queue for one human player. Stamps press, shot switch, and release arrival times from `clock()`
-- so the client cannot forge timing or charge durations, and recovers missed edges from `held` transitions.
function MatchProtocol.newInputQueue(clock: (() -> number)?): InputQueue
	local now = clock or os.clock
	local initTime = now()
	local current: ControlInput = MatchProtocol.idleInput()
	local armedState = ShotControl.newArmed()
	local prevHeld: ShotButton? = nil
	local pendingJumpRelease = false
	local pendingDive = false
	local lastSeq = -math.huge
	local lastInputAt = initTime
	local lastActiveAt = initTime

	return {
		feed = function(seq: any, raw: any)
			if type(seq) ~= "number" or seq ~= seq or seq <= lastSeq then
				return
			end
			local new = MatchProtocol.sanitizeInput(raw)
			if new == nil then
				return
			end
			local t = now()
			lastSeq, lastInputAt = seq, t

			if
				math.abs(new.move.x) >= Tuning.MOVE_DEADZONE
				or math.abs(new.move.z) >= Tuning.MOVE_DEADZONE
				or new.held ~= nil
				or new.pressed ~= nil
				or new.released
				or new.jumpCharge > 0
				or new.jumpRelease
				or new.dive
			then
				lastActiveAt = t
			end

			if new.pressed ~= nil then
				ShotControl.press(armedState, new.pressed, t)
				if new.released and new.held == nil then
					ShotControl.release(armedState, t)
				end
			elseif new.held ~= nil and new.held ~= prevHeld then
				-- a press edge lost on the unreliable remote; a button still held after its shot was played (or across
				-- a clear) stays unarmed until pressed again (Spec §3)
				ShotControl.press(armedState, new.held, t)
			elseif new.released or (new.held == nil and prevHeld ~= nil) then
				ShotControl.release(armedState, t)
			end

			prevHeld = new.held
			pendingJumpRelease = pendingJumpRelease or new.jumpRelease
			pendingDive = pendingDive or new.dive
			current = new
		end,
		step = function(first: boolean): QueueStep
			local t = now()
			local stale = (t - lastInputAt) > MatchProtocol.IDLE_AFTER
			local move = if stale then { x = 0, z = 0 } else { x = current.move.x, z = current.move.z }
			local jumpCharge = if stale then 0 else current.jumpCharge
			local jr = if stale then false else pendingJumpRelease
			local dv = if stale then false else pendingDive
			if first then
				pendingJumpRelease = false
				pendingDive = false
			end
			return {
				move = move,
				jumpCharge = jumpCharge,
				jumpRelease = jr,
				dive = dv,
				armed = armedState,
				lastActiveAge = math.max(0, t - lastActiveAt),
			}
		end,
		armed = function(): ShotControl.ArmedState
			return armedState
		end,
		consumeArmed = function()
			ShotControl.clearArmed(armedState, true)
		end,
		clear = function()
			pendingJumpRelease = false
			pendingDive = false
			current.held = nil
			current.pressed = nil
			current.released = false
			current.jumpRelease = false
			current.dive = false
			ShotControl.clearArmed(armedState, false)
		end,
	}
end

return MatchProtocol
