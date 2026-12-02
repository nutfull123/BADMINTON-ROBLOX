--!strict
-- The other end of Ranked.server: what a reserved server of this place does (game.PrivateServerId ~= "" and no
-- owner). It reads its ticket from MemoryStore (Online.getTicket; the teleport data is only a hint of the key, never
-- the rules) and runs one of two things:
--  * a "match" ticket (ranked queue): wait up to 20 s for exactly the ticket's players, claim court 1 and play a
--    1v1 or 2v2 MatchSession. At the end the ratings (Ranking, via OnlineFlow.applyRatings) go into each player's
--    profile and the leaderboard OrderedDataStore, the result is shown, and everyone goes back to the main pool.
--    Players who never arrive: the match is cancelled, no rating changes.
--  * a "room" ticket (private room): players arrive with the room code, the host presses Start, an unranked match
--    runs on any free court, and the room stays open for another game until everyone leaves.
-- Ranked leavers: when a ranked match starts every player is charged the rating of a loss at once; a win (or a
-- cancel) corrects it at the end. So quitting mid-match never saves a rating, even when the player is gone (and their
-- profile cannot be written) by the time the match ends. A server crash mid-match leaves that loss standing.
-- RoomAction (client -> server): "get", "start" (host), "leave". RankedChanged carries phases arriving, room, result,
-- cancelled (server -> client).
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local OnlineFlow = require(Shared:WaitForChild("OnlineFlow")) :: any
local Ranking = require(Shared:WaitForChild("Ranking")) :: any
local Rules = require(Shared:WaitForChild("Rules")) :: any
local Courts = require(script.Parent:WaitForChild("Courts")) :: any
local MatchSession = require(script.Parent:WaitForChild("MatchSession")) :: any
local Online = require(script.Parent:WaitForChild("Online")) :: any
local PlayerData = require(script.Parent:WaitForChild("PlayerData")) :: any

local RESULT_SECONDS = 8 -- the result card stays this long before everyone goes home
local CANCEL_SECONDS = 4

local roomAction = Online.remote("RemoteFunction", "RoomAction") :: RemoteFunction
local changed = Online.remote("RemoteEvent", "RankedChanged") :: RemoteEvent

if not Online.isReserved() then
	roomAction.OnServerInvoke = function()
		return { ok = false, reason = "not in a room" }
	end
	return
end

local function broadcast(message: { [string]: any })
	for _, p in Players:GetPlayers() do
		changed:FireClient(p, message)
	end
end

-- a loaded profile and a living character: MatchSession.start needs both
local function ready(player: Player): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return PlayerData.get(player) ~= nil and character ~= nil and character:FindFirstChild("HumanoidRootPart") ~= nil and humanoid ~= nil and humanoid.Health > 0
end

local function hintOf(player: Player): string?
	local data = player:GetJoinData().TeleportData
	if type(data) == "table" and type((data :: any).ticket) == "string" then
		return (data :: any).ticket
	end
	return nil
end

local function boardOf(player: Player): any
	local profile = PlayerData.get(player)
	return if profile and profile.ratings then profile.ratings else Ranking.newBoard()
end

local function setRatings(player: Player, board: any)
	local cur = PlayerData.get(player)
	if cur == nil then
		return
	end
	local updated = table.clone(cur)
	updated.ratings = board
	PlayerData.set(player, updated)
end

local function allPlayers(): { Player }
	return Players:GetPlayers()
end

local function cancel(message: string)
	broadcast({ phase = "cancelled", notice = message })
	task.wait(CANCEL_SECONDS)
	Online.home(allPlayers())
end

-- ---------- a ranked match ----------
local function writeLeaderboard(mode: string, userId: number, rating: number)
	Online.retry("leaderboard write", 3, function()
		DataStoreService:GetOrderedDataStore("RankedLB_" .. mode .. "_v1"):SetAsync(tostring(userId), rating)
	end)
end

