--!strict
-- The town around the dome and the racket shop: grass ground, two ring roads with sidewalks and four avenues between
-- them, rows of buildings facing the roads (shop names on the inner row), street lamps, trees and parked cars.
-- Plain parts from a fixed seed, so every server builds the same town. World.server calls Town.build() once.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Venue = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Venue")) :: any

local Town = {}

local ROAD_W, WALK_W = 22, 7
local ROAD_TOP, WALK_TOP = 0.05, 0.35
-- centre lines of the two ring roads (x = +-x, z = zMin and zMax)
local RING1 = { x = 150, zMin = -95, zMax = 185 }
local RING2 = { x = 262, zMin = -207, zMax = 297 }
local AVENUE_X, AVENUE_Z = 0, 45 -- the avenues joining the rings: north/south at x = 0, east/west at z = 45
local GROUND_HALF = 460

local GRASS = Color3.fromRGB(92, 140, 78)
local ASPHALT = Color3.fromRGB(52, 56, 62)
local CONCRETE = Color3.fromRGB(176, 174, 168)
local STRIPE = Color3.fromRGB(236, 236, 230)
local GLASS = Color3.fromRGB(120, 160, 186)
local WINDOW = Color3.fromRGB(150, 186, 206)
local POLE = Color3.fromRGB(58, 62, 70)
local LAMP = Color3.fromRGB(255, 240, 206)
local TRUNK = Color3.fromRGB(104, 76, 54)
local LEAVES = { Color3.fromRGB(70, 128, 64), Color3.fromRGB(86, 146, 72), Color3.fromRGB(60, 112, 58) }
local WALLS = {
	Color3.fromRGB(214, 200, 178), Color3.fromRGB(186, 120, 96), Color3.fromRGB(150, 160, 172), Color3.fromRGB(230, 222, 208),
	Color3.fromRGB(122, 132, 146), Color3.fromRGB(198, 172, 132), Color3.fromRGB(164, 96, 86), Color3.fromRGB(96, 110, 128),
	Color3.fromRGB(226, 206, 160), Color3.fromRGB(140, 150, 120),
}
local AWNINGS = { Color3.fromRGB(64, 176, 144), Color3.fromRGB(220, 92, 76), Color3.fromRGB(240, 176, 64), Color3.fromRGB(70, 120, 200) }
local CARS = { Color3.fromRGB(200, 60, 52), Color3.fromRGB(240, 240, 236), Color3.fromRGB(40, 44, 52), Color3.fromRGB(64, 110, 190), Color3.fromRGB(150, 156, 162), Color3.fromRGB(236, 190, 60) }
-- fictional shops on the inner row of buildings
local SHOPS = {
	"KOPI CORNER", "MOON BAKERY", "CITY MART", "NOODLE BAR", "BOOK NOOK", "GREEN PHARMACY", "TEA TIME", "PIZZA SPOT",
	"SNEAKER LAB", "FLOWER SHOP", "GYM 24", "BAO HOUSE", "ICE CREAM", "PHONE FIX", "HAIR STUDIO", "GRILL HOUSE",
}

local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, collide: boolean?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = if collide == nil then true else collide
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- A rectangular ring of strips of `width` centred on the rectangle (x = +-halfX, z = zMin..zMax). The long sides
-- along x run the full length; the sides along z stop short of them, so no two strips overlap (no z-fighting).
local function ring(parent: Instance, name: string, halfX: number, zMin: number, zMax: number, width: number, top: number, color: Color3, material: Enum.Material)
	local h = 0.4
	local y = top - h / 2
	for _, z in { zMin, zMax } do
		part(parent, name, Vector3.new(2 * halfX + width, h, width), CFrame.new(0, y, z), color, material)
	end
	local len = zMax - zMin - width
	for _, x in { -halfX, halfX } do
		part(parent, name, Vector3.new(width, h, len), CFrame.new(x, y, (zMin + zMax) / 2), color, material)
	end
end

