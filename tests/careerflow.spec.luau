--!strict
local T = require("./t")
local Career = require("../src/shared/Career")
local CareerFlow = require("../src/shared/CareerFlow")
local Economy = require("../src/shared/Economy")
local Sim = require("../src/shared/Sim")

type Profile = Economy.Profile

local SPEC = { gender = "male", body = "balanced", speed = 5, power = 5, recovery = 5, stamina = 5 }
local FEMALE = { gender = "female", body = "short", speed = 8, power = 3, recovery = 4, stamina = 5 }

local function withCharacter(spec: any): Profile
	local r = CareerFlow.createCharacter(Economy.newProfile(), "Tester", spec)
	assert(r.ok, r.reason)
	return r.profile
end

local function entered(p: Profile, tier: string, event: string, seed: number): Profile
	local r = CareerFlow.enter(p, tier, event, seed)
	assert(r.ok, r.reason)
	return r.profile
end

local function winAll(p: Profile): (Profile, CareerFlow.Report)
	local report: CareerFlow.Report? = nil
	for _ = 1, 10 do
		local r, rep = CareerFlow.applyResult(p, true, "15-9")
		assert(r.ok, r.reason)
		p, report = r.profile, rep
		T.eq(Economy.validProfile(p), true, "profile stays valid")
		if (report :: CareerFlow.Report).finished then
			break
		end
	end
	return p, report :: CareerFlow.Report
end

