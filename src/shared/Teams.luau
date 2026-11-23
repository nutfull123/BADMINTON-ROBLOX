--!strict
-- Who is on court for an event: the human plus bots, with genders that follow the event. Pure.
-- Port of the web repo's src/game/teams.ts; PRESETS comes from the web's src/ui/model.ts.
local Shots = require("./Shots")
local Types = require("./Types")

type BodyType = Types.BodyType
type Gender = Types.Gender
type MatchEvent = Types.MatchEvent
type Side = Types.Side
type Stats = Types.Stats

export type GivenTeams = {
	partner: Stats?,
	opponents: { Stats }?,
}

local Teams = {}

Teams.PRESETS = {
	tall = { gender = "male", body = "tall", speed = 3, power = 8, recovery = 3, stamina = 6 },
	balanced = { gender = "male", body = "balanced", speed = 5, power = 5, recovery = 5, stamina = 5 },
	short = { gender = "male", body = "short", speed = 8, power = 3, recovery = 4, stamina = 5 },
} :: { tall: Stats, balanced: Stats, short: Stats }
local byBody: { [BodyType]: Stats } = Teams.PRESETS :: any

-- Fixed order (a Luau dictionary has none): the web's Object.keys(PRESETS).
local BODIES: { BodyType } = { "tall", "balanced", "short" }

function Teams.isDoubles(event: MatchEvent): boolean
	return event == "MD" or event == "WD" or event == "XD"
end

-- Stats per side, index = slot (1-based): the human is near slot 1, the human's partner is near slot 2.
-- Bots get a random body type with that body's preset stats and the gender the event calls for,
-- unless given partner / opponent stats are supplied (e.g. from a career tournament).
function Teams.buildTeams(event: MatchEvent, human: Stats, rng: (() -> number)?, given: GivenTeams?): { near: { Stats }, far: { Stats } }
	local rand = rng or Shots.defaultRandom
	local function bot(gender: Gender): Stats
		local s: Stats = table.clone(byBody[BODIES[math.floor(rand() * #BODIES) + 1]])
		s.gender = gender
		return s
	end
	local opponents = given and given.opponents
	local function opp(i: number, fallback: Gender): Stats
		local o = opponents and opponents[i]
		return if o then table.clone(o) else bot(fallback)
	end
	local g: Gender = if event == "WS" or event == "WD" then "female" else "male"
	if not Teams.isDoubles(event) then
		return { near = { human }, far = { opp(1, g) } }
	end
	local partnerGender: Gender = if event == "XD" then (if human.gender == "male" then "female" else "male") else g
	local givenPartner = given and given.partner
	local partner: Stats = if givenPartner then table.clone(givenPartner) else bot(partnerGender)
	local far1Gender: Gender = if event == "XD" then "male" else g
	local far2Gender: Gender = if event == "XD" then "female" else g
	return { near = { human, partner }, far = { opp(1, far1Gender), opp(2, far2Gender) } }
end

return Teams
