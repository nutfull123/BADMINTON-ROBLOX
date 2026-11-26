--!strict
-- Private room codes: code -> { reservedServerId, mode, host } in a MemoryStoreHashMap with a 15 min TTL, plus the
-- room's ticket (kind "room") the reserved server reads. Creating a room makes the reserved server's id; the first
-- teleport to it (the host's) creates the server, a join by code teleports to the same id.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local OnlineFlow = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("OnlineFlow")) :: any
local Online = require(script.Parent:WaitForChild("Online")) :: any

local ROOMS = "KadRooms_v1"
local rng = Random.new()

local Rooms = {}

-- Makes a room for `host`. Returns (code, reservedServerId), or (nil, reason).
function Rooms.create(host: Player, mode: string): (string?, string)
	local id = Online.newGuid()
	local ticket = OnlineFlow.roomTicket(id, mode, host.UserId, "AAAAAA") -- the code is filled in below
	for _ = 1, 5 do
		local code = OnlineFlow.newCode(function()
			return rng:NextNumber()
		end)
		ticket.code = code
		local ok, created = Online.retry("create room", 3, function()
			-- only a free code is taken: a transform that returns nil leaves the old room alone
			return Online.hashMap(ROOMS):UpdateAsync(code, function(old: any): any
				if old ~= nil then
					return nil
				end
				return { reservedServerId = id, mode = mode, host = host.UserId }
			end, OnlineFlow.ROOM_TTL)
		end)
		if not ok then
			return nil, Online.UNREACHABLE
		end
		if created ~= nil then
			if not Online.putTicket(ticket, OnlineFlow.ROOM_TTL) then
				pcall(function()
					Online.hashMap(ROOMS):RemoveAsync(code)
				end)
				return nil, Online.UNREACHABLE
			end
			return code, id
		end
	end
	return nil, "Could not find a free room code, try again."
end

-- The room behind a (normalized) code, or nil. The second result is true when the service failed (not "no such room").
function Rooms.find(code: string): (any?, boolean)
	local ok, value = Online.retry("find room", 3, function()
		return Online.hashMap(ROOMS):GetAsync(code)
	end)
	if not ok then
		return nil, true
	end
	return OnlineFlow.validRoom(value), false
end

return Rooms
