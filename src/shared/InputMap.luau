--!strict
-- Pure port of the web's src/input/intent.ts buildIntent: key and mouse state -> Intent. No Roblox globals:
-- key codes are plain strings (Roblox KeyCode names, "Mouse0" = left button, "Mouse2" = right button; the touch
-- buttons feed the same state under the codes "TouchSmash", "TouchDrop", ...).
local Types = require("./Types")

type Intent = Types.Intent
type ShotType = Types.ShotType

local InputMap = {}

InputMap.MOUSE_SENS = 0.004 -- racket units (-1..1) per pixel of mouse movement
-- 'shoulder' mode: the mouse turns the view instead of the racket (the crosshair aims it)
InputMap.LOOK_SENS = 0.0025 -- radians of view turn per pixel of mouse movement
InputMap.YAW_LIMIT = 100 * math.pi / 180 -- +-100 deg from facing the net (yaw > 0 = turned right)
InputMap.PITCH_MIN = -15 * math.pi / 180 -- look slightly down
InputMap.PITCH_MAX = 70 * math.pi / 180 -- look up (up = positive)
export type Look = { yaw: number, pitch: number }

-- A smash button released within this many seconds is a basic swing, on the side the racket is aimed (x >= 0 =
-- forehand), instead of a weak smash. Not while serving.
InputMap.BASIC_TAP = 0.2

InputMap.LMB = "Mouse0"
InputMap.RMB = "Mouse2"

export type Keys = {
	up: { string },
	down: { string },
	left: { string },
	right: { string },
	backhand: { string },
	forehand: { string },
	smash: { string },
	drop: { string },
	clear: { string },
	jump: { string },
	dive: { string },
	net: { string },
}
export type Controls = { mouseSensitivity: number, keys: Keys }

-- Desktop (web defaults with Roblox names), gamepad and the on-screen touch buttons. Frozen: only read it.
InputMap.DEFAULT_KEYS = table.freeze({
	up = table.freeze({ "W", "Up" }),
	down = table.freeze({ "S", "Down" }),
	left = table.freeze({ "A", "Left" }),
	right = table.freeze({ "D", "Right" }),
	backhand = table.freeze({ "ButtonL1" }), -- no keyboard keys: a short smash click is the basic swing (BASIC_TAP)
	forehand = table.freeze({ "ButtonY" }),
	smash = table.freeze({ "Mouse0", "ButtonR2", "TouchSmash" }),
	drop = table.freeze({ "Mouse2", "ButtonL2", "TouchDrop" }),
	clear = table.freeze({ "LeftShift", "ButtonR1", "TouchClear" }),
	jump = table.freeze({ "Space", "ButtonA", "TouchJump" }),
	dive = table.freeze({ "C", "ButtonB", "TouchDive" }),
	net = table.freeze({ "LeftAlt", "RightAlt", "ButtonX", "TouchNet" }),
}) :: Keys

local DEFAULT_CONTROLS: Controls = { mouseSensitivity = 1, keys = InputMap.DEFAULT_KEYS }

-- Per-frame input state. buildIntent consumes it: it advances the hold timers and clears the edge sets and mouse deltas.
export type KeyState = {
	down: { [string]: boolean }, -- codes currently held
	pressed: { [string]: boolean }, -- went down since last frame
	released: { [string]: boolean }, -- went up since last frame
	held: { [string]: number }, -- seconds each code has been held
}
export type MouseAccum = { dx: number, dy: number, x: number, y: number } -- x, y = racket position

function InputMap.newKeyState(): KeyState
	return { down = {}, pressed = {}, released = {}, held = {} }
end

function InputMap.newMouseAccum(): MouseAccum
	return { dx = 0, dy = 0, x = 0, y = 0 }
end

function InputMap.press(k: KeyState, code: string)
	if not k.down[code] then
		k.down[code] = true
		k.pressed[code] = true
	end
end

function InputMap.release(k: KeyState, code: string)
	if k.down[code] then
		k.down[code] = nil
		k.released[code] = true
	end
end

-- Drops every held key without firing releases (focus lost, match over): no stuck keys.
function InputMap.clear(k: KeyState)
	table.clear(k.down)
	table.clear(k.pressed)
	table.clear(k.released)
	table.clear(k.held)
end

-- Keys are relative to the view: forward (move.z < 0) goes where the camera looks. Result is in court axes:
-- yaw 0 is the near end (looking toward -z), yaw pi is the far end (looking toward +z).
function InputMap.newLook(): Look
	return { yaw = 0, pitch = 0 }
end

