--!strict
-- Pure helpers for online play (ranked queue, reserved match servers, private rooms). No Roblox globals.
-- Everything that arrives from outside (MemoryStore values, remotes, teleport data) goes through a validator here
-- and comes out as a fresh sanitized copy, or nil.
local Matchmaker = require("./Matchmaker")
local Ranking = require("./Ranking")
local Types = require("./Types")

type Side = Types.Side
type Mode = Ranking.Mode

export type Seat = Matchmaker.Seat
-- kind "match": a queue match, `seats` is the full roster and the server waits for exactly those players.
-- kind "room": a private room, `seats` is empty; players arrive with the room code and the host starts the match.
-- `code` is the room code of a room (shown in its lobby).
export type Ticket = { id: string, kind: "match" | "room", mode: Mode, ranked: boolean, host: number, seats: { Seat }, code: string? }
export type Room = { reservedServerId: string, mode: Mode, host: number }

local OnlineFlow = {}

OnlineFlow.CODE_LENGTH = 6
-- no 0/O/1/I/L: a code is read aloud and typed on a phone
OnlineFlow.CODE_ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
OnlineFlow.ARRIVAL_SECONDS = 20 -- a reserved match server waits this long for the ticket's players
OnlineFlow.TICKET_TTL = 300 -- s a match ticket lives in the MemoryStore
OnlineFlow.ROOM_TTL = 900 -- s a room code lives (15 min)
OnlineFlow.QUEUE_TTL = 120 -- s a queue entry lives unless its server refreshes it

local function isInt(v: any, lo: number, hi: number): boolean
	return type(v) == "number" and v == v and v % 1 == 0 and v >= lo and v <= hi
end

local function isId(v: any): boolean
	return type(v) == "string" and #v >= 1 and #v <= 64
end

function OnlineFlow.validMode(x: any): boolean
	return x == "1v1" or x == "2v2"
end

function OnlineFlow.maxPlayers(mode: Mode): number
	return if mode == "1v1" then 2 else 4
end

function OnlineFlow.isUserId(x: any): boolean
	return isInt(x, 1, 2 ^ 53)
end

-- ---------- room codes ----------

-- `rand` returns a float in [0, 1).
function OnlineFlow.newCode(rand: () -> number): string
	local n = #OnlineFlow.CODE_ALPHABET
	local out: { string } = {}
	for i = 1, OnlineFlow.CODE_LENGTH do
		local k = math.min(n, math.floor(rand() * n) + 1)
		out[i] = string.sub(OnlineFlow.CODE_ALPHABET, k, k)
	end
	return table.concat(out)
end

-- What a player typed: spaces and dashes dropped, upper-cased; nil unless it is a well-formed code.
function OnlineFlow.normalizeCode(x: any): string?
	if type(x) ~= "string" or #x > 32 then
		return nil
	end
	local s = string.upper((string.gsub(x, "[%s%-]", "")))
	if #s ~= OnlineFlow.CODE_LENGTH then
		return nil
	end
	for i = 1, #s do
		if string.find(OnlineFlow.CODE_ALPHABET, string.sub(s, i, i), 1, true) == nil then
			return nil
		end
	end
	return s
end

function OnlineFlow.validRoom(x: any): Room?
	if type(x) ~= "table" or not isId(x.reservedServerId) or not OnlineFlow.validMode(x.mode) or not OnlineFlow.isUserId(x.host) then
		return nil
	end
	return { reservedServerId = x.reservedServerId, mode = x.mode, host = x.host }
end

-- ---------- tickets ----------

local function seatKey(side: string, slot: number): string
	return `{side}{slot}`
end

-- A queue match becomes a ticket; the seats come from Matchmaker.pick.
function OnlineFlow.ticketFromMatch(id: string, m: Matchmaker.Match): Ticket
	local seats: { Seat } = {}
	for i, s in m.seats do
		seats[i] = { userId = s.userId, side = s.side, slot = s.slot }
	end
	return { id = id, kind = "match", mode = m.mode, ranked = true, host = m.seats[1].userId, seats = seats }
end

function OnlineFlow.roomTicket(id: string, mode: Mode, host: number, code: string): Ticket
	return { id = id, kind = "room", mode = mode, ranked = false, host = host, seats = {}, code = code }
end

-- Checks a ticket read from the MemoryStore: known shape, a full roster for a match, unique players and seats.
function OnlineFlow.validTicket(x: any): Ticket?
	if type(x) ~= "table" or not isId(x.id) or not OnlineFlow.validMode(x.mode) or type(x.ranked) ~= "boolean" or not OnlineFlow.isUserId(x.host) then
		return nil
	end
	if type(x.seats) ~= "table" then
		return nil
	end
	local mode: Mode = x.mode
	if x.kind == "room" then
		if x.ranked or next(x.seats) ~= nil then
			return nil
		end
		local code = OnlineFlow.normalizeCode(x.code)
		if code == nil then
			return nil
		end
		return { id = x.id, kind = "room", mode = mode, ranked = false, host = x.host, seats = {}, code = code }
	end
	if x.kind ~= "match" or #x.seats ~= OnlineFlow.maxPlayers(mode) then
		return nil
	end
	local maxSlot = if mode == "1v1" then 1 else 2
	local users: { [number]: boolean } = {}
	local keys: { [string]: boolean } = {}
	local seats: { Seat } = {}
	for i, s in x.seats do
		if type(i) ~= "number" or type(s) ~= "table" or not OnlineFlow.isUserId(s.userId) or (s.side ~= "near" and s.side ~= "far") or not isInt(s.slot, 1, maxSlot) then
			return nil
		end
		local key = seatKey(s.side, s.slot)
		if users[s.userId] or keys[key] then
			return nil
		end
		users[s.userId], keys[key] = true, true
		seats[i] = { userId = s.userId, side = s.side :: Side, slot = s.slot }
	end
	return { id = x.id, kind = "match", mode = mode, ranked = x.ranked, host = x.host, seats = seats }
