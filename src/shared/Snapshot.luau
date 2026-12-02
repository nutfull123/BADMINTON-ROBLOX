--!strict
-- Lead contract: the compact court snapshot the server broadcasts so clients can draw the shuttle and the players
-- smoothly (Roblox replicates part CFrames at about 20 Hz). Positions are in sim metres, court-relative.
-- Sent over an UnreliableRemoteEvent (payload limit 1000 bytes): one buffer per court per send.
local Snapshot = {}

Snapshot.REMOTE = "CourtSnapshot" -- UnreliableRemoteEvent in ReplicatedStorage.Remotes, server -> all clients
Snapshot.SEND_HZ = 30
Snapshot.MAX_PLAYERS = 4
-- CollectionService tags on the server-moved parts a client draws from snapshots (attributes: Court = id;
-- actors also Index = player index in the snapshot and Kind = "body" | "racket"). Human players are found by userId.
Snapshot.TAG_SHUTTLE = "SnapShuttle"
Snapshot.TAG_ACTOR = "SnapActor"
Snapshot.GRADES = table.freeze({
	none = 0,
	normal = 1,
	perfect = 2,
	mishit = 3,
})

export type Player = {
	userId: number,
	x: number, y: number, z: number,
	facing: number,
	rx: number, ry: number, rz: number,
	swingSeq: number?,
	swingKind: number?,
	stamina: number?, -- 0..1 (staminaNow), one byte; omitted = 1
	fatigue: number?, -- 0..1, one byte; omitted = 0
} -- 0 = bot; feet, facing, racket head, optional swing pulse, stamina for the power bar
export type Snap = {
	court: number, -- Venue court id
	seq: number, -- 0..65535, wraps
	t: number, -- server time in seconds (workspace:GetServerTimeNow())
	shuttleVisible: boolean,
	sx: number, sy: number, sz: number, -- shuttle position
	vx: number, vy: number, vz: number, -- shuttle velocity
	drag: number, -- shuttle drag multiplier (1 = new)
	hitSeq: number?,
	hitKind: number?,
	hitGrade: number?,
	players: { Player },
}

local HEADER = 1 + 2 + 8 + 1 + 6 * 4 + 4 + 3 + 1 -- court u8, seq u16, t f64, visible u8, 6 x f32, drag f32, hitSeq u8, hitKind u8, hitGrade u8, count u8
local PER_PLAYER = 8 + 7 * 4 + 4 -- userId f64, 7 x f32, swingSeq u8, swingKind u8, stamina u8, fatigue u8

local function byte01(v: number?, default: number): number
	local x = if type(v) == "number" and v == v then v else default
	return math.floor(math.clamp(x, 0, 1) * 255 + 0.5)
end

function Snapshot.size(playerCount: number): number
	return HEADER + PER_PLAYER * playerCount
end

function Snapshot.encode(s: Snap): buffer
	local n = math.min(#s.players, Snapshot.MAX_PLAYERS)
	local b = buffer.create(Snapshot.size(n))
	buffer.writeu8(b, 0, s.court)
	buffer.writeu16(b, 1, s.seq % 65536)
	buffer.writef64(b, 3, s.t)
	buffer.writeu8(b, 11, if s.shuttleVisible then 1 else 0)
	local o = 12
	for _, v in { s.sx, s.sy, s.sz, s.vx, s.vy, s.vz, s.drag } do
		buffer.writef32(b, o, v)
		o += 4
	end
	buffer.writeu8(b, o, (s.hitSeq or 0) % 256)
	o += 1
	buffer.writeu8(b, o, (s.hitKind or 0) % 256)
	o += 1
	buffer.writeu8(b, o, (s.hitGrade or 0) % 256)
	o += 1
	buffer.writeu8(b, o, n)
	o += 1
	for i = 1, n do
		local p = s.players[i]
		buffer.writef64(b, o, p.userId)
		o += 8
		for _, v in { p.x, p.y, p.z, p.facing, p.rx, p.ry, p.rz } do
			buffer.writef32(b, o, v)
			o += 4
		end
		buffer.writeu8(b, o, (p.swingSeq or 0) % 256)
		o += 1
		buffer.writeu8(b, o, (p.swingKind or 0) % 256)
		o += 1
		buffer.writeu8(b, o, byte01(p.stamina, 1))
		o += 1
		buffer.writeu8(b, o, byte01(p.fatigue, 0))
		o += 1
	end
	return b
end

-- Untrusted input on the client side too (it only ever comes from the server, but never error on a bad buffer).
function Snapshot.decode(b: any): Snap?
	if typeof(b) ~= "buffer" or buffer.len(b) < HEADER then
		return nil
	end
	local o = 12
	local f: { number } = {}
	for i = 1, 7 do
		f[i] = buffer.readf32(b, o)
		o += 4
	end
	local hitSeq = buffer.readu8(b, o)
	o += 1
	local hitKind = buffer.readu8(b, o)
	o += 1
	local hitGrade = buffer.readu8(b, o)
	o += 1
	local n = buffer.readu8(b, o)
	o += 1
	if n > Snapshot.MAX_PLAYERS or buffer.len(b) ~= Snapshot.size(n) then
		return nil
	end
	local players: { Player } = {}
	for i = 1, n do
		local userId = buffer.readf64(b, o)
		o += 8
		local v: { number } = {}
		for k = 1, 7 do
			v[k] = buffer.readf32(b, o)
			o += 4
		end
		local swingSeq = buffer.readu8(b, o)
		o += 1
		local swingKind = buffer.readu8(b, o)
		o += 1
		local stamina = buffer.readu8(b, o) / 255
		o += 1
		local fatigue = buffer.readu8(b, o) / 255
		o += 1
		players[i] = {
			userId = userId,
			x = v[1], y = v[2], z = v[3],
			facing = v[4],
			rx = v[5], ry = v[6], rz = v[7],
			swingSeq = swingSeq,
			swingKind = swingKind,
			stamina = stamina,
			fatigue = fatigue,
		}
	end
	return {
		court = buffer.readu8(b, 0),
		seq = buffer.readu16(b, 1),
		t = buffer.readf64(b, 3),
		shuttleVisible = buffer.readu8(b, 11) == 1,
		sx = f[1], sy = f[2], sz = f[3],
		vx = f[4], vy = f[5], vz = f[6],
		drag = f[7],
		hitSeq = hitSeq,
		hitKind = hitKind,
		hitGrade = hitGrade,
		players = players,
	}
end

-- True when seq a is newer than b, allowing for the u16 wrap.
function Snapshot.newer(a: number, b: number): boolean
	local d = (a - b) % 65536
	return d ~= 0 and d < 32768
end

return Snapshot
