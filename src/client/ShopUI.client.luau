--!strict
-- The racket shop. Opens when the player triggers a ProximityPrompt named "OpenShop" inside
-- workspace.RacketShop (optional string attribute RacketId opens it on that racket). Built in code.
-- The server (Shop.server) decides everything; this script only shows the profile and sends requests.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local ContextActionService = game:GetService("ContextActionService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Tuning = require(Shared:WaitForChild("EquipmentTuning")) :: any
local CareerTuning = require(Shared:WaitForChild("CareerTuning")) :: any
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local shopAction = remotes:WaitForChild("ShopAction") :: RemoteFunction
local profileChanged = remotes:WaitForChild("ProfileChanged") :: RemoteEvent
local storeInfo = remotes:WaitForChild("StoreInfo", 10) :: RemoteFunction?

-- ---------- theme: dark, one accent ----------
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
}
local PAD = 12 -- the one spacing unit
local CARD_H, GAP = 104, 8
local BUTTON_H = 44 -- minimum touch target

local RACKET_ORDER: { string } = Tuning.RACKET_ORDER -- starters first, then each tier's three
local STRING_ORDER = { "ironweave70", "allcourt68", "steelcore68", "snapline65", "silkweave63", "gripduo6761" }
local SLOTS = { "main", "spare1", "spare2" }
local SLOT_NAME: { [string]: string } = { main = "Main", spare1 = "Spare 1", spare2 = "Spare 2" }
local TENSIONS = { "low", "medium", "high" }
local EFFECT_NAME = { power = "power", control = "control", sweetSpot = "sweet spot", swing = "swing", touch = "touch" }
local EFFECT_KEYS = { "power", "control", "sweetSpot", "swing", "touch" }

-- which tournament unlocks each racket
local unlockTier: { [string]: string } = {}
for tierId, ids in Tuning.UNLOCKS do
	for _, id in ids do
		for _, tier in CareerTuning.TIERS do
			if tier.id == tierId then
				unlockTier[id] = tier.name
			end
		end
	end
end

-- ---------- small helpers ----------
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
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
	}, nil)
	if props then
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

local function commas(n: number): string
	local s = string.reverse(tostring(math.floor(n)))
	s = string.gsub(s, "(%d%d%d)", "%1,")
	s = string.reverse(s)
	s = string.gsub(s, "^,", "")
	return s
end

local function cap(s: string): string
	return string.upper(string.sub(s, 1, 1)) .. string.sub(s, 2)
end

local function signed(v: number): string
	return if v > 0 then `+{v}` else tostring(v)
end

-- ---------- buttons: hover and press tweens, a disabled look, a selected look ----------
type Btn = { inst: any, stroke: any, enabled: boolean, base: Color3, ink: Color3, paint: (string) -> () }

local function button(parent: Instance, text: string, onClick: () -> (), props: { [string]: any }?): Btn
	local btn = make("TextButton", {
		Text = text, Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = C.text, BackgroundColor3 = C.card,
		AutoButtonColor = false, TextTruncate = Enum.TextTruncate.AtEnd, Size = UDim2.new(0, 96, 0, BUTTON_H),
	}, nil)
	if props then
		for k, v in props do
			btn[k] = v
		end
	end
	btn.Parent = parent
	corner(btn, 10)
	local b: Btn = { inst = btn, stroke = stroke(btn, C.line, 1), enabled = true, base = btn.BackgroundColor3, ink = btn.TextColor3, paint = function() end }
	local hover = false
	b.paint = function(mode: string)
		if not b.enabled then
			tweenTo(btn, { BackgroundColor3 = C.disabled, TextColor3 = C.muted, TextTransparency = 0 }) -- readable on the dark fill
			return
		end
		local col = b.base
		if mode == "hover" then
			col = col:Lerp(Color3.new(1, 1, 1), 0.1)
		elseif mode == "press" then
			col = col:Lerp(Color3.new(0, 0, 0), 0.2)
		end
		tweenTo(btn, { BackgroundColor3 = col, TextColor3 = b.ink, TextTransparency = 0 })
	end
	btn.MouseEnter:Connect(function()
		hover = true
		b.paint("hover")
	end)
	btn.MouseLeave:Connect(function()
		hover = false
		b.paint("idle")
	end)
	btn.MouseButton1Down:Connect(function()
		b.paint("press")
	end)
	btn.MouseButton1Up:Connect(function()
		b.paint(if hover then "hover" else "idle")
	end)
	btn.Activated:Connect(function()
		if b.enabled then
			onClick()
		end
	end)
	return b
