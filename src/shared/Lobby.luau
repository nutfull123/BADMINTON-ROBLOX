--!strict
-- Pure court lobby state machine for playing with friends on the same server.
-- No Roblox globals: players are identified by numeric UserId, every function returns a new State
-- without mutating its input, and invalid actions return the input state unchanged with a reason.
local Rules = require("./Rules")
local Types = require("./Types")

type MatchConfig = Types.MatchConfig
type Side = Types.Side
type Slot = Types.Slot

export type Mode = "1v1" | "2v2" | "2v2_bots"
export type FormatId = "1x15" | "3x15" | "3x21"
export type BotLevel = "easy" | "medium" | "hard"

export type SeatRef = { side: Side, slot: Slot }
export type Seat = { side: Side, slot: Slot, userId: number?, ready: boolean }
export type Settings = { mode: Mode, format: FormatId, botLevel: BotLevel }
export type SettingsPatch = { mode: Mode?, format: FormatId?, botLevel: BotLevel? }

export type State = {
	settings: Settings,
	hostId: number?,
	order: { number }, -- UserIds in join order (host passes to order[1] on leave)
	seats: { Seat }, -- canonical order: near 1, far 1 (plus near 2, far 2 in 2v2 / 2v2_bots)
	countdown: number?, -- nil when idle, else seconds remaining (starts at COUNTDOWN_SECONDS)
	started: boolean,
}

export type ActionResult = { ok: boolean, reason: string?, state: State }

export type HumanSeat = { userId: number, side: Side, slot: Slot }
export type MatchOpts = {
	doubles: boolean,
	format: MatchConfig,
	botLevel: BotLevel,
	humans: { HumanSeat },
}

local Lobby = {}

Lobby.COUNTDOWN_SECONDS = 5

local FORMATS: { [string]: MatchConfig } = {
	["1x15"] = Rules.FORMAT_1X15,
	["3x15"] = Rules.FORMAT_3X15,
	["3x21"] = Rules.FORMAT_3X21,
}

local VALID_MODE: { [string]: boolean } = { ["1v1"] = true, ["2v2"] = true, ["2v2_bots"] = true }
local VALID_BOT: { [string]: boolean } = { easy = true, medium = true, hard = true }

local function isDoubles(mode: Mode): boolean
	return mode ~= "1v1"
end

local function makeSeats(mode: Mode): { Seat }
	local seats: { Seat } = {
		{ side = "near", slot = 1, userId = nil, ready = false },
		{ side = "far", slot = 1, userId = nil, ready = false },
	}
	if isDoubles(mode) then
		table.insert(seats, { side = "near", slot = 2, userId = nil, ready = false })
		table.insert(seats, { side = "far", slot = 2, userId = nil, ready = false })
	end
	return seats
end

