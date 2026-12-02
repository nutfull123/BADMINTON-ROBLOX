--!strict
-- Always-on HUD: coins at the top right, the equipped racket's name and string condition under it.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local Tuning = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("EquipmentTuning")) :: any
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local shopAction = remotes:WaitForChild("ShopAction") :: RemoteFunction
local profileChanged = remotes:WaitForChild("ProfileChanged") :: RemoteEvent

local TEXT = Color3.fromRGB(236, 240, 247)
local MUTED = Color3.fromRGB(143, 152, 171)
local ACCENT = Color3.fromRGB(255, 176, 46)
local BAD = Color3.fromRGB(226, 92, 105)

local function make(class: string, props: { [string]: any }, parent: Instance?): any
	local inst: any = Instance.new(class)
	for k, v in props do
		inst[k] = v
	end
	inst.Parent = parent
	return inst
end

local function commas(n: number): string
	local s = string.reverse(tostring(math.floor(n)))
	s = string.gsub(s, "(%d%d%d)", "%1,")
	s = string.reverse(s)
	s = string.gsub(s, "^,", "")
	return s
end

local gui = make("ScreenGui", { Name = "HudGui", ResetOnSpawn = false, DisplayOrder = 1 }, player:WaitForChild("PlayerGui"))
local card = make("Frame", {
	AnchorPoint = Vector2.new(0.5, 0), -- top centre: the top right is Roblox's player list
	Position = UDim2.new(0.5, 0, 0, 8),
	Size = UDim2.fromOffset(220, 78),
	BackgroundColor3 = Color3.fromRGB(24, 28, 37),
	BackgroundTransparency = 0.12,
}, gui)
make("UICorner", { CornerRadius = UDim.new(0, 10) }, card)
make("UIStroke", { Color = Color3.fromRGB(52, 59, 76), Thickness = 1 }, card)
make("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, card)

local dot = make("Frame", { BackgroundColor3 = ACCENT, Size = UDim2.fromOffset(16, 16), Position = UDim2.fromOffset(0, 5) }, card)
make("UICorner", { CornerRadius = UDim.new(1, 0) }, dot)
local coins = make("TextLabel", {
	BackgroundTransparency = 1, Position = UDim2.fromOffset(24, 0), Size = UDim2.new(1, -24, 0, 26),
	Font = Enum.Font.GothamBold, TextSize = 22, TextColor3 = TEXT, TextXAlignment = Enum.TextXAlignment.Left, Text = "...",
}, card)
local racket = make("TextLabel", {
	BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 28), Size = UDim2.new(1, 0, 0, 18),
	Font = Enum.Font.GothamMedium, TextSize = 14, TextColor3 = TEXT, TextXAlignment = Enum.TextXAlignment.Left,
	TextTruncate = Enum.TextTruncate.AtEnd, Text = "",
}, card)
local line = make("TextLabel", {
	BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 47), Size = UDim2.new(1, 0, 0, 16),
	Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = MUTED, TextXAlignment = Enum.TextXAlignment.Left,
	TextTruncate = Enum.TextTruncate.AtEnd, Text = "",
}, card)

local function show(profile: any)
	coins.Text = commas(profile.coins)
	local main = profile.bag.main
	if main == nil then
		racket.Text = "No racket in the bag"
		line.Text = "The club loaner will be used"
		line.TextColor3 = MUTED
		return
	end
	racket.Text = Tuning.RACKETS[main.racket].name
	if main.broken then
		line.Text = "String broken"
		line.TextColor3 = BAD
	else
		local t = main.tension
		line.Text = `{Tuning.STRINGS[main.string].name} - {string.upper(string.sub(t, 1, 1)) .. string.sub(t, 2)} - {math.floor(main.condition + 0.5)}%`
		line.TextColor3 = if main.condition <= 25 then BAD else MUTED
	end
end

profileChanged.OnClientEvent:Connect(show)
-- the server also fires once on join, but that may come before this script listens, so ask too
task.spawn(function()
	local ok, res = pcall(function()
		return shopAction:InvokeServer("get", {})
	end)
	if ok and type(res) == "table" and res.profile ~= nil then
		show(res.profile)
	end
end)
