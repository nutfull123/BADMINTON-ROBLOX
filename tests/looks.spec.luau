--!strict
local T = require("./t")
local EquipmentTuning = require("../src/shared/EquipmentTuning")
local Looks = require("../src/shared/Looks")

T.describe("Looks catalogue", function()
	T.it("defines starter, 8 shop kits (150-400 coins), and 3 academy kits (never sold)", function()
		T.truthy(Looks.KITS[Looks.KIT_STARTER] ~= nil)
		T.eq(Looks.KITS[Looks.KIT_STARTER].price, nil)
		local shopCount = 0
		local academyCount = 0
		for _, id in Looks.KIT_ORDER do
			local k = Looks.KITS[id]
			T.truthy(k ~= nil, `kit {id} exists`)
			if k.academyLevel ~= nil then
				academyCount += 1
				T.eq(k.price, nil, `academy kit {id} is never sold`)
			elseif id ~= Looks.KIT_STARTER then
				shopCount += 1
				T.truthy(k.price ~= nil and k.price >= 150 and k.price <= 400, `shop kit {id} price in 150-400`)
			end
		end
		T.eq(shopCount, 8)
		T.eq(academyCount, 3)
		T.truthy(Looks.ACADEMY_KIT.beginner ~= nil)
		T.truthy(Looks.ACADEMY_KIT.intermediate ~= nil)
		T.truthy(Looks.ACADEMY_KIT.advanced ~= nil)
	end)

	T.it("defines starter and 6 shop socks (60-150 coins)", function()
		T.truthy(Looks.SOCKS[Looks.SOCKS_STARTER] ~= nil)
		T.eq(Looks.SOCKS[Looks.SOCKS_STARTER].price, nil)
		local shopCount = 0
		for _, id in Looks.SOCKS_ORDER do
			local s = Looks.SOCKS[id]
			T.truthy(s ~= nil, `socks {id} exists`)
			if id ~= Looks.SOCKS_STARTER then
				shopCount += 1
				T.truthy(s.price ~= nil and s.price >= 60 and s.price <= 150, `shop socks {id} price in 60-150`)
			end
		end
		T.eq(shopCount, 6)
	end)

	T.it("defines a display colour for every shoe model", function()
		for _, shoeId in EquipmentTuning.SHOE_ORDER do
			local c = Looks.SHOE_COLORS[shoeId]
			T.truthy(c ~= nil, `shoe {shoeId} has a display colour`)
			T.eq(Looks.shoeColor(shoeId), c)
		end
		T.truthy(Looks.shoeColor("unknownShoe") ~= nil)
	end)
end)
