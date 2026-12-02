--!strict
-- Reusable real-size badminton racket model builder (server-side ModuleScript). The shape comes from the
-- racket's spec in EquipmentTuning: shaft from shaftMm, head size and rim from the frame profile, a longer
-- T-joint for head-heavy frames. Dimensions: 67.5 cm total length, head ~23 x 29 cm (compact aero ~5% smaller),
-- using the same studs-per-metre scale as BotDemo.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Tuning = require(Shared:WaitForChild("EquipmentTuning")) :: any
local Venue = require(Shared:WaitForChild("Venue")) :: any
local MeshAssets = require(script.Parent:WaitForChild("MeshAssets")) :: any
local MeshCache = require(script.Parent:WaitForChild("MeshCache")) :: any

-- Local space: origin at the racket's midpoint; +Y points from grip butt toward head tip, +X across head, +Z face normal.
local RacketModel = {}

local SCALE: number = Venue.SCALE

local TIER_ROLE: { [string]: string } = {
	club = "beginner",
	regional = "control",
	national = "speed",
	masters = "power",
}
local STARTER_ROLE: { [string]: string } = {
	starterAttack = "power",
	starterControl = "control",
	starterSpeed = "speed",
	courtline = "beginner",
}

local TOTAL_LEN = 0.675 * SCALE
local GRIP_LEN = 0.185 * SCALE
local CONE_LEN = 0.035 * SCALE
local RIM_SEGMENTS = 20
-- Rim section (m, width in the head plane x depth front to back): box is thick and squarish, aero slim and flat.
local RIM_BY_PROFILE: { [string]: { thick: number, depth: number } } = {
	box = { thick = 0.016, depth = 0.017 },
	hybrid = { thick = 0.013, depth = 0.015 },
	aero = { thick = 0.010, depth = 0.0145 },
	compactAero = { thick = 0.010, depth = 0.0145 },
}
local COMPACT_HEAD = 0.95
-- Drawn shaft radius is 0.8 mm per mm of shaft diameter (1.6x real) so the thin shaft stays visible.
local SHAFT_RADIUS_PER_MM = 0.0008
local TJOINT_LEN = 0.028
local TJOINT_EXTRA_HEAD_HEAVY = 0.012
local GRIP_RADIUS = 0.014 * SCALE

export type Scheme = { primary: Color3, accent: Color3, grip: Color3, strings: Color3 }

-- Our own two-colour frame schemes, one per racket, by role: beginner soft blue/orange, control green/gold,
-- speed bright cyan/white, power deep red/charcoal. None copies a real racket.
local SCHEMES: { [string]: Scheme } = {
	courtline = {
		primary = Color3.fromRGB(48, 56, 66),
		accent = Color3.fromRGB(72, 196, 162),
		grip = Color3.fromRGB(34, 38, 44),
		strings = Color3.fromRGB(235, 245, 242),
	},
	starterAttack = {
		primary = Color3.fromRGB(176, 70, 64),
		accent = Color3.fromRGB(232, 232, 236),
		grip = Color3.fromRGB(46, 40, 42),
		strings = Color3.fromRGB(244, 236, 236),
	},
	starterControl = {
		primary = Color3.fromRGB(88, 160, 120),
		accent = Color3.fromRGB(236, 226, 190),
		grip = Color3.fromRGB(42, 52, 46),
		strings = Color3.fromRGB(240, 244, 236),
	},
	starterSpeed = {
		primary = Color3.fromRGB(96, 196, 214),
		accent = Color3.fromRGB(240, 244, 246),
		grip = Color3.fromRGB(38, 50, 56),
		strings = Color3.fromRGB(238, 248, 250),
	},
	firstRally = {
		primary = Color3.fromRGB(92, 160, 222),
		accent = Color3.fromRGB(244, 150, 72),
		grip = Color3.fromRGB(226, 234, 242),
		strings = Color3.fromRGB(230, 242, 250),
	},
	easyBreeze = {
		primary = Color3.fromRGB(72, 138, 200),
		accent = Color3.fromRGB(255, 192, 112),
		grip = Color3.fromRGB(44, 66, 96),
		strings = Color3.fromRGB(236, 244, 250),
	},
	rookieGlide = {
		primary = Color3.fromRGB(150, 202, 238),
		accent = Color3.fromRGB(236, 116, 62),
		grip = Color3.fromRGB(238, 242, 246),
		strings = Color3.fromRGB(240, 246, 252),
	},
	tidecaller = {
		primary = Color3.fromRGB(40, 128, 98),
		accent = Color3.fromRGB(226, 186, 84),
		grip = Color3.fromRGB(36, 50, 44),
		strings = Color3.fromRGB(240, 244, 234),
	},
	keelBalance = {
		primary = Color3.fromRGB(28, 96, 82),
		accent = Color3.fromRGB(240, 210, 124),
		grip = Color3.fromRGB(28, 38, 36),
		strings = Color3.fromRGB(242, 244, 236),
	},
	steadyAnchor = {
		primary = Color3.fromRGB(88, 152, 84),
		accent = Color3.fromRGB(200, 152, 54),
		grip = Color3.fromRGB(44, 52, 38),
		strings = Color3.fromRGB(238, 242, 228),
	},
	swiftwingPro = {
		primary = Color3.fromRGB(28, 198, 230),
		accent = Color3.fromRGB(244, 250, 252),
		grip = Color3.fromRGB(30, 44, 52),
		strings = Color3.fromRGB(238, 250, 252),
	},
	gustRunner = {
		primary = Color3.fromRGB(70, 224, 220),
		accent = Color3.fromRGB(232, 246, 250),
		grip = Color3.fromRGB(26, 48, 52),
		strings = Color3.fromRGB(240, 252, 250),
	},
	razorDraft = {
		primary = Color3.fromRGB(240, 248, 250),
		accent = Color3.fromRGB(22, 186, 224),
		grip = Color3.fromRGB(30, 40, 48),
		strings = Color3.fromRGB(236, 248, 252),
	},
	skyfallBreaker = {
		primary = Color3.fromRGB(150, 28, 40),
		accent = Color3.fromRGB(44, 44, 50),
		grip = Color3.fromRGB(30, 26, 28),
		strings = Color3.fromRGB(246, 232, 232),
	},
	emberFang = {
		primary = Color3.fromRGB(46, 44, 50),
		accent = Color3.fromRGB(204, 54, 40),
		grip = Color3.fromRGB(26, 24, 26),
		strings = Color3.fromRGB(244, 230, 226),
	},
	ironCrest = {
		primary = Color3.fromRGB(98, 20, 34),
		accent = Color3.fromRGB(216, 74, 60),
		grip = Color3.fromRGB(34, 28, 30),
		strings = Color3.fromRGB(248, 236, 232),
	},
}

