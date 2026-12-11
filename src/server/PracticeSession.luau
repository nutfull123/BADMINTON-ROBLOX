--!strict
-- Practice with the coach: one player on one court, the coach on the far side feeds shuttles for each drill of
-- Drills.createTutorial() in order. Same avatar, racket, sim and controls as MatchSession; the drill state machine is
-- pure (Drills), this file drives it the way the web game's src/game/tutorial.ts does.
-- PracticeSession.start(player, profile, court) returns a session with the methods of a MatchSession (input, step,
-- stop, leave, finished, player, newShuttle, challenge) plus skip. No coins, no score.
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Drills = require(Shared:WaitForChild("Drills")) :: any
local Equipment = require(Shared:WaitForChild("Equipment")) :: any
local MatchProtocol = require(Shared:WaitForChild("MatchProtocol")) :: any
local Physics = require(Shared:WaitForChild("Physics")) :: any
local Rally = require(Shared:WaitForChild("Rally")) :: any
local ShotControl = require(Shared:WaitForChild("ShotControl")) :: any
local Sim = require(Shared:WaitForChild("Sim")) :: any
local Snapshot = require(Shared:WaitForChild("Snapshot")) :: any
local Tuning = require(Shared:WaitForChild("Tuning")) :: any
local Venue = require(Shared:WaitForChild("Venue")) :: any
local Avatar = require(script.Parent:WaitForChild("Avatar")) :: any
local CourtView = require(script.Parent:WaitForChild("CourtView")) :: any
local SnapshotSender = require(script.Parent:WaitForChild("SnapshotSender")) :: any

local SCALE = CourtView.SCALE
local STEP = Rally.STEP
local ASSIST = 0.7 -- hit radius assist, as in a match
local MAX_CATCHUP = 0.1
local REACH_M = 0.7 -- move drill: distance from the marked spot that counts as reached
local MOVE_TIME = 15 -- s to reach one marked spot before the attempt fails
local ATTEMPT_TIME = 10 -- s the dive drill waits for a dive and a get-up
local RESET_TIME = 1.2 -- s after the shuttle has landed until the coach feeds the next one
local MAX_FLIGHT_WAIT = 6 -- s; a shuttle that never lands does not hold the coach up
local COMPLETE_TIME = 5 -- s the "Practice complete" card stays before the player is moved off the court

local STATS = { gender = "male", body = "balanced", speed = 5, power = 5, recovery = 5, stamina = 5 }
local START = { x = 0, y = 0, z = 3.5 } -- metres, near side
local FEEDER = { x = 0, y = 0, z = -3.5 }

export type Session = {
	player: Player,
	matchId: string,
	finished: boolean,
	step: (dt: number) -> (),
	stop: (reason: string?) -> (),
	input: (player: Player, seq: any, raw: any) -> (),
	leave: (player: Player) -> (),
	has: (player: Player) -> boolean,
	newShuttle: (player: Player) -> (),
	challenge: (player: Player) -> (boolean, string?),
	skip: () -> (),
}

local PracticeSession = {}

local seeded = Sim.seeded

local function still(p: any, at: any): any -- a player put back at a spot with stamina full
	local q = Sim.recoverBetweenPoints(p, at)
	q.staminaNow, q.fatigue = 1, 0
	return q
end

local function pingSeconds(player: Player): number
	local ok, v = pcall(player.GetNetworkPing, player)
	return if ok and type(v) == "number" and v == v and v >= 0 then v else 0
end

local function gradeIdOf(perfect: boolean, weak: boolean): number
	if perfect then
		return Snapshot.GRADES.perfect
	elseif weak then
		return Snapshot.GRADES.mishit
	end
	return Snapshot.GRADES.normal
end

