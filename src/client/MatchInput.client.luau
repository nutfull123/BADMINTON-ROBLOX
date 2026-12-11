--!strict
-- Unified match controls (Spec §§2, 13): Touch (mobile-first, slide-to-switch), PC (mouse never locked), and Gamepad.
-- Sends compact ControlInput packets over MatchInput at INPUT_HZ while a match or practice session is running.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local InputMap = require(Shared:WaitForChild("InputMap")) :: any
local Protocol = require(Shared:WaitForChild("MatchProtocol")) :: any
local ShotControl = require(Shared:WaitForChild("ShotControl")) :: any
local Sim = require(Shared:WaitForChild("Sim")) :: any
local ControlState = require(script.Parent:WaitForChild("ControlState")) :: any
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local inputRemote = remotes:WaitForChild(Protocol.REMOTES.input) :: UnreliableRemoteEvent
local stateRemote = remotes:WaitForChild(Protocol.REMOTES.state) :: RemoteEvent
local endedRemote = remotes:WaitForChild(Protocol.REMOTES.ended) :: RemoteEvent

local ACCENT = Color3.fromRGB(255, 176, 46)
local ACTIVE_TINT = Color3.fromRGB(176, 108, 18)
local PANEL = Color3.fromRGB(24, 28, 37)
local LINE = Color3.fromRGB(56, 63, 81)
local TEXT = Color3.fromRGB(236, 240, 247)
local DEADZONE = 0.15
local STICK_RADIUS = 42
local FIRST_PERSON_KEY = Enum.KeyCode.F
local ZOOM_STEP = 0.14

local function make(class: string, props: { [string]: any }, parent: Instance?): any
	local inst: any = Instance.new(class)
	for k, v in props do
		inst[k] = v
	end
	inst.Parent = parent
	return inst
end

-- ---------- touch controls (built once, shown during a match; all buttons >= 44 px) ----------
type ShotBtnEntry = { code: string, button: TextButton, stroke: UIStroke, isPrimary: boolean }
local touchGui: any = nil
local stickInput: InputObject? = nil
local stickVec = Vector2.zero -- -1..1, screen y down = backward
local activeShotTouch: InputObject? = nil
local activeShotCode: string? = nil
local heldNonShot: { [string]: InputObject? } = {}
local shotEntries: { ShotBtnEntry } = {}
local keys = InputMap.newKeyState()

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

local function refreshTouchVisuals()
	for _, entry in shotEntries do
		local selected = entry.code == activeShotCode
		entry.button.BackgroundColor3 = if selected
			then ACCENT
			elseif entry.isPrimary then ACTIVE_TINT
			else PANEL
		entry.button.TextColor3 = if selected then Color3.fromRGB(24, 18, 4) else TEXT
		entry.stroke.Thickness = if selected then 3 else 2
	end
end

local function hitShotButton(pos: Vector3): string?
	local px, py = pos.X, pos.Y
	for _, entry in shotEntries do
		local ap = entry.button.AbsolutePosition
		local as = entry.button.AbsoluteSize
		if px >= ap.X and px <= ap.X + as.X and py >= ap.Y and py <= ap.Y + as.Y then
			return entry.code
		end
	end
	return nil
end

local function touchChanged(input: InputObject)
	if input == stickInput then
		moveStick(input.Position)
		return
	end
	if input == activeShotTouch and activeShotCode ~= nil then
		local hovered = hitShotButton(input.Position)
		if hovered ~= nil and hovered ~= activeShotCode then
			InputMap.switchTouch(keys, activeShotCode, hovered)
			activeShotCode = hovered
			refreshTouchVisuals()
		end
	end
end

