--!strict
-- One rally: serve placement, hit handling and the in/out/net/fault calls. Port of the web repo's src/game/rally.ts.
-- Pure Luau: no Roblox globals. Slots are 1-based (1 or 2), so a partner is `3 - slot` and `nil` in singles.
local Bot = require("./Bot")
local Physics = require("./Physics")
local Rules = require("./Rules")
local Sim = require("./Sim")
local Tuning = require("./Tuning")
local Types = require("./Types")

type BotContext = Bot.BotContext
type Intent = Types.Intent
type MatchState = Types.MatchState
type PlayerState = Types.PlayerState
type ServiceCourt = Types.ServiceCourt
type ShuttleEvent = Types.ShuttleEvent
type ShuttleState = Types.ShuttleState
type Side = Types.Side
type Slot = Types.Slot
type Vec3 = Types.Vec3

local isInCourt, isInServiceBox, serviceBox, stepShuttle = Physics.isInCourt, Physics.isInServiceBox, Physics.serviceBox, Physics.stepShuttle
local receiverSlot, serverSlot = Rules.receiverSlot, Rules.serverSlot
local recoverBetweenPoints, stepPlayer = Sim.recoverBetweenPoints, Sim.stepPlayer

local SERVE_AIM_FLICK = 2.4 -- racketVel.x bias (~20 degrees): lands both short and long serves in the diagonal box
local PARTNER_BEHIND = 1.8 -- m: a doubles partner starts this far behind its teammate

local SIDES: { Side } = { "near", "far" }

local function other(s: Side): Side
	if s == "near" then
		return "far"
	end
	return "near"
end
local function sgnOf(s: Side): number
	return if s == "near" then 1 else -1
end
local function zero(): Vec3
	return { x = 0, y = 0, z = 0 }
end

export type RallyReason = "in" | "out" | "net" | "fault" | "serve-fault"
export type RallyResult = { winner: Side, reason: RallyReason }

export type Rally = {
	players: { near: { PlayerState }, far: { PlayerState } }, -- index = slot: 1 player per side in singles, 2 in doubles
	doubles: boolean,
	shuttle: ShuttleState,
	server: Side,
	serverSlot: Slot, -- the serving side's player who serves
	receiverSlot: Slot, -- the receiving side's player who must return the serve (the other one may not touch it)
	court: ServiceCourt,
	-- serve: shuttle held, waiting for the serve; serveFlight: served, not yet returned; rally: after the first return
	stage: "serve" | "serveFlight" | "rally",
	lastHitter: Side?,
	result: RallyResult?,
}

-- Online lag compensation: a player may judge a swing against the shuttle it saw `ticks` steps ago. A hit then starts
-- from that old position and the shuttle is carried forward `ticks` steps to the present. Offline never passes it.
export type ShuttleView = { shuttle: ShuttleState, ticks: number }

local Rally = {}

Rally.STEP = 1 / 120 -- fixed simulation step
Rally.SERVE_FEET_MARGIN = 0.12 -- m: feet stay inside the service court without touching its lines (BWF Law 9.1.2)

-- Server stands in their own service court, the receiver in the diagonal one (same court name from their own view).
-- Doubles partners stand in the other half of their own court, a step behind their teammate.
function Rally.serveSpots(server: Side, court: ServiceCourt, doubles: boolean?): {
	server: Vec3, receiver: Vec3, serverPartner: Vec3, receiverPartner: Vec3,
}
	local isDoubles = doubles == true
	local s = sgnOf(server)
	local x = (if court == "right" then 1 else -1) * s * (if isDoubles then 1.5 else 1.3)
	local sz = if isDoubles then 2.4 else 2.6
	local rz = 3.5
	local receiverPartnerZ = -s * (rz + PARTNER_BEHIND)
	local serverPartnerZ = s * (sz + PARTNER_BEHIND)
	return {
		server = { x = x, y = 0, z = s * sz },
		receiver = { x = -x, y = 0, z = -s * rz },
		serverPartner = { x = -x, y = 0, z = serverPartnerZ },
		receiverPartner = { x = x, y = 0, z = receiverPartnerZ },
	}
end

-- The held shuttle sits where the server's racket is, so a serve always has something to hit.
local function heldShuttle(server: PlayerState): ShuttleState
	return {
		pos = { x = server.racketHead.x, y = math.min(server.racketHead.y, Tuning.SERVE_MAX_CONTACT), z = server.racketHead.z },
		vel = zero(),
	}
