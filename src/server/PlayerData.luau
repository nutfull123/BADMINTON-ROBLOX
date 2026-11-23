--!strict
-- Each player's profile (coins, owned rackets, bag), kept in memory from join to leave.
-- shortcut: in-memory only, saves arrive with ProfileStore in R4 after the owner approves the download.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Economy = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Economy")) :: any

local profiles: { [Player]: any } = {}

local PlayerData = {}

-- nil before the player has joined or after they left.
function PlayerData.get(player: Player): any?
	return profiles[player]
end

function PlayerData.set(player: Player, profile: any)
	if profiles[player] ~= nil then -- never resurrect a player who has left
		profiles[player] = profile
	end
end

local function add(player: Player)
	if profiles[player] == nil then
		profiles[player] = Economy.newProfile()
	end
end

Players.PlayerAdded:Connect(add)
for _, player in Players:GetPlayers() do
	add(player)
end
Players.PlayerRemoving:Connect(function(player: Player)
	profiles[player] = nil
end)

return PlayerData
