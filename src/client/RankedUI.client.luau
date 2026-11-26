--!strict
-- Ranked play screen. Opens when the player triggers the "OpenRanked" ProximityPrompt on workspace.RankedKiosk:
-- three tabs (Play: ratings, queue, party; Leaderboard: top 100 per mode; Rooms: create or join a private room).
-- A status strip at the top follows what the servers report through RankedChanged: searching, teleporting, a party
-- invite, waiting for players in a reserved match server, the room lobby (code, roster, Start for the host), the
-- result with the rating change, or a cancellation. Ranked.server and ReservedMatch.server decide everything; this
-- script only shows their state and asks for actions. Mouse, touch and gamepad (44 px targets).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local ContextActionService = game:GetService("ContextActionService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local rankedAction = remotes:WaitForChild("RankedAction", 30) :: RemoteFunction?
local rankedChanged = remotes:WaitForChild("RankedChanged", 30) :: RemoteEvent?
local roomAction = remotes:WaitForChild("RoomAction", 30) :: RemoteFunction?
if rankedAction == nil or rankedChanged == nil or roomAction == nil then
	return -- the server scripts are not in this place
end

-- ---------- theme (the shop's and the career's) ----------
local C = {
	dim = Color3.fromRGB(6, 8, 12),
	panel = Color3.fromRGB(24, 28, 37),
	card = Color3.fromRGB(35, 40, 53),
	disabled = Color3.fromRGB(29, 33, 43),
	line = Color3.fromRGB(56, 63, 81),
	text = Color3.fromRGB(236, 240, 247),
	muted = Color3.fromRGB(143, 152, 171),
	accent = Color3.fromRGB(255, 176, 46),
	onAccent = Color3.fromRGB(32, 22, 4),
	bad = Color3.fromRGB(226, 92, 105),
	good = Color3.fromRGB(96, 200, 140),
	teal = Color3.fromRGB(64, 176, 144),
}
local PAD, GAP, BUTTON_H = 12, 8, 44
local MODES = { "1v1", "2v2" }
local MODE_NAME: { [string]: string } = { ["1v1"] = "Singles (1v1)", ["2v2"] = "Doubles (2v2)" }
local TIER_COLOR: { [string]: Color3 } = {
	Bronze = Color3.fromRGB(205, 140, 90),
	Silver = Color3.fromRGB(190, 198, 210),
	Gold = Color3.fromRGB(255, 200, 70),
	Platinum = Color3.fromRGB(120, 220, 214),
	Diamond = Color3.fromRGB(130, 170, 255),
}

local function make(class: string, props: { [string]: any }, parent: Instance?): any
	local inst: any = Instance.new(class)
	for k, v in props do
		inst[k] = v
	end
	inst.Parent = parent
	return inst
end

local function corner(parent: Instance, r: number)
	make("UICorner", { CornerRadius = UDim.new(0, r) }, parent)
end

local function stroke(parent: Instance, color: Color3, thickness: number): any
	return make("UIStroke", { Color = color, Thickness = thickness, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, parent)
end

local function padding(parent: Instance, p: number)
	local u = UDim.new(0, p)
	make("UIPadding", { PaddingLeft = u, PaddingRight = u, PaddingTop = u, PaddingBottom = u }, parent)
end

local function label(parent: Instance, text: string, size: number, color: Color3, font: Enum.Font?, props: { [string]: any }?): any
	local l = make("TextLabel", {
		BackgroundTransparency = 1, Text = text, TextSize = size, TextColor3 = color, Font = font or Enum.Font.Gotham,
		TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true, Size = UDim2.new(1, 0, 0, size + 4),
		AutomaticSize = Enum.AutomaticSize.Y,
	}, nil)
	if props then
		if props.Size ~= nil and props.AutomaticSize == nil then
			l.AutomaticSize = Enum.AutomaticSize.None
		end
		for k, v in props do
			l[k] = v
		end
	end
	l.Parent = parent
	return l
end

local function tweenTo(inst: Instance, props: { [string]: any }, t: number?)
	TweenService:Create(inst, TweenInfo.new(t or 0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props):Play()
end

-- a button: accent fill when `primary`, greyed out and inert when not `enabled`
local function button(parent: Instance, text: string, onClick: () -> (), props: { [string]: any }?, primary: boolean?, enabled: boolean?): any
	local on = enabled ~= false
	local btn = make("TextButton", {
		Text = text, Font = Enum.Font.GothamBold, TextSize = 14, AutoButtonColor = false, TextTruncate = Enum.TextTruncate.AtEnd,
		Size = UDim2.new(0, 120, 0, BUTTON_H),
	}, nil)
	if props then
		for k, v in props do
			btn[k] = v
		end
	end
	btn.Parent = parent
	corner(btn, 10)
	local st = stroke(btn, if primary and on then C.accent else C.line, 1)
	local base = if primary then C.accent else C.card
	local function paint(mode: string)
		if not on then
			btn.BackgroundColor3, btn.TextColor3, btn.TextTransparency = C.disabled, C.text, 0.55
			return
		end
		btn.TextTransparency = 0
		btn.TextColor3 = if primary then C.onAccent else C.text
		btn.BackgroundColor3 = if mode == "hover" then base:Lerp(Color3.new(1, 1, 1), 0.1) elseif mode == "press" then base:Lerp(Color3.new(0, 0, 0), 0.2) else base
		st.Color = if primary then C.accent else C.line
	end
	paint("idle")
	btn.MouseEnter:Connect(function()
		paint("hover")
	end)
	btn.MouseLeave:Connect(function()
		paint("idle")
	end)
	btn.MouseButton1Down:Connect(function()
		paint("press")
	end)
	btn.MouseButton1Up:Connect(function()
		paint("idle")
	end)
	btn.Activated:Connect(function()
		if on then
			onClick()
		end
	end)
	return btn
end

-- ---------- gui skeleton ----------
local gui = make("ScreenGui", {
	Name = "RankedGui", ResetOnSpawn = false, DisplayOrder = 12, IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, player:WaitForChild("PlayerGui"))

local open = false
local setOpen: (boolean) -> () = function() end

local dim = make("TextButton", {
	Text = "", AutoButtonColor = false, BackgroundColor3 = C.dim, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false,
}, gui)
dim.Activated:Connect(function()
	setOpen(false)
end)

local panel = make("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.94, 0.9),
	BackgroundColor3 = C.panel, Active = true,
}, dim)
make("UISizeConstraint", { MaxSize = Vector2.new(720, 600), MinSize = Vector2.new(300, 240) }, panel)
corner(panel, 14)
stroke(panel, C.line, 1)
padding(panel, PAD)
local openScale = make("UIScale", { Scale = 0.92 }, panel)

local header = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, BUTTON_H) }, panel)
label(header, "Ranked", 22, C.text, Enum.Font.GothamBold, { Size = UDim2.new(0.4, 0, 1, 0), TextYAlignment = Enum.TextYAlignment.Center })
local closeBtn = button(header, "X", function()
	setOpen(false)
end, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.fromOffset(BUTTON_H, BUTTON_H), TextSize = 18 })

