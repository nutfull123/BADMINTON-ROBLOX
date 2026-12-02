--!strict
-- Ported one to one from the web repo's src/tutorial/tutorial.test.ts. Drill order and replay indices are 1-based.
local T = require("./t")
local Drills = require("../src/shared/Drills")
local Physics = require("../src/shared/Physics")
local Shots = require("../src/shared/Shots")
local Sim = require("../src/shared/Sim")
local Types = require("../src/shared/Types")

type Attempt = Drills.Attempt
type DrillId = Drills.DrillId
type HitResult = Types.HitResult
type ShotType = Types.ShotType
type Stats = Types.Stats
type Vec3 = Types.Vec3

local stats: Stats = { gender = "male", body = "balanced", speed = 5, power = 5, recovery = 5, stamina = 5 }
local function at(x: number, z: number): Vec3
	return { x = x, y = 0, z = z }
end
local function hit(shot: ShotType): HitResult
	return {
		shot = shot,
		perfect = false,
		charge = 0,
		weak = false,
		launch = { pos = { x = 0, y = 1.5, z = 0 }, vel = { x = 0, y = 2, z = -8 } },
	}
end

-- The shot/state a drill is teaching: clear lands deep, drop lands short, smash is airborne, etc.
local function matchingAttempt(id: DrillId, successes: number): Attempt
	if id == "move" then
		return { reached = true }
	elseif id == "basic" then
		return { hit = hit("basic"), landing = at(0, -5), basicSide = if successes == 1 then "backhand" else "forehand" }
	elseif id == "clear" then
		return { hit = hit("clear"), landing = at(0, -5.5) }
	elseif id == "drop" then
		return { hit = hit("drop"), landing = at(0, -2) }
	elseif id == "smash" then
		return { hit = hit("smash"), landing = at(0, -4), airborne = true }
	elseif id == "net" then
		return { hit = hit("net"), landing = at(0, -2) }
	elseif id == "dive" then
		return { dived = true, gotUp = true }
	end
	return { hit = hit(if successes == 1 then "serveLong" else "serveShort"), landing = at(-1, -4), court = "right" }
end

local function wrongAttempt(id: DrillId): Attempt
	if id == "move" then
		return { reached = false }
	elseif id == "basic" then
		return { hit = hit("clear"), landing = at(0, -5), basicSide = "forehand" }
	elseif id == "clear" then
		return { hit = hit("drop"), landing = at(0, -2) }
	elseif id == "drop" then
		return { hit = hit("clear"), landing = at(0, -5.5) }
	elseif id == "smash" then
		return { hit = hit("smash"), landing = at(0, -4), airborne = false }
	elseif id == "net" then
		return { hit = hit("drop"), landing = at(0, -2) }
	elseif id == "dive" then
		return { dived = true, gotUp = false }
	end
	-- a short serve into the wrong service box
	return { hit = hit("serveShort"), landing = at(1, -4), court = "right" }
end

local IDS: { DrillId } = { "move", "basic", "clear", "drop", "smash", "net", "dive", "serve" }

