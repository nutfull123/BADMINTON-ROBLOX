--!strict
-- Shared plumbing of online play (Ranked.server, ReservedMatch.server, Rooms): is the game published, am I a
-- reserved match server, retries around the cloud services, teleports with retry, the match tickets in MemoryStore.
-- Every cloud call goes through Online.retry (pcall plus a short backoff), so a service outage or a Studio without
-- API access never throws into game code. Match tickets are the only authority for who plays a reserved server:
-- teleport data is visible to the client and is used as a routing hint only.
local HttpService = game:GetService("HttpService")
local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")

local OnlineFlow = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("OnlineFlow")) :: any

local TICKETS = "KadTickets_v1"
local MAX_TELEPORT_TRIES = 3

local Online = {}

Online.UNAVAILABLE = "Online play needs a published game. Publish the place to Roblox and try again."
Online.UNREACHABLE = "Could not reach Roblox online services right now. Try again in a moment."

-- Studio on an unsaved or unpublished place has PlaceId 0: no teleports, no cross-server services.
function Online.available(): boolean
	return game.PlaceId ~= 0
end

-- A server made by TeleportOptions.ReservedServerId (not a purchased VIP server, which has an owner).
function Online.isReserved(): boolean
	return game.PrivateServerId ~= "" and game.PrivateServerOwnerId == 0
end

-- Runs fn up to `tries` times (0.5 s, 1 s, ... between), returns (true, result) or (false, last error).
function Online.retry(label: string, tries: number, fn: () -> any): (boolean, any)
	local err: any = nil
	for i = 1, tries do
		local ok, res = pcall(fn)
		if ok then
			return true, res
		end
		err = res
		if i < tries then
			task.wait(0.5 * 2 ^ (i - 1))
		end
	end
	warn(`Online: {label} failed: {tostring(err)}`)
	return false, err
end

function Online.hashMap(name: string): any
	return (MemoryStoreService :: any):GetHashMap(name)
end

function Online.sortedMap(name: string): any
	return (MemoryStoreService :: any):GetSortedMap(name)
end

-- ReplicatedStorage.Remotes holds the remote the other scripts made; make the folder only when nobody did.
function Online.remote(className: string, name: string): Instance
	local remotes = ReplicatedStorage:WaitForChild("Remotes", 10)
	if remotes == nil then
		remotes = Instance.new("Folder")
		remotes.Name = "Remotes"
		remotes.Parent = ReplicatedStorage
	end
	local r = remotes:FindFirstChild(name)
	if r == nil then
		r = Instance.new(className)
		r.Name = name
		r.Parent = remotes
	end
	return r :: Instance
end

function Online.newGuid(): string
	return HttpService:GenerateGUID(false)
end

-- ---------- match tickets (MemoryStoreHashMap, keyed by the reserved server's id) ----------

function Online.putTicket(ticket: any, ttl: number): boolean
	local ok = Online.retry("put ticket", 3, function()
		return Online.hashMap(TICKETS):SetAsync(ticket.id, ticket, ttl)
	end)
	return ok
end

-- The sanitized ticket stored under `id`, or nil (missing, expired, malformed, or the service failed).
function Online.getTicket(id: any): any?
	if type(id) ~= "string" or #id < 1 or #id > 64 then
		return nil
	end
	local ok, value = Online.retry("get ticket", 3, function()
		return Online.hashMap(TICKETS):GetAsync(id)
	end)
	if not ok then
		return nil
	end
	local ticket = OnlineFlow.validTicket(value)
	if ticket == nil or ticket.id ~= id then
		return nil
	end
	return ticket
end

-- ---------- teleports ----------

local failListeners: { (player: Player, message: string) -> () } = {}
local tries: { [Player]: number } = {}

-- Called when a teleport finally failed for a player (after the retries of transient errors).
function Online.onTeleportFailed(callback: (player: Player, message: string) -> ())
	table.insert(failListeners, callback)
end

local function failed(player: Player, message: string)
	tries[player] = nil
	for _, cb in failListeners do
		task.spawn(cb, player, message)
	end
end

-- Teleports `players` to the reserved server `reservedServerId` (the first teleport with a new id creates it; every
-- server may send its own players with the same id), or, without an id, to the main server pool. `hint` is plain
-- routing data for the destination, never trusted for rules. Returns false when the call itself threw; a failure
-- reported later by TeleportInitFailed is retried for Failure/Flooded and then goes to onTeleportFailed.
function Online.teleport(players: { Player }, reservedServerId: string?, hint: any?): boolean
	if #players == 0 then
		return true
	end
	local options = Instance.new("TeleportOptions")
	if reservedServerId ~= nil then
		(options :: any).ReservedServerId = reservedServerId
	end
	if hint ~= nil then
		options:SetTeleportData(hint)
	end
	local ok, err = pcall(function()
		(TeleportService :: any):TeleportAsync(game.PlaceId, players, options)
	end)
	if not ok then
		warn(`Online: TeleportAsync threw: {tostring(err)}`)
		for _, p in players do
			failed(p, Online.UNREACHABLE)
		end
	end
	return ok
end

-- Back to the main server pool.
function Online.home(players: { Player })
	local present: { Player } = {}
	for _, p in players do
		if p.Parent == Players then
			table.insert(present, p)
		end
	end
	Online.teleport(present, nil, nil)
end

TeleportService.TeleportInitFailed:Connect(function(player: Player, result: Enum.TeleportResult, message: string, placeId: number, options: TeleportOptions)
	local n = (tries[player] or 0) + 1
	tries[player] = n
	if (result == Enum.TeleportResult.Failure or result == Enum.TeleportResult.Flooded) and n < MAX_TELEPORT_TRIES then
		task.delay(2, function()
			if player.Parent ~= Players then
				return
			end
			local ok = pcall(function()
				(TeleportService :: any):TeleportAsync(placeId, { player }, options)
			end)
			if not ok then
				failed(player, Online.UNREACHABLE)
			end
		end)
		return
	end
	failed(player, if message ~= "" then message else Online.UNREACHABLE)
end)

Players.PlayerRemoving:Connect(function(player: Player)
	tries[player] = nil
end)

return Online