-- Mouse right (dx > 0) turns right, mouse down (dy > 0) looks down. Mutates `look`.
function InputMap.stepLook(look: Look, dx: number, dy: number, sens: number)
	look.yaw = math.clamp(look.yaw + dx * sens, -InputMap.YAW_LIMIT, InputMap.YAW_LIMIT)
	look.pitch = math.clamp(look.pitch - dy * sens, InputMap.PITCH_MIN, InputMap.PITCH_MAX)
end

function InputMap.moveRelativeToYaw(move: { x: number, z: number }, yaw: number): { x: number, z: number }
	local c, s = math.cos(yaw), math.sin(yaw)
	return { x = move.x * c - move.z * s, z = move.x * s + move.z * c }
end

local function anyIn(set: { [string]: boolean }, codes: { string }): boolean
	for _, c in codes do
		if set[c] then
			return true
		end
	end
	return false
end

local function heldOf(held: { [string]: number }, codes: { string }): number
	local m = 0
	for _, c in codes do
		m = math.max(m, held[c] or 0)
	end
	return m
end

local function axis(down: { [string]: boolean }, neg: { string }, pos: { string }): number
	return (if anyIn(down, pos) then 1 else 0) - (if anyIn(down, neg) then 1 else 0)
end

type ShotButton = { codes: { string }, shot: ShotType }

-- With `look` ('shoulder' mode) the mouse turns the view, the racket stays put (the caller aims it from the crosshair)
-- and the movement keys are relative to the view's yaw.
function InputMap.buildIntent(keys: KeyState, mouse: MouseAccum, dt: number, serving: boolean, controls: Controls?, look: Look?): Intent
	local down, pressed, released, held = keys.down, keys.pressed, keys.released, keys.held
	for c in down do
		held[c] = (held[c] or 0) + dt
	end

	local b = (controls or DEFAULT_CONTROLS).keys
	local sens = InputMap.MOUSE_SENS * (controls or DEFAULT_CONTROLS).mouseSensitivity

	local px, py = mouse.x, mouse.y
	if look then
		InputMap.stepLook(look, mouse.dx, mouse.dy, InputMap.LOOK_SENS * (controls or DEFAULT_CONTROLS).mouseSensitivity)
	else
		mouse.x = math.clamp(px + mouse.dx * sens, -1, 1)
		mouse.y = math.clamp(py - mouse.dy * sens, -1, 1) -- mouse up (negative dy) = overhead
	end
	mouse.dx, mouse.dy = 0, 0

	-- priority order if several are held at once
	local buttons: { ShotButton } = {
		{ codes = b.smash, shot = "smash" },
		{ codes = b.drop, shot = if serving then "serveShort" else "drop" },
		{ codes = b.clear, shot = if serving then "serveLong" else "clear" },
	}
	local active: ShotButton? = nil
	local rel: ShotButton? = nil
	for _, btn in buttons do
		if active == nil and anyIn(down, btn.codes) then
			active = btn
		end
		if rel == nil and anyIn(released, btn.codes) then
			rel = btn
		end
	end
	local basic: ("forehand" | "backhand")? = nil
	if anyIn(pressed, b.backhand) then
		basic = "backhand"
	elseif anyIn(pressed, b.forehand) then
		basic = "forehand"
	end
	if rel ~= nil and rel.shot == "smash" and not serving and heldOf(held, rel.codes) < InputMap.BASIC_TAP then
		rel = nil -- a tap, not a smash
		basic = basic or (if mouse.x >= 0 then "forehand" else "backhand")
	end
	local chargeCodes = if active then active.codes elseif rel then rel.codes else nil

	local intent: Intent = {
		move = if look
			then InputMap.moveRelativeToYaw({ x = axis(down, b.left, b.right), z = axis(down, b.up, b.down) }, look.yaw)
			else { x = axis(down, b.left, b.right), z = axis(down, b.up, b.down) },
		racket = { x = mouse.x, y = mouse.y },
		racketVel = if dt > 0 then { x = (mouse.x - px) / dt, y = (mouse.y - py) / dt } else { x = 0, y = 0 },
		charging = if active then active.shot else nil,
		chargeTime = if chargeCodes then heldOf(held, chargeCodes) else 0,
		release = if rel then rel.shot else nil,
		basicSwing = basic,
		jumpCharge = if anyIn(down, b.jump) then heldOf(held, b.jump) else 0,
		jumpRelease = anyIn(released, b.jump),
		dive = anyIn(pressed, b.dive),
		netShot = anyIn(pressed, b.net),
	}

	for c in released do
		held[c] = nil
	end
	table.clear(pressed)
	table.clear(released)
	return intent
end

return InputMap