local function touchEnded(input: InputObject)
	if input == stickInput then
		stickInput = nil
		stickVec = Vector2.zero
		stickKnob.Position = UDim2.fromScale(0.5, 0.5)
	end
	if input == activeShotTouch and activeShotCode ~= nil then
		InputMap.release(keys, activeShotCode)
		activeShotTouch = nil
		activeShotCode = nil
		refreshTouchVisuals()
	end
	for code, finger in heldNonShot do
		if finger == input then
			heldNonShot[code] = nil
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
	local scale = make("UIScale", {}, nil)
	local scale2 = make("UIScale", {}, nil)
	local function rescale()
		local s = touchGui.AbsoluteSize
		-- Stay >= 0.90 so every >= 54 px control button exceeds 48 px (> 44 px minimum) even on 320 px height phones.
		local k = math.clamp(math.min(s.X / 720, s.Y / 360), 0.9, 1.4)
		scale.Scale, scale2.Scale = k, k
	end
	touchGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(rescale)
	rescale()

	-- Left thumbstick: court-relative movement + left/right shot placement tilt.
	local base = make("Frame", {
		AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 16, 1, -16), Size = UDim2.fromOffset(132, 132),
		BackgroundColor3 = PANEL, BackgroundTransparency = 0.35,
	}, touchGui)
	scale.Parent = base
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, base)
	make("UIStroke", { Color = LINE, Thickness = 2 }, base)
	local knob = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(54, 54),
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

	-- Right cluster: Attack (big), Soft, Lift (arranged in an arc for slide-to-switch), plus Jump and Dive.
	local pad = make("Frame", {
		AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -12, 1, -12), Size = UDim2.fromOffset(210, 186), BackgroundTransparency = 1,
	}, touchGui)
	scale2.Parent = pad
	local layout: { { any } } = { -- code, label, x, y, size, isShotButton
		{ "TouchAttack", "Attack", 124, 98, 80, true },
		{ "TouchSoft", "Soft", 54, 118, 60, true },
		{ "TouchLift", "Lift", 134, 28, 60, true },
		{ "TouchJump", "Jump", 0, 56, 54, false },
		{ "TouchDive", "Dive", 66, 0, 54, false },
	}
	for _, spec in layout do
		local code: string = spec[1]
		local size: number = spec[5]
		local isShot: boolean = spec[6]
		local primary = code == "TouchAttack"
		local b = make("TextButton", {
			Name = code, Text = spec[2], Font = Enum.Font.GothamBold, TextSize = if primary then 17 else 14,
			TextColor3 = TEXT, AutoButtonColor = false,
			Position = UDim2.fromOffset(spec[3], spec[4]), Size = UDim2.fromOffset(size, size),
			BackgroundColor3 = if primary then ACTIVE_TINT else PANEL, BackgroundTransparency = 0.18,
		}, pad) :: TextButton
		make("UICorner", { CornerRadius = UDim.new(1, 0) }, b)
		local st = make("UIStroke", { Color = ACCENT, Thickness = 2 }, b) :: UIStroke
		if isShot then
			table.insert(shotEntries, { code = code, button = b, stroke = st, isPrimary = primary })
			b.InputBegan:Connect(function(input: InputObject)
				if activeShotTouch == nil and isPointer(input) then
					activeShotTouch = input
					activeShotCode = code
					InputMap.press(keys, code)
					refreshTouchVisuals()
				end
			end)
		else
			b.InputBegan:Connect(function(input: InputObject)
				if heldNonShot[code] == nil and isPointer(input) then
					heldNonShot[code] = input
					InputMap.press(keys, code)
				end
			end)
		end
	end
end

-- ---------- match mode ----------
local conns: { RBXScriptConnection } = {}
local active = false
local matchId = ""
local endedId = ""
local side: "near" | "far" = "near"
local serving = false
local seq = 0
local acc = 0
local padMove = Vector2.zero
local controlsApi: any = nil
local stats: any = nil
local previewArmed = ShotControl.newArmed()
local previewPrevHeld: string? = nil -- the held button of the last packet, as the server queue keeps it
local prevLocalSwingSeq = ControlState.localSwingSeq
local prevPinchScale = 1

local function setDefaultControls(on: boolean)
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

local function updatePreview(pkt: any, now: number)
	if ControlState.localSwingSeq ~= prevLocalSwingSeq then
		prevLocalSwingSeq = ControlState.localSwingSeq
		if previewArmed.button ~= nil then
			local hold = ShotControl.holdSeconds(previewArmed, now)
			local body = { staminaNow = ControlState.stamina, fatigue = ControlState.fatigue }
			local level = Sim.chargeLevel(body, hold)
			ControlState.last = {
				label = ControlState.resolvedLabel or previewArmed.button,
				level = level,
				noCharge = not ShotControl.isPowerShot(ControlState.resolvedShot),
				grade = if ControlState.last then ControlState.last.grade else nil,
				at = now,
			}
			ShotControl.clearArmed(previewArmed, false)
		end
	end
	if pkt.pressed ~= nil then
		ShotControl.press(previewArmed, pkt.pressed, now)
		if pkt.released and pkt.held == nil then
			ShotControl.release(previewArmed, now)
		end
	elseif pkt.held ~= nil and pkt.held ~= previewPrevHeld then -- as the server: a button still held after its shot stays unarmed
		ShotControl.press(previewArmed, pkt.held, now)
	elseif pkt.released then
		ShotControl.release(previewArmed, now)
	end
	previewPrevHeld = pkt.held

	local body = { staminaNow = ControlState.stamina, fatigue = ControlState.fatigue }
	local cap = Sim.chargeLevel(body, math.huge)
	ControlState.cap = cap
	local btn = previewArmed.button
	ControlState.armedButton = btn
	ControlState.armedSince = if btn ~= nil and previewArmed.releasedAt == nil then previewArmed.pressedAt else nil
	if btn ~= nil and type(stats) == "table" then
		local hold = ShotControl.holdSeconds(previewArmed, now)
		local charge = Sim.chargeLevel(body, hold)
		local pPos = ControlState.playerPos or { x = 0, y = 0, z = if side == "near" then 3.5 else -3.5 }
		local rHead = ControlState.racketHead or { x = pPos.x, y = 1.4, z = pPos.z - (if side == "near" then 0.5 else -0.5) }
		local me = { side = side, slot = 1, stats = stats, pos = pPos, racketHead = rHead }
		local res = ShotControl.resolveShot(btn, me, ControlState.interceptPos, serving, ControlState.wasSmash)
		local airborne = pPos.y > 0.05
		ControlState.resolvedShot = res.shot
		ControlState.resolvedLabel = ShotControl.shotLabel(res.shot, airborne)
		ControlState.charge = charge
		ControlState.locked = previewArmed.releasedAt ~= nil
		if pkt.released then
			ControlState.last = {
				label = ControlState.resolvedLabel :: string,
				level = charge,
				noCharge = not ShotControl.isPowerShot(res.shot),
				grade = nil,
				at = now,
			}
		end
	else
		ControlState.resolvedShot = nil
		ControlState.resolvedLabel = nil
		ControlState.charge = 0
		ControlState.locked = false
	end
