--!strict
-- The four courts in the workspace (floor, lines, net, posts, number, shuttle, scoreboards), built once at require
-- time and shared by the bot exhibition (BotDemo) and the player's matches (MatchSession). Each court is a folder
-- workspace.Courts.<name>; a handle offsets sim metres to that court's world studs. Metres -> studs with SCALE, so a
-- default R15 avatar (about 5.2 studs tall) stands as a 1.75 m player on a real-size court. The dome floor is y = 0.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Snapshot = require(Shared:WaitForChild("Snapshot")) :: any
local Physics = require(Shared:WaitForChild("Physics")) :: any
local Venue = require(Shared:WaitForChild("Venue")) :: any
local MeshAssets = require(script.Parent:WaitForChild("MeshAssets")) :: any
local MeshCache = require(script.Parent:WaitForChild("MeshCache")) :: any
local Rigs = require(script.Parent:WaitForChild("Rigs")) :: any

local SCALE = Venue.SCALE
local COURT = Physics.COURT
local SHUTTLE_LEN = 0.18 * SCALE -- high-visibility badminton shuttlecock length at Venue.SCALE

local CourtView = {}
CourtView.SCALE = SCALE

-- What a scoreboard shows: nil = the court is free. names/score/games are keyed by sim side.
export type Board = {
	names: { near: string, far: string },
	score: { near: number, far: number },
	games: { near: number, far: number },
	server: string?,
}

export type Court = { id: number, name: string, x: number, z: number } -- Venue.Court

export type Handle = {
	court: Court,
	folder: Folder, -- workspace.Courts.<name>; its InUse attribute is set while a match runs
	shuttle: BasePart,
	padPosition: Vector3,
	exitCFrame: CFrame,
	v3: (p: { x: number, y: number, z: number }) -> Vector3,
	setBoard: (b: Board?) -> (),
}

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

local BOARD_BG, BOARD_TEXT, BOARD_DIM, BOARD_DOT = Color3.fromRGB(16, 20, 28), Color3.new(1, 1, 1), Color3.fromRGB(150, 158, 175), Color3.fromRGB(255, 176, 46)

local function label(parent: Instance, pos: UDim2, size: UDim2, align: Enum.TextXAlignment, color: Color3): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Position, l.Size = pos, size
	l.Font = Enum.Font.GothamBold
	l.TextScaled = true
	l.TextXAlignment = align
	l.TextColor3 = color
	l.Text = ""
	l.Parent = parent
	return l
end

type Row = { name: TextLabel, games: TextLabel, score: TextLabel, dot: TextLabel }

-- One face of a scoreboard: two rows (serve dot, name, games, score).
local function boardFace(board: Part, face: Enum.NormalId): { Row }
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(400, 160)
	gui.LightInfluence = 0
	gui.Parent = board
	local rows: { Row } = {}
	for i = 0, 1 do
		local y = 0.04 + i * 0.48
		table.insert(rows, {
			dot = label(gui, UDim2.fromScale(0.02, y), UDim2.fromScale(0.07, 0.44), Enum.TextXAlignment.Center, BOARD_DOT),
			name = label(gui, UDim2.fromScale(0.1, y), UDim2.fromScale(0.5, 0.44), Enum.TextXAlignment.Left, BOARD_TEXT),
			games = label(gui, UDim2.fromScale(0.6, y), UDim2.fromScale(0.14, 0.44), Enum.TextXAlignment.Center, BOARD_DIM),
			score = label(gui, UDim2.fromScale(0.76, y), UDim2.fromScale(0.22, 0.44), Enum.TextXAlignment.Right, BOARD_TEXT),
		})
	end
	return rows
end