T.describe("character", function()
	T.it("a new character gets 20 points, a clean name, and refusals change nothing", function()
		local base = Economy.newProfile()
		local r = CareerFlow.createCharacter(base, "Tester", SPEC)
		T.eq(r.ok, true)
		T.eq((r.profile.character :: Economy.Character).name, "Tester")
		T.eq((r.profile.character :: Economy.Character).earnedPoints, 0)
		T.eq(base.character == nil, true, "input untouched")
		T.eq(Economy.validProfile(r.profile), true)
		local over = { gender = "male", body = "tall", speed = 8, power = 8, recovery = 5, stamina = 5 }
		T.eq(CareerFlow.createCharacter(base, "x", over).ok, false, "over the budget")
		T.eq(CareerFlow.createCharacter(base, "x", { gender = "male", body = "tall", speed = 11, power = 0, recovery = 0, stamina = 0 }).ok, false, "above 10")
		T.eq(CareerFlow.createCharacter(base, "x", { gender = "male", body = "tall", speed = 2.5, power = 5, recovery = 5, stamina = 5 }).ok, false, "fraction")
		T.eq(CareerFlow.createCharacter(base, "x", { gender = "robot", body = "tall", speed = 5, power = 5, recovery = 5, stamina = 5 }).ok, false, "gender")
		T.eq(CareerFlow.createCharacter(base, "x", "nope").ok, false)
		T.eq(CareerFlow.createCharacter(r.profile, "Again", SPEC).ok, false, "only one")
		local long = CareerFlow.createCharacter(base, string.rep("a", 60), SPEC)
		T.eq(#(long.profile.character :: Economy.Character).name, CareerFlow.NAME_MAX)
		T.eq((CareerFlow.createCharacter(base, "", SPEC).profile.character :: Economy.Character).name, "Player")
	end)

	T.it("stats move within 20 + earned points; gender and body stay; not during a tournament", function()
		local p = withCharacter(SPEC)
		local shift = { gender = "female", body = "tall", speed = 8, power = 2, recovery = 5, stamina = 5 }
		local r = CareerFlow.updateStats(p, shift)
		T.eq(r.ok, true)
		local c = r.profile.character :: Economy.Character
		T.eq(c.stats.speed, 8)
		T.eq(c.stats.gender, "male", "gender fixed")
		T.eq(c.stats.body, "balanced", "body fixed")
		local more = { gender = "male", body = "balanced", speed = 7, power = 6, recovery = 5, stamina = 5 }
		T.eq(CareerFlow.updateStats(p, more).ok, false, "23 > 20")
		local grown = table.clone(p)
		grown.character = { name = "Tester", stats = c.stats, earnedPoints = 3 }
		T.eq(CareerFlow.budget(grown), 23)
		T.eq(CareerFlow.updateStats(grown, more).ok, true, "23 <= 23")
		T.eq(CareerFlow.updateStats(Economy.newProfile(), SPEC).ok, false, "no character")
		local playing = entered(p, "club", "MS", 7)
		T.eq(CareerFlow.updateStats(playing, SPEC).ok, false, "during a tournament")
	end)
end)

T.describe("entering", function()
	T.it("needs a character, an unlocked tier and an event that fits", function()
		T.eq(CareerFlow.enter(Economy.newProfile(), "club", "MS", 1).ok, false, "no character")
		local p = withCharacter(SPEC)
		T.eq(CareerFlow.enter(p, "regional", "MS", 1).ok, false, "locked")
		T.eq(CareerFlow.enter(p, "castle", "MS", 1).ok, false, "unknown tier")
		T.eq(CareerFlow.enter(p, "club", "WS", 1).ok, false, "a man in women's singles")
		T.eq(CareerFlow.enter(p, "club", "MS", 1.5).ok, false, "bad seed")
		T.eq(CareerFlow.enter(p, "club", "MS", -1).ok, false, "bad seed")
		local f = withCharacter(FEMALE)
		T.eq(CareerFlow.enter(f, "club", "MS", 1).ok, false, "a woman in men's singles")
		for _, ev in { "WS", "WD", "XD" } do
			T.eq(CareerFlow.enter(f, "club", ev, 1).ok, true, ev)
		end
		local t = entered(p, "club", "MD", 11)
		T.eq(Economy.validProfile(t), true)
		T.eq(CareerFlow.enter(t, "club", "MS", 2).ok, false, "already playing")
		T.eq(p.tournament == nil, true, "input untouched")
	end)
end)

T.describe("the match plan", function()
	T.it("singles: character near, one bot far, one game before the semi-finals", function()
		local p = entered(withCharacter(SPEC), "club", "MS", 5)
		local plan = CareerFlow.plan(p) :: CareerFlow.Plan
		T.eq(plan.doubles, false)
		T.eq(plan.match.roundName, "QF")
		T.eq(plan.format.gamesToWin, 1)
		T.eq(plan.botLevel, "easy")
		T.eq(plan.stats.near[1].speed, 5)
		T.eq(plan.botNames.near[1], "Tester")
		T.eq(#plan.stats.far, 1)
		T.eq(plan.botNames.far[1], plan.match.opponent.players[1].name)
	end)

	T.it("doubles: the bot partner near, two opponents far; mixed gives the partner the other gender", function()
		local p = entered(withCharacter(FEMALE), "club", "XD", 9)
		local plan = CareerFlow.plan(p) :: CareerFlow.Plan
		T.eq(plan.doubles, true)
		T.eq(#plan.stats.near, 2)
		T.eq(#plan.stats.far, 2)
		T.eq(plan.stats.near[1].gender, "female")
		T.eq(plan.stats.near[2].gender, "male")
		T.truthy(plan.botNames.near[2] ~= nil and plan.botNames.near[2] ~= "Tester")
	end)

	T.it("the semi-finals are full matches", function()
		local p = entered(withCharacter(SPEC), "club", "MS", 5)
		p = CareerFlow.applyResult(p, true, "15-9").profile
		local plan = CareerFlow.plan(p) :: CareerFlow.Plan
		T.eq(plan.match.roundName, "SF")
		T.eq(plan.format.gamesToWin, 2)
		T.eq(CareerFlow.plan(Economy.newProfile()) == nil, true)
	end)

	T.it("the score reads from the character's side", function()
		local r = { score = { near = 15, far = 11 } }
		T.eq(CareerFlow.scoreString(r, "near"), "15-11")
		T.eq(CareerFlow.scoreString(r, "far"), "11-15")
		local g = { score = { near = 15, far = 12 }, gameScores = { { near = 13, far = 15 }, { near = 15, far = 9 }, { near = 15, far = 12 } } }
		T.eq(CareerFlow.scoreString(g, "near"), "13-15 15-9 15-12")
		T.eq(CareerFlow.scoreString(g, "far"), "15-13 9-15 12-15")
		T.eq(CareerFlow.validScore("13-15 15-9 15-12"), true)
		T.eq(CareerFlow.validScore("15-x"), false)
		T.eq(CareerFlow.validScore("1-1 1-1 1-1 1-1"), false)
		T.eq(CareerFlow.validScore(5), false)
	end)
end)

T.describe("results", function()
	T.it("a win advances, earns match points and records the score", function()
		local p = entered(withCharacter(SPEC), "club", "MS", 3)
		local r, rep = CareerFlow.applyResult(p, true, "15-9")
		local report = rep :: CareerFlow.Report
		T.eq(r.ok, true)
		T.eq(report.finished, false)
		T.eq(report.pointsEarned, 0.25, "easy bot win")
		T.eq(report.roundName, "QF")
		T.eq((r.profile.character :: Economy.Character).earnedPoints, 0.25)
		T.eq(#(r.profile.tournament :: any).rounds, 2)
		T.eq((p.character :: Economy.Character).earnedPoints, 0, "input untouched")
		T.eq(Economy.validProfile(r.profile), true)
	end)

	T.it("a loss ends the tournament; no coins below the semi-finals", function()
		local p = entered(withCharacter(SPEC), "club", "MS", 3)
		local r, rep = CareerFlow.applyResult(p, false, "9-15")
		local report = rep :: CareerFlow.Report
		T.eq(report.finished, true)
		T.eq(report.status, "out")
		T.eq(report.coins, 0)
		T.eq(report.pointsEarned, 0.0625)
		T.eq(r.profile.coins, p.coins)
		T.eq(r.profile.tournament == nil, true)
		T.eq((r.profile.career :: any).best.club, 0)
		T.eq((r.profile.career :: any).unlocked, 1)
		T.eq(CareerFlow.applyResult(r.profile, true, "15-9").ok, false, "nothing left to play")
	end)

	T.it("winning the club open: points, 50 coins, the club rackets, the regional tier", function()
		local p = entered(withCharacter(SPEC), "club", "MD", 21)
		local done, report = winAll(p)
		T.eq(report.status, "won")
		T.eq(report.bonus, 0.5)
		T.eq(report.coins, 50)
		T.eq(report.unlockedTier, "regional")
		T.eq(#report.rackets, 3)
		T.eq(done.owned.firstRally, true)
		T.eq(done.owned.easyBreeze, true)
		T.eq(done.coins, p.coins + 50)
		T.eq((done.career :: any).unlocked, 2)
		T.eq((done.career :: any).best.club, 3)
		T.eq(done.tournament == nil, true)
		-- 3 wins at 0.25 + 0.5 bonus
		T.near((done.character :: Economy.Character).earnedPoints, 1.25, 1e-9)
		T.eq(report.totalPoints, (done.character :: Economy.Character).earnedPoints)
		-- winning it again gives the coins but no new rackets
		local again, rep2 = winAll(entered(done, "club", "MS", 4))
		T.eq(#rep2.rackets, 0)
		T.eq(again.coins, done.coins + 50)
	end)

	T.it("a finalist gets half the coins and opens the next tier; a semi-finalist only the tier", function()
		local p = entered(withCharacter(SPEC), "club", "MS", 8)
		for _ = 1, 2 do
			p = CareerFlow.applyResult(p, true, "15-9").profile
		end
		local r, rep = CareerFlow.applyResult(p, false, "9-15 9-15")
		local report = rep :: CareerFlow.Report
		T.eq(report.status, "out")
		T.eq(report.coins, 25, "finalist")
		T.eq(report.unlockedTier, "regional")
		T.eq((r.profile.career :: any).best.club, 2)
		local s = entered(withCharacter(SPEC), "club", "MS", 8)
		s = CareerFlow.applyResult(s, true, "15-9").profile
		local sr, srep = CareerFlow.applyResult(s, false, "9-15 9-15")
		T.eq((srep :: CareerFlow.Report).coins, 0, "semi-finalist")
		T.eq((srep :: CareerFlow.Report).bonus, 0.125)
		T.eq((srep :: CareerFlow.Report).unlockedTier, "regional")
		T.eq(sr.profile.coins, s.coins)
	end)

	T.it("earned points are capped at 20", function()
		local p = entered(withCharacter(SPEC), "club", "MS", 8)
		local c = p.character :: Economy.Character
		p.character = { name = c.name, stats = c.stats, earnedPoints = 19.9 }
		local r = CareerFlow.applyResult(p, true, "15-9")
		T.eq((r.profile.character :: Economy.Character).earnedPoints, 20)
		T.eq(Economy.validProfile(r.profile), true)
	end)

	T.it("abandoning gives no bonus and no coins and plays the bracket out", function()
		local p = entered(withCharacter(SPEC), "club", "MS", 8)
		local r, rep = CareerFlow.abandon(p)
		local report = rep :: CareerFlow.Report
		T.eq(r.ok, true)
		T.eq(report.abandoned, true)
		T.eq(report.finished, true)
		T.eq(report.bonus, 0)
		T.eq(report.coins, 0)
		T.eq(r.profile.coins, p.coins)
		T.eq(r.profile.tournament == nil, true)
		T.eq(CareerFlow.abandon(r.profile).ok, false)
	end)

	T.it("a bad score is refused", function()
		local p = entered(withCharacter(SPEC), "club", "MS", 8)
		T.eq(CareerFlow.applyResult(p, true, "won").ok, false)
		T.eq(CareerFlow.applyResult(Economy.newProfile(), true, "15-9").ok, false)
	end)

	T.it("every tier can be entered once unlocked, every event of both genders plays through", function()
		for _, spec in { SPEC, FEMALE } do
			for _, ev in Career.eventsFor(spec.gender :: any) do
				local p = withCharacter(spec)
				p.career = { unlocked = 4, best = {}, current = nil }
				for _, tier in { "club", "regional", "national", "masters" } do
					local done, report = winAll(entered(p, tier, ev, 1234))
					T.eq(report.status, "won", `{ev} {tier}`)
					T.eq(done.owned.emberFang ~= nil, tier == "masters", tier)
				end
			end
		end
	end)
end)

T.describe("stat budget", function()
	T.it("a character at the cap has the full 40", function()
		local p = withCharacter(SPEC)
		p.character = { name = "Tester", stats = { gender = "male", body = "balanced", speed = 10, power = 10, recovery = 10, stamina = 10 }, earnedPoints = 20 }
		T.eq(Economy.validProfile(p), true)
		T.eq(Sim.validateStats((p.character :: Economy.Character).stats, CareerFlow.budget(p)), nil)
	end)
end)

T.describe("every profile flow produces a savable profile (Economy.validSave)", function()
	T.it("career, shop and Robux results all pass validSave", function()
		local RobuxStore = require("../src/shared/RobuxStore")
		local p = withCharacter(SPEC)
		T.truthy(Economy.validSave(p), "createCharacter")
		p = entered(p, "club", "MS", 7)
		T.truthy(Economy.validSave(p), "enter")
		local r = CareerFlow.applyResult(p, false, "15-11")
		T.truthy(r.ok and Economy.validSave(r.profile), "applyResult")
		local a = CareerFlow.abandon(entered(withCharacter(SPEC), "club", "MS", 8))
		T.truthy(a.ok and Economy.validSave(a.profile), "abandon")
		local b = Economy.buy(r.profile, "firstRally")
		T.truthy(b.ok and Economy.validSave(b.profile), "buy")
		local e = Economy.equip(b.profile, "firstRally", "spare1")
		T.truthy(e.ok and Economy.validSave(e.profile), "equip")
		local g = RobuxStore.grant(e.profile, "pid-save", { kind = "box" }, 0.3)
		T.truthy(g.ok and Economy.validSave(g.profile), "grant")
	end)
end)
