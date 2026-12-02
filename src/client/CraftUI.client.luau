--!strict
-- Custom racket workshop UI. Opens whenever player attribute "OpenCraftUI" becomes truthy, and sends a
-- validated blueprint to StoreInfo ("craft") to prompt the Robux purchase.
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local CustomRacket = require(Shared:WaitForChild("CustomRacket")) :: any
local EquipmentTuning = require(Shared:WaitForChild("EquipmentTuning")) :: any
local MatchProtocol = require(Shared:WaitForChild("MatchProtocol")) :: any

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local profileChanged = remotes:WaitForChild("ProfileChanged") :: RemoteEvent
local shopAction = remotes:WaitForChild("ShopAction", 10) :: RemoteFunction?
local storeInfo = remotes:WaitForChild("StoreInfo", 10) :: RemoteFunction?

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
	activeSwatch = Color3.fromRGB(255, 232, 130),
}

local PAD = 12
local GAP = 8
local BUTTON_H = 44 -- minimum touch target
local SWATCH_SIZE = 44

local WEIGHT_OPTIONS: { { id: string, label: string } } = {
	{ id = "3U", label = "3U" },
	{ id = "4U", label = "4U" },
	{ id = "5U", label = "5U" },
}
local BALANCE_OPTIONS: { { id: string, label: string } } = {
	{ id = "headHeavy", label = "Head Heavy" },
	{ id = "even", label = "Even" },
	{ id = "headLight", label = "Head Light" },
}
local FLEX_OPTIONS: { { id: string, label: string } } = {
	{ id = "extraStiff", label = "Extra Stiff" },
	{ id = "stiff", label = "Stiff" },
	{ id = "medium", label = "Medium" },
	{ id = "flexible", label = "Flexible" },
}
local PROFILE_OPTIONS: { { id: string, label: string } } = {
	{ id = "box", label = "Box" },
	{ id = "hybrid", label = "Hybrid" },
	{ id = "aero", label = "Aero" },
	{ id = "compactAero", label = "Compact Aero" },
}
local SHAFT_OPTIONS: { number } = { 5.8, 6.0, 6.5, 6.8, 7.0 }
local TENSION_OPTIONS: { number } = { 25, 27, 29, 30, 32 }

local EFFECT_ROWS: { { key: string, label: string } } = {
	{ key = "power", label = "Power" },
	{ key = "control", label = "Control" },
	{ key = "sweetSpot", label = "Sweet spot" },
	{ key = "swing", label = "Swing" },
	{ key = "touch", label = "Touch" },
}

local BALANCE_LABEL: { [string]: string } = { headHeavy = "Head Heavy", even = "Even", headLight = "Head Light" }
local FLEX_LABEL: { [string]: string } = { extraStiff = "Extra Stiff", stiff = "Stiff", medium = "Medium", flexible = "Flexible" }
local PROFILE_LABEL: { [string]: string } = { box = "Box", hybrid = "Hybrid", aero = "Aero", compactAero = "Compact Aero" }

-- ---------- helpers ----------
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

