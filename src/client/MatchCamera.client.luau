--!strict
-- Match camera (Spec §11, §13): follow camera by default with zoom (wheel, pinch, D-pad), plus a first-person view
-- (full zoom-in or F) that turns smoothly toward the shuttle without mouse look and hides your own body locally.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Protocol = require(Shared:WaitForChild("MatchProtocol")) :: any
local Tuning = require(Shared:WaitForChild("Tuning")) :: any
local Venue = require(Shared:WaitForChild("Venue")) :: any
local ControlState = require(script.Parent:WaitForChild("ControlState")) :: any
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local stateRemote = remotes:WaitForChild(Protocol.REMOTES.state) :: RemoteEvent
local endedRemote = remotes:WaitForChild(Protocol.REMOTES.ended) :: RemoteEvent

local LOOK_Z = 9 -- aim point on the opponent's half in follow cam
local FIRST_PERSON_FOV = 72
local EYE_HEIGHT_FACTOR = 0.92
local FP_TURN_RATE = 10
local FEET_RATE = 14
local SCALE: number = Venue.SCALE
local X_RATE, Z_RATE = 5, 1.5

local active = false
local matchId = ""
local endedId = ""
local sign = 1 -- +1 near side (+z), -1 far side (-z)
local originX, originZ = 0, 0
local camX, camZ = 0, 26
local conn: RBXScriptConnection? = nil
local saved: { type: Enum.CameraType, subject: Instance?, fov: number }? = nil
local bodyHeight = 1.78
local feet: Vector3? = nil
local fpDir: Vector3? = nil

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function playerPosition(): Vector3?
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root.Position else nil
end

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

-- Hides the player's own body locally in first-person (1) and restores it otherwise (0).
local function setBodyHidden(hidden: boolean)
	local char = player.Character
	if char == nil then
		return
	end
	local modifier = if hidden then 1 else 0
	for _, d in char:GetDescendants() do
		if d:IsA("BasePart") then
			d.LocalTransparencyModifier = modifier
		end
	end
end

local function firstPersonPlace(camera: Camera, dt: number?)
	setBodyHidden(true)
	local now = feetNow()
	if now ~= nil then
		feet = if feet == nil or dt == nil then now else feet:Lerp(now, 1 - math.exp(-FEET_RATE * dt))
	end
	if feet == nil then
		return
	end
	local eye = Vector3.new(
		originX + feet.X * SCALE,
		(feet.Y + bodyHeight * EYE_HEIGHT_FACTOR) * SCALE,
		originZ + feet.Z * SCALE
	)
	local target = ControlState.shuttleWorldPos
		or Vector3.new(originX, Tuning.NET_TAPE_HEIGHT * SCALE, originZ - sign * 2 * SCALE)
	local raw = target - eye
	local wantDir = if raw.Magnitude > 1e-3 then raw.Unit else Vector3.new(0, 0, -sign)
	if fpDir == nil or dt == nil then
		fpDir = wantDir
	else
		fpDir = (fpDir :: Vector3):Lerp(wantDir, 1 - math.exp(-FP_TURN_RATE * dt)).Unit
	end
	camera.FieldOfView = FIRST_PERSON_FOV
	camera.CFrame = CFrame.lookAt(eye, eye + (fpDir :: Vector3))
end

local function followPlace(camera: Camera, dt: number?, snap: boolean)
	setBodyHidden(false)
	fpDir = nil
	local z = math.clamp(ControlState.zoom, 0.15, 1)
	local t = (z - 0.15) / 0.85
	local height = lerp(11.5, 24, t)
	local behind = lerp(6.5, 16, t)
	local minZ = lerp(11, 24, t)
	local maxZ = lerp(24, 42, t)
	camera.FieldOfView = lerp(56, 68, t)

	local pos = playerPosition()
	if pos ~= nil then
		local targetZ = math.clamp(math.abs(pos.Z - originZ) + behind, minZ, maxZ)
		if snap or dt == nil then
			camX, camZ = pos.X - originX, targetZ
		else
			camX += (pos.X - originX - camX) * (1 - math.exp(-X_RATE * dt))
			camZ += (targetZ - camZ) * (1 - math.exp(-Z_RATE * dt))
		end
	end
	local origin = Vector3.new(originX, 0, originZ)
	local eye = origin + Vector3.new(camX, height, sign * camZ)
	camera.CFrame = CFrame.lookAt(eye, origin + Vector3.new(camX * 0.6, 0, -sign * LOOK_Z))
end

local function place(dt: number?, snap: boolean)
	local camera = workspace.CurrentCamera
	if camera == nil then
		return
	end
	if ControlState.firstPerson then
		firstPersonPlace(camera, if snap then nil else dt)
	else
		followPlace(camera, dt, snap)
	end
end

local function stop()
	if not active then
		return
	end
	active = false
	feet, fpDir = nil, nil
	setBodyHidden(false)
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
