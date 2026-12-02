--!strict
-- Player Bag screen (Gear spec §2): shows everything the player owns across four tabs (Rackets + 3 match slots,
-- Shoes, Socks, Kits). Opens anywhere outside a court session via the town HUD button, B (PC), or ButtonY (Gamepad).
-- Only owned items are listed; buying stays in the shop. Every equip change saves immediately via ShopAction.
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Tuning = require(Shared:WaitForChild("EquipmentTuning")) :: any
local Looks = require(Shared:WaitForChild("Looks")) :: any
local MatchProtocol = require(Shared:WaitForChild("MatchProtocol")) :: any

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local shopAction = remotes:WaitForChild("ShopAction") :: RemoteFunction
local profileChanged = remotes:WaitForChild("ProfileChanged") :: RemoteEvent

-- ---------- theme matching ShopUI ----------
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
local PAD, GAP, BUTTON_H = 12, 8, 44
local SLOTS = { "main", "spare1", "spare2" }
local SLOT_NAME: { [string]: string } = { main = "Main", spare1 = "Spare 1", spare2 = "Spare 2" }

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

local function cap(s: string): string
	return string.upper(string.sub(s, 1, 1)) .. string.sub(s, 2)
end

local function signed(v: number): string
	return if v > 0 then `+{v}` else tostring(v)
end

local function toColor3(rgb: { r: number, g: number, b: number }): Color3
	return Color3.fromRGB(rgb.r, rgb.g, rgb.b)
end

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
			tweenTo(btn, { BackgroundColor3 = C.disabled, TextColor3 = C.muted, TextTransparency = 0 })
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

local function setPrimary(b: Btn, primary: boolean)
	b.base = if primary then C.accent else C.card
	b.ink = if primary then C.onAccent else C.text
	b.paint("idle")
end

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

-- ---------- profile helpers ----------
local profile: any = nil
local inSession = false
local open = false
local selRacket: string = Tuning.RACKET_ORDER[1]
local selShoe: string = Tuning.SHOE_STARTER
local selSocks: string = Looks.SOCKS_STARTER
local selKit: string = Looks.KIT_STARTER
local refresh: () -> () = function() end
local setOpen: (boolean) -> () = function() end

local function racketDef(id: string): any?
	local r = Tuning.RACKETS[id]
	if r ~= nil then
		return r
	end
	if profile ~= nil and type(profile.customRackets) == "table" then
		return profile.customRackets[id]
	end
	return nil
end

local function isShoeOwned(id: string): boolean
	if id == Tuning.SHOE_STARTER then
		return true
	end
	return profile ~= nil and type(profile.ownedShoes) == "table" and profile.ownedShoes[id] == true
end

local function equippedShoeId(): string
	if profile ~= nil and type(profile.equippedShoe) == "string" and Tuning.SHOES[profile.equippedShoe] ~= nil then
		return profile.equippedShoe
	end
	return Tuning.SHOE_STARTER
end

local function shoeLevelOf(id: string): number
	if profile ~= nil and type(profile.shoeLevels) == "table" and type(profile.shoeLevels[id]) == "number" then
		return profile.shoeLevels[id]
	end
	return 1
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

local function slotOf(id: string): string?
	if profile == nil or type(profile.bag) ~= "table" then
		return nil
	end
	for _, slot in SLOTS do
		local s = profile.bag[slot]
		if s ~= nil and s.racket == id then
			return slot
		end
	end
	return nil
end

-- ---------- town HUD button (outside top-centre coin card and touch controls) ----------
local hudGui = make("ScreenGui", { Name = "BagHudGui", ResetOnSpawn = false, DisplayOrder = 2 }, player:WaitForChild("PlayerGui"))
local bagBtnText = if UserInputService.KeyboardEnabled and not UserInputService.TouchEnabled then "กระเป๋า (B)" else "กระเป๋า Bag"
local bagBtn = button(hudGui, bagBtnText, function()
	if not inSession then
		setOpen(not open)
	end
end, {
	Position = UDim2.fromOffset(12, 8), Size = UDim2.fromOffset(108, BUTTON_H), TextSize = 14,
	BackgroundColor3 = C.panel,
})
bagBtn.inst.BackgroundTransparency = 0.08

