--!strict
-- Match controls. While the server says we are in a match (MatchState) this reads keyboard, mouse, gamepad and the
-- on-screen touch controls, builds an Intent every INPUT_HZ and sends it over MatchInput; MatchEnded switches it off.
-- Desktop: WASD/arrows move, LMB click = basic swing on the aimed side (hold = smash), RMB drop, Shift clear, Alt net,
-- Space jump, C dive, M aim mode, hold Ctrl to free the mouse for the HUD buttons. The racket follows the aim ray MatchCamera publishes
-- (ControlState): 'shoulder' = the mouse turns the view and the racket follows the screen centre (mouse locked),
-- 'cursor' = a free mouse and the racket follows the cursor. Touch: left thumbstick, right buttons.
-- Gamepad: left stick move, right stick turns the view (shoulder) or places the racket (cursor), R2 smash, L2 drop,
-- R1 clear, X net, A jump, B dive, L1/Y basic swings.
-- Movement is relative to the camera, resolved to court axes (near side looks toward -z, far side toward +z).
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local InputMap = require(Shared:WaitForChild("InputMap")) :: any
local Protocol = require(Shared:WaitForChild("MatchProtocol")) :: any
local Assist = require(Shared:WaitForChild("Assist")) :: any
local Sim = require(Shared:WaitForChild("Sim")) :: any
local Snapshot = require(Shared:WaitForChild("Snapshot")) :: any
local Tuning = require(Shared:WaitForChild("Tuning")) :: any
local Venue = require(Shared:WaitForChild("Venue")) :: any
local ControlState = require(script.Parent:WaitForChild("ControlState")) :: any
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local inputRemote = remotes:WaitForChild(Protocol.REMOTES.input) :: UnreliableRemoteEvent
local stateRemote = remotes:WaitForChild(Protocol.REMOTES.state) :: RemoteEvent
local endedRemote = remotes:WaitForChild(Protocol.REMOTES.ended) :: RemoteEvent

local ACCENT = Color3.fromRGB(255, 176, 46)
local PANEL = Color3.fromRGB(24, 28, 37)
local LINE = Color3.fromRGB(56, 63, 81)
local TEXT = Color3.fromRGB(236, 240, 247)
local DEADZONE = 0.15
local STICK_RADIUS = 45
local FREE_MOUSE_KEY = Enum.KeyCode.LeftControl
local MODE_KEY = Enum.KeyCode.M
local PAD_LOOK = 700 -- right stick, shoulder mode: "pixels" of mouse per second at full tilt
local FOREHAND = Color3.fromRGB(255, 176, 46)
local BACKHAND = Color3.fromRGB(80, 200, 255)

local function make(class: string, props: { [string]: any }, parent: Instance?): any
	local inst: any = Instance.new(class)
	for k, v in props do
		inst[k] = v
	end
	inst.Parent = parent
	return inst
end

-- ---------- touch controls (built once, shown during a match) ----------
local touchGui: any = nil
local stickInput: InputObject? = nil
local stickVec = Vector2.zero -- -1..1, screen y down = backward
local heldTouch: { [string]: InputObject? } = {} -- touch code -> the finger holding it
local keys = InputMap.newKeyState()
local mouse = InputMap.newMouseAccum()

