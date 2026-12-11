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
local ShotControl = require(Shared:WaitForChild("ShotControl")) :: any
local Snapshot = require(Shared:WaitForChild("Snapshot")) :: any
local SoundAssets = require(Shared:WaitForChild("SoundAssets")) :: any
local Tuning = require(Shared:WaitForChild("Tuning")) :: any
local Venue = require(Shared:WaitForChild("Venue")) :: any
local ControlState = require(script.Parent:WaitForChild("ControlState")) :: any

local localPlayer = Players.LocalPlayer
local SWING_KIND = SoundAssets.SWING_KIND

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

type JointInstance = Motor6D | AnimationConstraint

type JointRig = {
	rs: JointInstance?,
	re: JointInstance?,
	ls: JointInstance?,
	waist: JointInstance?,
}

type SwingPose = {
	rs: Vector3,
	re: Vector3,
	waist: Vector3,
	ls: Vector3,
}

type SwingAnim = {
	start: number,
	kind: number,
	dur: number,
	joints: JointRig,
}

local ZERO_POSE: SwingPose = {
	rs = Vector3.zero,
	re = Vector3.zero,
	waist = Vector3.zero,
	ls = Vector3.zero,
}

local function degPose(rs: { number }, re: { number }, waist: { number }, ls: { number }): SwingPose
	return {
		rs = Vector3.new(math.rad(rs[1]), math.rad(rs[2]), math.rad(rs[3])),
		re = Vector3.new(math.rad(re[1]), math.rad(re[2]), math.rad(re[3])),
		waist = Vector3.new(math.rad(waist[1]), math.rad(waist[2]), math.rad(waist[3])),
		ls = Vector3.new(math.rad(ls[1]), math.rad(ls[2]), math.rad(ls[3])),
	}
end

local SWING_POSES: { [number]: { windup: SwingPose, follow: SwingPose, dur: number } } = {
	[SWING_KIND.FOREHAND] = {
		dur = 0.28,
		windup = degPose({ 70, -25, 45 }, { 45, 0, 0 }, { 4, -24, 0 }, { 35, 0, -25 }),
		follow = degPose({ 95, 30, -42 }, { 35, 0, 0 }, { -8, 24, 0 }, { -15, 0, -18 }),
	},
	[SWING_KIND.BACKHAND] = {
		dur = 0.28,
		windup = degPose({ 75, 35, -48 }, { 70, 0, 0 }, { -4, 26, 0 }, { -15, 0, -20 }),
		follow = degPose({ 90, -20, 52 }, { 18, 0, 0 }, { 6, -22, 0 }, { 25, 0, -35 }),
	},
	[SWING_KIND.SMASH] = {
		dur = 0.34,
		windup = degPose({ 155, -15, 25 }, { 65, 0, 0 }, { 14, -26, 0 }, { 55, 0, -35 }),
		follow = degPose({ 25, 22, -38 }, { 15, 0, 0 }, { -18, 28, 0 }, { -20, 0, -22 }),
	},
	[SWING_KIND.NET] = {
		dur = 0.24,
		windup = degPose({ 48, 0, 12 }, { 35, 0, 0 }, { -10, -8, 0 }, { -18, 0, -22 }),
		follow = degPose({ 78, 10, -10 }, { 12, 0, 0 }, { -16, 8, 0 }, { -24, 0, -28 }),
	},
	[SWING_KIND.SERVE] = {
		dur = 0.28,
		windup = degPose({ -15, 0, 16 }, { 25, 0, 0 }, { 2, -12, 0 }, { 38, 0, -10 }),
		follow = degPose({ 68, 15, -18 }, { 30, 0, 0 }, { -6, 12, 0 }, { 12, 0, -15 }),
	},
}

local lastSwingSeq: { [string]: number } = {}
local activeSwings: { [Model]: SwingAnim } = {}

local function findJoint(model: Model, jointName: string): any?
	for _, d in model:GetDescendants() do
		if d.Name == jointName and (d:IsA("Motor6D") or d:IsA("AnimationConstraint")) then
			return d
		end
	end
	return nil
