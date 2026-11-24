--!strict
-- The "Play vs Bot" and "Practice with Coach" pads beside each court and the match remotes. One session (a match or
-- a practice, the same methods) per court at a time, a player in at most one: while a player plays, the court's InUse
-- attribute is set (court 1's bot exhibition steps aside) and both pads read "Court N busy".
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MatchProtocol = require(Shared:WaitForChild("MatchProtocol")) :: any
local CourtView = require(script.Parent:WaitForChild("CourtView")) :: any
local MatchSession = require(script.Parent:WaitForChild("MatchSession")) :: any
local OfficialsView = require(script.Parent:WaitForChild("OfficialsView")) :: any
local PlayerData = require(script.Parent:WaitForChild("PlayerData")) :: any
local PracticeSession = require(script.Parent:WaitForChild("PracticeSession")) :: any
local Rules = require(Shared:WaitForChild("Rules")) :: any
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

-- one session per court; a player is in at most one (a match may have several, and a player who left it is dropped here)
local sessions: { [number]: any } = {}
local byPlayer: { [Player]: any } = {}

-- ---------- the pads, two per court: "Play vs Bot" and "Practice with Coach" ----------
type Pad = { setBusy: (busy: boolean) -> () }

-- A glowing pad with a floating label and a ProximityPrompt; `start` is called when a free court is triggered.
local function makePad(h: any, name: string, position: Vector3, color: Color3, action: string, idleText: string, idleLabel: string, start: (player: Player) -> any, onStarted: () -> ()): Pad
	local pad = Instance.new("Part")
	pad.Name = name
	pad.Anchored = true
	pad.Size = Vector3.new(6, 0.5, 6)
	pad.Position = position
	pad.Color = color
	pad.Material = Enum.Material.Neon
	pad.Parent = h.folder
	local label = Instance.new("BillboardGui")
	label.Size = UDim2.fromOffset(220, 50)
	label.StudsOffset = Vector3.new(0, 4, 0)
	label.AlwaysOnTop = true
	label.Parent = pad
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 0.4
	text.BackgroundColor3 = Color3.new(0, 0, 0)
	text.TextColor3 = Color3.new(1, 1, 1)
	text.Font = Enum.Font.GothamBold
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
		if sessions[h.court.id] ~= nil or byPlayer[player] ~= nil then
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
		sessions[h.court.id], byPlayer[player] = s, s
		onStarted()
	end)
	return {
		setBusy = function(busy: boolean)
			prompt.ObjectText = if busy then "Court busy" else idleText
			text.Text = if busy then `{h.court.name} busy` else idleLabel
		end,
	}
end

local function addPads(h: any)
	local id = h.court.id
	local pads: { Pad } = {}
	local function setBusy(busy: boolean)
		h.folder:SetAttribute("InUse", busy)
		for _, p in pads do
			p.setBusy(busy)
		end
	end
	local function started()
		setBusy(true)
	end
	local practice = Venue.SPOTS_M.practicePad
	local practicePos = Vector3.new(h.court.x + practice.x * Venue.SCALE, 0.35, h.court.z + practice.z * Venue.SCALE)
	table.insert(pads, makePad(h, "PlayVsBotPad", h.padPosition, Color3.fromRGB(64, 176, 144), "Play vs Bot", "Singles to 15", `Play vs Bot · Court {id}`, function(player: Player): any
		local profile = PlayerData.get(player)
		if profile == nil then
			return nil
		end
		return MatchSession.start({
			court = h,
			format = Rules.FORMAT_1X15,
			doubles = false,
			botLevel = "medium",
			humans = { { player = player, side = "near", slot = 1 } },
			rewards = true,
		})
	end, started))
	table.insert(pads, makePad(h, "PracticePad", practicePos, Color3.fromRGB(255, 176, 46), "Practice with Coach", "Eight drills, no score", `Practice with Coach · Court {id}`, function(player: Player): any
		return PracticeSession.start(player, PlayerData.get(player), h) -- a profile is only needed for the racket
	end, started))
	setBusy(false)

	RunService.Heartbeat:Connect(function(dt: number)
		local s = sessions[id]
		if s == nil then
			return
		end
		local stepOk, err = pcall(s.step, dt)
		if not stepOk then -- never leave the court locked by a bug: end the session, the players keep their coins
			warn("match step failed: " .. tostring(err))
			pcall(s.stop, "error")
		end
		for p, theirs in byPlayer do
			if theirs == s and (s.finished or not s.has(p)) then -- the session ended, or this player left it
				byPlayer[p] = nil
			end
		end
		if s.finished then
			sessions[id] = nil
			setBusy(false)
		end
	end)
end
for _, h in CourtView.handles do
	addPads(h)
	OfficialsView.build(h) -- the umpire, judges and coaches of every court, from the start
end

-- ---------- the remotes ----------
input.OnServerEvent:Connect(function(player: Player, seq: any, raw: any)
	local s = byPlayer[player]
	if s ~= nil then
		s.input(player, seq, raw) -- sanitizes and checks seq itself
	end
end)

request.OnServerInvoke = function(player: Player, req: any)
	local s = byPlayer[player]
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
