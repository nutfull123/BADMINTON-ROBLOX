--!strict
-- Models made with Roblox Studio's AI mesh generator (owner approved, 2026-11-27) and saved to the owner's account.
-- InsertService:LoadAsset works for these because the game's creator owns them; code must fall back to the
-- part-built models when loading fails (Lune, a different owner, or no network).
local MeshAssets = {}

-- by racket role (EquipmentTuning racket tiers: club = beginner, regional = control, national = speed, masters = power)
MeshAssets.RACKET = table.freeze({
	power = 140154884621454, -- red and charcoal
	speed = 87988830157567, -- cyan and white
	control = 112445691261817, -- green and gold
	beginner = 137828079000142, -- soft blue and orange
})

MeshAssets.SHUTTLE = 104854751522083 -- white feather skirt, cork base

return MeshAssets
