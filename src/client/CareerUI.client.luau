--!strict
-- Career mode screen. Opens when the player triggers the "OpenCareer" ProximityPrompt on workspace.CareerDesk.
-- First a character card (gender, body, four stats), then the tiers, the bracket of the tournament being played,
-- "Play next match", abandon, and a result card after each match. The server (Career.server) decides everything;
-- this script shows the state it sends and asks for actions. Works with mouse, touch and gamepad (44 px targets).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local ContextActionService = game:GetService("ContextActionService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local CareerEvents = require(Shared:WaitForChild("CareerEvents")) :: any
local CareerTuning = require(Shared:WaitForChild("CareerTuning")) :: any
local EquipmentTuning = require(Shared:WaitForChild("EquipmentTuning")) :: any
local Teams = require(Shared:WaitForChild("Teams")) :: any
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local careerAction = remotes:WaitForChild("CareerAction", 30) :: RemoteFunction
local careerChanged = remotes:WaitForChild("CareerChanged", 30) :: RemoteEvent

-- ---------- theme (the shop's) ----------
local C = {
	dim = Color3.fromRGB(6, 8, 12),
	panel = Color3.fromRGB(24, 28, 37),
	card = Color3.fromRGB(35, 40, 53),
	disabled = Color3.fromRGB(29, 33, 43),
	track = Color3.fromRGB(21, 24, 32),
	line = Color3.fromRGB(56, 63, 81),
	text = Color3.fromRGB(236, 240, 247),
	muted = Color3.fromRGB(143, 152, 171),
	accent = Color3.fromRGB(255, 176, 46),
	onAccent = Color3.fromRGB(32, 22, 4),
	bad = Color3.fromRGB(226, 92, 105),
	good = Color3.fromRGB(96, 200, 140),
}
local PAD, GAP, BUTTON_H = 12, 8, 44

local EVENT_NAME: { [string]: string } = {
	MS = "Men's singles", WS = "Women's singles", MD = "Men's doubles", WD = "Women's doubles", XD = "Mixed doubles",
}
local ROUND_NAME = { "Final", "Semi-finals", "Quarter-finals", "Round of 16", "Round of 32" } -- counted back from the final
local STATS = { "speed", "power", "recovery", "stamina" }
local STAT_NAME: { [string]: string } = { speed = "Speed", power = "Power", recovery = "Recovery", stamina = "Stamina" }
local BODIES = { "tall", "balanced", "short" }
local LEVEL_NAME: { [string]: string } = { easy = "easy", medium = "medium", hard = "hard" }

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
		AutomaticSize = Enum.AutomaticSize.Y, -- a long line wraps and grows
	}, nil)
	if props then
		if props.Size ~= nil and props.AutomaticSize == nil then
			l.AutomaticSize = Enum.AutomaticSize.None -- a fixed box stays fixed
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

local function num(n: number): string -- at most two decimals, no trailing zeros
	local s = string.format("%.2f", n)
	s = string.gsub(s, "0+$", "")
	s = string.gsub(s, "%.$", "")
	return s
end

local function cap(s: string): string
	return string.upper(string.sub(s, 1, 1)) .. string.sub(s, 2)
end

-- a button: accent fill when `primary`, greyed out and inert when not `enabled`
type Btn = { inst: any, setEnabled: (boolean) -> () }
local function button(parent: Instance, text: string, onClick: () -> (), props: { [string]: any }?, primary: boolean?, enabled: boolean?): Btn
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
	local st = stroke(btn, C.line, 1)
	local on = enabled ~= false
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
	return {
		inst = btn,
		setEnabled = function(v: boolean)
			on = v
			paint("idle")
		end,
	}
end