end

local function getJoints(model: Model): JointRig
	return {
		rs = findJoint(model, "RightShoulder"),
		re = findJoint(model, "RightElbow"),
		ls = findJoint(model, "LeftShoulder"),
		waist = findJoint(model, "Waist"),
	}
end

local function setJointTransform(joint: JointInstance?, cf: CFrame)
	if joint == nil then
		return
	end
	if joint:IsA("Motor6D") then
		joint.Transform = cf
	elseif joint:IsA("AnimationConstraint") then
		joint.Transform = cf
	end
end

local function clearJointTransforms(j: JointRig)
	setJointTransform(j.rs, CFrame.identity)
	setJointTransform(j.re, CFrame.identity)
	setJointTransform(j.ls, CFrame.identity)
	setJointTransform(j.waist, CFrame.identity)
end

local function checkSwing(courtId: number, idx: number, model: Model, p: any)
	local seq = p.swingSeq
	if type(seq) ~= "number" then
		return
	end
	local key = string.format("%d_%d", courtId, idx)
	local prevSeq = lastSwingSeq[key]
	if prevSeq == nil then
		lastSwingSeq[key] = seq
		return
	end
	if seq > 0 and seq ~= prevSeq then
		lastSwingSeq[key] = seq
		local kind = if type(p.swingKind) == "number" then p.swingKind else SWING_KIND.FOREHAND
		local def = SWING_POSES[kind] or SWING_POSES[SWING_KIND.FOREHAND]
		activeSwings[model] = {
			start = os.clock(),
			kind = kind,
			dur = def.dur,
			joints = getJoints(model),
		}
	end
end

-- ---------- aim pose between swings: the right arm points at the racket head (rx, ry, rz) the sim puts on the aim ----------
local AIM_RATE = 18 -- per second: how fast the arm follows the aim
local AIM_STALE = 0.4 -- s without a snapshot (match over) before the arm is let go
type AimPose = { target: Vector3, seen: number, rs: JointInstance?, cf: CFrame }
local aimPoses: { [Model]: AimPose } = {}

local function aimAt(model: Model, target: Vector3)
	local a = aimPoses[model]
	if a == nil then
		aimPoses[model] = { target = target, seen = os.clock(), rs = findJoint(model, "RightShoulder"), cf = CFrame.identity }
	else
		a.target, a.seen = target, os.clock()
	end
end

-- the rotation that turns unit vector a onto unit vector b
local function rotationBetween(a: Vector3, b: Vector3): CFrame
	local dot = math.clamp(a:Dot(b), -1, 1)
	local axis = a:Cross(b)
	if axis.Magnitude < 1e-6 then
		return if dot > 0 then CFrame.identity else CFrame.fromAxisAngle(Vector3.xAxis, math.pi)
	end
	return CFrame.fromAxisAngle(axis.Unit, math.acos(dot))
end

-- the joint's own frame in the world (a Motor6D's Part0 * C0, an AnimationConstraint's Attachment0)
local function jointFrame(j: any): CFrame?
	if j:IsA("Motor6D") then
		return if j.Part0 ~= nil then j.Part0.CFrame * j.C0 else nil
	elseif j:IsA("AnimationConstraint") then
		return if j.Attachment0 ~= nil then j.Attachment0.WorldCFrame else nil
	end
	return nil
end

local function smoothstep(t: number): number
	local c = math.clamp(t, 0, 1)
	return c * c * (3 - 2 * c)
end

local function anglesFrom(a: Vector3, b: Vector3, alpha: number): CFrame
	local v = a:Lerp(b, alpha)
	return CFrame.Angles(v.X, v.Y, v.Z)
end

local function v3(court: any, x: number, y: number, z: number): Vector3
	return Vector3.new(court.x + x * SCALE, y * SCALE, court.z + z * SCALE)
end

