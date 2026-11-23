--!strict
-- Builds workspace.RacketShop (50 studs behind the near +Z end of the court, entrance facing the court),
-- seven racket display stands using RacketModel, ProximityPrompts ("OpenShop"), SpawnLocation inside the shop
-- (removing any other SpawnLocations in workspace), a paved walkway to the court, and pleasant Lighting.
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local EquipmentTuning = require(Shared:WaitForChild("EquipmentTuning")) :: any
local RacketModel = require(script.Parent:WaitForChild("RacketModel"))

-- Remove any default/other SpawnLocations (such as the Baseplate's one at the centre of the court).
for _, desc in workspace:GetDescendants() do
	if desc:IsA("SpawnLocation") then
		desc:Destroy()
	end
end

-- Pleasant daytime lighting with soft shadows and an Atmosphere.
Lighting.ClockTime = 14.2
Lighting.Brightness = 2.2
Lighting.GlobalShadows = true
Lighting.Ambient = Color3.fromRGB(115, 122, 130)
Lighting.OutdoorAmbient = Color3.fromRGB(132, 140, 148)
Lighting.EnvironmentDiffuseScale = 0.6
Lighting.EnvironmentSpecularScale = 0.5

local existingAtmo = Lighting:FindFirstChildOfClass("Atmosphere")
local atmo = existingAtmo or Instance.new("Atmosphere")
atmo.Density = 0.24
atmo.Offset = 0.2
atmo.Color = Color3.fromRGB(215, 228, 240)
atmo.Decay = Color3.fromRGB(185, 200, 215)
atmo.Glare = 0.15
atmo.Haze = 0.8
atmo.Parent = Lighting

-- Shop coordinates: court near end is ~z = 20 (floor apron ~z = 29).
-- Shop centre at z = 74, depth 24 (front wall z = 62, back wall z = 86), width 38 (x = -19..19), height 14.
local SHOP_Z = 74
local SHOP_W = 38
local SHOP_D = 24
local SHOP_H = 14
local FRONT_Z = SHOP_Z - SHOP_D / 2 -- 62 (faces the court at -Z)
local BACK_Z = SHOP_Z + SHOP_D / 2 -- 86
local FLOOR_TOP = 0.5

-- Palette
local WALL_CREAM = Color3.fromRGB(238, 232, 220)
local WOOD_WARM = Color3.fromRGB(154, 108, 72)
local WOOD_DARK = Color3.fromRGB(78, 56, 42)
local SLATE_DARK = Color3.fromRGB(48, 54, 62)
local FLOOR_OAK = Color3.fromRGB(192, 152, 108)
local GLASS_TINT = Color3.fromRGB(196, 224, 236)
local STONE_LIGHT = Color3.fromRGB(188, 186, 178)
local STONE_EDGE = Color3.fromRGB(142, 140, 134)
local ACCENT_TEAL = Color3.fromRGB(64, 176, 144)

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

local function addOpenShopPrompt(parent: Instance, racketId: string?): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "OpenShop"
	prompt.ActionText = "Browse rackets"
	prompt.ObjectText = "Racket shop"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 10
	if racketId then
		prompt:SetAttribute("RacketId", racketId)
	end
	prompt.Parent = parent
	return prompt
end

local function addSurfaceLabel(
	host: BasePart,
	face: Enum.NormalId,
	titleText: string,
	subText: string?,
	bgColor: Color3,
	titleColor: Color3,
	subColor: Color3?
)
	local sg = Instance.new("SurfaceGui")
	sg.Face = face
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 40
	sg.Parent = host

	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = bgColor
	bg.BorderSizePixel = 0
	bg.Parent = sg

	local title = Instance.new("TextLabel")
	title.Size = if subText then UDim2.fromScale(0.94, 0.56) else UDim2.fromScale(0.94, 0.84)
	title.Position = UDim2.fromScale(0.03, 0.08)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBlack
	title.Text = titleText
	title.TextColor3 = titleColor
	title.TextScaled = true
	title.Parent = bg

	if subText then
		local sub = Instance.new("TextLabel")
		sub.Size = UDim2.fromScale(0.94, 0.3)
		sub.Position = UDim2.fromScale(0.03, 0.64)
		sub.BackgroundTransparency = 1
		sub.Font = Enum.Font.GothamMedium
		sub.Text = subText
		sub.TextColor3 = subColor or Color3.fromRGB(168, 224, 204)
		sub.TextScaled = true
		sub.Parent = bg
	end
end

-- Build the entire shop off-workspace first so workspace:FindFirstChild("RacketShop") appears when complete.
local shop = Instance.new("Model")
shop.Name = "RacketShop"

-- ---------- Building shell ----------
local building = Instance.new("Model")
building.Name = "Building"
building.Parent = shop

local floor = part(building, "Floor", Vector3.new(SHOP_W, FLOOR_TOP, SHOP_D), CFrame.new(0, FLOOR_TOP / 2, SHOP_Z), FLOOR_OAK, Enum.Material.WoodPlanks)
shop.PrimaryPart = floor

-- Entrance threshold step
part(building, "Step", Vector3.new(11, 0.28, 2.2), CFrame.new(0, 0.14, FRONT_Z - 1.1), STONE_EDGE, Enum.Material.Concrete)

-- Back wall
part(building, "BackWall", Vector3.new(SHOP_W, SHOP_H, 1), CFrame.new(0, FLOOR_TOP + SHOP_H / 2, BACK_Z), WALL_CREAM, Enum.Material.Concrete)
part(building, "BackTrim", Vector3.new(SHOP_W - 1, 3.2, 0.2), CFrame.new(0, FLOOR_TOP + 1.6, BACK_Z - 0.55), WOOD_WARM, Enum.Material.Wood)

-- Side walls with upper clerestory windows
for _, side in { -1, 1 } do
	local wx = side * (SHOP_W / 2)
	local tag = if side == -1 then "Left" else "Right"
	part(building, `{tag}WallLower`, Vector3.new(1, 8.5, SHOP_D), CFrame.new(wx, FLOOR_TOP + 4.25, SHOP_Z), WALL_CREAM, Enum.Material.Concrete)
	part(building, `{tag}WallUpper`, Vector3.new(1, 2.5, SHOP_D), CFrame.new(wx, FLOOR_TOP + 12.75, SHOP_Z), WALL_CREAM, Enum.Material.Concrete)
	local win = part(building, `{tag}Window`, Vector3.new(0.25, 3, SHOP_D - 4), CFrame.new(wx, FLOOR_TOP + 10, SHOP_Z), GLASS_TINT, Enum.Material.Glass)
	win.Transparency = 0.65
	-- Corner posts framing the window
	for _, endZ in { FRONT_Z + 1, BACK_Z - 1 } do
		part(building, `{tag}Post`, Vector3.new(1.1, SHOP_H, 2), CFrame.new(wx, FLOOR_TOP + SHOP_H / 2, endZ), WOOD_DARK, Enum.Material.Wood)
	end
end

-- Front wall (z = FRONT_Z) with central 10-stud doorway and two large display windows
part(building, "DoorHeader", Vector3.new(10, SHOP_H - 9.5, 1), CFrame.new(0, FLOOR_TOP + 9.5 + (SHOP_H - 9.5) / 2, FRONT_Z), WALL_CREAM, Enum.Material.Concrete)
for _, side in { -1, 1 } do
	local tag = if side == -1 then "FrontLeft" else "FrontRight"
	-- Door jamb pillar
	part(building, `{tag}DoorPost`, Vector3.new(1.2, SHOP_H, 1.2), CFrame.new(side * 5.6, FLOOR_TOP + SHOP_H / 2, FRONT_Z), WOOD_DARK, Enum.Material.Wood)
	-- Low wall under window (x from 6.2 to 18.5 -> width 12.3, center 12.35)
	part(building, `{tag}SillWall`, Vector3.new(12.3, 2.8, 1), CFrame.new(side * 12.35, FLOOR_TOP + 1.4, FRONT_Z), WALL_CREAM, Enum.Material.Concrete)
	part(building, `{tag}SillCap`, Vector3.new(12.5, 0.3, 1.3), CFrame.new(side * 12.35, FLOOR_TOP + 2.95, FRONT_Z), WOOD_DARK, Enum.Material.Wood)
	-- Top header above window
	part(building, `{tag}Header`, Vector3.new(12.3, 3.2, 1), CFrame.new(side * 12.35, FLOOR_TOP + 12.4, FRONT_Z), WALL_CREAM, Enum.Material.Concrete)
	-- Glass pane
	local pane = part(building, `{tag}Glass`, Vector3.new(12.1, 7.7, 0.25), CFrame.new(side * 12.35, FLOOR_TOP + 6.95, FRONT_Z), GLASS_TINT, Enum.Material.Glass)
	pane.Transparency = 0.62
	-- Center mullion
	part(building, `{tag}Mullion`, Vector3.new(0.35, 7.7, 0.45), CFrame.new(side * 12.35, FLOOR_TOP + 6.95, FRONT_Z), WOOD_DARK, Enum.Material.Wood)
end

-- Roof with slight overhang and fascia
part(building, "Roof", Vector3.new(SHOP_W + 3, 1.2, SHOP_D + 3), CFrame.new(0, FLOOR_TOP + SHOP_H + 0.6, SHOP_Z), SLATE_DARK, Enum.Material.Slate)
part(building, "Awning", Vector3.new(12, 0.4, 3.2), CFrame.new(0, FLOOR_TOP + 10.2, FRONT_Z - 1.8), ACCENT_TEAL, Enum.Material.SmoothPlastic)

-- Exterior sign "RACKET SHOP" facing -Z (toward the court)
local signBoard = part(building, "SignBoard", Vector3.new(16, 3.0, 0.5), CFrame.new(0, FLOOR_TOP + 12.3, FRONT_Z - 0.8), SLATE_DARK, Enum.Material.SmoothPlastic)
addSurfaceLabel(signBoard, Enum.NormalId.Front, "RACKET SHOP", "PRO GEAR & STRINGING", SLATE_DARK, Color3.fromRGB(248, 250, 252), Color3.fromRGB(116, 224, 190))

-- Warm interior ceiling lamps + porch light
local lightsModel = Instance.new("Model")
lightsModel.Name = "Lights"
lightsModel.Parent = shop

local lampPositions = {
	Vector3.new(-10, FLOOR_TOP + SHOP_H - 0.6, SHOP_Z - 4),
	Vector3.new(10, FLOOR_TOP + SHOP_H - 0.6, SHOP_Z - 4),
	Vector3.new(-10, FLOOR_TOP + SHOP_H - 0.6, SHOP_Z + 5),
	Vector3.new(10, FLOOR_TOP + SHOP_H - 0.6, SHOP_Z + 5),
	Vector3.new(0, FLOOR_TOP + SHOP_H - 0.6, SHOP_Z + 2),
}
for i, pos in lampPositions do
	local fixture = part(lightsModel, `Lamp{i}`, Vector3.new(2.2, 0.35, 2.2), CFrame.new(pos), Color3.fromRGB(255, 240, 208), Enum.Material.Neon, false)
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 226, 182)
	light.Brightness = 1.35
	light.Range = 28
	light.Shadows = false
	light.Parent = fixture