local function stroke(parent: Instance, color: Color3, thickness: number): UIStroke
	return make("UIStroke", { Color = color, Thickness = thickness, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, parent) :: UIStroke
end

local function padding(parent: Instance, p: number)
	local u = UDim.new(0, p)
	make("UIPadding", { PaddingLeft = u, PaddingRight = u, PaddingTop = u, PaddingBottom = u }, parent)
end

local function makeLabel(parent: Instance, text: string, size: number, color: Color3, font: Enum.Font?, props: { [string]: any }?): TextLabel
	local l: any = make("TextLabel", {
		BackgroundTransparency = 1,
		Text = text,
		TextSize = size,
		TextColor3 = color,
		Font = font or Enum.Font.Gotham,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, nil)
	if props then
		for k, v in props do
			l[k] = v
		end
	end
	l.Parent = parent
	return l :: TextLabel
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

local function rgbColor(rgb: { r: number, g: number, b: number }): Color3
	return Color3.fromRGB(rgb.r, rgb.g, rgb.b)
end

local function cloneRgb(rgb: { r: number, g: number, b: number }): { r: number, g: number, b: number }
	return { r = rgb.r, g = rgb.g, b = rgb.b }
end

local function sameRgb(a: { r: number, g: number, b: number }, b: { r: number, g: number, b: number }): boolean
	return a.r == b.r and a.g == b.g and a.b == b.b
end

type Btn = { inst: TextButton, stroke: UIStroke, enabled: boolean, base: Color3, ink: Color3, paint: (string) -> () }

local function makeButton(parent: Instance, text: string, onClick: () -> (), props: { [string]: any }?): Btn
	local btn: any = make("TextButton", {
		Text = text,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		TextColor3 = C.text,
		BackgroundColor3 = C.card,
		AutoButtonColor = false,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Size = UDim2.new(0, 96, 0, BUTTON_H),
	}, nil)
	if props then
		for k, v in props do
			btn[k] = v
		end
	end
	btn.Parent = parent
	corner(btn, 10)
	local b: Btn = {
		inst = btn :: TextButton,
		stroke = stroke(btn, C.line, 1),
		enabled = true,
		base = btn.BackgroundColor3,
		ink = btn.TextColor3,
		paint = function() end,
	}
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
	b.stroke.Color = if primary then C.accent else C.line
	b.paint("idle")
end

-- ---------- state ----------
local swatches = CustomRacket.SWATCHES
local defaultPrimary = swatches[5].rgb -- Cobalt Surge
local defaultAccent = swatches[6].rgb -- Mint Aero
local defaultGrip = swatches[1].rgb -- Obsidian

local racketName = "Custom Blade"
local spec = {
	weightClass = "4U",
	balance = "even",
	flex = "medium",
	shaftMm = 6.8,
	profile = "hybrid",
	maxTension = 28,
}
local colors = {
	primary = cloneRgb(defaultPrimary),
	accent = cloneRgb(defaultAccent),
	grip = cloneRgb(defaultGrip),
}

local profile: any = nil
local knownCustomIds: { [string]: boolean }? = nil
local store: any = nil
local fetching = false
local needsRefetch = false
local craftBusy = false
local open = false

-- ---------- gui skeleton ----------
local gui = make("ScreenGui", {
	Name = "CraftGui",
	ResetOnSpawn = false,
	DisplayOrder = 11,
	IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, player:WaitForChild("PlayerGui"))

local setOpen: (boolean) -> () = function() end
local refreshAll: () -> () = function() end
local fetchStore: () -> () = function() end

local dim = make("TextButton", {
	Text = "",
	AutoButtonColor = false,
	BackgroundColor3 = C.dim,
	BackgroundTransparency = 1,
	Size = UDim2.fromScale(1, 1),
	Visible = false,
}, gui) :: TextButton
dim.Activated:Connect(function()
	setOpen(false)
end)

local panel = make("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromScale(0.94, 0.9),
	BackgroundColor3 = C.panel,
	Active = true,
}, dim) :: Frame
make("UISizeConstraint", { MaxSize = Vector2.new(900, 580), MinSize = Vector2.new(320, 240) }, panel)
corner(panel, 14)
stroke(panel, C.line, 1)
padding(panel, PAD)
local openScale = make("UIScale", { Scale = 0.92 }, panel) :: UIScale

-- Header
local header = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, BUTTON_H) }, panel)
makeLabel(header, "Racket Workshop", 18, C.text, Enum.Font.GothamBold, {
	Size = UDim2.new(0.6, 0, 1, 0),
})
local closeBtn = makeButton(header, "X", function()
	setOpen(false)
end, {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.fromScale(1, 0),
	Size = UDim2.fromOffset(BUTTON_H, BUTTON_H),
	TextSize = 18,
})
local countLabel = makeLabel(header, "0/" .. tostring(CustomRacket.MAX_CUSTOM_RACKETS), 14, C.muted, Enum.Font.GothamBold, {
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -(BUTTON_H + 12), 0.5, 0),
	Size = UDim2.new(0.3, 0, 1, 0),
	TextXAlignment = Enum.TextXAlignment.Right,
})

local body = make("Frame", {
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(0, BUTTON_H + PAD),
	Size = UDim2.new(1, 0, 1, -(BUTTON_H + PAD)),
}, panel)

