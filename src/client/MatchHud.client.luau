--!strict
-- Match HUD: a compact scoreboard (top left), score and serve, your racket's strings, intact spares, shuttle condition, "New shuttle" and "Leave"
-- buttons, the umpire's subtitle, the Challenge button and the result card at the end. Everything shown comes from
-- MatchState / MatchEnded (the server decides).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Protocol = require(Shared:WaitForChild("MatchProtocol")) :: any
local ShotControl = require(Shared:WaitForChild("ShotControl")) :: any
local Snapshot = require(Shared:WaitForChild("Snapshot")) :: any
local Tuning = require(Shared:WaitForChild("Tuning")) :: any
local ControlState = require(script.Parent:WaitForChild("ControlState")) :: any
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
local CAPTION_SECONDS = 3 -- the umpire's subtitle fades after this
local CHALLENGE_SECONDS = 5 -- the Challenge button shows this long after a challengeable call (the server's window)
local CHALLENGE_KEY = Enum.KeyCode.V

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

-- A request to the server; `say` shows a refusal. One at a time.
local busy = false
local function request(kind: string, say: (msg: string) -> ()): boolean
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

-- The HUD's ScreenGui. It scales down on small landscape phones (568 x 320 and up): one UIScale per corner container,
-- anchored to its own corner, so the top-right buttons stay on the right edge. Call fit() once every corner exists.
local function scaffold(): (any, (props: { [string]: any }) -> any, () -> (), any)
	hud = gui("MatchHudGui", 3)
	local root = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, hud)
	local scales: { any } = {}
	local function corner(props: { [string]: any }): any
		props.BackgroundTransparency = 1
		local f = make("Frame", props, root)
		table.insert(scales, make("UIScale", {}, f))
		return f
	end
	local function fit()
		local cam = workspace.CurrentCamera
		local vp = if cam then cam.ViewportSize else Vector2.new(1280, 720)
		local s = math.clamp(math.min(vp.X / 720, vp.Y / 400), 0.6, 1)
		for _, u in scales do
			u.Scale = s
		end
	end
	local cam = workspace.CurrentCamera
	if cam then
		local c = cam:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
		hud.Destroying:Connect(function()
			c:Disconnect()
		end)
	end

	-- Power bar, bottom centre: names the armed shot as it resolves now, charge, tired cap, and timing marker.
	local TIMING_SPAN = 0.60 -- s window shown left-to-right before contact (right edge = 0 s)
	local SHOW_LAST = 1.2 -- s the completed swing badge stays visible
	local gauge = corner({ AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -136), Size = UDim2.fromOffset(316, 72) })
	gauge.Visible = false
	local shotLabel = make("TextLabel", {
		Size = UDim2.new(1, -66, 0, 22), BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 16,
		TextColor3 = C.text, TextXAlignment = Enum.TextXAlignment.Left, TextStrokeTransparency = 0.5, Text = "",
	}, gauge)
	local pct = make("TextLabel", {
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.fromOffset(66, 22), BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = C.accent, TextXAlignment = Enum.TextXAlignment.Right,
		TextStrokeTransparency = 0.5, Text = "",
	}, gauge)
	local track = make("Frame", {
		Position = UDim2.fromOffset(0, 26), Size = UDim2.new(1, 0, 0, 14), BackgroundColor3 = Color3.fromRGB(21, 24, 32),
		BackgroundTransparency = 0.15, BorderSizePixel = 0,
	}, gauge)
	make("UICorner", { CornerRadius = UDim.new(0, 7) }, track)
	make("UIStroke", { Color = C.line, Thickness = 1 }, track)
	local fill = make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.accent, BorderSizePixel = 0 }, track)
	make("UICorner", { CornerRadius = UDim.new(0, 7) }, fill)
	-- tired: the most power reachable now (stamina and fatigue cap the charge)
	local capLine = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(1, 0.5), Size = UDim2.new(0, 3, 1, 8),
		BackgroundColor3 = Color3.fromRGB(226, 92, 105), BorderSizePixel = 0, Visible = false, ZIndex = 3,
	}, track)

	-- Timing marker bar: countdown to contact with the perfect zone highlighted.
	local timingTrack = make("Frame", {
		Position = UDim2.fromOffset(0, 46), Size = UDim2.new(1, 0, 0, 10), BackgroundColor3 = Color3.fromRGB(21, 24, 32),
		BackgroundTransparency = 0.15, BorderSizePixel = 0,
	}, gauge)
	make("UICorner", { CornerRadius = UDim.new(0, 5) }, timingTrack)
	make("UIStroke", { Color = C.line, Thickness = 1 }, timingTrack)
	local perfectBand = make("Frame", {
		Position = UDim2.fromScale(0, 0), Size = UDim2.fromScale(0.25, 1), BackgroundColor3 = Color3.fromRGB(34, 197, 94),
		BackgroundTransparency = 0.25, BorderSizePixel = 0, ZIndex = 2,
	}, timingTrack)
	make("UICorner", { CornerRadius = UDim.new(0, 4) }, perfectBand)
	local timingPip = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0, 0.5), Size = UDim2.new(0, 4, 1, 8),
		BackgroundColor3 = C.text, BorderSizePixel = 0, Visible = false, ZIndex = 4,
	}, timingTrack)
	make("UICorner", { CornerRadius = UDim.new(0, 2) }, timingPip)

	-- Stamina bar and fatigue line ("ล้า"), top right under the session buttons in every court session (Gear spec §5).
	local right = corner({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 6), Size = UDim2.fromOffset(190, BUTTON_H + 68) })
	local staminaCard = card(right, { Position = UDim2.fromOffset(0, BUTTON_H + 6), Size = UDim2.fromOffset(190, 32) })
	text(staminaCard, {
		Position = UDim2.fromOffset(6, 4), Size = UDim2.fromOffset(24, 12), Font = Enum.Font.GothamBold, TextSize = 11, Text = "แรง",
	})
	local staminaTrack = make("Frame", {
		Position = UDim2.fromOffset(32, 6), Size = UDim2.new(1, -40, 0, 9), BackgroundColor3 = Color3.fromRGB(21, 24, 32),
		BorderSizePixel = 0,
	}, staminaCard)
	make("UICorner", { CornerRadius = UDim.new(0, 4) }, staminaTrack)
	local staminaStroke = make("UIStroke", { Color = C.line, Thickness = 1 }, staminaTrack)
	local staminaFill = make("Frame", {
		Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(34, 197, 94), BorderSizePixel = 0,
	}, staminaTrack)
	make("UICorner", { CornerRadius = UDim.new(0, 4) }, staminaFill)
	-- below Tuning.LOW_STAMINA the bar also says it in words, in its empty right part, not only in red (Gear spec §5)
	local lowStaminaLabel = text(staminaTrack, {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -3, 0.5, 0), Size = UDim2.fromOffset(48, 12),
		Font = Enum.Font.GothamBold, TextSize = 10, TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Color3.new(1, 1, 1), TextStrokeTransparency = 0.3, Text = "แรงต่ำ", Visible = false, ZIndex = 3,
	})

	text(staminaCard, {
		Position = UDim2.fromOffset(6, 17), Size = UDim2.fromOffset(24, 12), Font = Enum.Font.Gotham, TextSize = 11,
		TextColor3 = C.muted, Text = "ล้า",
	})
	local fatigueTrack = make("Frame", {
		Position = UDim2.fromOffset(32, 21), Size = UDim2.new(1, -40, 0, 4), BackgroundColor3 = Color3.fromRGB(21, 24, 32),
		BorderSizePixel = 0,
	}, staminaCard)
	make("UICorner", { CornerRadius = UDim.new(0, 2) }, fatigueTrack)
	local fatigueFill = make("Frame", {
		Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.fromRGB(245, 158, 11), BorderSizePixel = 0,
	}, fatigueTrack)
	make("UICorner", { CornerRadius = UDim.new(0, 2) }, fatigueFill)

	local shownStamina = math.clamp(ControlState.stamina or 1, 0, 1)
	local shownFatigue = math.clamp(ControlState.fatigue or 0, 0, 1)
	local STAMINA_GREEN = Color3.fromRGB(34, 197, 94)
	local STAMINA_YELLOW = Color3.fromRGB(250, 204, 21)
	local STAMINA_RED = Color3.fromRGB(239, 68, 68)
	local FATIGUE_AMBER = Color3.fromRGB(245, 158, 11)

	local function localPing(): number
		local ok, v = pcall(player.GetNetworkPing, player)
		return if ok and type(v) == "number" and v == v and v >= 0 then v else 0
	end

	local gc = RunService.RenderStepped:Connect(function(dt: number)
		local rawStamina = math.clamp(ControlState.stamina or 1, 0, 1)
		local rawFatigue = math.clamp(ControlState.fatigue or 0, 0, 1)
		local smooth = math.min(1, 14 * dt)
		shownStamina += (rawStamina - shownStamina) * smooth
		shownFatigue += (rawFatigue - shownFatigue) * smooth
		staminaFill.Size = UDim2.fromScale(math.clamp(shownStamina, 0, 1), 1)
		fatigueFill.Size = UDim2.fromScale(math.clamp(shownFatigue, 0, 1), 1)
		fatigueFill.BackgroundColor3 = FATIGUE_AMBER:Lerp(C.bad, shownFatigue)
		if rawStamina <= 0.01 then
			local pulse = 0.5 + 0.5 * math.sin(os.clock() * 18)
			staminaFill.BackgroundColor3 = STAMINA_RED
			staminaFill.BackgroundTransparency = pulse * 0.6
			staminaStroke.Color = STAMINA_RED:Lerp(Color3.new(1, 1, 1), pulse * 0.65)
		else
			staminaFill.BackgroundTransparency = 0
			staminaStroke.Color = C.line
			staminaFill.BackgroundColor3 = if rawStamina < Tuning.LOW_STAMINA
				then STAMINA_RED
				elseif rawStamina < 0.5 then STAMINA_YELLOW
				else STAMINA_GREEN
		end
		lowStaminaLabel.Visible = rawStamina < Tuning.LOW_STAMINA
		local armedBtn = ControlState.armedButton
		local ttc = ControlState.timeToContact
		local last = ControlState.last
		local name: string? = nil
		local level = 0
		local noCharge = false
		if armedBtn ~= nil then
			name = ControlState.resolvedLabel or armedBtn
			noCharge = not ShotControl.isPowerShot(ControlState.resolvedShot)
			if not noCharge and ControlState.locked then
				name = `{name} (Lock)`
			end
			level = if noCharge then 0 else ControlState.charge
		elseif last ~= nil and os.clock() - last.at < SHOW_LAST then
			name = "→ " .. last.label
			if last.grade == Snapshot.GRADES.perfect then
				name = `{name}  ★ PERFECT`
			elseif last.grade == Snapshot.GRADES.mishit then
				name = `{name}  · MISHIT`
			end
			level = last.level
			noCharge = last.noCharge
		end
		gauge.Visible = name ~= nil or (ttc ~= nil and ttc <= TIMING_SPAN)
		if name ~= nil then
			shotLabel.Text = name
			pct.Text = if noCharge then "" else `{math.floor(level * 100 + 0.5)}%`
			fill.Size = UDim2.fromScale(if noCharge then 0 else level, 1)
			local cap = ControlState.cap
			local tired = armedBtn ~= nil and not noCharge and cap < 0.995
			capLine.Visible = tired
			capLine.Position = UDim2.fromScale(cap, 0.5)
			if tired then
				shotLabel.Text = `{name} (Max {math.floor(cap * 100 + 0.5)}%)`
			end
			local full = not noCharge and (level >= 0.999 or (tired and level >= cap - 0.005))
			fill.BackgroundColor3 = if full then Color3.fromRGB(34, 197, 94) else C.accent
		else
			shotLabel.Text = "จังหวะตี (Timing)"
			pct.Text = ""
			fill.Size = UDim2.fromScale(0, 1)
			capLine.Visible = false
		end

		local lo, hi = ShotControl.perfectSeenWindow(ControlState.sweetSpot, localPing())
		local bandLeft = math.clamp(1 - hi / TIMING_SPAN, 0, 1)
		local bandRight = math.clamp(1 - lo / TIMING_SPAN, 0, 1)
		perfectBand.Position = UDim2.fromScale(bandLeft, 0)
		perfectBand.Size = UDim2.fromScale(math.max(0.02, bandRight - bandLeft), 1)
		if ttc ~= nil and ttc >= 0 and ttc <= TIMING_SPAN then
			-- same cue as the ring (16.4): green and wider only while a release now would be perfect
			local since = ControlState.armedSince
			local hold = if since ~= nil then math.max(0, os.clock() - since) else nil
			local cue = ShotControl.perfectCue(ttc, ControlState.sweetSpot, localPing(), hold)
			timingPip.Visible = true
			timingPip.Position = UDim2.fromScale(math.clamp(1 - ttc / TIMING_SPAN, 0, 1), 0.5)
			timingPip.Size = if cue then UDim2.new(0, 8, 1, 10) else UDim2.new(0, 4, 1, 8)
			timingPip.BackgroundColor3 = if cue then Color3.fromRGB(34, 197, 94) else C.accent
		else
			timingPip.Visible = false
		end
	end)
	hud.Destroying:Connect(function()
		gc:Disconnect()
	end)

	return root, corner, fit, right