end

local porchLamp = part(lightsModel, "PorchLamp", Vector3.new(3, 0.25, 0.8), CFrame.new(0, FLOOR_TOP + 9.85, FRONT_Z - 2.2), Color3.fromRGB(255, 240, 208), Enum.Material.Neon, false)
local porchLight = Instance.new("PointLight")
porchLight.Color = Color3.fromRGB(255, 228, 186)
porchLight.Brightness = 1.2
porchLight.Range = 20
porchLight.Shadows = false
porchLight.Parent = porchLamp

-- ---------- Counter & Shopkeeper ----------
local counterModel = Instance.new("Model")
counterModel.Name = "Counter"
counterModel.Parent = shop

local counterZ = BACK_Z - 5.2 -- z = 80.8
local counterBody = part(counterModel, "CounterBody", Vector3.new(12, 3.3, 2.4), CFrame.new(0, FLOOR_TOP + 1.65, counterZ), WOOD_WARM, Enum.Material.Wood)
part(counterModel, "CounterTop", Vector3.new(12.6, 0.3, 2.9), CFrame.new(0, FLOOR_TOP + 3.45, counterZ), Color3.fromRGB(244, 240, 232), Enum.Material.Marble)
addOpenShopPrompt(counterBody, nil)

-- Simple shopkeeper stand-in figure behind the counter
local keeper = Instance.new("Model")
keeper.Name = "Shopkeeper"
keeper.Parent = counterModel
local kz = counterZ + 2.2
local skin = Color3.fromRGB(232, 192, 158)
local apron = Color3.fromRGB(44, 118, 96)
local pants = Color3.fromRGB(46, 52, 62)

