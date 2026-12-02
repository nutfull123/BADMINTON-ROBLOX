--!strict
-- Match camera, two aim modes (ControlState). 'shoulder': over the player's shoulder, turned by the mouse (the look
-- MatchInput updates), the racket follows the screen centre. 'cursor' (and touch-only devices): fixed height, behind
-- and above the player's baseline, looking over the net, following the player sideways; the racket follows the
-- mouse cursor. Every frame it publishes the aim ray (ControlState.aimOrigin/aimDir, sim metres) MatchInput aims
-- the racket with. The default camera comes back when the match ends. Court: net on the plane z = 0 of the court's
-- own origin (Venue.court(view.court), the court centre in the world), the near end at +z, so the near player looks
-- toward -z and the far player toward +z.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Protocol = require(Shared:WaitForChild("MatchProtocol")) :: any
local Venue = require(Shared:WaitForChild("Venue")) :: any
local Tuning = require(Shared:WaitForChild("Tuning")) :: any
local ShoulderCam = require(Shared:WaitForChild("ShoulderCam")) :: any
local ControlState = require(script.Parent:WaitForChild("ControlState")) :: any
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local stateRemote = remotes:WaitForChild(Protocol.REMOTES.state) :: RemoteEvent
local endedRemote = remotes:WaitForChild(Protocol.REMOTES.ended) :: RemoteEvent

local HEIGHT = 17 -- studs above the floor, fixed
local BEHIND = 11 -- studs behind the player
local MIN_Z, MAX_Z = 18, 34 -- the camera stays near the baseline however deep the player stands
local LOOK_Z = 9 -- aim point on the opponent's half
local FOV = 62
local SHOULDER_FOV = 70
local FEET_RATE = 14 -- shoulder camera: how fast it follows the feet (per second)
local SCALE: number = Venue.SCALE
local X_RATE, Z_RATE = 5, 1.5 -- smoothing speeds per second: sideways follow, depth follow

local active = false
local matchId = ""
local endedId = ""
local sign = 1 -- +1 near side (camera at +z), -1 far side
local originX, originZ = 0, 0 -- centre of this match's court, in studs
local camX, camZ = 0, MAX_Z
local conn: RBXScriptConnection? = nil
local saved: { type: Enum.CameraType, subject: Instance?, fov: number }? = nil
local bodyHeight = 1.75 -- m, from MatchView.you.stats
local feet: Vector3? = nil -- smoothed, sim metres

local function playerPosition(): Vector3?
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root.Position else nil
end

-- the player's feet in sim metres (court-relative), from the replicated character
local function feetNow(): Vector3?
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if root == nil or not root:IsA("BasePart") or hum == nil then
		return nil
	end
	local p = root.Position
	local y = p.Y - hum.HipHeight - root.Size.Y / 2
	return Vector3.new((p.X - originX) / SCALE, math.max(0, y / SCALE), (p.Z - originZ) / SCALE)
end

local function toSim(world: Vector3): Vector3
	return Vector3.new((world.X - originX) / SCALE, world.Y / SCALE, (world.Z - originZ) / SCALE)
end

-- In the shoulder view your own body sits right under the crosshair: draw it see-through on this client only.
local SEE_THROUGH = 0.6
local function seeThrough(amount: number)
	local char = player.Character
	if char == nil then
		return
	end
	for _, d in char:GetDescendants() do
		if d:IsA("BasePart") then
			d.LocalTransparencyModifier = amount
		end
	end
end

