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
local SoundAssets = require(Shared:WaitForChild("SoundAssets")) :: any

local SWING_KIND = SoundAssets.SWING_KIND
local HIT_KIND = SoundAssets.HIT_KIND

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

type PrevPlayer = {
	action: string?,
	swingT: number?,
	swingSeq: number,
	swingKind: number,
}

type CourtTrack = {
	prevPlayers: { [number]: PrevPlayer },
	prevVel: { x: number, y: number, z: number }?,
	hitSeq: number,
	hitKind: number,
	hitGrade: number,
	pendingEmitHit: number?,
	pendingHitGrade: number?,
}

local tracks: { [number]: CourtTrack } = {}

local function getTrack(courtId: number): CourtTrack
	local tr = tracks[courtId]
	if tr == nil then
		tr = {
			prevPlayers = {},
			prevVel = nil,
			hitSeq = 0,
			hitKind = 0,
			hitGrade = 0,
			pendingEmitHit = nil,
			pendingHitGrade = nil,
		}
		tracks[courtId] = tr
	end
	return tr
end

local function hitPriority(kind: number): number
	if kind == HIT_KIND.SNAP then
		return 3
	elseif kind == HIT_KIND.NET then
		return 2
	elseif kind > 0 then
		return 1
	end
	return 0
end

local function mergeHitKind(existing: number?, incoming: number): number
	if existing == nil or hitPriority(incoming) >= hitPriority(existing) then
		return incoming
	end
	return existing
end

local function classifySwing(p: any): number
	local sw = p.swing
	local sgn = if p.side == "far" then -1 elseif p.side == "near" then 1 elseif p.pos.z < 0 then -1 else 1
	local oppositeSide = sgn * (p.racketHead.x - p.pos.x) < -0.05
	if sw ~= nil then
		if sw.shot == "smash" or sw.shot == "clear" then
			return SWING_KIND.SMASH
		elseif sw.shot == "net" or sw.shot == "drop" then
			return SWING_KIND.NET
		elseif sw.shot == "serveShort" or sw.shot == "serveLong" then
			return SWING_KIND.SERVE
		elseif sw.basic == "backhand" or oppositeSide then
			return SWING_KIND.BACKHAND
		end
		return SWING_KIND.FOREHAND
	end
	if p.racketHead.y > 2.0 then
		return SWING_KIND.SMASH
	elseif p.racketHead.y < 1.1 then
		return SWING_KIND.NET
	elseif oppositeSide then
		return SWING_KIND.BACKHAND
	end
	return SWING_KIND.FOREHAND
end

-- Allows MatchSession or callers to fire explicit hit events (e.g. HIT_KIND.NET or HIT_KIND.SNAP).
function SnapshotSender.emitHit(courtId: number, hitKind: number)
	if hitKind <= 0 then
		return
	end
	local tr = getTrack(courtId)
	tr.pendingEmitHit = mergeHitKind(tr.pendingEmitHit, hitKind)
end

-- Stores the timing grade (Snapshot.GRADES) of the next hit so the snapshot carries it alongside hitSeq/hitKind.
function SnapshotSender.emitHitGrade(courtId: number, hitGrade: number)
	local tr = getTrack(courtId)
	tr.pendingHitGrade = hitGrade
end