-- ---------- gui skeleton ----------
local gui = make("ScreenGui", {
	Name = "CareerGui", ResetOnSpawn = false, DisplayOrder = 11, IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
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
make("UISizeConstraint", { MaxSize = Vector2.new(900, 600), MinSize = Vector2.new(300, 240) }, panel)
corner(panel, 14)
stroke(panel, C.line, 1)
padding(panel, PAD)
local openScale = make("UIScale", { Scale = 0.92 }, panel)

local header = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, BUTTON_H) }, panel)
label(header, "Career", 22, C.text, Enum.Font.GothamBold, { Size = UDim2.new(0.5, 0, 1, 0), TextYAlignment = Enum.TextYAlignment.Center })
local coinLabel = label(header, "", 16, C.accent, Enum.Font.GothamBold, {
	AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -(BUTTON_H + 12), 0.5, 0), Size = UDim2.new(0.4, 0, 1, 0),
	TextXAlignment = Enum.TextXAlignment.Right, TextYAlignment = Enum.TextYAlignment.Center,
})
local closeBtn = button(header, "X", function()
	setOpen(false)
end, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.fromOffset(BUTTON_H, BUTTON_H), TextSize = 18 })

local body = make("ScrollingFrame", {
	BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 5, ScrollBarImageColor3 = C.line,
	AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.Y,
	Position = UDim2.fromOffset(0, BUTTON_H + PAD), Size = UDim2.new(1, 0, 1, -(BUTTON_H + PAD)),
}, panel)
make("UIListLayout", { Padding = UDim.new(0, GAP), SortOrder = Enum.SortOrder.LayoutOrder }, body)
make("UIPadding", { PaddingRight = UDim.new(0, 10) }, body)

-- toast: errors and confirmations, never an alert
local toastBox = make("CanvasGroup", {
	AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -24), AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.new(),
	BackgroundColor3 = C.card, GroupTransparency = 1, Visible = false, ZIndex = 20,
}, dim)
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

-- the result card after a match or an abandoned tournament
local resultLayer = make("Frame", {
	BackgroundColor3 = C.dim, BackgroundTransparency = 0.35, Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = 10, Active = true,
}, panel)
corner(resultLayer, 14)
local resultCard = make("ScrollingFrame", {
	AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.94, 0.94), BackgroundColor3 = C.card,
	BorderSizePixel = 0, ScrollBarThickness = 4, AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ZIndex = 11,
}, resultLayer)
make("UISizeConstraint", { MaxSize = Vector2.new(420, math.huge) }, resultCard)
corner(resultCard, 12)
stroke(resultCard, C.accent, 1)
padding(resultCard, 16)
make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Center }, resultCard)

-- ---------- state ----------
local state: any = nil -- what Career.server last sent: character, budget, career, tournament, nextMatch, inMatch, coins
local report: any = nil -- the result to show
local draft: any = nil -- the character form being filled: { gender, body, speed, power, recovery, stamina }
local editing = false -- changing the stats of the existing character
local confirmAbandon = false
local busy = false
local render: () -> () = function() end

local function tierName(id: string): string
	for _, t in CareerTuning.TIERS do
		if t.id == id then
			return t.name
		end
	end
	return id
end

local function roundCount(size: number): number
	return math.floor(math.log(size, 2) + 0.5)
end

local function roundLabel(rounds: number, r: number): string -- r is 1-based
	return ROUND_NAME[rounds - r + 1] or `Round {r}`
end

-- one request at a time; the server's answer is the truth
local function act(action: string, args: { [string]: any }?, after: ((any) -> ())?)
	if busy then
		return
	end
	busy = true
	render()
	task.spawn(function()
		local ok, res = pcall(function()
			return careerAction:InvokeServer(action, args or {})
		end)
		busy = false
		if not ok or type(res) ~= "table" then
			toast("The career desk is not answering, try again", true)
			render()
			return
		end
		if type(res.state) == "table" then
			state = res.state
		end
		if not res.ok then
			toast(tostring(res.reason or "refused"), true)
		elseif after ~= nil then
			after(res)
		end
		render()
	end)
end

-- ---------- the character form ----------
local function presetDraft(gender: string, body: string): any
	local p = Teams.PRESETS[body]
	return { gender = gender, body = body, speed = p.speed, power = p.power, recovery = p.recovery, stamina = p.stamina }
end

local function used(d: any): number
	return d.speed + d.power + d.recovery + d.stamina
end

