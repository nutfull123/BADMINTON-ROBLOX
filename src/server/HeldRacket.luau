--!strict
-- Holds the player's main racket in their right hand everywhere outside a court session (Gear spec §4).
-- Welded, massless, no collisions, no touch or query hits (never presses a pad), visible to everyone.
-- When Avatar.take takes a player onto a court, suppress(player, true) removes it; Avatar.release restores it.
local Players = game:GetService("Players")

local PlayerData = require(script.Parent:WaitForChild("PlayerData")) :: any
local RacketModel = require(script.Parent:WaitForChild("RacketModel")) :: any

local MODEL_NAME = "HeldRacket"
local IN_HAND = CFrame.new(0, -0.15, 0) * CFrame.Angles(-math.rad(65), 0, 0) * CFrame.Angles(0, math.rad(90), 0)

local suppressed: { [Player]: boolean } = {}
local currentKey: { [Player]: string } = {}
local currentModel: { [Player]: Model } = {}
local started = false

local HeldRacket = {}

local function racketKey(racketId: string, customDef: any?): string
	if racketId == "" then
		return ""
	end
	if customDef ~= nil and type(customDef) == "table" and type(customDef.colors) == "table" and type(customDef.colors.primary) == "table" then
		local p = customDef.colors.primary
		local a = customDef.colors.accent or p
		local g = customDef.colors.grip or p
		return `{racketId}:{p.r},{p.g},{p.b}|{a.r},{a.g},{a.b}|{g.r},{g.g},{g.b}`
	end
	return racketId
end

local function clearHeld(player: Player)
	local m = currentModel[player]
	if m ~= nil then
		currentModel[player] = nil
		if m.Parent ~= nil then
			m:Destroy()
		end
	end
	currentKey[player] = ""
	local char = player.Character
	if char ~= nil then
		local stray = char:FindFirstChild(MODEL_NAME)
		if stray ~= nil then
			stray:Destroy()
		end
	end
end

function HeldRacket.refresh(player: Player, profile: any?)
	if suppressed[player] then
		clearHeld(player)
		return
	end
	local char = player.Character
	if char == nil or char.Parent == nil then
		clearHeld(player)
		return
	end
	local prof = profile or PlayerData.get(player)
	if prof == nil or type(prof.bag) ~= "table" then
		clearHeld(player)
		return
	end
	local main = prof.bag.main
	if main == nil or type(main.racket) ~= "string" or main.racket == "" then
		clearHeld(player)
		return
	end
	local customDef = if type(prof.customRackets) == "table" then prof.customRackets[main.racket] else nil
	local wantKey = racketKey(main.racket, customDef)
	local existing = currentModel[player]
	if existing ~= nil and existing.Parent == char and currentKey[player] == wantKey then
		return
	end

	clearHeld(player)
	local hand = char:FindFirstChild("RightHand") or char:WaitForChild("RightHand", 5)
	if hand == nil or not hand:IsA("BasePart") or suppressed[player] or player.Character ~= char then
		return
	end
	local model = RacketModel.build(main.racket, CFrame.new(), customDef)
	model.Name = MODEL_NAME
	local grip = model.PrimaryPart :: BasePart
	model:PivotTo(hand.CFrame * IN_HAND * CFrame.Angles(0, 0, math.pi / 2))
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			if d ~= grip then
				local w = Instance.new("WeldConstraint")
				w.Part0, w.Part1 = grip, d
				w.Parent = d
			end
			d.Anchored = false
			d.Massless = true
			d.CanCollide = false
			d.CanTouch = false
			d.CanQuery = false
		end
	end
	local toHand = Instance.new("WeldConstraint")
	toHand.Part0, toHand.Part1 = hand, grip
	toHand.Parent = grip
	model.Parent = char
	currentModel[player] = model
	currentKey[player] = wantKey
end

function HeldRacket.suppress(player: Player, on: boolean)
	if on then
		suppressed[player] = true
		clearHeld(player)
	else
		suppressed[player] = nil
		task.spawn(HeldRacket.refresh, player, nil)
	end
end

local function watchPlayer(player: Player)
	player.CharacterAdded:Connect(function()
		currentModel[player] = nil
		currentKey[player] = ""
		task.spawn(HeldRacket.refresh, player, nil)
	end)
	if player.Character ~= nil then
		task.spawn(HeldRacket.refresh, player, nil)
	end
end

function HeldRacket.start()
	if started then
		return
	end
	started = true
	PlayerData.onLoaded(function(player: Player, profile: any)
		task.spawn(HeldRacket.refresh, player, profile)
	end)
	PlayerData.onChanged(function(player: Player, profile: any)
		task.spawn(HeldRacket.refresh, player, profile)
	end)
	Players.PlayerAdded:Connect(watchPlayer)
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		suppressed[player] = nil
		clearHeld(player)
		currentKey[player] = nil
	end)
end

return HeldRacket