local function placeBagBtn()
	local cam = workspace.CurrentCamera
	local vp = if cam then cam.ViewportSize else Vector2.new(1280, 720)
	-- HudGui sits at top-centre (220 px wide); drop below it only on ultra-narrow (<460 px) screens.
	bagBtn.inst.Position = if vp.X < 460 then UDim2.fromOffset(12, 92) else UDim2.fromOffset(12, 8)
end
placeBagBtn()
if workspace.CurrentCamera ~= nil then
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(placeBagBtn)
end

-- ---------- modal bag window ----------
local gui = make("ScreenGui", {
	Name = "BagGui", ResetOnSpawn = false, DisplayOrder = 10, IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, player:WaitForChild("PlayerGui"))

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
make("UISizeConstraint", { MaxSize = Vector2.new(860, 560), MinSize = Vector2.new(310, 240) }, panel)
corner(panel, 14)
stroke(panel, C.line, 1)
padding(panel, PAD)
local openScale = make("UIScale", { Scale = 0.92 }, panel)

local header = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, BUTTON_H) }, panel)
local titleLabel = label(header, "Bag · กระเป๋า", 17, C.accent, Enum.Font.GothamBold, { Size = UDim2.new(0, 120, 0, BUTTON_H) })
local tabs = make("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(126, 0), Size = UDim2.new(1, -(126 + BUTTON_H + 8), 0, BUTTON_H) }, header)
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
end, { Size = UDim2.new(0, 78, 1, 0), LayoutOrder = 1 })
tabButtons.shoes = button(tabs, "Shoes", function()
	showTab("shoes")
end, { Size = UDim2.new(0, 74, 1, 0), LayoutOrder = 2 })
tabButtons.socks = button(tabs, "Socks", function()
	showTab("socks")
end, { Size = UDim2.new(0, 74, 1, 0), LayoutOrder = 3 })
tabButtons.kits = button(tabs, "Kits", function()
	showTab("kits")
end, { Size = UDim2.new(0, 74, 1, 0), LayoutOrder = 4 })

local closeBtn = button(header, "X", function()
	setOpen(false)
end, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.fromOffset(BUTTON_H, BUTTON_H), TextSize = 18 })

local body = make("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, BUTTON_H + PAD), Size = UDim2.new(1, 0, 1, -(BUTTON_H + PAD)) }, panel)
pages.rackets = make("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, body)
pages.shoes = make("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false }, body)
pages.socks = make("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false }, body)
pages.kits = make("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false }, body)

-- toast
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
	task.delay(2.4, function()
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
			toast("Cannot update bag right now", true)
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

local function clearList(list: Instance)
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

-- ---------- Rackets tab: 3 match slots + owned rackets ----------
local slotsBar = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 56) }, pages.rackets)
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6) }, slotsBar)
local slotLabels: { [string]: { title: TextLabel, sub: TextLabel } } = {}
for _, slot in SLOTS do
	local box = make("Frame", { BackgroundColor3 = C.card, Size = UDim2.new(1 / 3, -4, 1, 0) }, slotsBar)
	corner(box, 8)
	stroke(box, if slot == "main" then C.accent else C.line, if slot == "main" then 1.5 else 1)
	padding(box, 6)
	local t = label(box, SLOT_NAME[slot], 12, if slot == "main" then C.accent else C.muted, Enum.Font.GothamBold, { Size = UDim2.new(1, 0, 0, 16) })
	local sub = label(box, "", 12, C.text, Enum.Font.GothamMedium, { Position = UDim2.fromOffset(0, 18), Size = UDim2.new(1, 0, 0, 26), TextWrapped = true })
	slotLabels[slot] = { title = t, sub = sub }
end

