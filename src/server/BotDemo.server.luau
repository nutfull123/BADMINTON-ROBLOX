--!strict
-- Throwaway demo (replaced in R2): builds a court from Physics.COURT and lets two bots play a 1x15 singles
-- match with the shared rules, physics and bots, so the port can be watched in Studio (press Run).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Physics = require(Shared:WaitForChild("Physics")) :: any
local Rules = require(Shared:WaitForChild("Rules")) :: any
local Rally = require(Shared:WaitForChild("Rally")) :: any
local Sim = require(Shared:WaitForChild("Sim")) :: any
local Bot = require(Shared:WaitForChild("Bot")) :: any
local Equipment = require(Shared:WaitForChild("Equipment")) :: any
local EquipmentTuning = require(Shared:WaitForChild("EquipmentTuning")) :: any

-- studs per metre, so a default R15 avatar (about 5.2 studs tall) stands as a 1.75 m player on a real-size court
local SCALE = 5.2 / 1.75
local COURT = Physics.COURT
local folder = Instance.new("Folder")
folder.Name = "BadmintonDemo"
folder.Parent = workspace

local function v3(p: { x: number, y: number, z: number }): Vector3
	return Vector3.new(p.x * SCALE, p.y * SCALE, p.z * SCALE)
end

local function part(name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.Parent = folder
	return p
end

-- court floor and lines (metres -> studs); line width 4 cm
local L, W = COURT.halfLength, COURT.halfWidthDoubles
part("Floor", Vector3.new((W + 2) * 2 * SCALE, 0.2, (L + 3) * 2 * SCALE), CFrame.new(0, 0.05, 0), Color3.fromRGB(46, 120, 84)) -- 0..0.1 studs: above the Baseplate top so they do not flicker
local white = Color3.new(1, 1, 1)
local lw = 0.04 * SCALE
local function lineX(z: number, halfW: number)
	part("Line", Vector3.new(halfW * 2 * SCALE, 0.05, lw), CFrame.new(0, 0.12, z * SCALE), white)
end
local function lineZ(x: number, z0: number, z1: number)
	part("Line", Vector3.new(lw, 0.05, math.abs(z1 - z0) * SCALE), CFrame.new(x * SCALE, 0.12, (z0 + z1) / 2 * SCALE), white)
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
	"Net",
	Vector3.new(W * 2 * SCALE, netDepth * SCALE, 0.05),
	CFrame.new(0, (COURT.netHeightCentre - netDepth / 2) * SCALE, 0),
	Color3.fromRGB(30, 30, 30),
	Enum.Material.Fabric
)
net.Transparency = 0.35
part("NetTape", Vector3.new(W * 2 * SCALE, 0.075 * SCALE, 0.08), CFrame.new(0, (COURT.netHeightCentre - 0.0375) * SCALE, 0), white)
for _, x in { W, -W } do
	part("Post", Vector3.new(0.05, COURT.netHeightPost, 0.05) * SCALE, CFrame.new(x * SCALE, COURT.netHeightPost / 2 * SCALE, 0), Color3.fromRGB(200, 200, 200), Enum.Material.Metal)
end

-- players, rackets, shuttle
local stats = { gender = "male", body = "balanced", speed = 5, power = 5, recovery = 5, stamina = 5 }
local colors = { near = Color3.fromRGB(220, 70, 60), far = Color3.fromRGB(60, 110, 220) }
local bodies: { [string]: Part } = {}
local rackets: { [string]: Part } = {}
for _, side in { "near", "far" } do
	bodies[side] = part(side .. "Player", Vector3.new(0.5, 1.75, 0.3) * SCALE, CFrame.new(), colors[side])
	rackets[side] = part(side .. "Racket", Vector3.new(0.25, 0.05, 0.3) * SCALE, CFrame.new(), Color3.fromRGB(240, 220, 60), Enum.Material.Neon)
end
local shuttle = part("Shuttle", Vector3.new(0.3, 0.3, 0.3), CFrame.new(), white, Enum.Material.Neon)
shuttle.Shape = Enum.PartType.Ball
local trail = Instance.new("Trail")
local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
a0.Position, a1.Position = Vector3.new(0, 0.1, 0), Vector3.new(0, -0.1, 0)
a0.Parent, a1.Parent = shuttle, shuttle
trail.Attachment0, trail.Attachment1, trail.Lifetime = a0, a1, 0.4
trail.Parent = shuttle