local function cloneSeats(seats: { Seat }): { Seat }
	local out: { Seat } = table.create(#seats)
	for i, s in seats do
		out[i] = { side = s.side, slot = s.slot, userId = s.userId, ready = s.ready }
	end
	return out
end

local function cloneSettings(s: Settings): Settings
	return { mode = s.mode, format = s.format, botLevel = s.botLevel }
end

local function findUserSeat(seats: { Seat }, userId: number): number?
	for i, s in seats do
		if s.userId == userId then
			return i
		end
	end
	return nil
end

local function findSeatRef(seats: { Seat }, ref: SeatRef): number?
	for i, s in seats do
		if s.side == ref.side and s.slot == ref.slot then
			return i
		end
	end
	return nil
end

local function fail(state: State, reason: string): ActionResult
	return { ok = false, reason = reason, state = state }
end

function Lobby.create(settings: Settings?): State
	local s: Settings = if settings ~= nil
		then {
			mode = if VALID_MODE[settings.mode] then settings.mode else "1v1",
			format = if FORMATS[settings.format] ~= nil then settings.format else "1x15",
			botLevel = if VALID_BOT[settings.botLevel] then settings.botLevel else "medium",
		}
		else { mode = "1v1", format = "1x15", botLevel = "medium" }
	return {
		settings = s,
		hostId = nil,
		order = {},
		seats = makeSeats(s.mode),
		countdown = nil,
		started = false,
	}
end

-- True when the current lobby satisfies the start condition for its mode.
function Lobby.canStart(state: State): boolean
	if state.started then
		return false
	end
	local nearCount, farCount = 0, 0
	for _, s in state.seats do
		if s.userId ~= nil then
			if not s.ready then
				return false
			end
			if s.side == "near" then
				nearCount += 1
			else
				farCount += 1
			end
		end
	end
	local mode = state.settings.mode
	if mode == "1v1" then
		return nearCount == 1 and farCount == 1
	elseif mode == "2v2" then
		return nearCount == 2 and farCount == 2
	end
	-- "2v2_bots": at least one human per side, all seated humans ready
	return nearCount >= 1 and farCount >= 1
end

local function buildOpts(state: State): MatchOpts
	local humans: { HumanSeat } = {}
	for _, s in state.seats do
		if s.userId ~= nil then
			table.insert(humans, { userId = s.userId, side = s.side, slot = s.slot })
		end
	end
	return {
		doubles = isDoubles(state.settings.mode),
		format = FORMATS[state.settings.format],
		botLevel = state.settings.botLevel,
		humans = humans,
	}
end

function Lobby.matchOpts(state: State): MatchOpts?
	if not state.started and not Lobby.canStart(state) then
		return nil
	end
	return buildOpts(state)
end

-- "Play vs bot" for a lone player: no ready check, every other seat is a bot. nil unless `userId` is the only person
-- in the lobby. 2v2 / 2v2_bots both give a doubles match (the partner and the opponents are bots), 1v1 gives singles.
function Lobby.soloOpts(state: State, userId: number): MatchOpts?
	if state.started or #state.order ~= 1 or findUserSeat(state.seats, userId) == nil then
		return nil
	end
	return buildOpts(state)
end

function Lobby.join(state: State, userId: number, seat: SeatRef?): ActionResult
	if state.started then
		return fail(state, "match already started")
	end
	if findUserSeat(state.seats, userId) ~= nil then
		return fail(state, "already in lobby")
	end
	if state.countdown ~= nil then
		-- joining would cancel the countdown and walking away restart it: a passer-by could stall the lobby forever
		return fail(state, "match starting")
	end
	local idx: number? = nil
	if seat ~= nil then
		idx = findSeatRef(state.seats, seat)
		if idx == nil then
			return fail(state, "invalid seat")
		end
		if state.seats[idx].userId ~= nil then
			return fail(state, "seat taken")
		end
	else
		for i, s in state.seats do
			if s.userId == nil then
				idx = i
				break
			end
		end
		if idx == nil then
			return fail(state, "lobby full")
		end
	end

	local seats = cloneSeats(state.seats)
	seats[idx :: number].userId = userId
	seats[idx :: number].ready = false
	local order = table.clone(state.order)
	table.insert(order, userId)
	local nextState: State = {
		settings = cloneSettings(state.settings),
		hostId = state.hostId or userId,
		order = order,
		seats = seats,
		countdown = nil, -- (no countdown runs while someone joins)
		started = false,
	}
	return { ok = true, reason = nil, state = nextState }
end

function Lobby.leave(state: State, userId: number): ActionResult
	local idx = findUserSeat(state.seats, userId)
	if idx == nil then
		return fail(state, "not in lobby")
	end
	local seats = cloneSeats(state.seats)
	seats[idx].userId = nil
	seats[idx].ready = false

	local order: { number } = {}
	for _, id in state.order do
		if id ~= userId then
			table.insert(order, id)
		end
	end
	local hostId: number? = if state.hostId == userId then order[1] else state.hostId
	local nextState: State = {
		settings = cloneSettings(state.settings),
		hostId = hostId,
		order = order,
		seats = seats,
		countdown = nil, -- leaving always cancels an active countdown
		started = state.started,
	}
	return { ok = true, reason = nil, state = nextState }
end

function Lobby.switchSeat(state: State, userId: number, to: SeatRef): ActionResult
	if state.started then
		return fail(state, "match already started")
	end
	local fromIdx = findUserSeat(state.seats, userId)
	if fromIdx == nil then
		return fail(state, "not in lobby")
	end
	local toIdx = findSeatRef(state.seats, to)
	if toIdx == nil then
		return fail(state, "invalid seat")
	end
	if toIdx == fromIdx then
		return fail(state, "already in that seat")
	end
	if state.seats[toIdx].userId ~= nil then
		return fail(state, "seat taken")
	end

	local seats = cloneSeats(state.seats)
	seats[fromIdx].userId = nil
	seats[fromIdx].ready = false
	seats[toIdx].userId = userId
	seats[toIdx].ready = false

	local nextState: State = {
		settings = cloneSettings(state.settings),
		hostId = state.hostId,
		order = table.clone(state.order),
		seats = seats,
		countdown = nil,
		started = false,
	}
	return { ok = true, reason = nil, state = nextState }
end

function Lobby.setReady(state: State, userId: number, ready: boolean?): ActionResult
	if state.started then
		return fail(state, "match already started")
	end
	local idx = findUserSeat(state.seats, userId)
	if idx == nil then
		return fail(state, "not in lobby")
	end
	local want = if ready == nil then not state.seats[idx].ready else ready
	local seats = cloneSeats(state.seats)
	seats[idx].ready = want

	local nextState: State = {
		settings = cloneSettings(state.settings),
		hostId = state.hostId,
		order = table.clone(state.order),
		seats = seats,
		countdown = state.countdown,
		started = false,
	}
	if not want or not Lobby.canStart(nextState) then
		nextState.countdown = nil
	elseif nextState.countdown == nil then
		nextState.countdown = Lobby.COUNTDOWN_SECONDS
	end
	return { ok = true, reason = nil, state = nextState }
end

function Lobby.setSettings(state: State, userId: number, patch: SettingsPatch): ActionResult
	if state.started then
		return fail(state, "match already started")
	end
	if state.hostId ~= userId then
		return fail(state, "only host can change settings")
	end
	local mode: Mode = if patch.mode ~= nil then patch.mode else state.settings.mode
	local format: FormatId = if patch.format ~= nil then patch.format else state.settings.format
	local botLevel: BotLevel = if patch.botLevel ~= nil then patch.botLevel else state.settings.botLevel
	if not VALID_MODE[mode] or FORMATS[format] == nil or not VALID_BOT[botLevel] then
		return fail(state, "invalid settings")
	end
	local maxPlayers = if isDoubles(mode) then 4 else 2
	if #state.order > maxPlayers then
		return fail(state, "too many players for 1v1")
	end

	local nextSeats = makeSeats(mode)
	-- keep players in their current seat if it still exists; otherwise place overflow slot-2 players into free slot-1 seats
	local overflow: { number } = {}
	for _, old in state.seats do
		if old.userId ~= nil then
			local targetIdx = findSeatRef(nextSeats, { side = old.side, slot = old.slot })
			if targetIdx ~= nil and nextSeats[targetIdx].userId == nil then
				nextSeats[targetIdx].userId = old.userId
			else
				table.insert(overflow, old.userId)
			end
		end
	end
	for _, uid in overflow do
		for _, s in nextSeats do
			if s.userId == nil then
				s.userId = uid
				break
			end
		end
	end

	local nextState: State = {
		settings = { mode = mode, format = format, botLevel = botLevel },
		hostId = state.hostId,
		order = table.clone(state.order),
		seats = nextSeats,
		countdown = nil, -- settings changes reset ready and cancel countdown
		started = false,
	}
	return { ok = true, reason = nil, state = nextState }
end

-- Advances an active countdown by `dt` seconds. Returns `launch` (MatchSession opts) when it reaches 0.
function Lobby.tick(state: State, dt: number): { state: State, launch: MatchOpts? }
	if state.started or state.countdown == nil or dt <= 0 then
		return { state = state, launch = nil }
	end
	local left = state.countdown - dt
	if left <= 0 then
		local nextState: State = {
			settings = cloneSettings(state.settings),
			hostId = state.hostId,
			order = table.clone(state.order),
			seats = cloneSeats(state.seats),
			countdown = nil,
			started = true,
		}
		return { state = nextState, launch = Lobby.matchOpts(nextState) }
	end
	local nextState: State = {
		settings = cloneSettings(state.settings),
		hostId = state.hostId,
		order = table.clone(state.order),
		seats = cloneSeats(state.seats),
		countdown = left,
		started = false,
	}
	return { state = nextState, launch = nil }
end

return Lobby
