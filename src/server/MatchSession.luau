--!strict
-- One singles match, player (near) against a medium bot (far), run by the server with the shared Rally code.
-- The player's own avatar plays: HumanoidRootPart is anchored and set to the sim's position every frame (the only
-- way to keep the avatar exactly where the sim says), a server-side walk animation plays while the sim moves
-- the feet, and a racket model is welded to the right hand.
-- MatchSession.start(player, profile, court) returns a session; court is a CourtView handle, everything drawn or
-- teleported is offset to it. The caller calls session.step(dt) every Heartbeat until
-- session.finished, and session.stop() to end it early (no coins).
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Assist = require(Shared:WaitForChild("Assist")) :: any
local Bot = require(Shared:WaitForChild("Bot")) :: any
local Economy = require(Shared:WaitForChild("Economy")) :: any
local Equipment = require(Shared:WaitForChild("Equipment")) :: any
local EquipmentTuning = require(Shared:WaitForChild("EquipmentTuning")) :: any
local MatchProtocol = require(Shared:WaitForChild("MatchProtocol")) :: any
local Rally = require(Shared:WaitForChild("Rally")) :: any
local Rules = require(Shared:WaitForChild("Rules")) :: any
local Sim = require(Shared:WaitForChild("Sim")) :: any
local CourtView = require(script.Parent:WaitForChild("CourtView")) :: any
local PlayerData = require(script.Parent:WaitForChild("PlayerData")) :: any
local RacketModel = require(script.Parent:WaitForChild("RacketModel")) :: any

local SCALE = CourtView.SCALE
local ASSIST = 0.7 -- hit radius assist, as in the demo and the web game
local IDLE_AFTER = 0.5 -- s without input before the player's intent is the idle one
local POINT_DELAY = 1.2 -- s between a point and the next serve
local END_DELAY = 3.5 -- s the result stays before the player is moved off the court
local MAX_CATCHUP = 0.1 -- s of simulation per frame at most, so a lag spike cannot freeze the server
local SERVE_TIMEOUT, RALLY_TIMEOUT = 30, 60 -- s; a serve that never comes loses the point for the server
local WALK_ANIMATION = "rbxassetid://507777826" -- the default R15 walk
local WALK_SPEED_STUDS = 16 -- the default Humanoid walk speed the animation was made for

local STATS = { gender = "male", body = "balanced", speed = 5, power = 5, recovery = 5, stamina = 5 } -- shortcut: the character system comes later

export type Session = {
	player: Player,
	matchId: string,
	finished: boolean,
	step: (dt: number) -> (),
	stop: (reason: string?) -> (),
	input: (seq: any, raw: any) -> (),
	newShuttle: () -> (),
}

local MatchSession = {}

local function seeded(seed: number): () -> number
	return function()
		seed = (seed * 1664525 + 1013904223) % 4294967296
		return seed / 4294967296
	end
end

local function copyBag(bag: any): any
	local out: any = {}
	for _, slot in { "main", "spare1", "spare2" } do
		if bag[slot] ~= nil then
			out[slot] = table.clone(bag[slot])
		end
	end
	return out
end

local function dropEdges(i: any): any
	local c = table.clone(i)
	c.release, c.basicSwing, c.jumpRelease, c.dive, c.netShot = nil, nil, false, false, false
	return c
end

local function hasEdges(i: any): boolean
	return i.release ~= nil or i.basicSwing ~= nil or i.jumpRelease or i.dive or i.netShot
end

