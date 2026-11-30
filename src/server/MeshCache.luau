--!strict
-- Caches InsertService:LoadAsset templates for creator-owned mesh models (rackets, shuttle) and returns clones.
-- Each asset id is loaded once with one retry; failures (Lune, offline, or non-owner Studio) are cached so callers
-- fall back cleanly to part-built geometry without stalling on every call.
local InsertService = game:GetService("InsertService")

local MeshCache = {}

local templates: { [number]: Model } = {}
local failed: { [number]: boolean } = {}

local function hasBasePart(model: Model): boolean
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			return true
		end
	end
	return false
end

local function loadTemplate(assetId: number): Model?
	for _attempt = 1, 2 do
		local ok, loaded = pcall(function()
			return InsertService:LoadAsset(assetId)
		end)
		if ok and loaded ~= nil and loaded:IsA("Model") then
			if hasBasePart(loaded) then
				templates[assetId] = loaded
				return loaded
			end
			loaded:Destroy()
		end
	end
	failed[assetId] = true
	return nil
end

-- Returns a fresh clone of the loaded Model template for `assetId`, or nil if loading failed.
function MeshCache.get(assetId: number): Model?
	if type(assetId) ~= "number" or assetId <= 0 or failed[assetId] then
		return nil
	end
	local template = templates[assetId] or loadTemplate(assetId)
	if template == nil then
		return nil
	end
	return template:Clone()
end

return MeshCache