end

function Rally.startRally(match: MatchState, players: { near: { PlayerState }, far: { PlayerState } }): Rally
	local spots = Rally.serveSpots(match.server, match.serviceCourt, match.doubles)
	local sSlot, rSlot = serverSlot(match), receiverSlot(match)
	local function place(side: Side, slot: Slot, at: Vec3, partnerAt: Vec3): { PlayerState }
		local out = {}
		for i, p in players[side] do
			table.insert(out, recoverBetweenPoints(p, if i == slot then at else partnerAt))
		end
		return out
	end
	local recv: Side = other(match.server)
	local placed = { near = {} :: { PlayerState }, far = {} :: { PlayerState } }
	placed[match.server] = place(match.server, sSlot, spots.server, spots.serverPartner)
	placed[recv] = place(recv, rSlot, spots.receiver, spots.receiverPartner)
	local r: Rally = {
		players = placed,
		doubles = match.doubles,
		shuttle = { pos = zero(), vel = zero() },
		server = match.server,
		serverSlot = sSlot,
		receiverSlot = rSlot,
		court = match.serviceCourt,
		stage = "serve",
		lastHitter = nil,
		result = nil,
	}
	r.shuttle = heldShuttle(r.players[r.server][r.serverSlot])
	return r
end

-- The serve flick caps at 25 degrees, so a straight serve lands in the wrong box: bias it toward the diagonal.
function Rally.aimServe(intent: Intent, me: PlayerState): Intent
	local toward = if me.pos.x >= 0 then -1 else 1 -- world x of the diagonal box
	local bias = sgnOf(me.side) * toward * SERVE_AIM_FLICK
	local out: Intent = table.clone(intent)
	out.racketVel = { x = intent.racketVel.x + bias, y = intent.racketVel.y }
	return out
end

function Rally.judgeFloor(at: Vec3, hitter: Side, serveFlight: boolean, court: ServiceCourt, doubles: boolean?): RallyResult
	local isDoubles = doubles == true
	local receiver: Side = other(hitter)
	local good = if serveFlight then isInServiceBox(at, receiver, court, isDoubles) else isInCourt(at, receiver, isDoubles)
	if good then
		return { winner = hitter, reason = "in" }
	end
	return { winner = receiver, reason = if serveFlight then "serve-fault" else "out" }
end

-- Move the feet to (x, z), carrying the racket head along so it stays where the player holds it.
function Rally.placeFeet(p: PlayerState, x: number, z: number): PlayerState
	if x == p.pos.x and z == p.pos.z then
		return p
	end
	local dx, dz = x - p.pos.x, z - p.pos.z
	local q: PlayerState = table.clone(p) -- keeps the sim's hidden swing/dive/footwork state
	q.pos = { x = x, y = p.pos.y, z = z }
	q.vel = { x = 0, y = p.vel.y, z = 0 }
	q.racketHead = { x = p.racketHead.x + dx, y = p.racketHead.y, z = p.racketHead.z + dz }
	return q
end

local function clamp(v: number, lo: number, hi: number): number
	return math.min(hi, math.max(lo, v))
end
local function isServe(s: Types.ShotType?): boolean
	return s == "serveShort" or s == "serveLong"
end

