--!strict
-- Ported one to one from the web repo's src/career/career.test.ts.
-- Bracket indices (a, b, winner, entrants, rounds, players) are 1-based here; counts (unlocked, best, roundReached)
-- keep the web numbers.
local T = require("./t")
local Career = require("../src/shared/Career")
local CareerEvents = require("../src/shared/CareerEvents")
local Sim = require("../src/shared/Sim")
local Types = require("../src/shared/Types")

type BracketMatch = Types.BracketMatch
type CareerProgress = Types.CareerProgress
type Entrant = Types.Entrant
type Gender = Types.Gender
type MatchEvent = Types.MatchEvent
type Stats = Types.Stats
type TeamPlayer = Types.TeamPlayer
type TierId = Types.TierId
type Tournament = Types.Tournament

local TIERS = Career.TIERS
local abandonTournament = Career.abandonTournament
local canEnter = Career.canEnter
local createTournament = Career.createTournament
local eventsFor = Career.eventsFor
local finishTournament = Career.finishTournament
local humanMatch = Career.humanMatch
local matchPoints = Career.matchPoints
local newCareer = Career.newCareer
local parseCareer = Career.parseCareer
local placementBonus = Career.placementBonus
local recordHumanResult = Career.recordHumanResult
local roundCount = Career.roundCount
local roundReached = Career.roundReached
local tierOf = Career.tierOf
local validateStats = Sim.validateStats

local function ser(v: any): string
	if type(v) ~= "table" then
		return if type(v) == "string" then `"{v}"` else tostring(v)
	end
	local keys: { string } = {}
	for k in v do
		table.insert(keys, tostring(k))
	end
	table.sort(keys)
	local parts: { string } = {}
	for _, k in keys do
		local val = v[k]
		if val == nil then
			val = v[tonumber(k) :: number]
		end
		table.insert(parts, `{k}={ser(val)}`)
	end
	return "{" .. table.concat(parts, ",") .. "}"
end

local function same(actual: any, expected: any, label: string?)
	T.eq(ser(actual), ser(expected), label)
end

local function deepClone(v: any): any
	if type(v) ~= "table" then
		return v
	end
	local out: { [any]: any } = {}
	for k, val in v do
		out[k] = deepClone(val)
	end
	return out
end

local function hero(gender: Gender?): TeamPlayer
	return {
		name = "Hero",
		stats = {
			gender = gender or "male",
			body = "balanced",
			speed = 5,
			power = 5,
			recovery = 5,
			stamina = 5,
		},
	}
end

local function total(s: Stats): number
	return s.speed + s.power + s.recovery + s.stamina
end

local function findHumanIndex(t: Tournament): number
	for i, e in t.entrants do
		if e.human then
			return i
		end
	end
	return 0
end

local function playOut(t: Tournament, winRounds: number): Tournament
	local n = 0
	while t.status == "playing" do
		local win = n < winRounds
		n += 1
		t = recordHumanResult(t, win, if n <= winRounds then "15-10" else "10-15")
	end
	return t
end

local function log2Int(n: number): number
	return math.floor(math.log(n, 2) + 0.5)
end

T.describe("points", function()
	T.it("match points by bot level, a loss is a quarter", function()
		T.eq(matchPoints("easy", true), 0.25)
		T.eq(matchPoints("medium", true), 0.5)
		T.eq(matchPoints("hard", true), 0.75)
		T.eq(matchPoints("hard", false), 0.1875)
	end)

	T.it("placement bonus: champion, finalist half, semi-finalist a quarter", function()
		local rows: { { tier: TierId, champ: number } } = {
			{ tier = "club", champ = 0.5 },
			{ tier = "regional", champ = 1 },
			{ tier = "national", champ = 1.5 },
			{ tier = "masters", champ = 2 },
		}
		for _, row in rows do
			T.eq(placementBonus(row.tier, 3, 3), row.champ)
			T.eq(placementBonus(row.tier, 2, 3), row.champ / 2)
			T.eq(placementBonus(row.tier, 1, 3), row.champ / 4)
			T.eq(placementBonus(row.tier, 0, 3), 0)
		end
	end)
end)

