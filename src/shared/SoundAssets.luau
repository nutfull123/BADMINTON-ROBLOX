--!strict
-- Pure Luau sound catalogue and swing/hit enum constants shared by SnapshotSender, CourtRender, and MatchAudio.
local SoundAssets = {}

export type SoundSpec = {
	id: string,
	volume: number,
	speed: number,
	jitter: number,
	maxDist: number,
}

SoundAssets.SWING_KIND = table.freeze({
	NONE = 0,
	FOREHAND = 1,
	BACKHAND = 2,
	SMASH = 3,
	NET = 4,
	SERVE = 5,
})

SoundAssets.HIT_KIND = table.freeze({
	NONE = 0,
	LIGHT = 1,
	MEDIUM = 2,
	SMASH = 3,
	NET = 4,
	SNAP = 5,
})

local function spec(id: string, volume: number, speed: number, jitter: number, maxDist: number): SoundSpec
	return table.freeze({
		id = id,
		volume = volume,
		speed = speed,
		jitter = jitter,
		maxDist = maxDist,
	})
end

SoundAssets.SOUNDS = table.freeze({
	hitLight = spec("rbxasset://sounds/volume_slider.ogg", 0.55, 1.65, 0.12, 85),
	hitMedium = spec("rbxasset://sounds/action_jump_land.mp3", 0.72, 1.55, 0.10, 95),
	hitSmash = spec("rbxasset://sounds/action_jump_land.mp3", 1.0, 0.85, 0.06, 120),
	netHit = spec("rbxasset://sounds/action_get_up.mp3", 0.60, 0.85, 0.08, 85),
	footstep = spec("rbxasset://sounds/action_footsteps_plastic.mp3", 0.28, 1.35, 0.15, 55),
	shoeSqueak = spec("rbxasset://sounds/action_footsteps_plastic.mp3", 0.32, 2.60, 0.12, 65),
	swingWhoosh = spec("rbxasset://sounds/action_jump.mp3", 0.35, 1.50, 0.12, 70),
	stringSnap = spec("rbxasset://sounds/volume_slider.ogg", 0.85, 2.00, 0.05, 90),
	hitPerfect = spec("rbxasset://sounds/volume_slider.ogg", 0.72, 1.85, 0.03, 110),
	hitMishit = spec("rbxasset://sounds/action_jump_land.mp3", 0.65, 0.62, 0.06, 95),
})

return SoundAssets