local SHUTTLE_COLOR_SMASH = Color3.fromRGB(255, 68, 68)
local SHUTTLE_COLOR_DRIVE = Color3.fromRGB(245, 248, 255)
local SHUTTLE_COLOR_PERFECT = Color3.fromRGB(34, 197, 94)
local ringGui: BillboardGui? = nil
local ringOuterStroke: UIStroke? = nil
local ringInner: Frame? = nil
local ringInnerStroke: UIStroke? = nil
local ringTicks: { Frame } = {}
local ringTargetPart: BasePart? = nil

local function localPing(): number
	if localPlayer == nil then
		return 0
	end
	local ok, v = pcall(localPlayer.GetNetworkPing, localPlayer)
	return if ok and type(v) == "number" and v == v and v >= 0 then v else 0
end

-- Sweat drop ParticleEmitter for any player below Tuning.LOW_STAMINA (Gear spec §5; built-in texture only).
type SweatEntry = { att: Attachment, emitter: ParticleEmitter, seen: number }
local sweatEmitters: { [BasePart]: SweatEntry } = {}
local SWEAT_TEXTURE = "rbxasset://textures/particles/common_alpha.dds"

local function updateSweat(target: Instance?, stamina: number, hideLocal: boolean)
	if target == nil then
		return
	end
	local host: Instance? = if target:IsA("Model") then (target:FindFirstChild("Head") or target.PrimaryPart) else target
	if host == nil or not host:IsA("BasePart") then
		return
	end
	local entry = sweatEmitters[host]
	local active = stamina < Tuning.LOW_STAMINA and not hideLocal
	if not active then
		if entry ~= nil then
			entry.emitter.Enabled = false
			entry.seen = os.clock()
		end
		return
	end
	if entry == nil then
		local att = Instance.new("Attachment")
		att.Name = "SweatAttachment"
		att.Position = Vector3.new(0, 0.55, 0)
		att.Parent = host

		local emitter = Instance.new("ParticleEmitter")
		emitter.Name = "SweatDrops"
		emitter.Texture = SWEAT_TEXTURE
		emitter.Color = ColorSequence.new(Color3.fromRGB(165, 224, 255))
		emitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.13),
			NumberSequenceKeypoint.new(1, 0.04),
		})
		emitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.15),
			NumberSequenceKeypoint.new(1, 1),
		})
		emitter.Lifetime = NumberRange.new(0.32, 0.50)
		emitter.Rate = 9
		emitter.Speed = NumberRange.new(2.0, 3.4)
		emitter.SpreadAngle = Vector2.new(60, 60)
		emitter.EmissionDirection = Enum.NormalId.Top
		emitter.Acceleration = Vector3.new(0, -22, 0)
		emitter.Parent = att

		entry = { att = att, emitter = emitter, seen = os.clock() }
		sweatEmitters[host] = entry
	end
	local e = entry :: SweatEntry
	e.emitter.Enabled = true
	e.seen = os.clock()
end

