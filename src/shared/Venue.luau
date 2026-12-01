--!strict
-- Lead contract for the arena: where the courts, the dome, the officials and the shop door are. Studs unless a
-- name says metres. Every court runs along z (its ends face +z and -z), net on its own z = 0 line.
local Venue = {}

Venue.SCALE = 5.2 / 1.75 -- studs per metre: a default R15 avatar (about 5.2 studs) is a 1.75 m player

export type Court = { id: number, name: string, x: number, z: number }

-- Four courts in a row along x. Court 1 is the show court (exhibition when nobody plays).
Venue.COURTS = table.freeze({
	table.freeze({ id = 1, name = "Court 1", x = -72, z = 0 }),
	table.freeze({ id = 2, name = "Court 2", x = -24, z = 0 }),
	table.freeze({ id = 3, name = "Court 3", x = 24, z = 0 }),
	table.freeze({ id = 4, name = "Court 4", x = 72, z = 0 }),
}) :: { Court }

-- Each court's floor with its run-off (BWF asks for at least 2 m around the lines): 10.1 m x 19.4 m.
Venue.COURT_FLOOR_M = table.freeze({ halfX = 5.05, halfZ = 9.7 })

-- Positions around a court, in metres from the court centre (x across, z along). Officials sit on the +x side, the
-- coaches' chairs and the Play pad on the -x side, so neighbouring courts (48 studs apart) do not overlap.
Venue.SPOTS_M = table.freeze({
	umpireChair = table.freeze({ x = 4.3, z = 0 }), -- level with the net
	serviceJudge = table.freeze({ x = -4.0, z = 0.8 }),
	lineJudges = table.freeze({ -- side lines and back lines, BWF-style positions
		table.freeze({ x = 4.6, z = 4.2 }),
		table.freeze({ x = 4.6, z = -4.2 }),
		table.freeze({ x = -4.6, z = 4.2 }),
		table.freeze({ x = -4.6, z = -4.2 }),
		table.freeze({ x = 0, z = 8.9 }),
		table.freeze({ x = 0, z = -8.9 }),
	}),
	coachNear = table.freeze({ x = -4.6, z = 7.2 }),
	coachFar = table.freeze({ x = -4.6, z = -7.2 }),
	playPad = table.freeze({ x = -4.6, z = 2.5 }), -- between the service judge and the side-line judge
	practicePad = table.freeze({ x = -4.6, z = -2.5 }), -- "Practice with Coach", mirrored across the net from the Play pad
	-- the scoreboards stand on the spectator stands' front rail behind each court (Arena: rail at z = +-39 studs,
	-- 2.6 studs high), out of the players' line of sight
	scoreboardNear = table.freeze({ x = 0, z = 13.1 }),
	scoreboardFar = table.freeze({ x = 0, z = -13.1 }),
})
Venue.PAD_M = 1.35 -- side of the square Play / Practice pads (4 studs)
Venue.SCOREBOARD_M = table.freeze({ w = 1.8, h = 0.9, base = 0.875 }) -- size; base = bottom edge height (the rail top)

-- The dome covers every court and its stands; the doorway faces the shop at +z (shop front wall at z = 62).
Venue.DOME = table.freeze({ halfX = 110, halfZ = 55, height = 60, doorX = 0, doorWidth = 16, doorHeight = 14 })
-- The racket shop (studs): its front faces the dome door across the town plaza where players spawn (front z = 97).
Venue.SHOP = table.freeze({ centerZ = 115, width = 38, depth = 36 })

-- World position (studs) of a spot given in metres around a court.
function Venue.at(court: Court, spot: { x: number, z: number }): { x: number, z: number }
	return { x = court.x + spot.x * Venue.SCALE, z = court.z + spot.z * Venue.SCALE }
end

function Venue.court(id: number): Court?
	for _, c in Venue.COURTS do
		if c.id == id then
			return c
		end
	end
	return nil
end

return Venue