local function choiceRow(parent: Instance, title: string, options: { string }, current: string, pick: (string) -> (), locked: boolean)
	local row = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, BUTTON_H) }, parent)
	make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), VerticalAlignment = Enum.VerticalAlignment.Center }, row)
	label(row, title, 14, C.muted, Enum.Font.GothamMedium, { Size = UDim2.new(0.22, 0, 1, 0), TextYAlignment = Enum.TextYAlignment.Center })
	for _, o in options do
		button(row, cap(o), function()
			pick(o)
		end, { Size = UDim2.new(0.74 / #options - 0.01, 0, 1, 0) }, o == current, not locked)
	end
end

local function statRow(parent: Instance, name: string, value: number, canMinus: boolean, canPlus: boolean, change: (number) -> ())
	local row = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, BUTTON_H) }, parent)
	label(row, name, 14, C.text, Enum.Font.GothamMedium, { Size = UDim2.new(0.24, 0, 1, 0), TextYAlignment = Enum.TextYAlignment.Center })
	local track = make("Frame", { BackgroundColor3 = C.track, Position = UDim2.new(0.26, 0, 0.5, -5), Size = UDim2.new(0.34, 0, 0, 10) }, row)
	corner(track, 5)
	local fill = make("Frame", { BackgroundColor3 = C.accent, Size = UDim2.fromScale(value / 10, 1) }, track)
	corner(fill, 5)
	label(row, tostring(value), 16, C.text, Enum.Font.GothamBold, {
		Position = UDim2.new(0.62, 0, 0, 0), Size = UDim2.new(0.08, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Center,
	})
	button(row, "-", function()
		change(-1)
	end, { Position = UDim2.new(0.72, 0, 0, 0), Size = UDim2.new(0.13, 0, 1, 0), TextSize = 20 }, false, canMinus)
	button(row, "+", function()
		change(1)
	end, { Position = UDim2.new(0.86, 0, 0, 0), Size = UDim2.new(0.13, 0, 1, 0), TextSize = 20 }, false, canPlus)
end

-- creating = a new character (gender and body open, 20 points); else the stats of the existing one (up to its budget)
local function characterForm(parent: Instance, creating: boolean)
	local budget = if creating then 20 else state.budget
	if draft == nil then
		draft = if creating then presetDraft("male", "balanced") else table.clone(state.character.stats)
	end
	local d = draft
	local box = make("Frame", { BackgroundColor3 = C.card, AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.new(1, 0, 0, 0) }, parent)
	corner(box, 12)
	stroke(box, C.line, 1)
	padding(box, PAD)
	make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, box)
	label(box, if creating then "Make your character" else "Your stats", 18, C.accent, Enum.Font.GothamBold)
	if creating then
		choiceRow(box, "Gender", { "male", "female" }, d.gender, function(g)
			d.gender = g
			render()
		end, false)
		choiceRow(box, "Body", BODIES, d.body, function(b)
			draft = presetDraft(d.gender, b) -- a body type starts from its preset stats
			render()
		end, false)
	end
	for _, k in STATS do
		statRow(box, STAT_NAME[k], d[k], d[k] > 0, d[k] < 10 and used(d) < budget, function(delta)
			d[k] += delta
			render()
		end)
	end
	label(box, `Points used: {used(d)} of {num(budget)}`, 14, if used(d) > budget then C.bad else C.muted, Enum.Font.GothamMedium)
	local row = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, BUTTON_H) }, box)
	make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8) }, row)
	local spec = { gender = d.gender, body = d.body, speed = d.speed, power = d.power, recovery = d.recovery, stamina = d.stamina }
	button(row, if creating then "Create character" else "Save stats", function()
		act(if creating then "create" else "stats", { spec = spec }, function()
			draft, editing = nil, false
			toast(if creating then "Character created" else "Stats saved", false)
		end)
	end, { Size = UDim2.new(0, 170, 1, 0) }, true, not busy)
	if not creating then
		button(row, "Cancel", function()
			draft, editing = nil, false
			render()
		end, { Size = UDim2.new(0, 110, 1, 0) })
	end
end

-- ---------- the hub: the character, the tiers ----------
local function bestText(tier: any, best: number?): string
	if best == nil then
		return "Not played yet"
	end
	local rounds = roundCount(tier.size)
	if best >= rounds then
		return "Best: champion"
	elseif best == rounds - 1 then
		return "Best: finalist"
	elseif best == rounds - 2 then
		return "Best: semi-finalist"
	end
	return `Best: reached the {string.lower(roundLabel(rounds, best + 1))}`
