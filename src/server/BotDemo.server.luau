--!strict
-- Idle exhibition on court 1 (CourtView), while no player has it: two bots play a 1x15 singles
-- match with the shared rules, physics and bots, so the port can be watched in Studio (press Run).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rules = require(Shared:WaitForChild("Rules")) :: any
local Rally = require(Shared:WaitForChild("Rally")) :: any
local Sim = require(Shared:WaitForChild("Sim")) :: any
local Bot = require(Shared:WaitForChild("Bot")) :: any
local Equipment = require(Shared:WaitForChild("Equipment")) :: any
local Officials = require(Shared:WaitForChild("Officials")) :: any

local CourtView = require(script.Parent:WaitForChild("CourtView")) :: any
local OfficialsView = require(script.Parent:WaitForChild("OfficialsView")) :: any
local SnapshotSender = require(script.Parent:WaitForChild("SnapshotSender")) :: any

local court = CourtView.handles[1]
local shuttle = court.shuttle
local officials = OfficialsView.build(court) -- calls only: the exhibition has no challenges

-- everything the exhibition adds on top of the shared court lives here, so it can step aside for a real match
local folder = Instance.new("Folder")
folder.Name = "BotExhibition"
folder.Parent = court.folder

local stats = { gender = "male", body = "balanced", speed = 5, power = 5, recovery = 5, stamina = 5 }
local colors = { near = Color3.fromRGB(220, 70, 60), far = Color3.fromRGB(60, 110, 220) }
local actors: { [string]: any } = {}
for _, side in { "near", "far" } do
	actors[side] = CourtView.newActor(folder, side, colors[side])
	SnapshotSender.tagActor(court, actors[side], SnapshotSender.index(side, 1))
end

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
-- the physical scoreboards of court 1 (a real match writes its own, then clears them)
local function show()
	local final = if match.winner then (match.completedGames[#match.completedGames] or match.score) else match.score
	court.setBoard({
		names = { near = "RED", far = "BLUE" },
		score = { near = final.near, far = final.far },
		games = match.gamesWon,
		server = match.server,
	})
end

local function draw(r: any)
	for _, side in { "near", "far" } do
		local p = r.players[side][1]
		CourtView.drawActor(court, actors[side], p)
		local m = r.equipment and r.equipment.bags[side][1].main
		actors[side].racket.Color = if m and m.broken then Color3.fromRGB(255, 40, 40) else Color3.fromRGB(240, 220, 60)
	end
	shuttle.Position = court.v3(r.shuttle.pos)
	SnapshotSender.publish(court, r.shuttle, {
		[SnapshotSender.index("near", 1)] = { state = r.players.near[1], userId = 0 },
		[SnapshotSender.index("far", 1)] = { state = r.players.far[1], userId = 0 },
	}, r.result ~= nil)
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
	return court.folder:GetAttribute("InUse") == true
end
-- the pauses between points and matches keep the snapshots coming (the shuttle lies where it landed)
local function hold(seconds: number, r: any)
	local t = 0
	while t < seconds and not paused() do
		t += RunService.Heartbeat:Wait()
		if paused() then
			break
		end
		draw(r)
	end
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
	folder.Parent = court.folder
end

task.spawn(function()
	local lastRally: any = nil
	while true do
		waitFree()
		match = Rules.createMatch(Rules.FORMAT_1X15, "near", false)
		officials.say(Officials.opening(match))
		while match.winner == nil and not paused() do
			show()
			local r = Rally.startRally(match, players, equipment)
			local acc, t = 0, 0
			while not r.result and t < 60 and not paused() do
				acc += RunService.Heartbeat:Wait()
				if paused() then
					break
				end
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
			local before = match
			local floor = OfficialsView.floorCall(r)
			match = Rules.awardRally(match, winner)
			if floor then
				officials.signalNearest(floor.at, floor.truth) -- the true call; no line errors in the exhibition
			end
			officials.say(OfficialsView.umpireWords(before, match, winner, if r.result then r.result.reason else "timeout", if floor then floor.truth else nil, { near = "Red", far = "Blue" }))
			players = r.players
			equipment = Rally.nextEquipment(r, nil, { near = true, far = true }) or equipment
			show()
			lastRally = r
			hold(1.2, r)
		end
		if paused() then
			continue
		end
		hold(4, lastRally) -- the inner loop ran at least once, so there is a last rally
	end
end)
