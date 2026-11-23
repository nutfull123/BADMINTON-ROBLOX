--!strict
-- Idle exhibition on the shared court (CourtView): two bots play a 1x15 singles
-- match with the shared rules, physics and bots, so the port can be watched in Studio (press Run).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rules = require(Shared:WaitForChild("Rules")) :: any
local Rally = require(Shared:WaitForChild("Rally")) :: any
local Sim = require(Shared:WaitForChild("Sim")) :: any
local Bot = require(Shared:WaitForChild("Bot")) :: any
local Equipment = require(Shared:WaitForChild("Equipment")) :: any
local EquipmentTuning = require(Shared:WaitForChild("EquipmentTuning")) :: any

local CourtView = require(script.Parent:WaitForChild("CourtView")) :: any

local SCALE = CourtView.SCALE
local court = CourtView.folder
local white = Color3.new(1, 1, 1)
local shuttle = CourtView.shuttle

-- everything the exhibition adds on top of the shared court lives here, so it can step aside for a real match
local folder = Instance.new("Folder")
folder.Name = "BotExhibition"
folder.Parent = workspace
local part = CourtView.part

local stats = { gender = "male", body = "balanced", speed = 5, power = 5, recovery = 5, stamina = 5 }
local colors = { near = Color3.fromRGB(220, 70, 60), far = Color3.fromRGB(60, 110, 220) }
local actors: { [string]: any } = {}
for _, side in { "near", "far" } do
	actors[side] = CourtView.newActor(folder, side, colors[side])
end

-- scoreboard above the net
local board = part(folder, "Scoreboard", Vector3.new(6, 2, 0.2), CFrame.new(0, 9, 0), Color3.new(0, 0, 0))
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
	bags = { near = { bag("emberFang", "silkweave63", "high") }, far = { bag("tidecaller", "ironweave70", "medium") } },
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
		CourtView.drawActor(actors[side], p)
		local m = r.equipment and r.equipment.bags[side][1].main
		actors[side].racket.Color = if m and m.broken then Color3.fromRGB(255, 40, 40) else Color3.fromRGB(240, 220, 60)
	end
	shuttle.Position = CourtView.v3(r.shuttle.pos)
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

-- A real match (Match.server) sets InUse on the court: hide the exhibition, resume with a fresh match after it.
local function paused(): boolean
	return court:GetAttribute("InUse") == true
end
local function waitFree()
	if not paused() then
		return
	end
	folder.Parent = nil
	while paused() do
		task.wait(0.25)
	end
	players = {
		near = { Sim.createPlayer(stats, "near", { x = 0, y = 0, z = 3.5 }, 1) },
		far = { Sim.createPlayer(stats, "far", { x = 0, y = 0, z = -3.5 }, 1) },
	}
	folder.Parent = workspace
end

task.spawn(function()
	while true do
		waitFree()
		match = Rules.createMatch(Rules.FORMAT_1X15, "near", false)
		while match.winner == nil and not paused() do
			show(scoreText())
			local r = Rally.startRally(match, players, equipment)
			local acc, t = 0, 0
			while not r.result and t < 60 and not paused() do
				acc += RunService.Heartbeat:Wait()
				while acc >= Rally.STEP and not r.result do
					Rally.stepRally(r, intentsFor(r), Rally.STEP, 0.7)
					acc -= Rally.STEP
					t += Rally.STEP
				end
				draw(r)
			end
			if paused() then
				break
			end
			local winner = if r.result then r.result.winner else "near"
			show(`{if winner == "near" then "RED" else "BLUE"} wins the point ({if r.result then r.result.reason else "timeout"})`)
			task.wait(1.2)
			match = Rules.awardRally(match, winner)
			players = r.players
			equipment = Rally.nextEquipment(r, nil, { near = true, far = true }) or equipment
		end
		if paused() then
			continue
		end
		local final = match.completedGames[#match.completedGames] or match.score
		show(`{if match.winner == "near" then "RED" else "BLUE"} wins {final.near}-{final.far}!`)
		task.wait(4)
	end
end)