T.describe("createTournament", function()
	T.it("builds a full bracket of the tier size with exactly one human, for every tier", function()
		for _, tier in TIERS do
			local t = createTournament(tier.id, "MS", hero(), 7)
			T.eq(#t.entrants, tier.size)
			local humans = 0
			for _, e in t.entrants do
				if e.human then
					humans += 1
				end
			end
			T.eq(humans, 1)
			T.eq(#t.rounds[1], tier.size // 2)
			T.eq(roundCount(t), log2Int(tier.size))
			T.eq(t.status, "playing")
			T.eq(tierOf(tier.id).id, tier.id)
		end
	end)

	T.it("human slot is random: differs across seeds", function()
		local slots: { [number]: boolean } = {}
		local count = 0
		for s = 0, 19 do
			local hi = findHumanIndex(createTournament("club", "MS", hero(), s))
			if not slots[hi] then
				slots[hi] = true
				count += 1
			end
		end
		T.truthy(count > 2, "distinct human slots")
	end)

	T.it("bot stats are valid, near the tier total, with generated names", function()
		for _, tier in TIERS do
			local t = createTournament(tier.id, "MD", hero(), 3)
			for _, e in t.entrants do
				if not e.human then
					for _, p in e.players do
						T.eq(validateStats(p.stats, 40), nil)
						T.truthy(math.abs(total(p.stats) - tier.botPoints) <= 2, "bot points within spread")
						T.truthy(total(p.stats) >= 20, "bot points at least 20")
						T.truthy(#p.name > 2, "bot name length > 2")
						T.truthy(#p.name <= 40, "bot name length <= 40")
					end
				end
			end
		end
	end)

	T.it("follows the gender rules of all five events", function()
		local cases: { { event: MatchEvent, gender: Gender, size: number, genders: { Gender } } } = {
			{ event = "MS", gender = "male", size = 1, genders = { "male" } },
			{ event = "WS", gender = "female", size = 1, genders = { "female" } },
			{ event = "MD", gender = "male", size = 2, genders = { "male", "male" } },
			{ event = "WD", gender = "female", size = 2, genders = { "female", "female" } },
		}
		for _, c in cases do
			local t = createTournament("club", c.event, hero(c.gender), 5)
			for _, e in t.entrants do
				T.eq(#e.players, c.size)
				local got: { Gender } = {}
				for _, p in e.players do
					table.insert(got, p.stats.gender)
				end
				same(got, c.genders)
				T.eq(CareerEvents.teamFits(c.event, got), true)
			end
		end
		local bothGenders: { Gender } = { "male", "female" }
		for _, g: Gender in bothGenders do
			local t = createTournament("club", "XD", hero(g), 5)
			for _, e in t.entrants do
				local got: { string } = {}
				for _, p in e.players do
					table.insert(got, p.stats.gender)
				end
				table.sort(got)
				same(got, { "female", "male" })
			end
			local hi = findHumanIndex(t)
			same(t.entrants[hi].players[1].stats, hero(g).stats)
		end
		same(eventsFor("male"), { "MS", "MD", "XD" })
		same(eventsFor("female"), { "WS", "WD", "XD" })
		T.errors(function()
			createTournament("club", "WS", hero("male"), 1)
		end)
	end)

	T.it("gives the human a bot partner in doubles", function()
		local t = createTournament("regional", "MD", hero(), 9)
		local m = humanMatch(t, "3x15")
		T.truthy(m ~= nil)
		T.truthy((m :: Career.HumanMatch).partner ~= nil)
		local singles = humanMatch(createTournament("club", "MS", hero(), 9), "3x15")
		T.truthy(singles ~= nil)
		T.eq((singles :: Career.HumanMatch).partner, nil)
	end)

	T.it("matches the web RNG golden vector (club, MS, seed 7)", function()
		local t = createTournament("club", "MS", hero(), 7)
		T.eq(t.entrants[1].human, true)
		local bot = t.entrants[2].players[1]
		T.eq(bot.name, "Renvi Wenez")
		T.eq(bot.stats.body, "balanced")
		T.eq(bot.stats.speed, 7)
		T.eq(bot.stats.power, 6)
		T.eq(bot.stats.recovery, 4)
		T.eq(bot.stats.stamina, 3)
	end)
end)

T.describe("playing a tournament", function()
	T.it("uses one game before the semi-finals and the full format in the semi-finals and the final", function()
		local t = createTournament("masters", "MS", hero(), 4) -- 5 rounds: R32 R16 QF SF F
		local seen: { { string } } = {}
		while t.status == "playing" do
			local m = humanMatch(t, "3x21") :: Career.HumanMatch
			table.insert(seen, { m.roundName :: string, m.format :: string })
			t = recordHumanResult(t, true, "21-10 21-10")
		end
		same(seen, {
			{ "R32", "1x15" },
			{ "R16", "1x15" },
			{ "QF", "1x15" },
			{ "SF", "3x21" },
			{ "F", "3x21" },
		})
		local club = createTournament("club", "MS", hero(), 4)
		local cm = humanMatch(club, "3x15") :: Career.HumanMatch
		T.eq(cm.roundName, "QF")
		T.eq(cm.format, "1x15")
		T.eq(cm.botLevel, "easy")
	end)

	T.it("a player who wins every match is champion", function()
		for _, tier in TIERS do
			local t = playOut(createTournament(tier.id, "MS", hero(), 11), 99)
			T.eq(t.status, "won")
			T.eq(#t.rounds, log2Int(tier.size))
			T.eq(t.rounds[#t.rounds][1].winner, findHumanIndex(t))
			T.eq(roundReached(t), log2Int(tier.size))
			T.eq(humanMatch(t, "3x15"), nil)
		end
	end)

	T.it("a player who loses in round 1 is out and the bracket is fully simulated", function()
		local t = playOut(createTournament("national", "MS", hero(), 12), 0)
		T.eq(t.status, "out")
		T.eq(#t.rounds, 4)
		local lengths: { number } = {}
		for _, r in t.rounds do
			table.insert(lengths, #r)
			for _, m in r do
				T.eq(m.winner == m.a or m.winner == m.b, true)
				local sc = m.score :: string
				local games = string.split(sc, " ")
				T.truthy(#games >= 1 and #games <= 3, "1 to 3 games in score")
				for _, g in games do
					T.truthy(string.match(g, "^%d+%-%d+$") ~= nil, "game score format")
				end
			end
		end
		same(lengths, { 8, 4, 2, 1 })
		T.eq(roundReached(t), 0)
		T.truthy(t.rounds[#t.rounds][1].winner ~= findHumanIndex(t))
	end)

	T.it("simulated scores look like real games", function()
		local t = playOut(createTournament("masters", "MS", hero(), 21), 0)
		for _, m in t.rounds[1] do
			if m.score ~= "10-15" and m.score ~= nil then
				local aStr, bStr = string.match(m.score, "^(%d+)%-(%d+)$")
				local w = tonumber(aStr) :: number
				local l = tonumber(bStr) :: number
				local hi = math.max(w, l)
				local lo = math.min(w, l)
				local ok = if hi == 15 then lo <= 13 else hi <= 21 and hi - lo == 2
				T.eq(ok, true, `valid game score {m.score}`)
			end
		end
		-- semi-finals and final: best of three
		for _, m in t.rounds[#t.rounds] do
			local games = string.split(m.score :: string, " ")
			T.eq(#games == 2 or #games == 3, true)
		end
	end)

	T.it("is deterministic for a seed and never mutates its input", function()
		local t0 = createTournament("regional", "XD", hero("female"), 33)
		local before = ser(t0)
		local a = recordHumanResult(t0, true, "15-9")
		T.eq(ser(t0), before)
		same(recordHumanResult(t0, true, "15-9"), a)
		same(createTournament("regional", "XD", hero("female"), 33), t0)
		T.truthy(ser(createTournament("regional", "XD", hero("female"), 34)) ~= before)
		local b = recordHumanResult(a, false, "9-15")
		same(a, recordHumanResult(t0, true, "15-9"))
		T.eq(b.status, "out")
	end)

	T.it("stores the score in a-b order whichever side the player is on", function()
		local t = createTournament("club", "MS", hero(), 2)
		local hi = findHumanIndex(t)
		local done = recordHumanResult(t, true, "15-9")
		local found: BracketMatch? = nil
		for _, x in done.rounds[1] do
			if x.a == hi or x.b == hi then
				found = x
				break
			end
		end
		local m = found :: BracketMatch
		T.eq(m.winner, hi)
		T.eq(m.score, if m.a == hi then "15-9" else "9-15")
	end)

	T.it("stronger entrants win more often", function()
		local strongWins = 0
		for seed = 0, 59 do
			local strong: TeamPlayer = {
				name = "Hero",
				stats = { gender = "male", body = "balanced", speed = 10, power = 10, recovery = 10, stamina = 10 },
			}
			local t = createTournament("club", "MS", strong, seed)
			local done = recordHumanResult(t, true, "15-1")
			local hi = findHumanIndex(done)
			for _, m in done.rounds[1] do
				if not (m.a == hi or m.b == hi) then
					local winIdx = m.winner :: number
					local loseIdx = if winIdx == m.a then m.b else m.a
					local w = done.entrants[winIdx]
					local l = done.entrants[loseIdx]
					if total(w.players[1].stats) >= total(l.players[1].stats) then
						strongWins += 1
					else
						strongWins -= 1
					end
				end
			end
		end
		T.truthy(strongWins > 0, "stronger entrants win more often")
	end)
end)

T.describe("finishing", function()
	T.it("unlocks the next tier by reaching the semi-finals, not before", function()
		local career = newCareer()
		T.eq(canEnter(career, "club"), true)
		T.eq(canEnter(career, "regional"), false)
		local early = finishTournament(career, playOut(createTournament("club", "MS", hero(), 1), 0)) -- out in QF
		T.eq(early.unlocked, nil)
		T.eq(early.career.unlocked, 1)
		T.eq(early.bonus, 0)
		local semi = finishTournament(career, playOut(createTournament("club", "MS", hero(), 1), 1)) -- lost the SF
		T.eq(semi.unlocked, "regional")
		same(semi.career, { unlocked = 2, best = { club = 1 }, current = nil })
		T.eq(semi.bonus, 0.125)
		T.eq(canEnter(semi.career, "regional"), true)
	end)

	T.it("champion bonus, best only goes up, and replaying an open tier unlocks nothing new", function()
		local t = playOut(createTournament("club", "MS", hero(), 1), 3)
		local r1 = finishTournament({ unlocked = 2, best = { club = 1 }, current = t }, t)
		T.eq(r1.bonus, 0.5)
		T.eq(r1.unlocked, nil)
		same(r1.career, { unlocked = 2, best = { club = 3 }, current = nil })
		local out = playOut(createTournament("club", "MS", hero(), 1), 0)
		T.eq(finishTournament(r1.career, out).career.best["club" :: TierId], 3)
		local finalist = finishTournament(newCareer(), playOut(createTournament("club", "MS", hero(), 5), 2))
		T.eq(finalist.bonus, 0.25)
	end)

	T.it("the last tier unlocks nothing further", function()
		local t = playOut(createTournament("masters", "MS", hero(), 1), 99)
		local r = finishTournament({ unlocked = 4, best = {}, current = t }, t)
		T.eq(r.unlocked, nil)
		T.eq(r.career.unlocked, 4)
		T.eq(r.bonus, 2)
	end)

	T.it("abandoning counts as out in the current round with no bonus", function()
		local t = createTournament("club", "MS", hero(), 6)
		t = recordHumanResult(t, true, "15-5")
		t = recordHumanResult(t, true, "15-5")
		local before = ser(t)
		local out = abandonTournament(t) -- abandon the final
		T.eq(ser(t), before)
		T.eq(out.status, "out")
		T.eq(roundReached(out), 2)
		T.eq(finishTournament(newCareer(), out).bonus, 0)
		T.eq(finishTournament(newCareer(), out).career.best["club" :: TierId], 2)
	end)
end)

T.describe("parseCareer", function()
	local function real(): CareerProgress
		return {
			unlocked = 2,
			best = { club = 2 },
			current = recordHumanResult(createTournament("regional", "MD", hero(), 8), true, "15-12"),
		}
	end

	T.it("accepts a real career, and the new and finished ones", function()
		local c = real()
		same(parseCareer(deepClone(c)), c)
		same(parseCareer(deepClone(newCareer())), newCareer())
		local won = playOut(createTournament("club", "MS", hero(), 1), 99)
		same(parseCareer(deepClone({ unlocked = 1, best = {}, current = won })), { unlocked = 1, best = {}, current = won })
		local out = playOut(createTournament("masters", "XD", hero("female"), 2), 1)
		local oc = { unlocked = 4, best = { club = 3 }, current = out }
		same(parseCareer(deepClone(oc)), oc)
	end)

	T.it("accepts a multibyte UTF-8 name over 40 bytes when at most 40 characters", function()
		local thaiHero = hero()
		thaiHero.name = string.rep("ก", 17) -- 17 Thai chars = 51 UTF-8 bytes
		local t = createTournament("club", "MS", thaiHero, 7)
		local c: CareerProgress = { unlocked = 1, best = {}, current = t }
		same(parseCareer(deepClone(c)), c)
		-- invalid UTF-8 is rejected
		local invalid = deepClone(c)
		invalid.current.entrants[1].players[1].name = "\255\255"
		T.eq(parseCareer(invalid), nil, "invalid utf-8 name")
	end)

	local function tamper(fn: (c: any) -> ()): any
		local c = deepClone(real())
		fn(c)
		return c
	end

	T.it("rejects tampered careers", function()
		-- Note: Luau has no null vs undefined distinction (current = nil is a valid career with no tournament),
		-- so the web's "current missing" case becomes "current wrong type" here.
		local bad: { { name: string, raw: any } } = {
			{ name = "not an object", raw = 5 },
			{ name = "nil", raw = nil },
			{ name = "array", raw = {} },
			{ name = "unlocked 0", raw = tamper(function(c) c.unlocked = 0 end) },
			{ name = "unlocked 5", raw = tamper(function(c) c.unlocked = 5 end) },
			{ name = "unlocked fraction", raw = tamper(function(c) c.unlocked = 1.5 end) },
			{ name = "best out of range", raw = tamper(function(c) c.best.club = 9 end) },
			{ name = "best fraction", raw = tamper(function(c) c.best.club = 0.5 end) },
			{ name = "best unknown tier", raw = tamper(function(c) c.best.pro = 1 end) },
			{ name = "current wrong type", raw = tamper(function(c) c.current = "none" end) },
			{ name = "locked tier played", raw = tamper(function(c) c.unlocked = 1 end) },
			{ name = "match index out of range", raw = tamper(function(c) c.current.rounds[1][1].a = 99 end) },
			{ name = "zero index", raw = tamper(function(c) c.current.rounds[1][1].a = 0 end) },
			{ name = "negative index", raw = tamper(function(c) c.current.rounds[1][1].a = -1 end) },
			{ name = "winner not a or b", raw = tamper(function(c) c.current.rounds[1][2].winner = 5 end) },
			{ name = "stats over budget", raw = tamper(function(c) c.current.entrants[1].players[1].stats.speed = 11 end) },
			{ name = "stats NaN", raw = tamper(function(c) c.current.entrants[2].players[1].stats.speed = "x" end) },
			{ name = "unknown body", raw = tamper(function(c) c.current.entrants[2].players[1].stats.body = "giant" end) },
			{ name = "wrong bracket size", raw = tamper(function(c) table.remove(c.current.entrants) end) },
			{ name = "two humans", raw = tamper(function(c)
				for _, e in c.current.entrants do e.human = true end
			end) },
			{ name = "no human", raw = tamper(function(c)
				for _, e in c.current.entrants do e.human = false end
			end) },
			{ name = "bad status", raw = tamper(function(c) c.current.status = "draw" end) },
			{ name = "won but not the champion", raw = tamper(function(c) c.current.status = "won" end) },
			{ name = "bad tier", raw = tamper(function(c) c.current.tier = "pro" end) },
			{ name = "bad event", raw = tamper(function(c) c.current.event = "XX" end) },
			{ name = "event does not fit the players", raw = tamper(function(c) c.current.event = "WD" end) },
			{ name = "one player in doubles", raw = tamper(function(c) table.remove(c.current.entrants[4].players) end) },
			{ name = "name too long", raw = tamper(function(c) c.current.entrants[4].players[1].name = string.rep("x", 41) end) },
			{ name = "name not a string", raw = tamper(function(c) c.current.entrants[4].players[1].name = 7 end) },
			{ name = "round too short", raw = tamper(function(c) table.remove(c.current.rounds[1]) end) },
			{ name = "too many rounds", raw = tamper(function(c)
				for _ = 1, 4 do
					table.insert(c.current.rounds, deepClone(c.current.rounds[1]))
				end
			end) },
			{ name = "next round not from winners", raw = tamper(function(c) c.current.rounds[2][1].a = c.current.rounds[2][1].b end) },
			{ name = "entrant twice in round 1", raw = tamper(function(c) c.current.rounds[1][2].a = c.current.rounds[1][1].a end) },
			{ name = "unplayed human match decided early", raw = tamper(function(c)
				local hi = 0
				for i, e in c.current.entrants do
					if e.human then
						hi = i
						break
					end
				end
				for _, x in c.current.rounds[2] do
					if x.a == hi or x.b == hi then
						x.winner = hi
						break
					end
				end
			end) },
			{ name = "score not a string", raw = tamper(function(c) c.current.rounds[1][1].score = 12 end) },
			{ name = "seed not an integer", raw = tamper(function(c) c.current.seed = 1.5 end) },
		}
		for _, item in bad do
			T.eq(parseCareer(item.raw), nil, item.name)
		end
	end)

	T.it("never throws on odd input", function()
		local odd: { any } = {
			"x",
			1,
			true,
			{ unlocked = 1, best = {}, current = { entrants = false } },
			{
				unlocked = 1,
				best = {},
				current = {
					tier = "club",
					event = "MS",
					seed = 1,
					status = "playing",
					entrants = { {}, {}, {}, {}, {}, {}, {}, {} },
					rounds = { { false } },
				},
			},
		}
		T.eq(parseCareer(nil), nil)
		for _, v in odd do
			T.eq(parseCareer(v), nil)
		end
	end)
end)

return {}
