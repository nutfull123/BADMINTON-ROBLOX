--!strict
-- Builds the indoor badminton arena dome around Venue.COURTS (per Venue.DOME), replacing the Baseplate.
-- Includes floor slab, walls, barrel-vault arched roof with trusses, downward court lights (shadows off),
-- stepped spectator stands beyond z = +-38, officials/commentator table, fictional-sponsor ad boards,
-- and the covered walkway from the +z arena doorway (z = 55) to the shop front wall (z = 62).
-- Courts, nets, pads and scoreboards are built separately by CourtView / Match.
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Venue = require(Shared:WaitForChild("Venue")) :: any

local Arena = {}

local DOME = Venue.DOME
local HALF_X: number = DOME.halfX -- 110
local HALF_Z: number = DOME.halfZ -- 55
local ROOF_TOP: number = DOME.height -- 60
local DOOR_X: number = DOME.doorX -- 0
local DOOR_W: number = DOME.doorWidth -- 16
local DOOR_H: number = DOME.doorHeight -- 14
local SHOP_FRONT_Z: number = Venue.SHOP.centerZ - Venue.SHOP.depth / 2 -- 97

local EAVE_Y = 30
local WALL_T = 2

-- Palette (indoor arena: deep slate/navy structure, warm wood & teal accents, clean light interior walls)
local FLOOR_DARK = Color3.fromRGB(54, 60, 68)
local PLAZA_STONE = Color3.fromRGB(134, 138, 142)
local WALL_INNER = Color3.fromRGB(218, 222, 228)
local WALL_LOWER = Color3.fromRGB(58, 66, 78)
local STEEL_DARK = Color3.fromRGB(44, 50, 58)
local ROOF_PANEL = Color3.fromRGB(38, 44, 54)
local TRUSS_STEEL = Color3.fromRGB(72, 80, 92)
local STAND_CONCRETE = Color3.fromRGB(92, 98, 108)
local SEAT_COLORS: { Color3 } = {
	Color3.fromRGB(44, 128, 108),
	Color3.fromRGB(52, 84, 132),
	Color3.fromRGB(44, 128, 108),
	Color3.fromRGB(52, 84, 132),
	Color3.fromRGB(68, 76, 90),
}
local ACCENT_TEAL = Color3.fromRGB(64, 176, 144)
local WOOD_DESK = Color3.fromRGB(122, 88, 62)

local SPONSORS: { { name: string, bg: Color3, fg: Color3 } } = {
	{ name = "COURTLINE PRO", bg = Color3.fromRGB(24, 34, 46), fg = Color3.fromRGB(96, 224, 188) },
	{ name = "FEATHERFLIGHT", bg = Color3.fromRGB(32, 64, 96), fg = Color3.fromRGB(244, 248, 252) },
	{ name = "SHUTTLELAB", bg = Color3.fromRGB(28, 86, 74), fg = Color3.fromRGB(242, 226, 132) },
	{ name = "APEX GRIP", bg = Color3.fromRGB(56, 40, 68), fg = Color3.fromRGB(246, 192, 92) },
	{ name = "NETEDGE SPORTS", bg = Color3.fromRGB(36, 42, 52), fg = Color3.fromRGB(240, 244, 248) },
	{ name = "SILKWEAVE", bg = Color3.fromRGB(84, 34, 42), fg = Color3.fromRGB(248, 238, 224) },
	{ name = "GRAND MASTERS", bg = Color3.fromRGB(26, 36, 52), fg = Color3.fromRGB(248, 206, 88) },
	{ name = "IRONWEAVE", bg = Color3.fromRGB(42, 52, 60), fg = Color3.fromRGB(142, 214, 232) },
}

