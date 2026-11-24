--!strict
-- Practice with the coach: one player on one court, the coach on the far side feeds shuttles for each drill of
-- Drills.createTutorial() in order. Same avatar, racket, sim and controls as MatchSession; the drill state machine is
-- pure (Drills), this file drives it the way the web game's src/game/tutorial.ts does.
-- PracticeSession.start(player, profile, court) returns a session with the methods of a MatchSession (input, step,
-- stop, finished, player, newShuttle, challenge) plus skip. No coins, no score.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Assist = require(Shared:WaitForChild("Assist")) :: any
local Drills = require(Shared:WaitForChild("Drills")) :: any
local Equipment = require(Shared:WaitForChild("Equipment")) :: any
local MatchProtocol = require(Shared:WaitForChild("MatchProtocol")) :: any
local Physics = require(Shared:WaitForChild("Physics")) :: any
local Rally = require(Shared:WaitForChild("Rally")) :: any
local Sim = require(Shared:WaitForChild("Sim")) :: any
local Tuning = require(Shared:WaitForChild("Tuning")) :: any
local Venue = require(Shared:WaitForChild("Venue")) :: any
local CourtView = require(script.Parent:WaitForChild("CourtView")) :: any
local RacketModel = require(script.Parent:WaitForChild("RacketModel")) :: any

local SCALE = CourtView.SCALE
local STEP = Rally.STEP
local ASSIST = 0.7 -- hit radius assist, as in a match
local IDLE_AFTER = 0.5 -- s without input before the player's intent is the idle one
local MAX_CATCHUP = 0.1
local REACH_M = 0.7 -- move drill: distance from the marked spot that counts as reached
local MOVE_TIME = 15 -- s to reach one marked spot before the attempt fails
local ATTEMPT_TIME = 10 -- s the dive drill waits for a dive and a get-up
local RESET_TIME = 1.2 -- s after the shuttle has landed until the coach feeds the next one
local MAX_FLIGHT_WAIT = 6 -- s; a shuttle that never lands does not hold the coach up
local COMPLETE_TIME = 5 -- s the "Practice complete" card stays before the player is moved off the court
local WALK_ANIMATION = "rbxassetid://507777826" -- the default R15 walk
local WALK_SPEED_STUDS = 16

local STATS = { gender = "male", body = "balanced", speed = 5, power = 5, recovery = 5, stamina = 5 }
local START = { x = 0, y = 0, z = 3.5 } -- metres, near side
local FEEDER = { x = 0, y = 0, z = -3.5 }

export type Session = {
	player: Player,
	matchId: string,
	finished: boolean,
	step: (dt: number) -> (),
	stop: (reason: string?) -> (),
	input: (seq: any, raw: any) -> (),
	newShuttle: () -> (),
	challenge: () -> (boolean, string?),
	skip: () -> (),
}

local PracticeSession = {}

local function seeded(seed: number): () -> number
	return function()
		seed = (seed * 1664525 + 1013904223) % 4294967296
		return seed / 4294967296
	end
end

local function dropEdges(i: any): any
	local c = table.clone(i)
	c.release, c.basicSwing, c.jumpRelease, c.dive, c.netShot = nil, nil, false, false, false
	return c
end

local function hasEdges(i: any): boolean
	return i.release ~= nil or i.basicSwing ~= nil or i.jumpRelease or i.dive or i.netShot
end

local function still(p: any, at: any): any -- a player put back at a spot with stamina full
	local q = Sim.recoverBetweenPoints(p, at)
	q.staminaNow, q.fatigue = 1, 0
	return q
end