local racketList = scroller(pages.rackets, { Position = UDim2.fromOffset(0, 56 + GAP), Size = UDim2.new(1, 0, 1, -(56 + GAP + 60 + PAD)) })
local racketCards: { [string]: Btn } = {}
local racketFooter = make("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 60), BackgroundColor3 = C.card }, pages.rackets)
corner(racketFooter, 10)
stroke(racketFooter, C.line, 1)
make("UIPadding", { PaddingLeft = UDim.new(0, PAD), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, racketFooter)
local racketFootName = label(racketFooter, "", 15, C.text, Enum.Font.GothamBold, { Size = UDim2.new(1, -310, 0, 20) })
local racketFootNote = label(racketFooter, "", 12, C.muted, nil, { Position = UDim2.fromOffset(0, 22), Size = UDim2.new(1, -310, 0, 20) })
local racketFootBtns = make("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 304, 1, 0) }, racketFooter)
local racketFootBtnsLayout = make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, racketFootBtns)
local racketEquipBtns: { [string]: Btn } = {}
for idx, slot in SLOTS do
	racketEquipBtns[slot] = button(racketFootBtns, "", function()
		local def = racketDef(selRacket)
		local name = if def ~= nil then def.name else selRacket
		act("equip", { racketId = selRacket, slot = slot }, `{name} set as {SLOT_NAME[slot]}`)
	end, { Size = UDim2.fromOffset(96, BUTTON_H), LayoutOrder = idx })
end

local function refreshRackets()
	for _, slot in SLOTS do
		local s = if type(profile.bag) == "table" then profile.bag[slot] else nil
		local info = slotLabels[slot]
		if s == nil then
			info.sub.Text = "Empty (Loaner)"
			info.sub.TextColor3 = C.muted
		else
			local def = racketDef(s.racket)
			local rName = if def ~= nil then def.name else s.racket
			local cond = if s.broken then "Broken" else `{math.floor(s.condition + 0.5)}%`
			local strDef = Tuning.STRINGS[s.string]
			local strName = if strDef ~= nil then strDef.name else s.string
			local lbs = if Tuning.TENSIONS[s.tension] ~= nil then `{Tuning.TENSIONS[s.tension].lbs}lb` else s.tension
			info.sub.Text = `{rName} · {strName} {lbs} ({cond})`
			info.sub.TextColor3 = if s.broken or s.condition <= 25 then C.bad else C.text
		end
	end

	local ownedIds: { string } = {}
	for _, id: string in Tuning.RACKET_ORDER do
		if profile.owned[id] == true and racketDef(id) ~= nil then
			table.insert(ownedIds, id)
		end
	end
	if type(profile.customRackets) == "table" then
		local custom: { string } = {}
		for id in profile.customRackets do
			if profile.owned[id] == true then
				table.insert(custom, id)
			end
		end
		table.sort(custom)
		for _, id in custom do
			table.insert(ownedIds, id)
		end
	end
	if #ownedIds > 0 and (profile.owned[selRacket] ~= true or racketDef(selRacket) == nil) then
		selRacket = ownedIds[1]
	end

	clearList(racketList)
	table.clear(racketCards)
	for i, id in ownedIds do
		local def = racketDef(id)
		local slot = slotOf(id)
		local btn = button(racketList, "", function()
			selRacket = id
			refresh()
		end, { Size = UDim2.new(1, 0, 0, 62), LayoutOrder = i })
		padding(btn.inst, 10)
		label(btn.inst, def.name, 15, C.text, Enum.Font.GothamBold, { Size = UDim2.new(0.62, 0, 0, 20) })
		local desc = if def.role ~= nil then `{def.role} · Max {def.maxTension} lbs` else `Custom · Max {def.maxTension} lbs`
		label(btn.inst, desc, 12, C.muted, nil, { Position = UDim2.fromOffset(0, 22), Size = UDim2.new(0.65, 0, 0, 18) })
		label(btn.inst, if slot ~= nil then `In {SLOT_NAME[slot]}` else "Owned", 13, if slot ~= nil then C.accent else C.text, Enum.Font.GothamBold, {
			AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5), Size = UDim2.new(0.32, 0, 0, 24), TextXAlignment = Enum.TextXAlignment.Right,
		})
		setOutlined(btn, id == selRacket)
		racketCards[id] = btn
	end

	local def = racketDef(selRacket)
	local owned = profile.owned[selRacket] == true and def ~= nil
	racketFootName.Text = if def ~= nil then def.name else "No racket"
	racketFootNote.Text = if owned then "Main racket is held in hand everywhere." else ""
	local where = slotOf(selRacket)
	for _, slot in SLOTS do
		racketEquipBtns[slot].inst.Text = if where == slot then `In {SLOT_NAME[slot]}` else `Set {SLOT_NAME[slot]}`
		setPrimary(racketEquipBtns[slot], slot == "main" and where ~= "main")
		setEnabled(racketEquipBtns[slot], owned and where ~= slot)
	end
end

-- ---------- Shoes tab: owned shoes only ----------
local shoeList = scroller(pages.shoes, { Size = UDim2.new(1, 0, 1, -(60 + PAD)) })
local shoeFooter = make("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 60), BackgroundColor3 = C.card }, pages.shoes)
corner(shoeFooter, 10)
stroke(shoeFooter, C.line, 1)
make("UIPadding", { PaddingLeft = UDim.new(0, PAD), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, shoeFooter)
local shoeFootName = label(shoeFooter, "", 15, C.text, Enum.Font.GothamBold, { Size = UDim2.new(1, -130, 0, 20) })
local shoeFootNote = label(shoeFooter, "", 12, C.muted, nil, { Position = UDim2.fromOffset(0, 22), Size = UDim2.new(1, -130, 0, 20) })
local shoeEquipBtn = button(shoeFooter, "Equip", function()
	local sh = Tuning.SHOES[selShoe]
	if sh ~= nil then
		act("equipShoe", { shoeId = selShoe }, `Equipped {sh.name}`)
	end
end, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5), Size = UDim2.fromOffset(116, BUTTON_H) })
setPrimary(shoeEquipBtn, true)

local function refreshShoes()
	local owned: { string } = {}
	for _, id: string in Tuning.SHOE_ORDER do
		if isShoeOwned(id) then
			table.insert(owned, id)
		end
	end
	if #owned > 0 and not isShoeOwned(selShoe) then
		selShoe = owned[1]
	end
	local eq = equippedShoeId()
	clearList(shoeList)
	for i, id in owned do
		local sh = Tuning.SHOES[id]
		local lv = shoeLevelOf(id)
		local fx = Tuning.shoeEffectsAt(id, lv)
		local btn = button(shoeList, "", function()
			selShoe = id
			refresh()
		end, { Size = UDim2.new(1, 0, 0, 70), LayoutOrder = i })
		padding(btn.inst, 10)
		local swatch = make("Frame", {
			Position = UDim2.fromOffset(0, 5), Size = UDim2.fromOffset(18, 40), BackgroundColor3 = toColor3(Looks.shoeColor(id)),
		}, btn.inst)
		corner(swatch, 4)
		stroke(swatch, C.line, 1)
		label(btn.inst, `{sh.name} (Lv {lv}/{Tuning.SHOE_MAX_LEVEL})`, 15, C.text, Enum.Font.GothamBold, { Position = UDim2.fromOffset(28, 0), Size = UDim2.new(0.62, -28, 0, 20) })
		label(btn.inst, `Spd {signed(fx.speed)} · Rec {signed(fx.recovery)} · Sta {signed(fx.stamina)} · Grip {signed(fx.grip)}`, 12, C.muted, nil, {
			Position = UDim2.fromOffset(28, 24), Size = UDim2.new(0.7, -28, 0, 18),
		})
		label(btn.inst, if eq == id then "Equipped" else "Owned", 13, if eq == id then C.accent else C.text, Enum.Font.GothamBold, {
			AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5), Size = UDim2.new(0.26, 0, 0, 24), TextXAlignment = Enum.TextXAlignment.Right,
		})
		setOutlined(btn, id == selShoe)
	end
	local sh = Tuning.SHOES[selShoe]
	local equipped = eq == selShoe
	shoeFootName.Text = if sh ~= nil then `{sh.name} (Lv {shoeLevelOf(selShoe)})` else ""
	shoeFootNote.Text = if sh ~= nil then sh.role else ""
	shoeEquipBtn.inst.Text = if equipped then "Equipped" else "Equip"
	setEnabled(shoeEquipBtn, sh ~= nil and isShoeOwned(selShoe) and not equipped)
