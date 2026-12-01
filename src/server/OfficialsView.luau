--!strict
-- The officials of a court (seated R15 rigs via Rigs, with plain-part fallback): the umpire on a high chair level with the net, the
-- service judge opposite, six line judges on small chairs and the coaches' chairs (a coach sits in the near one).
-- OfficialsView.build(handle) is idempotent per court, so Match.server, MatchSession and BotDemo all get the same
-- officials. say() puts a speech bubble over the umpire; signal() makes a line judge call IN or OUT with their arms.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Officials = require(Shared:WaitForChild("Officials")) :: any
local Venue = require(Shared:WaitForChild("Venue")) :: any
local CourtView = require(script.Parent:WaitForChild("CourtView")) :: any
local Rigs = require(script.Parent:WaitForChild("Rigs")) :: any

local SCALE = Venue.SCALE
local BUBBLE_SECONDS = 2.5
local SIGNAL_SECONDS = 1.5
local UMPIRE_SEAT_M = 1.6 -- the umpire's seat height, level with the net
local JUDGE_SEAT_M = 0.45
local UNIFORM = Color3.fromRGB(70, 80, 100) -- the same neutral uniform for everybody
local SKIN = Color3.fromRGB(222, 184, 150)
local CHAIR = Color3.fromRGB(52, 54, 60)

local OfficialsView = {}

export type Officials = {
	say: (text: string) -> (),
	signal: (judgeIndex: number, call: "in" | "out") -> (),
	-- the line judge nearest to a landing point (court metres) makes the call
	signalNearest: (landing: { x: number, z: number }, call: "in" | "out") -> (),
}

type Arm = { part: Part, side: number }
type Figure = { head: BasePart, arms: { Arm }?, base: CFrame?, joints: any? }

local ARM_LEN = 0.5 * SCALE

-- Local frame of a fallback block figure: faces -Z, right hand +X. Arm poses rotate about the shoulder.
local function armCF(f: Figure, a: Arm, rot: CFrame): CFrame
	local shoulder = (f.base :: CFrame) * CFrame.new(a.side * 0.3 * SCALE, 0.62 * SCALE, 0)
	return shoulder * rot * CFrame.new(0, -ARM_LEN / 2, 0)
end

local function pose(f: Figure, kind: "rest" | "in" | "out")
	if f.joints ~= nil then
		Rigs.poseArms(f.joints, kind)
		return
	end
	local arms = f.arms
	if arms == nil then
		return
	end
	for _, a in arms do
		local rot: CFrame
		if kind == "out" then
			rot = CFrame.Angles(0, 0, a.side * math.pi / 2)
		elseif kind == "in" and a.side == 1 then
			rot = CFrame.Angles(0, 0, 0.17) -- the right arm straight down at the floor
		else
			rot = CFrame.Angles(math.pi / 2.4, 0, 0) -- hands on the lap
		end
		a.part.CFrame = armCF(f, a, rot)
	end
end

-- A seated R15 figure (falling back to blocks if Rigs.createSeated fails) whose seat is `seatY` studs above the floor.
local function figure(folder: Instance, name: string, role: "official" | "coach", x: number, z: number, seatY: number, lookX: number, lookZ: number, seedOffset: number): Figure
	local rig = Rigs.createSeated(folder, name, role, x, z, seatY, lookX, lookZ, seedOffset)
	if rig ~= nil then
		return { head = rig.head, joints = rig.joints }
	end
	local yaw = math.atan2(-(lookX - x), -(lookZ - z))
	local base = CFrame.new(x, seatY, z) * CFrame.Angles(0, yaw, 0)
	local function block(n: string, size: Vector3, offset: Vector3, color: Color3): Part
		return CourtView.part(folder, name .. n, size * SCALE, base * CFrame.new(offset * SCALE), color)
	end
	block("Legs", Vector3.new(0.4, 0.15, 0.5), Vector3.new(0, 0.075, -0.25), UNIFORM)
	block("Torso", Vector3.new(0.45, 0.6, 0.25), Vector3.new(0, 0.45, 0), UNIFORM)
	local head = block("Head", Vector3.new(0.24, 0.24, 0.24), Vector3.new(0, 0.9, 0), SKIN)
	head.Shape = Enum.PartType.Ball
	local arms: { Arm } = {}
	for _, side in { -1, 1 } do
		local p = CourtView.part(folder, name .. "Arm", Vector3.new(0.12 * SCALE, ARM_LEN, 0.12 * SCALE), CFrame.new(), SKIN)
		table.insert(arms, { part = p, side = side })
	end
	local f: Figure = { head = head, arms = arms, base = base }
	pose(f, "rest")
	return f
end

-- a chair with its seat top `seatY` studs high, its back away from the court centre
local function chair(folder: Instance, name: string, x: number, z: number, seatY: number, lookX: number, lookZ: number)
	local yaw = math.atan2(x - lookX, z - lookZ) -- faces the court centre
	local base = CFrame.new(x, 0, z) * CFrame.Angles(0, yaw, 0)
	local w = 0.5 * SCALE
	local function p(n: string, size: Vector3, cf: CFrame)
		CourtView.part(folder, name .. n, size, base * cf, CHAIR)
	end
	p("Seat", Vector3.new(w, 0.1 * SCALE, w), CFrame.new(0, seatY - 0.05 * SCALE, 0))
	p("Back", Vector3.new(w, 0.5 * SCALE, 0.06 * SCALE), CFrame.new(0, seatY + 0.25 * SCALE, w / 2))
	local legW = 0.05 * SCALE
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			local h = seatY - 0.1 * SCALE
			p("Leg", Vector3.new(legW, h, legW), CFrame.new(sx * (w / 2 - legW), h / 2, sz * (w / 2 - legW)))
		end
	end
