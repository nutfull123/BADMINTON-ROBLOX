--!strict
-- The lobby of every court ("Play" pad), so friends on the same server can play together. One pure Lobby state per
-- court (src/shared/Lobby); this script is the wiring: Match.server fires the LobbyOpen BindableEvent when a player
-- triggers a court's Play pad, the client asks for changes through the LobbyAction RemoteFunction (every argument is
-- checked here, rate limited per player) and sees the result through LobbyChanged (a view per seated player).
-- A seated player is a viewer: closing the panel, walking away, dying or leaving the game removes them. When the
-- countdown ends the court is claimed through Courts and MatchSession.start runs with the lobby's seats; while any
-- session runs on a court its lobby is empty and closed (a court that becomes busy closes the panels of its lobby).
-- LobbyChanged payload: { closed = true, courtId, notice? } or
--   { courtId, courtName, you, hostId, settings = { mode, format, botLevel }, canSolo, countdown (whole seconds)?,
--     seats = { { side, slot, userId?, name?, ready } } }.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Lobby = require(Shared:WaitForChild("Lobby")) :: any
local Courts = require(script.Parent:WaitForChild("Courts")) :: any
local MatchSession = require(script.Parent:WaitForChild("MatchSession")) :: any
local PlayerData = require(script.Parent:WaitForChild("PlayerData")) :: any

local remotes = ReplicatedStorage:WaitForChild("Remotes", 10)
if remotes == nil then
	remotes = Instance.new("Folder")
	remotes.Name = "Remotes"
	remotes.Parent = ReplicatedStorage
end
local function remote(className: string, name: string): Instance
	local r = remotes:FindFirstChild(name) or Instance.new(className)
	r.Name = name
	r.Parent = remotes
	return r
end
local lobbyAction = remote("RemoteFunction", "LobbyAction") :: RemoteFunction
local lobbyChanged = remote("RemoteEvent", "LobbyChanged") :: RemoteEvent

-- Match.server fires (player, courtId) here; a Script cannot be required, so the pad talks to us through this event.
local openEvent = Instance.new("BindableEvent")
openEvent.Name = "LobbyOpen"
openEvent.Parent = script.Parent

local LEAVE_DISTANCE = 40 -- studs from the Play pad: further away and the player is out of the lobby
local MAX_CALLS, WINDOW = 8, 1 -- LobbyAction calls per player per second

local lobbies: { [number]: any } = {} -- court id -> Lobby state
local courtOf: { [Player]: number } = {} -- the lobby a player sits in
local shown: { [number]: number? } = {} -- the countdown second last sent per court

local function stateOf(id: number): any
	local s = lobbies[id]
	if s == nil then
		s = Lobby.create()
		lobbies[id] = s
	end
	return s
end

local function seated(state: any): { Player }
	local out: { Player } = {}
	for _, seat in state.seats do
		local p = if seat.userId ~= nil then Players:GetPlayerByUserId(seat.userId) else nil
		if p ~= nil then
			table.insert(out, p)
		end
	end
	return out
end

local function viewFor(id: number, state: any, player: Player): any
	local seats: { any } = {}
	for _, seat in state.seats do
		local p = if seat.userId ~= nil then Players:GetPlayerByUserId(seat.userId) else nil
		table.insert(seats, { side = seat.side, slot = seat.slot, userId = if p then seat.userId else nil, name = if p then p.DisplayName else nil, ready = seat.ready })
	end
	return {
		courtId = id,
		courtName = Courts.handle(id).court.name,
		you = player.UserId,
		hostId = state.hostId,
		settings = state.settings,
		canSolo = #state.order == 1,
		countdown = if state.countdown ~= nil then math.ceil(state.countdown) else nil,
		seats = seats,
	}
end

local function push(id: number)
	local state = stateOf(id)
	shown[id] = if state.countdown ~= nil then math.ceil(state.countdown) else nil
	for _, p in seated(state) do
		lobbyChanged:FireClient(p, viewFor(id, state, p))
	end