end

-- ---------- Socks & Kits shared swatch helper ----------
local function addLookSwatch(parent: Instance, shirt: Color3, shorts: Color3, socks: Color3)
	local box = make("Frame", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5), Size = UDim2.fromOffset(52, 46),
		BackgroundColor3 = C.track, BorderSizePixel = 0,
	}, parent)
	corner(box, 6)
	stroke(box, C.line, 1)
	padding(box, 4)
	for idx, col in { shirt, shorts, socks } do
		local bar = make("Frame", {
			Position = UDim2.fromOffset(0, (idx - 1) * 13), Size = UDim2.new(1, 0, 0, 10),
			BackgroundColor3 = col, BorderSizePixel = 0,
		}, box)
		corner(bar, 3)
		stroke(bar, C.line, 1)
	end
end

-- ---------- Socks tab: owned socks only ----------
local socksList = scroller(pages.socks, { Size = UDim2.new(1, 0, 1, -(60 + PAD)) })
local socksFooter = make("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 60), BackgroundColor3 = C.card }, pages.socks)
corner(socksFooter, 10)
stroke(socksFooter, C.line, 1)
make("UIPadding", { PaddingLeft = UDim.new(0, PAD), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, socksFooter)
local socksFootName = label(socksFooter, "", 15, C.text, Enum.Font.GothamBold, { Size = UDim2.new(1, -130, 0, 20) })
local socksFootNote = label(socksFooter, "", 12, C.muted, nil, { Position = UDim2.fromOffset(0, 22), Size = UDim2.new(1, -130, 0, 20) })
local socksEquipBtn = button(socksFooter, "Equip", function()
	local s = Looks.SOCKS[selSocks]
	if s ~= nil then
		act("equipSocks", { socksId = selSocks }, `Equipped {s.name}`)
	end
end, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5), Size = UDim2.fromOffset(116, BUTTON_H) })
setPrimary(socksEquipBtn, true)

