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
local MeshAssets = require(script.Parent:WaitForChild("MeshAssets")) :: any
local MeshCache = require(script.Parent:WaitForChild("MeshCache")) :: any
local RacketModel = require(script.Parent:WaitForChild("RacketModel")) :: any
local Rigs = require(script.Parent:WaitForChild("Rigs")) :: any

local SCALE = Venue.SCALE
local BUBBLE_SECONDS = 2.5
local SIGNAL_SECONDS = 2.2
local UMPIRE_SEAT_M = 1.6 -- the umpire's seat height, level with the net
local JUDGE_SEAT_M = 0.56 -- folding chair seat height proportioned for R15 rigs
local UNIFORM = Color3.fromRGB(70, 80, 100) -- the same neutral uniform for everybody
local SKIN = Color3.fromRGB(222, 184, 150)
local CHAIR = Color3.fromRGB(52, 54, 60)
local CALL_IN_BG = Color3.fromRGB(32, 168, 96)
local CALL_OUT_BG = Color3.fromRGB(220, 64, 72)
local BOX_BASE_COLOR = Color3.fromRGB(36, 42, 52)
local BOX_RIM_COLOR = Color3.fromRGB(46, 54, 66)
local BOX_ACCENT_COLOR = Color3.fromRGB(64, 176, 144)

local OfficialsView = {}

export type SpareSpec = { id: string, custom: any? }

export type Officials = {
	say: (text: string) -> (),
	signal: (judgeIndex: number, call: "in" | "out") -> (),
	-- the line judge nearest to a landing point (court metres) makes the call
	signalNearest: (landing: { x: number, z: number }, call: "in" | "out") -> (),
	setSideBox: (side: "near" | "far", spares: { SpareSpec }) -> (),
}

type Arm = { part: Part, side: number }
type Figure = {
	head: BasePart,
	arms: { Arm }?,
	base: CFrame?,
	joints: any?,
	badge: BillboardGui?,
	badgeLabel: TextLabel?,
}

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

-- Places a 3D mesh prop scaled by `scaleByHeight` (true = Y height, false = max axis) with its bottom at `baseCF.Position.Y`.
local function placePropMesh(parent: Instance, name: string, assetId: number, targetSize: number, baseCF: CFrame, scaleByHeight: boolean): boolean
	local loaded = MeshCache.get(assetId)
	if loaded == nil then
		return false
	end
	local model = Instance.new("Model")
	model.Name = name
	local ok = pcall(function()
		local parts: { BasePart } = {}
		for _, d in loaded:GetDescendants() do
			if d:IsA("BasePart") then
				table.insert(parts, d)
			end
		end
		if #parts == 0 then
			error("no BaseParts")
		end
		local _, rawSize = loaded:GetBoundingBox()
		local denom = if scaleByHeight then rawSize.Y else math.max(rawSize.X, rawSize.Y, rawSize.Z)
		if denom <= 1e-4 then
			error("zero size")
		end
		loaded:ScaleTo(targetSize / denom)
		local boxCF, boxSize = loaded:GetBoundingBox()
		local targetCF = baseCF * CFrame.new(0, boxSize.Y * 0.5, 0)
		local toWorld = targetCF * boxCF:Inverse()
		for _, p in parts do
			p.CFrame = toWorld * p.CFrame
			p.Anchored = true
			p.CanCollide = false
			p.CanQuery = false
			p.Parent = model
		end
	end)
	loaded:Destroy()
	if ok then
		model.Parent = parent
		return true
	end
	model:Destroy()
	return false
end

-- a chair with its seat top `seatY` studs high, its back away from the court centre
local function chair(folder: Instance, name: string, x: number, z: number, seatY: number, lookX: number, lookZ: number)
	local yaw = math.atan2(x - lookX, z - lookZ) -- faces the court centre
	local base = CFrame.new(x, 0, z) * CFrame.Angles(0, yaw, 0)
	local isUmpire = seatY >= 1.0 * SCALE
	local assetId = if isUmpire then MeshAssets.PROPS.umpireChair else MeshAssets.PROPS.courtChair
	local seatFrac = if isUmpire then 0.56 else 0.46
	if placePropMesh(folder, name, assetId, seatY / seatFrac, base, true) then
		return
	end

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

local function attachCallBadge(f: Figure)
	local badge = Instance.new("BillboardGui")
	badge.Name = "CallBadge"
	badge.Size = UDim2.fromOffset(72, 30)
	badge.StudsOffset = Vector3.new(0, 1.9, 0)
	badge.AlwaysOnTop = false
	badge.MaxDistance = 75
	badge.Enabled = false
	badge.Adornee = f.head
	badge.Parent = f.head

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundColor3 = CALL_IN_BG
	lbl.BackgroundTransparency = 0.1
	lbl.TextColor3 = Color3.new(1, 1, 1)
	lbl.Font = Enum.Font.GothamBlack
	lbl.TextScaled = true
	lbl.Text = ""
	lbl.Parent = badge

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = lbl

	f.badge = badge
	f.badgeLabel = lbl
end

type GearBox = {
	populate: (spares: { SpareSpec }) -> (),
}

