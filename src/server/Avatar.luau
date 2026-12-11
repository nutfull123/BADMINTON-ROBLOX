--!strict
-- A player's own avatar on court, shared by MatchSession and PracticeSession. HumanoidRootPart is anchored and set to
-- the sim's position every frame (the only way to keep the avatar exactly where the sim says), a server-side walk
-- animation plays while the sim moves the feet, and a racket model is welded to the right hand.
-- Avatar.take(player, onGone) -> avatar (nil without a living character); onGone(reason) fires once when the player
-- dies ("died"), resets ("reset") or leaves the game ("playerLeft"). avatar.release(reason, exit) puts everything back.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local EquipmentTuning = require(Shared:WaitForChild("EquipmentTuning")) :: any
local Looks = require(Shared:WaitForChild("Looks")) :: any
local CourtView = require(script.Parent:WaitForChild("CourtView")) :: any
local HeldRacket = require(script.Parent:WaitForChild("HeldRacket")) :: any
local PlayerData = require(script.Parent:WaitForChild("PlayerData")) :: any
local RacketModel = require(script.Parent:WaitForChild("RacketModel")) :: any

local SCALE = CourtView.SCALE
local WALK_ANIMATION = "rbxassetid://507777826" -- the default R15 walk
local WALK_SPEED_STUDS = 16 -- the default Humanoid walk speed the animation was made for

local SHIRT_PARTS: { [string]: true } = { UpperTorso = true, LeftUpperArm = true, RightUpperArm = true }
local SHORTS_PARTS: { [string]: true } = { LowerTorso = true, LeftUpperLeg = true, RightUpperLeg = true }
local SOCKS_PARTS: { [string]: true } = { LeftLowerLeg = true, RightLowerLeg = true }
local SHOE_PARTS: { [string]: true } = { LeftFoot = true, RightFoot = true }

local function toColor3(c: { r: number, g: number, b: number }): Color3
	return Color3.fromRGB(c.r, c.g, c.b)
end

local function isLayeredClothing(inst: Instance): boolean
	return inst:IsA("Accessory") and inst:FindFirstChildWhichIsA("WrapLayer", true) ~= nil
end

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

	-- Suppress the town held racket so there are never two rackets on court (Gear spec §4).
	HeldRacket.suppress(player, true)

	-- Paint match kit, socks and shoe colours on R15 body parts and stash the player's clothing (Gear spec §3).
	local stash = Instance.new("Folder")
	stash.Name = `AvatarLookStash_{player.UserId}`
	stash.Parent = ServerStorage
	local stashed: { { inst: Instance, parent: Instance } } = {}
	local savedParts: { { part: BasePart, color: Color3, textureId: string? } } = {}
	do
		local profile = PlayerData.get(player)
		local kitId = if profile ~= nil and type(profile.equippedKit) == "string" and Looks.KITS[profile.equippedKit] ~= nil
			then profile.equippedKit
			else Looks.KIT_STARTER
		local socksId = if profile ~= nil and type(profile.equippedSocks) == "string" and Looks.SOCKS[profile.equippedSocks] ~= nil
			then profile.equippedSocks
			else Looks.SOCKS_STARTER
		local shoeId = if profile ~= nil and type(profile.equippedShoe) == "string"
			then profile.equippedShoe
			else EquipmentTuning.SHOE_STARTER
		local kit = Looks.KITS[kitId] or Looks.KITS[Looks.KIT_STARTER]
		local socks = Looks.SOCKS[socksId] or Looks.SOCKS[Looks.SOCKS_STARTER]
		local shirtCol = toColor3(kit.shirt)
		local shortsCol = toColor3(kit.shorts)
		local socksCol = toColor3(socks.color)
		local shoeCol = toColor3(Looks.shoeColor(shoeId))

		-- Pass 1: snapshot every BasePart's original colour and textureId before touching BodyColors.
		for _, child in character:GetChildren() do
			if child:IsA("BasePart") then
				local tex: string? = if child:IsA("MeshPart") then child.TextureID else nil
				table.insert(savedParts, { part = child, color = child.Color, textureId = tex })
			end
		end

		-- Pass 2: stash clothing, layered clothing, BodyColors (which would otherwise overwrite split R15 colours), and CharacterMesh.
		for _, child in character:GetChildren() do
			if
				child:IsA("BodyColors")
				or child:IsA("CharacterMesh")
				or child:IsA("Shirt")
				or child:IsA("Pants")
				or child:IsA("ShirtGraphic")
				or isLayeredClothing(child)
			then
				local inst: Instance = child
				table.insert(stashed, { inst = inst, parent = character :: Instance })
				inst.Parent = stash
			end
		end

		-- Pass 3: paint R15 kit/socks/shoes and stash textures on painted parts; re-apply original skin colours on unpainted parts.
		for _, entry in savedParts do
			local p = entry.part
			local col: Color3? = if SHIRT_PARTS[p.Name]
				then shirtCol
				elseif SHORTS_PARTS[p.Name] then shortsCol
				elseif SOCKS_PARTS[p.Name] then socksCol
				elseif SHOE_PARTS[p.Name] then shoeCol
				else nil
			if col ~= nil then
				p.Color = col
				if p:IsA("MeshPart") and p.TextureID ~= "" then
					p.TextureID = ""
				end
				for _, sub in p:GetChildren() do
					if sub:IsA("SurfaceAppearance") or sub:IsA("Texture") or sub:IsA("Decal") then
						local subInst: Instance = sub
						table.insert(stashed, { inst = subInst, parent = p :: Instance })
						subInst.Parent = stash
					end
				end
			else
				p.Color = entry.color
			end
		end
	end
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
				d.CanTouch, d.CanQuery = false, false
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
		-- Restore clothing, BodyColors, SurfaceAppearances first, then R15 body part colours & textures.
		for _, entry in stashed do
			if entry.inst.Parent == stash and entry.parent.Parent ~= nil then
				entry.inst.Parent = entry.parent
			end
		end
		for _, entry in savedParts do
			if entry.part.Parent ~= nil then
				entry.part.Color = entry.color
				if entry.textureId ~= nil and entry.part:IsA("MeshPart") then
					entry.part.TextureID = entry.textureId
				end
			end
		end
		stash:Destroy()
		if hrp.Parent then
			hrp.Anchored = false
		end
		if humanoid.Parent then
			humanoid.WalkSpeed, humanoid.JumpPower, humanoid.JumpHeight = saved.walkSpeed, saved.jumpPower, saved.jumpHeight
		end
		if exit and hrp.Parent and humanoid.Health > 0 and reason ~= "playerLeft" then
			character:PivotTo(exit)
		end
		HeldRacket.suppress(player, false)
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