local function isPointer(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1
end

local stickBase: any, stickKnob: any, uiScale: any = nil, nil, nil

local function moveStick(pos: Vector3)
	local c = stickBase.AbsolutePosition + stickBase.AbsoluteSize / 2
	local r = STICK_RADIUS * uiScale.Scale
	local v = (Vector2.new(pos.X, pos.Y) - c) / r
	if v.Magnitude > 1 then
		v = v.Unit
	end
	stickVec = if v.Magnitude < DEADZONE then Vector2.zero else v
	stickKnob.Position = UDim2.new(0.5, v.X * STICK_RADIUS, 0.5, v.Y * STICK_RADIUS)
end

-- the touch half of the InputChanged / InputEnded handlers, connected only while a match runs
local function touchChanged(input: InputObject)
	if input == stickInput then
		moveStick(input.Position)
	end
end

local function touchEnded(input: InputObject)
	if input == stickInput then
		stickInput = nil
		stickVec = Vector2.zero
		stickKnob.Position = UDim2.fromScale(0.5, 0.5)
	end
	for code, finger in heldTouch do
		if finger == input then
			heldTouch[code] = nil
			InputMap.release(keys, code)
		end
	end
end

local function buildTouch()
	if touchGui ~= nil then
		touchGui.Enabled = true
		return
	end
	touchGui = make("ScreenGui", { Name = "MatchTouchGui", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 5 }, player:WaitForChild("PlayerGui"))
	local scale = make("UIScale", {}, nil) -- one UIScale per control group, all kept equal
	local scale2 = make("UIScale", {}, nil)
	local function rescale()
		local s = touchGui.AbsoluteSize
		local k = math.clamp(math.min(s.X / 720, s.Y / 360), 1, 1.6) -- every button stays >= 44 px
		scale.Scale, scale2.Scale = k, k
	end
	touchGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(rescale)
	rescale()

	-- thumbstick, bottom left: a fixed base; the finger decides the direction from the base centre
	local base = make("Frame", {
		AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 24, 1, -24), Size = UDim2.fromOffset(150, 150),
		BackgroundColor3 = PANEL, BackgroundTransparency = 0.35,
	}, touchGui)
	scale.Parent = base
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, base)
	make("UIStroke", { Color = LINE, Thickness = 2 }, base)
	local knob = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(60, 60),
		BackgroundColor3 = ACCENT, BackgroundTransparency = 0.2,
	}, base)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, knob)

	stickBase, stickKnob, uiScale = base, knob, scale
	base.InputBegan:Connect(function(input: InputObject)
		if stickInput == nil and isPointer(input) then
			stickInput = input
			moveStick(input.Position)
		end
	end)

	-- shot buttons, bottom right (hold to charge, release to hit)
	local pad = make("Frame", {
		AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -16, 1, -16), Size = UDim2.fromOffset(260, 220), BackgroundTransparency = 1,
	}, touchGui)
	scale2.Parent = pad
	local layout: { { any } } = { -- code, text, x, y, size
		{ "TouchSmash", "Smash", 172, 132, 88 },
		{ "TouchDrop", "Drop", 100, 156, 64 },
		{ "TouchClear", "Clear", 172, 56, 64 },
		{ "TouchNet", "Net", 96, 84, 56 },
		{ "TouchJump", "Jump", 24, 150, 56 },
		{ "TouchDive", "Dive", 100, 12, 56 },
	}
	for _, spec in layout do
		local code: string = spec[1]
		local size: number = spec[5]
		local b = make("TextButton", {
			Text = spec[2], Font = Enum.Font.GothamBold, TextSize = if size > 70 then 20 else 15, TextColor3 = TEXT, AutoButtonColor = false,
			Position = UDim2.fromOffset(spec[3], spec[4]), Size = UDim2.fromOffset(size, size),
			BackgroundColor3 = if code == "TouchSmash" then Color3.fromRGB(176, 108, 18) else PANEL, BackgroundTransparency = 0.2,
		}, pad)
		make("UICorner", { CornerRadius = UDim.new(1, 0) }, b)
		make("UIStroke", { Color = ACCENT, Thickness = 2 }, b)
		b.InputBegan:Connect(function(input: InputObject)
			if heldTouch[code] == nil and isPointer(input) then
				heldTouch[code] = input
				InputMap.press(keys, code)
			end
		end)
	end
end