local function startMatch(ticket: any, seats: { any }, players: { Player }, courtId: number): any?
	local specs: { any } = {}
	for i, seat in seats do
		specs[i] = { player = players[i], side = seat.side, slot = seat.slot }
	end
	local session: any = nil
	local quit: { [number]: boolean } = {} -- who left the court or the server while the match ran
	local originals: { [number]: any } = {}
	local staked: { [number]: any } = {}

	local function finish(result: any)
		task.spawn(function()
			local final: { [number]: any } = {}
			if ticket.ranked then
				local decided = result.finished and result.winner ~= nil
				local left: { [number]: boolean } = {}
				for _, pr in result.players do
					left[pr.player.UserId] = pr.left
				end
				local won: { [number]: any } = if decided then OnlineFlow.applyRatings(ticket, originals, result.winner) else originals
				for _, seat in ticket.seats do
					local uid = seat.userId
					-- undecided: everyone left. The last leaver ends the session at once (before the 0.25 s quit poll
					-- sees them), so a non-error stop reason also counts its leavers; an "error" stop penalizes nobody.
					local penalized = if decided
						then left[uid] == true
						else quit[uid] == true or (left[uid] == true and result.reason ~= nil and result.reason ~= "error")
					final[uid] = if penalized then staked[uid] else won[uid]
					local p = Players:GetPlayerByUserId(uid)
					if p ~= nil then
						setRatings(p, final[uid])
					end
					writeLeaderboard(ticket.mode, uid, final[uid][ticket.mode].rating)
				end
			end
			for i, seat in seats do
				local p = players[i]
				if p.Parent == Players then
					local before = if ticket.ranked then originals[seat.userId][ticket.mode] else nil
					local after = if ticket.ranked then final[seat.userId][ticket.mode] else nil
					local pr: any = nil
					for _, r in result.players do
						if r.player == p then
							pr = r
						end
					end
					changed:FireClient(p, {
						phase = "result",
						ranked = ticket.ranked,
						mode = ticket.mode,
						finished = result.finished,
						won = pr ~= nil and pr.won,
						before = if before then before.rating else nil,
						after = if after then after.rating else nil,
						tier = if after then Ranking.tier(after.rating) else nil,
					})
				end
			end
			if ticket.kind == "match" then
				task.wait(RESULT_SECONDS)
				Online.home(allPlayers())
			end
		end)
	end

	session = MatchSession.start({
		court = Courts.handle(courtId),
		format = Rules.FORMAT_1X15,
		doubles = ticket.mode == "2v2",
		botLevel = "medium",
		humans = specs,
		rewards = ticket.ranked,
		ranked = ticket.ranked == true,
		onEnd = finish,
	})
	if session == nil then
		return nil
	end
	if not Courts.claim(courtId, session, players) then
		pcall(session.stop, "error")
		return nil
	end
	if ticket.ranked then
		for _, seat in ticket.seats do
			local p = Players:GetPlayerByUserId(seat.userId)
			originals[seat.userId] = if p then boardOf(p) else Ranking.newBoard()
		end
		local nearLoses = OnlineFlow.applyRatings(ticket, originals, "far")
		local farLoses = OnlineFlow.applyRatings(ticket, originals, "near")
		for _, seat in ticket.seats do
			staked[seat.userId] = if seat.side == "near" then nearLoses[seat.userId] else farLoses[seat.userId]
			local p = Players:GetPlayerByUserId(seat.userId)
			if p ~= nil then
				setRatings(p, staked[seat.userId])
			end
		end
		task.spawn(function()
			while not session.finished do
				for i, seat in seats do
					if players[i].Parent ~= Players or not session.has(players[i]) then
						quit[seat.userId] = true
					end
				end
				task.wait(0.25)
			end
		end)
	end
	return session
end

