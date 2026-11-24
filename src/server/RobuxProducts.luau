--!strict
-- The ONLY place for Robux product ids. 0 = not configured: the shop then says "Coming soon" and nothing can be bought.
--
-- How to go live (the owner, once the game is published):
--   1. create.roblox.com > Creations > this experience > Monetization > Developer Products > Create.
--   2. Make one Developer Product per line below: seven in all (six rackets and the box). Use the racket's name
--      as the product name, the Robux price you want, and an honest description. Developer Products, not Passes:
--      the receipt code below handles every purchase the same way.
--   3. Copy each product's ID (the number in its page address or its "Copy Asset ID" button) and paste it over the
--      0 on its line. Save, publish the game again. Nothing else needs to change.
--   4. Before releasing the box: declare Paid Random Items in the experience's Maturity & Compliance
--      questionnaire (Creator Dashboard > Questionnaire). The code already hides the box and the buying of it
--      for players in regions where Roblox restricts paid random items.
--   5. Test in Studio with the Player Emulator (restricted region) and with a test purchase.
local Products: { racket: { [string]: number }, box: number } = {
	racket = {
		-- national
		swiftwingPro = 0,
		gustRunner = 0,
		razorDraft = 0,
		-- masters
		skyfallBreaker = 0,
		emberFang = 0,
		ironCrest = 0,
	},
	-- the Pro Racket Box: one random Robux racket the player does not own yet
	box = 0,
}

return Products