end

local function setEnabled(b: Btn, enabled: boolean)
	if b.enabled ~= enabled then
		b.enabled = enabled
		b.paint("idle")
	end
end

-- the accent fill marks the chosen tab, slot or tension
local function setPrimary(b: Btn, primary: boolean)
	b.base = if primary then C.accent else C.card
	b.ink = if primary then C.onAccent else C.text
	b.paint("idle")
end

-- the accent outline marks the chosen card
local function setOutlined(b: Btn, on: boolean)
	b.stroke.Color = if on then C.accent else C.line
	b.stroke.Thickness = if on then 2 else 1
end

local function scroller(parent: Instance, props: { [string]: any }): any
	local s = make("ScrollingFrame", {
		BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 5, ScrollBarImageColor3 = C.line,
		AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.Y,
	}, nil)
	for k, v in props do
		s[k] = v
	end
	s.Parent = parent
	make("UIListLayout", { Padding = UDim.new(0, GAP), SortOrder = Enum.SortOrder.LayoutOrder }, s)
	make("UIPadding", { PaddingRight = UDim.new(0, 10) }, s)
	return s
end

-- ---------- the profile, as last sent by the server ----------
local profile: any = nil
local selRacket = RACKET_ORDER[1]
local selSlot = "main"
local selString = "allcourt68"
local selTension = "medium"
local refresh: () -> () = function() end
local buyWithRobux: (string) -> ()
-- The Robux store as last sent by the server (StoreInfo "get"): nil until it answers.
-- { restricted, rackets = { [id] = { available, price } }, box = { available, price, odds = { { id, tenths } } }? }
local store: any = nil

local function slotOf(id: string): string?
	for _, slot in SLOTS do
		local s = profile.bag[slot]
		if s ~= nil and s.racket == id then
			return slot
		end
	end
	return nil
end

-- ---------- gui skeleton ----------
local gui = make("ScreenGui", {
	Name = "ShopGui", ResetOnSpawn = false, DisplayOrder = 10, IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, player:WaitForChild("PlayerGui"))

local fetching = false
local needsRefetch = false
local fetchStore: () -> () = function() end
local open = false
local setOpen: (boolean) -> () = function() end

-- clicking outside the panel closes it (the panel is Active, so clicks on it never reach the dim)
local dim = make("TextButton", {
	Text = "", AutoButtonColor = false, BackgroundColor3 = C.dim, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1),
	Visible = false,
}, gui)
dim.Activated:Connect(function()
	setOpen(false)
end)

local panel = make("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.94, 0.9),
	BackgroundColor3 = C.panel, Active = true,
}, dim)
make("UISizeConstraint", { MaxSize = Vector2.new(900, 580), MinSize = Vector2.new(320, 240) }, panel)
corner(panel, 14)
stroke(panel, C.line, 1)
padding(panel, PAD)
local openScale = make("UIScale", { Scale = 0.92 }, panel)

-- header: tabs on the left, coins and the close button on the right
local header = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, BUTTON_H) }, panel)
local tabs = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(0.6, 0, 1, 0) }, header)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8) }, tabs)
local tabButtons: { [string]: Btn } = {}
local pages: { [string]: any } = {}
local function showTab(name: string)
	for id, b in tabButtons do
		setPrimary(b, id == name)
		pages[id].Visible = id == name
	end
end
tabButtons.rackets = button(tabs, "Rackets", function()
	showTab("rackets")
end, { Size = UDim2.new(0, 112, 1, 0) })
tabButtons.strings = button(tabs, "Strings", function()
	showTab("strings")
end, { Size = UDim2.new(0, 112, 1, 0) })

local closeBtn = button(header, "X", function()
	setOpen(false)
end, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.fromOffset(BUTTON_H, BUTTON_H), TextSize = 18 })
local coinLabel = label(header, "", 16, C.accent, Enum.Font.GothamBold, {
	AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -(BUTTON_H + 12), 0.5, 0), Size = UDim2.new(0.38, 0, 1, 0),
	TextXAlignment = Enum.TextXAlignment.Right,
})

