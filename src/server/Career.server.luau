--!strict
-- Career mode, server side: the Career Desk kiosk (a ProximityPrompt named "OpenCareer" in workspace.CareerDesk) and
-- CareerAction, the only way a client changes its character, tournament or career. Everything is checked in CareerFlow
-- (pure, tested); results come from the match the server ran (MatchSession onEnd), never from the client.
-- CareerChanged (server -> client) carries the state after a match ends: { state, report?, notice? }.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CareerFlow = require(Shared:WaitForChild("CareerFlow")) :: any
local Courts = require(script.Parent:WaitForChild("Courts")) :: any
local MatchSession = require(script.Parent:WaitForChild("MatchSession")) :: any
local PlayerData = require(script.Parent:WaitForChild("PlayerData")) :: any

local remotes = ReplicatedStorage:WaitForChild("Remotes", 10)
if remotes == nil then
	remotes = Instance.new("Folder")
	remotes.Name = "Remotes"
	remotes.Parent = ReplicatedStorage
end
local function remote(className: string, name: string): Instance
	local r = remotes:FindFirstChild(name) or Instance.new(className)
	r.Name = name
	r.Parent = remotes
	return r
end
local careerAction = remote("RemoteFunction", "CareerAction") :: RemoteFunction
local careerChanged = remote("RemoteEvent", "CareerChanged") :: RemoteEvent
local profileChanged = remote("RemoteEvent", "ProfileChanged") :: RemoteEvent

-- ---------- the kiosk: in the covered walkway between the arena doorway (z = 55) and the shop (z = 62), on the east side ----------
local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name, p.Size, p.CFrame, p.Color, p.Material = name, size, cf, color, material
	p.Anchored = true
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function buildDesk()
	local desk = Instance.new("Model")
	desk.Name = "CareerDesk"
	local x, z, floor = 5.2, 58.5, 0.16 -- the Pavement's top is at y = 0.16; the desk faces the walkway centre (-x)
	local wood, slate, amber = Color3.fromRGB(154, 108, 72), Color3.fromRGB(48, 54, 62), Color3.fromRGB(255, 176, 46)
	local body = part(desk, "Counter", Vector3.new(1.8, 3.2, 3.4), CFrame.new(x, floor + 1.6, z), wood, Enum.Material.Wood)
	part(desk, "CounterTop", Vector3.new(2.3, 0.3, 3.9), CFrame.new(x - 0.2, floor + 3.35, z), Color3.fromRGB(244, 240, 232), Enum.Material.Marble)
	local board = part(desk, "Board", Vector3.new(0.4, 3, 4.4), CFrame.new(x + 0.8, floor + 5.5, z), slate, Enum.Material.SmoothPlastic)
	part(desk, "BoardPostA", Vector3.new(0.3, 3.6, 0.3), CFrame.new(x + 0.8, floor + 5.3, z - 1.9), slate, Enum.Material.Metal)
	part(desk, "BoardPostB", Vector3.new(0.3, 3.6, 0.3), CFrame.new(x + 0.8, floor + 5.3, z + 1.9), slate, Enum.Material.Metal)
	part(desk, "BoardTrim", Vector3.new(0.5, 0.25, 4.6), CFrame.new(x + 0.78, floor + 7.1, z), amber, Enum.Material.SmoothPlastic)
	local sg = Instance.new("SurfaceGui")
	sg.Face = Enum.NormalId.Left -- the -x face, towards the walkway
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 40
	sg.Parent = board
	local function line(text: string, y: number, h: number, font: Enum.Font, color: Color3)
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Position, l.Size = UDim2.fromScale(0.03, y), UDim2.fromScale(0.94, h)
		l.Font, l.Text, l.TextColor3, l.TextScaled = font, text, color, true
		l.Parent = sg
	end
	line("CAREER DESK", 0.1, 0.5, Enum.Font.GothamBlack, Color3.fromRGB(248, 250, 252))
	line("TOURNAMENTS · CHARACTER", 0.64, 0.24, Enum.Font.GothamMedium, Color3.fromRGB(240, 206, 120))
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "OpenCareer"
	prompt.ActionText = "Open career"
	prompt.ObjectText = "Career Desk"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 10
	prompt.Parent = body
	desk.PrimaryPart = body
	desk.Parent = workspace
end
buildDesk()

-- ---------- state sent to the client ----------
type Active = { session: any, courtId: number, tournament: any, report: any?, notice: string? }
local active: { [Player]: Active } = {}

local function stateOf(player: Player, profile: any): any
	local plan = CareerFlow.plan(profile)
	local nextMatch: any = nil
	if plan ~= nil then
		local names: { string } = {}
		for _, pl in plan.match.opponent.players do
			table.insert(names, pl.name)
		end
		nextMatch = {
			roundName = plan.match.roundName,
			format = plan.match.format,
			botLevel = plan.match.botLevel,
			opponents = names,
			partner = if plan.match.partner then plan.match.partner.name else nil,
		}
	end
	local career = profile.career or { unlocked = 1, best = {} }
	return {
		character = profile.character,
		budget = CareerFlow.budget(profile),
		career = { unlocked = career.unlocked, best = career.best },
		tournament = profile.tournament,
		nextMatch = nextMatch,
		inMatch = active[player] ~= nil or Courts.sessionOf(player) ~= nil,
		coins = profile.coins,
	}
end

local function reply(player: Player, ok: boolean, reason: string?, profile: any?): any
	local p = profile or PlayerData.get(player)
	return { ok = ok, reason = reason, state = if p then stateOf(player, p) else nil }