local function refreshSocks()
	local owned: { string } = {}
	for _, id: string in Looks.SOCKS_ORDER do
		if isSocksOwned(id) then
			table.insert(owned, id)
		end
	end
	if #owned > 0 and not isSocksOwned(selSocks) then
		selSocks = owned[1]
	end
	local eq = equippedSocksId()
	local eqKit = Looks.KITS[equippedKitId()] or Looks.KITS[Looks.KIT_STARTER]
	local shirtCol, shortsCol = toColor3(eqKit.shirt), toColor3(eqKit.shorts)
	clearList(socksList)
	for i, id in owned do
		local s = Looks.SOCKS[id]
		local btn = button(socksList, "", function()
			selSocks = id
			refresh()
		end, { Size = UDim2.new(1, 0, 0, 66), LayoutOrder = i })
		padding(btn.inst, 10)
		label(btn.inst, s.name, 15, C.text, Enum.Font.GothamBold, { Size = UDim2.new(1, -70, 0, 20) })
		label(btn.inst, if eq == id then "Equipped" else "Owned · Looks only", 12, if eq == id then C.accent else C.muted, Enum.Font.GothamMedium, {
			Position = UDim2.fromOffset(0, 24), Size = UDim2.new(1, -70, 0, 18),
		})
		addLookSwatch(btn.inst, shirtCol, shortsCol, toColor3(s.color))
		setOutlined(btn, id == selSocks)
	end
	local s = Looks.SOCKS[selSocks]
	local equipped = eq == selSocks
	socksFootName.Text = if s ~= nil then s.name else ""
	socksFootNote.Text = "Worn on court (looks only)."
	socksEquipBtn.inst.Text = if equipped then "Equipped" else "Equip"
	setEnabled(socksEquipBtn, s ~= nil and isSocksOwned(selSocks) and not equipped)
end

