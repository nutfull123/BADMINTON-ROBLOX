--!strict
-- Smooth client-side rendering of court shuttles, bot actors, and human players from server snapshots.
-- Listens to ReplicatedStorage.Remotes[Snapshot.REMOTE] (UnreliableRemoteEvent), buffers per court,
-- and renders on RenderStepped at a 100 ms delay with bounded extrapolation via shared/Interp.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Interp = require(Shared:WaitForChild("Interp")) :: any
local Snapshot = require(Shared:WaitForChild("Snapshot")) :: any
local Venue = require(Shared:WaitForChild("Venue")) :: any

local SCALE: number = Venue.SCALE
local BOT_HALF_HEIGHT = 0.875 * SCALE

-- Cached sets of tagged parts (zero per-frame allocations; attributes are read directly so AddTag order never matters).
local shuttles: { [BasePart]: true } = {}
local actors: { [BasePart]: true } = {}

local function trackTag(tag: string, set: { [BasePart]: true })
	for _, inst in CollectionService:GetTagged(tag) do
		if inst:IsA("BasePart") then
			set[inst] = true
		end
	end
	CollectionService:GetInstanceAddedSignal(tag):Connect(function(inst: Instance)
		if inst:IsA("BasePart") then
			set[inst] = true
		end
	end)
	CollectionService:GetInstanceRemovedSignal(tag):Connect(function(inst: Instance)
		if inst:IsA("BasePart") then
			set[inst] = nil
		end
	end)
end

trackTag(Snapshot.TAG_SHUTTLE, shuttles)
trackTag(Snapshot.TAG_ACTOR, actors)

local buffers: { [number]: any } = {}

local function v3(court: any, x: number, y: number, z: number): Vector3
	return Vector3.new(court.x + x * SCALE, y * SCALE, court.z + z * SCALE)
end

local function applyPose(court: any, pose: any)
	local courtId: number = pose.court

	-- 1. Shuttle part tagged Snapshot.TAG_SHUTTLE for this court
	if pose.shuttleVisible then
		local shuttlePos = v3(court, pose.sx, pose.sy, pose.sz)
		for part in shuttles do
			if part.Parent ~= nil and part:GetAttribute("Court") == courtId then
				part.CFrame = CFrame.new(shuttlePos) * part.CFrame.Rotation -- keep the mesh upright (set by CourtView)
			end
		end
	end

	-- 2. Bot actor parts tagged Snapshot.TAG_ACTOR by Court / Index / Kind
	for part in actors do
		if part.Parent ~= nil and part:GetAttribute("Court") == courtId then
			local idx = part:GetAttribute("Index")
			local kind = part:GetAttribute("Kind")
			if type(idx) == "number" then
				local p = pose.players[idx]
				if p ~= nil then
					if kind == "body" then
						local yaw = Interp.yawFor(p.z, p.facing)
						part.CFrame = CFrame.new(v3(court, p.x, p.y, p.z) + Vector3.new(0, BOT_HALF_HEIGHT, 0))
							* CFrame.Angles(0, yaw, 0)
					elseif kind == "racket" then
						part.CFrame = CFrame.new(v3(court, p.rx, p.ry, p.rz))
					end
				end
			end
		end
	end

	-- 3. Human players' HumanoidRootPart for any non-zero UserId in the snapshot
	for _, p in pose.players do
		if p.userId ~= 0 then
			local plr = Players:GetPlayerByUserId(p.userId)
			local char = if plr ~= nil then plr.Character else nil
			local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
			local hrp = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
			if hrp ~= nil and hrp:IsA("BasePart") and hum ~= nil and hum.Health > 0 then
				local hipHeight = hum.HipHeight + hrp.Size.Y / 2
				local yaw = Interp.yawFor(p.z, p.facing)
				hrp.CFrame = CFrame.new(v3(court, p.x, p.y, p.z) + Vector3.new(0, hipHeight, 0))
					* CFrame.Angles(0, yaw, 0)
			end
		end
	end
end

RunService.RenderStepped:Connect(function()
	local serverNow = workspace:GetServerTimeNow()
	local arrivalNow = os.clock()
	for courtId, buf in buffers do
		local pose = Interp.sample(buf, serverNow, arrivalNow)
		if pose ~= nil then
			local court = Venue.court(courtId)
			if court ~= nil then
				applyPose(court, pose)
			end
		end
	end
end)

-- Wait asynchronously for Remotes[Snapshot.REMOTE] (server may create it later or in another task).
task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local remote = remotes:WaitForChild(Snapshot.REMOTE)
	if not remote:IsA("UnreliableRemoteEvent") then
		return
	end
	remote.OnClientEvent:Connect(function(payload: any)
		local snap = Snapshot.decode(payload)
		if snap == nil then
			return
		end
		local buf = buffers[snap.court]
		if buf == nil then
			buf = Interp.newBuffer()
			buffers[snap.court] = buf
		end
		Interp.push(buf, snap, os.clock())
	end)
end)