end

local built: { [number]: Officials } = {}

function OfficialsView.build(court: any): Officials
	local existing = built[court.court.id]
	if existing then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "Officials"
	folder.Parent = court.folder
	local spots = Venue.SPOTS_M
	local function world(spot: { x: number, z: number }): (number, number)
		local p = Venue.at(court.court, spot)
		return p.x, p.z
	end
	local cx, cz = court.court.x, court.court.z
	local courtSeed = court.court.id * 13
	local function seat(name: string, role: "official" | "coach", spot: { x: number, z: number }, seatM: number, withFigure: boolean, idx: number): Figure?
		local x, z = world(spot)
		chair(folder, name .. "Chair", x, z, seatM * SCALE, cx, cz)
		return if withFigure then figure(folder, name, role, x, z, seatM * SCALE, cx, cz, courtSeed + idx) else nil
	end

	local umpire = seat("Umpire", "official", spots.umpireChair, UMPIRE_SEAT_M, true, 1) :: Figure
	seat("ServiceJudge", "official", spots.serviceJudge, JUDGE_SEAT_M, true, 2)
	seat("CoachNear", "coach", spots.coachNear, JUDGE_SEAT_M, true, 3)
	seat("CoachFar", "coach", spots.coachFar, JUDGE_SEAT_M, false, 4)
	local judges: { Figure } = {}
	for i, spot in spots.lineJudges do
		table.insert(judges, seat(`LineJudge{i}`, "official", spot, JUDGE_SEAT_M, true, 4 + i) :: Figure)
	end

	local bubble = Instance.new("BillboardGui")
	bubble.Size = UDim2.fromOffset(260, 44)
	bubble.StudsOffset = Vector3.new(0, 2.2, 0)
	bubble.AlwaysOnTop = false -- hidden behind walls and people; the match HUD shows the words as a subtitle
	bubble.MaxDistance = 40 -- only near this court, so four umpires never fill the view
	bubble.Enabled = false
	bubble.Adornee = umpire.head
	bubble.Parent = umpire.head
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = Color3.new(0, 0, 0)
	label.BackgroundTransparency = 0.35
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.Parent = bubble
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = label

	local bubbleToken = 0
	local tokens: { number } = {}
	local officials: Officials
	officials = {
		say = function(text: string)
			bubbleToken += 1
			local mine = bubbleToken
			label.Text = text
			bubble.Enabled = true
			task.delay(BUBBLE_SECONDS, function()
				if bubbleToken == mine then
					bubble.Enabled = false
				end
			end)
		end,
		signal = function(index: number, call: "in" | "out")
			local f = judges[index]
			if f == nil then
				return
			end
			tokens[index] = (tokens[index] or 0) + 1
			local mine = tokens[index]
			pose(f, call)
			task.delay(SIGNAL_SECONDS, function()
				if tokens[index] == mine then
					pose(f, "rest")
				end
			end)
		end,
		signalNearest = function(landing: { x: number, z: number }, call: "in" | "out")
			local best, bestD = 1, math.huge
			for i, spot in spots.lineJudges do
				local d = (spot.x - landing.x) ^ 2 + (spot.z - landing.z) ^ 2
				if d < bestD then
					best, bestD = i, d
				end
			end
			officials.signal(best, call)
		end,
	}
	built[court.court.id] = officials
	return officials
end

-- The line call a finished rally needs, if it ended on the floor: where the shuttle landed (court metres), what really
-- happened, the context the line judges judge it in, who hit it last. nil for a net, a fault or a timeout.
export type FloorCall = {
	at: { x: number, y: number, z: number },
	truth: "in" | "out",
	ctx: { doubles: boolean, side: string, serve: boolean, court: string },
	hitter: string,
}

function OfficialsView.floorCall(r: any): FloorCall?
	local res = r.result
	if res == nil or r.lastHitter == nil then
		return nil
	end
	if res.reason ~= "in" and res.reason ~= "out" and res.reason ~= "serve-fault" then
		return nil
	end
	local hitter: string = r.lastHitter
	return {
		at = { x = r.shuttle.pos.x, y = 0, z = r.shuttle.pos.z },
		truth = if res.reason == "in" then "in" else "out",
		ctx = { doubles = r.doubles, side = if hitter == "near" then "far" else "near", serve = r.stage == "serveFlight", court = r.court },
		hitter = hitter,
	}
end

-- What the umpire says for a point (Officials.calls), with "near"/"far" turned into the players' names; an "Out" call
-- from the line judge comes first.
function OfficialsView.umpireWords(before: any, after: any, winner: string, reason: string, call: string?, names: { near: string, far: string }): string
	local lines: { string } = Officials.calls(before, after, { winner = winner, reason = reason })
	if call == "out" then
		table.insert(lines, 1, "Out")
	end
	local text = table.concat(lines, ". ")
	return (string.gsub(text, "%a+", names)) -- a word that is not a key stays
end

return OfficialsView
