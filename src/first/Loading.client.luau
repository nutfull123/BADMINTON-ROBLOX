--!strict
-- Full-screen loading overlay shown in ReplicatedFirst until the game and workspace.RacketShop are ready
-- (minimum 2 s display, 20 s hard timeout), then smoothly faded out and destroyed. Phone-friendly layout.
local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local TweenService = game:GetService("TweenService")

ReplicatedFirst:RemoveDefaultLoadingScreen()

local MIN_SHOW_SECONDS = 2
local MAX_WAIT_SECONDS = 20
local TIP_INTERVAL_SECONDS = 3.5
local FADE_SECONDS = 0.55

local TIPS: { string } = {
	"Split-step as your opponent strikes to react faster.",
	"A tight net drop forces your opponent to lift.",
	"Watch your string condition — worn strings snap on heavy smashes.",
	"High tension sharpens control, but wears strings faster.",
	"Pack two spare rackets in your bag for long matches.",
	"Clear deep to the back line when you need time to recover.",
}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local gui = Instance.new("ScreenGui")
gui.Name = "BadmintonLoadingScreen"
gui.IgnoreGuiInset = true
gui.DisplayOrder = 1000
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local backdrop = Instance.new("Frame")
backdrop.Name = "Backdrop"
backdrop.Size = UDim2.fromScale(1, 1)
backdrop.BackgroundColor3 = Color3.fromRGB(16, 26, 36)
backdrop.BorderSizePixel = 0
backdrop.Parent = gui

local gradient = Instance.new("UIGradient")
gradient.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(14, 24, 34)),
	ColorSequenceKeypoint.new(0.55, Color3.fromRGB(18, 42, 40)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(12, 22, 28)),
})
gradient.Rotation = 135
gradient.Parent = backdrop

-- Centered responsive column (works on phone portrait/landscape and desktop)
local content = Instance.new("Frame")
content.Name = "Content"
content.AnchorPoint = Vector2.new(0.5, 0.5)
content.Position = UDim2.fromScale(0.5, 0.5)
content.Size = UDim2.fromScale(0.84, 0.72)
content.BackgroundTransparency = 1
content.Parent = backdrop

local contentLimit = Instance.new("UISizeConstraint")
contentLimit.MaxSize = Vector2.new(540, 520)
contentLimit.Parent = content

-- Shuttlecock icon built purely from Frames (no uploaded images)
local iconBox = Instance.new("Frame")
iconBox.Name = "ShuttleIcon"
iconBox.AnchorPoint = Vector2.new(0.5, 0)
iconBox.Position = UDim2.fromScale(0.5, 0.04)
iconBox.Size = UDim2.fromScale(0.28, 0.28)
iconBox.BackgroundTransparency = 1
iconBox.Parent = content

local iconAspect = Instance.new("UIAspectRatioConstraint")
iconAspect.AspectRatio = 1
iconAspect.Parent = iconBox

local shuttleGroup = Instance.new("Frame")
shuttleGroup.Name = "ShuttleGroup"
shuttleGroup.AnchorPoint = Vector2.new(0.5, 0.5)
shuttleGroup.Position = UDim2.fromScale(0.5, 0.5)
shuttleGroup.Size = UDim2.fromScale(0.9, 0.9)
shuttleGroup.BackgroundTransparency = 1
shuttleGroup.Rotation = -18
shuttleGroup.Parent = iconBox

-- Feather skirt: 5 fanned white frames radiating up from the cork
local featherAngles = { -26, -13, 0, 13, 26 }
local featherColor = Color3.fromRGB(238, 244, 248)
for i, angle in featherAngles do
	local feather = Instance.new("Frame")
	feather.Name = `Feather{i}`
	feather.AnchorPoint = Vector2.new(0.5, 1)
	feather.Position = UDim2.fromScale(0.5, 0.72)
	feather.Size = UDim2.fromScale(0.11, 0.56)
	feather.BackgroundColor3 = featherColor
	feather.BorderSizePixel = 0
	feather.Rotation = angle
	feather.Parent = shuttleGroup

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.45, 0)
	corner.Parent = feather
end

-- Skirt binding band
local band = Instance.new("Frame")
band.Name = "Band"
band.AnchorPoint = Vector2.new(0.5, 0.5)
band.Position = UDim2.fromScale(0.5, 0.67)
band.Size = UDim2.fromScale(0.32, 0.07)
band.BackgroundColor3 = Color3.fromRGB(68, 200, 158)
band.BorderSizePixel = 0
band.ZIndex = 2
band.Parent = shuttleGroup

local bandCorner = Instance.new("UICorner")
bandCorner.CornerRadius = UDim.new(0.5, 0)
bandCorner.Parent = band

-- Cork base
local cork = Instance.new("Frame")
cork.Name = "Cork"
cork.AnchorPoint = Vector2.new(0.5, 0.5)
cork.Position = UDim2.fromScale(0.5, 0.78)
cork.Size = UDim2.fromScale(0.28, 0.28)
cork.BackgroundColor3 = Color3.fromRGB(248, 246, 240)
cork.BorderSizePixel = 0
cork.ZIndex = 3
cork.Parent = shuttleGroup

local corkCorner = Instance.new("UICorner")
corkCorner.CornerRadius = UDim.new(1, 0)
corkCorner.Parent = cork

-- Title and subtitle
local title = Instance.new("TextLabel")
title.Name = "Title"
title.AnchorPoint = Vector2.new(0.5, 0)
title.Position = UDim2.fromScale(0.5, 0.36)
title.Size = UDim2.fromScale(1, 0.16)
title.BackgroundTransparency = 1
title.Font = Enum.Font.GothamBlack
title.Text = "BADMINTON"
title.TextColor3 = Color3.fromRGB(246, 250, 252)
title.TextScaled = true
title.Parent = content

