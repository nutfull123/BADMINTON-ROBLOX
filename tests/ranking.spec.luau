--!strict
local T = require("./t")
local Ranking = require("../src/shared/Ranking")

T.describe("Ranking Elo & K-factor", function()
	T.it("starts at 1000 and uses K = 40 for first 10 placement matches, then K = 20", function()
		local r = Ranking.newRating()
		T.eq(r.rating, 1000)
		T.eq(r.games, 0)
		T.eq(r.wins, 0)
		T.eq(Ranking.kFactor(0), 40)
		T.eq(Ranking.kFactor(9), 40)
		T.eq(Ranking.kFactor(10), 20)
		T.eq(Ranking.kFactor(50), 20)

		-- equal rating (1000 vs 1000) -> expected 0.5 -> +20 during placement, +10 after
		local after1 = Ranking.applyMatch({ r }, { r }, "near")
		T.eq(after1.near[1].rating, 1020)
		T.eq(after1.near[1].games, 1)
		T.eq(after1.near[1].wins, 1)
		T.eq(after1.far[1].rating, 980)
		T.eq(after1.far[1].games, 1)
		T.eq(after1.far[1].wins, 0)
		-- inputs untouched
		T.eq(r.rating, 1000)
		T.eq(r.games, 0)

		local vet: Ranking.Rating = { rating = 1000, games = 10, wins = 5 }
		local afterVet = Ranking.applyMatch({ vet }, { vet }, "near")
		T.eq(afterVet.near[1].rating, 1010)
		T.eq(afterVet.far[1].rating, 990)
	end)

	T.it("uses team mean rating for 2v2 and integer ratings", function()
		local a1: Ranking.Rating = { rating = 1200, games = 20, wins = 10 }
		local a2: Ranking.Rating = { rating = 1000, games = 20, wins = 10 } -- team mean = 1100
		local b1: Ranking.Rating = { rating = 1100, games = 20, wins = 10 }
		local b2: Ranking.Rating = { rating = 1100, games = 20, wins = 10 } -- team mean = 1100
		T.near(Ranking.teamRating({ a1, a2 }), 1100, 1e-9)

		-- equal team means (1100 vs 1100) -> each veteran gains/loses exactly 10
		local res = Ranking.applyMatch({ a1, a2 }, { b1, b2 }, "near")
		T.eq(res.near[1].rating, 1210)
		T.eq(res.near[2].rating, 1010)
		T.eq(res.far[1].rating, 1090)
		T.eq(res.far[2].rating, 1090)
	end)

	T.it("enforces rating floor at 100", function()
		local low: Ranking.Rating = { rating = 105, games = 0, wins = 0 }
		local same: Ranking.Rating = { rating = 105, games = 0, wins = 0 }
		local res = Ranking.applyMatch({ low }, { same }, "far")
		T.eq(res.near[1].rating, Ranking.FLOOR)
		T.eq(res.near[1].rating, 100)
	end)

	T.it("upset wins award more points than expected wins", function()
		local underdog: Ranking.Rating = { rating = 900, games = 15, wins = 5 }
		local favorite: Ranking.Rating = { rating = 1300, games = 15, wins = 10 }
		local upset = Ranking.applyMatch({ underdog }, { favorite }, "near")
		local expected = Ranking.applyMatch({ underdog }, { favorite }, "far")
		T.truthy((upset.near[1].rating - 900) > (expected.far[1].rating - 1300), "upset delta > favorite delta")
	end)
end)

T.describe("Ranking tiers and validation", function()
	T.it("maps ratings to Bronze, Silver, Gold, Platinum, Diamond", function()
		T.eq(Ranking.tier(100), "Bronze")
		T.eq(Ranking.tier(899), "Bronze")
		T.eq(Ranking.tier(900), "Silver")
		T.eq(Ranking.tier(1099), "Silver")
		T.eq(Ranking.tier(1100), "Gold")
		T.eq(Ranking.tier(1299), "Gold")
		T.eq(Ranking.tier(1300), "Platinum")
		T.eq(Ranking.tier(1499), "Platinum")
		T.eq(Ranking.tier(1500), "Diamond")
		T.eq(Ranking.tier(2400), "Diamond")
	end)

	T.it("validRating accepts good shapes and rejects bad saved data", function()
		T.eq(Ranking.validRating(Ranking.newRating()), true)
		T.eq(Ranking.validRating({ rating = 100, games = 5, wins = 5 }), true)
		T.eq(Ranking.validRating(nil), false)
		T.eq(Ranking.validRating(1000), false)
		T.eq(Ranking.validRating({ rating = 99, games = 0, wins = 0 }), false) -- below floor
		T.eq(Ranking.validRating({ rating = 1000.5, games = 0, wins = 0 }), false) -- non-integer
		T.eq(Ranking.validRating({ rating = 0 / 0, games = 0, wins = 0 }), false) -- NaN
		T.eq(Ranking.validRating({ rating = 1000, games = -1, wins = 0 }), false)
		T.eq(Ranking.validRating({ rating = 1000, games = 2, wins = 3 }), false) -- wins > games
		T.eq(Ranking.validRating({ rating = 1000, games = 2, wins = -1 }), false)
		local board = Ranking.newBoard()
		T.eq(Ranking.validRating(board["1v1"]), true)
		T.eq(Ranking.validRating(board["2v2"]), true)
	end)
end)
