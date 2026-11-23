--!strict
-- Persistent player profiles (coins, owned rackets, bag) backed by ProfileStore.
-- Keeps the get(player) / set(player, profile) API used by Shop and Match servers.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Economy = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Economy")) :: any
local ProfileStore = require(script.Parent:WaitForChild("vendor"):WaitForChild("ProfileStore")) :: any

local STORE_NAME = "PlayerData_v1"
local NO_SAVE_NOTICE = "PlayerData: not saving (enable Studio Access to API Services in Game Settings > Security)"

local store = ProfileStore.New(STORE_NAME, Economy.newProfile())

local sessions: { [Player]: any } = {}
local fallback: { [Player]: any } = {}
local loading: { [Player]: boolean } = {}
local warnedNoSave = false

local function warnNoSaveOnce()
	if not warnedNoSave then
		warnedNoSave = true
		print(NO_SAVE_NOTICE)
	end
end

local PlayerData = {}

-- Returns the player's live profile table, or nil before loading completes / after they leave.
function PlayerData.get(player: Player): any?
	local session = sessions[player]
	if session ~= nil then
		return session.Data
	end
	return fallback[player]
end

-- Replaces the player's profile table; ProfileStore saves session.Data automatically.
function PlayerData.set(player: Player, profile: any)
	local session = sessions[player]
	if session ~= nil then
		session.Data = profile
	elseif fallback[player] ~= nil then
		fallback[player] = profile
	end
end

local function loadPlayer(player: Player)
	if loading[player] or sessions[player] ~= nil or fallback[player] ~= nil then
		return
	end
	loading[player] = true

	local userId = player.UserId
	local ok, profile = pcall(function()
		return store:StartSessionAsync("Player_" .. tostring(userId), {
			Cancel = function()
				return player.Parent ~= Players
			end,
		})
	end)

	loading[player] = nil

	-- Studio without API access: ProfileStore switches to its mock store (DataStoreState ~= "Access").
	if ProfileStore.DataStoreState == "NoAccess" or (RunService:IsStudio() and ProfileStore.DataStoreState ~= "Access") then
		warnNoSaveOnce()
	end

	if not ok or profile == nil then
		if player.Parent ~= Players then
			return
		end
		if RunService:IsStudio() then
			warnNoSaveOnce()
			fallback[player] = Economy.newProfile()
			return
		end
		warn(`PlayerData: failed to load session for {userId}: {tostring(profile)}`)
		player:Kick("Could not load your profile. Please rejoin.")
		return
	end

	profile:AddUserId(userId)
	profile:Reconcile()

	if player.Parent ~= Players then
		profile:EndSession()
		return
	end

	if not Economy.validProfile(profile.Data) then
		warn(`PlayerData: invalid profile data for {userId}, resetting to default`)
		profile.Data = Economy.newProfile()
	end

	profile.OnSessionEnd:Connect(function()
		sessions[player] = nil
		if player.Parent == Players then
			player:Kick("Your profile session ended on another server. Please rejoin.")
		end
	end)

	sessions[player] = profile
end

Players.PlayerAdded:Connect(function(player: Player)
	task.spawn(loadPlayer, player)
end)

for _, player in Players:GetPlayers() do
	task.spawn(loadPlayer, player)
end

Players.PlayerRemoving:Connect(function(player: Player)
	loading[player] = nil
	fallback[player] = nil
	local session = sessions[player]
	if session ~= nil then
		sessions[player] = nil
		session:EndSession()
	end
end)

return PlayerData