local body = make("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, BUTTON_H + PAD), Size = UDim2.new(1, 0, 1, -(BUTTON_H + PAD)) }, panel)
pages.rackets = make("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, body)
pages.strings = make("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false }, body)

-- toast: errors and confirmations, never an alert
local toastBox = make("CanvasGroup", {
	AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -24), AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.new(),
	BackgroundColor3 = C.card, GroupTransparency = 1, Visible = false, ZIndex = 5,
}, dim)
corner(toastBox, 10)
local toastStroke = stroke(toastBox, C.accent, 1)
make("UIPadding", { PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 16), PaddingTop = UDim.new(0, 10), PaddingBottom = UDim.new(0, 10) }, toastBox)
local toastText = label(toastBox, "", 14, C.text, Enum.Font.GothamMedium, { AutomaticSize = Enum.AutomaticSize.XY, Size = UDim2.new(), TextTruncate = Enum.TextTruncate.None, TextWrapped = true })
make("UISizeConstraint", { MaxSize = Vector2.new(520, math.huge) }, toastBox)
local toastToken = 0
local function toast(msg: string, isError: boolean)
	toastToken += 1
	local mine = toastToken
	toastText.Text = msg
	toastStroke.Color = if isError then C.bad else C.accent
	toastBox.Visible = true
	tweenTo(toastBox, { GroupTransparency = 0 }, 0.15)
	task.delay(2.6, function()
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

-- one request at a time; the server's answer is the truth
local busy = false
local function act(action: string, args: { [string]: any }, okMessage: string)
	if busy then
		return
	end
	busy = true
	task.spawn(function()
		local ok, res = pcall(function()
			return shopAction:InvokeServer(action, args)
		end)
		busy = false
		if not ok or type(res) ~= "table" then
			toast("The shop is not answering, try again", true)
			return
		end
		if res.profile ~= nil then
			profile = res.profile
			refresh()
		end
		if res.ok then
			toast(okMessage, false)
		else
			toast(cap(tostring(res.reason or "refused")), true)
		end
	end)
end

-- Robux purchases: the server opens Roblox's purchase window (and refuses owned rackets, restricted players
-- and ids that are not set yet); the grant arrives later through ProfileChanged.
local storeBusy = false
buyWithRobux = function(key: string)
	if storeBusy or storeInfo == nil then
		return
	end
	storeBusy = true
	task.spawn(function()
		local ok, res = pcall(function()
			return (storeInfo :: RemoteFunction):InvokeServer("buy", key)
		end)
		storeBusy = false
		if not ok or type(res) ~= "table" then
			toast("The shop is not answering, try again", true)
		elseif not res.ok then
			toast(cap(tostring(res.reason or "refused")), true)
		end
	end)
end

local function robuxEntry(id: string): any?
	return if store ~= nil then store.rackets[id] else nil
end

-- ---------- rackets page ----------
-- v is an effect on the -4..+4 scale drawn from the centre; with `range` set, v is a 0..1 share drawn from the left in
-- a neutral colour (a spec, not good or bad)
local function bar(parent: Instance, name: string, v: number, text: string, range: boolean?)
	local row = make("Frame", { BackgroundTransparency = 1 }, parent)
	label(row, name, 12, C.muted, nil, { Size = UDim2.new(0.38, 0, 1, 0) })
	local track = make("Frame", {
		BackgroundColor3 = C.track, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromScale(0.4, 0.5),
		Size = UDim2.new(0.42, 0, 0, 8),
	}, row)
	corner(track, 4)
	if range then
		local fill = make("Frame", { BackgroundColor3 = C.muted, BorderSizePixel = 0, Size = UDim2.fromScale(math.clamp(v, 0, 1), 1) }, track)
		corner(fill, 4)
		label(row, text, 12, C.text, Enum.Font.GothamBold, {
			AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0.18, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Right,
		})
		return
	end
	if v ~= 0 then
		local frac = math.clamp(math.abs(v), 0, 4) / 8
		local fill = make("Frame", {
			BackgroundColor3 = if v > 0 then C.accent else C.bad, BorderSizePixel = 0, Size = UDim2.fromScale(frac, 1),
			Position = UDim2.fromScale(if v > 0 then 0.5 else 0.5 - frac, 0),
		}, track)
		corner(fill, 4)
	end
	make("Frame", { BackgroundColor3 = C.text, BackgroundTransparency = 0.45, BorderSizePixel = 0, Size = UDim2.new(0, 2, 1, 4), Position = UDim2.new(0.5, -1, 0, -2) }, track)
	label(row, text, 12, if v > 0 then C.accent elseif v < 0 then C.bad else C.muted, Enum.Font.GothamBold, {
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0.18, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Right,
	})
end

local racketList = scroller(pages.rackets, { Size = UDim2.new(1, 0, 1, -(60 + PAD)) })
local cards: { [string]: { btn: Btn, state: any } } = {}
local function selectRacket(id: string)
	selRacket = id
	for rid, c in cards do
		setOutlined(c.btn, rid == id)
	end
	refresh()
end

-- The list is grouped by tier: a header, then that tier's rackets. yOf[id] is the card's scroll offset.
local HEADER_H = 24
local yOf: { [string]: number } = {}
local listY, lastGroup = 0, ""
for i, id in RACKET_ORDER do
	local r = Tuning.RACKETS[id]
	local group = r.tier or "starter"
	if group ~= lastGroup then
		lastGroup = group
		local title = "Starter"
		for _, tier in CareerTuning.TIERS do
			if tier.id == group then
				title = tier.name
			end
		end
		label(racketList, title, 14, C.accent, Enum.Font.GothamBold, { Size = UDim2.new(1, 0, 0, HEADER_H), LayoutOrder = i * 2 - 1 })
		listY += HEADER_H + GAP
	end
	yOf[id] = listY
	listY += CARD_H + GAP
	local btn = button(racketList, "", function()
		selectRacket(id)
	end, { Size = UDim2.new(1, 0, 0, CARD_H), LayoutOrder = i * 2 })
	padding(btn.inst, PAD)
	local info = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(0.42, 0, 1, 0) }, btn.inst)
	label(info, r.name, 17, C.text, Enum.Font.GothamBold, { Size = UDim2.new(1, 0, 0, 22) })
	label(info, r.role, 13, C.muted, nil, { Position = UDim2.fromOffset(0, 24), Size = UDim2.new(1, 0, 0, 16) })
	local state = label(info, "", 13, C.muted, Enum.Font.GothamMedium, {
		Position = UDim2.fromOffset(0, 46), Size = UDim2.new(1, 0, 0, 32), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local bars = make("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5), Size = UDim2.new(0.55, 0, 0, 78) }, btn.inst)
	make("UIGridLayout", {
		CellSize = UDim2.new(0.5, -7, 0, 22), CellPadding = UDim2.fromOffset(14, 6), FillDirectionMaxCells = 2,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, bars)
	bar(bars, "Power", r.effects.power, signed(r.effects.power))
	bar(bars, "Control", r.effects.control, signed(r.effects.control))
	bar(bars, "Sweet spot", r.effects.sweetSpot, signed(r.effects.sweetSpot))
	bar(bars, "Swing", r.effects.swing, signed(r.effects.swing))
	bar(bars, "Touch", r.effects.touch, signed(r.effects.touch))
	-- the frame's tension limit, 27..31 lbs: a spec, so a neutral bar filled from the left
	bar(bars, "Max lbs", (r.maxTension - 26) / 5, tostring(r.maxTension), true)
	cards[id] = { btn = btn, state = state }
end

-- ---------- the Pro Racket Box: a paid random item, so the odds are one clearly labelled Details button away ----------
-- Hidden for players where Roblox restricts paid random items (they can still buy rackets one by one).
local BOX_ORDER = #RACKET_ORDER * 2 + 1
local boxHeader = label(racketList, "Pro Racket Box", 14, C.accent, Enum.Font.GothamBold, { Size = UDim2.new(1, 0, 0, HEADER_H), LayoutOrder = BOX_ORDER, Visible = false })
local boxCard = make("Frame", { BackgroundColor3 = C.card, Size = UDim2.new(1, 0, 0, CARD_H), LayoutOrder = BOX_ORDER + 1, Visible = false }, racketList)
corner(boxCard, 10)
stroke(boxCard, C.line, 1)
padding(boxCard, PAD)
local boxInfo = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -270, 1, 0) }, boxCard)
label(boxInfo, "Pro Racket Box", 17, C.text, Enum.Font.GothamBold, { Size = UDim2.new(1, 0, 0, 22) })
label(boxInfo, "One random national or masters racket you do not own yet.", 13, C.muted, nil, { Position = UDim2.fromOffset(0, 24), Size = UDim2.new(1, 0, 0, 16) })
local boxState = label(boxInfo, "", 13, C.muted, Enum.Font.GothamMedium, {
	Position = UDim2.fromOffset(0, 46), Size = UDim2.new(1, 0, 0, 32), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top,
})
local boxBtns = make("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5), Size = UDim2.new(0, 264, 0, BUTTON_H) }, boxCard)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, boxBtns)
local oddsLayer: any = nil
local boxDetailsBtn = button(boxBtns, "Details", function()
	oddsLayer.Visible = true
end, { Size = UDim2.fromOffset(96, BUTTON_H), LayoutOrder = 1 }) -- before the buy button, always
local boxBuyBtn = button(boxBtns, "Buy", function()
	buyWithRobux("box")
end, { Size = UDim2.fromOffset(162, BUTTON_H), LayoutOrder = 2 })
setPrimary(boxBuyBtn, true)

-- the odds window: every racket still in the box with its percentage, adding up to exactly 100%
oddsLayer = make("TextButton", {
	Text = "", AutoButtonColor = false, BackgroundColor3 = C.dim, BackgroundTransparency = 0.2, Size = UDim2.fromScale(1, 1),
	Visible = false, ZIndex = 5,
}, panel)
oddsLayer.Activated:Connect(function()
	oddsLayer.Visible = false
end)
local oddsBox = make("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(0.9, 0, 0.9, 0), BackgroundColor3 = C.card, Active = true,
}, oddsLayer)
make("UISizeConstraint", { MaxSize = Vector2.new(440, 420) }, oddsBox)
corner(oddsBox, 12)
stroke(oddsBox, C.line, 1)
padding(oddsBox, PAD)
label(oddsBox, "Pro Racket Box: odds", 17, C.text, Enum.Font.GothamBold, { Size = UDim2.new(1, -(BUTTON_H + 8), 0, 24) })
button(oddsBox, "X", function()
	oddsLayer.Visible = false
end, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.fromOffset(BUTTON_H, BUTTON_H), TextSize = 18 })
local oddsList = scroller(oddsBox, { Position = UDim2.fromOffset(0, BUTTON_H + 8), Size = UDim2.new(1, 0, 1, -(BUTTON_H + 8 + 62)) })
local oddsNote = label(oddsBox, "", 12, C.muted, nil, {
	AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 56), TextWrapped = true, TextTruncate = Enum.TextTruncate.None,
	TextYAlignment = Enum.TextYAlignment.Bottom,
})
local oddsRows: { any } = {}