local function ensureRing(part: BasePart)
	if ringGui == nil then
		local bg = Instance.new("BillboardGui")
		bg.Name = "ShuttleAttackRing"
		bg.AlwaysOnTop = true
		bg.Size = UDim2.fromScale(1.6, 1.6)
		bg.LightInfluence = 0
		bg.Enabled = false

		local outer = Instance.new("Frame")
		outer.Name = "Outer"
		outer.AnchorPoint = Vector2.new(0.5, 0.5)
		outer.Position = UDim2.fromScale(0.5, 0.5)
		outer.Size = UDim2.fromScale(0.84, 0.84)
		outer.BackgroundTransparency = 1
		outer.Parent = bg
		local c1 = Instance.new("UICorner")
		c1.CornerRadius = UDim.new(1, 0)
		c1.Parent = outer
		local s1 = Instance.new("UIStroke")
		s1.Thickness = 3
		s1.Color = SHUTTLE_COLOR_DRIVE
		s1.Parent = outer

		-- Inner circle and 4 cardinal ticks provide a non-color smash indicator (WCAG 1.4.1).
		local inner = Instance.new("Frame")
		inner.Name = "Inner"
		inner.AnchorPoint = Vector2.new(0.5, 0.5)
		inner.Position = UDim2.fromScale(0.5, 0.5)
		inner.Size = UDim2.fromScale(0.56, 0.56)
		inner.BackgroundTransparency = 1
		inner.Visible = false
		inner.Parent = bg
		local c2 = Instance.new("UICorner")
		c2.CornerRadius = UDim.new(1, 0)
		c2.Parent = inner
		local s2 = Instance.new("UIStroke")
		s2.Thickness = 2
		s2.Color = SHUTTLE_COLOR_SMASH
		s2.Parent = inner

		local tickPos: { Vector2 } = {
			Vector2.new(0.5, 0.04),
			Vector2.new(0.5, 0.96),
			Vector2.new(0.04, 0.5),
			Vector2.new(0.96, 0.5),
		}
		for _, tp in tickPos do
			local tick = Instance.new("Frame")
			tick.AnchorPoint = Vector2.new(0.5, 0.5)
			tick.Position = UDim2.fromScale(tp.X, tp.Y)
			tick.Size = UDim2.fromScale(0.12, 0.12)
			tick.Rotation = 45
			tick.BorderSizePixel = 0
			tick.BackgroundColor3 = SHUTTLE_COLOR_SMASH
			tick.Visible = false
			tick.Parent = bg
			table.insert(ringTicks, tick)
		end

		ringGui, ringOuterStroke, ringInner, ringInnerStroke = bg, s1, inner, s2
	end
	if ringTargetPart ~= part and ringGui ~= nil then
		ringTargetPart = part
		ringGui.Adornee = part
		ringGui.Parent = part
	end
end

local function updateShuttleRing(smash: boolean?, inPerfect: boolean?)
	local bg = ringGui
	if bg == nil or ringOuterStroke == nil or ringInner == nil then
		return
	end
	if smash == nil then
		bg.Enabled = false
		return
	end
	bg.Enabled = true
	local perfect = inPerfect == true
	if smash then
		-- perfect: green and a thicker stroke, so the cue does not rely on the red/green colours alone (16.4)
		local col = if perfect then SHUTTLE_COLOR_PERFECT else SHUTTLE_COLOR_SMASH
		bg.Size = UDim2.fromScale(2.3, 2.3)
		ringOuterStroke.Color = col
		ringOuterStroke.Thickness = if perfect then 6 else 3.5
		ringInner.Visible = true
		if ringInnerStroke ~= nil then
			ringInnerStroke.Color = col
			ringInnerStroke.Thickness = if perfect then 3.5 else 2
		end
		for _, t in ringTicks do
			t.Visible = true
			t.BackgroundColor3 = col
		end
	else
		bg.Size = UDim2.fromScale(1.45, 1.45)
		ringOuterStroke.Color = if perfect then SHUTTLE_COLOR_PERFECT else SHUTTLE_COLOR_DRIVE
		ringOuterStroke.Thickness = if perfect then 3.5 else 2
		ringInner.Visible = false
		for _, t in ringTicks do
			t.Visible = false
		end
	end
end

