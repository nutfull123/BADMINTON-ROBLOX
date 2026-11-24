--!strict
-- Broadcasts a court's state as Snapshot buffers (src/shared/Snapshot.luau) so clients can draw the shuttle and the
-- players smoothly. The sessions (match, practice) and the exhibition call publish every frame; this throttles to
-- Snapshot.SEND_HZ per court and keeps each court's sequence number.
-- Snapshot player index (the `Index` attribute of the tagged bot parts): near slot 1, far slot 1, near slot 2, far slot 2,
-- so a singles court uses 1 and 2 and a doubles court 1 to 4. Human players carry their UserId, bots 0.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Snapshot = require(Shared:WaitForChild("Snapshot")) :: any

-- Shop.server creates ReplicatedStorage.Remotes; wait for it as Match.server does, make one only if there is no shop.
local remotes = ReplicatedStorage:WaitForChild("Remotes", 10)
if remotes == nil then
	remotes = Instance.new("Folder")
	remotes.Name = "Remotes"
	remotes.Parent = ReplicatedStorage
end
local found = remotes:FindFirstChild(Snapshot.REMOTE)
if found == nil then
	found = Instance.new("UnreliableRemoteEvent")
	found.Name = Snapshot.REMOTE
	found.Parent = remotes
end
local remote = found :: UnreliableRemoteEvent

local INTERVAL = 1 / Snapshot.SEND_HZ
local JITTER = 0.004 -- s: a frame that is this early still sends, so 60 fps frames give 30 Hz and not 20

local SnapshotSender = {}

export type Entry = { state: any, userId: number } -- a sim PlayerState and the player's UserId (0 for a bot)

local INDEX = { near1 = 1, far1 = 2, near2 = 3, far2 = 4 }

function SnapshotSender.index(side: string, slot: number): number
	return INDEX[side .. slot] or 1
end

-- Tags a bot's body and racket parts for the client renderer (the shuttle is tagged by CourtView).
function SnapshotSender.tagActor(court: any, actor: any, index: number)
	local function tag(part: Part, kind: string)
		part:SetAttribute("Court", court.court.id)
		part:SetAttribute("Index", index)
		part:SetAttribute("Kind", kind)
		CollectionService:AddTag(part, Snapshot.TAG_ACTOR)
	end
	tag(actor.body, "body")
	tag(actor.racket, "racket")
end

local lastSent: { [number]: number } = {}
local seqOf: { [number]: number } = {}

-- `entries` is keyed by snapshot index (SnapshotSender.index); `resting`: the shuttle lies still (between points), so a
-- client must not extrapolate its last velocity.
function SnapshotSender.publish(court: any, shuttle: any, entries: { [number]: Entry }, resting: boolean?)
	local id = court.court.id
	local now = os.clock()
	if now - (lastSent[id] or -math.huge) < INTERVAL - JITTER then
		return
	end
	lastSent[id] = now
	local seq = ((seqOf[id] or -1) + 1) % 65536
	seqOf[id] = seq
	local players = {}
	for i = 1, Snapshot.MAX_PLAYERS do
		local e = entries[i]
		if e then
			local p = e.state
			table.insert(players, {
				userId = e.userId,
				x = p.pos.x, y = p.pos.y, z = p.pos.z,
				facing = p.facing,
				rx = p.racketHead.x, ry = p.racketHead.y, rz = p.racketHead.z,
			})
		end
	end
	local v = if resting then { x = 0, y = 0, z = 0 } else shuttle.vel
	remote:FireAllClients(Snapshot.encode({
		court = id,
		seq = seq,
		t = workspace:GetServerTimeNow(),
		shuttleVisible = true,
		sx = shuttle.pos.x, sy = shuttle.pos.y, sz = shuttle.pos.z,
		vx = v.x, vy = v.y, vz = v.z,
		drag = shuttle.drag or 1,
		players = players,
	}))
end

return SnapshotSender
