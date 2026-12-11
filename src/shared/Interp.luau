--!strict
-- Pure snapshot interpolation and bounded extrapolation for smooth client rendering of badminton courts.
-- No Roblox globals: tested in Lune, driven by src/client/CourtRender.client.luau on RenderStepped.
local Physics = require("./Physics")
local Snapshot = require("./Snapshot")

type Snap = Snapshot.Snap
type SnapPlayer = Snapshot.Player

export type Pose = {
	court: number,
	t: number, -- server time the shuttle pose stands for (the render time, or the newest snapshot plus the capped extrapolation)
	shuttleVisible: boolean,
	sx: number,
	sy: number,
	sz: number,
	svx: number, -- shuttle velocity and drag at `t`, consistent with sx/sy/sz (controls spec 16.4)
	svy: number,
	svz: number,
	sdrag: number,
	hitSeq: number?,
	hitKind: number?,
	hitGrade: number?,
	players: { SnapPlayer },
}

export type Buffer = {
	snaps: { Snap },
	lastSeq: number?,
	lastArrival: number,
}

local Interp = {}

Interp.RENDER_DELAY = 0.10 -- s behind server time (100 ms)
Interp.MAX_SHUTTLE_EXTRAP = 0.15 -- s max physics extrapolation for the shuttle (150 ms)
Interp.MAX_PLAYER_EXTRAP = 0.10 -- s max linear extrapolation for players (100 ms)
Interp.STALE_AFTER = 0.50 -- s without a snapshot before stopping local overrides
Interp.MAX_BUFFER = 16 -- max snapshots retained per court

local TWO_PI = math.pi * 2

local function lerp(a: number, b: number, alpha: number): number
	return a + (b - a) * alpha
end

-- Shortest signed angular delta from a to b in (-pi, pi].
local function angleDelta(a: number, b: number): number
	local d = (b - a) % TWO_PI
	if d > math.pi then
		d -= TWO_PI
	end
	return d
end

local function lerpAngle(a: number, b: number, alpha: number): number
	return a + angleDelta(a, b) * alpha
end

-- World Y rotation (radians) matching CourtView.yawFor(side, facing), inferring side from z >= 0 (near) vs z < 0 (far).
function Interp.yawFor(z: number, facing: number): number
	return if z >= 0 then -facing else math.pi + facing
end

function Interp.newBuffer(): Buffer
	return {
		snaps = {},
		lastSeq = nil,
		lastArrival = -math.huge,
	}
end

-- Accepts a decoded snapshot if its seq is newer than the last accepted seq for this court.
-- Keeps snaps sorted by server timestamp `t` and trims to MAX_BUFFER.
function Interp.push(buf: Buffer, snap: Snap, arrivalTime: number): boolean
	if buf.lastSeq ~= nil and not Snapshot.newer(snap.seq, buf.lastSeq) then
		return false
	end
	buf.lastSeq = snap.seq
	buf.lastArrival = arrivalTime

	local snaps = buf.snaps
	local n = #snaps
	if n > 0 and snap.t < snaps[n].t - 1 then
		-- server clock jumped back (e.g., session reset): start fresh
		table.clear(snaps)
		n = 0
	end
	-- insert in ascending timestamp order (almost always at the end)
	local pos = n + 1
	while pos > 1 and snaps[pos - 1].t > snap.t do
		pos -= 1
	end
	table.insert(snaps, pos, snap)
	while #snaps > Interp.MAX_BUFFER do
		table.remove(snaps, 1)
	end
	return true
end

function Interp.isStale(buf: Buffer, arrivalNow: number): boolean
	return #buf.snaps == 0 or (arrivalNow - buf.lastArrival) > Interp.STALE_AFTER
end

local function copyPlayer(p: SnapPlayer): SnapPlayer
	return {
		userId = p.userId,
		x = p.x,
		y = p.y,
		z = p.z,
		facing = p.facing,
		rx = p.rx,
		ry = p.ry,
		rz = p.rz,
		swingSeq = p.swingSeq,
		swingKind = p.swingKind,
		stamina = p.stamina,
		fatigue = p.fatigue,
	}
end