-- `nowPose`: the local court's newest server state advanced to `serverNow` (Interp.sample with delay 0), used for the
-- timing cue; nil on other courts.
local function applyPose(court: any, pose: any, nowPose: any, serverNow: number)
	local courtId: number = pose.court
	local isLocalCourt = ControlState.courtId == courtId
	local localShuttlePart: BasePart? = nil

	-- 1. Shuttle part tagged Snapshot.TAG_SHUTTLE for this court
	if pose.shuttleVisible then
		local shuttlePos = v3(court, pose.sx, pose.sy, pose.sz)
		if isLocalCourt then
			ControlState.shuttleWorldPos = shuttlePos
		end
		for part in shuttles do
			if part.Parent ~= nil and part:GetAttribute("Court") == courtId then
				part.CFrame = CFrame.new(shuttlePos) * part.CFrame.Rotation -- keep the mesh upright (set by CourtView)
				if isLocalCourt then
					localShuttlePart = part
				end
			end
		end
	elseif isLocalCourt then
		ControlState.shuttleWorldPos = nil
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
						if part.Parent:IsA("Model") then
							checkSwing(courtId, idx, part.Parent, p)
							aimAt(part.Parent, v3(court, p.rx, p.ry, p.rz))
							updateSweat(part.Parent, p.stamina or 1, false)
						else
							updateSweat(part, p.stamina or 1, false)
						end
					elseif kind == "racket" then
						part.CFrame = CFrame.new(v3(court, p.rx, p.ry, p.rz))
					end
				end
			end
		end
	end

	-- 3. Human players' HumanoidRootPart for any non-zero UserId in the snapshot
	local localPose: any = nil
	for idx, p in pose.players do
		if p.userId ~= 0 then
			local plr = Players:GetPlayerByUserId(p.userId)
			local char = if plr ~= nil then plr.Character else nil
			local hum = if char ~= nil then char:FindFirstChildOfClass("Humanoid") else nil
			local hrp = if char ~= nil then char:FindFirstChild("HumanoidRootPart") else nil
			if hrp ~= nil and hrp:IsA("BasePart") and hum ~= nil and hum.Health > 0 and char ~= nil then
				local hipHeight = hum.HipHeight + hrp.Size.Y / 2
				local yaw = Interp.yawFor(p.z, p.facing)
				hrp.CFrame = CFrame.new(v3(court, p.x, p.y, p.z) + Vector3.new(0, hipHeight, 0))
					* CFrame.Angles(0, yaw, 0)
				checkSwing(courtId, idx, char, p)
				aimAt(char, v3(court, p.rx, p.ry, p.rz))
				updateSweat(char, p.stamina or 1, plr == localPlayer and ControlState.firstPerson)
				if plr == localPlayer then -- the power bar's stamina cap and incoming prediction
					ControlState.stamina, ControlState.fatigue = p.stamina or 1, p.fatigue or 0
					ControlState.playerPos = { x = p.x, y = p.y, z = p.z }
					ControlState.racketHead = { x = p.rx, y = p.ry, z = p.rz }
					if type(p.swingSeq) == "number" and p.swingSeq > 0 then
						ControlState.localSwingSeq = p.swingSeq
					end
					localPose = p
				end
			end
		end
	end

	-- 4. Local incoming shuttle prediction & accessible attack ring (smash vs drive + 0.1 m hysteresis). The ring sits on
	-- the drawn shuttle, but its timing comes from the newest server state (`nowPose`): the drawn position with the
	-- newest velocity, and the drawn (0.1 s old) player, turned it green too early or too late (16.4).
	local nowMe: any = nil
	if isLocalCourt and nowPose ~= nil and localPose ~= nil then
		for _, p in nowPose.players do
			if p.userId == localPose.userId then
				nowMe = p
			end
		end
	end
	if isLocalCourt then
		if
			nowMe ~= nil
			and ControlState.stats ~= nil
			and not ControlState.serving
			and pose.shuttleVisible
			and nowPose.shuttleVisible
			and localShuttlePart ~= nil
		then
			local me = {
				side = ControlState.side,
				slot = 1,
				stats = ControlState.stats,
				pos = { x = nowMe.x, y = nowMe.y, z = nowMe.z },
				vel = { x = 0, y = 0, z = 0 },
				facing = nowMe.facing,
				racketHead = { x = nowMe.rx, y = nowMe.ry, z = nowMe.rz },
				action = "idle",
				staminaNow = nowMe.stamina or 1,
				fatigue = nowMe.fatigue or 0,
				getUpPressesLeft = 0,
			}
			local shuttleState = {
				pos = { x = nowPose.sx, y = nowPose.sy, z = nowPose.sz },
				vel = { x = nowPose.svx, y = nowPose.svy, z = nowPose.svz },
				drag = nowPose.sdrag,
			}
			local ttc, icPos = ShotControl.drawnTimeToContact(me, shuttleState, nowPose.t, serverNow)
			if ttc ~= nil and icPos ~= nil then
				ControlState.timeToContact = ttc
				ControlState.interceptPos = icPos
				local res = ShotControl.resolveShot("attack", me, icPos, false, ControlState.wasSmash)
				ControlState.wasSmash = res.wasSmash
				ControlState.incomingAttackSmash = res.shot == "smash"
				ensureRing(localShuttlePart)
				local since = ControlState.armedSince
				local hold = if since ~= nil then math.max(0, os.clock() - since) else nil
				local inPerfect = ShotControl.perfectCue(ttc, ControlState.sweetSpot, localPing(), hold)
				updateShuttleRing(ControlState.incomingAttackSmash, inPerfect)
			else
				ControlState.timeToContact = nil
				ControlState.interceptPos = nil
				ControlState.wasSmash = nil
				ControlState.incomingAttackSmash = nil
				updateShuttleRing(nil)
			end
		else
			ControlState.timeToContact = nil
			ControlState.interceptPos = nil
			ControlState.wasSmash = nil
			ControlState.incomingAttackSmash = nil
			updateShuttleRing(nil)
		end
	end