end

-- Empties court `id`'s lobby and closes every panel; `noticeFor` gives a player the toast to show (or nil).
local function dissolve(id: number, noticeFor: ((Player) -> string?)?)
	local state = stateOf(id)
	lobbies[id], shown[id] = Lobby.create(), nil
	for _, p in seated(state) do
		courtOf[p] = nil
		lobbyChanged:FireClient(p, { closed = true, courtId = id, notice = if noticeFor then noticeFor(p) else nil })
	end
end

-- With everyone else ready and the start conditions met, a leave must not leave the lobby waiting for a toggle.
local function resumeCountdown(state: any): any
	if state.countdown == nil and Lobby.canStart(state) then
		local n = table.clone(state)
		n.countdown = Lobby.COUNTDOWN_SECONDS
		return n
	end
	return state
end

local function clearReady(state: any): any
	for _, seat in state.seats do
		if seat.userId ~= nil then
			state = Lobby.setReady(state, seat.userId, false).state
		end
	end
	return state
end

local function leaveSeat(player: Player, notice: string?)
	local id = courtOf[player]
	if id == nil then
		return
	end
	courtOf[player] = nil
	local r = Lobby.leave(stateOf(id), player.UserId)
	lobbies[id] = if #r.state.order == 0 then Lobby.create() else resumeCountdown(r.state)
	lobbyChanged:FireClient(player, { closed = true, courtId = id, notice = notice })
	push(id)
end

local function alive(player: Player): boolean
	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	return char ~= nil and hum ~= nil and hum.Health > 0 and char.PrimaryPart ~= nil
end

local function open(player: Player, id: number)
	if Courts.handle(id) == nil or Courts.sessionAt(id) ~= nil or Courts.sessionOf(player) ~= nil or not alive(player) then
		return
	end
	if courtOf[player] ~= id then
		leaveSeat(player) -- sitting in another court's lobby
		local r = Lobby.join(stateOf(id), player.UserId)
		if not r.ok then
			lobbyChanged:FireClient(player, { closed = true, courtId = id, notice = if r.reason == "match starting" then "A match is starting on this court" else "This lobby is full" })
			return
		end
		lobbies[id], courtOf[player] = r.state, id
	end
	push(id)
end

-- Starts the match for `opts` (Lobby.MatchOpts) on court `id`; false when it could not be started.
local function launch(id: number, opts: any): boolean
	local specs: { any } = {}
	local who: { Player } = {}
	for _, hs in opts.humans do
		local p = Players:GetPlayerByUserId(hs.userId)
		if p == nil or PlayerData.get(p) == nil then
			return false
		end
		table.insert(specs, { player = p, side = hs.side, slot = hs.slot })
		table.insert(who, p)
	end
	local session = MatchSession.start({
		court = Courts.handle(id),
		format = opts.format,
		doubles = opts.doubles,
		botLevel = opts.botLevel,
		humans = specs,
		rewards = true,
	})
	if session == nil then
		return false
	end
	if not Courts.claim(id, session, who) then
		pcall(session.stop, "error")
		return false
	end
	return true -- the Courts listener below closes this lobby
end

local function tryLaunch(id: number, opts: any)
	local ok, started = pcall(launch, id, opts)
	if not ok then
		warn(`CourtLobby launch failed: {tostring(started)}`)
	end
	if not (ok and started) then
		dissolve(id, function()
			return "The match could not start. Check that everyone is loaded and standing on the court."
		end)
	end
end

-- A court that is claimed (a match, a practice, a career match) closes its lobby; a player who joined a session
-- somewhere else leaves the lobby they sat in.
Courts.onChanged(function(courtId: number, busy: boolean, session: any)
	if not busy then
		return
	end
	dissolve(courtId, function(p: Player)
		return if session.has(p) then nil else "Court busy"
	end)
	local others: { Player } = {}
	for p in courtOf do
		if session.has(p) then
			table.insert(others, p)
		end
	end
	for _, p in others do
		leaveSeat(p)
	end
end)

