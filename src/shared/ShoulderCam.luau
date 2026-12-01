--!strict
-- The 'shoulder' camera: an over-the-shoulder view turned by the mouse like an FPS; the racket follows the
-- screen-centre crosshair. Port of the web's shoulderFraming (src/render/pose.ts), without zoom and offsets, and with
-- the side: the web player is always near (looking toward -z); a far player is the same view turned half way round.
-- Sim metres, court-relative. No Roblox globals.
local Types = require("./Types")

type Vec3 = Types.Vec3

local ShoulderCam = {}

ShoulderCam.BACK = 2.6 -- m behind the player
ShoulderCam.RIGHT = 0.45 -- m to the player's right
ShoulderCam.UP = 0.35 -- m above the head

export type Framing = { pos: Vec3, dir: Vec3 }

-- feet: the player's feet; bodyHeight in m; yaw > 0 = turned right, pitch > 0 = looking up (InputMap.stepLook);
-- sign = +1 near side, -1 far side. Returns the camera position and its unit forward.
function ShoulderCam.framing(feet: Vec3, bodyHeight: number, yaw: number, pitch: number, sign: number): Framing
	local sy, cy, cp = math.sin(yaw), math.cos(yaw), math.cos(pitch)
	-- near-side frame: right = (cos, 0, sin), flat forward = (sin, 0, -cos); the far side turns both by pi
	local fx, fz = sy * cp, -cy * cp
	local ox, oz = cy * ShoulderCam.RIGHT - sy * ShoulderCam.BACK, sy * ShoulderCam.RIGHT + cy * ShoulderCam.BACK
	return {
		pos = { x = feet.x + sign * ox, y = feet.y + bodyHeight + ShoulderCam.UP, z = feet.z + sign * oz },
		dir = { x = sign * fx, y = math.sin(pitch), z = sign * fz },
	}
end

return ShoulderCam