-- BWF Law 9.1: server and receiver stand inside diagonally opposite service courts (court names match from each
-- player's own view; doubles boxes are wider and shorter), and their feet stay still from the start of the serve
-- until the shuttle is struck.
function Rally.serveStance(p: PlayerState, before: PlayerState, court: ServiceCourt, serverIntent: Intent, doubles: boolean?): PlayerState
	if isServe(serverIntent.charging) or isServe(serverIntent.release) then
		return Rally.placeFeet(p, before.pos.x, before.pos.z)
	end
	local b = serviceBox(p.side, court, doubles)
	local m = Rally.SERVE_FEET_MARGIN
	return Rally.placeFeet(p, clamp(p.pos.x, b.xMin + m, b.xMax - m), clamp(p.pos.z, b.zMin + m, b.zMax - m))
end

type Hit = { side: Side, slot: Slot, launch: ShuttleState, ticks: number }

function Rally.stepRally(
	r: Rally,
	intents: { near: { Intent }, far: { Intent } },
	dt: number,
	assist: number,
	seen: ((side: Side, slot: Slot) -> ShuttleView?)?
)
	if r.result then
		return
	end
	local receiverSide: Side = other(r.server)
	local serverIntent = intents[r.server][r.serverSlot]
	local hits: { Hit } = {}
	for _, side: Side in SIDES do
		local nextPlayers: { PlayerState } = {}
		for i, before in r.players[side] do
			local slot: Slot = i
			local view = if seen then seen(side, slot) else nil
			local out = stepPlayer(before, intents[side][i], if view then view.shuttle else r.shuttle, dt, assist, r.doubles)
			local isServer = side == r.server and slot == r.serverSlot
			local isReceiver = side == receiverSide and slot == r.receiverSlot
			if out.hit and (r.stage ~= "serve" or isServer) then
				table.insert(hits, { side = side, slot = slot, launch = out.hit.launch, ticks = if view then view.ticks else 0 })
			end
			-- partners are free to roam their own half during the serve (BWF Law 9.5); the sim keeps them off the net
			nextPlayers[i] = if r.stage == "serve" and (isServer or isReceiver)
				then Rally.serveStance(out.player, before, r.court, serverIntent, r.doubles)
				else out.player
		end
		r.players[side] = nextPlayers
	end

	-- two players can hit in the same step: the legal one counts (only the designated receiver may return the serve)
	local hit: Hit? = nil
	for _, h in hits do
		if r.stage ~= "serveFlight" or (h.side == receiverSide and h.slot == r.receiverSlot) then
			hit = h
			break
		end
	end
	hit = hit or hits[1]
	if hit then
		-- BWF Law 13.2.3: the receiver's partner hitting the served shuttle is a fault; Law 13.3.7/13.3.8: so is a second
		-- hit by the same side (the same player or the partner) in a row
		local partnerHit = r.stage == "serveFlight" and hit.side == receiverSide and hit.slot ~= r.receiverSlot
		if partnerHit or (r.stage ~= "serve" and hit.side == r.lastHitter) then
			r.result = { winner = other(hit.side), reason = "fault" }
			return
		end
		r.stage = if r.stage == "serve" then "serveFlight" else "rally"
		r.lastHitter = hit.side
		r.shuttle = hit.launch
	elseif r.stage == "serve" then
		r.shuttle = heldShuttle(r.players[r.server][r.serverSlot])
		return
	end

	local event: ShuttleEvent = { kind = "none" }
	local ticks = if hit then hit.ticks else 0
	local n = 0
	while n <= ticks and event.kind == "none" do
		local nextStep = stepShuttle(r.shuttle, dt)
		r.shuttle = nextStep.state
		event = nextStep.event
		n += 1
	end
	local hitter: Side = r.lastHitter :: Side
	if event.kind == "net" then
		r.result = { winner = other(hitter), reason = "net" }
	elseif event.kind == "floor" then
		r.result = Rally.judgeFloor(event.at, hitter, r.stage == "serveFlight", r.court, r.doubles)
	end
end

-- What a bot player knows: its partner, the opponents, and whether it serves or must return the serve.
-- `receiving` stays true until the serve is returned: after that either partner may play the shuttle.
function Rally.botContext(r: Rally, side: Side, slot: Slot): BotContext
	return {
		partner = r.players[side][3 - slot], -- nil in singles
		opponents = r.players[other(side)],
		serving = r.stage == "serve" and side == r.server and slot == r.serverSlot,
		receiving = r.stage ~= "rally" and side ~= r.server and slot == r.receiverSlot,
	}
end

-- Headless rally for tests and bots: intent(side, slot, rally, secondsSoFar) is asked every step for every player.
function Rally.runRally(o: {
	match: MatchState,
	players: { near: { PlayerState }, far: { PlayerState } },
	intent: (side: Side, slot: Slot, r: Rally, t: number) -> Intent,
	assist: number?,
	maxSeconds: number?,
}): { rally: Rally, result: RallyResult?, seconds: number }
	local r = Rally.startRally(o.match, o.players)
	local function ask(side: Side, t: number): { Intent }
		local out = {}
		for i = 1, #r.players[side] do
			out[i] = o.intent(side, i, r, t)
		end
		return out
	end
	local t = 0
	local maxSeconds = o.maxSeconds or 60
	local assist = o.assist or 0.7
	while not r.result and t < maxSeconds do
		Rally.stepRally(r, { near = ask("near", t), far = ask("far", t) }, Rally.STEP, assist)
		t += Rally.STEP
	end
	return { rally = r, result = r.result, seconds = t }
end

return Rally