local titleLimit = Instance.new("UITextSizeConstraint")
titleLimit.MaxTextSize = 58
titleLimit.MinTextSize = 24
titleLimit.Parent = title

local subtitle = Instance.new("TextLabel")
subtitle.Name = "Subtitle"
subtitle.AnchorPoint = Vector2.new(0.5, 0)
subtitle.Position = UDim2.fromScale(0.5, 0.52)
subtitle.Size = UDim2.fromScale(0.9, 0.07)
subtitle.BackgroundTransparency = 1
subtitle.Font = Enum.Font.GothamMedium
subtitle.Text = "COURT  •  PRO SHOP  •  CAREER"
subtitle.TextColor3 = Color3.fromRGB(122, 214, 184)
subtitle.TextScaled = true
subtitle.Parent = content

local subLimit = Instance.new("UITextSizeConstraint")
subLimit.MaxTextSize = 20
subLimit.MinTextSize = 11
subLimit.Parent = subtitle

-- Progress bar
local barTrack = Instance.new("Frame")
barTrack.Name = "ProgressTrack"
barTrack.AnchorPoint = Vector2.new(0.5, 0)
barTrack.Position = UDim2.fromScale(0.5, 0.68)
barTrack.Size = UDim2.fromScale(0.86, 0.032)
barTrack.BackgroundColor3 = Color3.fromRGB(32, 48, 56)
barTrack.BorderSizePixel = 0
barTrack.Parent = content

local trackLimit = Instance.new("UISizeConstraint")
trackLimit.MinSize = Vector2.new(160, 10)
trackLimit.MaxSize = Vector2.new(460, 16)
trackLimit.Parent = barTrack

local trackCorner = Instance.new("UICorner")
trackCorner.CornerRadius = UDim.new(1, 0)
trackCorner.Parent = barTrack

local barFill = Instance.new("Frame")
barFill.Name = "ProgressFill"
barFill.Size = UDim2.fromScale(0.06, 1)
barFill.BackgroundColor3 = Color3.fromRGB(76, 212, 168)
barFill.BorderSizePixel = 0
barFill.Parent = barTrack

local fillCorner = Instance.new("UICorner")
fillCorner.CornerRadius = UDim.new(1, 0)
fillCorner.Parent = barFill

-- Rotating tip line
local tipLabel = Instance.new("TextLabel")
tipLabel.Name = "Tip"
tipLabel.AnchorPoint = Vector2.new(0.5, 0)
tipLabel.Position = UDim2.fromScale(0.5, 0.77)
tipLabel.Size = UDim2.fromScale(0.94, 0.14)
tipLabel.BackgroundTransparency = 1
tipLabel.Font = Enum.Font.Gotham
tipLabel.Text = TIPS[1]
tipLabel.TextColor3 = Color3.fromRGB(184, 200, 208)
tipLabel.TextWrapped = true
tipLabel.TextScaled = true
tipLabel.Parent = content

local tipLimit = Instance.new("UITextSizeConstraint")
tipLimit.MaxTextSize = 18
tipLimit.MinTextSize = 12
tipLimit.Parent = tipLabel

gui.Parent = playerGui

local startTime = os.clock()
local shopSeenAt: number? = nil
local tipIndex = 1
local lastTipSwitch = startTime
local progress = 0.06

local function setProgress(target: number, duration: number)
	TweenService:Create(
		barFill,
		TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = UDim2.fromScale(math.clamp(target, 0, 1), 1) }
	):Play()
end

-- Wait until game is loaded AND workspace.RacketShop has existed for at least MIN_SHOW_SECONDS (capped at MAX_WAIT_SECONDS).
while true do
	local now = os.clock()
	local elapsed = now - startTime
	local loaded = game:IsLoaded()
	local shopReady = workspace:FindFirstChild("RacketShop") ~= nil
	if shopReady and shopSeenAt == nil then
		shopSeenAt = now
	end

	-- Gentle shuttle bob and progress advance
	shuttleGroup.Rotation = -18 + math.sin(elapsed * 2.6) * 8
	local targetProgress = math.min(0.88, 0.12 + (elapsed / MIN_SHOW_SECONDS) * 0.55 + (if loaded then 0.12 else 0) + (if shopReady then 0.12 else 0))
	if targetProgress > progress then
		progress = targetProgress
		setProgress(progress, 0.25)
	end

	if now - lastTipSwitch >= TIP_INTERVAL_SECONDS then
		lastTipSwitch = now
		tipIndex = (tipIndex % #TIPS) + 1
		tipLabel.Text = TIPS[tipIndex]
	end

	if (loaded and shopSeenAt ~= nil and now - shopSeenAt >= MIN_SHOW_SECONDS) or elapsed >= MAX_WAIT_SECONDS then
		break
	end
	task.wait(0.08)
end

-- Finish bar to 100% briefly, then fade everything out and clean up
setProgress(1, 0.2)
task.wait(0.22)

local fadeInfo = TweenInfo.new(FADE_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local lastTween: Tween? = nil
for _, desc in gui:GetDescendants() do
	if desc:IsA("TextLabel") then
		local tween = TweenService:Create(desc, fadeInfo, { TextTransparency = 1, BackgroundTransparency = 1 })
		tween:Play()
		lastTween = tween
	elseif desc:IsA("Frame") and desc.BackgroundTransparency < 1 then
		local tween = TweenService:Create(desc, fadeInfo, { BackgroundTransparency = 1 })
		tween:Play()
		lastTween = tween
	end
end

if lastTween then
	lastTween.Completed:Wait()
else
	task.wait(FADE_SECONDS)
end
gui:Destroy()