local tabBar = make("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, BUTTON_H + GAP), Size = UDim2.new(1, 0, 0, BUTTON_H) }, panel)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, GAP) }, tabBar)

local body = make("ScrollingFrame", {
	BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 5, ScrollBarImageColor3 = C.line,
	AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.Y,
	Position = UDim2.fromOffset(0, 2 * BUTTON_H + 2 * GAP), Size = UDim2.new(1, 0, 1, -(2 * BUTTON_H + 2 * GAP)),
}, panel)
make("UIListLayout", { Padding = UDim.new(0, GAP), SortOrder = Enum.SortOrder.LayoutOrder }, body)
make("UIPadding", { PaddingRight = UDim.new(0, 10) }, body)

-- toast: errors and confirmations, never an alert
local toastBox = make("CanvasGroup", {
	AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -24), AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.new(),
	BackgroundColor3 = C.card, GroupTransparency = 1, Visible = false, ZIndex = 30,
}, gui)
corner(toastBox, 10)
local toastStroke = stroke(toastBox, C.accent, 1)
make("UIPadding", { PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 16), PaddingTop = UDim.new(0, 10), PaddingBottom = UDim.new(0, 10) }, toastBox)
local toastText = label(toastBox, "", 14, C.text, Enum.Font.GothamMedium, { AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.new() })
make("UISizeConstraint", { MaxSize = Vector2.new(520, math.huge) }, toastBox)
local toastToken = 0
local function toast(msg: string, isError: boolean)
	toastToken += 1
	local mine = toastToken
	toastText.Text = msg
	toastStroke.Color = if isError then C.bad else C.accent
	toastBox.Visible = true
	tweenTo(toastBox, { GroupTransparency = 0 }, 0.15)
	task.delay(3.2, function()
		if toastToken == mine then
			tweenTo(toastBox, { GroupTransparency = 1 }, 0.25)
			task.delay(0.26, function()
				if toastToken == mine then
					toastBox.Visible = false
				end
			end)
		end
	end)
