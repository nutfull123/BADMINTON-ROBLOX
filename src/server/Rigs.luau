--!strict
-- Builds R15 character models on the server via Players:CreateHumanoidModelFromDescriptionAsync (default Roblox body,
-- zero uploaded assets or free models). Provides uniform colouring, seated poses via Motor6D C0, line-judge arm
-- signals, and bot walk animation + RightHand RacketModel weld. Always wrapped in pcall so callers can fall back
-- cleanly to block figures when CreateHumanoidModelFromDescriptionAsync is unavailable.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Venue = require(Shared:WaitForChild("Venue")) :: any
local RacketModel = require(script.Parent:WaitForChild("RacketModel")) :: any

local WALK_ANIMATION = "rbxassetid://507777826" -- default R15 walk (same as Avatar.luau)
local TARGET_HEIGHT_M = 1.75 -- standard player height in sim metres (matches Venue.SCALE and CourtRender.BOT_HALF_HEIGHT)
local BOT_HALF_HEIGHT = (TARGET_HEIGHT_M / 2) * Venue.SCALE -- HRP Y offset shared with CourtView and CourtRender
local RIG_HEIGHT_SCALE = 1.0 -- full 1.75 m R15 height matching human players

local SKIN_TONES: { Color3 } = {
	Color3.fromRGB(240, 206, 178),
	Color3.fromRGB(224, 184, 148),
	Color3.fromRGB(198, 152, 114),
	Color3.fromRGB(162, 116, 82),
	Color3.fromRGB(122, 82, 56),
}

local OFFICIAL_SHIRT = Color3.fromRGB(28, 40, 68)
local OFFICIAL_PANTS = Color3.fromRGB(92, 98, 108)
local OFFICIAL_SHOES = Color3.fromRGB(34, 36, 42)

local COACH_SHIRT = Color3.fromRGB(38, 142, 112)
local COACH_PANTS = Color3.fromRGB(46, 52, 62)
local COACH_SHOES = Color3.fromRGB(38, 40, 46)

local BOT_PANTS = Color3.fromRGB(38, 44, 54)
local BOT_SHOES = Color3.fromRGB(232, 236, 242)

export type JointInstance = Motor6D | AnimationConstraint

export type JointSet = {
	leftShoulder: JointInstance?,
	rightShoulder: JointInstance?,
	leftElbow: JointInstance?,
	rightElbow: JointInstance?,
	baseLS: CFrame?,
	baseRS: CFrame?,
	baseLE: CFrame?,
	baseRE: CFrame?,
}

export type SeatedRig = {
	model: Model,
	head: BasePart,
	joints: JointSet,
}

export type BotRig = {
	model: Model,
	root: Part,
	walkTrack: AnimationTrack?,
}

local Rigs = {}
Rigs.BOT_HALF_HEIGHT = BOT_HALF_HEIGHT

local function hashName(s: string): number
	local h = 17
	for i = 1, #s do
		h = (h * 31 + string.byte(s, i)) % 1000003
	end
	return h
end

local function findJoint(model: Model, jointName: string): JointInstance?
	for _, d in model:GetDescendants() do
		if d.Name == jointName and (d:IsA("Motor6D") or d:IsA("AnimationConstraint")) then
			return d :: JointInstance
		end
	end
	return nil
end

local function getJointRestCF(joint: JointInstance): CFrame?
	if joint:IsA("Motor6D") then
		return joint.C0
	elseif joint:IsA("AnimationConstraint") then
		local a0 = joint.Attachment0
		return if a0 ~= nil then a0.CFrame else nil
	end
	return nil
end

local function setJointRestCF(joint: JointInstance, cf: CFrame)
	if joint:IsA("Motor6D") then
		joint.C0 = cf
	elseif joint:IsA("AnimationConstraint") then
		local a0 = joint.Attachment0
		if a0 ~= nil then
			a0.CFrame = cf
		end
	end
end

local function paintPart(model: Model, partName: string, color: Color3)
	local p = model:FindFirstChild(partName)
	if p ~= nil and p:IsA("BasePart") then
		p.Color = color
	end