end

local function build(): ((view: any) -> ())
	local _, corner, fit, right = scaffold()
	local left = corner({ Size = UDim2.fromOffset(260, 100) })

	-- scoreboard, top left: a small TV box, two rows of serve dot / name / games / score
	local score = card(left, { Position = UDim2.fromOffset(8, 6), Size = UDim2.fromOffset(232, 52) })
	local function row(y: number, name: string)
		local dot = make("Frame", { BackgroundColor3 = C.accent, Size = UDim2.fromOffset(8, 8), Position = UDim2.fromOffset(8, y + 9), Visible = false }, score)
		make("UICorner", { CornerRadius = UDim.new(1, 0) }, dot)
		text(score, { Position = UDim2.fromOffset(22, y), Size = UDim2.fromOffset(92, 26), Text = name, Font = Enum.Font.GothamBold, TextSize = 14 })
		local g = text(score, {
			Position = UDim2.fromOffset(114, y), Size = UDim2.fromOffset(24, 26), Font = Enum.Font.GothamMedium, TextSize = 14, TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		local sc = text(score, {
			Position = UDim2.fromOffset(142, y), Size = UDim2.fromOffset(40, 26), Font = Enum.Font.GothamBold, TextSize = 22, TextXAlignment = Enum.TextXAlignment.Right,
		})
		local var = text(score, {
			Position = UDim2.fromOffset(186, y), Size = UDim2.fromOffset(42, 26), TextSize = 11, TextColor3 = C.muted, TextXAlignment = Enum.TextXAlignment.Center,
		})
		return dot, g, sc, var
	end
	local dotYou, gamesYou, yourScore, varYou = row(0, player.DisplayName)
	local dotOpp, gamesOpp, oppScore, varOpp = row(26, "Bot")
	make("Frame", { BackgroundColor3 = C.line, BorderSizePixel = 0, Position = UDim2.fromOffset(6, 26), Size = UDim2.new(1, -12, 0, 1) }, score)
	-- point / serve message and gear, small, under the scoreboard
	local message = text(left, { Position = UDim2.fromOffset(10, 62), Size = UDim2.fromOffset(240, 16), Font = Enum.Font.GothamMedium, TextSize = 13 })
	message.TextStrokeTransparency = 0.5
	local gear = text(left, { Position = UDim2.fromOffset(10, 80), Size = UDim2.fromOffset(240, 14), TextSize = 11, TextColor3 = C.muted })
	gear.TextStrokeTransparency = 0.6

	-- buttons, top right, side by side above the stamina card (the shop's coin card is hidden during a match)
	local toast = text(right, {
		Position = UDim2.fromOffset(0, BUTTON_H + 42), Size = UDim2.new(1, 0, 0, 26), TextSize = 12, TextColor3 = C.muted,
		TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Right, TextYAlignment = Enum.TextYAlignment.Top, TextTruncate = Enum.TextTruncate.None,
	})
	toast.TextStrokeTransparency = 0.5
	local function say(msg: string)
		toast.Text = msg
		task.delay(3, function()
			if toast.Parent ~= nil and toast.Text == msg then
				toast.Text = ""
			end
		end)
	end
	local function ask(kind: string): boolean
		return request(kind, say)
	end

	local canShuttle = false
	local newShuttle = button(right, "New shuttle", { Position = UDim2.fromOffset(0, 0), Size = UDim2.fromOffset(104, BUTTON_H), TextSize = 13 }, function()
		if canShuttle then
			if ask("newShuttle") then
				say("New shuttle on the next serve")
			end
		else
			say("Between points only")
		end
	end)
	local armed = 0
	local leave
	leave = button(right, "Leave", { Position = UDim2.fromOffset(110, 0), Size = UDim2.fromOffset(80, BUTTON_H), TextSize = 13 }, function()
		if armed > 0 and os.clock() < armed then
			armed = 0
			leave.Text = "Leave"
			ask("leave") -- the server ends the match and sends MatchEnded
			return
		end
		armed = os.clock() + 3
		leave.Text = "Sure?"
		leave.TextColor3 = C.bad
		task.delay(3, function()
			if leave.Parent ~= nil and armed > 0 and os.clock() >= armed then
				armed = 0
				leave.Text = "Leave"
				leave.TextColor3 = C.text
			end
		end)
	end)
	-- bottom centre: the Challenge button, the umpire's subtitle, the desktop hint
	local bottom = corner({ AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -8), Size = UDim2.fromOffset(560, 124) })
	local offered, offerToken, challengesLeft = false, 0, 0
	local challengeBtn: any
	local function challenge()
		if challengeBtn.Visible and ask("challenge") then
			challengeBtn.Visible = false
		end
	end
	challengeBtn = button(bottom, "Challenge", {
		AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, 0), Size = UDim2.fromOffset(200, BUTTON_H), TextSize = 16,
		BackgroundColor3 = C.accent, TextColor3 = C.onAccent, Visible = false,
	}, challenge)
	local subtitle = text(bottom, {
		Position = UDim2.fromOffset(0, 50), Size = UDim2.new(1, 0, 0, 44), TextSize = 16, Font = Enum.Font.GothamMedium, TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Top, TextTruncate = Enum.TextTruncate.None,
		TextStrokeTransparency = 0.4,
	})
	local captionToken = 0
	local function showCaption(msg: string)
		captionToken += 1
		local mine = captionToken
		subtitle.Text, subtitle.TextTransparency, subtitle.TextStrokeTransparency = msg, 0, 0.4
		task.delay(CAPTION_SECONDS, function()
			if captionToken == mine and subtitle.Parent ~= nil then
				TweenService:Create(subtitle, TweenInfo.new(0.4), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
			end
		end)
	end
	local keyConn = UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not processed and input.KeyCode == CHALLENGE_KEY then
			challenge()
		end
	end)
	hud.Destroying:Connect(function()
		keyConn:Disconnect()
	end)
	if UserInputService.KeyboardEnabled and not UserInputService.TouchEnabled then
		text(bottom, {
			AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, 0), Size = UDim2.fromOffset(560, 16), TextSize = 12,
			TextColor3 = C.muted, TextXAlignment = Enum.TextXAlignment.Center,
			Text = "WASD: Move | LMB: Attack | RMB: Soft | Shift: Lift | Space: Jump | C: Dive | F: 1st-person | Wheel: Zoom | V: VAR",
		})
	end

	fit() -- every corner container exists now
	return function(view: any)
		local side: string = view.you.side
		local other = if side == "near" then "far" else "near"
		local sc, gm = view.score, view.games
		yourScore.Text, oppScore.Text = tostring(sc[side]), tostring(sc[other])
		gamesYou.Text, gamesOpp.Text = tostring(gm[side]), tostring(gm[other])
		dotYou.Visible = view.server == side
		dotOpp.Visible = view.server == other
		local ch = view.challenges
		if type(ch) == "table" then
			varYou.Text, varOpp.Text = `VAR {ch[side]}`, `VAR {ch[other]}`
			challengesLeft = ch[side]
		end
		if type(view.caption) == "string" then
			showCaption(view.caption)
		end
		local call = view.call
		if type(call) == "table" and call.challengeable == true and view.phase == "point" then
			challengeBtn.Text = `Challenge ({challengesLeft})`
			if not offered then
				offered, challengeBtn.Visible = true, true
				offerToken += 1
				local mine = offerToken
				task.delay(CHALLENGE_SECONDS - 0.3, function() -- a little early: the server's window must not be over when it is tapped
					if offerToken == mine and challengeBtn.Parent ~= nil then
						challengeBtn.Visible = false
					end
				end)
			end
		else
			offered, challengeBtn.Visible = false, false
			offerToken += 1
		end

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
		local racketText: string
		local low = view.shuttle <= 25
		if r == nil then
			racketText = "Club loaner"
		elseif r.broken then
			racketText, low = `{r.name}: strings broken`, true
		else
			local pct = math.floor(r.condition + 0.5)
			racketText, low = `{r.name} {pct}%`, low or pct <= 25
		end
		gear.Text = `{racketText} | spares {view.spares} | shuttle {math.floor(view.shuttle + 0.5)}%`
		gear.TextColor3 = if low then C.bad else C.muted

		canShuttle = view.phase == "serve" or view.phase == "point"
		newShuttle.BackgroundColor3 = if canShuttle then C.card else C.disabled
		newShuttle.TextColor3 = if canShuttle then C.text else C.muted
	end
