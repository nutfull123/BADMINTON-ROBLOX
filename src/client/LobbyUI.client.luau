--!strict
-- Court lobby panel. CourtLobby.server seats you when you trigger a court's Play pad and then sends LobbyChanged
-- (seats, settings, countdown); this script shows it and asks for changes through LobbyAction: sit in a seat, Ready,
-- host-only settings, "Play vs Bot now" when you are alone, Leave. Closing the panel (X, Escape, gamepad B) leaves
-- the lobby; the server closes it when the match starts. Mouse, touch and gamepad (44 px targets), the shop's theme.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local lobbyAction = remotes:WaitForChild("LobbyAction", 30) :: RemoteFunction
local lobbyChanged = remotes:WaitForChild("LobbyChanged", 30) :: RemoteEvent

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
}
local PAD, GAP, BUTTON_H = 12, 8, 44

local MODES = { { "1v1", "1 v 1" }, { "2v2", "2 v 2" }, { "2v2_bots", "2 v 2 + bots" } }
local FORMATS = { { "1x15", "1 x 15" }, { "3x15", "3 x 15" }, { "3x21", "3 x 21" } }
local LEVELS = { { "easy", "Easy" }, { "medium", "Medium" }, { "hard", "Hard" } }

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

local function label(parent: Instance, text: string, size: number, color: Color3, font: Enum.Font?, props: { [string]: any }?): any
	local l = make("TextLabel", {
		BackgroundTransparency = 1, Text = text, TextSize = size, TextColor3 = color, Font = font or Enum.Font.Gotham,
		TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true, Size = UDim2.new(1, 0, 0, size + 4), AutomaticSize = Enum.AutomaticSize.Y,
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

local function tweenTo(inst: Instance, props: { [string]: any }, t: number)
	TweenService:Create(inst, TweenInfo.new(t, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props):Play()
end

local function button(parent: Instance, text: string, onClick: () -> (), props: { [string]: any }?, primary: boolean?, enabled: boolean?): (any, any)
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
	local on = enabled ~= false
	local st = stroke(btn, if primary and on then C.accent else C.line, 1)
	btn.BackgroundColor3 = if not on then C.disabled elseif primary then C.accent else C.card
	btn.TextColor3 = if primary and on then C.onAccent else C.text
	btn.TextTransparency = if on then 0 else 0.55
	if on then
		btn.MouseButton1Down:Connect(function()
			btn.BackgroundColor3 = (if primary then C.accent else C.card):Lerp(Color3.new(0, 0, 0), 0.2)
		end)
		btn.MouseButton1Up:Connect(function()
			btn.BackgroundColor3 = if primary then C.accent else C.card
		end)
		btn.Activated:Connect(onClick)
	end
	return btn, st
end

-- ---------- gui skeleton ----------
local gui = make("ScreenGui", {
	Name = "LobbyGui", ResetOnSpawn = false, DisplayOrder = 12, IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, player:WaitForChild("PlayerGui"))

local open = false
local view: any = nil -- the last LobbyChanged view
local busy = false -- a request is in flight
local render: () -> () = function() end
local close: (leave: boolean) -> () = function() end

local dim = make("TextButton", {
	Text = "", AutoButtonColor = false, BackgroundColor3 = C.dim, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false,
}, gui)
dim.Activated:Connect(function()
	close(true)
end)

local panel = make("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.94, 0.9),
	BackgroundColor3 = C.panel, Active = true,
}, dim)
make("UISizeConstraint", { MaxSize = Vector2.new(560, 620), MinSize = Vector2.new(300, 240) }, panel)
corner(panel, 14)
stroke(panel, C.line, 1)
make("UIPadding", { PaddingLeft = UDim.new(0, PAD), PaddingRight = UDim.new(0, PAD), PaddingTop = UDim.new(0, PAD), PaddingBottom = UDim.new(0, PAD) }, panel)
local openScale = make("UIScale", { Scale = 0.92 }, panel)

local header = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, BUTTON_H) }, panel)
local title = label(header, "Court lobby", 22, C.text, Enum.Font.GothamBold, { Size = UDim2.new(1, -(BUTTON_H + 12), 1, 0), TextYAlignment = Enum.TextYAlignment.Center })
local closeBtn = button(header, "X", function()
	close(true)
end, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.fromOffset(BUTTON_H, BUTTON_H), TextSize = 18 })

