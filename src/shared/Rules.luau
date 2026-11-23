--!strict
-- Pure match rules (BWF scoring, serve order, doubles service courts). Port of the web repo's src/rules/index.ts.
-- No Roblox globals. Slots are 1-based (1 | 2); see Types.
local Types = require("./Types")

type GameScore = Types.GameScore
type MatchConfig = Types.MatchConfig
type MatchState = Types.MatchState
type Side = Types.Side
type Slot = Types.Slot

local Rules = {}

Rules.FORMAT_3X15 = {
	pointsToWin = 15,
	deuceAt = 14,
	cap = 21,
	gamesToWin = 2,
	intervalAt = 8,
} :: MatchConfig

Rules.FORMAT_3X21 = {
	pointsToWin = 21,
	deuceAt = 20,
	cap = 30,
	gamesToWin = 2,
	intervalAt = 11,
} :: MatchConfig

-- One game to 15, used for the early career rounds. The single game is the deciding game, so ends change at the interval.
Rules.FORMAT_1X15 = {
	pointsToWin = 15,
	deuceAt = 14,
	cap = 21,
	gamesToWin = 1,
	intervalAt = 8,
} :: MatchConfig

local function opposite(side: Side): Side
	return if side == "near" then "far" else "near"
end

local function otherSlot(s: Slot): Slot
	return if s == 1 then 2 else 1
end

-- A game is won by two points from pointsToWin on, or by whoever reaches the cap
-- first. deuceAt is always pointsToWin - 1, so "from deuceAt-all win by two" is
-- exactly this: at 14-all (3x15) or 20-all (3x21) no one can be two clear.
local function gameWinner(config: MatchConfig, score: GameScore): Side?
	for _, side: Side in ({ "near", "far" } :: { Side }) do
		local own = score[side]
		local other = score[opposite(side)]
		if own >= config.cap then
			return side
		end
		if own >= config.pointsToWin and own - other >= 2 then
			return side
		end
	end
	return nil
end

-- A fresh match: no games played, the given side serves first. Serving from the
-- right court follows from the server's own score being 0 (even).
function Rules.createMatch(config: MatchConfig, firstServer: Side, doubles: boolean?): MatchState
	return {
		config = table.clone(config),
		score = { near = 0, far = 0 },
		completedGames = {},
		gamesWon = { near = 0, far = 0 },
		server = firstServer,
		serviceCourt = "right",
		endsSwapped = false,
		intervalNow = false,
		winner = nil,
		doubles = doubles == true,
		rightCourt = { near = 1, far = 1 },
	}
end

-- Pure reducer: the rally winner scores a point and serves the next rally.
-- Always returns a new object; `state` is never mutated.
function Rules.awardRally(state: MatchState, rallyWinner: Side): MatchState
	local completed: { GameScore } = {}
	for i, g in state.completedGames do
		completed[i] = g
	end
	local next: MatchState = {
		config = state.config,
		score = table.clone(state.score),
		completedGames = completed,
		gamesWon = table.clone(state.gamesWon),
		server = state.server,
		serviceCourt = state.serviceCourt,
		endsSwapped = state.endsSwapped,
		doubles = state.doubles,
		rightCourt = table.clone(state.rightCourt),
		intervalNow = state.intervalNow,
		winner = state.winner,
	}

	-- Once the match is over nothing changes any more.
	if state.winner ~= nil then
		return next
	end

	local leadBefore = math.max(state.score.near, state.score.far)
	next.score[rallyWinner] += 1
	-- BWF Law 11.3.1: in doubles, when the serving side wins a rally its partners swap service courts;
	-- when the receiving side wins (Law 11.3.2), nobody swaps courts.
	if state.doubles and rallyWinner == state.server then
		next.rightCourt[rallyWinner] = otherSlot(state.rightCourt[rallyWinner])
	end
	next.server = rallyWinner
	-- The server stands in the right service court on an even own score, left on odd.
	next.serviceCourt = if next.score[rallyWinner] % 2 == 0 then "right" else "left"

	-- The interval happens once per game, on the rally where the leading score
	-- first reaches intervalAt.
	next.intervalNow = leadBefore < state.config.intervalAt
		and math.max(next.score.near, next.score.far) == state.config.intervalAt
	if next.intervalNow then
		-- In the deciding game (all other games played) the ends also change now.
		local isDecidingGame = #state.completedGames == state.config.gamesToWin * 2 - 2
		if isDecidingGame then
			next.endsSwapped = not next.endsSwapped
		end
	end

	local wonBy: Side? = gameWinner(state.config, next.score)
	if wonBy ~= nil then
		table.insert(next.completedGames, table.clone(next.score))
		next.gamesWon[wonBy] += 1
		-- The next game starts 0-0 with the game winner serving from the right and slot 1 of each side in the right court.
		next.score = { near = 0, far = 0 }
		next.server = wonBy
		next.serviceCourt = "right"
		next.rightCourt = { near = 1, far = 1 }
		next.intervalNow = false
		-- Ends change after every game.
		next.endsSwapped = not next.endsSwapped
		if next.gamesWon[wonBy] >= state.config.gamesToWin then
			next.winner = wonBy
		end
	end
	return next
end

-- The serving side's player in the service court for its score (BWF Law 11.1). Singles: always 1.
function Rules.serverSlot(state: MatchState): Slot
	if not state.doubles then
		return 1
	end
	local right = state.rightCourt[state.server]
	return if state.serviceCourt == "right" then right else otherSlot(right)
end

-- The receiving side's player in the same-named (diagonal) service court (BWF Law 11.1.4). Singles: always 1.
function Rules.receiverSlot(state: MatchState): Slot
	if not state.doubles then
		return 1
	end
	local right = state.rightCourt[opposite(state.server)]
	return if state.serviceCourt == "right" then right else otherSlot(right)
end

return Rules
