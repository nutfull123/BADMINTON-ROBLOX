--!strict
local T = require("./t")
local V = require("../src/shared/Venue")

T.describe("Venue", function()
	local hx, hz = V.COURT_FLOOR_M.halfX * V.SCALE, V.COURT_FLOOR_M.halfZ * V.SCALE
	T.it("court floors do not overlap and sit inside the dome", function()
		for i, a in V.COURTS do
			T.truthy(math.abs(a.x) + hx <= V.DOME.halfX and math.abs(a.z) + hz <= V.DOME.halfZ, `court {a.id} inside`)
			for j, b in V.COURTS do
				if i < j then
					T.truthy(math.abs(a.x - b.x) >= 2 * hx or math.abs(a.z - b.z) >= 2 * hz, `courts {a.id},{b.id}`)
				end
			end
		end
	end)
	T.it("the racket shop stands apart from the dome, with a plaza for the spawn in front", function()
		local front = V.SHOP.centerZ - V.SHOP.depth / 2
		T.truthy(front - V.DOME.halfZ >= 30, `plaza depth {front - V.DOME.halfZ}`)
		T.truthy(V.SHOP.width / 2 < V.DOME.halfX, "the shop is narrower than the dome")
	end)
	T.it("the doorway does not open onto a court floor", function()
		for _, c in V.COURTS do
			T.truthy(math.abs(c.x - V.DOME.doorX) >= hx + V.DOME.doorWidth / 2, `court {c.id}`)
		end
	end)
	T.it("spots stay on their own court's floor", function()
		local spots: { { x: number, z: number } } = { V.SPOTS_M.umpireChair, V.SPOTS_M.serviceJudge, V.SPOTS_M.coachNear, V.SPOTS_M.coachFar, V.SPOTS_M.playPad, V.SPOTS_M.practicePad }
		for _, s in V.SPOTS_M.lineJudges do
			table.insert(spots, s)
		end
		for k, s in spots do
			T.truthy(math.abs(s.x) <= V.COURT_FLOOR_M.halfX and math.abs(s.z) <= V.COURT_FLOOR_M.halfZ, `spot {k}`)
		end
		-- the pads (PAD_M square) leave at least 1 m to every official's and coach's spot
		local people: { { x: number, z: number } } = { V.SPOTS_M.serviceJudge, V.SPOTS_M.coachNear, V.SPOTS_M.coachFar }
		for _, s in V.SPOTS_M.lineJudges do
			table.insert(people, s)
		end
		for _, pad in { V.SPOTS_M.playPad, V.SPOTS_M.practicePad } do
			for k, s in people do
				local gap = math.max(math.abs(s.x - pad.x), math.abs(s.z - pad.z)) - V.PAD_M / 2
				T.truthy(gap >= 1, `pad vs person {k}: {gap}`)
			end
		end
		-- the scoreboards stand on the stand rails behind each court, off the court floor and out of the players' view
		for _, b in { V.SPOTS_M.scoreboardNear, V.SPOTS_M.scoreboardFar } do
			T.eq(b.x, 0)
			T.truthy(math.abs(b.z) > V.COURT_FLOOR_M.halfZ + 3, `scoreboard z {b.z}`)
		end
		T.truthy(V.SCOREBOARD_M.w <= 2 and V.SCOREBOARD_M.h <= 1, "smaller than the old 2.4 x 1.2 m boards")
		local c = V.COURTS[2]
		local p = V.at(c, { x = 1, z = -2 })
		T.near(p.x, c.x + V.SCALE, 1e-9)
		T.near(p.z, c.z - 2 * V.SCALE, 1e-9)
		T.eq(V.court(3), V.COURTS[3])
		T.eq(V.court(9), nil)
	end)
end)