local function pct(tenths: number): string
	return string.format("%.1f%%", tenths / 10)
end

local function refreshBox()
	local box = if store ~= nil and not store.restricted then store.box else nil
	boxHeader.Visible = box ~= nil
	boxCard.Visible = box ~= nil
	if box == nil then
		oddsLayer.Visible = false
		return
	end
	local odds: { any } = box.odds
	for _, row in oddsRows do
		row:Destroy()
	end
	table.clear(oddsRows)
	local total = 0
	for i, o in odds do
		total += o.tenths
		local r = Tuning.RACKETS[o.id]
		local row = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 26), LayoutOrder = i }, oddsList)
		label(row, `{r.name} ({cap(tostring(r.tier))})`, 14, C.text, nil, { Size = UDim2.new(0.7, 0, 1, 0) })
		label(row, pct(o.tenths), 14, C.accent, Enum.Font.GothamBold, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0.28, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Right })
		table.insert(oddsRows, row)
	end
	local totalRow = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 26), LayoutOrder = #odds + 1 }, oddsList)
	label(totalRow, "Total", 14, C.muted, Enum.Font.GothamBold, { Size = UDim2.new(0.7, 0, 1, 0) })
	label(totalRow, pct(total), 14, C.muted, Enum.Font.GothamBold, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0.28, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Right })
	table.insert(oddsRows, totalRow)
	oddsNote.Text = "You get one racket from this list. Only rackets you do not own are in it, so the odds change as you collect them. Percentages are rounded to 0.1% so the list adds up to exactly 100%."
	if #odds == 0 then
		boxState.Text = "You own them all."
		boxBuyBtn.inst.Text = "You own them all"
		setEnabled(boxBuyBtn, false)
		setEnabled(boxDetailsBtn, false)
		return
	end
	setEnabled(boxDetailsBtn, true)
	boxState.Text = "Random: tap Details for each racket's exact odds before you buy."
	if not box.available then
		boxBuyBtn.inst.Text = "Coming soon"
		setEnabled(boxBuyBtn, false)
	else
		boxBuyBtn.inst.Text = if box.price ~= nil then `Buy for R$ {commas(box.price)}` else "Buy"
		setEnabled(boxBuyBtn, true)
	end