end

local function buildR15(name: string, shirt: Color3, pants: Color3, shoes: Color3, seed: number): (Model?, Part?, Humanoid?)
	local skin = SKIN_TONES[(seed % #SKIN_TONES) + 1]
	local desc = Instance.new("HumanoidDescription")
	desc.HeadColor = skin
	desc.LeftArmColor = skin
	desc.RightArmColor = skin
	desc.TorsoColor = shirt
	desc.LeftLegColor = pants
	desc.RightLegColor = pants
	desc.HeightScale = RIG_HEIGHT_SCALE
	desc.WidthScale = 0.96 + ((seed % 5) - 2) * 0.02
	desc.DepthScale = 0.96 + ((seed % 3) - 1) * 0.02

	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescriptionAsync(desc, Enum.HumanoidRigType.R15)
	end)
	desc:Destroy()
	if not ok or model == nil or not model:IsA("Model") then
		return nil, nil, nil
	end

	model.Name = name
	local hum = model:FindFirstChildOfClass("Humanoid")
	local hrp = model:FindFirstChild("HumanoidRootPart")
	if hum == nil or hrp == nil or not hrp:IsA("Part") then
		model:Destroy()
		return nil, nil, nil
	end

	-- Uniform sleeves & shoes (short-sleeve shirt + dark/athletic shoes, no uploaded assets)
	paintPart(model, "LeftUpperArm", shirt)
	paintPart(model, "RightUpperArm", shirt)
	paintPart(model, "LeftFoot", shoes)
	paintPart(model, "RightFoot", shoes)

	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.Anchored = (d == hrp)
		end
	end

	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	hum.NameDisplayDistance = 0
	hum.WalkSpeed = 0
	hum.JumpPower = 0
	hum.JumpHeight = 0

	return model, hrp, hum
end

local function weldRacketToHand(model: Model, racketId: string)
	local hand = model:FindFirstChild("RightHand")
	if hand == nil or not hand:IsA("BasePart") then
		return
	end
	local racket = RacketModel.build(racketId, CFrame.new())
	local grip = racket.PrimaryPart
	if grip == nil or not grip:IsA("BasePart") then
		racket:Destroy()
		return
	end
	local inHand = CFrame.new(0, -0.15, 0) * CFrame.Angles(-math.rad(65), 0, 0) * CFrame.Angles(0, math.rad(90), 0)
	racket:PivotTo(hand.CFrame * inHand * CFrame.Angles(0, 0, math.pi / 2))
	for _, d in racket:GetChildren() do
		if d:IsA("BasePart") then
			if d ~= grip then
				local w = Instance.new("WeldConstraint")
				w.Part0, w.Part1 = grip, d
				w.Parent = d
			end
			d.Anchored = false
			d.Massless = true
			d.CanCollide = false
			d.CanQuery = false
		end
	end
	local toHand = Instance.new("WeldConstraint")
	toHand.Part0, toHand.Part1 = hand, grip
	toHand.Parent = grip
	racket.Parent = model
end

-- Replaces the racket welded to a bot rig's RightHand with `racketId`.
function Rigs.wearRacket(model: Model, racketId: string)
	for _, child in model:GetChildren() do
		if child:IsA("Model") and string.sub(child.Name, 1, 7) == "Racket_" then
			child:Destroy()
		end
	end
	weldRacketToHand(model, racketId)
end

-- Builds a standing R15 bot rig (1.75 m tall) with a welded RacketModel and a ready walk AnimationTrack.
-- Shifts the Root Motor6D C0 using the rig's actual HipHeight + HRP.Size.Y/2 so feet sit flush on the floor
-- when CourtView / CourtRender position the HRP at BOT_HALF_HEIGHT (0.875 * Venue.SCALE).
-- Returns nil if CreateHumanoidModelFromDescriptionAsync fails (caller falls back to block actor).
function Rigs.createBot(parent: Instance, name: string, shirtColor: Color3, racketId: string?): BotRig?
	local seed = hashName(name)
	local model, hrp, hum = buildR15(name .. "Rig", shirtColor, BOT_PANTS, BOT_SHOES, seed)
	if model == nil or hrp == nil or hum == nil then
		return nil
	end

	-- Align feet to y = 0 when HRP is placed at BOT_HALF_HEIGHT by compensating the Root joint from the rig itself.
	local rigFootOffset = hum.HipHeight + hrp.Size.Y / 2
	local rootJoint = findJoint(model, "Root")
	local rootCF = if rootJoint ~= nil then getJointRestCF(rootJoint) else nil
	if rootJoint ~= nil and rootCF ~= nil then
		setJointRestCF(rootJoint, CFrame.new(0, rigFootOffset - BOT_HALF_HEIGHT, 0) * rootCF)
	end

	hrp.Name = name .. "Player"
	model.Parent = parent

	weldRacketToHand(model, racketId or "courtline")

	local walkTrack: AnimationTrack? = nil
	local animator = hum:FindFirstChildOfClass("Animator")
	if animator == nil then
		local a = Instance.new("Animator")
		a.Parent = hum
		animator = a
	end
	if animator ~= nil then
		local walkAnim = Instance.new("Animation")
		walkAnim.Name = "WalkAnim"
		walkAnim.AnimationId = WALK_ANIMATION
		walkAnim.Parent = hum
		local ok, track = pcall(function()
			return animator:LoadAnimation(walkAnim)
		end)
		if ok then
			track.Priority = Enum.AnimationPriority.Action
			track.Looped = true
			walkTrack = track
		end
	end

	return {
		model = model,
		root = hrp,
		walkTrack = walkTrack,
	}
end

-- Applies the resting, IN, or OUT arm pose to a seated rig's shoulder/elbow joint rest CFrames.
function Rigs.poseArms(joints: JointSet, kind: "rest" | "in" | "out")
	local ls, rs = joints.leftShoulder, joints.rightShoulder
	local le, re = joints.leftElbow, joints.rightElbow
	if kind == "out" then
		-- Both arms straight out sideways
		if ls ~= nil and joints.baseLS ~= nil then
			setJointRestCF(ls, joints.baseLS * CFrame.Angles(0, 0, math.rad(-92)))
		end
		if rs ~= nil and joints.baseRS ~= nil then
			setJointRestCF(rs, joints.baseRS * CFrame.Angles(0, 0, math.rad(92)))
		end
		if le ~= nil and joints.baseLE ~= nil then
			setJointRestCF(le, joints.baseLE)
		end
		if re ~= nil and joints.baseRE ~= nil then
			setJointRestCF(re, joints.baseRE)
		end
	elseif kind == "in" then
		-- Right arm pointing clearly down & slightly forward at the line; left arm resting on lap
		if rs ~= nil and joints.baseRS ~= nil then
			setJointRestCF(rs, joints.baseRS * CFrame.Angles(math.rad(40), 0, math.rad(10)))
		end
		if re ~= nil and joints.baseRE ~= nil then
			setJointRestCF(re, joints.baseRE)
		end
		if ls ~= nil and joints.baseLS ~= nil then
			setJointRestCF(ls, joints.baseLS * CFrame.Angles(math.rad(38), 0, 0))
		end
		if le ~= nil and joints.baseLE ~= nil then
			setJointRestCF(le, joints.baseLE * CFrame.Angles(math.rad(58), 0, 0))
		end
	else
		-- Hands resting on lap
		if ls ~= nil and joints.baseLS ~= nil then
			setJointRestCF(ls, joints.baseLS * CFrame.Angles(math.rad(38), 0, 0))
		end
		if rs ~= nil and joints.baseRS ~= nil then
			setJointRestCF(rs, joints.baseRS * CFrame.Angles(math.rad(38), 0, 0))
		end
		if le ~= nil and joints.baseLE ~= nil then
			setJointRestCF(le, joints.baseLE * CFrame.Angles(math.rad(58), 0, 0))
		end
		if re ~= nil and joints.baseRE ~= nil then
			setJointRestCF(re, joints.baseRE * CFrame.Angles(math.rad(58), 0, 0))
		end
	end
end

local DISABLED_SEATED_STATES: { Enum.HumanoidStateType } = {
	Enum.HumanoidStateType.Running,
	Enum.HumanoidStateType.RunningNoPhysics,
	Enum.HumanoidStateType.Jumping,
	Enum.HumanoidStateType.GettingUp,
	Enum.HumanoidStateType.Climbing,
	Enum.HumanoidStateType.FallingDown,
	Enum.HumanoidStateType.Freefall,
}

-- Builds a seated R15 figure (official or coach) on a chair at (x, seatY, z) facing (lookX, lookZ).
-- Returns nil if CreateHumanoidModelFromDescriptionAsync fails (caller falls back to block figure).
function Rigs.createSeated(
	parent: Instance,
	name: string,
	role: "official" | "coach",
	x: number,
	z: number,
	seatY: number,
	lookX: number,
	lookZ: number,
	seedOffset: number?
): SeatedRig?
	local shirt = if role == "coach" then COACH_SHIRT else OFFICIAL_SHIRT
	local pants = if role == "coach" then COACH_PANTS else OFFICIAL_PANTS
	local shoes = if role == "coach" then COACH_SHOES else OFFICIAL_SHOES
	local seed = hashName(name) + (seedOffset or 0)
	local model, hrp, hum = buildR15(name, shirt, pants, shoes, seed)
	if model == nil or hrp == nil or hum == nil then
		return nil
	end

	local head = model:FindFirstChild("Head")
	if head == nil or not head:IsA("BasePart") then
		model:Destroy()
		return nil
	end

	hum.Sit = true
	hum.PlatformStand = true
	for _, state in DISABLED_SEATED_STATES do
		hum:SetStateEnabled(state, false)
	end
	pcall(function()
		(hum :: any).EvaluateStateMachine = false
	end)

	-- Measure LowerTorso bottom relative to HRP before bending joints (verified 1.00 studs on default R15).
	local lowerTorso = model:FindFirstChild("LowerTorso")
	local yOffset = if lowerTorso ~= nil and lowerTorso:IsA("BasePart")
		then math.abs(lowerTorso.Position.Y - hrp.Position.Y) + lowerTorso.Size.Y * 0.5 + 0.08
		else 1.08

	-- Apply seated hip and knee angles (supports both Motor6D and modern R15 AnimationConstraint)
	for _, hipName in { "LeftHip", "RightHip" } do
		local hip = findJoint(model, hipName)
		local cf = if hip ~= nil then getJointRestCF(hip) else nil
		if hip ~= nil and cf ~= nil then
			setJointRestCF(hip, cf * CFrame.Angles(math.rad(88), 0, 0))
		end
	end
	for _, kneeName in { "LeftKnee", "RightKnee" } do
		local knee = findJoint(model, kneeName)
		local cf = if knee ~= nil then getJointRestCF(knee) else nil
		if knee ~= nil and cf ~= nil then
			setJointRestCF(knee, cf * CFrame.Angles(math.rad(-88), 0, 0))
		end
	end

	local yaw = math.atan2(-(lookX - x), -(lookZ - z))
	hrp.CFrame = CFrame.new(x, seatY + yOffset, z) * CFrame.Angles(0, yaw, 0) * CFrame.new(0, 0, -0.05)

	local ls = findJoint(model, "LeftShoulder")
	local rs = findJoint(model, "RightShoulder")
	local le = findJoint(model, "LeftElbow")
	local re = findJoint(model, "RightElbow")
	local joints: JointSet = {
		leftShoulder = ls,
		rightShoulder = rs,
		leftElbow = le,
		rightElbow = re,
		baseLS = if ls ~= nil then getJointRestCF(ls) else nil,
		baseRS = if rs ~= nil then getJointRestCF(rs) else nil,
		baseLE = if le ~= nil then getJointRestCF(le) else nil,
		baseRE = if re ~= nil then getJointRestCF(re) else nil,
	}
	Rigs.poseArms(joints, "rest")
	model.Parent = parent

	return {
		model = model,
		head = head,
		joints = joints,
	}
end

return Rigs
