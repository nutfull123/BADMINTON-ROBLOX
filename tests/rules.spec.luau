--!strict
-- Ported one to one from the web repo's src/rules/index.test.ts and format1x15.test.ts.
-- Slots are 1-based here (the web's 0 | 1 become 1 | 2); everything else is unchanged.
local T = require("./t")
local Rules = require("../src/shared/Rules")
local Types = require("../src/shared/Types")

type MatchState = Types.MatchState
type Side = Types.Side
type Slot = Types.Slot
type ServiceCourt = Types.ServiceCourt

local FORMAT_3X15, FORMAT_3X21, FORMAT_1X15 = Rules.FORMAT_3X15, Rules.FORMAT_3X21, Rules.FORMAT_1X15
local awardRally, createMatch, serverSlot, receiverSlot = Rules.awardRally, Rules.createMatch, Rules.serverSlot, Rules.receiverSlot

-- Structural equality (toEqual): a stable string with sorted keys; nil fields are simply absent.
local function ser(v: any): string
	if type(v) ~= "table" then
		return if type(v) == "string" then `"{v}"` else tostring(v)
	end
	local keys = {}
	for k in v do
		table.insert(keys, tostring(k))
	end
	table.sort(keys)
	local parts = {}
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

-- Fold a list of rally winners through the pure reducer.
local function play(state: MatchState, winners: { Side }): MatchState
	for _, w: Side in winners do
		state = awardRally(state, w)
	end
	return state
end

-- Alternating winners keep the game tied: after 2n rallies it is n-all.
local function alternate(rallies: number): { Side }
	local out: { Side } = {}
	for i = 0, rallies - 1 do
		table.insert(out, if i % 2 == 0 then "near" else "far")
	end
	return out
end

local function farFirst(rallies: number): { Side }
	local out: { Side } = {}
	for i, s in alternate(rallies) do
		out[i] = if s == "near" then "far" else "near"
	end
	return out
end

local function run(side: Side, count: number): { Side }
	local out: { Side } = {}
	for i = 1, count do
		out[i] = side
	end
	return out
end

local function clone(v: any): any
	if type(v) ~= "table" then
		return v
	end
	local out = {}
	for k, x in v do
		out[k] = clone(x)
	end
	return out
end

T.describe("match formats", function()
	T.it("FORMAT_3X15 is best of 3 to 15, deuce at 14, cap 21, interval at 8", function()
		same(FORMAT_3X15, { pointsToWin = 15, deuceAt = 14, cap = 21, gamesToWin = 2, intervalAt = 8 })
	end)

	T.it("FORMAT_3X21 is best of 3 to 21, deuce at 20, cap 30, interval at 11", function()
		same(FORMAT_3X21, { pointsToWin = 21, deuceAt = 20, cap = 30, gamesToWin = 2, intervalAt = 11 })
	end)
end)

T.describe("createMatch", function()
	T.it("starts 0-0, no games played, given server serving from the right court", function()
		local state = createMatch(FORMAT_3X15, "far")
		same(state, {
			config = FORMAT_3X15,
			score = { near = 0, far = 0 },
			completedGames = {},
			gamesWon = { near = 0, far = 0 },
			server = "far",
			serviceCourt = "right",
			endsSwapped = false,
			intervalNow = false,
			winner = nil,
			doubles = false,
			rightCourt = { near = 1, far = 1 },
		})
	end)
end)

T.describe("awardRally", function()
	T.it("gives the rally winner a point and the next serve", function()
		local start = createMatch(FORMAT_3X15, "near")
		local after = awardRally(start, "far")
		same(after.score, { near = 0, far = 1 })
		T.eq(after.server, "far")
	end)
end)

T.describe("service court", function()
	T.it("is right on the server own even score and left on odd", function()
		local start = createMatch(FORMAT_3X15, "near")
		T.eq(start.serviceCourt, "right")
		local one = awardRally(start, "near")
		T.eq(one.serviceCourt, "left")
		local two = awardRally(one, "near")
		T.eq(two.serviceCourt, "right")
		local three = awardRally(two, "near")
		T.eq(three.serviceCourt, "left")
	end)

	T.it("puts a receiver who wins the rally on serve from their own parity", function()
		local start = createMatch(FORMAT_3X15, "near")
		local farOne = awardRally(start, "far")
		T.eq(farOne.server, "far")
		T.eq(farOne.serviceCourt, "left")
		local farTwo = awardRally(farOne, "far")
		T.eq(farTwo.serviceCourt, "right")
	end)
end)

T.describe("winning a game", function()
	T.it("wins at 15 when two points clear", function()
		local s = play(createMatch(FORMAT_3X15, "near"), alternate(27)) -- 14-13
		same(s.score, { near = 14, far = 13 })
		local won = awardRally(s, "near")
		same(won.completedGames, { { near = 15, far = 13 } })
		same(won.gamesWon, { near = 1, far = 0 })
	end)

	T.it("does not win at 15-14 and wins 16-14 from deuce", function()
		local tied = play(createMatch(FORMAT_3X15, "near"), alternate(28)) -- 14-14
		same(tied.score, { near = 14, far = 14 })
		local at15 = awardRally(tied, "near")
		same(at15.score, { near = 15, far = 14 })
		same(at15.completedGames, {})
		local at16 = awardRally(at15, "near")
		same(at16.completedGames, { { near = 16, far = 14 } })
	end)

	T.it("caps the game at 21-20 in 3x15", function()
		local tied = play(createMatch(FORMAT_3X15, "near"), alternate(40)) -- 20-20
		same(tied.score, { near = 20, far = 20 })
		local won = awardRally(tied, "far")
		same(won.completedGames, { { near = 20, far = 21 } })
	end)

	T.it("caps the game at 30-29 in 3x21", function()
		local tied = play(createMatch(FORMAT_3X21, "near"), alternate(58)) -- 29-29
		same(tied.score, { near = 29, far = 29 })
		local won = awardRally(tied, "near")
		same(won.completedGames, { { near = 30, far = 29 } })
	end)
end)

T.describe("between games", function()
	local function gameOneToNear()
		return awardRally(play(createMatch(FORMAT_3X15, "near"), alternate(27)), "near") -- 15-13
	end

	T.it("resets the score and starts the next game with the winner serving from the right", function()
		local nextGame = gameOneToNear()
		same(nextGame.score, { near = 0, far = 0 })
		T.eq(nextGame.server, "near")
		T.eq(nextGame.serviceCourt, "right")
		T.eq(nextGame.intervalNow, false)
		same(nextGame.completedGames, { { near = 15, far = 13 } })
		same(nextGame.gamesWon, { near = 1, far = 0 })
	end)

	T.it("flips the ends after each game", function()
		local afterOne = gameOneToNear()
		T.eq(afterOne.endsSwapped, true)

		local afterTwo = awardRally(play(afterOne, farFirst(27)), "far") -- far 15-13
		same(afterTwo.completedGames, { { near = 15, far = 13 }, { near = 13, far = 15 } })
		T.eq(afterTwo.server, "far")
		T.eq(afterTwo.endsSwapped, false)
	end)
end)

T.describe("interval", function()
	T.it("is true only on the rally where the leader first reaches 8 in 3x15", function()
		local seven = play(createMatch(FORMAT_3X15, "near"), run("near", 7))
		same(seven.score, { near = 7, far = 0 })
		T.eq(seven.intervalNow, false)

		local eight = awardRally(seven, "near")
		T.eq(eight.intervalNow, true)
		T.eq(eight.endsSwapped, false)

		local nine = awardRally(eight, "near")
		T.eq(nine.intervalNow, false)
	end)

	T.it("triggers when the other side is the first to lead at 8", function()
		local nearSeven = play(createMatch(FORMAT_3X15, "near"), run("near", 7))
		local farOne = awardRally(nearSeven, "far") -- 7-1, leader still 7
		T.eq(farOne.intervalNow, false)
		local farTwo = awardRally(farOne, "far") -- 7-2
		T.eq(farTwo.intervalNow, false)
		local farEight = play(farTwo, run("far", 6)) -- far reaches 8
		same(farEight.score, { near = 7, far = 8 })
		T.eq(farEight.intervalNow, true)
	end)

	T.it("uses 11 as the interval in 3x21", function()
		local ten = play(createMatch(FORMAT_3X21, "near"), run("near", 10))
		T.eq(ten.intervalNow, false)
		T.eq(awardRally(ten, "near").intervalNow, true)
	end)
end)

T.describe("deciding game", function()
	local function intoGameThree(): MatchState
		local afterOne = awardRally(play(createMatch(FORMAT_3X15, "near"), alternate(27)), "near")
		return awardRally(play(afterOne, farFirst(27)), "far")
	end

	T.it("changes ends when a side first reaches 8 in the third game", function()
		local gameThree = intoGameThree()
		T.eq(#gameThree.completedGames, 2)
		T.eq(gameThree.endsSwapped, false)

		local seven = play(gameThree, run("near", 7))
		T.eq(seven.endsSwapped, false)

		local eight = awardRally(seven, "near")
		T.eq(eight.intervalNow, true)
		T.eq(eight.endsSwapped, true)

		local nine = awardRally(eight, "near")
		T.eq(nine.endsSwapped, true)
	end)
end)

T.describe("match end", function()
	local function nearWinsGame(state: MatchState): MatchState
		return awardRally(play(state, alternate(27)), "near") -- 15-13
	end

	T.it("sets the winner once a side has two games and freezes the match", function()
		local afterTwo = nearWinsGame(nearWinsGame(createMatch(FORMAT_3X15, "near")))
		same(afterTwo.gamesWon, { near = 2, far = 0 })
		T.eq(#afterTwo.completedGames, 2)
		T.eq(afterTwo.winner, "near")

		local extra = awardRally(afterTwo, "far")
		T.truthy(extra ~= afterTwo, "extra is a new object")
		same(extra.score, afterTwo.score)
		same(extra.gamesWon, afterTwo.gamesWon)
		same(extra.completedGames, afterTwo.completedGames)
		T.eq(extra.winner, "near")
	end)

	T.it("leaves the match open after only one game", function()
		T.eq(nearWinsGame(createMatch(FORMAT_3X15, "near")).winner, nil)
	end)
end)

T.describe("purity", function()
	T.it("returns new objects and never mutates the given state", function()
		local state = play(createMatch(FORMAT_3X15, "near"), alternate(28)) -- 14-14
		local snapshot = clone(state)

		local after = awardRally(state, "near")

		same(state, snapshot)
		T.truthy(after ~= state)
		T.truthy(after.score ~= state.score)
		T.truthy(after.completedGames ~= state.completedGames)
		T.truthy(after.gamesWon ~= state.gamesWon)
	end)

	T.it("does not mutate the state when the rally ends a game", function()
		local state = play(createMatch(FORMAT_3X15, "near"), alternate(27)) -- 14-13
		local snapshot = clone(state)

		awardRally(state, "near")

		same(state, snapshot)
	end)
end)

T.describe("3x21 deuce", function()
	T.it("plays on from 20-all and wins at 22-20", function()
		local tied = play(createMatch(FORMAT_3X21, "near"), alternate(40)) -- 20-20
		local at21 = awardRally(tied, "near")
		same(at21.score, { near = 21, far = 20 })
		same(at21.completedGames, {})
		local at22 = awardRally(at21, "near")
		same(at22.completedGames, { { near = 22, far = 20 } })
	end)
end)

T.describe("doubles service order (BWF Law 11)", function()
	T.it("matches the 8-rally worked example from doubles-rules.md (N1=near 1, N2=near 2, F1=far 1, F2=far 2)", function()
		local s = createMatch(FORMAT_3X15, "near", true)
		-- Initial 0-0 before Rally 1: N1 (1) serves from right to F1 (1)
		same(s.score, { near = 0, far = 0 })
		T.eq(s.server, "near")
		T.eq(s.serviceCourt, "right")
		T.eq(serverSlot(s), 1)
		T.eq(receiverSlot(s), 1)

		type Rally = {
			winner: Side,
			scoreAfter: { near: number, far: number },
			nextServer: Side,
			nextCourt: ServiceCourt,
			nextServerSlot: Slot,
			nextReceiverSlot: Slot,
		}
		local rallies: { Rally } = {
			-- Rally 1: near wins -> 1-0, N1 (1) serves from left to F2 (2)
			{ winner = "near", scoreAfter = { near = 1, far = 0 }, nextServer = "near", nextCourt = "left", nextServerSlot = 1, nextReceiverSlot = 2 },
			-- Rally 2: far wins -> 1-1, F2 (2) serves from left to N1 (1)
			{ winner = "far", scoreAfter = { near = 1, far = 1 }, nextServer = "far", nextCourt = "left", nextServerSlot = 2, nextReceiverSlot = 1 },
			-- Rally 3: far wins -> 1-2, F2 (2) serves from right to N2 (2)
			{ winner = "far", scoreAfter = { near = 1, far = 2 }, nextServer = "far", nextCourt = "right", nextServerSlot = 2, nextReceiverSlot = 2 },
			-- Rally 4: far wins -> 1-3, F2 (2) serves from left to N1 (1)
			{ winner = "far", scoreAfter = { near = 1, far = 3 }, nextServer = "far", nextCourt = "left", nextServerSlot = 2, nextReceiverSlot = 1 },
			-- Rally 5: near wins -> 2-3, N2 (2) serves from right to F1 (1)
			{ winner = "near", scoreAfter = { near = 2, far = 3 }, nextServer = "near", nextCourt = "right", nextServerSlot = 2, nextReceiverSlot = 1 },
			-- Rally 6: near wins -> 3-3, N2 (2) serves from left to F2 (2)
			{ winner = "near", scoreAfter = { near = 3, far = 3 }, nextServer = "near", nextCourt = "left", nextServerSlot = 2, nextReceiverSlot = 2 },
			-- Rally 7: far wins -> 3-4, F1 (1) serves from right to N1 (1)
			{ winner = "far", scoreAfter = { near = 3, far = 4 }, nextServer = "far", nextCourt = "right", nextServerSlot = 1, nextReceiverSlot = 1 },
			-- Rally 8: near wins -> 4-4, N1 (1) serves from right to F1 (1)
			{ winner = "near", scoreAfter = { near = 4, far = 4 }, nextServer = "near", nextCourt = "right", nextServerSlot = 1, nextReceiverSlot = 1 },
		}

		for _, r in rallies do
			s = awardRally(s, r.winner)
			same(s.score, r.scoreAfter)
			T.eq(s.server, r.nextServer)
			T.eq(s.serviceCourt, r.nextCourt)
			T.eq(serverSlot(s), r.nextServerSlot)
			T.eq(receiverSlot(s), r.nextReceiverSlot)
		end
	end)

	T.it("cycles serve N1 -> F2 -> N2 -> F1 -> N1 across consecutive side-outs (Law 11.4)", function()
		local function tag(s: MatchState): string
			return `{if s.server == "near" then "N" else "F"}{serverSlot(s)}`
		end
		local s = createMatch(FORMAT_3X15, "near", true)
		T.eq(tag(s), "N1")

		s = awardRally(s, "far") -- side-out 1: 0-1
		T.eq(tag(s), "F2")

		s = awardRally(s, "near") -- side-out 2: 1-1
		T.eq(tag(s), "N2")

		s = awardRally(s, "far") -- side-out 3: 1-2
		T.eq(tag(s), "F1")

		s = awardRally(s, "near") -- side-out 4: 2-2
		T.eq(tag(s), "N1")
	end)

	T.it("resets rightCourt to { near = 1, far = 1 } at the start of a new game and never mutates rightCourt in singles", function()
		-- Doubles: play 15 straight points for near (odd number of points won while serving swaps near's rightCourt to 2 before game end)
		local doublesState = createMatch(FORMAT_3X15, "near", true)
		doublesState = awardRally(doublesState, "near") -- 1-0 -> rightCourt.near == 2
		same(doublesState.rightCourt, { near = 2, far = 1 })
		for _ = 1, 14 do
			doublesState = awardRally(doublesState, "near")
		end
		same(doublesState.completedGames, { { near = 15, far = 0 } })
		same(doublesState.score, { near = 0, far = 0 })
		same(doublesState.rightCourt, { near = 1, far = 1 })
		T.eq(serverSlot(doublesState), 1)
		T.eq(receiverSlot(doublesState), 1)

		-- Singles: rightCourt stays { near = 1, far = 1 } and serverSlot/receiverSlot stay 1
		local singlesState = createMatch(FORMAT_3X15, "near", false)
		for _, w: Side in ({ "near", "near", "far", "near", "far", "far" } :: { Side }) do
			singlesState = awardRally(singlesState, w)
			same(singlesState.rightCourt, { near = 1, far = 1 })
			T.eq(serverSlot(singlesState), 1)
			T.eq(receiverSlot(singlesState), 1)
		end
	end)
end)

T.describe("FORMAT_1X15", function()
	T.it("is one game to 15 with deuce at 14, cap 21, interval at 8", function()
		same(FORMAT_1X15, { pointsToWin = 15, deuceAt = 14, cap = 21, gamesToWin = 1, intervalAt = 8 })
	end)

	T.it("changes ends at the interval (8) and ends the match after one game", function()
		local s = createMatch(FORMAT_1X15, "near")
		s = play(s, run("near", 8))
		T.eq(s.intervalNow, true)
		T.eq(s.endsSwapped, true)
		s = play(s, run("near", 7))
		T.eq(s.winner, "near")
		same(s.completedGames, { { near = 15, far = 0 } })
		T.eq(s.gamesWon.near, 1)
	end)

	T.it("needs two clear points from 14-all", function()
		local s = play(createMatch(FORMAT_1X15, "near"), alternate(28)) -- 14-14
		s = play(s, { "near", "far", "near" }) -- 15-15, then 16-15: not over
		T.eq(s.winner, nil)
		s = play(s, { "near" })
		T.eq(s.winner, "near")
	end)
end)