local function shoulderPlace(camera: Camera, dt: number?)
	seeThrough(SEE_THROUGH)
	local now = feetNow()
	if now ~= nil then
		feet = if feet == nil or dt == nil then now else feet:Lerp(now, 1 - math.exp(-FEET_RATE * dt))
	end
	if feet == nil then
		return
	end
	local look = ControlState.look
	local f = ShoulderCam.framing({ x = feet.X, y = feet.Y, z = feet.Z }, bodyHeight, look.yaw, look.pitch, sign)
	local eye = Vector3.new(originX + f.pos.x * SCALE, f.pos.y * SCALE, originZ + f.pos.z * SCALE)
	local dir = Vector3.new(f.dir.x, f.dir.y, f.dir.z)
	camera.FieldOfView = SHOULDER_FOV
	camera.CFrame = CFrame.lookAt(eye, eye + dir)
	ControlState.aimOrigin, ControlState.aimDir = Vector3.new(f.pos.x, f.pos.y, f.pos.z), dir
end

local function place(dt: number?, snap: boolean)
	local camera = workspace.CurrentCamera
	if camera == nil then
		return
	end
	ControlState.feet = feetNow() -- MatchInput aims the racket from here
	if ControlState.mode == "shoulder" and ControlState.aims() then
		shoulderPlace(camera, if snap then nil else dt)
		return
	end
	camera.FieldOfView = FOV
	seeThrough(0)
	local pos = playerPosition()
	if pos ~= nil then
		local targetZ = math.clamp(math.abs(pos.Z - originZ) + BEHIND, MIN_Z, MAX_Z)
		if snap or dt == nil then
			camX, camZ = pos.X - originX, targetZ
		else
			camX += (pos.X - originX - camX) * (1 - math.exp(-X_RATE * dt))
			camZ += (targetZ - camZ) * (1 - math.exp(-Z_RATE * dt))
		end
	end
	local origin = Vector3.new(originX, 0, originZ)
	local eye = origin + Vector3.new(camX, HEIGHT, sign * camZ)
	camera.CFrame = CFrame.lookAt(eye, origin + Vector3.new(camX * 0.6, 0, -sign * LOOK_Z))
	if ControlState.aims() then -- cursor mode: the ray through the mouse cursor
		local m = UserInputService:GetMouseLocation()
		local ray = camera:ViewportPointToRay(m.X, m.Y)
		ControlState.aimOrigin, ControlState.aimDir = toSim(ray.Origin), ray.Direction.Unit
	end
end

local function stop()
	if not active then
		return
	end
	active = false
	ControlState.aimOrigin, ControlState.aimDir, ControlState.feet, feet = nil, nil, nil, nil
	seeThrough(0)
	if conn ~= nil then
		conn:Disconnect()
		conn = nil
	end
	local camera = workspace.CurrentCamera
	if camera ~= nil and saved ~= nil then
		camera.CameraType = Enum.CameraType.Custom
		camera.FieldOfView = saved.fov
		local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		camera.CameraSubject = humanoid or saved.subject
	end
	saved = nil
end

local function start()
	local camera = workspace.CurrentCamera
	if camera == nil then
		return
	end
	active = true
	saved = { type = camera.CameraType, subject = camera.CameraSubject, fov = camera.FieldOfView }
	camera.CameraType = Enum.CameraType.Scriptable
	camera.FieldOfView = FOV
	place(nil, true)
	conn = RunService.RenderStepped:Connect(function(dt: number)
		place(dt, false)
	end)
end

stateRemote.OnClientEvent:Connect(function(view: any)
	if type(view) ~= "table" or type(view.you) ~= "table" or view.matchId == endedId then
		return
	end
	if view.matchId ~= matchId then
		stop()
		matchId = view.matchId
	end
	sign = if view.you.side == "far" then -1 else 1
	if type(view.you.stats) == "table" then
		local ok, h = pcall(Tuning.heightOf, view.you.stats)
		if ok and type(h) == "number" then
			bodyHeight = h
		end
	end
	local c = if type(view.court) == "number" then Venue.court(view.court) else nil
	originX, originZ = if c then c.x else 0, if c then c.z else 0
	if not active then
		start()
	end
end)

endedRemote.OnClientEvent:Connect(function(result: any)
	endedId = if type(result) == "table" then result.matchId else matchId
	matchId = ""
	stop()
end)