end

RunService.Stepped:Connect(function()
	local now = os.clock()
	for model, anim in activeSwings do
		if model.Parent == nil then
			activeSwings[model] = nil
			continue
		end
		local u = (now - anim.start) / anim.dur
		if u >= 1 then
			clearJointTransforms(anim.joints)
			activeSwings[model] = nil
			continue
		end
		local def = SWING_POSES[anim.kind] or SWING_POSES[SWING_KIND.FOREHAND]
		local fromPose, toPose, alpha: number
		if u <= 0.25 then
			fromPose, toPose, alpha = ZERO_POSE, def.windup, smoothstep(u / 0.25)
		elseif u <= 0.58 then
			fromPose, toPose, alpha = def.windup, def.follow, smoothstep((u - 0.25) / 0.33)
		else
			fromPose, toPose, alpha = def.follow, ZERO_POSE, smoothstep((u - 0.58) / 0.42)
		end
		local j = anim.joints
		setJointTransform(j.rs, anglesFrom(fromPose.rs, toPose.rs, alpha))
		setJointTransform(j.re, anglesFrom(fromPose.re, toPose.re, alpha))
		setJointTransform(j.waist, anglesFrom(fromPose.waist, toPose.waist, alpha))
		setJointTransform(j.ls, anglesFrom(fromPose.ls, toPose.ls, alpha))
	end
end)

-- After the Animator (walk) and next to the swing animation: a swinging model is left to the swing.
RunService.Stepped:Connect(function(_t: number, dt: number)
	local now = os.clock()
	for model, a in aimPoses do
		if model.Parent == nil or now - a.seen > AIM_STALE then
			if activeSwings[model] == nil then
				setJointTransform(a.rs, CFrame.identity)
			end
			aimPoses[model] = nil
			continue
		end
		if activeSwings[model] == nil and a.rs ~= nil then
			local frame = jointFrame(a.rs)
			if frame ~= nil then
				local dir = frame:VectorToObjectSpace(a.target - frame.Position)
				if dir.Magnitude > 1e-3 then
					local want = rotationBetween(Vector3.new(0, -1, 0), dir.Unit) -- the arm hangs along -y at rest
					a.cf = a.cf:Lerp(want, 1 - math.exp(-AIM_RATE * dt))
					setJointTransform(a.rs, a.cf)
				end
			end
		end
	end
	for host, entry in sweatEmitters do
		if host.Parent == nil or now - entry.seen > AIM_STALE then
			if entry.att.Parent ~= nil then
				entry.att:Destroy()
			end
			sweatEmitters[host] = nil
		end
	end
end)

RunService.RenderStepped:Connect(function()
	local serverNow = workspace:GetServerTimeNow()
	local arrivalNow = os.clock()
	for courtId, buf in buffers do
		local pose = Interp.sample(buf, serverNow, arrivalNow)
		if pose ~= nil then
			local court = Venue.court(courtId)
			if court ~= nil then
				local nowPose = if ControlState.courtId == courtId then Interp.sample(buf, serverNow, arrivalNow, 0) else nil
				applyPose(court, pose, nowPose, serverNow)
			end
		elseif ControlState.courtId == courtId then
			ControlState.timeToContact = nil
			ControlState.incomingAttackSmash = nil
			updateShuttleRing(nil)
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
