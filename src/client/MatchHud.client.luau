--!strict
-- Match HUD: score and serve, your racket's strings, intact spares, shuttle condition, "New shuttle" and "Leave"
-- buttons, and the result card at the end. Everything shown comes from MatchState / MatchEnded (the server decides).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local Protocol = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MatchProtocol")) :: any
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local stateRemote = remotes:WaitForChild(Protocol.REMOTES.state) :: RemoteEvent
local endedRemote = remotes:WaitForChild(Protocol.REMOTES.ended) :: RemoteEvent
local requestRemote = remotes:WaitForChild(Protocol.REMOTES.request) :: RemoteFunction

-- same dark theme and accent as the shop
local C = {
	panel = Color3.fromRGB(24, 28, 37),
	card = Color3.fromRGB(35, 40, 53),
	disabled = Color3.fromRGB(29, 33, 43),
	line = Color3.fromRGB(56, 63, 81),
	text = Color3.fromRGB(236, 240, 247),
	muted = Color3.fromRGB(143, 152, 171),
	accent = Color3.fromRGB(255, 176, 46),
	onAccent = Color3.fromRGB(32, 22, 4),
	bad = Color3.fromRGB(226, 92, 105),
}
local BUTTON_H = 44 -- minimum touch target

local function make(class: string, props: { [string]: any }, parent: Instance?): any
	local inst: any = Instance.new(class)
	for k, v in props do
		inst[k] = v
	end
	inst.Parent = parent
	return inst
end

local function card(parent: Instance, props: { [string]: any }): any
	local f = make("Frame", props, parent)
	f.BackgroundColor3 = C.panel
	f.BackgroundTransparency = 0.12
	make("UICorner", { CornerRadius = UDim.new(0, 10) }, f)
	make("UIStroke", { Color = C.line, Thickness = 1 }, f)
	return f
end

local function text(parent: Instance, props: { [string]: any }): any
	local l = make("TextLabel", {
		BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextSize = 14, TextColor3 = C.text,
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Text = "",
	}, nil)
	for k, v in props do
		l[k] = v
	end
	l.Parent = parent
	return l
end

local function button(parent: Instance, label: string, props: { [string]: any }, onClick: () -> ()): any
	local b = make("TextButton", {
		Text = label, Font = Enum.Font.GothamBold, TextSize = 15, TextColor3 = C.text, AutoButtonColor = true,
		BackgroundColor3 = C.card, Size = UDim2.new(1, 0, 0, BUTTON_H),
	}, nil)
	for k, v in props do
		b[k] = v
	end
	b.Parent = parent
	make("UICorner", { CornerRadius = UDim.new(0, 10) }, b)
	make("UIStroke", { Color = C.line, Thickness = 1 }, b)
	b.Activated:Connect(onClick)
	return b
end

local function cap(s: string): string
	return string.upper(string.sub(s, 1, 1)) .. string.sub(s, 2)
end

local function gui(name: string, order: number): any
	return make("ScreenGui", { Name = name, ResetOnSpawn = false, DisplayOrder = order }, player:WaitForChild("PlayerGui"))
end

-- ---------- the match HUD ----------
local hud: any = nil
local render: ((view: any) -> ())? = nil
local matchId = ""
local endedId = ""
local mySide = "near"