function PracticeSession.start(player: Player, profile: any, court: any): Session?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local hrp = character and character:FindFirstChild("HumanoidRootPart")
	if character == nil or humanoid == nil or hrp == nil or not hrp:IsA("BasePart") or humanoid.Health <= 0 then
		return nil
	end
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local stateRemote = remotes:WaitForChild(MatchProtocol.REMOTES.state) :: RemoteEvent
	local endedRemote = remotes:WaitForChild(MatchProtocol.REMOTES.ended) :: RemoteEvent

	Sim.setRandom(seeded(math.floor(os.clock() * 1e6) % 4294967296))
	local matchId = HttpService:GenerateGUID(false)
	local tut: any = Drills.createTutorial()
	local near: any = Sim.createPlayer(STATS, "near", START, 1)
	local far: any = Sim.createPlayer(STATS, "far", FEEDER, 1)
	local shuttle: any = { pos = { x = 0, y = 0, z = -3 }, vel = { x = 0, y = 0, z = 0 } }
	local stage = "flight" -- move | flight | serve | reset | complete
	local timer, elapsed, resetElapsed = 0, 0, 0
	local settled = true -- reset: the last shuttle has landed
	local attemptRecorded = false
	local feedback: string? = nil
	local feedbackLeft = 0
	local dived, gotUp = false, false
	local prevAction = near.action
	local pendingBasic: string? = nil
	local pendingBasicLeft = 0
	local target: any = nil
	local acc = 0
	local sentKey = ""

	-- ---------- the player's input ----------
	local intent: any = MatchProtocol.idleIntent()
	local edgesPending = false
	local lastSeq, lastInput = -math.huge, os.clock()

	-- ---------- avatar (as MatchSession) ----------
	local hipHeight = humanoid.HipHeight + hrp.Size.Y / 2
	local saved = { walkSpeed = humanoid.WalkSpeed, jumpPower = humanoid.JumpPower, jumpHeight = humanoid.JumpHeight }
	local actors = Instance.new("Folder")
	actors.Name = "Practice_" .. player.Name
	actors.Parent = court.folder
	local coach = CourtView.newActor(actors, "Coach", Color3.fromRGB(64, 176, 144))
	local tag = Instance.new("BillboardGui")
	tag.Size = UDim2.fromOffset(90, 26)
	tag.StudsOffset = Vector3.new(0, 3, 0)
	tag.AlwaysOnTop = true
	tag.Adornee = coach.body
	tag.Parent = coach.body
	local tagText = Instance.new("TextLabel")
	tagText.Size = UDim2.fromScale(1, 1)
	tagText.BackgroundTransparency = 0.4
	tagText.BackgroundColor3 = Color3.new(0, 0, 0)
	tagText.TextColor3 = Color3.new(1, 1, 1)
	tagText.Font = Enum.Font.GothamBold
	tagText.TextScaled = true
	tagText.Text = "Coach"
	tagText.Parent = tag
	-- the marked spot of the move drill
	local ring = CourtView.part(actors, "TargetRing", Vector3.new(0.2, 2 * REACH_M * SCALE, 2 * REACH_M * SCALE), CFrame.new(), Color3.fromRGB(255, 176, 46), Enum.Material.Neon)
	ring.Shape = Enum.PartType.Cylinder
	ring.Transparency = 1

	local racketModel: Model? = nil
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
	humanoid.WalkSpeed, humanoid.JumpPower, humanoid.JumpHeight = 0, 0, 0
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.Anchored = true

	-- Racket model on the right hand (the same as MatchSession.wearRacket; a practice racket never wears).
	local function wearRacket()
		local bag: any = Equipment.endRally(table.clone((if profile then profile.bag else nil) or {}))
		local hand = character:FindFirstChild("RightHand")
		if bag.main == nil or hand == nil or not hand:IsA("BasePart") then
			return
		end
		local model = RacketModel.build(bag.main.racket, CFrame.new())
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

	local function draw()
		if hrp.Parent then
			local p = near
			hrp.CFrame = CFrame.new(court.v3(p.pos) + Vector3.new(0, hipHeight, 0)) * CFrame.Angles(0, CourtView.yawFor("near", p.facing), 0)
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
		CourtView.drawActor(court, coach, far)
		court.shuttle.Position = court.v3(shuttle.pos)
		if target then
			ring.CFrame = CFrame.new(court.v3(target) + Vector3.new(0, 0.2, 0)) * CFrame.Angles(0, 0, math.pi / 2)
			ring.Transparency = 0.35
		else
			ring.Transparency = 1
		end
	end

	-- ---------- messages ----------
	local function view(): any
		local d = tut.current()
		local hintOf = d.hint
		return {
			matchId = matchId,
			court = court.court.id,
			you = { side = "near", slot = 1 },
			score = { near = 0, far = 0 },
			games = { near = 0, far = 0 },
			server = "near",
			phase = if stage == "serve" then "serve" else "rally", -- the client's controls serve while the phase is "serve"
			spares = 0,
			shuttle = 100,
			mode = "practice",
			drill = {
				index = tut.index,
				total = #tut.drills,
				title = d.title,
				instruction = d.instruction,
				hint = if hintOf then hintOf(tut.successes) else nil,
				tip = d.tip,
				successes = tut.successes,
				needed = d.successesNeeded,
				message = if feedbackLeft > 0 then feedback else nil,
				done = tut.done,
			},
		}
	end

	local function sendView()
		local v = view()
		local d = v.drill
		local key = `{v.phase}|{d.index}|{d.successes}|{d.message}|{d.hint}|{tostring(d.done)}`
		if key ~= sentKey then
			sentKey = key
			stateRemote:FireClient(player, v)
			court.setBoard({ names = { near = player.DisplayName, far = "Coach" }, score = v.score, games = v.games, server = nil })
		end
	end

	-- ---------- the drills ----------
	-- the held shuttle sits at the server's racket, as in Rally
	local function held(): any
		local head = near.racketHead
		return { pos = { x = head.x, y = math.min(head.y, Tuning.SERVE_MAX_CONTACT), z = head.z }, vel = { x = 0, y = 0, z = 0 } }
	end

	local function startDrill()
		local d = tut.current()
		near = still(near, START)
		far = still(far, FEEDER)
		dived, gotUp, prevAction = false, false, near.action
		pendingBasic, pendingBasicLeft = nil, 0
		attemptRecorded, settled = false, true
		elapsed = 0
		feedback, feedbackLeft = nil, 0
		target = tut.target()
		if d.id == "move" then
			stage, timer = "move", MOVE_TIME
			shuttle = { pos = { x = far.racketHead.x, y = far.racketHead.y, z = far.racketHead.z }, vel = { x = 0, y = 0, z = 0 } }
		elseif d.id == "serve" then
			local spots = Rally.serveSpots("near", "right")
			near, far = still(near, spots.server), still(far, spots.receiver)
			stage, timer = "serve", 0
			shuttle = held()
		else
			shuttle = d.feed({ player = near }) or { pos = { x = 0, y = 2, z = -3 }, vel = { x = 0, y = 0, z = 0 } }
			far = still(far, { x = shuttle.pos.x, y = 0, z = math.min(shuttle.pos.z, -0.9) }) -- the coach stands where the feed starts
			stage, timer = "flight", 0
		end
	end

	-- the attempt is judged; `flying`: the shuttle is still in the air and the next feed waits for it to land
	local function finishAttempt(p: any, flying: boolean)
		feedback, feedbackLeft = p.message, 1.4
		attemptRecorded = true
		if p.done then
			stage, timer = "complete", COMPLETE_TIME
		else
			stage, timer = "reset", RESET_TIME
		end
		settled, resetElapsed = not flying, 0
	end

	local function trackDive()
		if near.action == "diving" or near.action == "down" then
			dived = true
		end
		if dived and prevAction == "down" and near.action ~= "down" then
			gotUp = true
		end
		prevAction = near.action
	end

	local function flyShuttle()
		if settled then
			return
		end
		local res = Physics.stepShuttle(shuttle, STEP)
		shuttle = res.state
		resetElapsed += STEP
		if res.event.kind ~= "none" or resetElapsed > MAX_FLIGHT_WAIT then
			settled = true
		end
	end

	local session: Session
	local stop: (reason: string?) -> ()

	local function advance(human: any)
		if stage == "complete" then
			flyShuttle()
			timer -= STEP
			if timer <= 0 then
				stop("done")
			end
			return
		end
		if stage == "reset" then
			flyShuttle()
			if settled then
				timer -= STEP
				if timer <= 0 then
					startDrill()
				end
			end
			return
		end

		if human.basicSwing then
			pendingBasic, pendingBasicLeft = human.basicSwing, 0.3
		end
		pendingBasicLeft = math.max(0, pendingBasicLeft - STEP)
		if pendingBasicLeft == 0 then
			pendingBasic = nil
		end
		local id: string = tut.current().id

		if stage == "move" then
			near = Sim.stepPlayer(near, human, shuttle, STEP, ASSIST).player
			timer -= STEP
			if target and math.sqrt((near.pos.x - target.x) ^ 2 + (near.pos.z - target.z) ^ 2) <= REACH_M then
				local p = tut.recordAttempt({ reached = true })
				feedback, feedbackLeft = p.message, 1
				if p.done or tut.current().id ~= "move" then
					finishAttempt(p, false)
				else
					target, timer = tut.target(), MOVE_TIME
				end
			elseif timer <= 0 then
				feedback, feedbackLeft = tut.recordAttempt({ reached = false }).message, 1
				timer = MOVE_TIME
			end
			return
		end

		if stage == "serve" then
			local out = Sim.stepPlayer(near, Rally.aimServe(human, near), shuttle, STEP, ASSIST)
			near = Rally.serveStance(out.player, near, "right", human)
			if out.hit then
				shuttle = out.hit.launch
				finishAttempt(tut.recordAttempt({ hit = out.hit, landing = Physics.predictLanding(out.hit.launch), court = "right" }), true)
			else
				shuttle = held()
			end
			return
		end

		-- flight: the coach's shuttle is on its way and may be hit at any time. The dive drill stays manual, auto-move
		-- would play it for the player.
		local mine = if id == "dive" then human else Assist.applyAssist(human, near, shuttle, "normal")
		local out = Sim.stepPlayer(near, mine, shuttle, STEP, ASSIST)
		near = out.player
		trackDive()
		if out.hit and not attemptRecorded then
			shuttle = out.hit.launch
			if id ~= "dive" then
				finishAttempt(tut.recordAttempt({
					hit = out.hit,
					landing = Physics.predictLanding(out.hit.launch),
					airborne = near.pos.y > 0.05,
					basicSide = pendingBasic,
					court = "right",
				}), true)
				return
			end
		end
		local res = Physics.stepShuttle(shuttle, STEP)
		shuttle = res.state
		if id == "dive" then
			elapsed += STEP
			if not attemptRecorded and ((dived and gotUp) or elapsed > ATTEMPT_TIME) then
				finishAttempt(tut.recordAttempt({ dived = dived, gotUp = gotUp }), false)
			end
		elseif res.event.kind ~= "none" and not attemptRecorded then -- a missed feed (net or floor); a hit was judged above
			finishAttempt(tut.recordAttempt({ hit = nil, landing = nil }), false)
		end
	end

	-- ---------- end of the session ----------
	local connections: { RBXScriptConnection } = {}
	function stop(reason: string?)
		if session.finished then
			return
		end
		session.finished = true
		for _, c in connections do
			c:Disconnect()
		end
		table.clear(connections)
		if reason ~= "playerLeft" then -- tells the client to drop the HUD, camera and controls
			endedRemote:FireClient(player, {
				matchId = matchId,
				won = false,
				score = { near = 0, far = 0 },
				games = { near = 0, far = 0 },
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
			local pad = Venue.SPOTS_M.practicePad
			character:PivotTo(CFrame.new(court.v3({ x = pad.x, y = 0, z = pad.z - 2.4 }) + Vector3.new(0, 6, 0)))
		end
	end

	session = {
		player = player,
		matchId = matchId,
		finished = false,
		stop = stop,
		newShuttle = function() end,
		challenge = function(): (boolean, string?)
			return false, "nothing to challenge"
		end,
		skip = function()
			if session.finished or tut.done then
				return
			end
			local p = tut.skip()
			if p.done then
				stage, timer, settled = "complete", COMPLETE_TIME, true
			else
				startDrill()
			end
			feedback, feedbackLeft = p.message, 1.2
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
			acc = math.min(acc + dt, MAX_CATCHUP)
			local first = true
			while acc >= STEP and not session.finished do
				local human = if os.clock() - lastInput > IDLE_AFTER then MatchProtocol.idleIntent() else intent
				advance(if first then human else dropEdges(human))
				if first then
					intent, edgesPending = dropEdges(intent), false
				end
				first = false
				acc -= STEP
			end
			if session.finished then
				return
			end
			feedbackLeft = math.max(0, feedbackLeft - dt)
			sendView()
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

	wearRacket()
	startDrill()
	sendView()
	draw()
	return session
end

return PracticeSession