end

-- the detail strip under the list: what is selected, and Buy / Equip
local footer = make("Frame", {
	AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 60), BackgroundColor3 = C.card,
}, pages.rackets)
corner(footer, 10)
stroke(footer, C.line, 1)
make("UIPadding", { PaddingLeft = UDim.new(0, PAD), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, footer)
local footName = label(footer, "", 16, C.text, Enum.Font.GothamBold, { Size = UDim2.new(1, -474, 0, 20) })
local footNote = label(footer, "", 12, C.muted, nil, { Position = UDim2.fromOffset(0, 22), Size = UDim2.new(1, -474, 0, 22) })
local footBtns = make("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 462, 1, 0) }, footer)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right, Padding = UDim.new(0, 6) }, footBtns)
local buyBtn = button(footBtns, "Buy", function()
	local r = Tuning.RACKETS[selRacket]
	if r.robux then
		buyWithRobux(selRacket)
	else
		act("buy", { racketId = selRacket }, `Bought {r.name}`)
	end
end, { Size = UDim2.fromOffset(150, BUTTON_H) })
setPrimary(buyBtn, true)
local equipBtns: { [string]: Btn } = {}
for _, slot in SLOTS do
	equipBtns[slot] = button(footBtns, "", function()
		act("equip", { racketId = selRacket, slot = slot }, `{Tuning.RACKETS[selRacket].name} is now {SLOT_NAME[slot]}`)
	end, { Size = UDim2.fromOffset(96, BUTTON_H) })
end

local function refreshRackets()
	for id, c in cards do
		local r = Tuning.RACKETS[id]
		local slot = slotOf(id)
		if slot ~= nil then
			c.state.Text = `Equipped - {SLOT_NAME[slot]}`
			c.state.TextColor3 = C.accent
		elseif profile.owned[id] then
			c.state.Text = "Owned"
			c.state.TextColor3 = C.text
		elseif r.robux then
			local e = robuxEntry(id)
			local how = if e ~= nil and e.available then (if e.price ~= nil then `buy for R$ {commas(e.price)}` else "buy with Robux") else "Robux: coming soon"
			c.state.Text = `Win the {unlockTier[id] or "tournament"} or {how}`
			c.state.TextColor3 = C.muted
		else
			c.state.Text = `Win the {unlockTier[id] or "tournament"} to unlock, or buy for {r.price}`
			c.state.TextColor3 = C.muted
		end
	end
	local r = Tuning.RACKETS[selRacket]
	local owned = profile.owned[selRacket] == true
	footName.Text = r.name
	if owned then
		footNote.Text = "Put it in the bag as Main or a spare."
		buyBtn.inst.Text = "Owned"
		setEnabled(buyBtn, false)
	elseif r.robux then
		local e = robuxEntry(selRacket)
		local live = e ~= nil and e.available
		footNote.Text = if live then `Win the {unlockTier[selRacket] or "tournament"} or buy it with Robux.` else `Win the {unlockTier[selRacket] or "tournament"}. Robux: coming soon.`
		buyBtn.inst.Text = if not live then "Coming soon" elseif e.price ~= nil then `Buy for R$ {commas(e.price)}` else "Buy with Robux"
		setEnabled(buyBtn, live)
	elseif r.price == nil then
		footNote.Text = "Not for sale."
		buyBtn.inst.Text = "Buy"
		setEnabled(buyBtn, false)
	else
		local missing = r.price - profile.coins
		footNote.Text = if missing > 0 then `You need {commas(missing)} more coins.` else `Win the {unlockTier[selRacket] or "tournament"} to unlock it, or buy now.`
		buyBtn.inst.Text = `Buy {commas(r.price)}`
		setEnabled(buyBtn, missing <= 0)
	end
	local where = slotOf(selRacket)
	for _, slot in SLOTS do
		equipBtns[slot].inst.Text = if where == slot then `In {SLOT_NAME[slot]}` else `Set {SLOT_NAME[slot]}`
		setEnabled(equipBtns[slot], owned and where ~= slot)
	end
end

-- ---------- strings page ----------
local slotRow = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 52) }, pages.strings)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8) }, slotRow)
local slotBtns: { [string]: Btn } = {}
for _, slot in SLOTS do
	slotBtns[slot] = button(slotRow, "", function()
		selSlot = slot
		refresh()
	end, { Size = UDim2.new(1 / 3, -6, 1, 0), TextSize = 13, TextWrapped = true, TextTruncate = Enum.TextTruncate.None, Font = Enum.Font.GothamMedium })