end

-- the status strip: top centre, always on top of the game
local strip = make("Frame", {
	AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 12), AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.new(0.92, 0, 0, 0),
	BackgroundColor3 = C.panel, Visible = false, ZIndex = 25,
}, gui)
make("UISizeConstraint", { MaxSize = Vector2.new(460, math.huge) }, strip)
corner(strip, 12)
stroke(strip, C.teal, 1)
padding(strip, 12)
make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Center }, strip)

-- ---------- state ----------
local state: any = nil -- what Ranked.server last sent for the kiosk
local tab = "play" -- "play" | "board" | "rooms"
local boardMode = "1v1"
local roomMode = "1v1"
local codeText = ""
local busy = false
local status: any = nil -- the last RankedChanged message that needs the strip: { phase, ... }
local statusAt = 0
local queueClock = 0 -- os.clock() when the queue message was read, to count the wait up
local render: () -> () = function() end
local renderStrip: () -> () = function() end

local function clear(parent: Instance)
	for _, c in parent:GetChildren() do
		if not c:IsA("UIListLayout") and not c:IsA("UIPadding") and not c:IsA("UISizeConstraint") then
			c:Destroy()
		end
	end
end

local function clock(seconds: number): string
	return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

-- one request at a time; the server's answer is the truth
local function act(kind: string, args: { [string]: any }?, after: ((any) -> ())?)
	if busy then
		return
	end
	busy = true
	render()
	task.spawn(function()
		local ok, res = pcall(function()
			return rankedAction:InvokeServer(kind, args or {})
		end)
		busy = false
		if not ok or type(res) ~= "table" then
			toast("The ranked kiosk is not answering, try again", true)
			render()
			return
		end
		if type(res.state) == "table" then
			state = res.state
			if state.queue then
				queueClock = os.clock() - state.queue.elapsed
			end
		end
		if not res.ok then
			toast(tostring(res.reason or "refused"), true)
		elseif after ~= nil then
			after(res)
		end
		render()
		renderStrip()
	end)
end

-- ---------- the tabs ----------
local function card(parent: Instance, order: number): any
	local f = make("Frame", { BackgroundColor3 = C.card, AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.new(1, 0, 0, 0), LayoutOrder = order }, parent)
	corner(f, 10)
	padding(f, 12)
	make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, f)
	return f
end

local function modeToggle(parent: Instance, current: string, pick: (string) -> (), order: number)
	local row = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, BUTTON_H), LayoutOrder = order }, parent)
	make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, GAP) }, row)
	for _, m in MODES do
		button(row, MODE_NAME[m], function()
			pick(m)
		end, { Size = UDim2.new(0.5, -GAP / 2, 1, 0) }, m == current, true)
	end
end