-- Toast
local toastBox = make("CanvasGroup", {
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -24),
	AutomaticSize = Enum.AutomaticSize.XY,
	Size = UDim2.new(),
	BackgroundColor3 = C.card,
	GroupTransparency = 1,
	Visible = false,
	ZIndex = 5,
}, dim) :: CanvasGroup
corner(toastBox, 10)
local toastStroke = stroke(toastBox, C.accent, 1)
make("UIPadding", { PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 16), PaddingTop = UDim.new(0, 10), PaddingBottom = UDim.new(0, 10) }, toastBox)
local toastText = makeLabel(toastBox, "", 14, C.text, Enum.Font.GothamMedium, {
	AutomaticSize = Enum.AutomaticSize.XY,
	Size = UDim2.new(),
	TextTruncate = Enum.TextTruncate.None,
	TextWrapped = true,
})
make("UISizeConstraint", { MaxSize = Vector2.new(520, math.huge) }, toastBox)

local toastToken = 0
local function toast(msg: string, isError: boolean)
	toastToken += 1
	local mine = toastToken
	toastText.Text = msg
	toastStroke.Color = if isError then C.bad else C.accent
	toastBox.Visible = true
	tweenTo(toastBox, { GroupTransparency = 0 }, 0.15)
	task.delay(2.8, function()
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

-- Left / main scroll + right column (desktop)
local controlsScroll = make("ScrollingFrame", {
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ScrollBarThickness = 5,
	ScrollBarImageColor3 = C.line,
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	CanvasSize = UDim2.new(),
	ScrollingDirection = Enum.ScrollingDirection.Y,
	Size = UDim2.new(0.58, -6, 1, 0),
}, body) :: ScrollingFrame
make("UIListLayout", { Padding = UDim.new(0, GAP), SortOrder = Enum.SortOrder.LayoutOrder }, controlsScroll)
make("UIPadding", { PaddingRight = UDim.new(0, 8), PaddingBottom = UDim.new(0, 6) }, controlsScroll)

local rightCol = make("Frame", {
	BackgroundTransparency = 1,
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.fromScale(1, 0),
	Size = UDim2.new(0.42, -6, 1, 0),
}, body) :: Frame

-- ---------- 2D stylized racket preview card ----------
local previewCard = make("Frame", {
	BackgroundColor3 = C.card,
	Size = UDim2.new(1, 0, 0, 224),
	LayoutOrder = 1,
}, rightCol) :: Frame
corner(previewCard, 12)
stroke(previewCard, C.line, 1)
padding(previewCard, PAD)

local racketCanvas = make("Frame", {
	BackgroundColor3 = C.track,
	Size = UDim2.new(0, 112, 1, 0),
}, previewCard)
corner(racketCanvas, 10)

-- Vertical 2D racket built from Frames inside racketCanvas
local racketGraphic = make("Frame", {
	BackgroundTransparency = 1,
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(76, 184),
}, racketCanvas)

local headOval = make("Frame", {
	BackgroundColor3 = C.track,
	BackgroundTransparency = 0.6,
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 4),
	Size = UDim2.fromOffset(66, 86),
	ClipsDescendants = true,
}, racketGraphic)
corner(headOval, 40)
local headRimStroke = stroke(headOval, rgbColor(colors.primary), 5)

-- String grid inside the head
for i = 1, 5 do
	make("Frame", {
		BackgroundColor3 = Color3.fromRGB(230, 236, 244),
		BackgroundTransparency = 0.72,
		BorderSizePixel = 0,
		Position = UDim2.new(0.14 * i + 0.08, 0, 0.06, 0),
		Size = UDim2.new(0, 1, 0.88, 0),
	}, headOval)
end
for j = 1, 6 do
	make("Frame", {
		BackgroundColor3 = Color3.fromRGB(230, 236, 244),
		BackgroundTransparency = 0.72,
		BorderSizePixel = 0,
		Position = UDim2.new(0.06, 0, 0.13 * j + 0.04, 0),
		Size = UDim2.new(0.88, 0, 0, 1),
	}, headOval)
end

local crownBar = make("Frame", {
	BackgroundColor3 = rgbColor(colors.accent),
	BorderSizePixel = 0,
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 0),
	Size = UDim2.new(0.55, 0, 0, 6),
}, headOval)

