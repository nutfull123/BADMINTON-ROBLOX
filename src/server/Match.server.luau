--!strict
-- The "Play vs Bot" pad beside each court and the match remotes. One session per court at a time, a player in at
-- most one: while a player plays, the court's InUse attribute is set (court 1's bot exhibition steps aside) and its
-- pad reads "Court N busy".
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MatchProtocol = require(Shared:WaitForChild("MatchProtocol")) :: any
local CourtView = require(script.Parent:WaitForChild("CourtView")) :: any
local MatchSession = require(script.Parent:WaitForChild("MatchSession")) :: any
local OfficialsView = require(script.Parent:WaitForChild("OfficialsView")) :: any
local PlayerData = require(script.Parent:WaitForChild("PlayerData")) :: any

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

-- one session per court; a player is in at most one
local sessions: { [number]: any } = {}
local byPlayer: { [Player]: any } = {}

-- ---------- the pads, one per court ----------
local function addPad(h: any)
	local id = h.court.id
	local pad = Instance.new("Part")
	pad.Name = "PlayVsBotPad"
	pad.Anchored = true
	pad.Size = Vector3.new(6, 0.5, 6)
	pad.Position = h.padPosition
	pad.Color = Color3.fromRGB(64, 176, 144)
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
	prompt.Name = "PlayVsBot"
	prompt.ActionText = `Play vs Bot · {h.court.name}`
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 12
	prompt.Parent = pad

	local function setBusy(busy: boolean)
		h.folder:SetAttribute("InUse", busy)
		prompt.ObjectText = if busy then "Court busy" else "Singles to 15"
		text.Text = if busy then `{h.court.name} busy` else `Play vs Bot · Court {id}`
	end
	setBusy(false)

	prompt.Triggered:Connect(function(player: Player)
		if sessions[id] ~= nil or byPlayer[player] ~= nil then
			return -- busy, or the player is already in a match elsewhere
		end
		local profile = PlayerData.get(player)
		if profile == nil then
			return
		end
		local ok, s = pcall(MatchSession.start, player, profile, h)
		if not ok then
			warn("MatchSession.start failed: " .. tostring(s))
			return
		end
		if s == nil then
			return -- no living character
		end
		sessions[id], byPlayer[player] = s, s
		setBusy(true)
	end)

	RunService.Heartbeat:Connect(function(dt: number)
		local s = sessions[id]
		if s == nil then
			return
		end
		local stepOk, err = pcall(s.step, dt)
		if not stepOk then -- never leave the court locked by a bug: end the session, the player keeps their coins
			warn("match step failed: " .. tostring(err))
			pcall(s.stop, "error")
		end
		if s.finished then
			sessions[id], byPlayer[s.player] = nil, nil
			setBusy(false)
		end
	end)
end
for _, h in CourtView.handles do
	addPad(h)
	OfficialsView.build(h) -- the umpire, judges and coaches of every court, from the start
end

-- ---------- the remotes ----------
input.OnServerEvent:Connect(function(player: Player, seq: any, raw: any)
	local s = byPlayer[player]
	if s ~= nil then
		s.input(seq, raw) -- sanitizes and checks seq itself
	end
end)

request.OnServerInvoke = function(player: Player, req: any)
	local s = byPlayer[player]
	if s == nil then
		return { ok = false, reason = "not in a match" }
	end
	local kind = if type(req) == "table" then req.kind else nil
	if kind == "newShuttle" then
		s.newShuttle()
		return { ok = true }
	elseif kind == "challenge" then
		local ok, reason = s.challenge()
		return { ok = ok, reason = reason }
	elseif kind == "leave" then
		s.stop("leave")
		return { ok = true }
	end
	return { ok = false, reason = "bad request" }
end
