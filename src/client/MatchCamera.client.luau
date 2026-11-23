--!strict
-- Match camera: fixed height, behind and above the player's baseline, looking over the net, following the player
-- sideways smoothly. The default camera comes back when the match ends. Court: net on the plane z = 0 of the court's
-- own origin (Venue.court(view.court), the court centre in the world), the near end at +z, so the near player looks
-- toward -z and the far player toward +z.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Protocol = require(Shared:WaitForChild("MatchProtocol")) :: any
local Venue = require(Shared:WaitForChild("Venue")) :: any
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local stateRemote = remotes:WaitForChild(Protocol.REMOTES.state) :: RemoteEvent
local endedRemote = remotes:WaitForChild(Protocol.REMOTES.ended) :: RemoteEvent

local HEIGHT = 17 -- studs above the floor, fixed
local BEHIND = 11 -- studs behind the player
local MIN_Z, MAX_Z = 18, 34 -- the camera stays near the baseline however deep the player stands
local LOOK_Z = 9 -- aim point on the opponent's half
local FOV = 62
local X_RATE, Z_RATE = 5, 1.5 -- smoothing speeds per second: sideways follow, depth follow

local active = false
local matchId = ""
local endedId = ""
local sign = 1 -- +1 near side (camera at +z), -1 far side
local originX, originZ = 0, 0 -- centre of this match's court, in studs
local camX, camZ = 0, MAX_Z
local conn: RBXScriptConnection? = nil
local saved: { type: Enum.CameraType, subject: Instance?, fov: number }? = nil

local function playerPosition(): Vector3?
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root.Position else nil
end

local function place(dt: number?, snap: boolean)
	local camera = workspace.CurrentCamera
	if camera == nil then
		return
	end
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
end

local function stop()
	if not active then
		return
	end
	active = false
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