local function copyPlayers(list: { SnapPlayer }): { SnapPlayer }
	local out: { SnapPlayer } = table.create(#list)
	for i, p in list do
		out[i] = copyPlayer(p)
	end
	return out
end

-- The shuttle of `s` stepped `dt` seconds (capped at MAX_SHUTTLE_EXTRAP): position, velocity, and the seconds covered.
local function extrapShuttle(s: Snap, dt: number): (number, number, number, number, number, number, number)
	local clamped = math.clamp(dt, 0, Interp.MAX_SHUTTLE_EXTRAP)
	if not s.shuttleVisible or clamped <= 0 then
		return s.sx, s.sy, s.sz, s.vx, s.vy, s.vz, 0
	end
	local res = Physics.stepShuttle({
		pos = { x = s.sx, y = s.sy, z = s.sz },
		vel = { x = s.vx, y = s.vy, z = s.vz },
		drag = s.drag,
	}, clamped)
	local p, v = res.state.pos, res.state.vel
	return p.x, p.y, p.z, v.x, v.y, v.z, clamped
end

-- Computes the court pose at `serverNow - delay` (default RENDER_DELAY), or nil when stale/empty. A delay of 0 gives
-- the newest server state advanced to now (capped extrapolation), which the local timing cue uses (controls spec 16.4).
function Interp.sample(buf: Buffer, serverNow: number, arrivalNow: number, delay: number?): Pose?
	if Interp.isStale(buf, arrivalNow) then
		return nil
	end
	local snaps = buf.snaps
	local n = #snaps
	local renderT = serverNow - (if delay ~= nil then delay else Interp.RENDER_DELAY)

	-- Before or at the oldest buffered snapshot: hold it without extrapolating backward.
	if renderT <= snaps[1].t then
		local first = snaps[1]
		return {
			court = first.court,
			t = first.t,
			shuttleVisible = first.shuttleVisible,
			sx = first.sx,
			sy = first.sy,
			sz = first.sz,
			svx = first.vx,
			svy = first.vy,
			svz = first.vz,
			sdrag = first.drag,
			hitSeq = first.hitSeq,
			hitKind = first.hitKind,
			hitGrade = first.hitGrade,
			players = copyPlayers(first.players),
		}
	end

	-- Between two buffered snapshots: interpolate.
	for i = 1, n - 1 do
		local a, b = snaps[i], snaps[i + 1]
		if renderT <= b.t then
			local span = b.t - a.t
			local alpha = if span > 1e-6 then math.clamp((renderT - a.t) / span, 0, 1) else 1
			local sx, sy, sz = b.sx, b.sy, b.sz
			local vx, vy, vz = b.vx, b.vy, b.vz
			local visible = b.shuttleVisible
			if a.shuttleVisible and b.shuttleVisible then
				sx = lerp(a.sx, b.sx, alpha)
				sy = lerp(a.sy, b.sy, alpha)
				sz = lerp(a.sz, b.sz, alpha)
				vx = lerp(a.vx, b.vx, alpha)
				vy = lerp(a.vy, b.vy, alpha)
				vz = lerp(a.vz, b.vz, alpha)
				visible = true
			end
			local players: { SnapPlayer } = table.create(#b.players)
			for idx, pb in b.players do
				local pa = a.players[idx]
				if pa ~= nil and pa.userId == pb.userId then
					players[idx] = {
						userId = pb.userId,
						x = lerp(pa.x, pb.x, alpha),
						y = lerp(pa.y, pb.y, alpha),
						z = lerp(pa.z, pb.z, alpha),
						facing = lerpAngle(pa.facing, pb.facing, alpha),
						rx = lerp(pa.rx, pb.rx, alpha),
						ry = lerp(pa.ry, pb.ry, alpha),
						rz = lerp(pa.rz, pb.rz, alpha),
						swingSeq = pb.swingSeq,
						swingKind = pb.swingKind,
						stamina = pb.stamina,
						fatigue = pb.fatigue,
					}
				else
					players[idx] = copyPlayer(pb)
				end
			end
			return {
				court = b.court,
				t = renderT,
				shuttleVisible = visible,
				sx = sx,
				sy = sy,
				sz = sz,
				svx = vx,
				svy = vy,
				svz = vz,
				sdrag = b.drag,
				hitSeq = b.hitSeq,
				hitKind = b.hitKind,
				hitGrade = b.hitGrade,
				players = players,
			}
		end
	end

	-- Past the newest snapshot: extrapolate shuttle with Physics.stepShuttle (<= 150 ms) and players linearly (<= 100 ms).
	local curr = snaps[n]
	local over = renderT - curr.t
	local sx, sy, sz, vx, vy, vz, covered = extrapShuttle(curr, over)
	local players: { SnapPlayer } = table.create(#curr.players)
	local prev = if n >= 2 then snaps[n - 1] else nil
	local span = if prev ~= nil then curr.t - prev.t else 0
	local dtP = math.min(over, Interp.MAX_PLAYER_EXTRAP)

	for idx, pb in curr.players do
		local pa = if prev ~= nil then prev.players[idx] else nil
		if pa ~= nil and pa.userId == pb.userId and span > 1e-4 and dtP > 0 then
			local scale = dtP / span
			players[idx] = {
				userId = pb.userId,
				x = pb.x + (pb.x - pa.x) * scale,
				y = math.max(0, pb.y + (pb.y - pa.y) * scale),
				z = pb.z + (pb.z - pa.z) * scale,
				facing = pb.facing + angleDelta(pa.facing, pb.facing) * scale,
				rx = pb.rx + (pb.rx - pa.rx) * scale,
				ry = math.max(0, pb.ry + (pb.ry - pa.ry) * scale),
				rz = pb.rz + (pb.rz - pa.rz) * scale,
				swingSeq = pb.swingSeq,
				swingKind = pb.swingKind,
				stamina = pb.stamina,
				fatigue = pb.fatigue,
			}
		else
			players[idx] = copyPlayer(pb)
		end
	end

	return {
		court = curr.court,
		t = curr.t + covered,
		shuttleVisible = curr.shuttleVisible,
		sx = sx,
		sy = sy,
		sz = sz,
		svx = vx,
		svy = vy,
		svz = vz,
		sdrag = curr.drag,
		hitSeq = curr.hitSeq,
		hitKind = curr.hitKind,
		hitGrade = curr.hitGrade,
		players = players,
	}
end

return Interp