end

local function commit(player: Player, profile: any)
	PlayerData.set(player, profile)
	profileChanged:FireClient(player, profile)
end

-- ---------- a career match ----------
local function onMatchEnd(player: Player, snapshot: any, result: any)
	local entry = active[player]
	if entry == nil then
		return
	end
	local profile = PlayerData.get(player)
	if not result.finished or result.winner == nil then
		if result.reason == "error" or result.reason == nil then
			entry.notice = "The match was not finished, so nothing was recorded. Play it again from the Career Desk."
			return
		end
		-- walking off, resetting or leaving the game forfeits: otherwise a losing match could be quit and replayed
		if profile == nil or profile.tournament ~= snapshot then
			return
		end
		local r, report = CareerFlow.abandon(profile)
		if r.ok then
			commit(player, r.profile)
			entry.report = report
			entry.notice = "You left the match, so the tournament counts as abandoned."
		end
		return
	end
	if profile == nil or profile.tournament ~= snapshot then
		return
	end
	local mine = result.players[1]
	if mine == nil then
		return
	end
	local r, report = CareerFlow.applyResult(profile, result.winner == mine.side, CareerFlow.scoreString(result, mine.side))
	if not r.ok then
		warn(`Career: could not record a result for {player.Name}: {tostring(r.reason)}`)
		entry.notice = "The result could not be recorded."
		return
	end
	commit(player, r.profile)
	entry.report = report
end

-- When the court is released (the players are back at the exit) the client gets the new state and the result card.
Courts.onChanged(function(_courtId: number, busy: boolean, session: any)
	if busy then
		return
	end
	for player, entry in active do
		if entry.session == session then
			active[player] = nil
			local profile = PlayerData.get(player)
			if profile ~= nil and player.Parent == Players then
				careerChanged:FireClient(player, { state = stateOf(player, profile), report = entry.report, notice = entry.notice })
			end
		end
	end
end)

local function play(player: Player, profile: any): any
	if active[player] ~= nil or Courts.sessionOf(player) ~= nil then
		return reply(player, false, "you are already in a match", profile)
	end
	local plan = CareerFlow.plan(profile)
	if plan == nil then
		return reply(player, false, "there is no match to play", profile)
	end
	local courtId = Courts.freeCourt()
	if courtId == nil then
		return reply(player, false, "every court is busy, try again in a moment", profile)
	end
	local snapshot = profile.tournament
	local started, session = pcall(MatchSession.start, {
		court = Courts.handle(courtId),
		format = plan.format,
		doubles = plan.doubles,
		botLevel = plan.botLevel,
		humans = { { player = player, side = "near", slot = 1 } },
		botNames = plan.botNames,
		stats = plan.stats,
		rewards = false, -- the career pays at the end of the tournament
		resultCard = false, -- the career card shows the result
		onEnd = function(result: any)
			onMatchEnd(player, snapshot, result)
		end,
	})
	if not started then
		warn(`Career: MatchSession.start failed: {tostring(session)}`)
		session = nil
	end
	if session == nil then
		return reply(player, false, "could not start the match (no living character?)", profile)
	end
	active[player] = { session = session, courtId = courtId, tournament = snapshot, report = nil, notice = nil }
	if not Courts.claim(courtId, session) then
		active[player] = nil
		pcall(session.stop, "error")
		return reply(player, false, "that court was taken, try again", profile)
	end
	return reply(player, true, nil, profile)
end

-- ---------- the requests ----------
local MAX_CALLS, WINDOW = 4, 1 -- per player per second
local calls: { [Player]: { number } } = {}
local function rateLimited(player: Player): boolean
	local now = os.clock()
	local log = calls[player] or {}
	calls[player] = log
	while #log > 0 and now - log[1] > WINDOW do
		table.remove(log, 1)
	end
	if #log >= MAX_CALLS then
		return true
	end
	table.insert(log, now)
	return false
end

careerAction.OnServerInvoke = function(player: Player, action: any, args: any)
	local profile = PlayerData.get(player)
	if profile == nil then
		return { ok = false, reason = "loading", state = nil }
	end
	if rateLimited(player) then
		return reply(player, false, "too fast, try again", profile)
	end
	if type(action) ~= "string" or (args ~= nil and type(args) ~= "table") then
		return reply(player, false, "bad request", profile)
	end
	local a: { [string]: any } = args or {}
	if action == "get" then
		return reply(player, true, nil, profile)
	end
	if active[player] ~= nil or Courts.sessionOf(player) ~= nil then
		return reply(player, false, "finish your match first", profile) -- nothing about the career changes during a match
	end
	local result: any
	if action == "create" then
		result = CareerFlow.createCharacter(profile, player.DisplayName, a.spec)
	elseif action == "stats" then
		result = CareerFlow.updateStats(profile, a.spec)
	elseif action == "enter" then
		result = CareerFlow.enter(profile, a.tier, a.event, Random.new():NextInteger(1, 2 ^ 31 - 1))
	elseif action == "abandon" then
		local r, report = CareerFlow.abandon(profile)
		result = r
		if r.ok then
			commit(player, r.profile)
			local out = reply(player, true, nil, r.profile)
			out.report = report
			return out
		end
	elseif action == "play" then
		return play(player, profile)
	else
		return reply(player, false, "unknown action", profile)
	end
	if result.ok then
		commit(player, result.profile)
	end
	return reply(player, result.ok, result.reason, result.profile)
end

Players.PlayerRemoving:Connect(function(player: Player)
	calls[player] = nil
	active[player] = nil
end)