local function roadRing(parent: Instance, r: { x: number, zMin: number, zMax: number })
	ring(parent, "Road", r.x, r.zMin, r.zMax, ROAD_W, ROAD_TOP, ASPHALT, Enum.Material.Asphalt)
	local off = ROAD_W / 2 + WALK_W / 2
	ring(parent, "Sidewalk", r.x - off, r.zMin + off, r.zMax - off, WALK_W, WALK_TOP, CONCRETE, Enum.Material.Concrete)
	ring(parent, "Sidewalk", r.x + off, r.zMin - off, r.zMax + off, WALK_W, WALK_TOP, CONCRETE, Enum.Material.Concrete)
end

-- One building whose front (local -Z) faces the road; `base` is its centre on the ground.
local function building(parent: Instance, rng: Random, base: CFrame, w: number, h: number, d: number, sign: string?)
	local m = Instance.new("Model")
	m.Name = "Building"
	local wall = WALLS[rng:NextInteger(1, #WALLS)]
	local material = if rng:NextNumber() < 0.35 then Enum.Material.Brick else Enum.Material.Concrete
	part(m, "Body", Vector3.new(w, h, d), base, wall, material)
	part(m, "Roof", Vector3.new(w + 0.6, 0.8, d + 0.6), base * CFrame.new(0, h / 2 + 0.4, 0), wall:Lerp(Color3.new(0, 0, 0), 0.35))
	local front = -d / 2
	part(m, "ShopGlass", Vector3.new(w - 3, 5, 0.3), base * CFrame.new(0, -h / 2 + 3.2, front - 0.1), GLASS, Enum.Material.Glass)
	part(m, "Awning", Vector3.new(w - 2, 0.4, 3), base * CFrame.new(0, -h / 2 + 6.4, front - 1.5), AWNINGS[rng:NextInteger(1, #AWNINGS)])
	for y = 10, h - 4, 7 do
		part(m, "Windows", Vector3.new(w - 3, 3, 0.25), base * CFrame.new(0, -h / 2 + y + 1.5, front - 0.05), WINDOW, Enum.Material.Glass)
	end
	if sign ~= nil then
		local board = part(m, "Sign", Vector3.new(math.min(w - 4, 14), 1.8, 0.3), base * CFrame.new(0, -h / 2 + 7.9, front - 0.2), Color3.fromRGB(34, 38, 46))
		local gui = Instance.new("SurfaceGui")
		gui.Face = Enum.NormalId.Front
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 40
		gui.LightInfluence = 0
		gui.Parent = board
		local t = Instance.new("TextLabel")
		t.Size = UDim2.fromScale(1, 1)
		t.BackgroundTransparency = 1
		t.Font = Enum.Font.GothamBold
		t.TextScaled = true
		t.TextColor3 = Color3.fromRGB(246, 240, 226)
		t.Text = sign
		t.Parent = gui
	end
	m.Parent = parent
end

type Row = {
	axis: "x" | "z", -- the row runs along this axis
	front: number, -- the fronts stand on this line (z for an x row, x for a z row)
	facing: number, -- +1 or -1: the direction (along the other axis) from the buildings to their road
	from: number,
	to: number,
	gap: number?, -- an avenue crosses the row here: no building within 16 studs of it
	minH: number,
	maxH: number,
	maxD: number,
	signs: boolean,
}

local signIndex = 0
local function buildRow(parent: Instance, rng: Random, r: Row)
	local cursor = r.from + rng:NextNumber(1, 3)
	while true do
		local w = rng:NextInteger(14, 26)
		if cursor + w > r.to then
			break
		end
		if r.gap ~= nil and cursor < r.gap + 16 and cursor + w > r.gap - 16 then
			cursor = r.gap + 16 + rng:NextNumber(1, 3)
			continue
		end
		local d = rng:NextInteger(16, r.maxD)
		local h = rng:NextInteger(r.minH, r.maxH)
		local along = cursor + w / 2
		local across = r.front - r.facing * d / 2
		local centre = if r.axis == "x" then Vector3.new(along, h / 2, across) else Vector3.new(across, h / 2, along)
		local toRoad = if r.axis == "x" then Vector3.new(0, 0, r.facing) else Vector3.new(r.facing, 0, 0)
		local sign: string? = nil
		if r.signs then
			signIndex += 1
			sign = SHOPS[(signIndex - 1) % #SHOPS + 1]
		end
		building(parent, rng, CFrame.lookAt(centre, centre + toRoad), w, h, d, sign)
		cursor += w + rng:NextNumber(2, 5)
	end
end

local function lamp(parent: Instance, x: number, z: number)
	part(parent, "LampPole", Vector3.new(0.5, 14, 0.5), CFrame.new(x, WALK_TOP + 7, z), POLE, Enum.Material.Metal)
	part(parent, "LampHead", Vector3.new(1.8, 0.5, 1.8), CFrame.new(x, WALK_TOP + 14.2, z), LAMP, Enum.Material.Neon, false)
end

local function tree(parent: Instance, rng: Random, x: number, z: number)
	local h = rng:NextNumber(6, 9)
	part(parent, "Trunk", Vector3.new(1, h, 1), CFrame.new(x, h / 2, z), TRUNK, Enum.Material.Wood)
	local leaves = LEAVES[rng:NextInteger(1, #LEAVES)]
	local s = rng:NextNumber(6, 8.5)
	local crown = part(parent, "Leaves", Vector3.new(s, s, s), CFrame.new(x, h + s * 0.3, z), leaves, Enum.Material.Grass, false)
	crown.Shape = Enum.PartType.Ball
	local crown2 = part(parent, "Leaves", Vector3.new(s * 0.7, s * 0.7, s * 0.7), CFrame.new(x + s * 0.3, h + s * 0.6, z - s * 0.2), leaves, Enum.Material.Grass, false)
	crown2.Shape = Enum.PartType.Ball
end

local function car(parent: Instance, rng: Random, cf: CFrame)
	local m = Instance.new("Model")
	m.Name = "ParkedCar"
	local paint = CARS[rng:NextInteger(1, #CARS)]
	part(m, "Body", Vector3.new(4.6, 1.6, 9.4), cf * CFrame.new(0, 1.5, 0), paint, Enum.Material.SmoothPlastic)
	part(m, "Cabin", Vector3.new(4.2, 1.5, 5), cf * CFrame.new(0, 3.05, 0.4), GLASS:Lerp(Color3.new(0, 0, 0), 0.3), Enum.Material.Glass)
	for _, p in { Vector3.new(-2.1, 0.75, -3), Vector3.new(2.1, 0.75, -3), Vector3.new(-2.1, 0.75, 3), Vector3.new(2.1, 0.75, 3) } do
		local wheel = part(m, "Wheel", Vector3.new(0.7, 1.5, 1.5), cf * CFrame.new(p), Color3.fromRGB(28, 28, 30), Enum.Material.Rubber)
		wheel.Shape = Enum.PartType.Cylinder
	end
	m.Parent = parent
end

-- True when (x, z) is clear of the dome, the plaza, the roads and the sidewalks (where trees may stand).
local function onGrass(x: number, z: number): boolean
	local dome, shop = Venue.DOME, Venue.SHOP
	if math.abs(x) < dome.halfX + 6 and math.abs(z) < dome.halfZ + 6 then
		return false
	end
	if math.abs(x) < 46 and z > dome.halfZ - 2 and z < shop.centerZ + shop.depth / 2 + 23 then
		return false -- the plaza and the path to the south road
	end
	local edge = ROAD_W / 2 + WALK_W + 4
	return math.abs(x) < RING1.x - edge and z > RING1.zMin + edge and z < RING1.zMax - edge
end

function Town.build(): Model
	local town = Instance.new("Model")
	town.Name = "Town"
	local rng = Random.new(20261202)

	-- the ground just under the dome floor and the plaza (their tops are at y = 0)
	part(town, "Ground", Vector3.new(GROUND_HALF * 2, 2, GROUND_HALF * 2), CFrame.new(0, -1.05, 0), GRASS, Enum.Material.Grass)

	roadRing(town, RING1)
	roadRing(town, RING2)
	-- the avenues between the rings, and the white line along the middle of every road
	local between = RING2.x - RING1.x - ROAD_W
	for _, s in { -1, 1 } do
		local zN, zS = RING1.zMin - ROAD_W / 2, RING1.zMax + ROAD_W / 2
		local lenN = zN - (RING2.zMin + ROAD_W / 2)
		local lenS = (RING2.zMax - ROAD_W / 2) - zS
		if s == -1 then
			part(town, "Avenue", Vector3.new(ROAD_W, 0.4, lenN), CFrame.new(AVENUE_X, ROAD_TOP - 0.21, zN - lenN / 2), ASPHALT, Enum.Material.Asphalt)
		else
			part(town, "Avenue", Vector3.new(ROAD_W, 0.4, lenS), CFrame.new(AVENUE_X, ROAD_TOP - 0.21, zS + lenS / 2), ASPHALT, Enum.Material.Asphalt)
		end
		part(town, "Avenue", Vector3.new(between, 0.4, ROAD_W), CFrame.new(s * (RING1.x + ROAD_W / 2 + between / 2), ROAD_TOP - 0.21, AVENUE_Z), ASPHALT, Enum.Material.Asphalt)
	end
	for _, r in { RING1, RING2 } do
		for _, z in { r.zMin, r.zMax } do
			part(town, "CentreLine", Vector3.new(2 * r.x - ROAD_W, 0.04, 0.4), CFrame.new(0, ROAD_TOP + 0.02, z), STRIPE, Enum.Material.SmoothPlastic, false)
		end
		for _, x in { -r.x, r.x } do
			part(town, "CentreLine", Vector3.new(0.4, 0.04, r.zMax - r.zMin - ROAD_W), CFrame.new(x, ROAD_TOP + 0.02, (r.zMin + r.zMax) / 2), STRIPE, Enum.Material.SmoothPlastic, false)
		end
	end

	-- the path from the plaza to the south road, and a zebra crossing over it
	local plazaEnd = Venue.SHOP.centerZ + Venue.SHOP.depth / 2 + 17
	local walkIn = RING1.zMax - ROAD_W / 2 - WALK_W
	part(town, "PlazaPath", Vector3.new(16, 0.4, walkIn - plazaEnd), CFrame.new(0, WALK_TOP - 0.2, (plazaEnd + walkIn) / 2), CONCRETE, Enum.Material.Concrete)
	for k = -3, 3 do
		part(town, "Zebra", Vector3.new(1.6, 0.04, ROAD_W - 2), CFrame.new(k * 2.6, ROAD_TOP + 0.02, RING1.zMax), STRIPE, Enum.Material.SmoothPlastic, false)
	end

	-- the buildings: outside ring 1, back to back with the ones facing ring 2 from inside, and outside ring 2
	local off = ROAD_W / 2 + WALK_W
	local r1x, r1n, r1s = RING1.x + off, RING1.zMin - off, RING1.zMax + off
	local r2x, r2n, r2s = RING2.x - off, RING2.zMin + off, RING2.zMax - off
	local o2x, o2n, o2s = RING2.x + off, RING2.zMin - off, RING2.zMax + off
	local rows: { Row } = {
		-- facing ring 1 (shops on the ground floor)
		{ axis = "x", front = r1s, facing = -1, from = -r1x, to = r1x, gap = AVENUE_X, minH = 16, maxH = 34, maxD = 30, signs = true },
		{ axis = "x", front = r1n, facing = 1, from = -r1x, to = r1x, gap = AVENUE_X, minH = 16, maxH = 34, maxD = 30, signs = true },
		{ axis = "z", front = r1x, facing = -1, from = r1n, to = r1s, gap = AVENUE_Z, minH = 16, maxH = 34, maxD = 30, signs = true },
		{ axis = "z", front = -r1x, facing = 1, from = r1n, to = r1s, gap = AVENUE_Z, minH = 16, maxH = 34, maxD = 30, signs = true },
		-- facing ring 2 from inside (the x rows stop 30 studs short so they clear the z rows' depth)
		{ axis = "x", front = r2s, facing = 1, from = -r2x + 30, to = r2x - 30, gap = AVENUE_X, minH = 24, maxH = 52, maxD = 28, signs = false },
		{ axis = "x", front = r2n, facing = -1, from = -r2x + 30, to = r2x - 30, gap = AVENUE_X, minH = 24, maxH = 52, maxD = 28, signs = false },
		{ axis = "z", front = r2x, facing = 1, from = r2n, to = r2s, gap = AVENUE_Z, minH = 24, maxH = 52, maxD = 28, signs = false },
		{ axis = "z", front = -r2x, facing = -1, from = r2n, to = r2s, gap = AVENUE_Z, minH = 24, maxH = 52, maxD = 28, signs = false },
		-- the skyline outside ring 2
		{ axis = "x", front = o2s, facing = -1, from = -o2x, to = o2x, minH = 36, maxH = 80, maxD = 36, signs = false },
		{ axis = "x", front = o2n, facing = 1, from = -o2x, to = o2x, minH = 36, maxH = 80, maxD = 36, signs = false },
		{ axis = "z", front = o2x, facing = -1, from = o2n, to = o2s, minH = 36, maxH = 80, maxD = 36, signs = false },
		{ axis = "z", front = -o2x, facing = 1, from = o2n, to = o2s, minH = 36, maxH = 80, maxD = 36, signs = false },
	}
	signIndex = 0
	for _, r in rows do
		buildRow(town, rng, r)
	end

	-- street lamps along the inner sidewalk of ring 1 and around the plaza
	local lampOff = RING1.x - ROAD_W / 2 - WALK_W / 2
	for x = -lampOff, lampOff, 30 do
		lamp(town, x, RING1.zMin + ROAD_W / 2 + WALK_W / 2)
		lamp(town, x, RING1.zMax - ROAD_W / 2 - WALK_W / 2)
	end
	for z = RING1.zMin + 30, RING1.zMax - 30, 30 do
		lamp(town, -lampOff, z)
		lamp(town, lampOff, z)
	end
	for z = Venue.DOME.halfZ + 12, plazaEnd - 4, 20 do
		lamp(town, -38, z)
		lamp(town, 38, z)
	end

	-- trees on the grass between the dome and ring 1
	for x = -RING1.x + 20, RING1.x - 20, 16 do
		for z = RING1.zMin + 20, RING1.zMax - 20, 16 do
			local jx, jz = x + rng:NextNumber(-4, 4), z + rng:NextNumber(-4, 4)
			if onGrass(jx, jz) and rng:NextNumber() < 0.7 then
				tree(town, rng, jx, jz)
			end
		end
	end

	-- cars parked along the outer kerb of ring 1
	local lane = ROAD_W / 2 - 3
	for x = -RING1.x + 20, RING1.x - 20, 26 do
		if math.abs(x - AVENUE_X) > 20 and rng:NextNumber() < 0.6 then
			car(town, rng, CFrame.new(x, ROAD_TOP, RING1.zMax + lane) * CFrame.Angles(0, math.pi / 2, 0))
		end
		if math.abs(x - AVENUE_X) > 20 and rng:NextNumber() < 0.6 then
			car(town, rng, CFrame.new(x, ROAD_TOP, RING1.zMin - lane) * CFrame.Angles(0, -math.pi / 2, 0))
		end
	end
	for z = RING1.zMin + 26, RING1.zMax - 26, 26 do
		for _, s in { -1, 1 } do
			if math.abs(z - AVENUE_Z) > 20 and rng:NextNumber() < 0.5 then
				car(town, rng, CFrame.new(s * (RING1.x + lane), ROAD_TOP, z))
			end
		end
	end

	town.Parent = workspace
	return town
end

return Town
