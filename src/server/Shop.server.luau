--!strict
-- The shop's server side. ShopAction is the only way a client changes coins, rackets or strings, so every
-- argument is checked here and prices come from EquipmentTuning, never from the client.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Economy = require(Shared:WaitForChild("Economy")) :: any
local Looks = require(Shared:WaitForChild("Looks")) :: any
local Tuning = require(Shared:WaitForChild("EquipmentTuning")) :: any
local PlayerData = require(script.Parent:WaitForChild("PlayerData")) :: any

local remotes = Instance.new("Folder")
remotes.Name = "Remotes"
local shopAction = Instance.new("RemoteFunction")
shopAction.Name = "ShopAction"
shopAction.Parent = remotes
local profileChanged = Instance.new("RemoteEvent")
profileChanged.Name = "ProfileChanged"
profileChanged.Parent = remotes
remotes.Parent = ReplicatedStorage

local MAX_CALLS = 5 -- per player per WINDOW seconds
local WINDOW = 1
local calls: { [Player]: { number } } = {}

local function rateLimited(player: Player): boolean
	local now = os.clock()
	local log = calls[player] or {}
	calls[player] = log
	while #log > 0 and now - log[1] > WINDOW do
		table.remove(log, 1)
	end
	if #log >= MAX_CALLS then
		return true
	end
	table.insert(log, now)
	return false
end

local function isId(map: any, x: any): boolean
	return type(x) == "string" and map[x] ~= nil
end

local function isSlot(x: any): boolean
	return x == "main" or x == "spare1" or x == "spare2"
end

local function reply(ok: boolean, reason: string?, profile: any)
	return { ok = ok, reason = reason, profile = profile }
end

shopAction.OnServerInvoke = function(player: Player, action: any, args: any)
	local profile = PlayerData.get(player)
	if profile == nil then
		return reply(false, "loading", nil)
	end
	if rateLimited(player) then
		return reply(false, "too fast, try again", profile)
	end
	if type(action) ~= "string" or (args ~= nil and type(args) ~= "table") then
		return reply(false, "bad request", profile)
	end
	local a: { [string]: any } = args or {}

	local result: any
	if action == "get" then
		return reply(true, nil, profile)
	elseif action == "buy" then
		if not isId(Tuning.RACKETS, a.racketId) then
			return reply(false, "bad racket", profile)
		end
		result = Economy.buy(profile, a.racketId)
	elseif action == "equip" then
		local validRacket = isId(Tuning.RACKETS, a.racketId)
			or (type(a.racketId) == "string" and profile.customRackets ~= nil and profile.customRackets[a.racketId] ~= nil)
		if not validRacket or not isSlot(a.slot) then
			return reply(false, "bad racket or slot", profile)
		end
		result = Economy.equip(profile, a.racketId, a.slot)
	elseif action == "restring" then
		if not isSlot(a.slot) or not isId(Tuning.STRINGS, a.stringId) or not isId(Tuning.TENSIONS, a.tension) then
			return reply(false, "bad slot, string or tension", profile)
		end
		result = Economy.restring(profile, a.slot, a.stringId, a.tension)
	elseif action == "settings" then -- the aim mode the match controls start in (Economy checks the value)
		result = Economy.setAimMode(profile, a.aimMode)
	elseif action == "buyShoe" then
		if not isId(Tuning.SHOES, a.shoeId) then
			return reply(false, "bad shoe", profile)
		end
		result = Economy.buyShoe(profile, a.shoeId)
	elseif action == "upgradeShoe" then
		if not isId(Tuning.SHOES, a.shoeId) then
			return reply(false, "bad shoe", profile)
		end
		result = Economy.upgradeShoe(profile, a.shoeId)
	elseif action == "equipShoe" then
		if not isId(Tuning.SHOES, a.shoeId) then
			return reply(false, "bad shoe", profile)
		end
		result = Economy.equipShoe(profile, a.shoeId)
	elseif action == "buyKit" then
		if not isId(Looks.KITS, a.kitId) then
			return reply(false, "bad kit", profile)
		end
		result = Economy.buyKit(profile, a.kitId)
	elseif action == "equipKit" then
		if not isId(Looks.KITS, a.kitId) then
			return reply(false, "bad kit", profile)
		end
		result = Economy.equipKit(profile, a.kitId)
	elseif action == "buySocks" then
		if not isId(Looks.SOCKS, a.socksId) then
			return reply(false, "bad socks", profile)
		end
		result = Economy.buySocks(profile, a.socksId)
	elseif action == "equipSocks" then
		if not isId(Looks.SOCKS, a.socksId) then
			return reply(false, "bad socks", profile)
		end
		result = Economy.equipSocks(profile, a.socksId)
	else
		return reply(false, "unknown action", profile)
	end

	if result.ok then
		PlayerData.set(player, result.profile)
		profileChanged:FireClient(player, result.profile)
	end
	return reply(result.ok, result.reason, result.profile)
end

PlayerData.onLoaded(function(player: Player, profile: any)
	profileChanged:FireClient(player, profile)
end)
Players.PlayerRemoving:Connect(function(player: Player)
	calls[player] = nil
end)
