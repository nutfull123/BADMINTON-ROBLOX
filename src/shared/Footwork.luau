--!strict
-- Footwork contract shared by sim (fills the logic in Sim.stepPlayer) and render (animates it).
-- Port of the web repo's src/sim/footwork.ts. Pure Luau, no Roblox globals.
local Types = require("./Types")

type PlayerState = Types.PlayerState

local Footwork = {}

export type Footwork = "none" | "split" | "chasse" | "crossover" | "lunge" | "recover"

-- kind = current footwork pattern; phase = 0..1 progress through it (for animation);
-- dir = unit move direction on the court (x, z) the pattern is heading.
export type FootworkView = { kind: Footwork, phase: number, dir: { x: number, z: number } }

-- Reads the view stepPlayer keeps on the player (field `fw`); a player that never stepped (or a plain
-- PlayerState) is "none".
function Footwork.footworkOf(p: PlayerState): FootworkView
	local fw = (p :: any).fw :: FootworkView?
	if fw then
		return { kind = fw.kind, phase = fw.phase, dir = { x = fw.dir.x, z = fw.dir.z } }
	end
	return { kind = "none", phase = 0, dir = { x = 0, z = if p.side == "near" then -1 else 1 } }
end

return Footwork