T.describe("tutorial state machine", function()
	T.it("teaches the eight drills in the designed order", function()
		local t = Drills.createTutorial()
		for i, id in IDS do
			T.eq(t.drills[i].id, id, `drill {i}`)
			T.eq(Drills.DRILL_IDS[i], id, `DRILL_IDS {i}`)
		end
		T.eq(#t.drills, 8)
		T.eq(#Drills.DRILL_IDS, 8)
		T.eq(Drills.SUCCESSES_TO_PASS, 3)
	end)

	T.it("passes a drill after three successes and moves on", function()
		local t = Drills.createTutorial()
		local a, b = t.recordAttempt(matchingAttempt("move", 0)), t.recordAttempt(matchingAttempt("move", 1))
		T.truthy(a.passed and b.passed, "first two pass")
		T.eq(t.index, 1)
		T.eq(t.successes, 2)

		local third = t.recordAttempt(matchingAttempt("move", 2))
		T.truthy(third.passed, "third passes")
		T.eq(t.index, 2)
		T.eq(t.successes, 0)
		T.eq(t.current().id, "basic")
	end)

	T.it("does not pass a drill on a wrong attempt", function()
		local t = Drills.createTutorial()
		local p = t.recordAttempt(wrongAttempt("move"))
		T.eq(p.passed, false)
		T.eq(t.index, 1)
		T.eq(t.successes, 0)
	end)

	T.it("skip advances without successes and finishes after the last drill", function()
		local t = Drills.createTutorial()
		t.recordAttempt(matchingAttempt("move", 0)) -- a success must not survive a skip
		local p = t.skip()
		T.eq(p.done, false)
		T.eq(t.index, 2)
		T.eq(t.successes, 0)

		for _ = 1, 7 do
			t.skip()
		end
		T.eq(t.done, true)
		T.eq(t.current().id, "serve")
	end)

	T.it("replay resets the chosen drill", function()
		local t = Drills.createTutorial()
		for i = 0, 2 do
			t.recordAttempt(matchingAttempt("move", i))
		end
		T.eq(t.index, 2)
		t.recordAttempt(matchingAttempt("basic", 0))
		T.eq(t.successes, 1)

		local p = t.replay(1)
		T.eq(p.index, 1)
		T.eq(t.current().id, "move")
		T.eq(t.successes, 0)
		T.eq(t.attempts, 0)
		T.eq(t.done, false)

		t.replay(8)
		T.eq(t.current().id, "serve")
	end)

	T.it("each drill accepts a matching attempt and rejects a wrong one", function()
		for _, id: DrillId in IDS do
			local ok = Drills.createTutorial()
			while ok.current().id ~= id do
				ok.skip()
			end
			T.truthy(ok.recordAttempt(matchingAttempt(id, 0)).passed, `{id} should accept its matching attempt`)

			local bad = Drills.createTutorial()
			while bad.current().id ~= id do
				bad.skip()
			end
			T.eq(bad.recordAttempt(wrongAttempt(id)).passed, false, `{id} should reject a wrong attempt`)
			T.eq(bad.successes, 0)
		end
	end)

	T.it("marks a move target and advances it after each success", function()
		local t = Drills.createTutorial()
		local first = t.target()
		T.truthy(first, "first target")
		t.recordAttempt({ reached = true })
		local second = t.target()
		T.truthy(second, "second target")
		local a, b = first :: Vec3, second :: Vec3
		T.truthy(a.x ~= b.x or a.z ~= b.z, "target moved")
		t.skip()
		T.eq(t.target(), nil)
	end)

	T.it("every drill has a coach tip, Thai instruction, and updated shot button keys", function()
		for _, d in Drills.DRILLS do
			T.truthy(#d.tip > 10 and #d.tip < 200, `{d.id} tip`)
			T.truthy(#d.instruction > 0, `{d.id} instruction`)
			T.eq(string.find(d.keys, "Alt", 1, true), nil, `{d.id} must not reference Alt`)
			T.eq(string.find(d.keys, "LMB tap", 1, true), nil, `{d.id} must not reference LMB tap`)
		end
	end)
end)

T.describe("tutorial feeder", function()
	T.it("feeds a shuttle toward the near court for every drill that needs one", function()
		Shots.setRandom(function()
			return 0.5
		end)
		local player = Sim.createPlayer(stats, "near", { x = 0, y = 0, z = 3.5 })
		for _, d in Drills.createTutorial().drills do
			local s = d.feed({ player = player })
			if d.id == "move" or d.id == "serve" then
				T.eq(s, nil, `{d.id} is fed by the player, not the drill`)
			else
				T.truthy(s, `{d.id} should feed a shuttle`)
				local landing = Physics.predictLanding(s :: Types.ShuttleState)
				T.truthy(landing, `{d.id} feed should clear the net`)
				local l = landing :: Vec3
				T.truthy(l.z > 0, `{d.id} feed should land on the near side`)
				T.truthy(Physics.isInSingles(l, "near"), `{d.id} feed should be reachable in the near court`)
			end
		end
		Shots.setRandom(Shots.defaultRandom)
	end)

	T.it("feeds the kind of shuttle each drill teaches", function()
		Shots.setRandom(function()
			return 0.5
		end)
		local player = Sim.createPlayer(stats, "near", { x = 0, y = 0, z = 3.5 })
		local t = Drills.createTutorial()
		local function landingZ(id: DrillId): number
			for _, d in t.drills do
				if d.id == id then
					return (Physics.predictLanding(d.feed({ player = player }) :: Types.ShuttleState) :: Vec3).z
				end
			end
			error("no drill " .. id)
		end

		-- The clear, drop and smash drills all start with a deep lift to the back court.
		T.truthy(landingZ("clear") > 4.5, "clear")
		T.truthy(landingZ("drop") > 4.5, "drop")
		T.truthy(landingZ("smash") > 4.5, "smash")
		-- The net drill feeds a shuttle that falls near the net.
		T.truthy(landingZ("net") < 2.5, "net")
		-- The dive drill feeds a shuttle out to the side, so the player has to dive.
		T.truthy(landingZ("dive") < 3.5, "dive")
		Shots.setRandom(Shots.defaultRandom)
	end)
end)