-- ---------- match mode ----------
local conns: { RBXScriptConnection } = {}
local active = false
local matchId = ""
local endedId = "" -- a late MatchState of a match that already ended must not restart it
local side = "near"
local serving = false
local seq = 0
local acc = 0
local freeMouse = false
local padMove = Vector2.zero
local padRacket = Vector2.zero
local padRacketWas = false
local controlsApi: any = nil
local stats: any = nil -- MatchView.you.stats: your body, for aiming
local courtId = 0
local prevAim: { x: number, y: number }? = nil
local prevShuttle: Vector3? = nil
local marker: Part? = nil -- the racket head you aim, drawn on this client only

-- The shuttle part of this match's court (CourtView tags it with its court id), in sim metres.
local function shuttleSim(): Vector3?
	local c = Venue.court(courtId)
	if c == nil then
		return nil
	end
	for _, part in CollectionService:GetTagged(Snapshot.TAG_SHUTTLE) do
		if part:IsA("BasePart") and part:GetAttribute("Court") == courtId then
			local p = part.Position
			return Vector3.new((p.X - c.x) / Venue.SCALE, p.Y / Venue.SCALE, (p.Z - c.z) / Venue.SCALE)
		end
	end
	return nil
end

local function showMarker(head: any, forehand: boolean)
	local c = Venue.court(courtId)
	if c == nil then
		return
	end
	if marker == nil then
		local m = Instance.new("Part")
		m.Name = "AimMarker"
		m.Shape = Enum.PartType.Ball
		m.Size = Vector3.new(0.6, 0.6, 0.6)
		m.Material = Enum.Material.Neon
		m.Transparency = 0.35
		m.Anchored, m.CanCollide, m.CanQuery, m.CanTouch, m.CastShadow = true, false, false, false, false
		m.Parent = workspace.CurrentCamera
		marker = m
	end
	local m = marker :: Part
	m.Color = if forehand then FOREHAND else BACKHAND
	m.Position = Vector3.new(c.x + head.x * Venue.SCALE, head.y * Venue.SCALE, c.z + head.z * Venue.SCALE)
end

local function hideMarker()
	if marker ~= nil then
		marker:Destroy()
		marker = nil
	end
end

-- The racket input that puts the head on the aim ray (both mouse modes); nil when there is nothing to aim with.
local function aimRacket(step: number): { x: number, y: number }?
	local o, d, f = ControlState.aimOrigin, ControlState.aimDir, ControlState.feet
	if o == nil or d == nil or f == nil or type(stats) ~= "table" then
		return nil
	end
	local me = { pos = { x = f.X, y = f.Y, z = f.Z }, side = side, stats = stats }
	local ok, aim = pcall(Assist.racketFromAim, me, { x = o.X, y = o.Y, z = o.Z }, { x = d.X, y = d.Y, z = d.Z })
	if not ok then
		return nil
	end
	-- the crosshair turns green when an incoming shuttle is within the hit radius of the head (Assist.aimView)
	local head = Sim.racketHeadFor(me, aim.x, aim.y, false, false)
	local sh = shuttleSim()
	local on = false
	if sh ~= nil and prevShuttle ~= nil and step > 0 then
		local sgn = if side == "near" then 1 else -1
		local incoming = sgn * (sh.Z - prevShuttle.Z) / step > 0
		on = incoming and (Vector3.new(head.x, head.y, head.z) - sh).Magnitude <= Tuning.HIT_RADIUS_BASE
	end
	prevShuttle = sh
	ControlState.onTarget = on
	local sgnSide = if side == "near" then 1 else -1
	showMarker(head, sgnSide * (head.x - f.X) >= 0)
	return aim
end

local function setDefaultControls(on: boolean)
	-- some places run without the default PlayerModule: never block the match on it (the avatar is anchored anyway)
	local found = player:WaitForChild("PlayerScripts"):FindFirstChild("PlayerModule")
	if controlsApi == nil and found == nil then
		return
	end
	local ok, err = pcall(function()
		if controlsApi == nil then
			controlsApi = (require(found :: ModuleScript) :: any):GetControls()
		end
		if on then
			controlsApi:Enable()
		else
			controlsApi:Disable()
		end
	end)
	if not ok then
		warn("MatchInput: default controls:", err)
	end