end

local stringList = scroller(pages.strings, { Position = UDim2.fromOffset(0, 52 + GAP), Size = UDim2.new(1, 0, 1, -(52 + GAP + 60 + GAP)) })
local stringCards: { [string]: { btn: Btn, cost: any } } = {}

local function effectsText(e: { [string]: number }): string
	local parts = {}
	for _, key in EFFECT_KEYS do
		if e[key] ~= 0 then
			table.insert(parts, `{signed(e[key])} {EFFECT_NAME[key]}`)
		end
	end
	return if #parts == 0 then "No effects" else table.concat(parts, ", ")
end

local function wearText(w: number): string
	return if w <= 0.06 then "Very durable" elseif w <= 0.09 then "Durable" elseif w <= 0.11 then "Average life" elseif w <= 0.13 then "Short life" else "Wears fast"
end

for i, id in STRING_ORDER do
	local s = Tuning.STRINGS[id]
	local btn = button(stringList, "", function()
		selString = id
		refresh()
	end, { Size = UDim2.new(1, 0, 0, 78), LayoutOrder = i })
	padding(btn.inst, PAD)
	label(btn.inst, s.name, 16, C.text, Enum.Font.GothamBold, { Size = UDim2.new(0.6, 0, 0, 20) })
	label(btn.inst, `{string.format("%.2f", s.gauge)} mm - {wearText(s.baseWear)}`, 13, C.muted, nil, { Position = UDim2.fromOffset(0, 22), Size = UDim2.new(0.6, 0, 0, 16) })
	label(btn.inst, effectsText(s.effects), 13, C.text, nil, { Position = UDim2.fromOffset(0, 41), Size = UDim2.new(1, 0, 0, 16) })
	local cost = label(btn.inst, `{s.restringCost} coins`, 15, C.accent, Enum.Font.GothamBold, {
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0.38, 0, 0, 20), TextXAlignment = Enum.TextXAlignment.Right,
	})
	stringCards[id] = { btn = btn, cost = cost }
