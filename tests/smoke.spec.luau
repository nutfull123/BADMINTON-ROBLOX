--!strict
local T = require("./t")
local Smoke = require("../src/shared/Smoke")
T.describe("smoke", function()
	T.it("loads a shared module", function()
		T.eq(Smoke.answer, 42)
	end)
end)