end

local function codeOf(input: InputObject): string?
	local t = input.UserInputType
	if t == Enum.UserInputType.MouseButton1 then
		return InputMap.LMB
	elseif t == Enum.UserInputType.MouseButton2 then
		return InputMap.RMB
	elseif t == Enum.UserInputType.Keyboard or t == Enum.UserInputType.Gamepad1 then
		return input.KeyCode.Name
	end
	return nil
end

local function frame(dt: number)
	acc += dt
	if acc < 1 / Protocol.INPUT_HZ then
		return
	end
	local step = acc
	acc = 0
	local aiming = ControlState.aims()
	local shoulder = aiming and ControlState.mode == "shoulder"
	local look = if shoulder then ControlState.look else nil
	local padPlaces = false
	if shoulder then
		if padRacket.Magnitude > 0 then -- right stick turns the view like the mouse
			InputMap.stepLook(look, padRacket.X * PAD_LOOK * step, -padRacket.Y * PAD_LOOK * step, InputMap.LOOK_SENS)
		end
	elseif padRacketWas or padRacket.Magnitude > 0 then -- right stick places the racket directly
		mouse.x, mouse.y = padRacket.X, padRacket.Y
		padRacketWas = padRacket.Magnitude > 0
		padPlaces = true
	end
	if aiming and not shoulder then
		mouse.dx, mouse.dy = 0, 0 -- cursor mode: the cursor itself aims
	end
	-- a gamepad basic swing names its side (L1/Y); a short click takes it from the aim below
	local padBasic = false
	for _, c in InputMap.DEFAULT_KEYS.backhand do
		padBasic = padBasic or keys.pressed[c] == true
	end
	for _, c in InputMap.DEFAULT_KEYS.forehand do
		padBasic = padBasic or keys.pressed[c] == true
	end
	local intent = InputMap.buildIntent(keys, mouse, step, serving, nil, look)
	local mv = intent.move
	if mv.x == 0 and mv.z == 0 then
		local analog = if padMove.Magnitude > 0 then padMove else stickVec
		mv = { x = analog.X, z = analog.Y }
		if look then
			mv = InputMap.moveRelativeToYaw(mv, look.yaw)
		end
	end
	intent.move = InputMap.moveRelativeToYaw(mv, if side == "far" then math.pi else 0)
	local aim = if aiming and not padPlaces then aimRacket(step) else nil
	if aim ~= nil then
		local prev = prevAim or aim
		intent.racket = { x = aim.x, y = aim.y }
		intent.racketVel = if step > 0 then { x = (aim.x - prev.x) / step, y = (aim.y - prev.y) / step } else { x = 0, y = 0 }
		prevAim = aim
		if intent.basicSwing ~= nil and not padBasic then
			intent.basicSwing = if aim.x >= 0 then "forehand" else "backhand" -- right of the body = forehand
		end
	else
		prevAim, ControlState.onTarget = nil, false
		hideMarker()
	end
	-- what the HUD's power bar shows: the shot held and its charge, then the swing that started
	local body = { staminaNow = ControlState.stamina, fatigue = ControlState.fatigue }
	local level = Sim.chargeLevel(body, intent.chargeTime)
	ControlState.cap = Sim.chargeLevel(body, math.huge)
	ControlState.shot = intent.charging
	ControlState.charge = if intent.charging then level else 0
	ControlState.tapping = intent.charging == "smash" and not serving and intent.chargeTime < InputMap.BASIC_TAP
	local started = intent.release or (if intent.basicSwing then "basic_" .. intent.basicSwing else nil) or (if intent.netShot then "net" else nil)
	if started ~= nil then
		ControlState.last = { shot = started, level = if intent.release then level else 0, at = os.clock() }
	end
	seq += 1
	inputRemote:FireServer(seq, intent)
	if aiming then
		local lock = shoulder and not freeMouse
		UserInputService.MouseBehavior = if lock then Enum.MouseBehavior.LockCenter else Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = not lock -- the crosshair replaces it
	end
