--!strict
-- The "Play" (court lobby, CourtLobby.server) and "Practice with Coach" pads beside each court and the match remotes. One session (a match or
-- a practice, the same methods) per court at a time, a player in at most one (Courts): while a court is claimed, its
-- InUse attribute is set (court 1's bot exhibition steps aside) and both pads read "Court N busy".
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MatchProtocol = require(Shared:WaitForChild("MatchProtocol")) :: any
local CourtView = require(script.Parent:WaitForChild("CourtView")) :: any
local Courts = require(script.Parent:WaitForChild("Courts")) :: any
local OfficialsView = require(script.Parent:WaitForChild("OfficialsView")) :: any
local PlayerData = require(script.Parent:WaitForChild("PlayerData")) :: any
local PracticeSession = require(script.Parent:WaitForChild("PracticeSession")) :: any
local Venue = require(Shared:WaitForChild("Venue")) :: any

-- Shop.server creates ReplicatedStorage.Remotes (and ProfileChanged) unconditionally and cannot be edited here, so
-- wait for it instead of making a second folder; make one only if the shop is not in this place.
local remotes = ReplicatedStorage:WaitForChild("Remotes", 10)
if remotes == nil then
	remotes = Instance.new("Folder")
	remotes.Name = "Remotes"
	remotes.Parent = ReplicatedStorage
end
local R = MatchProtocol.REMOTES
local function remote(className: string, name: string): Instance
	local r = Instance.new(className)
	r.Name = name
	r.Parent = remotes
	return r
end
local input = remote("UnreliableRemoteEvent", R.input) :: UnreliableRemoteEvent
remote("RemoteEvent", R.state)
remote("RemoteEvent", R.ended)
remote("RemoteEvent", R.review)
local request = remote("RemoteFunction", R.request) :: RemoteFunction
if remotes:FindFirstChild("ProfileChanged") == nil then
	remote("RemoteEvent", "ProfileChanged")
end

-- the session per court and the player routing live in Courts (other systems start sessions there too)

-- ---------- the pads, two per court: "Play" (opens the lobby) and "Practice with Coach" ----------
type Pad = { setBusy: (busy: boolean) -> () }

-- A glowing pad with a floating label and a ProximityPrompt; `start` is called when a free court is triggered (it
-- returns the session to claim the court for, or nil when it handled the trigger itself or there is nothing to start).
local function makePad(h: any, name: string, position: Vector3, color: Color3, action: string, idleText: string, idleLabel: string, start: (player: Player) -> any): Pad
	local pad = Instance.new("Part")
	pad.Name = name
	pad.Anchored = true
	pad.Size = Vector3.new(Venue.PAD_M * Venue.SCALE, 0.2, Venue.PAD_M * Venue.SCALE)
	pad.Position = position
	pad.Color = color
	pad.Material = Enum.Material.Neon
	pad.Parent = h.folder
	-- the label is painted on the pad (no floating text in the players' view); the prompt shows up close
	local label = Instance.new("SurfaceGui")
	label.Face = Enum.NormalId.Top
	label.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	label.PixelsPerStud = 50
	label.LightInfluence = 0
	label.Parent = pad
	local text = Instance.new("TextLabel")
	text.AnchorPoint = Vector2.new(0.5, 0.5)
	text.Position = UDim2.fromScale(0.5, 0.5)
	text.Size = UDim2.fromScale(0.9, 0.4)
	text.BackgroundTransparency = 1
	text.TextColor3 = Color3.fromRGB(16, 20, 28)
	text.Font = Enum.Font.GothamBlack
	text.TextScaled = true
	text.Parent = label
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = name
	prompt.ActionText = `{action} · {h.court.name}`
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 12
	prompt.Parent = pad

	prompt.Triggered:Connect(function(player: Player)
		if Courts.sessionAt(h.court.id) ~= nil or Courts.sessionOf(player) ~= nil then
			return -- busy, or the player is already in a match elsewhere
		end
		local ok, s = pcall(start, player)
		if not ok then
			warn(`{name} start failed: {tostring(s)}`)
			return
		end
		if s == nil then
			return -- no living character
		end
		if not Courts.claim(h.court.id, s) then
			pcall(s.stop, "error")
		end
	end)
	return {
		setBusy = function(busy: boolean)
			prompt.ObjectText = if busy then "Court busy" else idleText
			text.Text = if busy then "BUSY" else idleLabel
		end,
	}
end

local function addPads(h: any)
	local id = h.court.id
	local pads: { Pad } = {}
	local function setBusy(busy: boolean)
		for _, p in pads do
			p.setBusy(busy)
		end
	end
	local practice = Venue.SPOTS_M.practicePad
	local practicePos = Vector3.new(h.court.x + practice.x * Venue.SCALE, 0.2, h.court.z + practice.z * Venue.SCALE)
	table.insert(pads, makePad(h, "PlayVsBotPad", h.padPosition, Color3.fromRGB(64, 176, 144), "Play", "Friends or bot", "PLAY", function(player: Player): any
		-- the pad opens the court's lobby (CourtLobby.server seats the player; a lone player starts vs a bot from there)
		local lobbyOpen = script.Parent:FindFirstChild("LobbyOpen") :: BindableEvent?
		if lobbyOpen ~= nil then
			lobbyOpen:Fire(player, id)
		end
		return nil
	end))
	table.insert(pads, makePad(h, "PracticePad", practicePos, Color3.fromRGB(255, 176, 46), "Practice with Coach", "Eight drills, no score", "PRACTICE", function(player: Player): any
		return PracticeSession.start(player, PlayerData.get(player), h) -- a profile is only needed for the racket
	end))
	setBusy(false)

	Courts.onChanged(function(courtId: number, busy: boolean)
		if courtId == id then
			setBusy(busy)
		end
	end)
end
for _, h in CourtView.handles do
	addPads(h)
	OfficialsView.build(h) -- the umpire, judges and coaches of every court, from the start
end

-- ---------- the remotes ----------
input.OnServerEvent:Connect(function(player: Player, seq: any, raw: any)
	local s = Courts.sessionOf(player)
	if s ~= nil then
		s.input(player, seq, raw) -- sanitizes and checks seq itself
	end
end)

request.OnServerInvoke = function(player: Player, req: any)
	local s = Courts.sessionOf(player)
	if s == nil then
		return { ok = false, reason = "not in a match" }
	end
	local kind = if type(req) == "table" then req.kind else nil
	if kind == "newShuttle" then
		s.newShuttle(player)
		return { ok = true }
	elseif kind == "challenge" then
		local ok, reason = s.challenge(player)
		return { ok = ok, reason = reason }
	elseif kind == "skip" then
		if s.skip == nil then
			return { ok = false, reason = "only in practice" }
		end
		s.skip(player)
		return { ok = true }
	elseif kind == "leave" then
		s.leave(player)
		return { ok = true }
	end
	return { ok = false, reason = "bad request" }
end
