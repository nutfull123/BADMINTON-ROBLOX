--!strict
-- Pure input mapping for desktop, gamepad, and touch (Spec §§2, 13-14). No Roblox globals.
-- Key codes are plain strings (Roblox KeyCode names, "Mouse0" = LMB, "Mouse2" = RMB, "TouchAttack", etc.).
local MatchProtocol = require("./MatchProtocol")
local Types = require("./Types")

type ControlInput = MatchProtocol.ControlInput
type ShotButton = Types.ShotButton
type Side = Types.Side

local InputMap = {}

InputMap.LMB = "Mouse0"
InputMap.RMB = "Mouse2"

export type Keys = {
	up: { string },
	down: { string },
	left: { string },
	right: { string },
	attack: { string },
	soft: { string },
	lift: { string },
	jump: { string },
	dive: { string },
}

-- Unified controls across desktop, gamepad, and touch (Spec §2). Frozen: read only.
InputMap.DEFAULT_KEYS = table.freeze({
	up = table.freeze({ "W", "Up" }),
	down = table.freeze({ "S", "Down" }),
	left = table.freeze({ "A", "Left" }),
	right = table.freeze({ "D", "Right" }),
	attack = table.freeze({ "Mouse0", "ButtonR2", "TouchAttack" }),
	soft = table.freeze({ "Mouse2", "ButtonL2", "TouchSoft" }),
	lift = table.freeze({ "LeftShift", "ButtonR1", "TouchLift" }),
	jump = table.freeze({ "Space", "ButtonA", "TouchJump" }),
	dive = table.freeze({ "C", "ButtonB", "TouchDive" }),
}) :: Keys

export type KeyState = {
	down: { [string]: boolean },
	pressed: { [string]: boolean },
	released: { [string]: boolean },
	held: { [string]: number },
	activeShotCode: string?,
}

function InputMap.newKeyState(): KeyState
	return { down = {}, pressed = {}, released = {}, held = {}, activeShotCode = nil }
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

-- Slides an active touch finger from one shot button to another without firing a release edge (Spec §2 shot switch).
function InputMap.switchTouch(k: KeyState, fromCode: string, toCode: string)
	if fromCode == toCode then
		return
	end
	k.down[fromCode] = nil
	k.held[fromCode] = nil
	if not k.down[toCode] then
		k.down[toCode] = true
		k.pressed[toCode] = true
	end
end

-- Drops every held key without firing releases (focus lost, match over): no stuck keys.
function InputMap.clear(k: KeyState)
	table.clear(k.down)
	table.clear(k.pressed)
	table.clear(k.released)
	table.clear(k.held)
	k.activeShotCode = nil
end

-- Court-relative movement mirrored 180 deg when playing from the far end (+z is away from net for near, toward net for far).
function InputMap.mirrorForSide(move: { x: number, z: number }, side: Side): { x: number, z: number }
	if side == "far" then
		return { x = -move.x, z = -move.z }
	end
	return { x = move.x, z = move.z }
end

local function anyIn(set: { [string]: boolean }, codes: { string }): string?
	for _, c in codes do
		if set[c] then
			return c
		end
	end
	return nil
end

local function heldMax(held: { [string]: number }, codes: { string }): number
	local m = 0
	for _, c in codes do
		if held[c] and held[c] > m then
			m = held[c]
		end
	end
	return m
end

local function axis(down: { [string]: boolean }, neg: { string }, pos: { string }): number
	return (if anyIn(down, pos) then 1 else 0) - (if anyIn(down, neg) then 1 else 0)
end

local BUTTON_LIST: { { button: ShotButton, codes: { string } } } = {
	{ button = "attack" :: ShotButton, codes = InputMap.DEFAULT_KEYS.attack },
	{ button = "soft" :: ShotButton, codes = InputMap.DEFAULT_KEYS.soft },
	{ button = "lift" :: ShotButton, codes = InputMap.DEFAULT_KEYS.lift },
}

local function buttonForCode(code: string?): ShotButton?
	if code == nil then
		return nil
	end
	for _, entry in BUTTON_LIST do
		for _, c in entry.codes do
			if c == code then
				return entry.button
			end
		end
	end
	return nil
end

-- Builds one ControlInput packet from the local key/touch/pad state and consumes frame edges.
function InputMap.stepInput(
	k: KeyState,
	dt: number,
	side: Side,
	analogMove: { x: number, z: number }?
): ControlInput
	local down, pressed, released, held = k.down, k.pressed, k.released, k.held
	for c in down do
		held[c] = (held[c] or 0) + dt
	end

	local b = InputMap.DEFAULT_KEYS
	local rawX = axis(down, b.left, b.right)
	local rawZ = axis(down, b.up, b.down)
	if rawX == 0 and rawZ == 0 and analogMove ~= nil then
		rawX = math.clamp(analogMove.x, -1, 1)
		rawZ = math.clamp(analogMove.z, -1, 1)
	end
	local move = InputMap.mirrorForSide({ x = rawX, z = rawZ }, side)

	-- Track the active shot button; a newly pressed shot button switches immediately.
	local pressedBtn: ShotButton? = nil
	local shotReleased = false
	for _, entry in BUTTON_LIST do
		local pc = anyIn(pressed, entry.codes)
		if pc ~= nil then
			k.activeShotCode = pc
			pressedBtn = entry.button
			break
		end
	end

	if k.activeShotCode ~= nil and not down[k.activeShotCode] then
		if released[k.activeShotCode] then
			shotReleased = true
		end
		k.activeShotCode = nil
	end

	-- Fallback if activeShotCode was nil while another button remained held
	if k.activeShotCode == nil and not shotReleased then
		for _, entry in BUTTON_LIST do
			local hc = anyIn(down, entry.codes)
			if hc ~= nil then
				k.activeShotCode = hc
				break
			end
		end
	end

	local heldBtn: ShotButton? = buttonForCode(k.activeShotCode)
	local jumpCharge = if anyIn(down, b.jump) ~= nil
		then math.clamp(heldMax(held, b.jump), 0, MatchProtocol.MAX_JUMP_SECONDS)
		else 0
	local jumpRelease = anyIn(released, b.jump) ~= nil
	local dive = anyIn(pressed, b.dive) ~= nil

	for c in released do
		held[c] = nil
	end
	table.clear(pressed)
	table.clear(released)

	return {
		move = move,
		held = heldBtn,
		pressed = pressedBtn,
		released = shotReleased,
		jumpCharge = jumpCharge,
		jumpRelease = jumpRelease,
		dive = dive,
	}
end

return InputMap
