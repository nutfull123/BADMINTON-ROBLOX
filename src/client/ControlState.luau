--!strict
-- What the match scripts share on this client: the aim mode, the shoulder view's look, the aim ray (court-relative
-- sim metres) the camera last rendered, and whether the shuttle is in reach of the racket. MatchCamera writes the
-- ray, MatchInput turns it into the racket and writes onTarget, MatchHud draws the crosshair and the mode switch.
-- 'shoulder' (the web's default): the mouse turns the camera, the racket follows the screen-centre crosshair.
-- 'cursor': a fixed camera and a free mouse, the racket follows the cursor. Touch-only devices keep their controls.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local InputMap = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("InputMap")) :: any

export type Mode = "shoulder" | "cursor"

local changed = Instance.new("BindableEvent")

local ControlState = {
	mode = "shoulder" :: Mode,
	look = InputMap.newLook(),
	aimOrigin = nil :: Vector3?, -- sim metres, court-relative
	aimDir = nil :: Vector3?, -- unit
	feet = nil :: Vector3?, -- your feet, sim metres, court-relative (MatchCamera, every frame)
	onTarget = false,
	shot = nil :: string?, -- the shot button held now (a ShotType), nil when none
	charge = 0, -- 0..1 of a full charge (time held / Tuning.CHARGE_FULL_TIME; low stamina can cap the real power)
	tapping = false, -- the smash button is held but still short enough to be a basic swing
	last = nil :: { shot: string, level: number, at: number }?, -- the last swing started (shot, charge, os.clock)
	modeChanged = changed.Event,
}

-- Touch-only devices have no mouse to aim with: they keep the thumbstick and buttons.
function ControlState.aims(): boolean
	return UserInputService.KeyboardEnabled or not UserInputService.TouchEnabled
end

function ControlState.setMode(mode: Mode)
	if mode ~= ControlState.mode then
		ControlState.mode = mode
		ControlState.look.yaw, ControlState.look.pitch = 0, 0
		changed:Fire(mode)
	end
end

function ControlState.toggle()
	ControlState.setMode(if ControlState.mode == "shoulder" then "cursor" else "shoulder")
end

return ControlState