local tJoint = make("Frame", {
	BackgroundColor3 = rgbColor(colors.accent),
	BorderSizePixel = 0,
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 88),
	Size = UDim2.fromOffset(18, 12),
}, racketGraphic)
corner(tJoint, 3)

local shaftBar = make("Frame", {
	BackgroundColor3 = rgbColor(colors.primary),
	BorderSizePixel = 0,
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 99),
	Size = UDim2.fromOffset(5, 42),
}, racketGraphic)

local coneBar = make("Frame", {
	BackgroundColor3 = rgbColor(colors.primary),
	BorderSizePixel = 0,
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 136),
	Size = UDim2.fromOffset(11, 10),
}, racketGraphic)
corner(coneBar, 3)

local gripBar = make("Frame", {
	BackgroundColor3 = rgbColor(colors.grip),
	BorderSizePixel = 0,
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 145),
	Size = UDim2.fromOffset(12, 34),
	ClipsDescendants = true,
}, racketGraphic)
corner(gripBar, 3)

local gripWrap1 = make("Frame", {
	BackgroundColor3 = rgbColor(colors.accent),
	BorderSizePixel = 0,
	Position = UDim2.new(0, 0, 0.25, 0),
	Size = UDim2.new(1, 0, 0, 2),
}, gripBar)
local gripWrap2 = make("Frame", {
	BackgroundColor3 = rgbColor(colors.accent),
	BorderSizePixel = 0,
	Position = UDim2.new(0, 0, 0.6, 0),
	Size = UDim2.new(1, 0, 0, 2),
}, gripBar)

local buttCap = make("Frame", {
	BackgroundColor3 = rgbColor(colors.accent),
	BorderSizePixel = 0,
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 178),
	Size = UDim2.fromOffset(14, 4),
}, racketGraphic)
corner(buttCap, 2)

local previewInfo = make("Frame", {
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(124, 0),
	Size = UDim2.new(1, -124, 1, 0),
}, previewCard)
local previewNameLabel = makeLabel(previewInfo, racketName, 17, C.text, Enum.Font.GothamBold, {
	Size = UDim2.new(1, 0, 0, 24),
})
local previewSpecLabel = makeLabel(previewInfo, "", 13, C.muted, Enum.Font.Gotham, {
	Position = UDim2.fromOffset(0, 28),
	Size = UDim2.new(1, 0, 0, 66),
	TextWrapped = true,
	TextYAlignment = Enum.TextYAlignment.Top,
})
makeLabel(previewInfo, "Crafted rackets appear in your Rackets tab.", 12, C.muted, Enum.Font.Gotham, {
	AnchorPoint = Vector2.new(0, 1),
	Position = UDim2.fromScale(0, 1),
	Size = UDim2.new(1, 0, 0, 38),
	TextWrapped = true,
	TextYAlignment = Enum.TextYAlignment.Bottom,
})

-- ---------- Live Stat Preview card (-3..+3 center-zero scale) ----------
local statsCard = make("Frame", {
	BackgroundColor3 = C.card,
	Position = UDim2.fromOffset(0, 232),
	Size = UDim2.new(1, 0, 0, 168),
	LayoutOrder = 2,
}, rightCol) :: Frame
corner(statsCard, 12)
stroke(statsCard, C.line, 1)
padding(statsCard, PAD)
makeLabel(statsCard, "Live Stats", 14, C.accent, Enum.Font.GothamBold, { Size = UDim2.new(1, 0, 0, 20) })

local statsList = make("Frame", {
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(0, 24),
	Size = UDim2.new(1, 0, 1, -24),
}, statsCard)
make("UIListLayout", { Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder }, statsList)

type StatBar = { fill: Frame, valLabel: TextLabel }
local statBars: { [string]: StatBar } = {}
for idx, rowInfo in EFFECT_ROWS do
	local row = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 20), LayoutOrder = idx }, statsList)
	makeLabel(row, rowInfo.label, 12, C.muted, Enum.Font.Gotham, { Size = UDim2.new(0.32, 0, 1, 0) })
	local track = make("Frame", {
		BackgroundColor3 = C.track,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0.34, 0.5),
		Size = UDim2.new(0.5, 0, 0, 8),
	}, row)
	corner(track, 4)
	local fill = make("Frame", {
		BackgroundColor3 = C.accent,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0, 1),
		Position = UDim2.fromScale(0.5, 0),
	}, track) :: Frame
	corner(fill, 4)
	make("Frame", {
		BackgroundColor3 = C.text,
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		Size = UDim2.new(0, 2, 1, 4),
		Position = UDim2.new(0.5, -1, 0, -2),
	}, track)
	local valLabel = makeLabel(row, "0", 12, C.muted, Enum.Font.GothamBold, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0.14, 0, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Right,
	})
	statBars[rowInfo.key] = { fill = fill, valLabel = valLabel }
