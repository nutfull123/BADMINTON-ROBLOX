--!strict
-- Ported one to one from the web repo's src/game/teams.test.ts.
local T = require("./t")
local Teams = require("../src/shared/Teams")
local Types = require("../src/shared/Types")

type MatchEvent = Types.MatchEvent
type Stats = Types.Stats

local PRESETS, buildTeams, isDoubles = Teams.PRESETS, Teams.buildTeams, Teams.isDoubles

local function human(gender: Types.Gender): Stats
	local s: Stats = table.clone(PRESETS.balanced)
	s.gender = gender
	return s
end

local function deepEq(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for k, v in a do
		if not deepEq(v, b[k]) then
			return false
		end
	end
	for k in b do
		if a[k] == nil then
			return false
		end
	end
	return true
end

local function genders(event: MatchEvent, h: Stats): { near: { string }, far: { string } }
	local t = buildTeams(event, h)
	local out = { near = {} :: { string }, far = {} :: { string } }
	for _, s in t.near do
		table.insert(out.near, s.gender)
	end
	for _, s in t.far do
		table.insert(out.far, s.gender)
	end
	return out
end

local function expectGenders(event: MatchEvent, h: Stats, near: { string }, far: { string })
	local g = genders(event, h)
	T.truthy(deepEq(g.near, near), `{event} near genders {table.concat(g.near, ",")}`)
	T.truthy(deepEq(g.far, far), `{event} far genders {table.concat(g.far, ",")}`)
end

T.describe("buildTeams", function()
	T.it("singles: one bot of the event gender", function()
		expectGenders("MS", human("male"), { "male" }, { "male" })
		expectGenders("WS", human("female"), { "female" }, { "female" })
	end)
	T.it("same-gender doubles: every bot has the event gender", function()
		expectGenders("MD", human("male"), { "male", "male" }, { "male", "male" })
		expectGenders("WD", human("female"), { "female", "female" }, { "female", "female" })
	end)
	T.it("mixed doubles: one man and one woman per side, the human partner is the other gender", function()
		expectGenders("XD", human("male"), { "male", "female" }, { "male", "female" })
		expectGenders("XD", human("female"), { "female", "male" }, { "male", "female" })
	end)
	T.it("keeps the human stats in near slot 1 and gives bots a preset body", function()
		local h: Stats = table.clone(PRESETS.tall)
		h.gender = "female"
		local t = buildTeams("WD", h, function()
			return 0.99
		end)
		T.truthy(t.near[1] == h, "human is near slot 1 (same table)")
		local expected: Stats = table.clone(PRESETS.short)
		expected.gender = "female"
		T.truthy(deepEq(t.far[1], expected), "far slot 1 is the short preset, female")
		T.eq(
			buildTeams("MS", human("male"), function()
				return 0
			end).far[1].body,
			"tall"
		)
	end)
	T.it("uses given partner and opponents stats when provided for career tournament matches", function()
		local h = human("male")
		local partner: Stats = { gender = "female", body = "short", speed = 9, power = 6, recovery = 8, stamina = 7 }
		local oppA: Stats = { gender = "male", body = "tall", speed = 7, power = 9, recovery = 6, stamina = 8 }
		local oppB: Stats = { gender = "female", body = "balanced", speed = 8, power = 7, recovery = 8, stamina = 7 }
		local zero = function()
			return 0
		end

		local xd = buildTeams("XD", h, zero, { partner = partner, opponents = { oppA, oppB } })
		T.truthy(deepEq(xd.near, { h, partner }), "XD near")
		T.truthy(deepEq(xd.far, { oppA, oppB }), "XD far")

		local ms = buildTeams("MS", h, zero, { opponents = { oppA } })
		T.truthy(deepEq(ms.near, { h }), "MS near")
		T.truthy(deepEq(ms.far, { oppA }), "MS far")
	end)
	T.it("isDoubles", function()
		local singles: { MatchEvent } = { "MS", "WS" }
		for _, e: MatchEvent in singles do
			T.eq(isDoubles(e), false, e)
		end
		local doubles: { MatchEvent } = { "MD", "WD", "XD" }
		for _, e: MatchEvent in doubles do
			T.eq(isDoubles(e), true, e)
		end
	end)
end)