openEvent.Event:Connect(function(player: any, courtId: any)
	if typeof(player) == "Instance" and player:IsA("Player") and type(courtId) == "number" and courtId == math.floor(courtId) then
		open(player, courtId)
	end
end)

-- ---------- the requests ----------
local calls: { [Player]: { number } } = {}
local function rateLimited(player: Player): boolean
	local now = os.clock()
	local log = calls[player] or {}
	calls[player] = log
	while #log > 0 and now - log[1] > WINDOW do
		table.remove(log, 1)
	end
	if #log >= MAX_CALLS then
		return true
	end
	table.insert(log, now)
	return false
end

local function done(id: number, r: any): any
	if not r.ok then
		return { ok = false, reason = r.reason }
	end
	lobbies[id] = r.state
	push(id)
	return { ok = true }
end

lobbyAction.OnServerInvoke = function(player: Player, kind: any, args: any)
	if rateLimited(player) then
		return { ok = false, reason = "too fast, try again" }
	end
	if type(kind) ~= "string" or (args ~= nil and type(args) ~= "table") then
		return { ok = false, reason = "bad request" }
	end
	local a: { [string]: any } = args or {}
	local id = courtOf[player]
	if kind == "leave" then
		leaveSeat(player)
		return { ok = true }
	end
	if id == nil then
		return { ok = false, reason = "you are not in a lobby" }
	end
	local state = stateOf(id)
	if kind == "seat" then
		if (a.side ~= "near" and a.side ~= "far") or (a.slot ~= 1 and a.slot ~= 2) then
			return { ok = false, reason = "bad seat" }
		end
		return done(id, Lobby.switchSeat(state, player.UserId, { side = a.side, slot = a.slot }))
	elseif kind == "ready" then
		if type(a.ready) ~= "boolean" then
			return { ok = false, reason = "bad request" }
		end
		return done(id, Lobby.setReady(state, player.UserId, a.ready))
	elseif kind == "settings" then
		local patch: any = {}
		for _, key in { "mode", "format", "botLevel" } do
			if a[key] ~= nil then
				if type(a[key]) ~= "string" then
					return { ok = false, reason = "bad request" }
				end
				patch[key] = a[key]
			end
		end
		local r = Lobby.setSettings(state, player.UserId, patch)
		if r.ok then
			r.state = clearReady(r.state) -- a new setting needs everyone to say ready again
		end
		return done(id, r)
	elseif kind == "solo" then
		local opts = Lobby.soloOpts(state, player.UserId)
		if opts == nil then
			return { ok = false, reason = "other players are in the lobby" }
		end
		tryLaunch(id, opts)
		return { ok = true }
	end
	return { ok = false, reason = "unknown action" }
end

-- ---------- time: the countdown, and players who walked away ----------
local sinceCheck = 0
RunService.Heartbeat:Connect(function(dt: number)
	for id, state in lobbies do
		if state.countdown ~= nil then
			local r = Lobby.tick(state, dt)
			lobbies[id] = r.state
			if r.launch ~= nil then
				tryLaunch(id, r.launch)
			elseif math.ceil(r.state.countdown) ~= shown[id] then
				push(id)
			end
		end
	end
	sinceCheck += dt
	if sinceCheck < 0.5 then
		return
	end
	sinceCheck = 0
	local gone: { Player } = {}
	for p, id in courtOf do
		local root = if p.Character then p.Character.PrimaryPart else nil
		if not alive(p) or root == nil or (root.Position - Courts.handle(id).padPosition).Magnitude > LEAVE_DISTANCE then
			table.insert(gone, p)
		end
	end
	for _, p in gone do
		leaveSeat(p)
	end
end)

Players.PlayerRemoving:Connect(function(player: Player)
	calls[player] = nil
	leaveSeat(player)
end)