end

local function characterCard(parent: Instance)
	local c = state.character
	local box = make("Frame", { BackgroundColor3 = C.card, AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.new(1, 0, 0, 0) }, parent)
	corner(box, 12)
	stroke(box, C.line, 1)
	padding(box, PAD)
	make("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, box)
	label(box, c.name, 18, C.text, Enum.Font.GothamBold)
	label(box, `{cap(c.stats.gender)} · {cap(c.stats.body)} build`, 14, C.muted)
	local line = ""
	for _, k in STATS do
		line ..= `{STAT_NAME[k]} {c.stats[k]}   `
	end
	label(box, line, 14, C.text, Enum.Font.GothamMedium)
	label(box, `Career points {num(c.earnedPoints)} of 20 · stat budget {num(state.budget)}`, 13, C.muted)
	local track = make("Frame", { BackgroundColor3 = C.track, Size = UDim2.new(1, 0, 0, 8) }, box)
	corner(track, 4)
	corner(make("Frame", { BackgroundColor3 = C.accent, Size = UDim2.fromScale(math.clamp(c.earnedPoints / 20, 0, 1), 1) }, track), 4)
	button(box, "Edit stats", function()
		editing, draft = true, nil
		render()
	end, { Size = UDim2.new(0, 130, 0, BUTTON_H) }, false, not busy)
end

local function tierCard(parent: Instance, tier: any, index: number)
	local unlocked = index <= state.career.unlocked
	local box = make("Frame", { BackgroundColor3 = C.card, AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.new(1, 0, 0, 0) }, parent)
	corner(box, 12)
	stroke(box, if unlocked then C.line else C.disabled, 1)
	padding(box, PAD)
	make("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, box)
	label(box, tier.name, 17, if unlocked then C.text else C.muted, Enum.Font.GothamBold)
	label(box, `{tier.size} players · {LEVEL_NAME[tier.botLevel]} bots · win it for {EquipmentTuning.CHAMPION_COINS[tier.id]} coins and the {tier.name} rackets`, 13, C.muted)
	if not unlocked then
		label(box, `Locked: reach the semi-finals of {CareerTuning.TIERS[index - 1].name}`, 13, C.bad, Enum.Font.GothamMedium)
		return
	end
	label(box, bestText(tier, state.career.best[tier.id]), 13, C.good, Enum.Font.GothamMedium)
	local row = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, BUTTON_H) }, box)
	make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6) }, row)
	for _, ev in CareerEvents.eventsFor(state.character.stats.gender) do
		button(row, EVENT_NAME[ev], function()
			act("enter", { tier = tier.id, event = ev })
		end, { Size = UDim2.new(0.32, 0, 1, 0), TextSize = 13 }, false, not busy)
	end
end

-- ---------- the tournament: bracket, next match ----------
local function teamName(t: any, entrantIndex: number): (string, boolean)
	local e = t.entrants[entrantIndex]
	local names: { string } = {}
	for _, p in e.players do
		table.insert(names, p.name)
	end
	return table.concat(names, " / "), e.human
end