local function buildShuttle(folder: Instance): BasePart
	for _, assetId in { MeshAssets.SHUTTLE_HIVIS, MeshAssets.SHUTTLE } do
		local loaded = MeshCache.get(assetId)
		if loaded ~= nil then
			local mesh: MeshPart? = nil
			for _, d in loaded:GetDescendants() do
				if d:IsA("MeshPart") then
					mesh = d
					break
				end
			end
			if mesh ~= nil then
				local raw = mesh.Size
				local maxDim = math.max(raw.X, raw.Y, raw.Z)
				if maxDim > 1e-4 then
					local s = SHUTTLE_LEN / maxDim
					mesh.Size = raw * s
				end
				-- Server updates shuttle.Position only (no velocity CFrame), so keep the shuttle upright (cork down).
				local rot = if raw.X >= raw.Y and raw.X >= raw.Z
					then CFrame.Angles(0, 0, math.pi / 2)
					elseif raw.Z >= raw.Y and raw.Z >= raw.X then CFrame.Angles(-math.pi / 2, 0, 0)
					else CFrame.new()
				mesh.Name = "Shuttle"
				mesh.Anchored = true
				mesh.CanCollide = false
				mesh.CanQuery = false
				mesh.Massless = true
				mesh.CFrame = rot
				mesh.Parent = folder
				loaded:Destroy()
				return mesh
			end
			loaded:Destroy()
		end
	end
	local fallback = part(folder, "Shuttle", Vector3.new(0.55, 0.55, 0.55), CFrame.new(), Color3.new(1, 1, 1), Enum.Material.Neon)
	fallback.Shape = Enum.PartType.Ball
	return fallback
end

-- Net on z = 0 of the court; everything else is in sim metres scaled by SCALE and moved by the court's x/z.
function CourtView.build(court: Court): Handle
	local courts = workspace:FindFirstChild("Courts")
	if courts == nil then
		courts = Instance.new("Folder")
		courts.Name = "Courts"
		courts.Parent = workspace
	end
	local folder = Instance.new("Folder")
	folder.Name = court.name
	folder.Parent = courts

	local cx, cz = court.x, court.z
	local function v3(p: { x: number, y: number, z: number }): Vector3
		return Vector3.new(cx + p.x * SCALE, p.y * SCALE, cz + p.z * SCALE)
	end
	local function at(x: number, y: number, z: number): CFrame -- x and z in metres across/along the court, y in studs
		return CFrame.new(cx + x * SCALE, y, cz + z * SCALE)
	end

	-- floor with its run-off, and lines (line width 9 cm); the floor top is 0.1 studs, the dome floor is at y = 0
	local L, W = COURT.halfLength, COURT.halfWidthDoubles
	local fl = Venue.COURT_FLOOR_M
	part(folder, "Floor", Vector3.new(fl.halfX * 2 * SCALE, 0.1, fl.halfZ * 2 * SCALE), at(0, 0.05, 0), Color3.fromRGB(46, 120, 84))
	local white = Color3.new(1, 1, 1)
	local lw = 0.09 * SCALE
	local function lineX(z: number, halfW: number)
		part(folder, "Line", Vector3.new(halfW * 2 * SCALE, 0.05, lw), at(0, 0.12, z), white)
	end
	local function lineZ(x: number, z0: number, z1: number)
		part(folder, "Line", Vector3.new(lw, 0.05, math.abs(z1 - z0) * SCALE), at(x, 0.12, (z0 + z1) / 2), white)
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

	-- the court number painted on the run-off behind each baseline (the far one turned to read from the other end)
	for i, z in { L + 1.4, -(L + 1.4) } do
		local n = part(folder, "CourtNumber", Vector3.new(1.6 * SCALE, 0.05, 1.6 * SCALE), at(0, 0.11, z) * CFrame.Angles(0, if i == 1 then 0 else math.pi, 0), Color3.fromRGB(46, 120, 84))
		n.Transparency = 1 -- only the painted number shows
		local gui = Instance.new("SurfaceGui")
		gui.Face = Enum.NormalId.Top
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.LightInfluence = 0
		gui.Parent = n
		local t = label(gui, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), Enum.TextXAlignment.Center, white)
		t.Text = tostring(court.id)
	end

	-- net: top 1.524 m at the centre, 0.76 m deep band; posts 1.55 m high on the doubles sidelines (BWF Laws 1.4-1.10)
	local netDepth = 0.76
	local net = part(
		folder,
		"Net",
		Vector3.new(W * 2 * SCALE, netDepth * SCALE, 0.05),
		at(0, (COURT.netHeightCentre - netDepth / 2) * SCALE, 0),
		Color3.fromRGB(30, 30, 30),
		Enum.Material.Fabric
	)
	net.Transparency = 0.35
	part(folder, "NetTape", Vector3.new(W * 2 * SCALE, 0.075 * SCALE, 0.08), at(0, (COURT.netHeightCentre - 0.0375) * SCALE, 0), white)
	for _, x in { W, -W } do
		part(folder, "Post", Vector3.new(0.05, COURT.netHeightPost, 0.05) * SCALE, at(x, COURT.netHeightPost / 2 * SCALE, 0), Color3.fromRGB(200, 200, 200), Enum.Material.Metal)
	end

	-- Two small scoreboards on the stand rails behind the ends (Venue.SCOREBOARD_M), readable from both sides.
	local faces: { { Row } } = {}
	local sb = Venue.SCOREBOARD_M
	for _, spot in { Venue.SPOTS_M.scoreboardNear, Venue.SPOTS_M.scoreboardFar } do
		local h = sb.h * SCALE
		local b = part(folder, "Scoreboard", Vector3.new(sb.w * SCALE, h, 0.1 * SCALE), at(spot.x, sb.base * SCALE + h / 2, spot.z), BOARD_BG)
		b.CanCollide = false
		table.insert(faces, boardFace(b, Enum.NormalId.Front))
		table.insert(faces, boardFace(b, Enum.NormalId.Back))
	end
	local function setBoard(b: Board?)
		for _, rows in faces do
			for i, side in { "near", "far" } :: { string } do
				local row = rows[i]
				if b == nil then
					row.name.Text = if i == 1 then court.name else "Free"
					row.games.Text, row.score.Text, row.dot.Text = "", "", ""
				else
					row.name.Text = (b.names :: any)[side]
					row.games.Text = tostring((b.games :: any)[side])
					row.score.Text = tostring((b.score :: any)[side])
					row.dot.Text = if b.server == side then "●" else ""
				end
			end
		end
	end
	setBoard(nil)

	local shuttle = buildShuttle(folder)
	shuttle:SetAttribute("Court", court.id) -- the client renderer draws this shuttle from snapshots
	CollectionService:AddTag(shuttle, Snapshot.TAG_SHUTTLE)
	local trail = Instance.new("Trail")
	local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
	a0.Position, a1.Position = Vector3.new(0, 0.22, 0), Vector3.new(0, -0.22, 0)
	a0.Parent, a1.Parent = shuttle, shuttle
	trail.Attachment0, trail.Attachment1, trail.Lifetime = a0, a1, 0.4
	trail.Parent = shuttle

	local pad = Venue.SPOTS_M.playPad
	return {
		court = court,
		folder = folder,
		shuttle = shuttle,
		-- the "Play vs Bot" pad (Match.server) and where a player is put after a match
		padPosition = at(pad.x, 0.2, pad.z).Position, -- a 0.2-stud pad resting on the floor
		exitCFrame = at(pad.x + 1.2, 6, pad.z), -- beside the pad on the court side, clear of the judges
		v3 = v3,
		setBoard = setBoard,
	}
