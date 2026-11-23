--!strict
-- Event gender rules for career tournaments (port of the web repo's src/career/events.ts).
local Types = require("./Types")

type Gender = Types.Gender
type MatchEvent = Types.MatchEvent

local CareerEvents = {}

function CareerEvents.isDoubles(event: MatchEvent): boolean
	return event == "MD" or event == "WD" or event == "XD"
end

-- MS/MD for men, WS/WD for women, XD for both.
function CareerEvents.eventsFor(gender: Gender): { MatchEvent }
	if gender == "male" then
		return { "MS" :: MatchEvent, "MD", "XD" }
	end
	return { "WS" :: MatchEvent, "WD", "XD" }
end

-- True when a team with these player genders may enter the event (XD is one man and one woman).
function CareerEvents.teamFits(event: MatchEvent, genders: { Gender }): boolean
	local needed = if CareerEvents.isDoubles(event) then 2 else 1
	if #genders ~= needed then
		return false
	end
	if event == "XD" then
		local hasMale = false
		local hasFemale = false
		for _, g: Gender in genders do
			if g == "male" then
				hasMale = true
			elseif g == "female" then
				hasFemale = true
			end
		end
		return hasMale and hasFemale
	end
	local want: Gender = if event == "MS" or event == "MD" then "male" else "female"
	for _, g: Gender in genders do
		if g ~= want then
			return false
		end
	end
	return true
end

return CareerEvents
