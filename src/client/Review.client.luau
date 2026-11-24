--!strict
-- Video review of a challenged line call: for 3 s the camera looks straight down at where the shuttle landed, a ring
-- marks the spot, the nearest painted line lights up, and the distance and the verdict are shown. Then the match
-- camera (MatchCamera, which keeps running underneath) is back. The server waits the same 3 s before it rules.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Protocol = require(Shared:WaitForChild("MatchProtocol")) :: any
local Venue = require(Shared:WaitForChild("Venue")) :: any
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local reviewRemote = remotes:WaitForChild(Protocol.REMOTES.review) :: RemoteEvent
local endedRemote = remotes:WaitForChild(Protocol.REMOTES.ended) :: RemoteEvent

local SECONDS = 3
local VERDICT_AFTER = 1.5 -- s of "reviewing" before the verdict shows
local HEIGHT = 7 -- studs above the landing point
local FOV = 50
local STEP_NAME = "MatchReview"
local IN_COLOR, OUT_COLOR = Color3.fromRGB(80, 220, 120), Color3.fromRGB(240, 80, 80)

local cleanup: (() -> ())? = nil

-- the painted line (a part named "Line" in the court's folder) closest to a point, in the xz plane
local function nearestLine(folder: Instance, p: Vector3): BasePart?
	local best: BasePart? = nil
	local bestD = math.huge
	for _, d in folder:GetChildren() do
		if d.Name == "Line" and d:IsA("BasePart") then
			local lp = d.CFrame:PointToObjectSpace(p)
			local dx = math.max(math.abs(lp.X) - d.Size.X / 2, 0)
			local dz = math.max(math.abs(lp.Z) - d.Size.Z / 2, 0)
			local dist = dx * dx + dz * dz
			if dist < bestD then
				best, bestD = d, dist
			end
		end
	end
	return best
end

local function run(msg: any)
	if type(msg) ~= "table" or type(msg.review) ~= "table" or type(msg.court) ~= "number" then
		return
	end
	local rv = msg.review
	local court = Venue.court(msg.court)
	local camera = workspace.CurrentCamera
	if court == nil or camera == nil or type(rv.landing) ~= "table" then
		return
	end
	if cleanup ~= nil then
		cleanup()
	end
	local landing = Vector3.new(court.x + rv.landing.x * Venue.SCALE, 0.12, court.z + rv.landing.z * Venue.SCALE)
	local verdictColor = if rv.verdict == "IN" then IN_COLOR else OUT_COLOR

	-- marker ring on the floor: a transparent part with a circle outline on its top face
	local ring = Instance.new("Part")
	ring.Name = "ReviewRing"
	ring.Anchored, ring.CanCollide, ring.CanQuery, ring.CanTouch = true, false, false, false
	ring.Transparency = 1
	ring.Size = Vector3.new(1.4, 0.05, 1.4)
	ring.Position = landing
	local sg = Instance.new("SurfaceGui")
	sg.Face = Enum.NormalId.Top
	sg.AlwaysOnTop = true
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.Parent = ring
	local circle = Instance.new("Frame")
	circle.Size = UDim2.fromScale(1, 1)
	circle.BackgroundTransparency = 1
	circle.Parent = sg
	local round = Instance.new("UICorner")
	round.CornerRadius = UDim.new(1, 0)
	round.Parent = circle
	local stroke = Instance.new("UIStroke")
	stroke.Color, stroke.Thickness = Color3.fromRGB(255, 220, 60), 4
	stroke.Parent = circle
	ring.Parent = workspace

	local courts = workspace:FindFirstChild("Courts")
	local folder = courts and courts:FindFirstChild(court.name)
	local line = if folder then nearestLine(folder, landing) else nil
	local lineColor: Color3?, lineMaterial: Enum.Material? = nil, nil
	if line ~= nil then
		lineColor, lineMaterial = line.Color, line.Material
		line.Color, line.Material = Color3.fromRGB(255, 220, 60), Enum.Material.Neon
	end

	-- overlay
	local gui = Instance.new("ScreenGui")
	gui.Name = "MatchReviewGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 8
	gui.Parent = player:WaitForChild("PlayerGui")
	local function label(pos: UDim2, size: UDim2, txt: string, textSize: number, color: Color3): TextLabel
		local l = Instance.new("TextLabel")
		l.AnchorPoint = Vector2.new(0.5, 0)
		l.Position, l.Size = pos, size
		l.BackgroundTransparency = 1
		l.Font, l.TextSize, l.TextColor3, l.Text = Enum.Font.GothamBold, textSize, color, txt
		l.TextStrokeTransparency = 0.3
		l.Parent = gui
		return l
	end
	label(UDim2.fromScale(0.5, 0.05), UDim2.fromOffset(300, 30), "VIDEO REVIEW", 22, Color3.new(1, 1, 1))
	local what = label(UDim2.fromScale(0.5, 0.05), UDim2.fromOffset(400, 22), "", 16, Color3.fromRGB(255, 220, 60))
	what.Position = UDim2.new(0.5, 0, 0.05, 34)
	what.Text = `{rv.line}: {rv.distanceMm} mm`
	local verdict = label(UDim2.fromScale(0.5, 0.7), UDim2.fromOffset(300, 90), rv.verdict, 80, verdictColor)
	verdict.Visible = false

	-- the camera: straight down, screen "up" is toward the far end; MatchCamera also sets it every frame, so this runs
	-- last and again whenever something else changes the CFrame
	local savedFov = camera.FieldOfView
	local applying = false
	local function apply()
		if applying then
			return
		end
		applying = true
		camera.FieldOfView = FOV
		camera.CFrame = CFrame.lookAt(landing + Vector3.new(0, HEIGHT, 0), landing, Vector3.new(0, 0, -1))
		applying = false
	end
	local changed = camera:GetPropertyChangedSignal("CFrame"):Connect(apply)
	RunService:BindToRenderStep(STEP_NAME, Enum.RenderPriority.Last.Value, apply)
	apply()

	local done = false
	local function finish()
		if done then
			return
		end
		done = true
		cleanup = nil
		changed:Disconnect()
		RunService:UnbindFromRenderStep(STEP_NAME)
		if camera.FieldOfView == FOV then -- the match may have ended (and restored the camera) during the review
			camera.FieldOfView = savedFov
		end
		ring:Destroy()
		gui:Destroy()
		if line ~= nil and line.Parent ~= nil and lineColor ~= nil and lineMaterial ~= nil then
			line.Color, line.Material = lineColor, lineMaterial
		end
	end
	cleanup = finish
	task.delay(VERDICT_AFTER, function()
		if not done then
			verdict.Visible = true
		end
	end)
	task.delay(SECONDS, finish)
end

reviewRemote.OnClientEvent:Connect(run)
endedRemote.OnClientEvent:Connect(function()
	if cleanup ~= nil then
		cleanup()
	end
end)