end

-- ---------- the practice HUD: the drill, the coach's tip, successes, feedback, Skip and Leave ----------
local practiceMode = false

local function buildPractice(): ((view: any) -> ())
	local root, corner, fit, right = scaffold()
	local left = corner({ Size = UDim2.fromOffset(340, 10) })
	local panel = card(left, { Position = UDim2.fromOffset(8, 6), Size = UDim2.fromOffset(324, 0), AutomaticSize = Enum.AutomaticSize.Y })
	make("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, panel)
	make("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, panel)
	local order = 0
	local function line(props: { [string]: any }): any
		order += 1
		props.LayoutOrder, props.Size, props.AutomaticSize = order, UDim2.new(1, 0, 0, 0), Enum.AutomaticSize.Y
		props.TextWrapped, props.TextTruncate = true, Enum.TextTruncate.None
		return text(panel, props)
	end
	local head = line({ Font = Enum.Font.GothamBold, TextSize = 15, TextColor3 = C.accent })
	local instruction = line({ TextSize = 14 })
	local hint = line({ TextSize = 13, TextColor3 = C.accent })
	local tip = line({ TextSize = 12, TextColor3 = C.muted })
	local progress = line({ Font = Enum.Font.GothamBold, TextSize = 14 })
	local feedback = line({ Font = Enum.Font.GothamMedium, TextSize = 14, TextColor3 = C.accent })

	local toast = text(right, {
		Position = UDim2.fromOffset(0, BUTTON_H + 42), Size = UDim2.new(1, 0, 0, 26), TextSize = 12, TextColor3 = C.muted,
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
	local skip = button(right, "Skip drill", { Position = UDim2.fromOffset(0, 0), Size = UDim2.fromOffset(104, BUTTON_H), TextSize = 13 }, function()
		request("skip", say)
	end)
	button(right, "Leave", { Position = UDim2.fromOffset(110, 0), Size = UDim2.fromOffset(80, BUTTON_H), TextSize = 13 }, function()
		request("leave", say) -- nothing is lost by leaving practice, so no "Sure?"
	end)

	-- the end card, centred, over the court
	local done = card(root, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(280, 150), Visible = false })
	done.BackgroundTransparency = 0
	make("UIPadding", { PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14), PaddingTop = UDim.new(0, 12), PaddingBottom = UDim.new(0, 14) }, done)
	text(done, { Size = UDim2.new(1, 0, 0, 36), Text = "Practice complete", Font = Enum.Font.GothamBold, TextSize = 24, TextColor3 = C.accent, TextXAlignment = Enum.TextXAlignment.Center })
	text(done, { Position = UDim2.fromOffset(0, 42), Size = UDim2.new(1, 0, 0, 20), Text = "All drills done. Nice work!", TextSize = 14, TextXAlignment = Enum.TextXAlignment.Center })
	button(done, "Leave the court", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), BackgroundColor3 = C.accent, TextColor3 = C.onAccent }, function()
		request("leave", say)
	end)
	if UserInputService.KeyboardEnabled and not UserInputService.TouchEnabled then
		text(root, {
			AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -8), Size = UDim2.fromOffset(560, 16), TextSize = 12,
			TextColor3 = C.muted, TextXAlignment = Enum.TextXAlignment.Center,
			Text = "WASD: Move | LMB: Attack | RMB: Soft | Shift: Lift | Space: Jump | C: Dive | F: 1st-person | Wheel: Zoom",
		})
	end

	fit()
	return function(view: any)
		local d = view.drill
		if type(d) ~= "table" then
			return
		end
		head.Text = `Drill {d.index}/{d.total} - {d.title}`
		instruction.Text = d.instruction
		hint.Text, hint.Visible = d.hint or "", d.hint ~= nil
		tip.Text = `Coach: {d.tip}`
		progress.Text = `Successes {d.successes}/{d.needed}`
		feedback.Text, feedback.Visible = d.message or "", d.message ~= nil
		done.Visible = d.done == true
		skip.BackgroundColor3 = if d.done then C.disabled else C.card
		skip.TextColor3 = if d.done then C.muted else C.text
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
		practiceMode = view.mode == "practice"
		render = if practiceMode then buildPractice() else build()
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
	if practiceMode then
		practiceMode = false -- practice has no result card
		return
	end
	if result.card == false then
		return -- the career card shows this result
	end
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