local function part(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material?,
	canCollide: boolean?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = if canCollide == nil then true else canCollide
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function addSign(host: BasePart, face: Enum.NormalId, text: string, bgColor: Color3, fgColor: Color3)
	local sg = Instance.new("SurfaceGui")
	sg.Face = face
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 32
	sg.Parent = host

	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = bgColor
	bg.BorderSizePixel = 0
	bg.Parent = sg

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(0.92, 0.78)
	lbl.Position = UDim2.fromScale(0.04, 0.11)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBlack
	lbl.Text = text
	lbl.TextColor3 = fgColor
	lbl.TextScaled = true
	lbl.Parent = bg
end

-- Arch profile: y(z) rises smoothly from EAVE_Y at z = +-HALF_Z to ROOF_TOP at z = 0.
local function archY(z: number): number
	local t = math.clamp(z / HALF_Z, -1, 1)
	return EAVE_Y + (ROOF_TOP - EAVE_Y) * math.cos(t * math.pi * 0.5)
end

local function configureIndoorLighting()
	Lighting.ClockTime = 14
	Lighting.Brightness = 1.85
	Lighting.GlobalShadows = true
	Lighting.Ambient = Color3.fromRGB(110, 116, 128)
	Lighting.OutdoorAmbient = Color3.fromRGB(98, 106, 118)
	Lighting.EnvironmentDiffuseScale = 0.55
	Lighting.EnvironmentSpecularScale = 0.45

	local atmo = Lighting:FindFirstChildOfClass("Atmosphere") or Instance.new("Atmosphere")
	atmo.Density = 0.22
	atmo.Offset = 0.15
	atmo.Color = Color3.fromRGB(205, 218, 232)
	atmo.Decay = Color3.fromRGB(172, 184, 198)
	atmo.Glare = 0.1
	atmo.Haze = 0.6
	atmo.Parent = Lighting
end

local function buildShell(arena: Model)
	local shell = Instance.new("Model")
	shell.Name = "DomeShell"
	shell.Parent = arena

	-- Solid floor slab covering the arena dome (top flush at y = 0 so court floors at y = 0.05..0.15 sit cleanly on top)
	local slab = part(shell, "ArenaFloor", Vector3.new(HALF_X * 2 + 4, 2, HALF_Z * 2 + 4), CFrame.new(0, -1, 0), FLOOR_DARK, Enum.Material.Concrete)
	arena.PrimaryPart = slab

	-- Exterior plaza slab under the covered walkway and RacketShop (starts flush at ArenaFloor's +Z edge so they do not z-fight)
	-- the town plaza: from the dome wall past the shop's back (the spawn is between the dome door and the shop)
	local plazaEnd = Venue.SHOP.centerZ + Venue.SHOP.depth / 2 + 17
	part(shell, "ShopPlaza", Vector3.new(80, 2, plazaEnd - (HALF_Z + 2)), CFrame.new(0, -1, (HALF_Z + 2 + plazaEnd) / 2), PLAZA_STONE, Enum.Material.Concrete)

	-- Far long wall (z = -HALF_Z)
	part(shell, "FarWallLower", Vector3.new(HALF_X * 2, 10, WALL_T), CFrame.new(0, 5, -HALF_Z), WALL_LOWER, Enum.Material.Concrete)
	part(shell, "FarWallUpper", Vector3.new(HALF_X * 2, EAVE_Y - 10, WALL_T), CFrame.new(0, 10 + (EAVE_Y - 10) / 2, -HALF_Z), WALL_INNER, Enum.Material.Concrete)

	-- Near long wall (z = +HALF_Z) split around the doorway at DOOR_X (width DOOR_W, height DOOR_H)
	local doorLeft = DOOR_X - DOOR_W / 2
	local doorRight = DOOR_X + DOOR_W / 2
	local leftW = doorLeft - (-HALF_X)
	local rightW = HALF_X - doorRight
	if leftW > 0 then
		local cx = -HALF_X + leftW / 2
		part(shell, "NearWallLeftLower", Vector3.new(leftW, 10, WALL_T), CFrame.new(cx, 5, HALF_Z), WALL_LOWER, Enum.Material.Concrete)
		part(shell, "NearWallLeftUpper", Vector3.new(leftW, EAVE_Y - 10, WALL_T), CFrame.new(cx, 10 + (EAVE_Y - 10) / 2, HALF_Z), WALL_INNER, Enum.Material.Concrete)
	end
	if rightW > 0 then
		local cx = doorRight + rightW / 2
		part(shell, "NearWallRightLower", Vector3.new(rightW, 10, WALL_T), CFrame.new(cx, 5, HALF_Z), WALL_LOWER, Enum.Material.Concrete)
		part(shell, "NearWallRightUpper", Vector3.new(rightW, EAVE_Y - 10, WALL_T), CFrame.new(cx, 10 + (EAVE_Y - 10) / 2, HALF_Z), WALL_INNER, Enum.Material.Concrete)
	end
	-- Header above the doorway
	local headerH = EAVE_Y - DOOR_H
	part(shell, "DoorHeader", Vector3.new(DOOR_W, headerH, WALL_T), CFrame.new(DOOR_X, DOOR_H + headerH / 2, HALF_Z), WALL_INNER, Enum.Material.Concrete)
	-- Door frame trim & signage
	part(shell, "DoorPostL", Vector3.new(1, DOOR_H, WALL_T + 0.6), CFrame.new(doorLeft, DOOR_H / 2, HALF_Z), STEEL_DARK, Enum.Material.Metal)
	part(shell, "DoorPostR", Vector3.new(1, DOOR_H, WALL_T + 0.6), CFrame.new(doorRight, DOOR_H / 2, HALF_Z), STEEL_DARK, Enum.Material.Metal)
	local doorBeam = part(shell, "DoorBeam", Vector3.new(DOOR_W + 2, 2.2, WALL_T + 0.8), CFrame.new(DOOR_X, DOOR_H + 1.1, HALF_Z), STEEL_DARK, Enum.Material.Metal)
	addSign(doorBeam, Enum.NormalId.Front, "RACKET SHOP", STEEL_DARK, ACCENT_TEAL)
	-- Outer arena sign sits cleanly above the doorway on the facade, unobstructed by the covered walkway canopy
	local arenaSign = part(shell, "ArenaSign", Vector3.new(DOOR_W, 2.2, 0.3), CFrame.new(DOOR_X, DOOR_H + 3.4, HALF_Z + WALL_T / 2 + 0.2), STEEL_DARK, Enum.Material.Metal, false)
	addSign(arenaSign, Enum.NormalId.Back, "BADMINTON ARENA", STEEL_DARK, Color3.fromRGB(246, 250, 252))

	-- End walls at x = +-HALF_X (rectangular base + arched gable infill)
	local gableBands = 6
	for _, side in { -1, 1 } do
		local wx = side * HALF_X
		local tag = if side == -1 then "West" else "East"
		part(shell, `{tag}WallLower`, Vector3.new(WALL_T, 10, HALF_Z * 2), CFrame.new(wx, 5, 0), WALL_LOWER, Enum.Material.Concrete)
		part(shell, `{tag}WallUpper`, Vector3.new(WALL_T, EAVE_Y - 10, HALF_Z * 2), CFrame.new(wx, 10 + (EAVE_Y - 10) / 2, 0), WALL_INNER, Enum.Material.Concrete)
		local bandH = (ROOF_TOP - EAVE_Y) / gableBands
		for b = 1, gableBands do
			local yMid = EAVE_Y + (b - 0.5) * bandH
			local frac = math.clamp((yMid - EAVE_Y) / (ROOF_TOP - EAVE_Y), 0, 1)
			local halfSpan = HALF_Z * (math.acos(frac) / (math.pi * 0.5))
			if halfSpan > 1 then
				part(shell, `{tag}Gable{b}`, Vector3.new(WALL_T, bandH + 0.5, halfSpan * 2 + 1), CFrame.new(wx, yMid, 0), WALL_INNER, Enum.Material.Concrete)
			end
		end
	end

	-- Arched barrel-vault roof panels (12 curved segments along Z)
	local segs = 12
	local roofLen = HALF_X * 2 + 4
	for i = 1, segs do
		local z0 = -HALF_Z + ((i - 1) / segs) * (HALF_Z * 2)
		local z1 = -HALF_Z + (i / segs) * (HALF_Z * 2)
		local y0, y1 = archY(z0), archY(z1)
		local midZ, midY = (z0 + z1) * 0.5, (y0 + y1) * 0.5
		local dz, dy = z1 - z0, y1 - y0
		local segSpan = math.sqrt(dz * dz + dy * dy) + 0.6
		local pitch = math.atan2(dy, dz)
		part(shell, `RoofPanel{i}`, Vector3.new(roofLen, 1.4, segSpan), CFrame.new(0, midY + 0.7, midZ) * CFrame.Angles(-pitch, 0, 0), ROOF_PANEL, Enum.Material.Metal)
	end

	-- Arched steel roof trusses (5 bays across X) + longitudinal purlins
	local trussXs = { -96, -48, 0, 48, 96 }
	for tIdx, tx in trussXs do
		for i = 1, segs do
			local z0 = -HALF_Z + ((i - 1) / segs) * (HALF_Z * 2)
			local z1 = -HALF_Z + (i / segs) * (HALF_Z * 2)
			local y0, y1 = archY(z0) - 1.5, archY(z1) - 1.5
			local midZ, midY = (z0 + z1) * 0.5, (y0 + y1) * 0.5
			local dz, dy = z1 - z0, y1 - y0
			local segSpan = math.sqrt(dz * dz + dy * dy) + 0.4
			local pitch = math.atan2(dy, dz)
			part(shell, `Truss{tIdx}_{i}`, Vector3.new(1.4, 2.2, segSpan), CFrame.new(tx, midY, midZ) * CFrame.Angles(-pitch, 0, 0), TRUSS_STEEL, Enum.Material.Metal, false)
		end
	end
	for _, pz in { -36, -18, 0, 18, 36 } do
		part(shell, `Purlin_{pz}`, Vector3.new(HALF_X * 2, 1.0, 1.0), CFrame.new(0, archY(pz) - 2.6, pz), TRUSS_STEEL, Enum.Material.Metal, false)
	end
end

local function buildCourtLights(arena: Model)
	local lights = Instance.new("Model")
	lights.Name = "CourtLights"
	lights.Parent = arena

	local rigY = 42
	for _, court in Venue.COURTS do
		-- Longitudinal light rail above each court, hung from the roof structure by three steel rods
		part(lights, `LightRail_{court.id}`, Vector3.new(1.2, 0.8, 42), CFrame.new(court.x, rigY + 0.6, court.z), STEEL_DARK, Enum.Material.Metal, false)
		for hIdx, hz in { -18, 0, 18 } do
			local botY = rigY + 1.0
			local topY = archY(hz) + 0.2
			local rodH = topY - botY
			part(lights, `LightHanger_{court.id}_{hIdx}`, Vector3.new(0.4, rodH, 0.4), CFrame.new(court.x, botY + rodH / 2, court.z + hz), TRUSS_STEEL, Enum.Material.Metal, false)
		end
		for idx, dz in { -16, 0, 16 } do
			local lamp = part(
				lights,
				`Court{court.id}_Lamp{idx}`,
				Vector3.new(6.5, 0.5, 2.4),
				CFrame.new(court.x, rigY, court.z + dz),
				Color3.fromRGB(250, 252, 255),
				Enum.Material.Neon,
				false
			)
			local sl = Instance.new("SurfaceLight")
			sl.Face = Enum.NormalId.Bottom
			sl.Color = Color3.fromRGB(246, 250, 255)
			sl.Brightness = 1.6
			sl.Range = 60
			sl.Angle = 115
			sl.Shadows = false
			sl.Parent = lamp
		end
	end
end

local function buildSpectatorStands(arena: Model)
	local stands = Instance.new("Model")
	stands.Name = "SpectatorStands"
	stands.Parent = arena

	local tiers = 5
	local tierDepth = 2.8
	local tierRise = 1.6 -- <= 2 studs per tier (including seat strip) so avatars can walk up smoothly
	local startZ = 39.5 -- safely beyond z = +-38 and court run-off (+-28.8)

	local function buildBlock(name: string, xMin: number, xMax: number, zDir: number)
		local w = xMax - xMin
		local cx = (xMin + xMax) * 0.5
		-- Front low guardrail
		part(stands, `{name}_Rail`, Vector3.new(w, 2.6, 0.4), CFrame.new(cx, 1.3, zDir * (startZ - 0.5)), STEEL_DARK, Enum.Material.Metal)
		for t = 1, tiers do
			local zCenter = zDir * (startZ + (t - 0.5) * tierDepth)
			local h = t * tierRise
			part(stands, `{name}_Tier{t}`, Vector3.new(w, h, tierDepth), CFrame.new(cx, h / 2, zCenter), STAND_CONCRETE, Enum.Material.Concrete)
			-- Seat bench strip on top of each tier
			part(
				stands,
				`{name}_Seat{t}`,
				Vector3.new(w - 2, 0.4, 1.3),
				CFrame.new(cx, h + 0.2, zCenter - zDir * 0.35),
				SEAT_COLORS[t],
				Enum.Material.SmoothPlastic
			)
			-- Interactive Seat instances along the bench facing the courts
			local seatYaw = if zDir == -1 then math.pi else 0
			local seatZ = zCenter - zDir * 0.35
			local idx = 0
			local sx = xMin + 3
			while sx <= xMax - 3 do
				idx += 1
				local seat = Instance.new("Seat")
				seat.Name = `{name}_Sit{t}_{idx}`
				seat.Anchored = true
				seat.CanCollide = false
				seat.Transparency = 1
				seat.Size = Vector3.new(2.2, 0.25, 1.3)
				seat.CFrame = CFrame.new(sx, h + 0.45, seatZ) * CFrame.Angles(0, seatYaw, 0)
				seat.Parent = stands
				sx += 4.5
			end
		end
	end

	-- Far side (-Z): continuous grand stand
	buildBlock("FarStand", -96, 96, -1)
	-- Near side (+Z): split left and right of the central doorway aisle (x = -14..+14 clear)
	buildBlock("NearStandLeft", -96, -14, 1)
	buildBlock("NearStandRight", 14, 96, 1)
end

local function buildOfficialsDesk(arena: Model)
	local desk = Instance.new("Model")
	desk.Name = "OfficialsDesk"
	desk.Parent = arena

	-- Centred on the far concourse between the courts (z = -28.8) and the far stands (z = -39)
	local dz = -35.2
	local body = part(desk, "DeskBody", Vector3.new(18, 3.0, 2.8), CFrame.new(0, 1.5, dz), STEEL_DARK, Enum.Material.SmoothPlastic)
	addSign(body, Enum.NormalId.Back, "TOURNAMENT CONTROL", STEEL_DARK, Color3.fromRGB(246, 208, 96))
	part(desk, "DeskTop", Vector3.new(18.6, 0.3, 3.3), CFrame.new(0, 3.15, dz), WOOD_DESK, Enum.Material.Wood)

	for i, ox in { -5.5, 0, 5.5 } do
		-- Monitor facing the officials (-Z)
		part(desk, `Monitor{i}`, Vector3.new(2.2, 1.3, 0.2), CFrame.new(ox, 4.05, dz + 0.4), Color3.fromRGB(28, 34, 42), Enum.Material.SmoothPlastic, false)
		-- Official's chair behind the desk
		part(desk, `ChairSeat{i}`, Vector3.new(1.8, 0.3, 1.8), CFrame.new(ox, 1.5, dz - 2.2), STEEL_DARK, Enum.Material.SmoothPlastic)
		part(desk, `ChairBack{i}`, Vector3.new(1.8, 1.8, 0.3), CFrame.new(ox, 2.4, dz - 3.0), ACCENT_TEAL, Enum.Material.Fabric)
		local seat = Instance.new("Seat")
		seat.Name = `DeskSit{i}`
		seat.Anchored = true
		seat.CanCollide = false
		seat.Transparency = 1
		seat.Size = Vector3.new(1.8, 0.25, 1.8)
		seat.CFrame = CFrame.new(ox, 1.7, dz - 2.2) * CFrame.Angles(0, math.pi, 0)
		seat.Parent = desk
	end
end

local function buildAdBoards(arena: Model)
	local boards = Instance.new("Model")
	boards.Name = "AdBoards"
	boards.Parent = arena

	local boardW, boardH, boardD = 18, 2.5, 0.5
	local boardY = boardH / 2
	local idx = 0

	local function addBoard(cf: CFrame, face: Enum.NormalId)
		idx += 1
		local sp = SPONSORS[((idx - 1) % #SPONSORS) + 1]
		local b = part(boards, `AdBoard{idx}`, Vector3.new(boardW, boardH, boardD), cf, sp.bg, Enum.Material.SmoothPlastic)
		addSign(b, face, sp.name, sp.bg, sp.fg)
	end

	-- Far concourse boards (z = -31.8, facing +Z toward the courts -> Back face)
	for _, bx in { -72, -48, -24, 24, 48, 72 } do
		addBoard(CFrame.new(bx, boardY, -31.8), Enum.NormalId.Back)
	end
	-- Near concourse boards (z = +31.8, facing -Z toward the courts -> Front face; keep x = -14..+14 clear for entry)
	for _, bx in { -72, -48, -24, 24, 48, 72 } do
		addBoard(CFrame.new(bx, boardY, 31.8), Enum.NormalId.Front)
	end
	-- Outer sideline boards at x = +-93 (facing inward toward the courts)
	for _, bz in { -14, 14 } do
		addBoard(CFrame.new(-93, boardY, bz) * CFrame.Angles(0, -math.pi / 2, 0), Enum.NormalId.Front)
		addBoard(CFrame.new(93, boardY, bz) * CFrame.Angles(0, math.pi / 2, 0), Enum.NormalId.Front)
	end
end

local function buildCoveredWalkway(arena: Model)
	local walkway = Instance.new("Model")
	walkway.Name = "ShopWalkway"
	walkway.Parent = arena

	local zStart = HALF_Z -- 55 (arena doorway)
	local zEnd = SHOP_FRONT_Z -- 97 (shop front wall)
	local len = zEnd - zStart
	local midZ = (zStart + zEnd) * 0.5
	local halfW = DOOR_W / 2 -- 8

	-- Paved floor connecting the arena doorway to the shop step
	part(walkway, "Pavement", Vector3.new(DOOR_W, 0.16, len + 2), CFrame.new(DOOR_X, 0.08, midZ), Color3.fromRGB(178, 176, 168), Enum.Material.Cobblestone)

	-- Overhead covered roof stops short of the dome wall so ArenaSign stays clear from both the walkway and plaza
	local canopyStart = zStart + 12 -- z = 67: leaves a 12-stud forecourt so the sign above the door is never hidden
	local canopyLen = zEnd - canopyStart
	local canopyMidZ = (canopyStart + zEnd) * 0.5
	local canopyY = DOOR_H + 0.8 -- 14.8
	local canopy = part(walkway, "Canopy", Vector3.new(DOOR_W + 2, 0.8, canopyLen + 1.5), CFrame.new(DOOR_X, canopyY, canopyMidZ + 0.35), STEEL_DARK, Enum.Material.Slate)
	local lamp = part(walkway, "WalkwayLamp", Vector3.new(4, 0.25, 2), CFrame.new(DOOR_X, canopyY - 0.55, canopyMidZ), Color3.fromRGB(255, 242, 214), Enum.Material.Neon, false)
	local light = Instance.new("SurfaceLight")
	light.Face = Enum.NormalId.Bottom
	light.Color = Color3.fromRGB(255, 232, 194)
	light.Brightness = 1.4
	light.Range = 22
	light.Shadows = false
	light.Parent = lamp
	canopy.CanCollide = true

	-- Side colonnade pillars supporting the covered section
	local pillarH = canopyY - 0.4
	for _, side in { -1, 1 } do
		local sx = DOOR_X + side * (halfW - 0.5)
		local tag = if side == -1 then "Left" else "Right"
		-- open colonnade (no side walls): the plaza stays walkable from every side
		local n = math.max(1, math.floor(canopyLen / 10))
		for k = 0, n do
			local pz = canopyStart + 1.5 + (canopyLen - 3) * k / n
			part(walkway, `{tag}Pillar{k}`, Vector3.new(0.9, pillarH, 0.9), CFrame.new(sx, pillarH / 2, pz), STEEL_DARK, Enum.Material.Metal)
		end
	end
end

function Arena.build(): Model
	local baseplate = workspace:FindFirstChild("Baseplate")
	if baseplate ~= nil then
		baseplate:Destroy()
	end

	configureIndoorLighting()

	local arena = Instance.new("Model")
	arena.Name = "BadmintonArena"

	buildShell(arena)
	buildCourtLights(arena)
	buildSpectatorStands(arena)
	buildOfficialsDesk(arena)
	buildAdBoards(arena)
	buildCoveredWalkway(arena)

	arena.Parent = workspace
	return arena
end

return Arena