local body = make("ScrollingFrame", {
	BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 5, ScrollBarImageColor3 = C.line,
	AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.Y,
	Position = UDim2.fromOffset(0, BUTTON_H + PAD), Size = UDim2.new(1, 0, 1, -(BUTTON_H + PAD)),
}, panel)
make("UIListLayout", { Padding = UDim.new(0, GAP), SortOrder = Enum.SortOrder.LayoutOrder }, body)
make("UIPadding", { PaddingRight = UDim.new(0, 10) }, body)

local toastBox = make("CanvasGroup", {
	AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -24), AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.new(),
	BackgroundColor3 = C.card, GroupTransparency = 1, Visible = false, ZIndex = 20,
}, gui)
corner(toastBox, 10)
stroke(toastBox, C.bad, 1)
make("UIPadding", { PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 16), PaddingTop = UDim.new(0, 10), PaddingBottom = UDim.new(0, 10) }, toastBox)
local toastText = label(toastBox, "", 14, C.text, Enum.Font.GothamMedium, { AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.new() })
make("UISizeConstraint", { MaxSize = Vector2.new(520, math.huge) }, toastBox)
local toastToken = 0
local function toast(msg: string)
	toastToken += 1
	local mine = toastToken
	toastText.Text = msg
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

-- ---------- requests ----------
local function act(kind: string, args: { [string]: any }?)
	if busy then
		return
	end
	busy = true
	task.spawn(function()
		local ok, res = pcall(function()
			return lobbyAction:InvokeServer(kind, args)
		end)
		busy = false
		if not ok then
			toast("The lobby is not answering")
		elseif type(res) == "table" and res.ok ~= true and type(res.reason) == "string" then
			toast(res.reason)
		end
	end)
end

-- ---------- drawing ----------
local function clear()
	for _, c in body:GetChildren() do
		if not c:IsA("UIListLayout") and not c:IsA("UIPadding") then
			c:Destroy()
		end
	end
end

local function row(order: number, height: number?): any
	local f = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, height or BUTTON_H), LayoutOrder = order }, body)
	make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, GAP), SortOrder = Enum.SortOrder.LayoutOrder }, f)
	return f
end

local function nameOf(options: { { string } }, id: string): string
	for _, o in options do
		if o[1] == id then
			return o[2]
		end
	end
	return id
end