local function playTab()
	local s = state
	if s.message then
		label(body, s.message, 14, C.accent, Enum.Font.GothamMedium, { LayoutOrder = 0 })
	end
	if s.invite then
		local c = card(body, 1)
		label(c, `{s.invite.fromName} invites you to a 2v2 party`, 14, C.text, Enum.Font.GothamBold)
		local row = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, BUTTON_H), LayoutOrder = 5 }, c)
		make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, GAP) }, row)
		button(row, "Accept", function()
			act("accept", nil)
		end, { Size = UDim2.new(0.5, -4, 1, 0) }, true, not busy)
		button(row, "Decline", function()
			act("decline", nil)
		end, { Size = UDim2.new(0.5, -4, 1, 0) }, false, not busy)
	end
	for i, mode in MODES do
		local r = s.ratings[mode]
		local c = card(body, 10 + i)
		label(c, `Ranked {MODE_NAME[mode]}`, 16, C.accent, Enum.Font.GothamBold, { LayoutOrder = 1 })
		local line = label(c, `{r.rating}  ·  {r.tier}`, 22, TIER_COLOR[r.tier] or C.text, Enum.Font.GothamBlack, { LayoutOrder = 2 })
		line.TextXAlignment = Enum.TextXAlignment.Left
		label(c, `{r.games} games, {r.wins} won` .. (if r.games < 10 then `  ·  placement: {10 - r.games} to go (bigger swings)` else ""), 13, C.muted, nil, { LayoutOrder = 3 })
		local searching = s.queue ~= nil and s.queue.mode == mode
		local locked = busy or not s.online or s.busy
		if searching then
			label(c, `Searching... {clock(math.floor(os.clock() - queueClock))}`, 14, C.teal, Enum.Font.GothamBold, { LayoutOrder = 4 })
			button(c, "Cancel search", function()
				act("cancel", nil)
			end, { Size = UDim2.new(1, 0, 0, BUTTON_H), LayoutOrder = 5 }, false, s.queue.leader and not busy)
		else
			local party = s.party
			local text = if mode == "2v2" and party then "Find match (party)" else "Find match"
			local can = not locked and not (party ~= nil and (mode ~= "2v2" or not party.isLeader))
			button(c, text, function()
				act("queue", { mode = mode })
			end, { Size = UDim2.new(1, 0, 0, BUTTON_H), LayoutOrder = 4 }, true, can)
			if mode == "2v2" then
				if party then
					label(c, `Party: {party.leader} + {party.member}`, 14, C.text, Enum.Font.GothamMedium, { LayoutOrder = 5 })
					button(c, "Leave party", function()
						act("leaveParty", nil)
					end, { Size = UDim2.new(1, 0, 0, BUTTON_H), LayoutOrder = 6 }, false, not busy)
				else
					label(c, "Or play with a friend on this server:", 13, C.muted, nil, { LayoutOrder = 5 })
					if #s.friends == 0 then
						label(c, "Nobody else is free on this server.", 13, C.muted, nil, { LayoutOrder = 6 })
					end
					for j, f in s.friends do
						button(c, `Invite {f.name}`, function()
							act("invite", { userId = f.userId }, function()
								toast(`Invite sent to {f.name}`, false)
							end)
						end, { Size = UDim2.new(1, 0, 0, BUTTON_H), LayoutOrder = 6 + j }, false, not locked)
					end
				end
			end
		end
	end
end

local function boardTab()
	modeToggle(body, boardMode, function(m: string)
		boardMode = m
		render()
	end, 0)
	local mine = state.ratings[boardMode]
	label(body, `You: {mine.rating} ({mine.tier})`, 14, C.muted, nil, { LayoutOrder = 1 })
	local rows = state.boards[boardMode]
	if rows == nil then
		label(body, if state.online then "Loading the leaderboard..." else "The leaderboard needs a published game.", 14, C.muted, nil, { LayoutOrder = 2 })
		return
	end
	if #rows == 0 then
		label(body, "Nobody is ranked yet. Be the first.", 14, C.muted, nil, { LayoutOrder = 2 })
	end
	for i, r in rows do
		local f = make("Frame", { BackgroundColor3 = if r.userId == state.userId then C.card:Lerp(C.accent, 0.18) else C.card, Size = UDim2.new(1, 0, 0, 34), LayoutOrder = 10 + i }, body)
		corner(f, 8)
		label(f, tostring(r.rank), 14, C.muted, Enum.Font.GothamBold, { Position = UDim2.fromOffset(10, 0), Size = UDim2.new(0, 36, 1, 0), TextYAlignment = Enum.TextYAlignment.Center })
		label(f, r.name, 14, C.text, Enum.Font.GothamMedium, { Position = UDim2.fromOffset(52, 0), Size = UDim2.new(1, -130, 1, 0), TextYAlignment = Enum.TextYAlignment.Center, TextTruncate = Enum.TextTruncate.AtEnd })
		label(f, tostring(r.rating), 14, C.accent, Enum.Font.GothamBold, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 0), Size = UDim2.new(0, 64, 1, 0), TextXAlignment = Enum.TextXAlignment.Right, TextYAlignment = Enum.TextYAlignment.Center })
	end
end

