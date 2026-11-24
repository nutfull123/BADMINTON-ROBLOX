--!strict
-- Pure Elo-style ranking for 1v1 and 2v2 badminton. No Roblox globals.
-- Start 1000, K = 40 for the first 10 placement games then 20, floor at 100, integer ratings, win/loss only.
local Types = require("./Types")

type Side = Types.Side

export type Mode = "1v1" | "2v2"
export type Tier = "Bronze" | "Silver" | "Gold" | "Platinum" | "Diamond"
export type Rating = { rating: number, games: number, wins: number }
export type Board = { ["1v1"]: Rating, ["2v2"]: Rating }

local Ranking = {}

Ranking.START = 1000
Ranking.FLOOR = 100
Ranking.PLACEMENT_GAMES = 10
Ranking.K_PLACEMENT = 40
Ranking.K_STANDARD = 20

function Ranking.newRating(): Rating
	return { rating = Ranking.START, games = 0, wins = 0 }
end

function Ranking.newBoard(): Board
	return {
		["1v1"] = Ranking.newRating(),
		["2v2"] = Ranking.newRating(),
	}
end

function Ranking.kFactor(games: number): number
	return if games < Ranking.PLACEMENT_GAMES then Ranking.K_PLACEMENT else Ranking.K_STANDARD
end

function Ranking.expected(selfRating: number, oppRating: number): number
	return 1 / (1 + 10 ^ ((oppRating - selfRating) / 400))
end

function Ranking.teamRating(team: { Rating }): number
	if #team == 0 then
		return Ranking.START
	end
	local sum = 0
	for _, r in team do
		sum += r.rating
	end
	return sum / #team
end

function Ranking.updatePlayer(r: Rating, teamMean: number, oppMean: number, won: boolean): Rating
	local k = Ranking.kFactor(r.games)
	local score = if won then 1 else 0
	local delta = math.floor(k * (score - Ranking.expected(teamMean, oppMean)) + 0.5)
	return {
		rating = math.max(Ranking.FLOOR, r.rating + delta),
		games = r.games + 1,
		wins = r.wins + score,
	}
end

-- Applies a completed match (win/loss only) and returns updated copies for both teams without mutating inputs.
function Ranking.applyMatch(near: { Rating }, far: { Rating }, winner: Side): { near: { Rating }, far: { Rating } }
	local nearMean = Ranking.teamRating(near)
	local farMean = Ranking.teamRating(far)
	local nearWon = winner == "near"

	local nextNear: { Rating } = table.create(#near)
	for i, r in near do
		nextNear[i] = Ranking.updatePlayer(r, nearMean, farMean, nearWon)
	end
	local nextFar: { Rating } = table.create(#far)
	for i, r in far do
		nextFar[i] = Ranking.updatePlayer(r, farMean, nearMean, not nearWon)
	end
	return { near = nextNear, far = nextFar }
end

function Ranking.tier(rating: number): Tier
	if rating < 900 then
		return "Bronze"
	elseif rating < 1100 then
		return "Silver"
	elseif rating < 1300 then
		return "Gold"
	elseif rating < 1500 then
		return "Platinum"
	end
	return "Diamond"
end

local function isInt(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge and v % 1 == 0 and math.abs(v) < 2 ^ 53
end

function Ranking.validRating(x: any): boolean
	if type(x) ~= "table" then
		return false
	end
	if not isInt(x.rating) or not isInt(x.games) or not isInt(x.wins) then
		return false
	end
	return x.rating >= Ranking.FLOOR and x.games >= 0 and x.wins >= 0 and x.wins <= x.games
end

return Ranking