-- `entries` is keyed by snapshot index (SnapshotSender.index); `resting`: the shuttle lies still (between points), so a
-- client must not extrapolate its last velocity.
function SnapshotSender.publish(court: any, shuttle: any, entries: { [number]: Entry }, resting: boolean?, explicitHitKind: number?, explicitHitGrade: number?)
	local id: number = court.court.id
	local tr = getTrack(id)
	if explicitHitKind ~= nil and explicitHitKind > 0 then
		tr.pendingEmitHit = mergeHitKind(tr.pendingEmitHit, explicitHitKind)
	end
	if explicitHitGrade ~= nil then
		tr.pendingHitGrade = explicitHitGrade
	end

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
			local prev = tr.prevPlayers[i]
			if prev == nil then
				prev = { action = nil, swingT = nil, swingSeq = 0, swingKind = 0 }
				tr.prevPlayers[i] = prev
			end
			local curSwingT: number? = if p.swing ~= nil then p.swing.t else nil
			local isSwinging = p.action == "swinging" or p.swing ~= nil
			local wasSwinging = prev.action == "swinging" or prev.swingT ~= nil
			local newSwing = (isSwinging and not wasSwinging)
				or (curSwingT ~= nil and prev.swingT ~= nil and curSwingT < prev.swingT)
			if newSwing then
				prev.swingSeq = (prev.swingSeq % 255) + 1
				prev.swingKind = classifySwing(p)
			end
			prev.action = p.action
			prev.swingT = curSwingT

			table.insert(players, {
				userId = e.userId,
				x = p.pos.x, y = p.pos.y, z = p.pos.z,
				facing = p.facing,
				rx = p.racketHead.x, ry = p.racketHead.y, rz = p.racketHead.z,
				swingSeq = prev.swingSeq,
				swingKind = prev.swingKind,
				stamina = p.staminaNow,
				fatigue = p.fatigue,
			})
		else
			tr.prevPlayers[i] = nil
		end
	end

	local sv = shuttle.vel
	if resting then
		tr.prevVel = nil
		if tr.pendingEmitHit ~= nil then
			tr.hitSeq = (tr.hitSeq % 255) + 1
			tr.hitKind = tr.pendingEmitHit
			tr.hitGrade = if tr.pendingEmitHit == HIT_KIND.NET or tr.pendingEmitHit == HIT_KIND.SNAP then 0 else (tr.pendingHitGrade or 0)
			tr.pendingEmitHit = nil
			tr.pendingHitGrade = nil
		end
	else
		local detectedHitKind: number? = nil
		local pv = tr.prevVel
		if pv ~= nil then
			local dx, dy, dz = sv.x - pv.x, sv.y - pv.y, sv.z - pv.z
			local dv2 = dx * dx + dy * dy + dz * dz
			local zReversed = (pv.z * sv.z < 0) and (math.abs(sv.z - pv.z) > 2.5)
			if dv2 > 36 or zReversed then
				local spd = math.sqrt(sv.x * sv.x + sv.y * sv.y + sv.z * sv.z)
				detectedHitKind = if spd >= 36
					then HIT_KIND.SMASH
					elseif spd >= 16 then HIT_KIND.MEDIUM
					else HIT_KIND.LIGHT
			end
		end
		tr.prevVel = { x = sv.x, y = sv.y, z = sv.z }

		if tr.pendingEmitHit ~= nil then
			local chosen = if detectedHitKind ~= nil
				then mergeHitKind(detectedHitKind, tr.pendingEmitHit)
				else tr.pendingEmitHit
			tr.hitSeq = (tr.hitSeq % 255) + 1
			tr.hitKind = chosen
			tr.hitGrade = if chosen == HIT_KIND.NET or chosen == HIT_KIND.SNAP then 0 else (tr.pendingHitGrade or 0)
			tr.pendingEmitHit = nil
			tr.pendingHitGrade = nil
		elseif detectedHitKind ~= nil then
			tr.hitSeq = (tr.hitSeq % 255) + 1
			tr.hitKind = detectedHitKind
			tr.hitGrade = tr.pendingHitGrade or 0
			tr.pendingHitGrade = nil
		end
	end

	local v = if resting then { x = 0, y = 0, z = 0 } else sv
	remote:FireAllClients(Snapshot.encode({
		court = id,
		seq = seq,
		t = workspace:GetServerTimeNow(),
		shuttleVisible = true,
		sx = shuttle.pos.x, sy = shuttle.pos.y, sz = shuttle.pos.z,
		vx = v.x, vy = v.y, vz = v.z,
		drag = shuttle.drag or 1,
		hitSeq = tr.hitSeq,
		hitKind = tr.hitKind,
		hitGrade = tr.hitGrade,
		players = players,
	}))
end

return SnapshotSender