end

local function frame(dt: number)
	acc += dt
	if acc < 1 / Protocol.INPUT_HZ then
		return
	end
	local step = acc
	acc = 0
	local analogVec = if padMove.Magnitude > 0 then padMove else stickVec
	local pkt = InputMap.stepInput(keys, step, side, { x = analogVec.X, z = analogVec.Y })
	updatePreview(pkt, os.clock())
	seq += 1
	inputRemote:FireServer(seq, pkt)
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	UserInputService.MouseIconEnabled = true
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
	table.clear(heldNonShot)
	stickInput, stickVec, padMove = nil, Vector2.zero, Vector2.zero
	activeShotTouch, activeShotCode = nil, nil
	refreshTouchVisuals()
	ShotControl.clearArmed(previewArmed, false)
	previewPrevHeld = nil
	ControlState.resetMatch()
	UserInputService.MouseIconEnabled = true
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	if touchGui ~= nil then
		touchGui.Enabled = false
	end
	if hudGui ~= nil and hudGui.Parent ~= nil then
		hudGui.Enabled = true
	end
	setDefaultControls(true)
end

local function start()
	active = true
	acc, seq = 0, 0
	setDefaultControls(false)
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	UserInputService.MouseIconEnabled = true
	hudGui = player:WaitForChild("PlayerGui"):FindFirstChild("HudGui")
	if hudGui ~= nil then
		hudGui.Enabled = false
	end
	if UserInputService.TouchEnabled then
		buildTouch()
	end

	table.insert(conns, UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed then
			return
		end
		if input.KeyCode == FIRST_PERSON_KEY then
			ControlState.toggleFirstPerson()
			return
		elseif input.KeyCode == Enum.KeyCode.DPadUp then
			ControlState.stepZoom(-ZOOM_STEP)
			return
		elseif input.KeyCode == Enum.KeyCode.DPadDown then
			ControlState.stepZoom(ZOOM_STEP)
			return
		end
		local code = codeOf(input)
		if code ~= nil then
			InputMap.press(keys, code)
		end
	end))

	table.insert(conns, UserInputService.InputEnded:Connect(function(input: InputObject)
		touchEnded(input)
		local code = codeOf(input)
		if code ~= nil then
			InputMap.release(keys, code)
		end
	end))

	table.insert(conns, UserInputService.InputChanged:Connect(function(input: InputObject)
		touchChanged(input)
		if input.UserInputType == Enum.UserInputType.MouseWheel then
			ControlState.stepZoom(-input.Position.Z * 0.12)
		elseif input.UserInputType == Enum.UserInputType.Gamepad1 and input.KeyCode == Enum.KeyCode.Thumbstick1 then
			local p = Vector2.new(input.Position.X, input.Position.Y)
			if p.Magnitude < 0.2 then
				p = Vector2.zero
			end
			padMove = Vector2.new(p.X, -p.Y)
		end
	end))

	table.insert(conns, UserInputService.TouchPinch:Connect(function(_touches: { InputObject }, scale: number, _velocity: number, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin then
			prevPinchScale = scale
		else
			local delta = scale - prevPinchScale
			prevPinchScale = scale
			ControlState.stepZoom(-delta * 0.5)
		end
	end))

	table.insert(conns, RunService.Heartbeat:Connect(frame))
end

stateRemote.OnClientEvent:Connect(function(view: any)
	if type(view) ~= "table" or type(view.you) ~= "table" or view.matchId == endedId then
		return
	end
	if view.matchId ~= matchId then
		stop()
		matchId = view.matchId
	end
	side = if view.you.side == "far" then "far" else "near"
	stats = view.you.stats
	local newServing = view.phase == "serve" and view.server == view.you.side
	if view.phase == "point" or view.phase == "ended" or (serving and not newServing) then
		ShotControl.clearArmed(previewArmed, true)
	end
	serving = newServing
	ControlState.courtId = if type(view.court) == "number" then view.court else 0
	ControlState.side = side
	ControlState.stats = stats
	ControlState.serving = serving
	ControlState.sweetSpot = if type(view.you.sweetSpot) == "number" then view.you.sweetSpot else 0
	if not active then
		start()
	end
end)

endedRemote.OnClientEvent:Connect(function(result: any)
	endedId = if type(result) == "table" then result.matchId else matchId
	matchId = ""
	stop()
end)