local function build(): ((view: any) -> ())
	hud = gui("MatchHudGui", 3)
	-- the whole HUD scales on small landscape phones
	local root = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, hud)

	-- score, top centre
	local score = card(root, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 8), Size = UDim2.fromOffset(220, 84) })
	text(score, {
		Position = UDim2.fromOffset(12, 8), Size = UDim2.fromOffset(72, 14), Text = "YOU", TextSize = 12, Font = Enum.Font.GothamMedium,
		TextColor3 = C.muted, TextXAlignment = Enum.TextXAlignment.Center,
	})
	text(score, {
		Position = UDim2.new(1, -84, 0, 8), Size = UDim2.fromOffset(72, 14), Text = "OPP", TextSize = 12, Font = Enum.Font.GothamMedium,
		TextColor3 = C.muted, TextXAlignment = Enum.TextXAlignment.Center,
	})
	local yourScore = text(score, {
		Position = UDim2.fromOffset(12, 22), Size = UDim2.fromOffset(72, 38), Font = Enum.Font.GothamBold, TextSize = 34,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	local oppScore = text(score, {
		Position = UDim2.new(1, -84, 0, 22), Size = UDim2.fromOffset(72, 38), Font = Enum.Font.GothamBold, TextSize = 34,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	text(score, {
		Position = UDim2.fromOffset(84, 22), Size = UDim2.new(1, -168, 0, 38), Text = "-", Font = Enum.Font.GothamBold, TextSize = 28,
		TextColor3 = C.muted, TextXAlignment = Enum.TextXAlignment.Center,
	})
	local dotYou = make("Frame", { BackgroundColor3 = C.accent, Size = UDim2.fromOffset(10, 10), Position = UDim2.fromOffset(4, 11), Visible = false }, score)
	local dotOpp = make("Frame", { BackgroundColor3 = C.accent, Size = UDim2.fromOffset(10, 10), Position = UDim2.new(1, -14, 0, 11), Visible = false }, score)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, dotYou)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, dotOpp)
	local games = text(score, {
		Position = UDim2.fromOffset(0, 62), Size = UDim2.new(1, 0, 0, 16), TextSize = 12, TextColor3 = C.muted, TextXAlignment = Enum.TextXAlignment.Center,
	})
	local message = text(root, {
		AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 98), Size = UDim2.fromOffset(320, 22), Font = Enum.Font.GothamMedium,
		TextSize = 15, TextXAlignment = Enum.TextXAlignment.Center,
	})
	message.TextStrokeTransparency = 0.5

	-- gear, top left
	local gear = card(root, { Position = UDim2.fromOffset(12, 8), Size = UDim2.fromOffset(190, 100) })
	make("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, gear)
	local racketName = text(gear, { Size = UDim2.new(1, 0, 0, 20), Font = Enum.Font.GothamBold, TextSize = 15 })
	local strings = text(gear, { Position = UDim2.fromOffset(0, 22), Size = UDim2.new(1, 0, 0, 16), TextSize = 12, TextColor3 = C.muted })
	local spares = text(gear, { Position = UDim2.fromOffset(0, 42), Size = UDim2.new(1, 0, 0, 16), TextSize = 12, TextColor3 = C.muted })
	local shuttle = text(gear, { Position = UDim2.fromOffset(0, 62), Size = UDim2.new(1, 0, 0, 16), TextSize = 12, TextColor3 = C.muted })

	-- buttons, top right (the shop's coin card is hidden during a match)
	local right = make("Frame", {
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 8), Size = UDim2.fromOffset(150, 2 * BUTTON_H + 8 + 40),
		BackgroundTransparency = 1,
	}, root)
	local toast = text(right, {
		Position = UDim2.fromOffset(0, 2 * BUTTON_H + 12), Size = UDim2.new(1, 0, 0, 32), TextSize = 12, TextColor3 = C.muted,
		TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Right, TextYAlignment = Enum.TextYAlignment.Top, TextTruncate = Enum.TextTruncate.None,
	})
	local function say(msg: string)
		toast.Text = msg
		task.delay(3, function()
			if toast.Parent ~= nil and toast.Text == msg then
				toast.Text = ""
			end
		end)
	end
	local busy = false
	local function ask(kind: string): boolean
		if busy then
			return false
		end
		busy = true
		local ok, res = pcall(function()
			return requestRemote:InvokeServer({ kind = kind })
		end)
		busy = false
		if not ok or type(res) ~= "table" then
			say("No answer from the server")
			return false
		end
		if res.ok ~= true then
			say(if type(res.reason) == "string" then res.reason else "Not now")
			return false
		end
		return true
	end

	local canShuttle = false
	local newShuttle = button(right, "New shuttle", { Position = UDim2.fromOffset(0, 0) }, function()
		if canShuttle then
			ask("newShuttle")
		else
			say("Between points only")
		end
	end)
	local armed = 0
	local leave
	leave = button(right, "Leave", { Position = UDim2.fromOffset(0, BUTTON_H + 8) }, function()
		if armed > 0 and os.clock() < armed then
			armed = 0
			leave.Text = "Leave"
			ask("leave") -- the server ends the match and sends MatchEnded
			return
		end
		armed = os.clock() + 3
		leave.Text = "Tap again to leave"
		leave.TextColor3 = C.bad
		task.delay(3, function()
			if leave.Parent ~= nil and armed > 0 and os.clock() >= armed then
				armed = 0
				leave.Text = "Leave"
				leave.TextColor3 = C.text
			end
		end)
	end)
	if UserInputService.KeyboardEnabled and not UserInputService.TouchEnabled then
		text(root, {
			AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -8), Size = UDim2.fromOffset(420, 16), TextSize = 12,
			TextColor3 = C.muted, TextXAlignment = Enum.TextXAlignment.Center, Text = "Hold Ctrl to free the mouse for the buttons",
		})
	end

	return function(view: any)
		local side: string = view.you.side
		local other = if side == "near" then "far" else "near"
		local sc, gm = view.score, view.games
		yourScore.Text = tostring(sc[side])
		oppScore.Text = tostring(sc[other])
		games.Text = `Games {gm[side]} - {gm[other]}`
		dotYou.Visible = view.server == side
		dotOpp.Visible = view.server == other

		if view.phase == "waiting" then
			message.Text, message.TextColor3 = "Waiting for the match to start", C.muted
		elseif view.phase == "point" and view.lastPoint ~= nil then
			local mine = view.lastPoint.winner == side
			message.Text = `{if mine then "Point to you" else "Point to opponent"} - {cap(tostring(view.lastPoint.reason))}`
			message.TextColor3 = if mine then C.accent else C.text
		elseif view.phase == "serve" then
			message.Text, message.TextColor3 = if view.server == side then "Your serve" else "Opponent to serve", C.text
		else
			message.Text = ""
		end

		local r = view.racket
		if r == nil then
			racketName.Text, strings.Text, strings.TextColor3 = "Club loaner", "Courtline Standard", C.muted
		else
			racketName.Text = tostring(r.name)
			if r.broken then
				strings.Text, strings.TextColor3 = "Strings broken", C.bad
			else
				local pct = math.floor(r.condition + 0.5)
				strings.Text = `Strings {pct}%`
				strings.TextColor3 = if pct <= 25 then C.bad else C.muted
			end
		end
		spares.Text = `Spare rackets {view.spares}`
		local sh = math.floor(view.shuttle + 0.5)
		shuttle.Text = `Shuttle {sh}%`
		shuttle.TextColor3 = if sh <= 25 then C.bad else C.muted

		canShuttle = view.phase == "serve" or view.phase == "point"
		newShuttle.BackgroundColor3 = if canShuttle then C.card else C.disabled
		newShuttle.TextColor3 = if canShuttle then C.text else C.muted
	end
end

local function stop()
	if hud ~= nil then
		hud:Destroy() -- takes every button connection with it
	end
	hud, render = nil, nil
end

stateRemote.OnClientEvent:Connect(function(view: any)
	if type(view) ~= "table" or type(view.you) ~= "table" or view.matchId == endedId then
		return
	end
	if view.matchId ~= matchId then
		stop()
		matchId = view.matchId
	end
	mySide = if view.you.side == "far" then "far" else "near"
	if render == nil then
		render = build()
	end
	local draw = render
	if draw ~= nil then
		draw(view)
	end
end)

-- ---------- the result card ----------
endedRemote.OnClientEvent:Connect(function(result: any)
	stop()
	if type(result) ~= "table" then
		return
	end
	endedId, matchId = result.matchId, ""
	local g = gui("MatchResultGui", 6)
	local dim = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(6, 8, 12), BackgroundTransparency = 0.45, Active = true }, g)
	local panel = card(dim, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(320, 250) })
	panel.BackgroundTransparency = 0
	make("UIPadding", { PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 16), PaddingTop = UDim.new(0, 16), PaddingBottom = UDim.new(0, 16) }, panel)
	local won = result.won == true
	text(panel, {
		Size = UDim2.new(1, 0, 0, 40), Text = if won then "Victory" else "Defeat", Font = Enum.Font.GothamBold, TextSize = 32,
		TextColor3 = if won then C.accent else C.text, TextXAlignment = Enum.TextXAlignment.Center,
	})
	-- the result is in near/far terms: the last MatchState told which side we were; the score is shown yours first
	local sc, gm = result.score, result.games
	local side = mySide
	local other = if side == "near" then "far" else "near"
	text(panel, {
		Position = UDim2.fromOffset(0, 52), Size = UDim2.new(1, 0, 0, 36), Font = Enum.Font.GothamBold, TextSize = 28,
		Text = `{sc[side]} - {sc[other]}`, TextXAlignment = Enum.TextXAlignment.Center,
	})
	text(panel, {
		Position = UDim2.fromOffset(0, 92), Size = UDim2.new(1, 0, 0, 18), TextSize = 14, TextColor3 = C.muted,
		Text = `Games {gm[side]} - {gm[other]}`, TextXAlignment = Enum.TextXAlignment.Center,
	})
	text(panel, {
		Position = UDim2.fromOffset(0, 124), Size = UDim2.new(1, 0, 0, 26), Font = Enum.Font.GothamBold, TextSize = 20, TextColor3 = C.accent,
		Text = `+{math.floor(tonumber(result.coins) or 0)} coins`, TextXAlignment = Enum.TextXAlignment.Center,
	})
	button(panel, "Continue", {
		AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), BackgroundColor3 = C.accent, TextColor3 = C.onAccent,
	}, function()
		g:Destroy()
	end)
end)
