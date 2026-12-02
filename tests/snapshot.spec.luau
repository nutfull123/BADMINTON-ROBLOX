--!strict
local T = require("./t")
local Interp = require("../src/shared/Interp")
local S = require("../src/shared/Snapshot")
local SoundAssets = require("../src/shared/SoundAssets")

local function sample(n: number): S.Snap
	local players: { S.Player } = {}
	for i = 1, n do
		table.insert(players, { userId = if i == 1 then 123456789012 else 0, x = i, y = 0.25, z = -i, facing = 0.5, rx = 0.1, ry = 2, rz = -0.3 })
	end
	return { court = 3, seq = 65535, t = 1234.5678, shuttleVisible = true, sx = 1.5, sy = 2.25, sz = -3, vx = 10, vy = -4, vz = 25, drag = 1.15, players = players }
end

T.describe("Snapshot", function()
	T.it("round-trips with four players under the 1000-byte limit and defaults omitted swing/hit fields to 0", function()
		local b = S.encode(sample(4))
		T.eq(buffer.len(b), 204)
		T.truthy(buffer.len(b) <= 1000, "size")
		local d = S.decode(b) :: S.Snap
		T.eq(d.court, 3)
		T.eq(d.seq, 65535)
		T.near(d.t, 1234.5678, 1e-9)
		T.eq(d.shuttleVisible, true)
		T.near(d.sz, -3, 1e-6)
		T.near(d.drag, 1.15, 1e-6)
		T.eq(d.hitSeq, 0)
		T.eq(d.hitKind, 0)
		T.eq(d.hitGrade, 0)
		T.eq(#d.players, 4)
		T.near(d.players[4].z, -4, 1e-6)
		T.near(d.players[2].ry, 2, 1e-6)
		T.eq(d.players[1].userId, 123456789012)
		T.eq(d.players[2].userId, 0)
		T.eq(d.players[1].swingSeq, 0)
		T.eq(d.players[1].swingKind, 0)
	end)
	T.it("round-trips hitSeq, hitKind, hitGrade, swingSeq, and swingKind cleanly", function()
		local snap = sample(2)
		snap.hitSeq = 42
		snap.hitKind = SoundAssets.HIT_KIND.SMASH
		snap.hitGrade = S.GRADES.perfect
		snap.players[1].swingSeq = 17
		snap.players[1].swingKind = SoundAssets.SWING_KIND.BACKHAND
		snap.players[2].swingSeq = 255
		snap.players[2].swingKind = SoundAssets.SWING_KIND.SERVE
		local b = S.encode(snap)
		T.truthy(buffer.len(b) <= 1000, "size")
		local d = S.decode(b) :: S.Snap
		T.eq(d.hitSeq, 42)
		T.eq(d.hitKind, SoundAssets.HIT_KIND.SMASH)
		T.eq(d.hitGrade, S.GRADES.perfect)
		T.eq(d.players[1].swingSeq, 17)
		T.eq(d.players[1].swingKind, SoundAssets.SWING_KIND.BACKHAND)
		T.eq(d.players[2].swingSeq, 255)
		T.eq(d.players[2].swingKind, SoundAssets.SWING_KIND.SERVE)
	end)
	T.it("copies discrete swing, hit pulses, and hitGrade across Interp without interpolating", function()
		local buf = Interp.newBuffer()
		local s1 = sample(1)
		s1.seq, s1.t, s1.hitSeq, s1.hitKind, s1.hitGrade = 1, 1.0, 4, SoundAssets.HIT_KIND.LIGHT, S.GRADES.mishit
		s1.players[1].swingSeq, s1.players[1].swingKind = 2, SoundAssets.SWING_KIND.FOREHAND
		local s2 = sample(1)
		s2.seq, s2.t, s2.hitSeq, s2.hitKind, s2.hitGrade = 2, 1.2, 5, SoundAssets.HIT_KIND.SMASH, S.GRADES.perfect
		s2.players[1].swingSeq, s2.players[1].swingKind = 3, SoundAssets.SWING_KIND.SMASH
		Interp.push(buf, s1, 1.0)
		Interp.push(buf, s2, 1.2)

		local mid = Interp.sample(buf, 1.2, 1.2) :: Interp.Pose
		T.eq(mid.hitSeq, 5)
		T.eq(mid.hitKind, SoundAssets.HIT_KIND.SMASH)
		T.eq(mid.hitGrade, S.GRADES.perfect)
		T.eq(mid.players[1].swingSeq, 3)
		T.eq(mid.players[1].swingKind, SoundAssets.SWING_KIND.SMASH)

		local extrap = Interp.sample(buf, 1.35, 1.35) :: Interp.Pose
		T.eq(extrap.hitSeq, 5)
		T.eq(extrap.hitKind, SoundAssets.HIT_KIND.SMASH)
		T.eq(extrap.hitGrade, S.GRADES.perfect)
		T.eq(extrap.players[1].swingSeq, 3)
		T.eq(extrap.players[1].swingKind, SoundAssets.SWING_KIND.SMASH)
	end)
	T.it("round-trips stamina and fatigue (0..1, one byte each) and Interp carries them", function()
		local snap = sample(2)
		snap.players[1].stamina, snap.players[1].fatigue = 0.37, 0.8
		local d = S.decode(S.encode(snap)) :: S.Snap
		T.near(d.players[1].stamina :: number, 0.37, 1 / 255)
		T.near(d.players[1].fatigue :: number, 0.8, 1 / 255)
		T.eq(d.players[2].stamina, 1, "omitted stamina reads full")
		T.eq(d.players[2].fatigue, 0, "omitted fatigue reads none")
		local buf = Interp.newBuffer()
		local s1, s2 = sample(1), sample(1)
		s1.seq, s1.t = 1, 10
		s2.seq, s2.t = 2, 10.1
		s1.players[1].stamina, s2.players[1].stamina = 0.5, 0.6
		Interp.push(buf, S.decode(S.encode(s1)) :: S.Snap, 0)
		Interp.push(buf, S.decode(S.encode(s2)) :: S.Snap, 0.1)
		local mid = Interp.sample(buf, 10.15, 0.15) :: any
		T.truthy(mid ~= nil and type(mid.players[1].stamina) == "number", "carried")
	end)

	T.it("rejects garbage and wrong lengths", function()
		T.eq(S.decode(nil), nil)
		T.eq(S.decode("x"), nil)
		T.eq(S.decode(buffer.create(5)), nil)
		local b = S.encode(sample(2))
		local longer = buffer.create(buffer.len(b) + 1)
		buffer.copy(longer, 0, b)
		T.eq(S.decode(longer), nil)
	end)
	T.it("orders sequence numbers across the wrap", function()
		T.truthy(S.newer(0, 65535))
		T.truthy(S.newer(10, 5))
		T.truthy(not S.newer(5, 10))
		T.truthy(not S.newer(7, 7))
	end)
end)
