--!strict
-- The court in the workspace (floor, lines, net, posts) and the shuttle part, built once and shared by the bot
-- exhibition (BotDemo) and the player's matches (MatchSession). Metres -> studs with SCALE, so a default R15 avatar
-- (about 5.2 studs tall) stands as a 1.75 m player on a real-size court.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Physics = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Physics")) :: any

local SCALE = 5.2 / 1.75
local COURT = Physics.COURT

local CourtView = {}
CourtView.SCALE = SCALE

function CourtView.v3(p: { x: number, y: number, z: number }): Vector3
	return Vector3.new(p.x * SCALE, p.y * SCALE, p.z * SCALE)
end

function CourtView.part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end
local part = CourtView.part

local folder = Instance.new("Folder")
folder.Name = "BadmintonCourt"
folder.Parent = workspace
-- Set to true by a running match: the exhibition steps aside while it is.
CourtView.folder = folder

-- floor and lines (metres -> studs); line width 4 cm
local L, W = COURT.halfLength, COURT.halfWidthDoubles
part(folder, "Floor", Vector3.new((W + 2) * 2 * SCALE, 0.2, (L + 3) * 2 * SCALE), CFrame.new(0, 0.05, 0), Color3.fromRGB(46, 120, 84)) -- 0..0.1 studs: above the Baseplate top so they do not flicker
local white = Color3.new(1, 1, 1)
local lw = 0.04 * SCALE
local function lineX(z: number, halfW: number)
	part(folder, "Line", Vector3.new(halfW * 2 * SCALE, 0.05, lw), CFrame.new(0, 0.12, z * SCALE), white)
end
local function lineZ(x: number, z0: number, z1: number)
	part(folder, "Line", Vector3.new(lw, 0.05, math.abs(z1 - z0) * SCALE), CFrame.new(x * SCALE, 0.12, (z0 + z1) / 2 * SCALE), white)
end
for _, s in { 1, -1 } do
	lineX(s * L, W)
	lineX(s * COURT.shortServiceLine, W)
	lineX(s * COURT.longServiceLineDoubles, W)
end
for _, x in { W, -W, COURT.halfWidthSingles, -COURT.halfWidthSingles } do
	lineZ(x, -L, L)
end
lineZ(0, COURT.shortServiceLine, L)
lineZ(0, -L, -COURT.shortServiceLine)
-- net: top 1.524 m at the centre, 0.76 m deep band; posts 1.55 m high on the doubles sidelines (BWF Laws 1.4-1.10)
local netDepth = 0.76
local net = part(
	folder,
	"Net",
	Vector3.new(W * 2 * SCALE, netDepth * SCALE, 0.05),
	CFrame.new(0, (COURT.netHeightCentre - netDepth / 2) * SCALE, 0),
	Color3.fromRGB(30, 30, 30),
	Enum.Material.Fabric
)
net.Transparency = 0.35
part(folder, "NetTape", Vector3.new(W * 2 * SCALE, 0.075 * SCALE, 0.08), CFrame.new(0, (COURT.netHeightCentre - 0.0375) * SCALE, 0), white)
for _, x in { W, -W } do
	part(folder, "Post", Vector3.new(0.05, COURT.netHeightPost, 0.05) * SCALE, CFrame.new(x * SCALE, COURT.netHeightPost / 2 * SCALE, 0), Color3.fromRGB(200, 200, 200), Enum.Material.Metal)
end

-- Beside the court at its net end: the "Play vs Bot" pad (Match.server) and where a player is put after a match.
CourtView.padPosition = Vector3.new((W + 4) * SCALE, 0.25, 0)
CourtView.exitCFrame = CFrame.new((W + 4) * SCALE, 6, 6 * SCALE)

local shuttle = part(folder, "Shuttle", Vector3.new(0.3, 0.3, 0.3), CFrame.new(), white, Enum.Material.Neon)
shuttle.Shape = Enum.PartType.Ball
local trail = Instance.new("Trail")
local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
a0.Position, a1.Position = Vector3.new(0, 0.1, 0), Vector3.new(0, -0.1, 0)
a0.Parent, a1.Parent = shuttle, shuttle
trail.Attachment0, trail.Attachment1, trail.Lifetime = a0, a1, 0.4
trail.Parent = shuttle
CourtView.shuttle = shuttle

export type Actor = { body: Part, racket: Part }

-- A block player and a racket part, for the bot (the human wears their own avatar).
function CourtView.newActor(parent: Instance, name: string, color: Color3): Actor
	return {
		body = part(parent, name .. "Player", Vector3.new(0.5, 1.75, 0.3) * SCALE, CFrame.new(), color),
		racket = part(parent, name .. "Racket", Vector3.new(0.25, 0.05, 0.3) * SCALE, CFrame.new(), Color3.fromRGB(240, 220, 60), Enum.Material.Neon),
	}
end

-- Sim facing f points along (sin f, 0, netDir * cos f), netDir -1 for near, +1 for far (see Sim.luau); a Roblox
-- CFrame.Angles(0, t, 0) looks along (-sin t, 0, -cos t), so t = -f for near and pi + f for far.
function CourtView.yawFor(side: string, facing: number): number
	return if side == "near" then -facing else math.pi + facing
end

function CourtView.drawActor(actor: Actor, p: any)
	actor.body.CFrame = CFrame.new(CourtView.v3(p.pos) + Vector3.new(0, 0.875 * SCALE, 0)) * CFrame.Angles(0, CourtView.yawFor(p.side, p.facing), 0)
	actor.racket.CFrame = CFrame.new(CourtView.v3(p.racketHead))
end

return CourtView