RacketModel.SCHEMES = SCHEMES
RacketModel.SCALE = SCALE
RacketModel.LENGTH = TOTAL_LEN

local function makePart(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material?,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	if shape then
		p.Shape = shape
	end
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function roleFor(racketId: string): string
	local fixed = STARTER_ROLE[racketId]
	if fixed ~= nil then
		return fixed
	end
	local def = Tuning.RACKETS[racketId]
	if def ~= nil and def.tier ~= nil and TIER_ROLE[def.tier] ~= nil then
		return TIER_ROLE[def.tier]
	end
	return "beginner"
end

-- Maps the mesh bounding box's longest axis onto +Y (handle -> head) and widest remaining axis onto +X (head width).
local function alignRotation(size: Vector3): CFrame
	if size.X >= size.Y and size.X >= size.Z then
		local rot = CFrame.Angles(0, 0, math.pi / 2)
		return if size.Z > size.Y then CFrame.Angles(0, math.pi / 2, 0) * rot else rot
	elseif size.Z >= size.Y and size.Z >= size.X then
		local rot = CFrame.Angles(-math.pi / 2, 0, 0)
		return if size.Y > size.X then CFrame.Angles(0, math.pi / 2, 0) * rot else rot
	end
	return if size.Z > size.X then CFrame.Angles(0, math.pi / 2, 0) else CFrame.new()
end

-- Clones the AI-generated mesh template for `racketId` (its own, else its role's), scales it to TOTAL_LEN (675 mm at Venue.SCALE),
-- places an invisible Grip PrimaryPart at the exact same pivot as the part-built model, and flattens BaseParts as
-- direct children so Avatar/Rigs hand welds and shop stands line up identically. Baked mesh textures are preserved.
local function buildFromMesh(racketId: string, cframe: CFrame): Model?
	-- the racket's own model; when it has none (or it fails to load) the shared model of its role
	local own = MeshAssets.RACKET_BY_ID[racketId]
	local shared = MeshAssets.RACKET[roleFor(racketId)]
	local loaded = if type(own) == "number" and own > 0 then MeshCache.get(own) else nil
	if loaded == nil and type(shared) == "number" then
		loaded = MeshCache.get(shared)
	end
	if loaded == nil then
		return nil
	end

	local parts: { BasePart } = {}
	for _, d in loaded:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(parts, d)
		end
	end
	if #parts == 0 then
		loaded:Destroy()
		return nil
	end

	local _, rawSize = loaded:GetBoundingBox()
	local maxDim = math.max(rawSize.X, rawSize.Y, rawSize.Z)
	if maxDim <= 1e-4 then
		loaded:Destroy()
		return nil
	end
	loaded:ScaleTo(TOTAL_LEN / maxDim)

	local boxCF, boxSize = loaded:GetBoundingBox()
	local toWorld = cframe * alignRotation(boxSize) * boxCF:Inverse()

	local model = Instance.new("Model")
	model.Name = `Racket_{racketId}`

	local gripCenterY = -TOTAL_LEN / 2 + GRIP_LEN / 2
	local grip = Instance.new("Part")
	grip.Name = "Grip"
	grip.Anchored = true
	grip.CanCollide = false
	grip.CanQuery = false
	grip.Massless = true
	grip.Transparency = 1
	grip.Size = Vector3.new(GRIP_LEN, GRIP_RADIUS * 2, GRIP_RADIUS * 2)
	grip.CFrame = cframe * CFrame.new(0, gripCenterY, 0) * CFrame.Angles(0, 0, math.pi / 2)
	grip.Parent = model
	model.PrimaryPart = grip

	for _, p in parts do
		p.CFrame = toWorld * p.CFrame
		p.Anchored = true
		p.Massless = true
		p.CanCollide = false
		p.CanQuery = false
		p.Parent = model
	end

	loaded:Destroy()
	return model
end

local function buildProcedural(racketId: string, spec: any, scheme: Scheme, cframe: CFrame): Model
	local headScale = if spec.profile == "compactAero" then COMPACT_HEAD else 1
	local HEAD_W = 0.23 * SCALE * headScale
	local HEAD_H = 0.29 * SCALE * headScale
	local SHAFT_LEN = TOTAL_LEN - GRIP_LEN - CONE_LEN - HEAD_H
	local rim = RIM_BY_PROFILE[spec.profile] or RIM_BY_PROFILE.hybrid
	local RIM_THICK = rim.thick * SCALE
	local RIM_DEPTH = rim.depth * SCALE
	local SHAFT_RADIUS = (spec.shaftMm or 6.8) * SHAFT_RADIUS_PER_MM * SCALE
	local tLen = (TJOINT_LEN + (if spec.balance == "headHeavy" then TJOINT_EXTRA_HEAD_HEAVY else 0)) * SCALE
	local model = Instance.new("Model")
	model.Name = `Racket_{racketId}`

	local yBottom = -TOTAL_LEN / 2

	-- 1. Wrapped grip (cylinder along Y: rotate cylinder's X axis onto Y via CFrame.Angles(0, 0, pi/2))
	local gripCenterY = yBottom + GRIP_LEN / 2
	local grip = makePart(
		model,
		"Grip",
		Vector3.new(GRIP_LEN, GRIP_RADIUS * 2, GRIP_RADIUS * 2),
		cframe * CFrame.new(0, gripCenterY, 0) * CFrame.Angles(0, 0, math.pi / 2),
		scheme.grip,
		Enum.Material.Fabric,
		Enum.PartType.Cylinder
	)
	model.PrimaryPart = grip

	-- Butt cap at the bottom of the handle
	local buttLen = 0.016 * SCALE
	makePart(
		model,
		"ButtCap",
		Vector3.new(buttLen, GRIP_RADIUS * 2.15, GRIP_RADIUS * 2.15),
		cframe * CFrame.new(0, yBottom + buttLen / 2, 0) * CFrame.Angles(0, 0, math.pi / 2),
		scheme.accent,
		Enum.Material.SmoothPlastic,
		Enum.PartType.Cylinder
	)

	-- Subtle grip wrap bands
	for i = 1, 5 do
		local gy = yBottom + GRIP_LEN * (0.16 + (i - 1) * 0.17)
		makePart(
			model,
			`GripBand{i}`,
			Vector3.new(0.006 * SCALE, GRIP_RADIUS * 2.08, GRIP_RADIUS * 2.08),
			cframe * CFrame.new(0, gy, 0) * CFrame.Angles(0.18, 0, math.pi / 2),
			scheme.accent,
			Enum.Material.Fabric,
			Enum.PartType.Cylinder
		)
	end

	-- 2. Cone / ferrule transitioning grip to shaft
	local coneCenterY = yBottom + GRIP_LEN + CONE_LEN / 2
	makePart(
		model,
		"Cone",
		Vector3.new(CONE_LEN, GRIP_RADIUS * 1.45, GRIP_RADIUS * 1.45),
		cframe * CFrame.new(0, coneCenterY, 0) * CFrame.Angles(0, 0, math.pi / 2),
		scheme.primary,
		Enum.Material.SmoothPlastic,
		Enum.PartType.Cylinder
	)

	-- 3. Thin shaft
	local shaftStartY = yBottom + GRIP_LEN + CONE_LEN
	local shaftCenterY = shaftStartY + SHAFT_LEN / 2
	makePart(
		model,
		"Shaft",
		Vector3.new(SHAFT_LEN, SHAFT_RADIUS * 2, SHAFT_RADIUS * 2),
		cframe * CFrame.new(0, shaftCenterY, 0) * CFrame.Angles(0, 0, math.pi / 2),
		scheme.primary,
		Enum.Material.Metal,
		Enum.PartType.Cylinder
	)

	-- 4. T-joint connecting shaft to the oval rim
	local headCenterY = shaftStartY + SHAFT_LEN + HEAD_H / 2
	local rx = HEAD_W / 2
	local ry = HEAD_H / 2
	makePart(
		model,
		"TJoint",
		Vector3.new(0.042 * SCALE, tLen, RIM_DEPTH * 1.15),
		cframe * CFrame.new(0, headCenterY - ry + 0.008 * SCALE - (tLen - TJOINT_LEN * SCALE) / 2, 0), -- top end stays put, extra length goes down the throat
		scheme.accent,
		Enum.Material.Metal
	)

	-- 5. Oval rim from RIM_SEGMENTS (20) small parts
	for i = 1, RIM_SEGMENTS do
		local a0 = ((i - 1) / RIM_SEGMENTS) * math.pi * 2
		local a1 = (i / RIM_SEGMENTS) * math.pi * 2
		local p0 = Vector3.new(math.sin(a0) * rx, headCenterY + math.cos(a0) * ry, 0)
		local p1 = Vector3.new(math.sin(a1) * rx, headCenterY + math.cos(a1) * ry, 0)
		local mid = (p0 + p1) * 0.5
		local delta = p1 - p0
		local segLen = delta.Magnitude + RIM_THICK * 0.35
		local angle = math.atan2(delta.Y, delta.X)
		-- Accent colour on the top crown and lower-side stripes; primary elsewhere
		local useAccent = i <= 2 or i >= RIM_SEGMENTS - 1 or i == 7 or i == 14
		makePart(
			model,
			`Rim{i}`,
			Vector3.new(segLen, RIM_THICK, RIM_DEPTH),
			cframe * CFrame.new(mid) * CFrame.Angles(0, 0, angle),
			if useAccent then scheme.accent else scheme.primary,
			Enum.Material.SmoothPlastic
		)
	end

	-- 6. Translucent string bed (oval slices + subtle grid lines)
	local slices = 7
	for s = 1, slices do
		local frac = -0.82 + (s - 1) * (1.64 / (slices - 1))
		local sliceY = headCenterY + frac * ry
		local halfSpan = rx * math.sqrt(math.max(0.04, 1 - frac * frac)) * 0.94
		local sliceH = (HEAD_H * 0.92) / slices
		local bed = makePart(
			model,
			`StringBed{s}`,
			Vector3.new(halfSpan * 2, sliceH, 0.0025 * SCALE),
			cframe * CFrame.new(0, sliceY, 0),
			scheme.strings,
			Enum.Material.Glass
		)
		bed.Transparency = 0.68
	end

	return model
end

local function toColor3(c: any, fallback: Color3): Color3
	if type(c) == "table" and type(c.r) == "number" and type(c.g) == "number" and type(c.b) == "number" then
		return Color3.fromRGB(c.r, c.g, c.b)
	end
	return fallback
end

-- Build a real-size badminton racket Model for `racketId`, placed at `cframe`.
-- When `customDef` is provided, always builds procedurally with the player's crafted spec and colors.
function RacketModel.build(racketId: string, cframe: CFrame, customDef: any?): Model
	if customDef ~= nil and type(customDef) == "table" and customDef.spec ~= nil and customDef.colors ~= nil then
		local primary = toColor3(customDef.colors.primary, SCHEMES.courtline.primary)
		local scheme: Scheme = {
			primary = primary,
			accent = toColor3(customDef.colors.accent, SCHEMES.courtline.accent),
			grip = toColor3(customDef.colors.grip, SCHEMES.courtline.grip),
			strings = Color3.fromRGB(240, 244, 248):Lerp(primary, 0.08),
		}
		return buildProcedural(racketId, customDef.spec, scheme, cframe)
	end

	local meshModel = buildFromMesh(racketId, cframe)
	if meshModel ~= nil then
		return meshModel
	end

	local scheme = SCHEMES[racketId] or SCHEMES.courtline
	local spec = (Tuning.RACKETS[racketId] or Tuning.RACKETS.courtline).spec
	return buildProcedural(racketId, spec, scheme, cframe)
end

return RacketModel
