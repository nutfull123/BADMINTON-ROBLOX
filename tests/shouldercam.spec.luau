--!strict
-- Ported from the web's src/render/pose.test.ts "shoulderFraming", plus the far side (Roblox seats either side).
local T = require("./t")
local C = require("../src/shared/ShoulderCam")

T.describe("ShoulderCam.framing", function()
	local feet = { x = 1, y = 0, z = 3.5 }

	T.it("sits behind, right of and above the near player when facing the net", function()
		local f = C.framing(feet, 1.78, 0, 0, 1)
		T.near(f.pos.z - feet.z, C.BACK, 1e-9) -- behind = toward the near baseline
		T.near(f.pos.x - feet.x, C.RIGHT, 1e-9)
		T.near(f.pos.y, 1.78 + C.UP, 1e-9)
		T.near(f.dir.x, 0, 1e-9)
		T.near(f.dir.y, 0, 1e-9)
		T.near(f.dir.z, -1, 1e-9)
	end)

	T.it("looks along yaw/pitch and the camera follows the turn", function()
		local f = C.framing(feet, 1.78, math.pi / 2, 0.5, 1)
		T.near(math.sqrt(f.dir.x ^ 2 + f.dir.y ^ 2 + f.dir.z ^ 2), 1, 1e-9)
		T.near(f.dir.y, math.sin(0.5), 1e-9)
		T.truthy(f.dir.x > 0.8, "turned right: forward is +x")
		T.truthy(f.pos.x < feet.x, "so the camera is behind, at -x")
		T.near(f.pos.z - feet.z, C.RIGHT, 1e-9)
	end)

	T.it("on the far side everything turns half way round: behind is -z, looking toward +z", function()
		local far = { x = -1, y = 0, z = -3.5 }
		local f = C.framing(far, 1.78, 0, 0, -1)
		T.near(f.pos.z - far.z, -C.BACK, 1e-9)
		T.near(f.pos.x - far.x, -C.RIGHT, 1e-9)
		T.near(f.dir.z, 1, 1e-9)
	end)
end)
