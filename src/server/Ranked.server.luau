--!strict
-- Ranked play and private rooms, main-hall side. The "Ranked" kiosk (a ProximityPrompt named "OpenRanked" in
-- workspace.RankedKiosk, on the west side of the walkway, opposite the Career Desk) opens the client panel; the
-- panel talks to RankedAction (client -> server, every call validated and rate-limited) and listens to RankedChanged.
--
-- Queue: one MemoryStoreSortedMap per mode ("KadRankQ_1v1" / "KadRankQ_2v2", sorted by rating, TTL 120 s, refreshed
-- every 30 s while the player waits). One coordinator per experience at a time: a server with someone queued tries
-- to take a 10 s lock in a MemoryStoreHashMap every 4 s; the holder reads both queues, runs Matchmaker.pick, writes
-- each match's ticket to MemoryStore (Online.putTicket), removes the matched entries and tells every server through
-- MessagingService. A server that holds a matched player teleports them to the reserved server named by the ticket id
-- (TeleportOptions.ReservedServerId): see ReservedMatch.server for the other end.
-- Rooms: Rooms.create / Rooms.find (a 6-character code), then the same reserved-server teleport.
-- Studio with an unpublished place has no cloud services: every online action answers Online.UNAVAILABLE.
local DataStoreService = game:GetService("DataStoreService")
local MessagingService = game:GetService("MessagingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Matchmaker = require(Shared:WaitForChild("Matchmaker")) :: any
local OnlineFlow = require(Shared:WaitForChild("OnlineFlow")) :: any
local Ranking = require(Shared:WaitForChild("Ranking")) :: any
local Courts = require(script.Parent:WaitForChild("Courts")) :: any
local Online = require(script.Parent:WaitForChild("Online")) :: any
local PlayerData = require(script.Parent:WaitForChild("PlayerData")) :: any
local Rooms = require(script.Parent:WaitForChild("Rooms")) :: any

local TOPIC = "KadRankedMatch_v1"
local LOCK_MAP, LOCK_KEY = "KadRankedLock_v1", "coordinator"
local POLL = 4 -- s between coordinator attempts
local LOCK_TTL = 10 -- s; the holder renews it every poll
local REFRESH = 30 -- s between refreshes of this server's queue entries
local QUEUE_MAX = 600 -- s a player may wait before the server drops them from the queue
local INVITE_TTL = 30 -- s a party invite stays open
local LEADERBOARD_STALE = 120 -- s a cached leaderboard is served before a refresh starts
type Mode = "1v1" | "2v2"
local MODES: { Mode } = { "1v1", "2v2" }

local action = Online.remote("RemoteFunction", "RankedAction") :: RemoteFunction
local changed = Online.remote("RemoteEvent", "RankedChanged") :: RemoteEvent

-- Reserved match servers have their own script; the kiosk and the queue live in the main hall only.
if Online.isReserved() then
	action.OnServerInvoke = function()
		return { ok = false, reason = "Ranked play and rooms open from the main hall." }
	end
	return
end

-- ---------- the kiosk: the walkway's west side, mirrored from the Career Desk (x = 5.2, z = 58.5) ----------
local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name, p.Size, p.CFrame, p.Color, p.Material = name, size, cf, color, material
	p.Anchored = true
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function buildKiosk()
	local kiosk = Instance.new("Model")
	kiosk.Name = "RankedKiosk"
	local x, z, floor = -5.2, 58.5, 0.16 -- the Pavement's top is at y = 0.16; the kiosk faces the walkway centre (+x)
	local steel, slate, teal = Color3.fromRGB(96, 108, 124), Color3.fromRGB(34, 40, 50), Color3.fromRGB(64, 176, 144)
	local body = part(kiosk, "Counter", Vector3.new(1.8, 3.2, 3.4), CFrame.new(x, floor + 1.6, z), steel, Enum.Material.Metal)
	part(kiosk, "CounterTop", Vector3.new(2.3, 0.3, 3.9), CFrame.new(x + 0.2, floor + 3.35, z), Color3.fromRGB(244, 240, 232), Enum.Material.Marble)
	local board = part(kiosk, "Board", Vector3.new(0.4, 3, 4.4), CFrame.new(x - 0.8, floor + 5.5, z), slate, Enum.Material.SmoothPlastic)
	part(kiosk, "BoardPostA", Vector3.new(0.3, 3.6, 0.3), CFrame.new(x - 0.8, floor + 5.3, z - 1.9), slate, Enum.Material.Metal)
	part(kiosk, "BoardPostB", Vector3.new(0.3, 3.6, 0.3), CFrame.new(x - 0.8, floor + 5.3, z + 1.9), slate, Enum.Material.Metal)
	part(kiosk, "BoardTrim", Vector3.new(0.5, 0.25, 4.6), CFrame.new(x - 0.78, floor + 7.1, z), teal, Enum.Material.Neon)
	local sg = Instance.new("SurfaceGui")
	sg.Face = Enum.NormalId.Right -- the +x face, towards the walkway
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 40
	sg.Parent = board
	local function line(text: string, y: number, h: number, font: Enum.Font, color: Color3)
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Position, l.Size = UDim2.fromScale(0.03, y), UDim2.fromScale(0.94, h)
		l.Font, l.Text, l.TextColor3, l.TextScaled = font, text, color, true
		l.Parent = sg
	end
	line("RANKED", 0.1, 0.5, Enum.Font.GothamBlack, Color3.fromRGB(248, 250, 252))
	line("LADDER · LEADERBOARD · ROOMS", 0.64, 0.24, Enum.Font.GothamMedium, Color3.fromRGB(150, 226, 196))
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "OpenRanked"
	prompt.ActionText = "Open ranked"
	prompt.ObjectText = "Ranked Kiosk"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 10
	prompt.Parent = body
	kiosk.PrimaryPart = body
	kiosk.Parent = workspace
end
buildKiosk()

-- ---------- state ----------
type Party = { leader: Player, member: Player }
type Queued = { mode: string, id: string, since: number, rating: number, partyIds: { number }, party: Party? }
type Row = { rank: number, userId: number, name: string, rating: number }

local queued: { [Player]: Queued } = {} -- by the leader (or the solo player)
local partyOf: { [Player]: Party } = {}
local invites: { [Player]: { from: Player, expires: number } } = {}
local teleporting: { [Player]: boolean } = {}
local calls: { [Player]: { number } } = {}
local roomCalls: { [Player]: { number } } = {}

local function notify(player: Player, message: { [string]: any })
	if player.Parent == Players then
		changed:FireClient(player, message)
	end
end

local function queueOf(player: Player): Queued?
	local party = partyOf[player]
	return queued[player] or (if party then queued[party.leader] else nil)
end

local function busy(player: Player): boolean
	return queueOf(player) ~= nil or teleporting[player] == true or Courts.sessionOf(player) ~= nil
end

local function boardOf(player: Player): any
	local profile = PlayerData.get(player)
	return if profile and profile.ratings then profile.ratings else Ranking.newBoard()
end

local function dequeue(leader: Player, reason: string?)
	local q = queued[leader]
	if q == nil then
		return
	end
	queued[leader] = nil
	task.spawn(function()
		Online.retry("leave queue", 2, function()
			Online.sortedMap("KadRankQ_" .. q.mode):RemoveAsync(q.id)
		end)
	end)
	notify(leader, { phase = "idle", notice = reason })
	if q.party then
		notify(q.party.member, { phase = "idle", notice = reason })
	end
end

local function dissolve(player: Player, reason: string?)
	local party = partyOf[player]
	if party == nil then
		return
	end
	dequeue(party.leader, reason)
	partyOf[party.leader], partyOf[party.member] = nil, nil
	for _, p in { party.leader, party.member } do
		if p ~= player then
			notify(p, { phase = "idle", notice = reason })
		end
	end
end

-- ---------- leaderboards: top 100 per mode from an OrderedDataStore, cached per server ----------
local boards: { [string]: { rows: { Row }, updated: number } } = {}
local boardsBusy = false
local names: { [number]: string } = {}

local function nameOf(userId: number): string
	local cached = names[userId]
	if cached then
		return cached
	end
	local live = Players:GetPlayerByUserId(userId)
	if live then
		names[userId] = live.DisplayName
		return live.DisplayName
	end
	local ok, name = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	names[userId] = if ok and type(name) == "string" then name else "Player"
	return names[userId]
end

local function refreshBoards()
	if boardsBusy then
		return
	end
	boardsBusy = true
	for _, mode in MODES do
		local ok, found = Online.retry("leaderboard " .. mode, 2, function()
			local store = DataStoreService:GetOrderedDataStore("RankedLB_" .. mode .. "_v1")
			local page = store:GetSortedAsync(false, 100):GetCurrentPage()
			local out: { { userId: number, rating: number } } = {}
			for _, item in page do
				local uid = tonumber(item.key)
				if uid ~= nil and type(item.value) == "number" then
					table.insert(out, { userId = uid, rating = item.value })
				end
			end
			return out
		end)
		if ok then
			local rows: { Row } = {}
			for i, r in found do
				rows[i] = { rank = i, userId = r.userId, name = nameOf(r.userId), rating = r.rating }
			end
			boards[mode] = { rows = rows, updated = os.time() }
		end
	end
	boardsBusy = false
end

local function boardsFor(): any
	local stale = true
	for _, mode in MODES do
		local b = boards[mode]
		if b ~= nil and os.time() - b.updated < LEADERBOARD_STALE then
			stale = false
		end
	end
	if stale and Online.available() then
		task.spawn(refreshBoards)
	end
	local out: { [string]: any } = {}
	for _, mode in MODES do
		out[mode] = if boards[mode] then boards[mode].rows else nil
	end
	return out
end

-- ---------- what the panel shows ----------
local function stateOf(player: Player): any
	local q = queueOf(player)
	local party = partyOf[player]
	local invite: { from: Player, expires: number }? = invites[player]
	if invite ~= nil and (os.clock() > invite.expires or invite.from.Parent ~= Players) then
		invites[player], invite = nil, nil
	end
	local friends: { { userId: number, name: string } } = {}
	for _, p in Players:GetPlayers() do
		if p ~= player and #friends < 24 and PlayerData.get(p) ~= nil and not busy(p) and partyOf[p] == nil then
			table.insert(friends, { userId = p.UserId, name = p.DisplayName })
		end
	end
	return {
		online = Online.available(),
		message = if Online.available() then nil else Online.UNAVAILABLE,
		userId = player.UserId,
		ratings = OnlineFlow.summary(boardOf(player)),
		queue = if q then { mode = q.mode, elapsed = os.time() - q.since, leader = (if q.party then q.party.leader else player) == player } else nil,
		party = if party then { leader = party.leader.DisplayName, member = party.member.DisplayName, isLeader = party.leader == player } else nil,
		invite = if invite then { fromName = invite.from.DisplayName, fromId = invite.from.UserId } else nil,
		friends = friends,
		boards = boardsFor(),
		busy = busy(player),
	}
end

-- ---------- joining the queue ----------
local function meanRating(mode: string, members: { Player }): number
	local sum = 0
	for _, p in members do
		sum += boardOf(p)[mode].rating
	end
	return math.floor(sum / #members + 0.5)
end

local function entryValue(q: Queued): any
	return { id = q.id, mode = q.mode, rating = q.rating, partyIds = q.partyIds, since = q.since }
end

local function joinQueue(player: Player, mode: string): (boolean, string?)
	if not Online.available() then
		return false, Online.UNAVAILABLE
	end
	if not OnlineFlow.validMode(mode) then
		return false, "unknown mode"
	end
	if PlayerData.get(player) == nil then
		return false, "your profile is still loading"
	end
	local party = partyOf[player]
	if party ~= nil and party.leader ~= player then
		return false, "only the party leader can start the search"
	end
	local members: { Player } = if party then { party.leader, party.member } else { player }
	if party ~= nil and mode ~= "2v2" then
		return false, "a party plays 2v2 together: leave the party for singles"
	end
	for _, p in members do
		if p.Parent ~= Players or busy(p) then
			return false, if p == player then "finish what you are doing first" else `{p.DisplayName} is busy`
		end
	end
	local q: Queued = {
		mode = mode,
		id = tostring(player.UserId),
		since = os.time(),
		rating = meanRating(mode, members),
		partyIds = if party then { party.leader.UserId, party.member.UserId } else { player.UserId },
		party = party,
	}
	local ok = Online.retry("join queue", 3, function()
		return Online.sortedMap("KadRankQ_" .. mode):SetAsync(q.id, entryValue(q), OnlineFlow.QUEUE_TTL, q.rating)
	end)
	if not ok then
		return false, Online.UNREACHABLE
	end
	queued[player] = q
	for _, p in members do
		notify(p, { phase = "queued", mode = mode })
	end
	return true, nil
end

-- ---------- a match was made: tell the servers, teleport this server's players ----------
local handled: { [string]: boolean } = {}

local function onMatched(ticketId: string, userIds: { number })
	if handled[ticketId] then
		return
	end
	handled[ticketId] = true
	local mine: { Player } = {}
	for _, uid in userIds do
		local p = Players:GetPlayerByUserId(uid)
		if p ~= nil and queueOf(p) ~= nil and not teleporting[p] then
			table.insert(mine, p)
		end
	end
	for _, p in mine do
		local party = partyOf[p]
		queued[if party then party.leader else p] = nil -- the coordinator already removed the entry
		teleporting[p] = true
		notify(p, { phase = "teleporting" })
	end
	Online.teleport(mine, ticketId, { ticket = ticketId })
end

Online.onTeleportFailed(function(player: Player, message: string)
	if teleporting[player] then
		teleporting[player] = nil
		notify(player, { phase = "idle", notice = message })
	end
end)

local function validMessage(data: any): boolean
	if type(data) ~= "table" or type(data.t) ~= "string" or #data.t < 1 or #data.t > 64 or type(data.u) ~= "table" or #data.u > 4 then
		return false
	end
	for _, uid in data.u do
		if not OnlineFlow.isUserId(uid) then
			return false
		end
	end
	return true
end

task.spawn(function()
	if not Online.available() then
		return
	end
	Online.retry("subscribe", 4, function()
		(MessagingService :: any):SubscribeAsync(TOPIC, function(message: any)
			if validMessage(message.Data) then
				onMatched(message.Data.t, message.Data.u)
			end
		end)
	end)
end)

-- ---------- the coordinator ----------
local function holdsLock(): boolean
	local ok, value = Online.retry("coordinator lock", 1, function()
		return Online.hashMap(LOCK_MAP):UpdateAsync(LOCK_KEY, function(old: any): any
			if old ~= nil and old.job ~= game.JobId then
				return nil -- another server holds it
			end
			return { job = game.JobId }
		end, LOCK_TTL)
	end)
	return ok and value ~= nil
end

local function dispatch(m: any)
	local id = Online.newGuid()
	if not Online.putTicket(OnlineFlow.ticketFromMatch(id, m), OnlineFlow.TICKET_TTL) then
		return -- the entries stay queued and are matched again next time
	end
	for _, entryId in m.entryIds do
		Online.retry("claim entry", 3, function()
			Online.sortedMap("KadRankQ_" .. m.mode):RemoveAsync(entryId)
		end)
	end
	local userIds: { number } = {}
	for _, seat in m.seats do
		table.insert(userIds, seat.userId)
	end
	Online.retry("publish match", 3, function()
		(MessagingService :: any):PublishAsync(TOPIC, { t = id, u = userIds })
	end)
	onMatched(id, userIds) -- this server's own players, without waiting for the message to come back
end

local function coordinate()
	local now = os.time()
	for _, mode in MODES do
		local ok, items = Online.retry("read queue", 1, function()
			return Online.sortedMap("KadRankQ_" .. mode):GetRangeAsync(Enum.SortDirection.Ascending, 200, nil, nil)
		end)
		if ok then
			local entries: { any } = {}
			for _, item in items do
				local e = OnlineFlow.validQueueEntry(item.value)
				if e ~= nil and e.mode == mode then
					table.insert(entries, e)
				end
			end
			for _, m in Matchmaker.pick(entries, now).matches do
				dispatch(m)
			end
		end
	end
end

local function refreshEntries()
	for leader, q in queued do
		if os.time() - q.since > QUEUE_MAX then
			dequeue(leader, "The search timed out. Try again.")
		else
			Online.retry("refresh entry", 2, function()
				if queued[leader] ~= q then
					return nil -- matched or dequeued while an earlier write yielded: never re-insert a stale entry
				end
				return Online.sortedMap("KadRankQ_" .. q.mode):SetAsync(q.id, entryValue(q), OnlineFlow.QUEUE_TTL, q.rating)
			end)
		end
	end
end

task.spawn(function()
	if not Online.available() then
		return
	end
	local sinceRefresh = 0
	while true do
		task.wait(POLL)
		sinceRefresh += POLL
		if next(queued) ~= nil then
			if sinceRefresh >= REFRESH then
				sinceRefresh = 0
				refreshEntries()
			end
			if next(queued) ~= nil and holdsLock() then
				coordinate()
			end
		end
	end
end)

-- ---------- the remote ----------
local function rateLimited(player: Player): boolean
	local log = calls[player] or {}
	calls[player] = log
	return not OnlineFlow.allow(log, os.clock(), 8, 5)
end

local function reply(player: Player, ok: boolean, reason: string?, extra: { [string]: any }?): any
	local out: { [string]: any } = { ok = ok, reason = reason, state = stateOf(player) }
	if extra then
		for k, v in extra do
			out[k] = v
		end
	end
	return out
end

local function inviteTo(player: Player, userId: any): (boolean, string?)
	local target = if OnlineFlow.isUserId(userId) then Players:GetPlayerByUserId(userId) else nil
	if target == nil or target == player then
		return false, "that player is not on this server"
	end
	if partyOf[player] ~= nil or busy(player) then
		return false, "you are already in a party or a match"
	end
	if partyOf[target] ~= nil or busy(target) or PlayerData.get(target) == nil then
		return false, `{target.DisplayName} is busy`
	end
	invites[target] = { from = player, expires = os.clock() + INVITE_TTL }
	notify(target, { phase = "invite", fromName = player.DisplayName, fromId = player.UserId })
	return true, nil
end

local function acceptInvite(player: Player): (boolean, string?)
	local invite = invites[player]
	invites[player] = nil
	if invite == nil or os.clock() > invite.expires or invite.from.Parent ~= Players then
		return false, "the invite ran out"
	end
	local from = invite.from
	if partyOf[from] ~= nil or partyOf[player] ~= nil or busy(from) or busy(player) then
		return false, "one of you is busy"
	end
	local party: Party = { leader = from, member = player }
	partyOf[from], partyOf[player] = party, party
	notify(from, { phase = "idle", notice = `{player.DisplayName} joined your party. Start the 2v2 search.` })
	return true, nil
end

local function createRoom(player: Player, mode: any): (boolean, string?, string?)
	if not Online.available() then
		return false, Online.UNAVAILABLE, nil
	end
	if not OnlineFlow.validMode(mode) then
		return false, "unknown mode", nil
	end
	if busy(player) or partyOf[player] ~= nil then
		return false, "finish what you are doing first (leave your party or the search)", nil
	end
	local log = roomCalls[player] or {}
	roomCalls[player] = log
	if not OnlineFlow.allow(log, os.clock(), 3, 60) then
		return false, "you made several rooms just now: wait a minute", nil
	end
	local code, id = Rooms.create(player, mode)
	if code == nil then
		return false, id, nil
	end
	teleporting[player] = true
	notify(player, { phase = "teleporting" })
	Online.teleport({ player }, id, { ticket = id })
	return true, nil, code
end

local joinCalls: { [Player]: { number } } = {}
local function joinRoom(player: Player, raw: any): (boolean, string?)
	if not Online.available() then
		return false, Online.UNAVAILABLE
	end
	if busy(player) or partyOf[player] ~= nil then
		return false, "finish what you are doing first (leave your party or the search)"
	end
	local log = joinCalls[player] or {}
	joinCalls[player] = log
	if not OnlineFlow.allow(log, os.clock(), 5, 60) then -- every try counts: a code cannot be brute-forced
		return false, "too many tries: wait a minute"
	end
	local code = OnlineFlow.normalizeCode(raw)
	if code == nil then
		return false, "a room code has 6 letters and numbers"
	end
	local room, serviceFailed = Rooms.find(code)
	if room == nil then
		return false, if serviceFailed then Online.UNREACHABLE else "no room with that code (rooms close after 15 minutes)"
	end
	teleporting[player] = true
	notify(player, { phase = "teleporting" })
	Online.teleport({ player }, room.reservedServerId, { ticket = room.reservedServerId })
	return true, nil
end

action.OnServerInvoke = function(player: Player, kind: any, args: any)
	if type(kind) ~= "string" or (args ~= nil and type(args) ~= "table") then
		return { ok = false, reason = "bad request" }
	end
	if rateLimited(player) then
		return { ok = false, reason = "too fast, try again" }
	end
	local a: { [string]: any } = args or {}
	if teleporting[player] then
		return reply(player, false, "teleporting...", nil)
	end
	if kind == "get" then
		return reply(player, true, nil, nil)
	elseif kind == "queue" then
		local ok, reason = joinQueue(player, a.mode)
		return reply(player, ok, reason, nil)
	elseif kind == "cancel" then
		local party = partyOf[player]
		if party ~= nil and party.leader ~= player then
			return reply(player, false, "only the party leader can cancel the search", nil)
		end
		dequeue(player, nil)
		return reply(player, true, nil, nil)
	elseif kind == "invite" then
		local ok, reason = inviteTo(player, a.userId)
		return reply(player, ok, reason, nil)
	elseif kind == "accept" then
		local ok, reason = acceptInvite(player)
		return reply(player, ok, reason, nil)
	elseif kind == "decline" then
		invites[player] = nil
		return reply(player, true, nil, nil)
	elseif kind == "leaveParty" then
		dissolve(player, "The party was left.")
		return reply(player, true, nil, nil)
	elseif kind == "createRoom" then
		local ok, reason, code = createRoom(player, a.mode)
		return reply(player, ok, reason, { code = code })
	elseif kind == "joinRoom" then
		local ok, reason = joinRoom(player, a.code)
		return reply(player, ok, reason, nil)
	end
	return { ok = false, reason = "unknown action" }
end

Players.PlayerRemoving:Connect(function(player: Player)
	local party = partyOf[player]
	if party ~= nil then
		dissolve(player, `{player.DisplayName} left.`)
	end
	dequeue(player, nil)
	invites[player], teleporting[player], calls[player], roomCalls[player], joinCalls[player] = nil, nil, nil, nil, nil
	for target, invite in invites do
		if invite.from == player then
			invites[target] = nil
		end
	end
end)
