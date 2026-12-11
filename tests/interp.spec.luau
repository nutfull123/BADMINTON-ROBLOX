--!strict
local T = require("./t")
local Interp = require("../src/shared/Interp")
local Physics = require("../src/shared/Physics")
local Snapshot = require("../src/shared/Snapshot")

type Snap = Snapshot.Snap
type Opts = {
	vx: number?,
	vy: number?,
	vz: number?,
	drag: number?,
	facing: number?,
	userId: number?,
	visible: boolean?,
}

local function makeSnap(seq: number, t: number, sx: number, sy: number, sz: number, px: number, pz: number, opts: Opts?): Snap
	local o: Opts = opts or {}
	return {
		court = 1,
		seq = seq,
		t = t,
		shuttleVisible = if o.visible == nil then true else o.visible,
		sx = sx,
		sy = sy,
		sz = sz,
		vx = o.vx or 0,
		vy = o.vy or 0,
		vz = o.vz or 0,
		drag = o.drag or 1,
		players = {
			{
				userId = o.userId or 0,
				x = px,
				y = 0,
				z = pz,
				facing = o.facing or 0,
				rx = px + 0.3,
				ry = 1.2,
				rz = pz - 0.2,
			},
		},
	}
end

T.describe("Interp buffer & sequence ordering", function()
	T.it("drops older and duplicate sequence numbers and handles u16 wrap", function()
		local buf = Interp.newBuffer()
		T.eq(Interp.push(buf, makeSnap(65534, 1.0, 0, 2, 0, 0, 3), 1.0), true)
		T.eq(Interp.push(buf, makeSnap(65534, 1.03, 1, 2, 0, 1, 3), 1.03), false) -- duplicate
		T.eq(Interp.push(buf, makeSnap(65533, 0.97, 2, 2, 0, 2, 3), 1.04), false) -- older
		T.eq(Interp.push(buf, makeSnap(0, 1.06, 3, 2, 0, 3, 3), 1.06), true) -- wrapped newer
		T.eq(#buf.snaps, 2)
		T.eq(buf.snaps[2].seq, 0)
	end)

	T.it("trims buffer to MAX_BUFFER keeping the newest snapshots", function()
		local buf = Interp.newBuffer()
		for i = 1, Interp.MAX_BUFFER + 10 do
			Interp.push(buf, makeSnap(i, i * 0.03, i, 2, 0, 0, 3), i * 0.03)
		end
		T.eq(#buf.snaps, Interp.MAX_BUFFER)
		T.eq(buf.snaps[1].seq, 11)
		T.eq(buf.snaps[Interp.MAX_BUFFER].seq, Interp.MAX_BUFFER + 10)
	end)

	T.it("returns nil when stale for more than STALE_AFTER", function()
		local buf = Interp.newBuffer()
		T.eq(Interp.sample(buf, 1.0, 1.0), nil)
		Interp.push(buf, makeSnap(1, 1.0, 0, 2, 0, 0, 3), 10.0)
		T.truthy(Interp.sample(buf, 1.1, 10.4) ~= nil, "fresh at 0.4 s")
		T.eq(Interp.sample(buf, 1.6, 10.51), nil, "stale after 0.5 s")
	end)
end)

T.describe("Interp interpolation", function()
	T.it("interpolates shuttle, player, racket and shortest-path facing at render delay", function()
		local buf = Interp.newBuffer()
		Interp.push(buf, makeSnap(1, 1.0, 0, 2, -2, -1, 3, { facing = -3.0 }), 1.0)
		Interp.push(buf, makeSnap(2, 1.2, 2, 4, 2, 1, 5, { facing = 3.0 }), 1.2)

		-- serverNow = 1.2 -> renderT = 1.1 (exact midpoint alpha = 0.5)
		local pose = Interp.sample(buf, 1.2, 1.2) :: Interp.Pose
		T.truthy(pose ~= nil)
		T.near(pose.sx, 1.0, 1e-6)
		T.near(pose.sy, 3.0, 1e-6)
		T.near(pose.sz, 0.0, 1e-6)
		T.near(pose.players[1].x, 0.0, 1e-6)
		T.near(pose.players[1].z, 4.0, 1e-6)
		T.near(pose.players[1].rx, 0.3, 1e-6)
		-- shortest arc from -3.0 to +3.0 goes through +-pi, not 0
		T.truthy(math.abs(pose.players[1].facing) > 3.0, "shortest angle wrap")
	end)

	T.it("holds the oldest snapshot when render time is earlier than buffer start", function()
		local buf = Interp.newBuffer()
		Interp.push(buf, makeSnap(1, 5.0, 1.5, 2.5, -1, 0.5, 3), 5.0)
		Interp.push(buf, makeSnap(2, 5.1, 3.0, 3.5, 1, 1.5, 4), 5.1)
		local pose = Interp.sample(buf, 5.05, 5.1) :: Interp.Pose -- renderT = 4.95 < 5.0
		T.near(pose.sx, 1.5, 1e-6)
		T.near(pose.players[1].x, 0.5, 1e-6)
	end)
end)

T.describe("Interp extrapolation", function()
	T.it("extrapolates shuttle with Physics.stepShuttle including drag and caps at 150 ms", function()
		local buf = Interp.newBuffer()
		local drag = 1.35
		Interp.push(buf, makeSnap(1, 1.0, 0, 3, -2, 0, 3, { vx = 2, vy = 4, vz = 12, drag = drag }), 1.0)
		Interp.push(buf, makeSnap(2, 1.05, 0.1, 3.1, -1.4, 0.5, 3, { vx = 2, vy = 4, vz = 12, drag = drag }), 1.05)

		-- serverNow = 1.25 -> renderT = 1.15 -> over = 0.10 s (within 0.15 s shuttle cap)
		local pose100 = Interp.sample(buf, 1.25, 1.1) :: Interp.Pose
		local expected100 = Physics.stepShuttle({
			pos = { x = 0.1, y = 3.1, z = -1.4 },
			vel = { x = 2, y = 4, z = 12 },
			drag = drag,
		}, 0.10).state.pos
		T.near(pose100.sx, expected100.x, 1e-6)
		T.near(pose100.sy, expected100.y, 1e-6)
		T.near(pose100.sz, expected100.z, 1e-6)

		-- serverNow = 1.55 -> renderT = 1.45 -> over = 0.40 s, capped at MAX_SHUTTLE_EXTRAP (0.15 s)
		local pose400 = Interp.sample(buf, 1.55, 1.1) :: Interp.Pose
		local expected150 = Physics.stepShuttle({
			pos = { x = 0.1, y = 3.1, z = -1.4 },
			vel = { x = 2, y = 4, z = 12 },
			drag = drag,
		}, Interp.MAX_SHUTTLE_EXTRAP).state.pos
		T.near(pose400.sx, expected150.x, 1e-6)
		T.near(pose400.sy, expected150.y, 1e-6)
		T.near(pose400.sz, expected150.z, 1e-6)
	end)

	T.it("extrapolates players linearly and caps at 100 ms", function()
		local buf = Interp.newBuffer()
		-- velocity: dx/dt = 10 m/s, dz/dt = -4 m/s
		Interp.push(buf, makeSnap(1, 1.0, 0, 2, 0, 0, 4), 1.0)
		Interp.push(buf, makeSnap(2, 1.1, 0, 2, 0, 1.0, 3.6), 1.1)

		-- serverNow = 1.25 -> renderT = 1.15 -> over = 0.05 s
		local pose50 = Interp.sample(buf, 1.25, 1.15) :: Interp.Pose
		T.near(pose50.players[1].x, 1.5, 1e-6)
		T.near(pose50.players[1].z, 3.4, 1e-6)

		-- serverNow = 1.50 -> renderT = 1.40 -> over = 0.30 s, capped at MAX_PLAYER_EXTRAP (0.10 s)
		local pose300 = Interp.sample(buf, 1.50, 1.15) :: Interp.Pose
		T.near(pose300.players[1].x, 2.0, 1e-6)
		T.near(pose300.players[1].z, 3.2, 1e-6)
	end)

	T.it("carries the shuttle velocity, drag and server time that match the drawn position (controls 16.4)", function()
		local buf = Interp.newBuffer()
		Interp.push(buf, makeSnap(1, 1.0, 0, 2, -2, 0, 3, { vx = 1, vy = 2, vz = 10, drag = 1.2 }), 1.0)
		Interp.push(buf, makeSnap(2, 1.2, 2, 4, 2, 0, 3, { vx = 3, vy = -2, vz = 6, drag = 1.2 }), 1.2)

		-- between snapshots: renderT = 1.1, velocity interpolated like the position
		local mid = Interp.sample(buf, 1.2, 1.2) :: Interp.Pose
		T.near(mid.t, 1.1, 1e-9)
		T.near(mid.svx, 2, 1e-9)
		T.near(mid.svy, 0, 1e-9)
		T.near(mid.svz, 8, 1e-9)
		T.near(mid.sdrag, 1.2, 1e-9)

		-- past the newest snapshot: velocity of the physics step, time of the covered extrapolation
		local ahead = Interp.sample(buf, 1.35, 1.2) :: Interp.Pose -- renderT = 1.25, 0.05 s past the newest
		local stepped = Physics.stepShuttle({ pos = { x = 2, y = 4, z = 2 }, vel = { x = 3, y = -2, z = 6 }, drag = 1.2 }, 0.05).state
		T.near(ahead.t, 1.25, 1e-9)
		T.near(ahead.svx, stepped.vel.x, 1e-9)
		T.near(ahead.svy, stepped.vel.y, 1e-9)
		T.near(ahead.svz, stepped.vel.z, 1e-9)
		T.near(ahead.sz, stepped.pos.z, 1e-9)

		-- capped extrapolation: the pose stands for the newest snapshot plus MAX_SHUTTLE_EXTRAP, not the render time
		local far = Interp.sample(buf, 1.6, 1.2) :: Interp.Pose
		T.near(far.t, 1.2 + Interp.MAX_SHUTTLE_EXTRAP, 1e-9)
	end)

	T.it("samples with an explicit delay; delay 0 is the newest state advanced to now", function()
		local buf = Interp.newBuffer()
		Interp.push(buf, makeSnap(1, 1.0, 0, 3, -2, 0, 3, { vx = 0, vy = 0, vz = 10 }), 1.0)
		Interp.push(buf, makeSnap(2, 1.1, 0, 3, -1, 0, 3, { vx = 0, vy = 0, vz = 10 }), 1.1)
		local now = Interp.sample(buf, 1.13, 1.13, 0) :: Interp.Pose
		T.near(now.t, 1.13, 1e-9)
		T.truthy(now.sz > -1, "extrapolated forward from the newest snapshot")
		local drawn = Interp.sample(buf, 1.13, 1.13) :: Interp.Pose
		T.near(drawn.t, 1.13 - Interp.RENDER_DELAY, 1e-9)
	end)

	T.it("yawFor matches CourtView for near (z >= 0) and far (z < 0)", function()
		T.near(Interp.yawFor(3.5, 0.4), -0.4, 1e-9)
		T.near(Interp.yawFor(-3.5, 0.4), math.pi + 0.4, 1e-9)
	end)
end)
