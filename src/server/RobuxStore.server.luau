--!strict
-- Robux store, server side: the one ProcessReceipt for every product, and the StoreInfo remote.
-- Product ids live in RobuxProducts. The grant itself is pure (shared/RobuxStore); here only Roblox is touched.
local MarketplaceService = game:GetService("MarketplaceService")
local PolicyService = game:GetService("PolicyService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RobuxStore = require(Shared:WaitForChild("RobuxStore")) :: any
local Tuning = require(Shared:WaitForChild("EquipmentTuning")) :: any
local PlayerData = require(script.Parent:WaitForChild("PlayerData")) :: any
local Products = require(script.Parent:WaitForChild("RobuxProducts"))

local remotes = ReplicatedStorage:WaitForChild("Remotes") -- made by Shop.server
local profileChanged = remotes:WaitForChild("ProfileChanged") :: RemoteEvent
local storeInfo = Instance.new("RemoteFunction")
storeInfo.Name = "StoreInfo"
storeInfo.Parent = remotes

local rng = Random.new()

local function idOf(item: any): number
	return if item.kind == "box" then Products.box else Products.racket[item.racketId] or 0
end

local function itemOf(productId: number): any?
	for _, item in RobuxStore.catalog() do
		local id = idOf(item)
		if id > 0 and id == productId then
			return item
		end
	end
	return nil
end

-- ---------- receipts ----------
-- Roblox calls this again until it gets PurchaseGranted, and may call it twice for one purchase: the PurchaseId
-- kept in the profile makes the grant happen once. There is no yield between reading and writing the profile.
local function process(info: { [string]: any }): Enum.ProductPurchaseDecision
	if type(info) ~= "table" or type(info.ProductId) ~= "number" or type(info.PlayerId) ~= "number" or info.PurchaseId == nil then
		warn("RobuxStore: malformed receipt")
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local item = itemOf(info.ProductId)
	if item == nil then
		warn(`RobuxStore: unknown product {tostring(info.ProductId)}`)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local player = Players:GetPlayerByUserId(info.PlayerId)
	local profile = if player ~= nil then PlayerData.get(player) else nil
	if player == nil or profile == nil then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local g = RobuxStore.grant(profile, tostring(info.PurchaseId), item, rng:NextNumber())
	if not g.ok then
		warn(`RobuxStore: could not grant {RobuxStore.keyOf(item)}`)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if not g.duplicate then
		if g.alreadyOwned then
			warn(`RobuxStore: {player.Name} paid for {RobuxStore.keyOf(item)} but had nothing left to get`)
		end
		PlayerData.set(player, g.profile)
		profileChanged:FireClient(player, g.profile)
	end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

-- Never throws: any error is logged and the receipt stays pending, so Roblox asks again. An error after
-- PlayerData.set is safe too: the retry finds the PurchaseId and only answers PurchaseGranted.
MarketplaceService.ProcessReceipt = function(info: { [string]: any })
	local ok, decision = pcall(process, info)
	if not ok then
		warn(`RobuxStore: receipt failed: {tostring(decision)}`)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	return decision
end

-- ---------- what the shop shows ----------
local prices: { [number]: number } = {} -- product id -> Robux, cached once read
local function priceOf(id: number): number?
	if id <= 0 then
		return nil
	end
	if prices[id] == nil then
		local ok, res = pcall(function()
			return MarketplaceService:GetProductInfoAsync(id, Enum.InfoType.Product)
		end)
		if ok and type(res) == "table" and type(res.PriceInRobux) == "number" then
			prices[id] = res.PriceInRobux
		end
	end
	return prices[id]
end

-- Paid random items may not be sold where Roblox restricts them. An error counts as restricted and is not cached.
local restrictedCache: { [Player]: boolean } = {}
local function restricted(player: Player): boolean
	local cached = restrictedCache[player]
	if cached ~= nil then
		return cached
	end
	local ok, res = pcall(function()
		return PolicyService:GetPolicyInfoForPlayerAsync(player)
	end)
	if not ok or type(res) ~= "table" then
		return true
	end
	local r = res.ArePaidRandomItemsRestricted ~= false -- a missing field counts as restricted too
	if player.Parent == Players then
		restrictedCache[player] = r
	end
	return r
end

-- Everything that can yield (policy, prices) comes first; the profile is read after, so it is never stale.
local function info(player: Player, r: boolean): any?
	local rackets: { [string]: any } = {}
	for _, id in RobuxStore.racketIds() do
		local pid = Products.racket[id] or 0
		rackets[id] = { available = pid > 0, price = priceOf(pid) }
	end
	local boxPrice = if r then nil else priceOf(Products.box)
	local profile = PlayerData.get(player)
	if profile == nil then
		return nil
	end
	return {
		restricted = r,
		rackets = rackets,
		-- a restricted player gets no box and no odds; the others get the odds over what they do not own
		box = if r then nil else { available = Products.box > 0, price = boxPrice, odds = RobuxStore.odds(profile.owned) },
	}
end

local lastBuy: { [Player]: number } = {}
-- "get": the store info. "buy" (key = a racket id, or "box"): the server opens the purchase window itself, so a
-- restricted player or an owned racket never reaches a payment prompt.
storeInfo.OnServerInvoke = function(player: Player, action: any, key: any)
	if PlayerData.get(player) == nil then
		return { ok = false, reason = "loading" }
	end
	local isRestricted = restricted(player) -- may yield
	if action == "get" then
		local i = info(player, isRestricted)
		return if i ~= nil then { ok = true, info = i } else { ok = false, reason = "loading" }
	elseif action ~= "buy" or type(key) ~= "string" then
		return { ok = false, reason = "bad request" }
	end
	local now = os.clock()
	if now - (lastBuy[player] or -math.huge) < 1 then
		return { ok = false, reason = "too fast, try again" }
	end
	lastBuy[player] = now
	local profile = PlayerData.get(player) -- read after the yield, and nothing yields below
	if profile == nil then
		return { ok = false, reason = "loading" }
	end
	local id = 0
	if key == "box" then
		if isRestricted then
			return { ok = false, reason = "not available" }
		end
		if #RobuxStore.odds(profile.owned) == 0 then
			return { ok = false, reason = "You own them all" }
		end
		id = Products.box
	elseif Tuning.RACKETS[key] ~= nil and Tuning.RACKETS[key].robux then
		if profile.owned[key] then
			return { ok = false, reason = "already owned" }
		end
		id = Products.racket[key] or 0
	else
		return { ok = false, reason = "bad racket" }
	end
	if id <= 0 then
		return { ok = false, reason = "Coming soon" }
	end
	MarketplaceService:PromptProductPurchase(player, id)
	return { ok = true }
end

Players.PlayerRemoving:Connect(function(player: Player)
	restrictedCache[player] = nil
	lastBuy[player] = nil
end)
