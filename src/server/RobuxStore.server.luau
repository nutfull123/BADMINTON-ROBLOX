--!strict
-- Robux store, server side: the one ProcessReceipt for every product, and the StoreInfo remote.
-- Product ids live in RobuxProducts. The grant itself is pure (shared/RobuxStore); here only Roblox is touched.
local MarketplaceService = game:GetService("MarketplaceService")
local PolicyService = game:GetService("PolicyService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CustomRacket = require(Shared:WaitForChild("CustomRacket")) :: any
local _Economy = require(Shared:WaitForChild("Economy")) :: any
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

local DEFAULT_CRAFT_BLUEPRINT = {
	name = "Custom Pro",
	spec = {
		weightClass = "4U",
		balance = "even",
		flex = "medium",
		shaftMm = 6.8,
		profile = "hybrid",
		maxTension = 28,
	},
	colors = {
		primary = { r = 48, g = 56, b = 66 },
		accent = { r = 52, g = 211, b = 168 },
		grip = { r = 28, g = 30, b = 38 },
	},
}

-- Keyed by UserId so a pending blueprint survives until ProcessReceipt; capped at 200 entries.
local pendingCraft: { [number]: any } = {}

local function storePendingCraft(userId: number, bp: any)
	local count = 0
	for _ in pendingCraft do
		count += 1
	end
	if count >= 200 then
		for uid in pendingCraft do
			if Players:GetPlayerByUserId(uid) == nil then
				pendingCraft[uid] = nil
			end
		end
		local remaining = 0
		for _ in pendingCraft do
			remaining += 1
		end
		if remaining >= 200 then
			table.clear(pendingCraft)
		end
	end
	pendingCraft[userId] = bp
end

local function idOf(item: any): number
	return if item.kind == "box" then Products.box else Products.racket[item.racketId] or 0
end

local function itemOf(productId: number, playerId: number?): any?
	for _, item in RobuxStore.catalog() do
		local id = idOf(item)
		if id > 0 and id == productId then
			return item
		end
	end
	for _, shoeId in RobuxStore.shoeIds() do
		local pid = Products.shoes[shoeId] or 0
		if pid > 0 and pid == productId then
			return { kind = "shoe", shoeId = shoeId }
		end
	end
	if Products.craftRacket > 0 and Products.craftRacket == productId then
		local bp = if playerId ~= nil then pendingCraft[playerId] else nil
		return { kind = "craftRacket", blueprint = bp or DEFAULT_CRAFT_BLUEPRINT }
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
	local item = itemOf(info.ProductId, info.PlayerId)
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
	if item.kind == "craftRacket" then
		pendingCraft[info.PlayerId] = nil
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
	local shoes: { [string]: any } = {}
	for _, shoeId in RobuxStore.shoeIds() do
		local pid = Products.shoes[shoeId] or 0
		shoes[shoeId] = { available = pid > 0, price = priceOf(pid) }
	end
	local craftPrice = priceOf(Products.craftRacket)
	local boxPrice = if r then nil else priceOf(Products.box)
	local profile = PlayerData.get(player)
	if profile == nil then
		return nil
	end
	return {
		restricted = r,
		rackets = rackets,
		shoes = shoes,
		craftRacket = { available = Products.craftRacket > 0, price = craftPrice },
		-- a restricted player gets no box and no odds; the others get the odds over what they do not own
		box = if r then nil else { available = Products.box > 0, price = boxPrice, odds = RobuxStore.odds(profile.owned) },
	}
end

local lastBuy: { [Player]: number } = {}
local function trimName(raw: string): string
	local cleaned = string.match(raw, "^%s*(.-)%s*$") or ""
	local len = utf8.len(cleaned)
	if len == nil or len < 1 then
		return "Custom Racket"
	end
	if len > CustomRacket.MAX_NAME_LEN then
		local byteEnd = utf8.offset(cleaned, CustomRacket.MAX_NAME_LEN + 1)
		cleaned = if byteEnd ~= nil then string.sub(cleaned, 1, byteEnd - 1) else string.sub(cleaned, 1, CustomRacket.MAX_NAME_LEN)
	end
	return cleaned
end

-- "get": the store info. "buy" (key = a racket id, "shoe:<id>", or "box"): the server opens the purchase window
-- itself. "craft" (key = blueprint table): validates, filters the name, stores pendingCraft, and prompts purchase.
storeInfo.OnServerInvoke = function(player: Player, action: any, key: any)
	if PlayerData.get(player) == nil then
		return { ok = false, reason = "loading" }
	end
	local isRestricted = restricted(player) -- may yield
	if action == "get" then
		local i = info(player, isRestricted)
		return if i ~= nil then { ok = true, info = i } else { ok = false, reason = "loading" }
	elseif action ~= "buy" and action ~= "craft" then
		return { ok = false, reason = "bad request" }
	end
	local now = os.clock()
	if now - (lastBuy[player] or -math.huge) < 1 then
		return { ok = false, reason = "too fast, try again" }
	end
	lastBuy[player] = now
	local profile = PlayerData.get(player) -- read after the yield
	if profile == nil then
		return { ok = false, reason = "loading" }
	end

	if action == "craft" then
		local okBp, errBp = CustomRacket.validateBlueprint(key)
		if not okBp then
			return { ok = false, reason = errBp or "invalid blueprint" }
		end
		local count = 0
		if type(profile.customRackets) == "table" then
			for _ in profile.customRackets do
				count += 1
			end
		end
		if count >= CustomRacket.MAX_CUSTOM_RACKETS then
			return { ok = false, reason = "custom racket limit reached" }
		end
		if Products.craftRacket <= 0 then
			return { ok = false, reason = "Coming soon" }
		end
		local rawName = string.match(key.name, "^%s*(.-)%s*$") or ""
		local okFilter, filtered = pcall(function(): string
			local res = TextService:FilterStringAsync(rawName, player.UserId)
			return res:GetNonChatStringForUserAsync(player.UserId)
		end)
		local finalName = if okFilter and type(filtered) == "string" then trimName(filtered) else "Custom Racket"
		if player.Parent ~= Players then
			return { ok = false, reason = "left" }
		end
		local sanitized = {
			name = finalName,
			spec = {
				weightClass = key.spec.weightClass,
				balance = key.spec.balance,
				flex = key.spec.flex,
				shaftMm = key.spec.shaftMm,
				profile = key.spec.profile,
				maxTension = key.spec.maxTension,
			},
			colors = {
				primary = { r = key.colors.primary.r, g = key.colors.primary.g, b = key.colors.primary.b },
				accent = { r = key.colors.accent.r, g = key.colors.accent.g, b = key.colors.accent.b },
				grip = { r = key.colors.grip.r, g = key.colors.grip.g, b = key.colors.grip.b },
			},
		}
		storePendingCraft(player.UserId, sanitized)
		MarketplaceService:PromptProductPurchase(player, Products.craftRacket)
		return { ok = true }
	end

	if type(key) ~= "string" then
		return { ok = false, reason = "bad request" }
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
	elseif string.sub(key, 1, 5) == "shoe:" then
		local shoeId = string.sub(key, 6)
		if Tuning.SHOES[shoeId] == nil or not Tuning.SHOES[shoeId].robux then
			return { ok = false, reason = "bad shoe" }
		end
		if profile.ownedShoes and profile.ownedShoes[shoeId] then
			return { ok = false, reason = "already owned" }
		end
		id = Products.shoes[shoeId] or 0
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
