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
local Looks = require(Shared:WaitForChild("Looks")) :: any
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
local SHOE_ORDER: { string } = Tuning.SHOE_ORDER
local SLOTS = { "main", "spare1", "spare2" }
local SLOT_NAME: { [string]: string } = { main = "Main", spare1 = "Spare 1", spare2 = "Spare 2" }
local TENSIONS = { "low", "medium", "high" }
local EFFECT_NAME = { power = "power", control = "control", sweetSpot = "sweet spot", swing = "swing", touch = "touch" }
local EFFECT_KEYS = { "power", "control", "sweetSpot", "swing", "touch" }
local SHOE_STAT_LABELS = {
	{ key = "speed", name = "Speed" },
	{ key = "recovery", name = "Recovery" },
	{ key = "stamina", name = "Stamina" },
	{ key = "grip", name = "Grip" },
}
local BALANCE_LABEL: { [string]: string } = { headHeavy = "Head-Heavy", even = "Even", headLight = "Head-Light" }
local FLEX_LABEL: { [string]: string } = { extraStiff = "X-Stiff", stiff = "Stiff", medium = "Medium", flexible = "Flex" }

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
local selShoe: string = SHOE_ORDER[1]
local selKit: string = Looks.KIT_STARTER
local selSocks: string = Looks.SOCKS_STARTER
local refresh: () -> () = function() end
local buyWithRobux: (string) -> ()
-- The Robux store as last sent by the server (StoreInfo "get"): nil until it answers.
-- { restricted, rackets = { [id] = { available, price } }, shoes = { [id] = { available, price } }?, box = { available, price, odds = { { id, tenths } } }? }
local store: any = nil

local function racketDef(id: string): any?
	local r = Tuning.RACKETS[id]
	if r ~= nil then
		return r
	end
	if profile ~= nil and profile.customRackets ~= nil then
		return profile.customRackets[id]
	end
	return nil
end

local function isShoeOwned(id: string): boolean
	if profile == nil then
		return false
	end
	if profile.ownedShoes ~= nil then
		return profile.ownedShoes[id] == true
	end
	return id == Tuning.SHOE_STARTER
end

local function shoeLevelOf(id: string): number
	if profile == nil or profile.shoeLevels == nil then
		return 1
	end
	return profile.shoeLevels[id] or 1
end

local function equippedShoeId(): string
	if profile == nil or profile.equippedShoe == nil then
		return Tuning.SHOE_STARTER
	end
	return profile.equippedShoe
end

local function isKitOwned(id: string): boolean
	if id == Looks.KIT_STARTER then
		return true
	end
	return profile ~= nil and type(profile.ownedKits) == "table" and profile.ownedKits[id] == true
end

local function equippedKitId(): string
	if profile ~= nil and type(profile.equippedKit) == "string" and Looks.KITS[profile.equippedKit] ~= nil then
		return profile.equippedKit
	end
	return Looks.KIT_STARTER
end

local function isSocksOwned(id: string): boolean
	if id == Looks.SOCKS_STARTER then
		return true
	end
	return profile ~= nil and type(profile.ownedSocks) == "table" and profile.ownedSocks[id] == true
end

local function equippedSocksId(): string
	if profile ~= nil and type(profile.equippedSocks) == "string" and Looks.SOCKS[profile.equippedSocks] ~= nil then
		return profile.equippedSocks
	end
	return Looks.SOCKS_STARTER
end

local function toColor3(rgb: { r: number, g: number, b: number }): Color3
	return Color3.fromRGB(rgb.r, rgb.g, rgb.b)
end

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

-- header: tabs on the left, coins and the close button on the right (wraps cleanly on narrow screens)
local header = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, BUTTON_H) }, panel)
local tabs = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(0, 442, 0, BUTTON_H) }, header)
local tabsLayout = make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, tabs)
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
end, { Size = UDim2.new(0, 68, 1, 0), LayoutOrder = 1 })
tabButtons.strings = button(tabs, "Strings", function()
	showTab("strings")
end, { Size = UDim2.new(0, 68, 1, 0), LayoutOrder = 2 })
tabButtons.shoes = button(tabs, "Shoes", function()
	showTab("shoes")
end, { Size = UDim2.new(0, 68, 1, 0), LayoutOrder = 3 })
tabButtons.kits = button(tabs, "Kits", function()
	showTab("kits")
end, { Size = UDim2.new(0, 68, 1, 0), LayoutOrder = 4 })
tabButtons.socks = button(tabs, "Socks", function()
	showTab("socks")
end, { Size = UDim2.new(0, 68, 1, 0), LayoutOrder = 5 })
local forgeBtn = button(tabs, "Forge", function()
	setOpen(false)
	player:SetAttribute("OpenCraftUI", os.clock())
end, { Size = UDim2.new(0, 68, 1, 0), LayoutOrder = 6, TextColor3 = C.accent })
forgeBtn.ink = C.accent
setOutlined(forgeBtn, true)

local closeBtn = button(header, "X", function()
	setOpen(false)
end, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.fromOffset(BUTTON_H, BUTTON_H), TextSize = 18 })
local coinLabel = label(header, "", 16, C.accent, Enum.Font.GothamBold, {
	AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -(BUTTON_H + 12), 0, 0), Size = UDim2.new(1, -(442 + BUTTON_H + 24), 0, BUTTON_H),
	TextXAlignment = Enum.TextXAlignment.Right,
})