end

function OnlineFlow.seatOf(t: Ticket, userId: number): Seat?
	for _, s in t.seats do
		if s.userId == userId then
			return s
		end
	end
	return nil
end

-- Seats for a room's match: the host (first) is near 1, then far 1, near 2, far 2. Nil with fewer than 2 or more
-- than the mode allows, or a repeated player.
function OnlineFlow.roomSeats(mode: Mode, userIds: { number }): { Seat }?
	if #userIds < 2 or #userIds > OnlineFlow.maxPlayers(mode) then
		return nil
	end
	local order: { { side: Side, slot: number } } = { { side = "near", slot = 1 }, { side = "far", slot = 1 }, { side = "near", slot = 2 }, { side = "far", slot = 2 } }
	local seen: { [number]: boolean } = {}
	local seats: { Seat } = {}
	for i, uid in userIds do
		if seen[uid] or not OnlineFlow.isUserId(uid) then
			return nil
		end
		seen[uid] = true
		seats[i] = { userId = uid, side = order[i].side, slot = order[i].slot }
	end
	return seats
end

-- ---------- ratings ----------

-- The new boards of a finished ranked match: only the ticket's mode changes, win/loss only. `boards` holds each
-- player's current ratings (a player without one starts fresh). Pure, nothing is mutated.
function OnlineFlow.applyRatings(t: Ticket, boards: { [number]: Ranking.Board }, winner: Side): { [number]: Ranking.Board }
	local near: { Ranking.Rating } = {}
	local far: { Ranking.Rating } = {}
	local nearIds: { number } = {}
	local farIds: { number } = {}
	local function current(uid: number): Ranking.Rating
		local b = boards[uid]
		return if b then b[t.mode] else Ranking.newRating()
	end
	local ordered = table.clone(t.seats)
	table.sort(ordered, function(a: Seat, b: Seat)
		return a.slot < b.slot or (a.slot == b.slot and a.side < b.side)
	end)
	for _, s in ordered do
		if s.side == "near" then
			table.insert(near, current(s.userId))
			table.insert(nearIds, s.userId)
		else
			table.insert(far, current(s.userId))
			table.insert(farIds, s.userId)
		end
	end
	local r = Ranking.applyMatch(near, far, winner)
	local out: { [number]: Ranking.Board } = {}
	local function put(uid: number, rating: Ranking.Rating)
		local board: Ranking.Board = if boards[uid] then table.clone(boards[uid]) else Ranking.newBoard()
		board[t.mode] = rating
		out[uid] = board
	end
	for i, uid in nearIds do
		put(uid, r.near[i])
	end
	for i, uid in farIds do
		put(uid, r.far[i])
	end
	return out
end

-- Both ratings and the tier, for the panel.
function OnlineFlow.summary(board: Ranking.Board?): { [string]: { rating: number, tier: string, games: number, wins: number } }
	local b = board or Ranking.newBoard()
	local out: { [string]: { rating: number, tier: string, games: number, wins: number } } = {}
	local modes: { Mode } = { "1v1", "2v2" }
	for _, mode in modes do
		local r = b[mode]
		out[mode] = { rating = r.rating, tier = Ranking.tier(r.rating), games = r.games, wins = r.wins }
	end
	return out
end

-- ---------- the queue ----------

-- A queue value read from the MemoryStore (written by any server) as a Matchmaker entry.
function OnlineFlow.validQueueEntry(x: any): Matchmaker.Entry?
	if type(x) ~= "table" or not isId(x.id) or not OnlineFlow.validMode(x.mode) or not isInt(x.rating, Ranking.FLOOR, 100000) then
		return nil
	end
	if type(x.since) ~= "number" or x.since ~= x.since or type(x.partyIds) ~= "table" then
		return nil
	end
	local n = #x.partyIds
	if n < 1 or n > 2 or (x.mode == "1v1" and n ~= 1) then
		return nil
	end
	local ids: { number } = {}
	for i = 1, n do
		if not OnlineFlow.isUserId(x.partyIds[i]) or (i == 2 and x.partyIds[1] == x.partyIds[2]) then
			return nil
		end
		ids[i] = x.partyIds[i]
	end
	return { id = x.id, mode = x.mode, rating = x.rating, partyIds = ids, since = x.since }
end

-- ---------- rate limiting ----------

-- `log` holds the times of the recent hits. True (and the hit is recorded) when fewer than `max` happened in the
-- last `window` seconds.
function OnlineFlow.allow(log: { number }, now: number, max: number, window: number): boolean
	while #log > 0 and now - log[1] >= window do
		table.remove(log, 1)
	end
	if #log >= max then
		return false
	end
	table.insert(log, now)
	return true
end

return OnlineFlow