end

-- every court of Venue.COURTS, by court id
local handles: { [number]: Handle } = {}
for _, c in Venue.COURTS do
	handles[c.id] = CourtView.build(c)
end
CourtView.handles = handles

export type Actor = {
	body: Part,
	racket: Part,
	model: Model?,
	walkTrack: AnimationTrack?,
}

local WALK_SPEED_STUDS = 16 -- default Humanoid walk speed the R15 walk animation was authored for

-- An R15 bot character (with RacketModel welded to RightHand) and a racket part, falling back to blocks if unavailable.
function CourtView.newActor(parent: Instance, name: string, color: Color3, racketId: string?): Actor
	local rig = Rigs.createBot(parent, name, color, racketId)
	if rig ~= nil then
		-- Invisible proxy part keeps SnapshotSender.tagActor and BotDemo's racket.Color contract intact while the real
		-- RacketModel stays welded to the rig's RightHand.
		local proxy = part(parent, name .. "Racket", Vector3.new(0.2, 0.2, 0.2), CFrame.new(), Color3.fromRGB(240, 220, 60))
		proxy.Transparency = 1
		return {
			body = rig.root,
			racket = proxy,
			model = rig.model,
			walkTrack = rig.walkTrack,
		}
	end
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

function CourtView.drawActor(h: Handle, actor: Actor, p: any)
	actor.body.CFrame = CFrame.new(h.v3(p.pos) + Vector3.new(0, Rigs.BOT_HALF_HEIGHT, 0)) * CFrame.Angles(0, CourtView.yawFor(p.side, p.facing), 0)
	if actor.model == nil then
		actor.racket.CFrame = CFrame.new(h.v3(p.racketHead))
	end
	local track = actor.walkTrack
	if track ~= nil and p.vel ~= nil then
		local speed = math.sqrt(p.vel.x * p.vel.x + p.vel.z * p.vel.z) * SCALE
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

return CourtView