end

-- Craft button
local craftBtn: Btn
local function submitCraft()
	if craftBusy or storeInfo == nil then
		return
	end
	local trimmed = string.match(racketName, "^%s*(.-)%s*$") or ""
	if #trimmed < 1 then
		toast("Enter a racket name first", true)
		return
	end
	local blueprint = {
		name = trimmed,
		spec = {
			weightClass = spec.weightClass,
			balance = spec.balance,
			flex = spec.flex,
			shaftMm = spec.shaftMm,
			profile = spec.profile,
			maxTension = spec.maxTension,
		},
		colors = {
			primary = cloneRgb(colors.primary),
			accent = cloneRgb(colors.accent),
			grip = cloneRgb(colors.grip),
		},
	}
	craftBusy = true
	refreshAll()
	task.spawn(function()
		local ok, res = pcall(function()
			return (storeInfo :: RemoteFunction):InvokeServer("craft", blueprint)
		end)
		craftBusy = false
		refreshAll()
		if not ok or type(res) ~= "table" then
			toast("Workshop is not answering, try again", true)
		elseif not res.ok then
			toast(cap(tostring(res.reason or "refused")), true)
		end
	end)
end

craftBtn = makeButton(rightCol, "Coming soon", submitCraft, {
	AnchorPoint = Vector2.new(0, 1),
	Position = UDim2.fromScale(0, 1),
	Size = UDim2.new(1, 0, 0, 48),
	TextSize = 15,
})
setPrimary(craftBtn, true)

-- ---------- Builder controls (inside controlsScroll) ----------
local orderCounter = 10
local function nextOrder(): number
	orderCounter += 1
	return orderCounter
end

local function makeSection(title: string): Frame
	local sec = make("Frame", {
		BackgroundColor3 = C.card,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = nextOrder(),
	}, controlsScroll) :: Frame
	corner(sec, 12)
	stroke(sec, C.line, 1)
	padding(sec, PAD)
	make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, sec)
	makeLabel(sec, title, 13, C.accent, Enum.Font.GothamBold, { Size = UDim2.new(1, 0, 0, 18), LayoutOrder = 1 })
	return sec
end