local function bracket(parent: Instance, t: any)
	local total = roundCount(#t.entrants)
	local scroll = make("ScrollingFrame", {
		BackgroundColor3 = C.track, BorderSizePixel = 0, ScrollBarThickness = 5, ScrollBarImageColor3 = C.line,
		AutomaticCanvasSize = Enum.AutomaticSize.XY, CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.XY,
		Size = UDim2.new(1, 0, 0, 280),
	}, parent)
	corner(scroll, 10)
	padding(scroll, 8)
	make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }, scroll)
	for r = 1, total do
		local col = make("Frame", { BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.new(), LayoutOrder = r }, scroll)
		make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, col)
		label(col, roundLabel(total, r), 13, C.accent, Enum.Font.GothamBold, { Size = UDim2.fromOffset(170, 18), LayoutOrder = 0 })
		local matches = t.rounds[r]
		for i = 1, math.floor(#t.entrants / 2 ^ r) do
			local m = if matches then matches[i] else nil
			local card = make("Frame", { BackgroundColor3 = C.card, Size = UDim2.fromOffset(170, 52), LayoutOrder = i }, col)
			corner(card, 8)
			if m == nil then
				label(card, "To be decided", 12, C.muted, Enum.Font.Gotham, { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Center })
			else
				local mine = false
				for k, idx in { m.a, m.b } do
					local name, human = teamName(t, idx)
					mine = mine or human
					local won = m.winner == idx
					label(card, name, 12, if human then C.accent else if m.winner ~= nil and not won then C.muted else C.text, if won then Enum.Font.GothamBold else Enum.Font.Gotham, {
						Position = UDim2.fromOffset(6, 3 + (k - 1) * 17), Size = UDim2.new(1, -12, 0, 16), TextWrapped = false, TextTruncate = Enum.TextTruncate.AtEnd,
					})
				end
				if m.score ~= nil then
					label(card, m.score, 11, C.muted, Enum.Font.GothamMedium, { Position = UDim2.fromOffset(6, 36), Size = UDim2.new(1, -12, 0, 14) })
				end
				if mine then
					stroke(card, C.accent, 1)
				end
			end
		end
	end
end

local function tournamentView(parent: Instance)
	local t = state.tournament
	local top = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, BUTTON_H) }, parent)
	label(top, `{tierName(t.tier)} · {EVENT_NAME[t.event]}`, 18, C.text, Enum.Font.GothamBold, { Size = UDim2.new(0.6, 0, 1, 0), TextYAlignment = Enum.TextYAlignment.Center })
	if confirmAbandon then
		button(top, "Yes, abandon", function()
			confirmAbandon = false
			act("abandon", nil, function(res)
				report = res.report
			end)
		end, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -96, 0, 0), Size = UDim2.fromOffset(124, BUTTON_H) }, true, not busy and not state.inMatch)
		button(top, "Keep playing", function()
			confirmAbandon = false
			render()
		end, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.fromOffset(92, BUTTON_H), TextSize = 12 })
	else
		button(top, "Abandon", function()
			confirmAbandon = true
			render()
		end, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.fromOffset(110, BUTTON_H) }, false, not busy and not state.inMatch)
	end
	if confirmAbandon then
		label(parent, "Leaving counts as losing your current round and gives no bonus.", 13, C.bad)
	end

	local nm = state.nextMatch
	if nm ~= nil then
		local box = make("Frame", { BackgroundColor3 = C.card, AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.new(1, 0, 0, 0) }, parent)
		corner(box, 12)
		stroke(box, C.accent, 1)
		padding(box, PAD)
		make("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, box)
		label(box, `Next: {roundLabel(roundCount(#t.entrants), #t.rounds)}`, 16, C.accent, Enum.Font.GothamBold)
		label(box, `You play {table.concat(nm.opponents, " / ")}`, 14, C.text, Enum.Font.GothamMedium)
		if nm.partner ~= nil then
			label(box, `Your partner: {nm.partner} (bot)`, 13, C.muted)
		end
		label(box, `{if nm.format == "1x15" then "One game to 15" else "Best of three games to 15"} · {LEVEL_NAME[nm.botLevel]} bots`, 13, C.muted)
		if state.inMatch then
			label(box, "Match in progress...", 14, C.good, Enum.Font.GothamBold)
		else
			button(box, "Play next match", function()
				act("play", nil, function()
					setOpen(false) -- the match HUD takes over; the result comes back here
				end)
			end, { Size = UDim2.new(0, 190, 0, BUTTON_H) }, true, not busy)
		end
	end
	bracket(parent, t)
end

-- ---------- the whole page ----------
local function clear()
	for _, c in body:GetChildren() do
		if not c:IsA("UIListLayout") and not c:IsA("UIPadding") then
			c:Destroy()
		end
	end
end

local function showReport()
	for _, c in resultCard:GetChildren() do
		if not c:IsA("UIListLayout") and not c:IsA("UIPadding") and not c:IsA("UICorner") and not c:IsA("UIStroke") and not c:IsA("UISizeConstraint") then
			c:Destroy()
		end
	end
	resultLayer.Visible = report ~= nil
	if report == nil then
		return
	end
	local function line(text: string, size: number, color: Color3, font: Enum.Font?)
		label(resultCard, text, size, color, font or Enum.Font.GothamMedium, { TextXAlignment = Enum.TextXAlignment.Center })
	end
	if report.abandoned then
		line("Tournament abandoned", 24, C.text, Enum.Font.GothamBold)
	else
		line(if report.won then "Victory" else "Defeat", 28, if report.won then C.accent else C.text, Enum.Font.GothamBold)
		line(`{report.roundName}: {report.score}`, 18, C.text, Enum.Font.GothamBold)
		line(`+{num(report.pointsEarned)} career points from the match`, 14, C.good)
	end
	if report.finished then
		if report.status == "won" then
			line("You won the tournament!", 18, C.accent, Enum.Font.GothamBold)
		elseif not report.abandoned then
			line("You are out of the tournament", 16, C.muted)
		end
		if report.bonus > 0 then
			line(`+{num(report.bonus)} career points for your placement`, 14, C.good)
		end
		if report.coins > 0 then
			line(`+{report.coins} coins`, 16, C.accent, Enum.Font.GothamBold)
		end
		if report.unlockedTier ~= nil then
			line(`Unlocked: {tierName(report.unlockedTier)}`, 15, C.accent, Enum.Font.GothamBold)
		end
		if #report.rackets > 0 then
			local names: { string } = {}
			for _, id in report.rackets do
				table.insert(names, EquipmentTuning.RACKETS[id].name)
			end
			line(`New rackets: {table.concat(names, ", ")}`, 14, C.text)
		end
	else
		line("Back to the bracket for your next match.", 14, C.muted)
	end
	button(resultCard, "Continue", function()
		report = nil
		render()
	end, { Size = UDim2.new(1, 0, 0, BUTTON_H) }, true)
end

render = function()
	showReport()
	clear()
	if state ~= nil then
		coinLabel.Text = `{state.coins} coins`
	end
	if state == nil then
		label(body, if busy then "Loading..." else "The career desk is not answering. Close it and open it again.", 14, C.muted)
	elseif state.character == nil then
		characterForm(body, true)
	elseif state.tournament ~= nil then
		tournamentView(body)
	elseif editing then
		characterForm(body, false)
	else
		characterCard(body)
		label(body, "Tournaments", 16, C.accent, Enum.Font.GothamBold)
		for i, tier in CareerTuning.TIERS do
			tierCard(body, tier, i)
		end
	end
end

-- ---------- opening and closing ----------
local function onCloseKey(_name: string, inputState: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
	if inputState == Enum.UserInputState.Begin then
		if report ~= nil then
			report = nil
			render()
		else
			setOpen(false)
		end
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
		ContextActionService:BindActionAtPriority("CloseCareer", onCloseKey, false, Enum.ContextActionPriority.High.Value, Enum.KeyCode.Escape, Enum.KeyCode.ButtonB)
		if UserInputService.GamepadEnabled then
			GuiService.SelectedObject = closeBtn.inst
		end
		confirmAbandon = false
		render()
		act("get", nil) -- a fresh look at the server's state
	else
		ContextActionService:UnbindAction("CloseCareer")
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

-- after a match ends (or is not finished) the server sends the new state, and the result card to show
careerChanged.OnClientEvent:Connect(function(msg: any)
	if type(msg) ~= "table" then
		return
	end
	if type(msg.state) == "table" then
		state = msg.state
	end
	if type(msg.report) == "table" then
		report = msg.report
	end
	editing, draft = false, nil
	setOpen(true)
	render()
	if type(msg.notice) == "string" then
		toast(msg.notice, true)
	end
end)

ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, who: Player)
	if who ~= player or prompt.Name ~= "OpenCareer" then
		return
	end
	local desk = workspace:FindFirstChild("CareerDesk")
	if desk == nil or not prompt:IsDescendantOf(desk) then
		return
	end
	setOpen(true)
end)

-- a match or practice starting closes the career panel (it reopens with the result after a career match)
task.spawn(function()
	local MatchProtocol = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MatchProtocol")) :: any
	local state = remotes:WaitForChild(MatchProtocol.REMOTES.state) :: RemoteEvent
	state.OnClientEvent:Connect(function()
		setOpen(false)
	end)
end)