local function buildGearBox(folder: Instance, name: string, bx: number, bz: number): GearBox
	local boxModel = Instance.new("Model")
	boxModel.Name = name
	boxModel.Parent = folder

	-- Oriented facing +X toward the court
	local base = CFrame.new(bx, 0.1, bz) * CFrame.Angles(0, -math.pi / 2, 0)
	local boxW = 0.72 * SCALE
	local boxD = 0.50 * SCALE
	local baseH = 0.05 * SCALE
	local wallH = 0.24 * SCALE
	local wallT = 0.03 * SCALE

	local function boxPart(partName: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?): Part
		local p = CourtView.part(boxModel, partName, size, base * cf, color, material)
		p.CanQuery = false
		if shape ~= nil then
			p.Shape = shape
		end
		return p
	end

	boxPart("Base", Vector3.new(boxW, baseH, boxD), CFrame.new(0, baseH * 0.5, 0), BOX_BASE_COLOR)
	boxPart("FrontWall", Vector3.new(boxW, wallH, wallT), CFrame.new(0, baseH + wallH * 0.5, -boxD * 0.5 + wallT * 0.5), BOX_RIM_COLOR)
	boxPart("BackWall", Vector3.new(boxW, wallH, wallT), CFrame.new(0, baseH + wallH * 0.5, boxD * 0.5 - wallT * 0.5), BOX_RIM_COLOR)
	boxPart("LeftWall", Vector3.new(wallT, wallH, boxD - wallT * 2), CFrame.new(-boxW * 0.5 + wallT * 0.5, baseH + wallH * 0.5, 0), BOX_RIM_COLOR)
	boxPart("RightWall", Vector3.new(wallT, wallH, boxD - wallT * 2), CFrame.new(boxW * 0.5 - wallT * 0.5, baseH + wallH * 0.5, 0), BOX_RIM_COLOR)
	-- Teal accent trim along the front rim
	boxPart("FrontTrim", Vector3.new(boxW + 0.02, 0.025 * SCALE, 0.015 * SCALE), CFrame.new(0, baseH + wallH - 0.0125 * SCALE, -boxD * 0.5 - 0.005 * SCALE), BOX_ACCENT_COLOR)

	-- Racket bag resting beside the box
	local bagCF = base * CFrame.new(boxW * 0.85, 0, 0.05 * SCALE) * CFrame.Angles(0, math.rad(12), 0)
	if not placePropMesh(boxModel, "RacketBag", MeshAssets.PROPS.racketBag, 0.78 * SCALE, bagCF, false) then
		local bagSize = Vector3.new(0.75 * SCALE, 0.24 * SCALE, 0.28 * SCALE)
		boxPart(
			"RacketBag",
			bagSize,
			CFrame.new(boxW * 0.85, bagSize.Y * 0.5, 0.05 * SCALE) * CFrame.Angles(0, math.rad(12), 0),
			Color3.fromRGB(32, 38, 48),
			Enum.Material.Fabric
		)
	end

	-- Shuttle tube standing inside the left side of the box
	local tubeCF = base * CFrame.new(-boxW * 0.28, baseH, -boxD * 0.14)
	if not placePropMesh(boxModel, "ShuttleTube", MeshAssets.PROPS.shuttleTube, 0.38 * SCALE, tubeCF, true) then
		local tubeH = 0.38 * SCALE
		local tubeD = 0.075 * SCALE
		boxPart(
			"ShuttleTube",
			Vector3.new(tubeH, tubeD, tubeD),
			CFrame.new(-boxW * 0.28, baseH + tubeH * 0.5, -boxD * 0.14) * CFrame.Angles(0, 0, math.pi * 0.5),
			Color3.fromRGB(232, 236, 242),
			Enum.Material.SmoothPlastic,
			Enum.PartType.Cylinder
		)
	end

	local spareFolder = Instance.new("Folder")
	spareFolder.Name = "SpareRackets"
	spareFolder.Parent = boxModel

	local function populate(spares: { SpareSpec })
		spareFolder:ClearAllChildren()
		for i = 1, math.min(2, #spares) do
			local entry = spares[i]
			local offsetX = if i == 1 then 0.04 * SCALE else 0.21 * SCALE
			local cf = base
				* CFrame.new(offsetX, baseH + 0.34 * SCALE, 0.03 * SCALE)
				* CFrame.Angles(math.rad(22), math.rad(8), math.rad(5 * (i - 1)))
			local racket = (RacketModel :: any).build(entry.id, cf, entry.custom)
			racket.Name = `SpareRacket{i}`
			racket.Parent = spareFolder
		end
	end

	populate({ { id = "courtline" }, { id = "courtline" } })
	return { populate = populate }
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
		local f = seat(`LineJudge{i}`, "official", spot, JUDGE_SEAT_M, true, 4 + i) :: Figure
		attachCallBadge(f)
		table.insert(judges, f)
	end

	local nearBoxX, nearBoxZ = world({ x = -4.2, z = 5.6 })
	local farBoxX, farBoxZ = world({ x = -4.2, z = -5.6 })
	local sideBoxes: { [string]: GearBox } = {
		near = buildGearBox(folder, "GearBoxNear", nearBoxX, nearBoxZ),
		far = buildGearBox(folder, "GearBoxFar", farBoxX, farBoxZ),
	}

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
			if f.badge ~= nil and f.badgeLabel ~= nil then
				f.badgeLabel.Text = if call == "in" then "IN" else "OUT"
				f.badgeLabel.BackgroundColor3 = if call == "in" then CALL_IN_BG else CALL_OUT_BG
				f.badge.Enabled = true
			end
			task.delay(SIGNAL_SECONDS, function()
				if tokens[index] == mine then
					pose(f, "rest")
					if f.badge ~= nil then
						f.badge.Enabled = false
					end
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
		setSideBox = function(side: "near" | "far", spares: { SpareSpec })
			local box = sideBoxes[side]
			if box ~= nil then
				box.populate(spares)
			end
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
