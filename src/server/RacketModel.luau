--!strict
-- Reusable real-size badminton racket model builder (server-side ModuleScript).
-- Dimensions: ~67.5 cm total length, head ~23 x 29 cm, using the same studs-per-metre scale as BotDemo.
-- Local space: origin at the racket's midpoint; +Y points from grip butt toward head tip, +X across head, +Z face normal.
local RacketModel = {}

-- Same avatar scale as BotDemo.server.luau (default 5.2-stud avatar = 1.75 m player)
local SCALE = 5.2 / 1.75

local TOTAL_LEN = 0.675 * SCALE
local GRIP_LEN = 0.185 * SCALE
local CONE_LEN = 0.035 * SCALE
local HEAD_W = 0.23 * SCALE
local HEAD_H = 0.29 * SCALE
local SHAFT_LEN = TOTAL_LEN - GRIP_LEN - CONE_LEN - HEAD_H

local RIM_SEGMENTS = 20
local RIM_THICK = 0.013 * SCALE
local RIM_DEPTH = 0.015 * SCALE
local SHAFT_RADIUS = 0.0055 * SCALE
local GRIP_RADIUS = 0.014 * SCALE

export type Scheme = { primary: Color3, accent: Color3, grip: Color3, strings: Color3 }

-- Fictional two-colour frame schemes for each of the seven archetypes (no real-brand look-alikes).
local SCHEMES: { [string]: Scheme } = {
	courtline = {
		primary = Color3.fromRGB(48, 56, 66),
		accent = Color3.fromRGB(72, 196, 162),
		grip = Color3.fromRGB(34, 38, 44),
		strings = Color3.fromRGB(235, 245, 242),
	},
	galeWhip = {
		primary = Color3.fromRGB(64, 152, 214),
		accent = Color3.fromRGB(236, 244, 250),
		grip = Color3.fromRGB(224, 232, 238),
		strings = Color3.fromRGB(230, 242, 250),
	},
	featherShield = {
		primary = Color3.fromRGB(46, 128, 96),
		accent = Color3.fromRGB(228, 212, 168),
		grip = Color3.fromRGB(42, 48, 44),
		strings = Color3.fromRGB(240, 242, 232),
	},
	silkCompass = {
		primary = Color3.fromRGB(54, 62, 126),
		accent = Color3.fromRGB(216, 132, 118),
		grip = Color3.fromRGB(36, 38, 52),
		strings = Color3.fromRGB(244, 236, 238),
	},
	breezeDart = {
		primary = Color3.fromRGB(34, 178, 174),
		accent = Color3.fromRGB(242, 224, 92),
		grip = Color3.fromRGB(32, 42, 46),
		strings = Color3.fromRGB(244, 246, 224),
	},
	thunderRear = {
		primary = Color3.fromRGB(92, 54, 148),
		accent = Color3.fromRGB(246, 172, 48),
		grip = Color3.fromRGB(32, 28, 40),
		strings = Color3.fromRGB(248, 238, 218),
	},
	monsoonHammer = {
		primary = Color3.fromRGB(38, 36, 42),
		accent = Color3.fromRGB(212, 62, 54),
		grip = Color3.fromRGB(28, 26, 30),
		strings = Color3.fromRGB(242, 226, 226),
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

-- Build a real-size badminton racket Model for `racketId`, placed at `cframe`.
function RacketModel.build(racketId: string, cframe: CFrame): Model
	local scheme = SCHEMES[racketId] or SCHEMES.courtline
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
		Vector3.new(0.042 * SCALE, 0.028 * SCALE, RIM_DEPTH * 1.15),
		cframe * CFrame.new(0, headCenterY - ry + 0.008 * SCALE, 0),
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

return RacketModel