-- one setting: a row of choices for the host, plain text for everyone else
local function setting(order: number, name: string, options: { { string } }, key: string, isHost: boolean)
	local current: string = view.settings[key]
	if not isHost then
		label(body, `{name}: {nameOf(options, current)}`, 14, C.muted, Enum.Font.GothamMedium, { LayoutOrder = order })
		return
	end
	local r = row(order, BUTTON_H)
	for _, o in options do
		local id, text = o[1], o[2]
		button(r, text, function()
			act("settings", { [key] = id })
		end, { Size = UDim2.new(1 / #options, -GAP * (#options - 1) / #options, 1, 0) }, id == current)
	end
end

local function seatCard(parent: Instance, seat: any, mine: boolean)
	local free = seat.userId == nil
	local text: string
	if free then
		text = if view.settings.mode == "2v2_bots" then "Sit here (bot if empty)" else "Sit here"
	else
		text = `{seat.name}{if seat.userId == view.hostId then " (host)" else ""}{if seat.ready then "  READY" else ""}`
	end
	local btn, st = button(parent, text, function()
		act("seat", { side = seat.side, slot = seat.slot })
	end, { Size = UDim2.new(1, 0, 0, BUTTON_H + 8), TextSize = 14 }, false, free)
	if not free then
		btn.BackgroundColor3 = C.card
		btn.TextTransparency = 0
		btn.TextColor3 = if seat.ready then C.good else C.text
		st.Color = if mine then C.accent else C.line
	end
end

render = function()
	clear()
	if view == nil then
		return
	end
	title.Text = view.courtName
	local isHost = view.hostId == player.UserId
	local mine: any = nil
	for _, s in view.seats do
		if s.userId == player.UserId then
			mine = s
		end
	end

	if view.countdown ~= nil then
		label(body, `Starting in {view.countdown}...`, 22, C.accent, Enum.Font.GothamBold, { LayoutOrder = 1, TextXAlignment = Enum.TextXAlignment.Center })
	end

	-- the two sides, side by side: near on the left
	local sides = row(2, 0)
	sides.AutomaticSize = Enum.AutomaticSize.Y
	for i, side in { "near", "far" } do
		local col = make("Frame", {
			BackgroundTransparency = 1, Size = UDim2.new(0.5, -GAP / 2, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = i,
		}, sides)
		make("UIListLayout", { Padding = UDim.new(0, GAP), SortOrder = Enum.SortOrder.LayoutOrder }, col)
		label(col, if side == "near" then "Near side" else "Far side", 14, C.accent, Enum.Font.GothamBold, { LayoutOrder = 0 })
		for _, seat in view.seats do
			if seat.side == side then
				seatCard(col, seat, seat == mine)
			end
		end
	end

	setting(3, "Mode", MODES, "mode", isHost)
	setting(4, "Format", FORMATS, "format", isHost)
	setting(5, "Bot level", LEVELS, "botLevel", isHost)
	if not isHost then
		label(body, "Only the host changes the settings.", 12, C.muted, nil, { LayoutOrder = 6 })
	end

	if view.canSolo then
		button(body, "Play vs Bot now", function()
			act("solo", nil)
		end, { Size = UDim2.new(1, 0, 0, BUTTON_H + 8), TextSize = 16, LayoutOrder = 7 }, true)
	end
	local actions = row(8, BUTTON_H)
	button(actions, if mine ~= nil and mine.ready then "Not ready" else "Ready", function()
		act("ready", { ready = not (mine ~= nil and mine.ready) })
	end, { Size = UDim2.new(0.6, -GAP / 2, 1, 0) }, not view.canSolo, mine ~= nil)
	button(actions, "Leave", function()
		close(true)
	end, { Size = UDim2.new(0.4, -GAP / 2, 1, 0) })
	label(body, "Everyone presses Ready, then a 5 second countdown starts the match. Alone? Use Play vs Bot now.", 12, C.muted, nil, { LayoutOrder = 9 })
end

-- ---------- opening and closing ----------
local function onCloseKey(_name: string, inputState: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
	if inputState == Enum.UserInputState.Begin then
		close(true)
		return Enum.ContextActionResult.Sink
	end
	return Enum.ContextActionResult.Pass
end

local openToken = 0
local function setOpen(v: boolean)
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
		ContextActionService:BindActionAtPriority("CloseLobby", onCloseKey, false, Enum.ContextActionPriority.High.Value, Enum.KeyCode.Escape, Enum.KeyCode.ButtonB)
		if UserInputService.GamepadEnabled then
			GuiService.SelectedObject = closeBtn
		end
	else
		ContextActionService:UnbindAction("CloseLobby")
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

-- `leave`: tell the server (you chose to close); not needed when the server closed it
close = function(leave: boolean)
	if not open then
		return
	end
	setOpen(false)
	view = nil
	if leave then
		task.spawn(function()
			pcall(function()
				lobbyAction:InvokeServer("leave", nil)
			end)
		end)
	end
end

lobbyChanged.OnClientEvent:Connect(function(msg: any)
	if type(msg) ~= "table" then
		return
	end
	if msg.closed == true then
		close(false)
		if type(msg.notice) == "string" then
			toast(msg.notice)
		end
		return
	end
	if type(msg.seats) ~= "table" or type(msg.settings) ~= "table" then
		return
	end
	view = msg
	setOpen(true)
	render()
end)