local function roomsTab()
	local s = state
	local locked = busy or not s.online or s.busy or s.party ~= nil
	if s.message then
		label(body, s.message, 14, C.accent, Enum.Font.GothamMedium, { LayoutOrder = 0 })
	end
	label(body, "Private rooms are unranked games with friends from any server. The host makes a room and shares its 6-character code; the room closes after 15 minutes.", 13, C.muted, nil, { LayoutOrder = 1 })
	modeToggle(body, roomMode, function(m: string)
		roomMode = m
		render()
	end, 2)
	button(body, "Create a room", function()
		act("createRoom", { mode = roomMode }, function()
			setOpen(false)
		end)
	end, { Size = UDim2.new(1, 0, 0, BUTTON_H), LayoutOrder = 3 }, true, not locked)
	local c = card(body, 4)
	label(c, "Join with a code", 14, C.text, Enum.Font.GothamBold, { LayoutOrder = 1 })
	local box = make("TextBox", {
		Text = codeText, PlaceholderText = "ABC23K", ClearTextOnFocus = false, Font = Enum.Font.GothamBold, TextSize = 22, TextColor3 = C.text,
		PlaceholderColor3 = C.muted, BackgroundColor3 = C.panel, Size = UDim2.new(1, 0, 0, BUTTON_H), LayoutOrder = 2, MaxVisibleGraphemes = 12,
	}, c)
	corner(box, 10)
	stroke(box, C.line, 1)
	box:GetPropertyChangedSignal("Text"):Connect(function()
		codeText = string.upper(box.Text)
		if box.Text ~= codeText then
			box.Text = codeText
		end
	end)
	button(c, "Join room", function()
		act("joinRoom", { code = codeText }, function()
			setOpen(false)
		end)
	end, { Size = UDim2.new(1, 0, 0, BUTTON_H), LayoutOrder = 3 }, true, not locked)
end