function MatchSession.start(player: Player, profile: any, court: any): Session?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local hrp = character and character:FindFirstChild("HumanoidRootPart")
	if character == nil or humanoid == nil or hrp == nil or not hrp:IsA("BasePart") or humanoid.Health <= 0 then
		return nil
	end
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local stateRemote = remotes:WaitForChild(MatchProtocol.REMOTES.state) :: RemoteEvent
	local endedRemote = remotes:WaitForChild(MatchProtocol.REMOTES.ended) :: RemoteEvent
	local profileChanged = remotes:WaitForChild("ProfileChanged") :: RemoteEvent

	local seed = math.floor(os.clock() * 1e6) % 4294967296
	Sim.setRandom(seeded(seed))
	local botRng = seeded(seed + 1)

	local matchId = HttpService:GenerateGUID(false)
	local match = Rules.createMatch(Rules.FORMAT_1X15, "near", false)
	local players: any = {
		near = { Sim.createPlayer(STATS, "near", { x = 0, y = 0, z = 3.5 }, 1) },
		far = { Sim.createPlayer(STATS, "far", { x = 0, y = 0, z = -3.5 }, 1) },
	}
	local botBag = {
		main = Equipment.strung("courtline", "allcourt68", "medium"),
		spare1 = Equipment.strung("courtline", "allcourt68", "medium"),
		spare2 = Equipment.strung("courtline", "allcourt68", "medium"),
	}
	-- endRally puts the loaner in as main when the bag has no intact racket, so a short bag still plays
	local equipment: any = {
		bags = { near = { Equipment.endRally(copyBag(profile.bag or {})) }, far = { botBag } },
		shuttle = Equipment.newShuttle(),
	}

	local r: any = nil -- the rally in play (nil between a point and the next serve)
	local bot: any = nil
	local rallyTime, acc = 0, 0
	local pointTimer: number? = nil
	local endTimer: number? = nil
	local endedSent = false
	local wantsNewShuttle = false
	local lastPoint: { winner: string, reason: string }? = nil
	local sentPhase, sentGear = "", ""

	-- ---------- the player's input ----------
	local intent: any = MatchProtocol.idleIntent()
	local edgesPending = false
	local lastSeq, lastInput = -math.huge, os.clock()

	-- ---------- avatar ----------
	local hipHeight = humanoid.HipHeight + hrp.Size.Y / 2
	local saved = { walkSpeed = humanoid.WalkSpeed, jumpPower = humanoid.JumpPower, jumpHeight = humanoid.JumpHeight }
	local actors = Instance.new("Folder")
	actors.Name = "Match_" .. player.Name
	actors.Parent = court.folder
	local botActor = CourtView.newActor(actors, "Bot", Color3.fromRGB(60, 110, 220))
	local racketModel: Model? = nil
	local racketId = ""
	local walkTrack: AnimationTrack? = nil
	local walkAnim = Instance.new("Animation")
	walkAnim.AnimationId = WALK_ANIMATION
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if animator then
		walkTrack = animator:LoadAnimation(walkAnim)
		if walkTrack then
			walkTrack.Priority = Enum.AnimationPriority.Action
			walkTrack.Looped = true
		end
	end
	-- the default Animate script would play jump and fall animations on an anchored avatar: no walking, no jumping
	humanoid.WalkSpeed, humanoid.JumpPower, humanoid.JumpHeight = 0, 0, 0
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.Anchored = true

	local function mainRacket(): any
		return equipment.bags.near[1].main
	end

	-- Racket model on the right hand; swapped when the racket in play changes (a snapped string, between rallies).
	-- Local racket axes: +Y grip -> head, +Z face. It points forward and up, face to the side.
	local function wearRacket()
		local main = mainRacket()
		local id: string = if main then main.racket else ""
		if id == racketId then
			return
		end
		racketId = id
		if racketModel then
			racketModel:Destroy()
			racketModel = nil
		end
		local hand = character:FindFirstChild("RightHand")
		if main == nil or hand == nil or not hand:IsA("BasePart") then
			return
		end
		local model = RacketModel.build(id, CFrame.new())
		local grip = model.PrimaryPart :: BasePart
		local inHand = CFrame.new(0, -0.15, 0) * CFrame.Angles(-math.rad(65), 0, 0) * CFrame.Angles(0, math.rad(90), 0)
		model:PivotTo(hand.CFrame * inHand * CFrame.Angles(0, 0, math.pi / 2)) -- the grip part is a cylinder turned onto Y
		for _, d in model:GetChildren() do
			if d:IsA("BasePart") then
				if d ~= grip then
					local w = Instance.new("WeldConstraint")
					w.Part0, w.Part1 = grip, d
					w.Parent = d
				end
				d.Anchored, d.Massless, d.CanCollide = false, true, false
			end
		end
		local toHand = Instance.new("WeldConstraint")
		toHand.Part0, toHand.Part1 = hand, grip
		toHand.Parent = grip
		model.Parent = character
		racketModel = model
	end

	local function drawAvatar()
		if not hrp.Parent then
			return
		end
		local p = r and r.players.near[1] or players.near[1]
		hrp.CFrame = CFrame.new(court.v3(p.pos) + Vector3.new(0, hipHeight, 0))
			* CFrame.Angles(0, CourtView.yawFor("near", p.facing), 0)
		local speed = math.sqrt(p.vel.x * p.vel.x + p.vel.z * p.vel.z) * SCALE
		local track = walkTrack
		if track then
			if speed > 0.5 and p.pos.y < 0.05 then
				if not track.IsPlaying then
					track:Play(0.1)
				end
				track:AdjustSpeed(math.clamp(speed / WALK_SPEED_STUDS, 0.3, 2.5))
			elseif track.IsPlaying then
				track:Stop(0.15)
			end
		end
	end

	local function draw()
		drawAvatar()
		local p = r and r.players.far[1] or players.far[1]
		CourtView.drawActor(court, botActor, p)
		if r then
			court.shuttle.Position = court.v3(r.shuttle.pos)
		end
	end

	-- ---------- messages ----------
	local function view(phase: string): any
		local eq = if r then r.equipment else equipment
		local main = eq.bags.near[1].main
		local bag = eq.bags.near[1]
		local spares = 0
		for _, slot in { "spare1", "spare2" } do
			local s = bag[slot]
			if s ~= nil and not s.broken then
				spares += 1
			end
		end
		local score = if match.winner then (match.completedGames[#match.completedGames] or match.score) else match.score
		return {
			matchId = matchId,
			court = court.court.id,
			you = { side = "near", slot = 1 },
			score = { near = score.near, far = score.far },
			games = { near = match.gamesWon.near, far = match.gamesWon.far },
			server = match.server,
			phase = phase,
			lastPoint = lastPoint,
			racket = if main then { name = EquipmentTuning.RACKETS[main.racket].name, condition = main.condition, broken = main.broken } else nil,
			spares = spares,
			shuttle = eq.shuttle.condition,
		}
	end

	local function currentPhase(): string
		if match.winner then
			return "ended"
		elseif r == nil then
			return "point"
		end
		return if r.stage == "serve" then "serve" else "rally"
	end

	local function gearKey(): string
		local eq = if r then r.equipment else equipment
		local bag = eq.bags.near[1]
		local main = bag.main
		local n = 0
		for _, slot in { "spare1", "spare2" } do
			n += if bag[slot] ~= nil and not bag[slot].broken then 1 else 0
		end
		return `{if main then main.racket else "-"}|{if main and main.broken then 1 else 0}|{n}`
	end

	local function sendView(force: boolean?)
		local phase, gear = currentPhase(), gearKey()
		if force or phase ~= sentPhase or gear ~= sentGear then
			sentPhase, sentGear = phase, gear
			local v = view(phase)
			stateRemote:FireClient(player, v)
			court.setBoard({
				names = { near = player.DisplayName, far = "Bot" },
				score = v.score,
				games = v.games,
				server = v.server,
			})
		end
	end

	-- the bag back into the profile (loaner left out), so wear persists and the coin HUD's string condition updates
	local function saveProfile(extraCoins: number?)
		local cur = PlayerData.get(player)
		if cur == nil then
			return
		end
		local updated = table.clone(cur)
		updated.bag = Equipment.forSave(equipment.bags.near[1])
		updated.coins = Economy.award(cur.coins, extraCoins or 0)
		PlayerData.set(player, updated)
		profileChanged:FireClient(player, updated)
	end

	-- ---------- the rally loop ----------
	local function startRally()
		if wantsNewShuttle then -- asked during the pause after the point
			wantsNewShuttle = false
			equipment = { bags = equipment.bags, shuttle = Equipment.newShuttle() }
		end
		bot = Bot.createBot("medium", botRng)
		r = Rally.startRally(match, players, equipment)
		rallyTime, acc = 0, 0
		pointTimer = nil
		intent = dropEdges(intent) -- a press from the pause must not serve at once
		edgesPending = false
		wearRacket()
		sendView(true)
	end

	local function stepOnce(first: boolean)
		local me = r.players.near[1]
		local human = if os.clock() - lastInput > IDLE_AFTER then MatchProtocol.idleIntent() else intent
		if not first then
			human = dropEdges(human)
		end
		human = if r.stage == "serve" and r.server == "near"
			then Rally.aimServe(human, me)
			else Assist.applyAssist(human, me, r.shuttle, "normal")
		local farIntent = Bot.botIntent(bot, r.players.far[1], Rally.botContext(r, "far", 1), r.shuttle, Rally.STEP)
		Rally.stepRally(r, { near = { human }, far = { farIntent } }, Rally.STEP, ASSIST)
		rallyTime += Rally.STEP
		if first then
			intent, edgesPending = dropEdges(intent), false
		end
	end

	local function finishMatch()
		local won = match.winner == "near"
		local reward = Economy.matchReward(won)
		saveProfile(reward)
		local final = match.completedGames[#match.completedGames] or match.score
		endedSent = true
		sendView(true)
		endedRemote:FireClient(player, {
			matchId = matchId,
			won = won,
			score = { near = final.near, far = final.far },
			games = { near = match.gamesWon.near, far = match.gamesWon.far },
			coins = reward,
		})
		endTimer = END_DELAY
	end

	local function endRally()
		local winner: string, reason: string
		if r.result then
			winner, reason = r.result.winner, r.result.reason
		else
			-- a serve that never came loses the point for the server; nothing else can time out in practice
			winner, reason = if r.stage == "serve" and r.server == "far" then "near" else "far", "timeout"
		end
		lastPoint = { winner = winner, reason = reason }
		match = Rules.awardRally(match, winner)
		players = r.players
		local want = wantsNewShuttle
		wantsNewShuttle = false
		equipment = Rally.nextEquipment(r, { near = want, far = false }, { near = false, far = true }) or equipment
		r = nil
		saveProfile(nil)
		if match.winner then
			finishMatch()
		else
			pointTimer = POINT_DELAY
			sendView(true)
		end
	end

	-- ---------- end of the session ----------
	local connections: { RBXScriptConnection } = {}
	local session: Session
	local function stop(reason: string?)
		if session.finished then
			return
		end
		session.finished = true
		for _, c in connections do
			c:Disconnect()
		end
		table.clear(connections)
		if not endedSent and reason ~= "playerLeft" then -- forfeit, death or reset: the bot wins, no coins
			endedSent = true
			endedRemote:FireClient(player, {
				matchId = matchId,
				won = false,
				score = { near = match.score.near, far = match.score.far },
				games = { near = match.gamesWon.near, far = match.gamesWon.far },
				coins = 0,
			})
		end
		if walkTrack then
			walkTrack:Stop(0)
		end
		walkAnim:Destroy()
		if racketModel then
			racketModel:Destroy()
		end
		actors:Destroy()
		court.setBoard(nil)
		if hrp.Parent then
			hrp.Anchored = false
		end
		if humanoid.Parent then
			humanoid.WalkSpeed, humanoid.JumpPower, humanoid.JumpHeight = saved.walkSpeed, saved.jumpPower, saved.jumpHeight
		end
		if hrp.Parent and humanoid.Health > 0 and reason ~= "playerLeft" then
			character:PivotTo(court.exitCFrame)
		end
	end

	session = {
		player = player,
		matchId = matchId,
		finished = false,
		stop = stop,
		newShuttle = function()
			wantsNewShuttle = true
		end,
		input = function(seq: any, raw: any)
			if type(seq) ~= "number" or seq ~= seq or seq <= lastSeq then
				return
			end
			local new = MatchProtocol.sanitizeIntent(raw)
			if new == nil then
				return
			end
			lastSeq, lastInput = seq, os.clock()
			local n: any = new
			if edgesPending then -- keep presses that arrived since the last simulation step
				n.release = n.release or intent.release
				n.basicSwing = n.basicSwing or intent.basicSwing
				n.jumpRelease = n.jumpRelease or intent.jumpRelease
				n.dive = n.dive or intent.dive
				n.netShot = n.netShot or intent.netShot
			end
			intent, edgesPending = n, hasEdges(n)
		end,
		step = function(dt: number)
			if session.finished then
				return
			end
			if not (character.Parent and hrp.Parent and humanoid.Health > 0) then
				return stop("gone")
			end
			if endTimer then
				endTimer -= dt
				if endTimer <= 0 then
					return stop("done")
				end
			elseif pointTimer then
				pointTimer -= dt
				if pointTimer <= 0 then
					startRally()
				end
			elseif r then
				acc = math.min(acc + dt, MAX_CATCHUP)
				local first = true
				while acc >= Rally.STEP and not r.result do
					stepOnce(first)
					first = false
					acc -= Rally.STEP
				end
				if r.result or rallyTime > (if r.stage == "serve" then SERVE_TIMEOUT else RALLY_TIMEOUT) then
					draw()
					endRally()
				else
					sendView(false)
				end
			end
			draw()
		end,
	}

	table.insert(connections, humanoid.Died:Connect(function()
		stop("died")
	end))
	table.insert(connections, player.CharacterRemoving:Connect(function()
		stop("reset")
	end))
	table.insert(connections, Players.PlayerRemoving:Connect(function(p: Player)
		if p == player then
			stop("playerLeft")
		end
	end))

	startRally()
	draw()
	return session
end

return MatchSession
