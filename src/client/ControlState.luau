--!strict
-- What the match scripts share on this client: the aim mode, the shoulder view's look, the aim ray (court-relative
-- sim metres) the camera last rendered, and whether the shuttle is in reach of the racket. MatchCamera writes the
-- ray, MatchInput turns it into the racket and writes onTarget, MatchHud draws the crosshair and the mode switch.
-- 'shoulder' (the web's default): the mouse turns the camera, the racket follows the screen-centre crosshair.
-- 'cursor': a fixed camera and a free mouse, the racket follows the cursor. Touch-only devices keep their controls.
-- The mode is saved in the profile (settings.aimMode): it comes back on ProfileChanged, and toggle() saves it.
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
	charge = 0, -- 0..1: the power the swing would have now (Sim.chargeLevel: time held, capped by stamina and fatigue)
	cap = 1, -- the most power you can reach now (stamina and fatigue): the bar marks it when below 1
	stamina = 1, -- your staminaNow and fatigue, from the court snapshot (CourtRender)
	fatigue = 0,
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

-- The player's own switch (M key, HUD button): change it here at once, then save it in the profile.
function ControlState.toggle()
	ControlState.setMode(if ControlState.mode == "shoulder" then "cursor" else "shoulder")
	local mode = ControlState.mode
	task.spawn(function()
		local remotes = ReplicatedStorage:FindFirstChild("Remotes")
		local shop = remotes and remotes:FindFirstChild("ShopAction")
		if shop ~= nil and shop:IsA("RemoteFunction") then
			pcall(function()
				shop:InvokeServer("settings", { aimMode = mode })
			end)
		end
	end)
end

-- the saved mode, from every profile the server sends (on join and after each change)
task.spawn(function()
	local changedRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("ProfileChanged")
	if changedRemote:IsA("RemoteEvent") then
		changedRemote.OnClientEvent:Connect(function(profile: any)
			local s = if type(profile) == "table" then profile.settings else nil
			local m = if type(s) == "table" then s.aimMode else nil
			if m == "shoulder" or m == "cursor" then
				ControlState.setMode(m)
			end
		end)
	end
end)

return ControlState
