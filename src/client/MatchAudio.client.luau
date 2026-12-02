--!strict
-- Client-side 3D spatial audio for court impacts, racket swings, footsteps, shoe squeaks, and ambient walking.
-- Decodes ReplicatedStorage.Remotes[Snapshot.REMOTE] directly so audio fires without waiting on Interp delay.
local HapticService = game:GetService("HapticService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Interp = require(Shared:WaitForChild("Interp")) :: any
local Snapshot = require(Shared:WaitForChild("Snapshot")) :: any
local SoundAssets = require(Shared:WaitForChild("SoundAssets")) :: any
local Venue = require(Shared:WaitForChild("Venue")) :: any
local ControlState = require(script.Parent:WaitForChild("ControlState")) :: any

type SoundSpec = {
	id: string,
	volume: number,
	speed: number,
	jitter: number,
	maxDist: number,
}

local SCALE: number = Venue.SCALE
local HIT_KIND = SoundAssets.HIT_KIND
local GRADES = Snapshot.GRADES
local SOUNDS = SoundAssets.SOUNDS

local localPlayer = Players.LocalPlayer
local localUserId = if localPlayer ~= nil then localPlayer.UserId else 0

local function pulsePerfectHaptic()
	if not UserInputService.TouchEnabled then
		return
	end
	local inputType = Enum.UserInputType.Touch
	local motor = Enum.VibrationMotor.Small
	local okSup, supported = pcall(HapticService.IsMotorSupported, HapticService, inputType, motor)
	if not okSup or not supported then
		return
	end
	local ok = pcall(HapticService.SetMotor, HapticService, inputType, motor, 0.55)
	if ok then
		task.delay(0.06, function()
			pcall(HapticService.SetMotor, HapticService, inputType, motor, 0)
		end)
	end
end

local HIT_SOUNDS: { [number]: SoundSpec } = {
	[HIT_KIND.LIGHT] = SOUNDS.hitLight,
	[HIT_KIND.MEDIUM] = SOUNDS.hitMedium,
	[HIT_KIND.SMASH] = SOUNDS.hitSmash,
	[HIT_KIND.NET] = SOUNDS.netHit,
	[HIT_KIND.SNAP] = SOUNDS.stringSnap,
}

local function v3(court: any, x: number, y: number, z: number): Vector3
	return Vector3.new(court.x + x * SCALE, y * SCALE, court.z + z * SCALE)
end

local function playAt(worldPos: Vector3, spec: SoundSpec, pitchMul: number?)
	local cam = workspace.CurrentCamera
	if cam == nil then
		return
	end
	if (cam.CFrame.Position - worldPos).Magnitude > spec.maxDist + 25 then
		return
	end
	local terrain = workspace.Terrain
	if terrain == nil then
		return
	end

	local att = Instance.new("Attachment")
	att.WorldPosition = worldPos
	att.Parent = terrain

	local sound = Instance.new("Sound")
	sound.SoundId = spec.id
	sound.Volume = spec.volume
	local jitter = (math.random() * 2 - 1) * spec.jitter
	sound.PlaybackSpeed = math.max(0.2, spec.speed * (pitchMul or 1) * (1 + jitter))
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMinDistance = 8
	sound.RollOffMaxDistance = spec.maxDist
	sound.Parent = att

	local cleaned = false
	local function cleanup()
		if cleaned then
			return
		end
		cleaned = true
		if att.Parent ~= nil then
			att:Destroy()
		end
	end

	sound.Ended:Once(cleanup)
	task.delay(2, cleanup)
	sound:Play()
end

type PlayerAudioState = {
	lastSwingSeq: number?,
	lastT: number,
	lastPos: { x: number, z: number },
	lastVel: { x: number, z: number },
	distAcc: number,
	lastSqueakAt: number,
}

type PendingHit = {
	playAtT: number,
	courtId: number,
	hitPos: Vector3,
	hitKind: number,
	hitGrade: number,
}

local lastSnapSeq: { [number]: number } = {}
local lastHitSeq: { [number]: number } = {}
local pendingHits: { PendingHit } = {}
local playerStates: { [string]: PlayerAudioState } = {}
local lastLocalInMatchAt = -math.huge

local function fireHitAudio(ev: PendingHit)
	local spec = HIT_SOUNDS[ev.hitKind] or SOUNDS.hitLight
	playAt(ev.hitPos, spec)
	if ev.hitGrade == GRADES.perfect then
		playAt(ev.hitPos, SOUNDS.hitPerfect)
		if ev.courtId == ControlState.courtId then
			pulsePerfectHaptic()
		end
	elseif ev.hitGrade == GRADES.mishit then
		playAt(ev.hitPos, SOUNDS.hitMishit)
	end
	if ev.courtId == ControlState.courtId and ControlState.last ~= nil and (os.clock() - ControlState.last.at) < 0.55 then
		ControlState.last.grade = ev.hitGrade
	end
end

RunService.RenderStepped:Connect(function()
	if #pendingHits == 0 then
		return
	end
	local serverNow = workspace:GetServerTimeNow()
	local i = 1
	while i <= #pendingHits do
		local ev = pendingHits[i]
		if serverNow >= ev.playAtT then
			table.remove(pendingHits, i)
			fireHitAudio(ev)
		else
			i += 1
		end
	end
end)

local function onSnapshot(payload: any)
	local snap = Snapshot.decode(payload)
	if snap == nil then
		return
	end
	local courtId: number = snap.court
	local prevSnapSeq = lastSnapSeq[courtId]
	if prevSnapSeq ~= nil and not Snapshot.newer(snap.seq, prevSnapSeq) then
		return
	end
	lastSnapSeq[courtId] = snap.seq

	local court = Venue.court(courtId)
	if court == nil then
		return
	end

	-- 1. Shuttle impact sound (scheduled at snap.t + Interp.RENDER_DELAY so it aligns with the drawn contact, Spec §16.1)
	local hitSeq = snap.hitSeq
	if type(hitSeq) == "number" then
		local prevHit = lastHitSeq[courtId]
		if prevHit == nil then
			lastHitSeq[courtId] = hitSeq
		elseif hitSeq > 0 and hitSeq ~= prevHit then
			lastHitSeq[courtId] = hitSeq
			local hitPos = v3(court, snap.sx, snap.sy, snap.sz)
			local hitKind = if type(snap.hitKind) == "number" then snap.hitKind else HIT_KIND.LIGHT
			local hitGrade = if type(snap.hitGrade) == "number" then snap.hitGrade else 0
			local ev: PendingHit = {
				playAtT = snap.t + Interp.RENDER_DELAY,
				courtId = courtId,
				hitPos = hitPos,
				hitKind = hitKind,
				hitGrade = hitGrade,
			}
			if workspace:GetServerTimeNow() >= ev.playAtT then
				fireHitAudio(ev)
			else
				table.insert(pendingHits, ev)
			end
		end
	end

	-- 2. Per-player swing whooshes, footsteps, and shoe squeaks
	local now = os.clock()
	for idx, p in snap.players do
		if p.userId ~= 0 and p.userId == localUserId then
			lastLocalInMatchAt = now
		end
		local key = string.format("%d_%d", courtId, idx)
		local st = playerStates[key]
		if st == nil then
			st = {
				lastSwingSeq = p.swingSeq,
				lastT = snap.t,
				lastPos = { x = p.x, z = p.z },
				lastVel = { x = 0, z = 0 },
				distAcc = 0,
				lastSqueakAt = -math.huge,
			}
			playerStates[key] = st
			continue
		end

		if type(p.swingSeq) == "number" then
			local prevSwing = st.lastSwingSeq
			if prevSwing == nil then
				st.lastSwingSeq = p.swingSeq
			elseif p.swingSeq > 0 and p.swingSeq ~= prevSwing then
				st.lastSwingSeq = p.swingSeq
				playAt(v3(court, p.x, p.y + 1.2, p.z), SOUNDS.swingWhoosh)
			end
		end

		local dt = snap.t - st.lastT
		if dt > 1e-4 and dt < 0.5 then
			local dx = p.x - st.lastPos.x
			local dz = p.z - st.lastPos.z
			local dist = math.sqrt(dx * dx + dz * dz)
			local vx = dx / dt
			local vz = dz / dt
			local spd = dist / dt

			if p.y < 0.08 then
				if spd > 1.0 then
					st.distAcc += dist
					if st.distAcc >= 1.15 then
						st.distAcc = math.min(st.distAcc - 1.15, 0.5)
						local pitchMul = math.clamp(0.85 + spd * 0.06, 0.85, 1.35)
						playAt(v3(court, p.x, 0.05, p.z), SOUNDS.footstep, pitchMul)
					end
				end

				local prevVx, prevVz = st.lastVel.x, st.lastVel.z
				local prevSpd = math.sqrt(prevVx * prevVx + prevVz * prevVz)
				if prevSpd > 2.4 and (now - st.lastSqueakAt) >= 0.45 then
					local dot = if spd > 0.2 then (prevVx * vx + prevVz * vz) / (prevSpd * spd) else 0
					local decel = prevSpd - spd
					if (spd > 0.4 and dot < 0.45) or decel > 1.8 then
						st.lastSqueakAt = now
						playAt(v3(court, p.x, 0.05, p.z), SOUNDS.shoeSqueak)
					end
				end
			end

			st.lastVel.x = vx
			st.lastVel.z = vz
		else
			st.distAcc = 0
			st.lastVel.x = 0
			st.lastVel.z = 0
		end

		st.lastT = snap.t
		st.lastPos.x = p.x
		st.lastPos.z = p.z
	end
end

-- Ambient footsteps for the local player walking outside a match
local ambientDistAcc = 0
local humanoidRunSpeed = 0
local runConn: RBXScriptConnection? = nil

local function bindCharacter(char: Model)
	if runConn ~= nil then
		runConn:Disconnect()
		runConn = nil
	end
	humanoidRunSpeed = 0
	ambientDistAcc = 0
	local hum = char:WaitForChild("Humanoid", 5)
	if hum ~= nil and hum:IsA("Humanoid") then
		runConn = hum.Running:Connect(function(speed: number)
			humanoidRunSpeed = speed
		end)
	end
end

if localPlayer ~= nil then
	if localPlayer.Character ~= nil then
		task.spawn(bindCharacter, localPlayer.Character)
	end
	localPlayer.CharacterAdded:Connect(bindCharacter)
end

RunService.Heartbeat:Connect(function(dt: number)
	if localPlayer == nil then
		return
	end
	if (os.clock() - lastLocalInMatchAt) < 0.4 then
		ambientDistAcc = 0
		return
	end
	local char = localPlayer.Character
	local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
	local hrp = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
	if hum == nil or hum.Health <= 0 or hrp == nil or not hrp:IsA("BasePart") then
		ambientDistAcc = 0
		return
	end
	if hum.FloorMaterial == Enum.Material.Air then
		return
	end
	local vel = hrp.AssemblyLinearVelocity
	local horizStuds = math.max(humanoidRunSpeed, math.sqrt(vel.X * vel.X + vel.Z * vel.Z))
	if hum.MoveDirection.Magnitude < 0.05 and math.sqrt(vel.X * vel.X + vel.Z * vel.Z) < 1.5 then
		return
	end
	local spdM = horizStuds / SCALE
	if spdM <= 0.8 then
		return
	end
	ambientDistAcc += spdM * dt
	if ambientDistAcc >= 1.15 then
		ambientDistAcc = math.min(ambientDistAcc - 1.15, 0.5)
		local footPos = hrp.Position - Vector3.new(0, hum.HipHeight + hrp.Size.Y / 2, 0)
		local pitchMul = math.clamp(0.85 + spdM * 0.05, 0.85, 1.3)
		playAt(footPos, SOUNDS.footstep, pitchMul)
	end
end)

task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local remote = remotes:WaitForChild(Snapshot.REMOTE)
	if not remote:IsA("UnreliableRemoteEvent") then
		return
	end
	remote.OnClientEvent:Connect(onSnapshot)
end)