local body = make("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, BUTTON_H + PAD), Size = UDim2.new(1, 0, 1, -(BUTTON_H + PAD)) }, panel)
pages.rackets = make("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, body)
pages.strings = make("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false }, body)
pages.shoes = make("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false }, body)
pages.kits = make("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false }, body)
pages.socks = make("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false }, body)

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
	return if store ~= nil and store.rackets ~= nil then store.rackets[id] else nil
end

local function shoeRobuxEntry(id: string): any?
	return if store ~= nil and store.shoes ~= nil then store.shoes[id] else nil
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

-- ---------- custom crafted rackets in racketList ----------
local CUSTOM_ORDER = BOX_ORDER + 2
label(racketList, "Custom Crafted", 14, C.accent, Enum.Font.GothamBold, { Size = UDim2.new(1, 0, 0, HEADER_H), LayoutOrder = CUSTOM_ORDER })
local customCtaCard = button(racketList, "", function()
	setOpen(false)
	player:SetAttribute("OpenCraftUI", os.clock())
end, { Size = UDim2.new(1, 0, 0, 64), LayoutOrder = CUSTOM_ORDER + 100 })
setOutlined(customCtaCard, true)
padding(customCtaCard.inst, PAD)
label(customCtaCard.inst, "Forge a Custom Racket", 16, C.accent, Enum.Font.GothamBold, { Size = UDim2.new(1, 0, 0, 20) })
label(customCtaCard.inst, "Build your own frame specs and colors in the Forge.", 12, C.muted, nil, { Position = UDim2.fromOffset(0, 22), Size = UDim2.new(1, 0, 0, 18) })

local customCardInsts: { [string]: any } = {}
local lastCustomSig = ""

local function customIndex(id: string): number
	local n = string.match(id, "^custom_(%d+)$")
	return if n ~= nil then (tonumber(n) or 0) else 0
end

local function customSpecLine(cr: any): string
	local sp = cr.spec
	return `{sp.weightClass} · {BALANCE_LABEL[sp.balance] or sp.balance} · {FLEX_LABEL[sp.flex] or sp.flex} · {string.format("%.1f", sp.shaftMm)}mm`
end

local function rebuildCustomRackets()
	local customMap = profile.customRackets
	local customIds: { string } = {}
	if type(customMap) == "table" then
		for id in customMap do
			table.insert(customIds, id)
		end
		table.sort(customIds, function(a: string, b: string)
			local na, nb = customIndex(a), customIndex(b)
			if na ~= nb then
				return na < nb
			end
			return a < b
		end)
	end
	local sigParts: { string } = {}
	for _, id: string in customIds do
		local cr = customMap[id]
		table.insert(sigParts, `{id}:{cr.name}:{cr.maxTension}`)
	end
	local sig = table.concat(sigParts, "|")
	if sig == lastCustomSig then
		return
	end
	lastCustomSig = sig
	for id, inst in customCardInsts do
		cards[id] = nil
		inst:Destroy()
	end
	table.clear(customCardInsts)
	for idx, id: string in customIds do
		local cr = customMap[id]
		local btn = button(racketList, "", function()
			selectRacket(id)
		end, { Size = UDim2.new(1, 0, 0, CARD_H), LayoutOrder = CUSTOM_ORDER + idx })
		padding(btn.inst, PAD)
		local info = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(0.42, 0, 1, 0) }, btn.inst)
		label(info, cr.name, 17, C.text, Enum.Font.GothamBold, { Size = UDim2.new(1, 0, 0, 22) })
		label(info, customSpecLine(cr), 13, C.muted, nil, { Position = UDim2.fromOffset(0, 24), Size = UDim2.new(1, 0, 0, 16) })
		local state = label(info, "", 13, C.muted, Enum.Font.GothamMedium, {
			Position = UDim2.fromOffset(0, 46), Size = UDim2.new(1, 0, 0, 32), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		local bars = make("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5), Size = UDim2.new(0.55, 0, 0, 78) }, btn.inst)
		make("UIGridLayout", {
			CellSize = UDim2.new(0.5, -7, 0, 22), CellPadding = UDim2.fromOffset(14, 6), FillDirectionMaxCells = 2,
			SortOrder = Enum.SortOrder.LayoutOrder,
		}, bars)
		bar(bars, "Power", cr.effects.power, signed(cr.effects.power))
		bar(bars, "Control", cr.effects.control, signed(cr.effects.control))
		bar(bars, "Sweet spot", cr.effects.sweetSpot, signed(cr.effects.sweetSpot))
		bar(bars, "Swing", cr.effects.swing, signed(cr.effects.swing))
		bar(bars, "Touch", cr.effects.touch, signed(cr.effects.touch))
		bar(bars, "Max lbs", (cr.maxTension - 26) / 5, tostring(cr.maxTension), true)
		cards[id] = { btn = btn, state = state }
		customCardInsts[id] = btn.inst
		setOutlined(btn, selRacket == id)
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
local footBtnsLayout = make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, footBtns)
local buyBtn = button(footBtns, "Buy", function()
	local r = racketDef(selRacket)
	if r == nil then
		return
	end
	if r.robux then
		buyWithRobux(selRacket)
	elseif r.price ~= nil then
		act("buy", { racketId = selRacket }, `Bought {r.name}`)
	end
end, { Size = UDim2.fromOffset(150, BUTTON_H), LayoutOrder = 1 })
setPrimary(buyBtn, true)
local equipBtns: { [string]: Btn } = {}
for idx, slot in SLOTS do
	equipBtns[slot] = button(footBtns, "", function()
		local r = racketDef(selRacket)
		local name = if r ~= nil then r.name else selRacket
		act("equip", { racketId = selRacket, slot = slot }, `{name} is now {SLOT_NAME[slot]}`)
	end, { Size = UDim2.fromOffset(96, BUTTON_H), LayoutOrder = 1 + idx })
end

local function refreshRackets()
	rebuildCustomRackets()
	for id, c in cards do
		local r = racketDef(id)
		if r == nil then
			continue
		end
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
		elseif r.price == nil then
			c.state.Text = "Not for sale"
			c.state.TextColor3 = C.muted
		else
			c.state.Text = `Win the {unlockTier[id] or "tournament"} to unlock, or buy for {r.price}`
			c.state.TextColor3 = C.muted
		end
	end
	local r = racketDef(selRacket)
	if r == nil then
		selRacket = RACKET_ORDER[1]
		r = racketDef(selRacket)
		for rid, c in cards do
			setOutlined(c.btn, rid == selRacket)
		end
	end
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
			local def = racketDef(s.racket)
			local rName = if def ~= nil then def.name else s.racket
			second = `{rName} - {cond}`
		end
		slotBtns[slot].inst.Text = `{SLOT_NAME[slot]}\n{second}`
		setPrimary(slotBtns[slot], slot == selSlot)
	end
	for id, c in stringCards do
		setOutlined(c.btn, id == selString)
		c.cost.TextColor3 = if profile.coins >= Tuning.STRINGS[id].restringCost then C.accent else C.bad
	end
	local slotDef = if racketInSlot ~= nil then racketDef(racketInSlot.racket) else nil
	local maxLbs = if slotDef ~= nil then slotDef.maxTension else 0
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

-- ---------- shoes page ----------
type StatBarUpdater = (number) -> ()
local function shoeStatBar(parent: Instance, name: string): StatBarUpdater
	local row = make("Frame", { BackgroundTransparency = 1 }, parent)
	label(row, name, 12, C.muted, nil, { Size = UDim2.new(0.42, 0, 1, 0) })
	local track = make("Frame", {
		BackgroundColor3 = C.track, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromScale(0.44, 0.5),
		Size = UDim2.new(0.38, 0, 0, 8),
	}, row)
	corner(track, 4)
	local fill = make("Frame", {
		BackgroundColor3 = C.accent, BorderSizePixel = 0, Size = UDim2.fromScale(0, 1), Visible = false,
	}, track)
	corner(fill, 4)
	local valLabel = label(row, "0", 12, C.muted, Enum.Font.GothamBold, {
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0.16, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Right,
	})
	local maxClamp = Tuning.SHOE_EFFECT_CLAMP or 5
	return function(v: number)
		valLabel.Text = signed(v)
		if v == 0 then
			fill.Visible = false
			valLabel.TextColor3 = C.muted
		else
			fill.Visible = true
			local frac = math.clamp(math.abs(v), 0, maxClamp) / maxClamp
			fill.Size = UDim2.fromScale(frac, 1)
			fill.BackgroundColor3 = if v > 0 then C.accent else C.bad
			valLabel.TextColor3 = if v > 0 then C.accent else C.bad
		end
	end
end

local shoeList = scroller(pages.shoes, { Size = UDim2.new(1, 0, 1, -(60 + PAD)) })
local shoeCards: { [string]: { btn: Btn, badge: any, state: any, bars: { [string]: StatBarUpdater } } } = {}
local function selectShoe(id: string)
	selShoe = id
	for sid, c in shoeCards do
		setOutlined(c.btn, sid == id)
	end
	refresh()
end

for i, id: string in SHOE_ORDER do
	local sh = Tuning.SHOES[id]
	local btn = button(shoeList, "", function()
		selectShoe(id)
	end, { Size = UDim2.new(1, 0, 0, CARD_H), LayoutOrder = i })
	padding(btn.inst, PAD)
	local info = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(0.42, 0, 1, 0) }, btn.inst)
	label(info, sh.name, 16, C.text, Enum.Font.GothamBold, { Size = UDim2.new(1, -54, 0, 22) })
	local badge = label(info, "", 11, C.accent, Enum.Font.GothamBold, {
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 50, 0, 22), TextXAlignment = Enum.TextXAlignment.Right,
	})
	label(info, sh.role, 12, C.muted, nil, { Position = UDim2.fromOffset(0, 24), Size = UDim2.new(1, 0, 0, 16) })
	local state = label(info, "", 13, C.muted, Enum.Font.GothamMedium, {
		Position = UDim2.fromOffset(0, 46), Size = UDim2.new(1, 0, 0, 32), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local barsFrame = make("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5), Size = UDim2.new(0.55, 0, 0, 62) }, btn.inst)
	make("UIGridLayout", {
		CellSize = UDim2.new(0.5, -7, 0, 26), CellPadding = UDim2.fromOffset(14, 8), FillDirectionMaxCells = 2,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, barsFrame)
	local barUpdaters: { [string]: StatBarUpdater } = {}
	for _, spec in SHOE_STAT_LABELS do
		barUpdaters[spec.key] = shoeStatBar(barsFrame, spec.name)
	end
	shoeCards[id] = { btn = btn, badge = badge, state = state, bars = barUpdaters }
end

local shoeFooter = make("Frame", {
	AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 60), BackgroundColor3 = C.card,
}, pages.shoes)
corner(shoeFooter, 10)
stroke(shoeFooter, C.line, 1)
make("UIPadding", { PaddingLeft = UDim.new(0, PAD), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, shoeFooter)
local shoeFootName = label(shoeFooter, "", 16, C.text, Enum.Font.GothamBold, { Size = UDim2.new(1, -392, 0, 20) })
local shoeFootNote = label(shoeFooter, "", 12, C.muted, nil, { Position = UDim2.fromOffset(0, 22), Size = UDim2.new(1, -392, 0, 22) })
local shoeFootBtns = make("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 380, 1, 0) }, shoeFooter)
local shoeFootBtnsLayout = make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, shoeFootBtns)

local shoeBuyBtn = button(shoeFootBtns, "Buy", function()
	local sh = Tuning.SHOES[selShoe]
	if sh == nil then
		return
	end
	if sh.robux then
		buyWithRobux("shoe:" .. selShoe)
	else
		act("buyShoe", { shoeId = selShoe }, `Bought {sh.name}`)
	end
end, { Size = UDim2.fromOffset(136, BUTTON_H), LayoutOrder = 1 })
setPrimary(shoeBuyBtn, true)

local shoeUpgradeBtn = button(shoeFootBtns, "Upgrade", function()
	local sh = Tuning.SHOES[selShoe]
	if sh == nil then
		return
	end
	act("upgradeShoe", { shoeId = selShoe }, `Upgraded {sh.name}`)
end, { Size = UDim2.fromOffset(130, BUTTON_H), LayoutOrder = 2 })

local shoeEquipBtn = button(shoeFootBtns, "Equip", function()
	local sh = Tuning.SHOES[selShoe]
	if sh == nil then
		return
	end
	act("equipShoe", { shoeId = selShoe }, `Equipped {sh.name}`)
end, { Size = UDim2.fromOffset(100, BUTTON_H), LayoutOrder = 3 })

local function refreshShoes()
	local equippedId = equippedShoeId()
	for id: string, c in shoeCards do
		local sh = Tuning.SHOES[id]
		local owned = isShoeOwned(id)
		local lv = shoeLevelOf(id)
		local fx = Tuning.shoeEffectsAt(id, if owned then lv else 1)
		for _, spec in SHOE_STAT_LABELS do
			c.bars[spec.key](fx[spec.key] or 0)
		end
		if owned then
			c.badge.Text = `Lv {lv}/{Tuning.SHOE_MAX_LEVEL}`
			c.badge.TextColor3 = C.accent
		elseif sh.robux then
			c.badge.Text = "Robux"
			c.badge.TextColor3 = C.muted
		else
			c.badge.Text = "Coins"
			c.badge.TextColor3 = C.muted
		end
		if equippedId == id then
			c.state.Text = "Equipped"
			c.state.TextColor3 = C.accent
		elseif owned then
			c.state.Text = "Owned"
			c.state.TextColor3 = C.text
		elseif sh.robux then
			local e = shoeRobuxEntry(id)
			if e ~= nil and e.available then
				c.state.Text = if e.price ~= nil then `R$ {commas(e.price)}` else "Buy with Robux"
			else
				c.state.Text = "Coming soon"
			end
			c.state.TextColor3 = C.muted
		elseif sh.price ~= nil then
			c.state.Text = `{commas(sh.price)} coins`
			c.state.TextColor3 = C.muted
		else
			c.state.Text = "Starter"
			c.state.TextColor3 = C.muted
		end
	end

	local sh = Tuning.SHOES[selShoe]
	if sh == nil then
		selShoe = SHOE_ORDER[1]
		sh = Tuning.SHOES[selShoe]
		for sid, c in shoeCards do
			setOutlined(c.btn, sid == selShoe)
		end
	end
	local owned = isShoeOwned(selShoe)
	local lv = shoeLevelOf(selShoe)
	local equipped = equippedId == selShoe
	shoeFootName.Text = if owned then `{sh.name} (Lv {lv}/{Tuning.SHOE_MAX_LEVEL})` else sh.name

	if not owned then
		if sh.robux then
			local e = shoeRobuxEntry(selShoe)
			local live = e ~= nil and e.available
			shoeFootNote.Text = if live then "Unlock these pro shoes with Robux." else "Robux: coming soon."
			shoeBuyBtn.inst.Text = if not live then "Coming soon" elseif e.price ~= nil then `Buy R$ {commas(e.price)}` else "Buy Robux"
			setEnabled(shoeBuyBtn, live)
		elseif sh.price == nil then
			shoeFootNote.Text = "Not for sale."
			shoeBuyBtn.inst.Text = "Buy"
			setEnabled(shoeBuyBtn, false)
		else
			local missing = sh.price - profile.coins
			shoeFootNote.Text = if missing > 0 then `You need {commas(missing)} more coins.` else `Buy for {commas(sh.price)} coins.`
			shoeBuyBtn.inst.Text = `Buy {commas(sh.price)}`
			setEnabled(shoeBuyBtn, missing <= 0)
		end
		shoeUpgradeBtn.inst.Text = "Upgrade"
		setEnabled(shoeUpgradeBtn, false)
		shoeEquipBtn.inst.Text = "Equip"
		setEnabled(shoeEquipBtn, false)
	else
		shoeBuyBtn.inst.Text = "Owned"
		setEnabled(shoeBuyBtn, false)
		if lv >= Tuning.SHOE_MAX_LEVEL then
			shoeFootNote.Text = "Max level reached."
			shoeUpgradeBtn.inst.Text = "Max Lv"
			setEnabled(shoeUpgradeBtn, false)
		else
			local cost = Tuning.SHOE_UPGRADE_COSTS[lv]
			local missing = if cost ~= nil then cost - profile.coins else 0
			shoeFootNote.Text = if missing > 0
				then `Next Lv {lv + 1}: need {commas(missing)} more coins.`
				else `Upgrade to Lv {lv + 1} for {commas(cost)} coins.`
			shoeUpgradeBtn.inst.Text = if cost ~= nil then `Upgrade {commas(cost)}` else "Max Lv"
			setEnabled(shoeUpgradeBtn, cost ~= nil and missing <= 0)
		end
		shoeEquipBtn.inst.Text = if equipped then "Equipped" else "Equip"
		setEnabled(shoeEquipBtn, not equipped)
	end
end

-- ---------- simple outfit colour preview helper (shirt, shorts, socks) ----------
type OutfitPreview = { setColors: (shirt: Color3, shorts: Color3, socks: Color3) -> () }

local function makeOutfitPreview(parent: Instance): OutfitPreview
	local box = make("Frame", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5), Size = UDim2.fromOffset(112, 60),
		BackgroundColor3 = C.track, BorderSizePixel = 0,
	}, parent)
	corner(box, 8)
	stroke(box, C.line, 1)
	padding(box, 6)

	local function row(y: number, h: number, tag: string): Frame
		label(box, tag, 11, C.muted, Enum.Font.GothamMedium, {
			Position = UDim2.fromOffset(0, y), Size = UDim2.fromOffset(44, h), TextYAlignment = Enum.TextYAlignment.Center,
		})
		local swatch = make("Frame", {
			Position = UDim2.fromOffset(46, y + 1), Size = UDim2.new(1, -46, 0, h - 2), BorderSizePixel = 0,
		}, box)
		corner(swatch, 4)
		stroke(swatch, C.line, 1)
		return swatch
	end

	local shirtSwatch = row(0, 16, "Shirt")
	local shortsSwatch = row(17, 16, "Shorts")
	local socksSwatch = row(34, 14, "Socks")
	return {
		setColors = function(shirt: Color3, shorts: Color3, socks: Color3)
			shirtSwatch.BackgroundColor3 = shirt
			shortsSwatch.BackgroundColor3 = shorts
			socksSwatch.BackgroundColor3 = socks
		end,
	}
end

-- ---------- kits page (looks only) ----------
local kitList = scroller(pages.kits, { Size = UDim2.new(1, 0, 1, -(60 + PAD)) })
local kitCards: { [string]: { btn: Btn, state: any, preview: OutfitPreview } } = {}
local function selectKit(id: string)
	selKit = id
	for kid, c in kitCards do
		setOutlined(c.btn, kid == id)
	end
	refresh()
end

local KIT_CARD_H = 84
for i, id: string in Looks.KIT_ORDER do
	local k = Looks.KITS[id]
	local btn = button(kitList, "", function()
		selectKit(id)
	end, { Size = UDim2.new(1, 0, 0, KIT_CARD_H), LayoutOrder = i })
	padding(btn.inst, PAD)
	local info = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -124, 1, 0) }, btn.inst)
	label(info, k.name, 16, C.text, Enum.Font.GothamBold, { Size = UDim2.new(1, 0, 0, 22) })
	local subText = if k.academyLevel ~= nil
		then `Academy ({k.academyLevel}) · Looks only`
		elseif k.price == nil then "Starter kit · Looks only"
		else `{commas(k.price)} coins · Looks only`
	label(info, subText, 12, C.muted, nil, { Position = UDim2.fromOffset(0, 22), Size = UDim2.new(1, 0, 0, 16) })
	local state = label(info, "", 13, C.muted, Enum.Font.GothamMedium, { Position = UDim2.fromOffset(0, 40), Size = UDim2.new(1, 0, 0, 20) })
	local preview = makeOutfitPreview(btn.inst)
	kitCards[id] = { btn = btn, state = state, preview = preview }
end

local kitFooter = make("Frame", {
	AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 60), BackgroundColor3 = C.card,
}, pages.kits)
corner(kitFooter, 10)
stroke(kitFooter, C.line, 1)
make("UIPadding", { PaddingLeft = UDim.new(0, PAD), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, kitFooter)
local kitFootName = label(kitFooter, "", 16, C.text, Enum.Font.GothamBold, { Size = UDim2.new(1, -264, 0, 20) })
local kitFootNote = label(kitFooter, "", 12, C.muted, nil, { Position = UDim2.fromOffset(0, 22), Size = UDim2.new(1, -264, 0, 22) })
local kitFootBtns = make("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 252, 1, 0) }, kitFooter)
local kitFootBtnsLayout = make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, kitFootBtns)
local kitBuyBtn = button(kitFootBtns, "Buy", function()
	local k = Looks.KITS[selKit]
	if k ~= nil and k.price ~= nil then
		act("buyKit", { kitId = selKit }, `Bought {k.name}`)
	end
end, { Size = UDim2.fromOffset(136, BUTTON_H), LayoutOrder = 1 })
setPrimary(kitBuyBtn, true)
local kitEquipBtn = button(kitFootBtns, "Equip", function()
	local k = Looks.KITS[selKit]
	if k ~= nil then
		act("equipKit", { kitId = selKit }, `Equipped {k.name}`)
	end
end, { Size = UDim2.fromOffset(108, BUTTON_H), LayoutOrder = 2 })

local function refreshKits()
	local eqKit = equippedKitId()
	local eqSocks = Looks.SOCKS[equippedSocksId()] or Looks.SOCKS[Looks.SOCKS_STARTER]
	local socksCol = toColor3(eqSocks.color)
	for id: string, c in kitCards do
		local k = Looks.KITS[id]
		local owned = isKitOwned(id)
		c.preview.setColors(toColor3(k.shirt), toColor3(k.shorts), socksCol)
		if eqKit == id then
			c.state.Text = "Equipped"
			c.state.TextColor3 = C.accent
		elseif owned then
			c.state.Text = "Owned"
			c.state.TextColor3 = C.text
		elseif k.academyLevel ~= nil then
			c.state.Text = "Earned in Academy"
			c.state.TextColor3 = C.muted
		elseif k.price ~= nil then
			c.state.Text = `{commas(k.price)} coins`
			c.state.TextColor3 = C.muted
		else
			c.state.Text = "Starter"
			c.state.TextColor3 = C.muted
		end
	end

	local k = Looks.KITS[selKit]
	if k == nil then
		selKit = Looks.KIT_STARTER
		k = Looks.KITS[selKit]
		for kid, c in kitCards do
			setOutlined(c.btn, kid == selKit)
		end
	end
	local owned = isKitOwned(selKit)
	local equipped = eqKit == selKit
	kitFootName.Text = k.name
	if not owned then
		if k.academyLevel ~= nil then
			kitFootNote.Text = `Complete Academy {cap(k.academyLevel)} level to earn.`
			kitBuyBtn.inst.Text = "Academy"
			setEnabled(kitBuyBtn, false)
		elseif k.price == nil then
			kitFootNote.Text = "Starter kit."
			kitBuyBtn.inst.Text = "Buy"
			setEnabled(kitBuyBtn, false)
		else
			local missing = k.price - profile.coins
			kitFootNote.Text = if missing > 0 then `You need {commas(missing)} more coins.` else `Buy for {commas(k.price)} coins.`
			kitBuyBtn.inst.Text = `Buy {commas(k.price)}`
			setEnabled(kitBuyBtn, missing <= 0)
		end
		kitEquipBtn.inst.Text = "Equip"
		setEnabled(kitEquipBtn, false)
	else
		kitFootNote.Text = "Worn on court (looks only)."
		kitBuyBtn.inst.Text = "Owned"
		setEnabled(kitBuyBtn, false)
		kitEquipBtn.inst.Text = if equipped then "Equipped" else "Equip"
		setEnabled(kitEquipBtn, not equipped)
	end
end

-- ---------- socks page (looks only) ----------
local socksList = scroller(pages.socks, { Size = UDim2.new(1, 0, 1, -(60 + PAD)) })
local socksCards: { [string]: { btn: Btn, state: any, preview: OutfitPreview } } = {}
local function selectSocks(id: string)
	selSocks = id
	for sid, c in socksCards do
		setOutlined(c.btn, sid == id)
	end
	refresh()
end

for i, id: string in Looks.SOCKS_ORDER do
	local s = Looks.SOCKS[id]
	local btn = button(socksList, "", function()
		selectSocks(id)
	end, { Size = UDim2.new(1, 0, 0, KIT_CARD_H), LayoutOrder = i })
	padding(btn.inst, PAD)
	local info = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -124, 1, 0) }, btn.inst)
	label(info, s.name, 16, C.text, Enum.Font.GothamBold, { Size = UDim2.new(1, 0, 0, 22) })
	local subText = if s.price == nil then "Starter socks · Looks only" else `{commas(s.price)} coins · Looks only`
	label(info, subText, 12, C.muted, nil, { Position = UDim2.fromOffset(0, 22), Size = UDim2.new(1, 0, 0, 16) })
	local state = label(info, "", 13, C.muted, Enum.Font.GothamMedium, { Position = UDim2.fromOffset(0, 40), Size = UDim2.new(1, 0, 0, 20) })
	local preview = makeOutfitPreview(btn.inst)
	socksCards[id] = { btn = btn, state = state, preview = preview }