end

local strip = make("Frame", {
	AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 60), BackgroundColor3 = C.card,
}, pages.strings)
corner(strip, 10)
stroke(strip, C.line, 1)
make("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, strip)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8) }, strip)
local tensionBtns: { [string]: Btn } = {}
for _, t in TENSIONS do
	tensionBtns[t] = button(strip, "", function()
		selTension = t
		refresh()
	end, { Size = UDim2.new(0.2, -8, 1, 0) })
end
local restringBtn = button(strip, "Restring", function()
	act("restring", { slot = selSlot, stringId = selString, tension = selTension }, "Restrung")
end, { Size = UDim2.new(0.4, -8, 1, 0) })
setPrimary(restringBtn, true)

local function refreshStrings()
	local racketInSlot = profile.bag[selSlot]
	for _, slot in SLOTS do
		local s = profile.bag[slot]
		local second = "Empty"
		if s ~= nil then
			local cond = if s.broken then "broken" else tostring(math.floor(s.condition + 0.5)) .. "%"
			second = `{Tuning.RACKETS[s.racket].name} - {cond}`
		end
		slotBtns[slot].inst.Text = `{SLOT_NAME[slot]}\n{second}`
		setPrimary(slotBtns[slot], slot == selSlot)
	end
	for id, c in stringCards do
		setOutlined(c.btn, id == selString)
		c.cost.TextColor3 = if profile.coins >= Tuning.STRINGS[id].restringCost then C.accent else C.bad
	end
	local maxLbs = if racketInSlot ~= nil then Tuning.RACKETS[racketInSlot.racket].maxTension else 0
	if Tuning.TENSIONS[selTension].lbs > maxLbs and racketInSlot ~= nil then
		selTension = "medium" -- always allowed
	end
	for _, t in TENSIONS do
		local lbs = Tuning.TENSIONS[t].lbs
		tensionBtns[t].inst.Text = `{cap(t)} {lbs} lb`
		setPrimary(tensionBtns[t], t == selTension)
		setEnabled(tensionBtns[t], racketInSlot ~= nil and lbs <= maxLbs)
	end
	local cost = Tuning.STRINGS[selString].restringCost
	restringBtn.inst.Text = `Restring - {cost} coins`
	setEnabled(restringBtn, racketInSlot ~= nil and profile.coins >= cost)
end

-- ---------- refresh, open and close ----------
refresh = function()
	if profile == nil then
		return
	end
	coinLabel.Text = `{commas(profile.coins)} coins`
	refreshRackets()
	refreshBox()
	refreshStrings()
end

local function onCloseKey(_name: string, state: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin then
		if oddsLayer.Visible then
			oddsLayer.Visible = false -- Escape closes the odds first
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
		ContextActionService:BindActionAtPriority("CloseShop", onCloseKey, false, Enum.ContextActionPriority.High.Value, Enum.KeyCode.Escape, Enum.KeyCode.ButtonB)
		if UserInputService.GamepadEnabled then
			GuiService.SelectedObject = closeBtn.inst
		end
		refresh()
		fetchStore()
	else
		oddsLayer.Visible = false
		ContextActionService:UnbindAction("CloseShop")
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

showTab("rackets")
selectRacket(RACKET_ORDER[1])

fetchStore = function()
	if storeInfo == nil then
		return
	end
	if fetching then
		needsRefetch = true -- ask again when this one answers, so the odds never stay stale
		return
	end
	fetching = true
	needsRefetch = false
	task.spawn(function()
		local ok, res = pcall(function()
			return (storeInfo :: RemoteFunction):InvokeServer("get")
		end)
		fetching = false
		if ok and type(res) == "table" and res.ok and type(res.info) == "table" then
			store = res.info
			refresh()
		end
		if needsRefetch then
			fetchStore()
		end
	end)
end

-- a racket that arrives through ProfileChanged and was not owned before came from a purchase (or a tournament)
profileChanged.OnClientEvent:Connect(function(p: any)
	local before = profile
	profile = p
	if before ~= nil then
		for id, r in Tuning.RACKETS do
			if r.robux and p.owned[id] and not before.owned[id] then
				toast(`You got {r.name}!`, false)
			end
		end
		fetchStore() -- the box odds follow what is owned
	end
	refresh()
end)
task.spawn(function()
	local ok, res = pcall(function()
		return shopAction:InvokeServer("get", {})
	end)
	if ok and type(res) == "table" and res.profile ~= nil then
		profile = res.profile
		refresh()
	end
	fetchStore()
end)

-- agy's building: any ProximityPrompt named OpenShop under workspace.RacketShop (it may appear late, so look
-- it up when a prompt fires). An optional string attribute RacketId opens the shop on that racket.
ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, who: Player)
	if who ~= player or prompt.Name ~= "OpenShop" then
		return
	end
	local shop = workspace:FindFirstChild("RacketShop")
	if shop == nil or not prompt:IsDescendantOf(shop) then
		return
	end
	setOpen(true)
	local id = prompt:GetAttribute("RacketId")
	if type(id) == "string" and Tuning.RACKETS[id] ~= nil then
		showTab("rackets")
		selectRacket(id)
		racketList.CanvasPosition = Vector2.new(0, yOf[id] or 0)
	end
end)

-- a match or practice on a court closes the shop (the player walked onto a pad with the shop still open)
task.spawn(function()
	local MatchProtocol = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MatchProtocol")) :: any
	local state = remotes:WaitForChild(MatchProtocol.REMOTES.state) :: RemoteEvent
	state.OnClientEvent:Connect(function()
		setOpen(false)
	end)
end)