part(keeper, "LeftLeg", Vector3.new(0.7, 2.2, 0.7), CFrame.new(-0.45, FLOOR_TOP + 1.1, kz), pants)
part(keeper, "RightLeg", Vector3.new(0.7, 2.2, 0.7), CFrame.new(0.45, FLOOR_TOP + 1.1, kz), pants)
part(keeper, "Torso", Vector3.new(1.8, 2.1, 0.9), CFrame.new(0, FLOOR_TOP + 3.25, kz), apron, Enum.Material.Fabric)
part(keeper, "LeftArm", Vector3.new(0.55, 1.8, 0.55), CFrame.new(-1.25, FLOOR_TOP + 3.3, kz - 0.2) * CFrame.Angles(0.35, 0, 0), apron)
part(keeper, "RightArm", Vector3.new(0.55, 1.8, 0.55), CFrame.new(1.25, FLOOR_TOP + 3.3, kz - 0.2) * CFrame.Angles(0.35, 0, 0), apron)
local head = part(keeper, "Head", Vector3.new(1.2, 1.2, 1.2), CFrame.new(0, FLOOR_TOP + 4.95, kz), skin)
head.Shape = Enum.PartType.Ball
part(keeper, "Cap", Vector3.new(1.3, 0.35, 1.4), CFrame.new(0, FLOOR_TOP + 5.5, kz - 0.1), SLATE_DARK)
part(keeper, "CapBrim", Vector3.new(1.2, 0.12, 0.7), CFrame.new(0, FLOOR_TOP + 5.36, kz - 0.8), SLATE_DARK)