end

local hudGui: any = nil

local function stop()
	if not active then
		return
	end
	active = false
	for _, c in conns do
		c:Disconnect()
	end
	table.clear(conns)
	InputMap.clear(keys)
	table.clear(heldTouch)
	stickInput, stickVec, padMove, padRacket, padRacketWas = nil, Vector2.zero, Vector2.zero, Vector2.zero, false
	mouse.dx, mouse.dy, mouse.x, mouse.y = 0, 0, 0, 0
	prevAim, prevShuttle, ControlState.onTarget = nil, nil, false
	ControlState.shot, ControlState.charge, ControlState.tapping, ControlState.last = nil, 0, false, nil
	hideMarker()
	UserInputService.MouseIconEnabled = true
	if touchGui ~= nil then
		touchGui.Enabled = false
	end
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	if hudGui ~= nil and hudGui.Parent ~= nil then
		hudGui.Enabled = true
	end
	setDefaultControls(true)
end

local function start()
	active = true
	acc, seq, freeMouse = 0, 0, false
	setDefaultControls(false)
	hudGui = player:WaitForChild("PlayerGui"):FindFirstChild("HudGui") -- the shop HUD's coin and racket card: hidden in a match
	if hudGui ~= nil then
		hudGui.Enabled = false
	end
	if UserInputService.TouchEnabled then
		buildTouch()
	end

	table.insert(conns, UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if input.KeyCode == FREE_MOUSE_KEY then
			freeMouse = true
			return
		end
		if input.KeyCode == MODE_KEY and not processed and ControlState.aims() then
			ControlState.toggle()
			return
		end
		local code = codeOf(input)
		if code ~= nil and not processed and not (freeMouse and input.UserInputType ~= Enum.UserInputType.Keyboard) then
			InputMap.press(keys, code)
		end
	end))
	table.insert(conns, UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.KeyCode == FREE_MOUSE_KEY then
			freeMouse = false
			return
		end
		touchEnded(input)
		local code = codeOf(input)
		if code ~= nil then
			InputMap.release(keys, code) -- always, so nothing sticks
		end
	end))
	table.insert(conns, UserInputService.InputChanged:Connect(function(input: InputObject)
		touchChanged(input)
		if input.UserInputType == Enum.UserInputType.MouseMovement then
			if not freeMouse then
				mouse.dx += input.Delta.X
				mouse.dy += input.Delta.Y
			end
		elseif input.UserInputType == Enum.UserInputType.Gamepad1 then
			local p = Vector2.new(input.Position.X, input.Position.Y)
			if p.Magnitude < 0.2 then
				p = Vector2.zero
			end
			if input.KeyCode == Enum.KeyCode.Thumbstick1 then
				padMove = Vector2.new(p.X, -p.Y)
			elseif input.KeyCode == Enum.KeyCode.Thumbstick2 then
				padRacket = p -- up = overhead, right = forehand
			end
		end
	end))
	table.insert(conns, RunService.Heartbeat:Connect(frame))
end

-- The first MatchState of a match starts it; later ones only refresh what the intent depends on.
stateRemote.OnClientEvent:Connect(function(view: any)
	if type(view) ~= "table" or type(view.you) ~= "table" or view.matchId == endedId then
		return
	end
	if view.matchId ~= matchId then
		stop()
		matchId = view.matchId
	end
	side = view.you.side
	stats = view.you.stats
	courtId = if type(view.court) == "number" then view.court else 0
	serving = view.phase == "serve" and view.server == view.you.side
	if not active then
		start()
	end
end)

endedRemote.OnClientEvent:Connect(function(result: any)
	endedId = if type(result) == "table" then result.matchId else matchId
	matchId = ""
	stop()
end)