-- ---------- Kits tab: owned kits only ----------
local kitList = scroller(pages.kits, { Size = UDim2.new(1, 0, 1, -(60 + PAD)) })
local kitFooter = make("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 60), BackgroundColor3 = C.card }, pages.kits)
corner(kitFooter, 10)
stroke(kitFooter, C.line, 1)
make("UIPadding", { PaddingLeft = UDim.new(0, PAD), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, kitFooter)
local kitFootName = label(kitFooter, "", 15, C.text, Enum.Font.GothamBold, { Size = UDim2.new(1, -130, 0, 20) })
local kitFootNote = label(kitFooter, "", 12, C.muted, nil, { Position = UDim2.fromOffset(0, 22), Size = UDim2.new(1, -130, 0, 20) })
local kitEquipBtn = button(kitFooter, "Equip", function()
	local k = Looks.KITS[selKit]
	if k ~= nil then
		act("equipKit", { kitId = selKit }, `Equipped {k.name}`)
	end
end, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5), Size = UDim2.fromOffset(116, BUTTON_H) })
setPrimary(kitEquipBtn, true)

local function refreshKits()
	local owned: { string } = {}
	for _, id: string in Looks.KIT_ORDER do
		if isKitOwned(id) then
			table.insert(owned, id)
		end
	end
	if #owned > 0 and not isKitOwned(selKit) then
		selKit = owned[1]
	end
	local eq = equippedKitId()
	local eqSocks = Looks.SOCKS[equippedSocksId()] or Looks.SOCKS[Looks.SOCKS_STARTER]
	local socksCol = toColor3(eqSocks.color)
	clearList(kitList)
	for i, id in owned do
		local k = Looks.KITS[id]
		local btn = button(kitList, "", function()
			selKit = id
			refresh()
		end, { Size = UDim2.new(1, 0, 0, 66), LayoutOrder = i })
		padding(btn.inst, 10)
		label(btn.inst, k.name, 15, C.text, Enum.Font.GothamBold, { Size = UDim2.new(1, -70, 0, 20) })
		local tag = if eq == id then "Equipped" elseif k.academyLevel ~= nil then `Academy {cap(k.academyLevel)} · Owned` else "Owned · Looks only"
		label(btn.inst, tag, 12, if eq == id then C.accent else C.muted, Enum.Font.GothamMedium, {
			Position = UDim2.fromOffset(0, 24), Size = UDim2.new(1, -70, 0, 18),
		})
		addLookSwatch(btn.inst, toColor3(k.shirt), toColor3(k.shorts), socksCol)
		setOutlined(btn, id == selKit)
	end
	local k = Looks.KITS[selKit]
	local equipped = eq == selKit
	kitFootName.Text = if k ~= nil then k.name else ""
	kitFootNote.Text = "Worn on court (looks only)."
	kitEquipBtn.inst.Text = if equipped then "Equipped" else "Equip"
	setEnabled(kitEquipBtn, k ~= nil and isKitOwned(selKit) and not equipped)
end

