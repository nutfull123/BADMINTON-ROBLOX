--!strict
local T = require("./t")
local S = require("../src/shared/Snapshot")

local function sample(n: number): S.Snap
	local players: { S.Player } = {}
	for i = 1, n do
		table.insert(players, { userId = if i == 1 then 123456789012 else 0, x = i, y = 0.25, z = -i, facing = 0.5, rx = 0.1, ry = 2, rz = -0.3 })
	end
	return { court = 3, seq = 65535, t = 1234.5678, shuttleVisible = true, sx = 1.5, sy = 2.25, sz = -3, vx = 10, vy = -4, vz = 25, drag = 1.15, players = players }
end

T.describe("Snapshot", function()
	T.it("round-trips with four players under the 1000-byte limit", function()
		local b = S.encode(sample(4))
		T.truthy(buffer.len(b) <= 1000, "size")
		local d = S.decode(b) :: S.Snap
		T.eq(d.court, 3)
		T.eq(d.seq, 65535)
		T.near(d.t, 1234.5678, 1e-9)
		T.eq(d.shuttleVisible, true)
		T.near(d.sz, -3, 1e-6)
		T.near(d.drag, 1.15, 1e-6)
		T.eq(#d.players, 4)
		T.near(d.players[4].z, -4, 1e-6)
		T.near(d.players[2].ry, 2, 1e-6)
		T.eq(d.players[1].userId, 123456789012)
		T.eq(d.players[2].userId, 0)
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