-- ---------- Seven Racket Display Stands ----------
local standsModel = Instance.new("Model")
standsModel.Name = "DisplayStands"
standsModel.Parent = shop

local RACKET_ORDER: { string } = {
	"courtline",
	"galeWhip",
	"featherShield",
	"silkCompass",
	"breezeDart",
	"thunderRear",
	"monsoonHammer",
}

-- 4 stands along the left side, 3 along the right side, facing inward toward the centre aisle.
local standSpecs: { { pos: Vector3, yaw: number } } = {
	{ pos = Vector3.new(-14.5, FLOOR_TOP, SHOP_Z - 7.5), yaw = -math.pi / 2 },
	{ pos = Vector3.new(-14.5, FLOOR_TOP, SHOP_Z - 2.5), yaw = -math.pi / 2 },
	{ pos = Vector3.new(-14.5, FLOOR_TOP, SHOP_Z + 2.5), yaw = -math.pi / 2 },
	{ pos = Vector3.new(-14.5, FLOOR_TOP, SHOP_Z + 7.5), yaw = -math.pi / 2 },
	{ pos = Vector3.new(14.5, FLOOR_TOP, SHOP_Z - 5.5), yaw = math.pi / 2 },
	{ pos = Vector3.new(14.5, FLOOR_TOP, SHOP_Z + 0.0), yaw = math.pi / 2 },
	{ pos = Vector3.new(14.5, FLOOR_TOP, SHOP_Z + 5.5), yaw = math.pi / 2 },
}