-- ---------- responsive layout ----------
local function applyResponsiveLayout()
	local w = panel.AbsoluteSize.X
	if w <= 0 then
		return
	end
	local narrow = w < 540
	if narrow then
		local headerH = BUTTON_H * 2 + 6
		header.Size = UDim2.new(1, 0, 0, headerH)
		titleLabel.Size = UDim2.new(1, -(BUTTON_H + 8), 0, BUTTON_H)
		tabs.Position = UDim2.fromOffset(0, BUTTON_H + 6)
		tabs.Size = UDim2.new(1, 0, 0, BUTTON_H)
		tabsLayout.Padding = UDim.new(0, 4)
		for _, b in tabButtons do
			b.inst.Size = UDim2.new(0.25, -3, 1, 0)
			b.inst.TextSize = 12
		end
		body.Position = UDim2.fromOffset(0, headerH + PAD)
		body.Size = UDim2.new(1, 0, 1, -(headerH + PAD))

		racketFooter.Size = UDim2.new(1, 0, 0, 104)
		racketList.Size = UDim2.new(1, 0, 1, -(56 + GAP + 104 + PAD))
		racketFootName.Size = UDim2.new(1, 0, 0, 20)
		racketFootNote.Size = UDim2.new(1, 0, 0, 18)
		racketFootBtns.AnchorPoint = Vector2.new(0, 1)
		racketFootBtns.Position = UDim2.fromScale(0, 1)
		racketFootBtns.Size = UDim2.new(1, 0, 0, BUTTON_H)
		racketFootBtnsLayout.Padding = UDim.new(0, 4)
		for _, slot in SLOTS do
			racketEquipBtns[slot].inst.Size = UDim2.new(1 / 3, -3, 0, BUTTON_H)
		end
	else
		header.Size = UDim2.new(1, 0, 0, BUTTON_H)
		titleLabel.Size = UDim2.new(0, 120, 0, BUTTON_H)
		tabs.Position = UDim2.fromOffset(126, 0)
		tabs.Size = UDim2.new(1, -(126 + BUTTON_H + 8), 0, BUTTON_H)
		tabsLayout.Padding = UDim.new(0, 6)
		for _, b in tabButtons do
			b.inst.Size = UDim2.new(0, 78, 1, 0)
			b.inst.TextSize = 14
		end
		body.Position = UDim2.fromOffset(0, BUTTON_H + PAD)
		body.Size = UDim2.new(1, 0, 1, -(BUTTON_H + PAD))

		racketFooter.Size = UDim2.new(1, 0, 0, 60)
		racketList.Size = UDim2.new(1, 0, 1, -(56 + GAP + 60 + PAD))
		racketFootName.Size = UDim2.new(1, -310, 0, 20)
		racketFootNote.Size = UDim2.new(1, -310, 0, 20)
		racketFootBtns.AnchorPoint = Vector2.new(1, 0)
		racketFootBtns.Position = UDim2.fromScale(1, 0)
		racketFootBtns.Size = UDim2.new(0, 304, 1, 0)
		racketFootBtnsLayout.Padding = UDim.new(0, 6)
		for _, slot in SLOTS do
			racketEquipBtns[slot].inst.Size = UDim2.fromOffset(96, BUTTON_H)
		end
	end
end
panel:GetPropertyChangedSignal("AbsoluteSize"):Connect(applyResponsiveLayout)

refresh = function()
	if profile == nil then
		return
	end
	refreshRackets()
	refreshShoes()
	refreshSocks()
	refreshKits()
end

local function onCloseKey(_name: string, state: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin then
		setOpen(false)
		return Enum.ContextActionResult.Sink
	end
	return Enum.ContextActionResult.Pass
end

local openToken = 0
setOpen = function(v: boolean)
	if v and inSession then
		v = false
	end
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
		ContextActionService:BindActionAtPriority("CloseBag", onCloseKey, false, Enum.ContextActionPriority.High.Value, Enum.KeyCode.Escape, Enum.KeyCode.ButtonB)
		if UserInputService.GamepadEnabled then
			GuiService.SelectedObject = closeBtn.inst
		end
		applyResponsiveLayout()
		refresh()
	else
		ContextActionService:UnbindAction("CloseBag")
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

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed or inSession or UserInputService:GetFocusedTextBox() ~= nil then
		return
	end
	if input.KeyCode == Enum.KeyCode.B or input.KeyCode == Enum.KeyCode.ButtonY then
		setOpen(not open)
	end
end)

profileChanged.OnClientEvent:Connect(function(p: any)
	profile = p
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
end)

task.spawn(function()
	local state = remotes:WaitForChild(MatchProtocol.REMOTES.state) :: RemoteEvent
	local ended = remotes:WaitForChild(MatchProtocol.REMOTES.ended) :: RemoteEvent
	state.OnClientEvent:Connect(function()
		inSession = true
		bagBtn.inst.Visible = false
		setOpen(false)
	end)
	ended.OnClientEvent:Connect(function()
		inSession = false
		bagBtn.inst.Visible = true
	end)
end)

ProximityPromptService.PromptTriggered:Connect(function(_prompt: ProximityPrompt, who: Player)
	if who == player and open then
		setOpen(false)
	end
end)

player:GetAttributeChangedSignal("OpenCraftUI"):Connect(function()
	if open then
		setOpen(false)
	end
end)

showTab("rackets")