end

local socksFooter = make("Frame", {
	AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 60), BackgroundColor3 = C.card,
}, pages.socks)
corner(socksFooter, 10)
stroke(socksFooter, C.line, 1)
make("UIPadding", { PaddingLeft = UDim.new(0, PAD), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, socksFooter)
local socksFootName = label(socksFooter, "", 16, C.text, Enum.Font.GothamBold, { Size = UDim2.new(1, -264, 0, 20) })
local socksFootNote = label(socksFooter, "", 12, C.muted, nil, { Position = UDim2.fromOffset(0, 22), Size = UDim2.new(1, -264, 0, 22) })
local socksFootBtns = make("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 252, 1, 0) }, socksFooter)
local socksFootBtnsLayout = make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, socksFootBtns)
local socksBuyBtn = button(socksFootBtns, "Buy", function()
	local s = Looks.SOCKS[selSocks]
	if s ~= nil and s.price ~= nil then
		act("buySocks", { socksId = selSocks }, `Bought {s.name}`)
	end
end, { Size = UDim2.fromOffset(136, BUTTON_H), LayoutOrder = 1 })
setPrimary(socksBuyBtn, true)
local socksEquipBtn = button(socksFootBtns, "Equip", function()
	local s = Looks.SOCKS[selSocks]
	if s ~= nil then
		act("equipSocks", { socksId = selSocks }, `Equipped {s.name}`)
	end
end, { Size = UDim2.fromOffset(108, BUTTON_H), LayoutOrder = 2 })

local function refreshSocks()
	local eqSocks = equippedSocksId()
	local eqKit = Looks.KITS[equippedKitId()] or Looks.KITS[Looks.KIT_STARTER]
	local shirtCol, shortsCol = toColor3(eqKit.shirt), toColor3(eqKit.shorts)
	for id: string, c in socksCards do
		local s = Looks.SOCKS[id]
		local owned = isSocksOwned(id)
		c.preview.setColors(shirtCol, shortsCol, toColor3(s.color))
		if eqSocks == id then
			c.state.Text = "Equipped"
			c.state.TextColor3 = C.accent
		elseif owned then
			c.state.Text = "Owned"
			c.state.TextColor3 = C.text
		elseif s.price ~= nil then
			c.state.Text = `{commas(s.price)} coins`
			c.state.TextColor3 = C.muted
		else
			c.state.Text = "Starter"
			c.state.TextColor3 = C.muted
		end
	end

	local s = Looks.SOCKS[selSocks]
	if s == nil then
		selSocks = Looks.SOCKS_STARTER
		s = Looks.SOCKS[selSocks]
		for sid, c in socksCards do
			setOutlined(c.btn, sid == selSocks)
		end
	end
	local owned = isSocksOwned(selSocks)
	local equipped = eqSocks == selSocks
	socksFootName.Text = s.name
	if not owned then
		if s.price == nil then
			socksFootNote.Text = "Starter socks."
			socksBuyBtn.inst.Text = "Buy"
			setEnabled(socksBuyBtn, false)
		else
			local missing = s.price - profile.coins
			socksFootNote.Text = if missing > 0 then `You need {commas(missing)} more coins.` else `Buy for {commas(s.price)} coins.`
			socksBuyBtn.inst.Text = `Buy {commas(s.price)}`
			setEnabled(socksBuyBtn, missing <= 0)
		end
		socksEquipBtn.inst.Text = "Equip"
		setEnabled(socksEquipBtn, false)
	else
		socksFootNote.Text = "Worn on court (looks only)."
		socksBuyBtn.inst.Text = "Owned"
		setEnabled(socksBuyBtn, false)
		socksEquipBtn.inst.Text = if equipped then "Equipped" else "Equip"
		setEnabled(socksEquipBtn, not equipped)
	end
end

-- ---------- responsive layout (desktop 900x580 down to mobile 320x240) ----------
local function applyResponsiveLayout()
	local w = panel.AbsoluteSize.X
	if w <= 0 then
		return
	end
	local narrowHeader = w < 620
	if narrowHeader then
		local headerH = BUTTON_H * 2 + 6
		header.Size = UDim2.new(1, 0, 0, headerH)
		coinLabel.AnchorPoint = Vector2.new(0, 0)
		coinLabel.Position = UDim2.fromOffset(0, 0)
		coinLabel.Size = UDim2.new(1, -(BUTTON_H + 8), 0, BUTTON_H)
		coinLabel.TextXAlignment = Enum.TextXAlignment.Left
		tabs.Position = UDim2.fromOffset(0, BUTTON_H + 6)
		tabs.Size = UDim2.new(1, 0, 0, BUTTON_H)
		tabsLayout.Padding = UDim.new(0, 4)
		local ts = if w < 480 then 11 else 13
		for _, b in tabButtons do
			b.inst.Size = UDim2.new(1 / 6, -4, 1, 0)
			b.inst.TextSize = ts
		end
		forgeBtn.inst.Size = UDim2.new(1 / 6, -4, 1, 0)
		forgeBtn.inst.TextSize = ts
		body.Position = UDim2.fromOffset(0, headerH + PAD)
		body.Size = UDim2.new(1, 0, 1, -(headerH + PAD))
	else
		header.Size = UDim2.new(1, 0, 0, BUTTON_H)
		coinLabel.AnchorPoint = Vector2.new(1, 0)
		coinLabel.Position = UDim2.new(1, -(BUTTON_H + 12), 0, 0)
		coinLabel.Size = UDim2.new(1, -(442 + BUTTON_H + 24), 0, BUTTON_H)
		coinLabel.TextXAlignment = Enum.TextXAlignment.Right
		tabs.Position = UDim2.fromOffset(0, 0)
		tabs.Size = UDim2.new(0, 442, 0, BUTTON_H)
		tabsLayout.Padding = UDim.new(0, 6)
		for _, b in tabButtons do
			b.inst.Size = UDim2.new(0, 68, 1, 0)
			b.inst.TextSize = 14
		end
		forgeBtn.inst.Size = UDim2.new(0, 68, 1, 0)
		forgeBtn.inst.TextSize = 14
		body.Position = UDim2.fromOffset(0, BUTTON_H + PAD)
		body.Size = UDim2.new(1, 0, 1, -(BUTTON_H + PAD))
	end

	local narrowBox = w < 540
	if narrowBox then
		boxCard.Size = UDim2.new(1, 0, 0, 128)
		boxInfo.Size = UDim2.new(1, 0, 0, 62)
		boxBtns.AnchorPoint = Vector2.new(0, 1)
		boxBtns.Position = UDim2.fromScale(0, 1)
		boxBtns.Size = UDim2.new(1, 0, 0, BUTTON_H)
		boxDetailsBtn.inst.Size = UDim2.new(0.38, -3, 0, BUTTON_H)
		boxBuyBtn.inst.Size = UDim2.new(0.62, -3, 0, BUTTON_H)
	else
		boxCard.Size = UDim2.new(1, 0, 0, CARD_H)
		boxInfo.Size = UDim2.new(1, -270, 1, 0)
		boxBtns.AnchorPoint = Vector2.new(1, 0.5)
		boxBtns.Position = UDim2.fromScale(1, 0.5)
		boxBtns.Size = UDim2.new(0, 264, 0, BUTTON_H)
		boxDetailsBtn.inst.Size = UDim2.fromOffset(96, BUTTON_H)
		boxBuyBtn.inst.Size = UDim2.fromOffset(162, BUTTON_H)
	end

	local narrowRacketFoot = w < 640
	if narrowRacketFoot then
		local footH = 104
		footer.Size = UDim2.new(1, 0, 0, footH)
		racketList.Size = UDim2.new(1, 0, 1, -(footH + PAD))
		footName.Size = UDim2.new(1, 0, 0, 20)
		footNote.Size = UDim2.new(1, 0, 0, 18)
		footBtns.AnchorPoint = Vector2.new(0, 1)
		footBtns.Position = UDim2.fromScale(0, 1)
		footBtns.Size = UDim2.new(1, 0, 0, BUTTON_H)
		footBtnsLayout.Padding = UDim.new(0, 4)
		buyBtn.inst.Size = UDim2.new(0.31, -3, 0, BUTTON_H)
		for _, slot in SLOTS do
			equipBtns[slot].inst.Size = UDim2.new(0.23, -3, 0, BUTTON_H)
		end
	else
		footer.Size = UDim2.new(1, 0, 0, 60)
		racketList.Size = UDim2.new(1, 0, 1, -(60 + PAD))
		footName.Size = UDim2.new(1, -474, 0, 20)
		footNote.Size = UDim2.new(1, -474, 0, 22)
		footBtns.AnchorPoint = Vector2.new(1, 0)
		footBtns.Position = UDim2.fromScale(1, 0)
		footBtns.Size = UDim2.new(0, 462, 1, 0)
		footBtnsLayout.Padding = UDim.new(0, 6)
		buyBtn.inst.Size = UDim2.fromOffset(150, BUTTON_H)
		for _, slot in SLOTS do
			equipBtns[slot].inst.Size = UDim2.fromOffset(96, BUTTON_H)
		end
	end

	local narrowShoeFoot = w < 540
	if narrowShoeFoot then
		local footH = 104
		shoeFooter.Size = UDim2.new(1, 0, 0, footH)
		shoeList.Size = UDim2.new(1, 0, 1, -(footH + PAD))
		shoeFootName.Size = UDim2.new(1, 0, 0, 20)
		shoeFootNote.Size = UDim2.new(1, 0, 0, 18)
		shoeFootBtns.AnchorPoint = Vector2.new(0, 1)
		shoeFootBtns.Position = UDim2.fromScale(0, 1)
		shoeFootBtns.Size = UDim2.new(1, 0, 0, BUTTON_H)
		shoeFootBtnsLayout.Padding = UDim.new(0, 6)
		shoeBuyBtn.inst.Size = UDim2.new(1 / 3, -4, 0, BUTTON_H)
		shoeUpgradeBtn.inst.Size = UDim2.new(1 / 3, -4, 0, BUTTON_H)
		shoeEquipBtn.inst.Size = UDim2.new(1 / 3, -4, 0, BUTTON_H)
	else
		shoeFooter.Size = UDim2.new(1, 0, 0, 60)
		shoeList.Size = UDim2.new(1, 0, 1, -(60 + PAD))
		shoeFootName.Size = UDim2.new(1, -392, 0, 20)
		shoeFootNote.Size = UDim2.new(1, -392, 0, 22)
		shoeFootBtns.AnchorPoint = Vector2.new(1, 0)
		shoeFootBtns.Position = UDim2.fromScale(1, 0)
		shoeFootBtns.Size = UDim2.new(0, 380, 1, 0)
		shoeFootBtnsLayout.Padding = UDim.new(0, 6)
		shoeBuyBtn.inst.Size = UDim2.fromOffset(136, BUTTON_H)
		shoeUpgradeBtn.inst.Size = UDim2.fromOffset(130, BUTTON_H)
		shoeEquipBtn.inst.Size = UDim2.fromOffset(100, BUTTON_H)
	end

	local function layoutTwoBtnFooter(list: any, ft: any, fName: any, fNote: any, fBtns: any, fLayout: any, b1: Btn, b2: Btn)
		if w < 540 then
			local footH = 104
			ft.Size = UDim2.new(1, 0, 0, footH)
			list.Size = UDim2.new(1, 0, 1, -(footH + PAD))
			fName.Size = UDim2.new(1, 0, 0, 20)
			fNote.Size = UDim2.new(1, 0, 0, 18)
			fBtns.AnchorPoint = Vector2.new(0, 1)
			fBtns.Position = UDim2.fromScale(0, 1)
			fBtns.Size = UDim2.new(1, 0, 0, BUTTON_H)
			fLayout.Padding = UDim.new(0, 6)
			b1.inst.Size = UDim2.new(0.5, -3, 0, BUTTON_H)
			b2.inst.Size = UDim2.new(0.5, -3, 0, BUTTON_H)
		else
			ft.Size = UDim2.new(1, 0, 0, 60)
			list.Size = UDim2.new(1, 0, 1, -(60 + PAD))
			fName.Size = UDim2.new(1, -264, 0, 20)
			fNote.Size = UDim2.new(1, -264, 0, 22)
			fBtns.AnchorPoint = Vector2.new(1, 0)
			fBtns.Position = UDim2.fromScale(1, 0)
			fBtns.Size = UDim2.new(0, 252, 1, 0)
			fLayout.Padding = UDim.new(0, 6)
			b1.inst.Size = UDim2.fromOffset(136, BUTTON_H)
			b2.inst.Size = UDim2.fromOffset(108, BUTTON_H)
		end
	end
	layoutTwoBtnFooter(kitList, kitFooter, kitFootName, kitFootNote, kitFootBtns, kitFootBtnsLayout, kitBuyBtn, kitEquipBtn)
	layoutTwoBtnFooter(socksList, socksFooter, socksFootName, socksFootNote, socksFootBtns, socksFootBtnsLayout, socksBuyBtn, socksEquipBtn)
end
panel:GetPropertyChangedSignal("AbsoluteSize"):Connect(applyResponsiveLayout)

-- ---------- refresh, open and close ----------
refresh = function()
	if profile == nil then
		return
	end
	coinLabel.Text = `{commas(profile.coins)} coins`
	refreshRackets()
	refreshBox()
	refreshStrings()
	refreshShoes()
	refreshKits()
	refreshSocks()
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
		applyResponsiveLayout()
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
selectShoe(SHOE_ORDER[1])
selectKit(Looks.KIT_STARTER)
selectSocks(Looks.SOCKS_STARTER)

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

-- a racket or shoe that arrives through ProfileChanged and was not owned before came from a purchase (or a tournament)
profileChanged.OnClientEvent:Connect(function(p: any)
	local before = profile
	profile = p
	if before ~= nil then
		for id, r in Tuning.RACKETS do
			if r.robux and p.owned[id] and not before.owned[id] then
				toast(`You got {r.name}!`, false)
			end
		end
		local beforeShoes = before.ownedShoes or {}
		local nextShoes = p.ownedShoes or {}
		for id, sh in Tuning.SHOES do
			if sh.robux and nextShoes[id] and not beforeShoes[id] then
				toast(`You got {sh.name}!`, false)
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
	if type(id) == "string" and racketDef(id) ~= nil then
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