-- scoreboard above the net
local board = part("Scoreboard", Vector3.new(6, 2, 0.2), CFrame.new(0, 9, 0), Color3.new(0, 0, 0))
board.Transparency = 1
local gui = Instance.new("BillboardGui")
gui.Size, gui.AlwaysOnTop = UDim2.fromOffset(380, 90), true
gui.Parent = board
local label = Instance.new("TextLabel")
label.Size, label.BackgroundTransparency = UDim2.fromScale(1, 1), 0.4
label.BackgroundColor3, label.TextColor3, label.TextScaled = Color3.new(0, 0, 0), white, true
label.Font = Enum.Font.GothamBold
label.Parent = gui

local function seeded(seed: number): () -> number
	return function()
		seed = (seed * 1664525 + 1013904223) % 4294967296
		return seed / 4294967296
	end
end
Sim.setRandom(seeded(os.time()))
local bots = { near = { Bot.createBot("hard", seeded(11)) }, far = { Bot.createBot("hard", seeded(12)) } }

local match = Rules.createMatch(Rules.FORMAT_1X15, "near", false)
local players = {
	near = { Sim.createPlayer(stats, "near", { x = 0, y = 0, z = 3.5 }, 1) },
	far = { Sim.createPlayer(stats, "far", { x = 0, y = 0, z = -3.5 }, 1) },
}

-- RED: power racket on a thin, fragile string at high tension; BLUE: control racket on a durable string.
-- Both carry two starter spares, so broken strings swap in between rallies.
local function bag(racket: string, str: string, tension: string): any
	return {
		main = Equipment.strung(racket, str, tension),
		spare1 = Equipment.strung("courtline", "allcourt68", "medium"),
		spare2 = Equipment.strung("courtline", "allcourt68", "medium"),
	}
end
local equipment: any = {
	bags = { near = { bag("monsoonHammer", "silkweave63", "high") }, far = { bag("silkCompass", "ironweave70", "medium") } },
	shuttle = Equipment.newShuttle(),
}
local headline = ""
local function gearText(eq: any): string
	local function one(side: string): string
		local m = eq.bags[side][1].main
		if m == nil then
			return "-"
		end
		local name = EquipmentTuning.RACKETS[m.racket].name
		return if m.broken then `{name} STRING BROKEN` else `{name} {math.floor(m.condition)}%`
	end
	return `{one("near")} | shuttle {math.floor(eq.shuttle.condition)}% | {one("far")}`
end
local function show(text: string)
	headline = text
	label.Text = text .. "\n" .. gearText(equipment)
end
local function scoreText(): string
	return `RED {match.score.near}  :  {match.score.far} BLUE`
end

local function draw(r: any)
	for _, side in { "near", "far" } do
		local p = r.players[side][1]
		local face = if side == "near" then 0 else math.pi
		bodies[side].CFrame = CFrame.new(v3(p.pos) + Vector3.new(0, 0.875 * SCALE, 0)) * CFrame.Angles(0, face, 0)
		rackets[side].CFrame = CFrame.new(v3(p.racketHead))
		local m = r.equipment and r.equipment.bags[side][1].main
		rackets[side].Color = if m and m.broken then Color3.fromRGB(255, 40, 40) else Color3.fromRGB(240, 220, 60)
	end
	shuttle.Position = v3(r.shuttle.pos)
	if r.equipment then
		label.Text = headline .. "\n" .. gearText(r.equipment)
	end
end

local function intentsFor(r: any): any
	local out: any = { near = {}, far = {} }
	for _, side in { "near", "far" } do
		out[side][1] = Bot.botIntent(bots[side][1], r.players[side][1], Rally.botContext(r, side, 1), r.shuttle, Rally.STEP)
	end
	return out
end

task.spawn(function()
	while true do
		match = Rules.createMatch(Rules.FORMAT_1X15, "near", false)
		while match.winner == nil do
			show(scoreText())
			local r = Rally.startRally(match, players, equipment)
			local acc, t = 0, 0
			while not r.result and t < 60 do
				acc += RunService.Heartbeat:Wait()
				while acc >= Rally.STEP and not r.result do
					Rally.stepRally(r, intentsFor(r), Rally.STEP, 0.7)
					acc -= Rally.STEP
					t += Rally.STEP
				end
				draw(r)
			end
			local winner = if r.result then r.result.winner else "near"
			show(`{if winner == "near" then "RED" else "BLUE"} wins the point ({if r.result then r.result.reason else "timeout"})`)
			task.wait(1.2)
			match = Rules.awardRally(match, winner)
			players = r.players
			equipment = Rally.nextEquipment(r, nil, { near = true, far = true }) or equipment
		end
		local final = match.completedGames[#match.completedGames] or match.score
		show(`{if match.winner == "near" then "RED" else "BLUE"} wins {final.near}-{final.far}!`)
		task.wait(4)
	end
end)