-- 1. Name TextBox
local nameSec = makeSection("Racket Name")
local nameBox = make("TextBox", {
	BackgroundColor3 = C.track,
	TextColor3 = C.text,
	PlaceholderColor3 = C.muted,
	PlaceholderText = "Enter name (1-24 chars)",
	Text = racketName,
	Font = Enum.Font.GothamBold,
	TextSize = 15,
	ClearTextOnFocus = false,
	TextXAlignment = Enum.TextXAlignment.Left,
	Size = UDim2.new(1, 0, 0, BUTTON_H),
	LayoutOrder = 2,
}, nameSec) :: TextBox
corner(nameBox, 8)
stroke(nameBox, C.line, 1)
make("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12) }, nameBox)

nameBox:GetPropertyChangedSignal("Text"):Connect(function()
	local txt = nameBox.Text
	local len = utf8.len(txt)
	if len == nil then
		txt = string.sub(txt, 1, CustomRacket.MAX_NAME_LEN)
		nameBox.Text = txt
	elseif len > CustomRacket.MAX_NAME_LEN then
		local byteEnd = utf8.offset(txt, CustomRacket.MAX_NAME_LEN + 1)
		txt = if byteEnd ~= nil then string.sub(txt, 1, byteEnd - 1) else string.sub(txt, 1, CustomRacket.MAX_NAME_LEN)
		nameBox.Text = txt
	end
	racketName = txt
	refreshAll()
end)

-- 2. Spec option rows
local specBtnGroups: { [string]: { { value: any, btn: Btn } } } = {}

local function addSpecGroup(title: string, key: string, options: { { value: any, label: string } })
	local sec = makeSection(title)
	local wrap = make("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 2,
	}, sec)
	make("UIGridLayout", {
		CellSize = UDim2.new(if #options <= 3 then 1 / #options else 0.5, -4, 0, BUTTON_H),
		CellPadding = UDim2.fromOffset(6, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, wrap)
	local group: { { value: any, btn: Btn } } = {}
	for i, opt in options do
		local b = makeButton(wrap, opt.label, function()
			(spec :: any)[key] = opt.value
			refreshAll()
		end, { Size = UDim2.new(0, 100, 0, BUTTON_H), LayoutOrder = i, TextSize = 13 })
		table.insert(group, { value = opt.value, btn = b })
	end
	specBtnGroups[key] = group
end

local function mapLabelOpts(list: { { id: string, label: string } }): { { value: any, label: string } }
	local out: { { value: any, label: string } } = {}
	for _, item in list do
		table.insert(out, { value = item.id, label = item.label })
	end
	return out
end

addSpecGroup("Weight Class", "weightClass", mapLabelOpts(WEIGHT_OPTIONS))
addSpecGroup("Balance", "balance", mapLabelOpts(BALANCE_OPTIONS))
addSpecGroup("Shaft Flex", "flex", mapLabelOpts(FLEX_OPTIONS))
addSpecGroup("Frame Profile", "profile", mapLabelOpts(PROFILE_OPTIONS))

do
	local shaftOpts: { { value: any, label: string } } = {}
	for _, mm in SHAFT_OPTIONS do
		table.insert(shaftOpts, { value = mm, label = string.format("%.1f mm", mm) })
	end
	addSpecGroup("Shaft Diameter", "shaftMm", shaftOpts)

	local tensionOpts: { { value: any, label: string } } = {}
	for _, lbs in TENSION_OPTIONS do
		table.insert(tensionOpts, { value = lbs, label = `{lbs} lbs` })
	end
	addSpecGroup("Max String Tension", "maxTension", tensionOpts)
end

-- 3. Color pickers (Primary, Accent, Grip)
local swatchGroups: { [string]: { { rgb: { r: number, g: number, b: number }, stroke: UIStroke } } } = {}

local function addColorPicker(title: string, colorKey: string)
	local sec = makeSection(title)
	local grid = make("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 2,
	}, sec)
	make("UIGridLayout", {
		CellSize = UDim2.fromOffset(SWATCH_SIZE, SWATCH_SIZE),
		CellPadding = UDim2.fromOffset(8, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, grid)
	local group: { { rgb: { r: number, g: number, b: number }, stroke: UIStroke } } = {}
	for i, sw in swatches do
		local sq = make("TextButton", {
			Text = "",
			AutoButtonColor = false,
			BackgroundColor3 = rgbColor(sw.rgb),
			Size = UDim2.fromOffset(SWATCH_SIZE, SWATCH_SIZE),
			LayoutOrder = i,
		}, grid) :: TextButton
		corner(sq, 8)
		local st = stroke(sq, C.line, 1)
		sq.Activated:Connect(function()
			(colors :: any)[colorKey] = cloneRgb(sw.rgb)
			refreshAll()
		end)
		table.insert(group, { rgb = sw.rgb, stroke = st })
	end
	swatchGroups[colorKey] = group
end

addColorPicker("Primary Frame Color", "primary")
addColorPicker("Accent Color", "accent")
addColorPicker("Grip Color", "grip")

-- ---------- refresh ----------
local function customCountOf(p: any): number
	local n = 0
	if p ~= nil and type(p.customRackets) == "table" then
		for _ in p.customRackets do
			n += 1
		end
	end
	return n
end

refreshAll = function()
	-- Spec selection highlight
	for key, group in specBtnGroups do
		local cur = (spec :: any)[key]
		for _, entry in group do
			setPrimary(entry.btn, entry.value == cur)
		end
	end

	-- Color swatch highlight
	for colorKey, group in swatchGroups do
		local cur = (colors :: any)[colorKey]
		for _, entry in group do
			local active = sameRgb(entry.rgb, cur)
			entry.stroke.Color = if active then C.activeSwatch else C.line
			entry.stroke.Thickness = if active then 3 else 1
		end
	end

	-- 2D Racket preview colors & proportions
	local pCol = rgbColor(colors.primary)
	local aCol = rgbColor(colors.accent)
	local gCol = rgbColor(colors.grip)
	headRimStroke.Color = pCol
	crownBar.BackgroundColor3 = aCol
	tJoint.BackgroundColor3 = aCol
	shaftBar.BackgroundColor3 = pCol
	coneBar.BackgroundColor3 = pCol
	gripBar.BackgroundColor3 = gCol
	gripWrap1.BackgroundColor3 = aCol
	gripWrap2.BackgroundColor3 = aCol
	buttCap.BackgroundColor3 = aCol

	local compact = spec.profile == "compactAero"
	headOval.Size = if compact then UDim2.fromOffset(62, 81) else UDim2.fromOffset(66, 86)
	local shaftPx = math.clamp(math.round(spec.shaftMm * 0.8), 4, 7)
	shaftBar.Size = UDim2.fromOffset(shaftPx, 42)
	tJoint.Size = if spec.balance == "headHeavy" then UDim2.fromOffset(18, 15) else UDim2.fromOffset(18, 11)

	local trimmedName = string.match(racketName, "^%s*(.-)%s*$") or ""
	previewNameLabel.Text = if #trimmedName > 0 then trimmedName else "Unnamed Racket"
	previewSpecLabel.Text = `{spec.weightClass} · {BALANCE_LABEL[spec.balance] or spec.balance}\n{FLEX_LABEL[spec.flex] or spec.flex} · {PROFILE_LABEL[spec.profile] or spec.profile}\n{string.format("%.1f", spec.shaftMm)}mm · Max {spec.maxTension} lbs`

	-- Live stats (-3..+3 center-zero scale)
	local fx = EquipmentTuning.effectsFromSpec(spec)
	for _, rowInfo in EFFECT_ROWS do
		local bar = statBars[rowInfo.key]
		local v: number = (fx :: any)[rowInfo.key] or 0
		local frac = math.clamp(math.abs(v), 0, 3) / 6
		bar.fill.Size = UDim2.fromScale(frac, 1)
		bar.fill.Position = UDim2.fromScale(if v >= 0 then 0.5 else 0.5 - frac, 0)
		bar.fill.BackgroundColor3 = if v > 0 then C.accent elseif v < 0 then C.bad else C.muted
		bar.valLabel.Text = signed(v)
		bar.valLabel.TextColor3 = if v > 0 then C.accent elseif v < 0 then C.bad else C.muted
	end

	-- Count & Craft button
	local count = customCountOf(profile)
	countLabel.Text = `{count}/{CustomRacket.MAX_CUSTOM_RACKETS}`

	local craftInfo = if store ~= nil then store.craftRacket else nil
	local available = craftInfo ~= nil and craftInfo.available == true
	local atLimit = count >= CustomRacket.MAX_CUSTOM_RACKETS
	local hasName = #trimmedName >= 1

	if atLimit then
		craftBtn.inst.Text = `Limit Reached ({count}/{CustomRacket.MAX_CUSTOM_RACKETS})`
		setEnabled(craftBtn, false)
	elseif not available then
		craftBtn.inst.Text = "Coming soon"
		setEnabled(craftBtn, false)
	elseif craftBusy then
		craftBtn.inst.Text = "Opening checkout..."
		setEnabled(craftBtn, false)
	elseif not hasName then
		craftBtn.inst.Text = "Enter a racket name"
		setEnabled(craftBtn, false)
	else
		local priceText = if type(craftInfo.price) == "number" then `Craft for R$ {craftInfo.price}` else "Craft Custom Racket"
		craftBtn.inst.Text = priceText
		setEnabled(craftBtn, true)
	end
end

-- ---------- responsive layout (desktop 2-col vs narrow mobile 1-col) ----------
local isCompactLayout: boolean? = nil
local function updateLayout()
	local compact = panel.AbsoluteSize.X < 620
	if compact == isCompactLayout then
		return
	end
	isCompactLayout = compact
	if compact then
		rightCol.Visible = false
		controlsScroll.Size = UDim2.new(1, 0, 1, -(48 + GAP))
		previewCard.Parent = controlsScroll
		statsCard.Parent = controlsScroll
		previewCard.Size = UDim2.new(1, 0, 0, 200)
		statsCard.Size = UDim2.new(1, 0, 0, 168)
		craftBtn.inst.Parent = body
		craftBtn.inst.AnchorPoint = Vector2.new(0, 1)
		craftBtn.inst.Position = UDim2.fromScale(0, 1)
		craftBtn.inst.Size = UDim2.new(1, 0, 0, 48)
	else
		rightCol.Visible = true
		controlsScroll.Size = UDim2.new(0.58, -6, 1, 0)
		previewCard.Parent = rightCol
		previewCard.Position = UDim2.fromOffset(0, 0)
		previewCard.Size = UDim2.new(1, 0, 0, 224)
		statsCard.Parent = rightCol
		statsCard.Position = UDim2.fromOffset(0, 232)
		statsCard.Size = UDim2.new(1, 0, 0, 168)
		craftBtn.inst.Parent = rightCol
		craftBtn.inst.AnchorPoint = Vector2.new(0, 1)
		craftBtn.inst.Position = UDim2.fromScale(0, 1)
		craftBtn.inst.Size = UDim2.new(1, 0, 0, 48)
	end
end
panel:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateLayout)

-- ---------- open / close ----------
local function onCloseKey(_name: string, state: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin then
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
		updateLayout()
		dim.Visible = true
		openScale.Scale = 0.92
		dim.BackgroundTransparency = 1
		tweenTo(openScale, { Scale = 1 }, 0.18)
		tweenTo(dim, { BackgroundTransparency = 0.45 }, 0.18)
		ContextActionService:BindActionAtPriority("CloseCraftUI", onCloseKey, false, Enum.ContextActionPriority.High.Value, Enum.KeyCode.Escape, Enum.KeyCode.ButtonB)
		if UserInputService.GamepadEnabled then
			GuiService.SelectedObject = closeBtn.inst
		end
		refreshAll()
		fetchStore()
	else
		if player:GetAttribute("OpenCraftUI") then
			player:SetAttribute("OpenCraftUI", false)
		end
		ContextActionService:UnbindAction("CloseCraftUI")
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

fetchStore = function()
	if storeInfo == nil then
		return
	end
	if fetching then
		needsRefetch = true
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
			refreshAll()
		end
		if needsRefetch then
			fetchStore()
		end
	end)
end

local function syncProfile(p: any, announceNew: boolean)
	profile = p
	if type(p) ~= "table" or type(p.customRackets) ~= "table" then
		if knownCustomIds == nil then
			knownCustomIds = {}
		end
		refreshAll()
		return
	end
	if knownCustomIds == nil then
		local init: { [string]: boolean } = {}
		for cid in p.customRackets do
			init[cid] = true
		end
		knownCustomIds = init
		refreshAll()
		return
	end
	local known = knownCustomIds :: { [string]: boolean }
	for cid, cr in p.customRackets do
		if not known[cid] then
			known[cid] = true
			if announceNew and type(cr) == "table" and type(cr.name) == "string" then
				toast(`Crafted "{cr.name}"! Check Rackets tab to equip.`, false)
			end
		end
	end
	refreshAll()
end

profileChanged.OnClientEvent:Connect(function(p: any)
	syncProfile(p, true)
end)

task.spawn(function()
	if shopAction ~= nil then
		local ok, res = pcall(function()
			return (shopAction :: RemoteFunction):InvokeServer("get", {})
		end)
		if ok and type(res) == "table" and res.profile ~= nil then
			syncProfile(res.profile, false)
		end
	end
	fetchStore()
end)

player:GetAttributeChangedSignal("OpenCraftUI"):Connect(function()
	if player:GetAttribute("OpenCraftUI") then
		setOpen(true)
	else
		setOpen(false)
	end
end)

if player:GetAttribute("OpenCraftUI") then
	setOpen(true)
end

-- A match or practice on a court closes the workshop if still open.
task.spawn(function()
	local stateRemote = remotes:WaitForChild(MatchProtocol.REMOTES.state) :: RemoteEvent
	stateRemote.OnClientEvent:Connect(function()
		setOpen(false)
	end)
end)

updateLayout()
refreshAll()