function PracticeSession.start(player: Player, profile: any, court: any): Session?
	local session: Session
	local stop: (reason: string?) -> ()
	local avatar = Avatar.take(player, function(reason: string)
		stop(reason)
	end)
	if avatar == nil then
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

	local queue = MatchProtocol.newInputQueue()
	local actors = Instance.new("Folder")
	actors.Name = "Practice_" .. player.Name
	actors.Parent = court.folder
	local coach = CourtView.newActor(actors, "Coach", Color3.fromRGB(64, 176, 144))
	SnapshotSender.tagActor(court, coach, SnapshotSender.index("far", 1))
	-- the marked spot of the move drill
	local ring = CourtView.part(actors, "TargetRing", Vector3.new(0.2, 2 * REACH_M * SCALE, 2 * REACH_M * SCALE), CFrame.new(), Color3.fromRGB(255, 176, 46), Enum.Material.Neon)
	ring.Shape = Enum.PartType.Cylinder
	ring.Transparency = 1

	local practiceSweetSpot = 0
	local rtt = pingSeconds(player)
	do -- the practice racket never wears: the best intact racket of the bag
		local bag: any = Equipment.endRally(table.clone((if profile then profile.bag else nil) or {}))
		local customRackets: any = if profile then profile.customRackets else nil
		local customDef = if bag.main and customRackets then customRackets[bag.main.racket] else nil
		practiceSweetSpot = if bag.main ~= nil then Equipment.effectPct(Equipment.effects(bag.main, customRackets).sweetSpot) else 0
		avatar.wear(if bag.main then bag.main.racket else nil, customDef)
	end

	local function draw()
		avatar.draw(court, near)
		CourtView.drawActor(court, coach, far)
		court.shuttle.Position = court.v3(shuttle.pos)
		SnapshotSender.publish(
			court,
			shuttle,
			{ [1] = { state = near, userId = player.UserId }, [2] = { state = far, userId = 0 } },
			stage == "move" or stage == "serve" or ((stage == "reset" or stage == "complete") and settled)
		)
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
			you = { side = "near", slot = 1, stats = near.stats, sweetSpot = practiceSweetSpot },
			score = { near = 0, far = 0 },
			games = { near = 0, far = 0 },
			server = "near",
			phase = if stage == "serve"
				then "serve"
				elseif stage == "reset" or stage == "complete" then "point"
				else "rally", -- the client serves on "serve" and clears its armed preview on "point" (between feeds)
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
		queue.clear()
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
		queue.clear()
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

	local function advance(qs: any)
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

		local id: string = tut.current().id
		local now = os.clock()

		if stage == "move" then
			local moveIntent = MatchProtocol.idleIntent()
			moveIntent.move = { x = qs.move.x, z = qs.move.z }
			moveIntent.jumpCharge = qs.jumpCharge
			moveIntent.jumpRelease = qs.jumpRelease
			moveIntent.dive = qs.dive
			near = Sim.stepPlayer(near, moveIntent, shuttle, STEP, ASSIST).player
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
			local built = ShotControl.buildHumanStepIntent({
				player = near,
				shuttle = shuttle,
				move = qs.move,
				jumpCharge = qs.jumpCharge,
				jumpRelease = qs.jumpRelease,
				dive = qs.dive,
				armed = qs.armed,
				lastActiveAge = qs.lastActiveAge,
				now = now,
				rttSeconds = rtt,
				sweetSpot = practiceSweetSpot,
				assist = ASSIST,
				stage = "serve",
				isServer = true,
				ranked = false,
				allowAutoReturn = false,
			})
			if built.swung then
				queue.consumeArmed()
			end
			local out = Sim.stepPlayer(near, Rally.aimServe(built.intent, near), shuttle, STEP, ASSIST)
			near = Rally.serveStance(out.player, near, "right", built.intent)
			if out.hit then
				SnapshotSender.emitHitGrade(court.court.id, gradeIdOf(out.hit.perfect, out.hit.weak))
				shuttle = out.hit.launch
				finishAttempt(tut.recordAttempt({ hit = out.hit, landing = Physics.predictLanding(out.hit.launch), court = "right" }), true)
			else
				shuttle = held()
			end
			return
		end

		-- flight: the coach's shuttle is on its way and may be hit at any time. No auto-return in practice
		-- so drills require pressing the taught button (diving still auto-lifts in the dive drill).
		local built = ShotControl.buildHumanStepIntent({
			player = near,
			shuttle = shuttle,
			move = qs.move,
			jumpCharge = qs.jumpCharge,
			jumpRelease = qs.jumpRelease,
			dive = qs.dive,
			armed = qs.armed,
			lastActiveAge = qs.lastActiveAge,
			now = now,
			rttSeconds = rtt,
			sweetSpot = practiceSweetSpot,
			assist = ASSIST,
			stage = "rally",
			isServer = false,
			ranked = false,
			allowAutoReturn = false,
		})
		if built.swung then
			queue.consumeArmed()
		end
		local mine = built.intent
		if mine.basicSwing then
			pendingBasic, pendingBasicLeft = mine.basicSwing, 0.3
		end
		pendingBasicLeft = math.max(0, pendingBasicLeft - STEP)
		if pendingBasicLeft == 0 then
			pendingBasic = nil
		end
		local out = Sim.stepPlayer(near, mine, shuttle, STEP, ASSIST)
		near = out.player
		trackDive()
		if out.hit and not attemptRecorded then
			SnapshotSender.emitHitGrade(court.court.id, gradeIdOf(out.hit.perfect, out.hit.weak))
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
	function stop(reason: string?)
		if session.finished then
			return
		end
		session.finished = true
		if reason ~= "playerLeft" then -- tells the client to drop the HUD, camera and controls
			endedRemote:FireClient(player, {
				matchId = matchId,
				won = false,
				score = { near = 0, far = 0 },
				games = { near = 0, far = 0 },
				coins = 0,
			})
		end
		actors:Destroy()
		court.setBoard(nil)
		local pad = Venue.SPOTS_M.practicePad
		-- beside the pad on the court side, clear of the judges
		avatar.release(reason, CFrame.new(court.v3({ x = pad.x + 1.2, y = 0, z = pad.z }) + Vector3.new(0, 6, 0)))
	end

	session = {
		player = player,
		matchId = matchId,
		finished = false,
		stop = stop,
		leave = function()
			stop("leave")
		end,
		has = function(p: Player): boolean
			return p == player and not session.finished
		end,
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
		input = function(_: Player, seq: any, raw: any)
			queue.feed(seq, raw)
		end,
		step = function(dt: number)
			if session.finished then
				return
			end
			if not avatar.alive() then
				return stop("gone")
			end
			rtt = pingSeconds(player)
			acc = math.min(acc + dt, MAX_CATCHUP)
			local first = true
			while acc >= STEP and not session.finished do
				advance(queue.step(first))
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

	startDrill()
	sendView()
	draw()
	return session
end

return PracticeSession
