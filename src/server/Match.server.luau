--!strict
-- The "Play vs Bot" pad beside the court and the match remotes. One court, one session at a time: while a
-- player plays, the court's InUse attribute is set (the bot exhibition steps aside) and the pad reads "Court busy".
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MatchProtocol = require(Shared:WaitForChild("MatchProtocol")) :: any
local CourtView = require(script.Parent:WaitForChild("CourtView")) :: any
local MatchSession = require(script.Parent:WaitForChild("MatchSession")) :: any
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
local request = remote("RemoteFunction", R.request) :: RemoteFunction
if remotes:FindFirstChild("ProfileChanged") == nil then
	remote("RemoteEvent", "ProfileChanged")
end

local session: any = nil

-- ---------- the pad ----------
local pad = Instance.new("Part")
pad.Name = "PlayVsBotPad"
pad.Anchored = true
pad.Size = Vector3.new(7, 0.5, 7)
pad.Position = CourtView.padPosition
pad.Color = Color3.fromRGB(64, 176, 144)
pad.Material = Enum.Material.Neon
pad.Parent = workspace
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
text.Text = "Play vs Bot"
text.Parent = label
local prompt = Instance.new("ProximityPrompt")
prompt.Name = "PlayVsBot"
prompt.ActionText = "Play vs Bot"
prompt.ObjectText = "Singles to 15"
prompt.KeyboardKeyCode = Enum.KeyCode.E
prompt.RequiresLineOfSight = false
prompt.MaxActivationDistance = 12
prompt.Parent = pad

local function setBusy(busy: boolean)
	CourtView.folder:SetAttribute("InUse", busy)
	prompt.ObjectText = if busy then "Court busy" else "Singles to 15"
	text.Text = if busy then "Court busy" else "Play vs Bot"
end

prompt.Triggered:Connect(function(player: Player)
	if session ~= nil then
		return -- busy: the ObjectText already says so
	end
	local profile = PlayerData.get(player)
	if profile == nil then
		return
	end
	local ok, s = pcall(MatchSession.start, player, profile)
	if not ok then
		warn("MatchSession.start failed: " .. tostring(s))
		return
	end
	if s == nil then
		return -- no living character
	end
	session = s
	setBusy(true)
end)

-- ---------- the remotes ----------
input.OnServerEvent:Connect(function(player: Player, seq: any, raw: any)
	local s = session
	if s ~= nil and s.player == player then
		s.input(seq, raw) -- sanitizes and checks seq itself
	end
end)

request.OnServerInvoke = function(player: Player, req: any)
	local s = session
	if s == nil or s.player ~= player then
		return { ok = false, reason = "not in a match" }
	end
	local kind = if type(req) == "table" then req.kind else nil
	if kind == "newShuttle" then
		s.newShuttle()
		return { ok = true }
	elseif kind == "leave" then
		s.stop("leave")
		return { ok = true }
	end
	return { ok = false, reason = "bad request" }
end

RunService.Heartbeat:Connect(function(dt: number)
	local s = session
	if s == nil then
		return
	end
	local ok, err = pcall(s.step, dt)
	if not ok then -- never leave the court locked by a bug: end the session, the player keeps their coins
		warn("match step failed: " .. tostring(err))
		pcall(s.stop, "error")
	end
	if s.finished then
		session = nil
		setBusy(false)
	end
end)