local function runMatch(ticket: any)
	local function member(userId: number): boolean
		return OnlineFlow.seatOf(ticket, userId) ~= nil
	end
	local function sendStrangersHome()
		for _, p in allPlayers() do
			if not member(p.UserId) then
				changed:FireClient(p, { phase = "cancelled", notice = "This match is not yours. Heading back." })
				Online.home({ p })
			end
		end
	end
	local conn = Players.PlayerAdded:Connect(sendStrangersHome)
	local need = #ticket.seats
	local deadline = os.clock() + OnlineFlow.ARRIVAL_SECONDS
	local lastSent = -1
	while true do
		sendStrangersHome()
		local here: { Player } = {}
		for _, seat in ticket.seats do
			local p = Players:GetPlayerByUserId(seat.userId)
			if p ~= nil and ready(p) then
				table.insert(here, p)
			end
		end
		if #here == need then
			break
		end
		local left = math.max(0, math.ceil(deadline - os.clock()))
		if left ~= lastSent then
			lastSent = left
			broadcast({ phase = "arriving", have = #here, need = need, left = left })
		end
		if left <= 0 then
			conn:Disconnect()
			return cancel("A player did not arrive. The match was cancelled and no rating changed.")
		end
		task.wait(0.25)
	end
	-- conn stays connected for the life of this server: a late stranger is always sent home
	local players: { Player } = {}
	for i, seat in ticket.seats do
		players[i] = Players:GetPlayerByUserId(seat.userId) :: Player
	end
	if Courts.sessionAt(1) ~= nil or startMatch(ticket, ticket.seats, players, 1) == nil then
		return cancel("The match could not start. No rating changed.")
	end
end

-- ---------- a private room ----------
local room: any = nil -- the roster and phase, once the ticket is read
local playing = false

local function payload(): any
	local roster: { any } = {}
	for _, uid in room.order do
		local p = Players:GetPlayerByUserId(uid)
		if p ~= nil then
			table.insert(roster, { userId = uid, name = p.DisplayName })
		end
	end
	return { phase = "room", code = room.ticket.code, mode = room.ticket.mode, hostId = room.hostId, max = OnlineFlow.maxPlayers(room.ticket.mode), roster = roster, playing = playing }
end

local function pushRoom()
	broadcast(payload())
end

local function runRoom(ticket: any)
	room = { ticket = ticket, order = {} :: { number }, hostId = ticket.host }
	local max = OnlineFlow.maxPlayers(ticket.mode)
	local function add(p: Player)
		if table.find(room.order, p.UserId) ~= nil then
			return
		end
		if #room.order >= max then
			changed:FireClient(p, { phase = "cancelled", notice = "That room is full." })
			Online.home({ p })
			return
		end
		table.insert(room.order, p.UserId)
		pushRoom()
	end
	Players.PlayerAdded:Connect(add)
	for _, p in allPlayers() do
		add(p)
	end
	Players.PlayerRemoving:Connect(function(p: Player)
		local i = table.find(room.order, p.UserId)
		if i == nil then
			return
		end
		table.remove(room.order, i)
		if room.hostId == p.UserId and room.order[1] ~= nil then
			room.hostId = room.order[1] -- the next player to have arrived hosts
		end
		pushRoom()
	end)
	Courts.onChanged(function(_courtId: number, isBusy: boolean)
		if not isBusy and playing then
			playing = false
			pushRoom()
		end
	end)
end

local function startRoomMatch(player: Player): (boolean, string?)
	if room == nil then
		return false, "the room is still loading"
	end
	if room.ticket.kind ~= "room" or room.hostId ~= player.UserId then
		return false, "only the host can start"
	end
	if playing or Courts.sessionOf(player) ~= nil then
		return false, "a match is already running"
	end
	local ids: { number } = { room.hostId }
	for _, uid in room.order do
		if uid ~= room.hostId then
			table.insert(ids, uid)
		end
	end
	local seats = OnlineFlow.roomSeats(room.ticket.mode, ids)
	if seats == nil then
		return false, "you need at least two players"
	end
	local players: { Player } = {}
	for i, seat in seats do
		local p = Players:GetPlayerByUserId(seat.userId)
		if p == nil or not ready(p) then
			return false, "waiting for everyone to load in"
		end
		players[i] = p
	end
	local courtId = Courts.freeCourt()
	if courtId == nil then
		return false, "no free court"
	end
	local ticket = { kind = "room", mode = room.ticket.mode, ranked = false, seats = seats }
	if startMatch(ticket, seats, players, courtId) == nil then
		return false, "could not start the match"
	end
	playing = true
	pushRoom()
	return true, nil
end

-- ---------- the remote ----------
local calls: { [Player]: { number } } = {}
roomAction.OnServerInvoke = function(player: Player, kind: any)
	local log = calls[player] or {}
	calls[player] = log
	if type(kind) ~= "string" or not OnlineFlow.allow(log, os.clock(), 6, 5) then
		return { ok = false, reason = "too fast, try again" }
	end
	if kind == "get" then
		return { ok = true, room = if room then payload() else nil }
	elseif kind == "start" then
		local ok, reason = startRoomMatch(player)
		return { ok = ok, reason = reason }
	elseif kind == "leave" then
		Online.home({ player })
		return { ok = true }
	end
	return { ok = false, reason = "unknown action" }
end

Players.PlayerRemoving:Connect(function(player: Player)
	calls[player] = nil
end)

Online.onTeleportFailed(function(player: Player, message: string)
	changed:FireClient(player, { phase = "cancelled", notice = message })
end)

-- ---------- start ----------
task.spawn(function()
	local first = Players:GetPlayers()[1] or Players.PlayerAdded:Wait()
	local ticket = Online.getTicket(game.PrivateServerId) or Online.getTicket(hintOf(first))
	if ticket == nil then
		return cancel("This match could not be found. Heading back.")
	end
	if ticket.kind == "room" then
		runRoom(ticket)
	else
		runMatch(ticket)
	end
end)