local TABS = { { id = "play", name = "Play" }, { id = "board", name = "Leaderboard" }, { id = "rooms", name = "Rooms" } }
local tabButtons: { [string]: any } = {}
for _, t in TABS do
	tabButtons[t.id] = button(tabBar, t.name, function()
		tab = t.id
		render()
	end, { Size = UDim2.new(1 / #TABS, -GAP * (#TABS - 1) / #TABS, 1, 0) }, false, true)
end

render = function()
	clear(body)
	for id, b in tabButtons do
		b.BackgroundColor3 = if id == tab then C.accent else C.card
		b.TextColor3 = if id == tab then C.onAccent else C.text
	end
	if state == nil then
		label(body, if busy then "Loading..." else "The ranked kiosk is not answering. Close it and open it again.", 14, C.muted)
	elseif tab == "play" then
		playTab()
	elseif tab == "board" then
		boardTab()
	else
		roomsTab()
	end
end

-- ---------- the status strip ----------
renderStrip = function()
	clear(strip)
	local s = status
	if s == nil then
		strip.Visible = false
		return
	end
	local phase = s.phase
	local function say(text: string, color: Color3?, size: number?, order: number?)
		label(strip, text, size or 14, color or C.text, Enum.Font.GothamBold, { LayoutOrder = order or 1, TextXAlignment = Enum.TextXAlignment.Center })
	end
	local function btn(text: string, onClick: () -> (), primary: boolean, enabled: boolean?, order: number?)
		button(strip, text, onClick, { Size = UDim2.new(1, 0, 0, BUTTON_H), LayoutOrder = order or 9 }, primary, enabled)
	end
	strip.Visible = true
	if phase == "queued" then
		say(`Searching ranked {s.mode}... {clock(math.floor(os.clock() - queueClock))}`, C.teal)
		btn("Cancel search", function()
			act("cancel", nil)
		end, false, state == nil or state.queue == nil or state.queue.leader)
	elseif phase == "teleporting" then
		say("Teleporting to your match...", C.teal)
	elseif phase == "invite" then
		say(`{s.fromName} invites you to a 2v2 party`)
		btn("Accept", function()
			act("accept", nil, function()
				status = nil
			end)
		end, true)
		btn("Decline", function()
			act("decline", nil, function()
				status = nil
			end)
		end, false)
	elseif phase == "arriving" then
		say(`Waiting for players {s.have}/{s.need} ({s.left} s)`, C.teal)
	elseif phase == "room" then
		if s.playing then
			strip.Visible = false
			return
		end
		say(`Room code  {s.code}`, C.accent, 24)
		say(`{MODE_NAME[s.mode]}  ·  {#s.roster}/{s.max} players`, C.muted, 13, 2)
		for i, r in s.roster do
			say(`{r.name}{if r.userId == s.hostId then "  (host)" else ""}`, C.text, 14, 2 + i)
		end
		if s.hostId == player.UserId then
			btn("Start match", function()
				task.spawn(function()
					local ok, res = pcall(function()
						return roomAction:InvokeServer("start")
					end)
					if ok and type(res) == "table" and not res.ok then
						toast(tostring(res.reason or "could not start"), true)
					end
				end)
			end, true, #s.roster >= 2, 20)
		else
			say("Waiting for the host to start", C.muted, 13, 20)
		end
		btn("Leave room", function()
			pcall(function()
				roomAction:InvokeServer("leave")
			end)
		end, false, true, 21)
	elseif phase == "result" then
		if s.ranked and s.finished and s.before and s.after then
			local delta = s.after - s.before
			say(if s.won then "VICTORY" else "DEFEAT", if s.won then C.good else C.bad, 24)
			say(`{s.before}  →  {s.after}  ({if delta >= 0 then "+" else ""}{delta})  ·  {s.tier}`, TIER_COLOR[s.tier] or C.text, 16, 2)
			btn("Back to the hall", function()
				pcall(function()
					roomAction:InvokeServer("leave")
				end)
			end, true)
		elseif s.ranked then
			say("The match ended early. No rating change for you.", C.muted)
		else
			say(if s.won then "You won!" else "Match finished", if s.won then C.good else C.text, 18)
		end
	elseif phase == "cancelled" then
		say(tostring(s.notice or "Cancelled"), C.bad)
	else
		strip.Visible = false
	end
end

-- the wait counter ticks while searching; unranked results and cancellations fade after a few seconds
task.spawn(function()
	while true do
		task.wait(1)
		local s = status
		if s ~= nil then
			if s.phase == "queued" then
				renderStrip()
				if open then
					render()
				end
			elseif (s.phase == "cancelled" or (s.phase == "result" and not s.ranked)) and os.clock() - statusAt > 6 then
				status = nil
				renderStrip()
			end
		end
	end
end)

rankedChanged.OnClientEvent:Connect(function(msg: any)
	if type(msg) ~= "table" or type(msg.phase) ~= "string" then
		return
	end
	if msg.phase == "idle" then
		status = nil
		if type(msg.notice) == "string" then
			toast(msg.notice, false)
		end
	else
		status = msg
		statusAt = os.clock()
		if msg.phase == "queued" then
			queueClock = os.clock()
		end
	end
	renderStrip()
	if open then
		act("get", nil)
	end
end)

-- ---------- opening and closing ----------
local function onCloseKey(_name: string, inputState: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
	if inputState == Enum.UserInputState.Begin then
		setOpen(false)
		return Enum.ContextActionResult.Sink
	end
	return Enum.ContextActionResult.Pass
end

local openToken = 0
setOpen = function(v: boolean)
	if v == open then
		return
	end
	open = v
	openToken += 1
	local mine = openToken
	if v then
		dim.Visible = true
		openScale.Scale = 0.92
		dim.BackgroundTransparency = 1
		tweenTo(openScale, { Scale = 1 }, 0.18)
		tweenTo(dim, { BackgroundTransparency = 0.45 }, 0.18)
		ContextActionService:BindActionAtPriority("CloseRanked", onCloseKey, false, Enum.ContextActionPriority.High.Value, Enum.KeyCode.Escape, Enum.KeyCode.ButtonB)
		if UserInputService.GamepadEnabled then
			GuiService.SelectedObject = closeBtn
		end
		render()
		act("get", nil)
		task.spawn(function() -- a fresh look every few seconds while open (leaderboard loading, friends coming and going)
			while open and openToken == mine do
				task.wait(5)
				if open and openToken == mine and not busy then
					act("get", nil)
				end
			end
		end)
	else
		ContextActionService:UnbindAction("CloseRanked")
		GuiService.SelectedObject = nil
		tweenTo(openScale, { Scale = 0.92 }, 0.12)
		tweenTo(dim, { BackgroundTransparency = 1 }, 0.12)
		task.delay(0.14, function()
			if openToken == mine then
				dim.Visible = false
			end
		end)
	end
end

ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, who: Player)
	if who ~= player or prompt.Name ~= "OpenRanked" then
		return
	end
	local kiosk = workspace:FindFirstChild("RankedKiosk")
	if kiosk == nil or not prompt:IsDescendantOf(kiosk) then
		return
	end
	setOpen(true)
end)

-- a reserved server (a match or a room) may already be waiting for us: ask for the room lobby
task.spawn(function()
	if game.PrivateServerId ~= "" and game.PrivateServerOwnerId == 0 then
		local ok, res = pcall(function()
			return roomAction:InvokeServer("get")
		end)
		if ok and type(res) == "table" and type(res.room) == "table" then
			status = res.room
			renderStrip()
		end
	end
end)