for i, id in RACKET_ORDER do
	local info = EquipmentTuning.RACKETS[id]
	local spec = standSpecs[i]
	local stand = Instance.new("Model")
	stand.Name = `Stand_{id}`
	stand.Parent = standsModel

	local baseCF = CFrame.new(spec.pos) * CFrame.Angles(0, spec.yaw, 0)
	local pedestal = part(stand, "Pedestal", Vector3.new(2.8, 2.8, 2.2), baseCF * CFrame.new(0, 1.4, 0), WOOD_DARK, Enum.Material.Wood)
	part(stand, "TopPlate", Vector3.new(3.0, 0.2, 2.4), baseCF * CFrame.new(0, 2.9, 0), Color3.fromRGB(240, 236, 228), Enum.Material.Marble)
	-- Slim rear support rod
	part(stand, "SupportRod", Vector3.new(0.18, 2.2, 0.18), baseCF * CFrame.new(0, 4.0, 0.45), SLATE_DARK, Enum.Material.Metal, false)

	-- Display the real-size racket tilted slightly back against the support rod
	local racketCF = baseCF * CFrame.new(0, 4.1, 0.05) * CFrame.Angles(math.rad(14), 0, 0)
	local racket = RacketModel.build(id, racketCF)
	racket.Parent = stand

	-- Front name plate facing the aisle (baseCF's -Z / Front already points toward x = 0!)
	local priceLabel = if info.price then `{info.price} coins` else "Starter"
	local plate = part(stand, "NamePlate", Vector3.new(2.5, 0.9, 0.15), baseCF * CFrame.new(0, 2.1, -1.16), SLATE_DARK, Enum.Material.SmoothPlastic, false)
	addSurfaceLabel(plate, Enum.NormalId.Front, info.name, priceLabel, SLATE_DARK, Color3.fromRGB(246, 248, 250), Color3.fromRGB(132, 222, 192))

	addOpenShopPrompt(pedestal, id)
end

-- ---------- SpawnLocation inside the shop ----------
local shopSpawn = Instance.new("SpawnLocation")
shopSpawn.Name = "ShopSpawn"
shopSpawn.Neutral = true
shopSpawn.Duration = 0
shopSpawn.Anchored = true
shopSpawn.CanCollide = true
shopSpawn.Size = Vector3.new(6, 0.16, 4)
-- Placed just inside the shop entrance, facing +Z into the shop so the player sees the displays and counter
shopSpawn.CFrame = CFrame.new(0, FLOOR_TOP + 0.08, FRONT_Z + 4.5) * CFrame.Angles(0, math.pi, 0)
shopSpawn.Color = Color3.fromRGB(64, 72, 82)
shopSpawn.Material = Enum.Material.Fabric
shopSpawn.TopSurface = Enum.SurfaceType.Smooth
shopSpawn.BottomSurface = Enum.SurfaceType.Smooth
local defaultDecal = shopSpawn:FindFirstChildOfClass("Decal")
if defaultDecal then
	defaultDecal:Destroy()
end
shopSpawn.Parent = shop

-- Destroy any SpawnLocation added later (e.g. Baseplate or another script), keeping only ShopSpawn.
workspace.DescendantAdded:Connect(function(desc: Instance)
	if desc:IsA("SpawnLocation") and desc ~= shopSpawn then
		desc:Destroy()
	end
end)

-- ---------- Paved path from shop door to court ----------
local walkway = Instance.new("Model")
walkway.Name = "CourtWalkway"
walkway.Parent = shop

local pathStartZ = 29 -- near edge of the court apron
local pathEndZ = FRONT_Z - 2.2 -- meets the shop entrance step
local pathLen = pathEndZ - pathStartZ
local pathMidZ = (pathStartZ + pathEndZ) / 2
part(walkway, "Pavement", Vector3.new(8, 0.16, pathLen), CFrame.new(0, 0.08, pathMidZ), STONE_LIGHT, Enum.Material.Cobblestone)
for _, side in { -1, 1 } do
	part(walkway, `Curb{if side == -1 then "L" else "R"}`, Vector3.new(0.6, 0.24, pathLen), CFrame.new(side * 4.3, 0.12, pathMidZ), STONE_EDGE, Enum.Material.Concrete)
end

-- Parent the fully built shop last so Loading.client.luau detects it only once ready.
shop.Parent = workspace
