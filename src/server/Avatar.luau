--!strict
-- A player's own avatar on court, shared by MatchSession and PracticeSession. HumanoidRootPart is anchored and set to
-- the sim's position every frame (the only way to keep the avatar exactly where the sim says), a server-side walk
-- animation plays while the sim moves the feet, and a racket model is welded to the right hand.
-- Avatar.take(player, onGone) -> avatar (nil without a living character); onGone(reason) fires once when the player
-- dies ("died"), resets ("reset") or leaves the game ("playerLeft"). avatar.release(reason, exit) puts everything back.
local Players = game:GetService("Players")

local CourtView = require(script.Parent:WaitForChild("CourtView")) :: any
local RacketModel = require(script.Parent:WaitForChild("RacketModel")) :: any

local SCALE = CourtView.SCALE
local WALK_ANIMATION = "rbxassetid://507777826" -- the default R15 walk
local WALK_SPEED_STUDS = 16 -- the default Humanoid walk speed the animation was made for

local Avatar = {}

export type Avatar = {
	player: Player,
	alive: () -> boolean, -- the character, its root and a positive health are all still there
	draw: (court: any, p: any) -> (), -- stand at the sim player state `p` of the court and walk when it moves
	wear: (racketId: string?, customDef: any?) -> (), -- the racket in hand; nil or "" puts it away
	release: (reason: string?, exit: CFrame?) -> (), -- restores the humanoid; teleports to `exit` unless the player left
}

function Avatar.take(player: Player, onGone: (reason: string) -> ()): Avatar?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local hrp = character and character:FindFirstChild("HumanoidRootPart")
	if character == nil or humanoid == nil or hrp == nil or not hrp:IsA("BasePart") or humanoid.Health <= 0 then
		return nil
	end

	local hipHeight = humanoid.HipHeight + hrp.Size.Y / 2
	local saved = { walkSpeed = humanoid.WalkSpeed, jumpPower = humanoid.JumpPower, jumpHeight = humanoid.JumpHeight }
	local racketModel: Model? = nil
	local racketId = ""
	local released = false
	local walkTrack: AnimationTrack? = nil
	local walkAnim = Instance.new("Animation")
	walkAnim.AnimationId = WALK_ANIMATION
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if animator then
		walkTrack = animator:LoadAnimation(walkAnim)
		if walkTrack then
			walkTrack.Priority = Enum.AnimationPriority.Action
			walkTrack.Looped = true
		end
	end
	-- the default Animate script would play jump and fall animations on an anchored avatar: no walking, no jumping
	humanoid.WalkSpeed, humanoid.JumpPower, humanoid.JumpHeight = 0, 0, 0
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.Anchored = true

	local connections: { RBXScriptConnection } = {}
	local avatar: Avatar

	-- Racket model on the right hand. Local racket axes: +Y grip -> head, +Z face. It points forward and up, face to the side.
	local function wear(id: string?, customDef: any?)
		local want = id or ""
		local wantKey: string
		if want == "" then
			wantKey = ""
		elseif customDef ~= nil and type(customDef) == "table" and type(customDef.colors) == "table" and type(customDef.colors.primary) == "table" then
			local p = customDef.colors.primary
			local a = customDef.colors.accent or p
			local g = customDef.colors.grip or p
			wantKey = `{want}:{p.r},{p.g},{p.b}|{a.r},{a.g},{a.b}|{g.r},{g.g},{g.b}`
		else
			wantKey = want
		end
		if wantKey == racketId then
			return
		end
		racketId = wantKey
		if racketModel then
			racketModel:Destroy()
			racketModel = nil
		end
		local hand = character:FindFirstChild("RightHand")
		if want == "" or hand == nil or not hand:IsA("BasePart") then
			return
		end
		local model = RacketModel.build(want, CFrame.new(), customDef)
		local grip = model.PrimaryPart :: BasePart
		local inHand = CFrame.new(0, -0.15, 0) * CFrame.Angles(-math.rad(65), 0, 0) * CFrame.Angles(0, math.rad(90), 0)
		model:PivotTo(hand.CFrame * inHand * CFrame.Angles(0, 0, math.pi / 2)) -- the grip part is a cylinder turned onto Y
		for _, d in model:GetChildren() do
			if d:IsA("BasePart") then
				if d ~= grip then
					local w = Instance.new("WeldConstraint")
					w.Part0, w.Part1 = grip, d
					w.Parent = d
				end
				d.Anchored, d.Massless, d.CanCollide = false, true, false
			end
		end
		local toHand = Instance.new("WeldConstraint")
		toHand.Part0, toHand.Part1 = hand, grip
		toHand.Parent = grip
		model.Parent = character
		racketModel = model
	end

	local function draw(court: any, p: any)
		if not hrp.Parent then
			return
		end
		hrp.CFrame = CFrame.new(court.v3(p.pos) + Vector3.new(0, hipHeight, 0)) * CFrame.Angles(0, CourtView.yawFor(p.side, p.facing), 0)
		local speed = math.sqrt(p.vel.x * p.vel.x + p.vel.z * p.vel.z) * SCALE
		local track = walkTrack
		if track then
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

	local function release(reason: string?, exit: CFrame?)
		if released then
			return
		end
		released = true
		for _, c in connections do
			c:Disconnect()
		end
		table.clear(connections)
		if walkTrack then
			walkTrack:Stop(0)
		end
		walkAnim:Destroy()
		if racketModel then
			racketModel:Destroy()
		end
		if hrp.Parent then
			hrp.Anchored = false
		end
		if humanoid.Parent then
			humanoid.WalkSpeed, humanoid.JumpPower, humanoid.JumpHeight = saved.walkSpeed, saved.jumpPower, saved.jumpHeight
		end
		if exit and hrp.Parent and humanoid.Health > 0 and reason ~= "playerLeft" then
			character:PivotTo(exit)
		end
	end

	table.insert(connections, humanoid.Died:Connect(function()
		onGone("died")
	end))
	table.insert(connections, player.CharacterRemoving:Connect(function()
		onGone("reset")
	end))
	table.insert(connections, Players.PlayerRemoving:Connect(function(p: Player)
		if p == player then
			onGone("playerLeft")
		end
	end))

	avatar = {
		player = player,
		alive = function(): boolean
			return character.Parent ~= nil and hrp.Parent ~= nil and humanoid.Health > 0
		end,
		draw = draw,
		wear = wear,
		release = release,
	}
	return avatar
end

return Avatar
