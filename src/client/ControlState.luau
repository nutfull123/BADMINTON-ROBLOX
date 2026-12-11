--!strict
-- Client-only state shared across MatchInput, CourtRender, MatchHud, MatchAudio, and MatchCamera.
local ControlState = {
	-- current match context (set by MatchInput on MatchState)
	courtId = 0,
	side = "near" :: "near" | "far",
	stats = nil :: any,
	serving = false,
	sweetSpot = 0,

	-- local player stamina/fatigue and swing sync from snapshots (CourtRender)
	stamina = 1,
	fatigue = 0,
	localSwingSeq = 0,

	-- live shuttle tracking & incoming prediction (CourtRender -> MatchHud / MatchCamera)
	playerPos = nil :: { x: number, y: number, z: number }?,
	racketHead = nil :: { x: number, y: number, z: number }?,
	shuttleWorldPos = nil :: Vector3?,
	timeToContact = nil :: number?,
	interceptPos = nil :: any,
	incomingAttackSmash = nil :: boolean?,
	wasSmash = nil :: boolean?,

	-- armed shot display (MatchInput -> MatchHud)
	armedButton = nil :: string?,
	armedSince = nil :: number?, -- os.clock() the held shot's charge started; nil when none is held or it was released
	resolvedShot = nil :: string?,
	resolvedLabel = nil :: string?,
	charge = 0,
	cap = 1,
	locked = false,
	last = nil :: { label: string, level: number, noCharge: boolean, grade: number?, at: number }?,

	-- camera zoom & view mode (MatchInput <-> MatchCamera)
	zoom = 0.55,
	firstPerson = false,
}

local MIN_FOLLOW_ZOOM = 0.15
local DEFAULT_FOLLOW_ZOOM = 0.45

function ControlState.stepZoom(delta: number)
	if ControlState.firstPerson then
		if delta > 0.01 then
			ControlState.firstPerson = false
			ControlState.zoom = math.clamp(MIN_FOLLOW_ZOOM + delta, MIN_FOLLOW_ZOOM, 1)
		end
		return
	end
	local nextZoom = ControlState.zoom + delta
	if nextZoom <= 0.05 then
		ControlState.firstPerson = true
		ControlState.zoom = 0
	else
		ControlState.zoom = math.clamp(nextZoom, MIN_FOLLOW_ZOOM, 1)
	end
end

function ControlState.toggleFirstPerson()
	if ControlState.firstPerson then
		ControlState.firstPerson = false
		if ControlState.zoom < MIN_FOLLOW_ZOOM then
			ControlState.zoom = DEFAULT_FOLLOW_ZOOM
		end
	else
		ControlState.firstPerson = true
	end
end

function ControlState.resetMatch()
	ControlState.courtId = 0
	ControlState.stats = nil
	ControlState.serving = false
	ControlState.sweetSpot = 0
	ControlState.playerPos = nil
	ControlState.racketHead = nil
	ControlState.shuttleWorldPos = nil
	ControlState.timeToContact = nil
	ControlState.interceptPos = nil
	ControlState.incomingAttackSmash = nil
	ControlState.wasSmash = nil
	ControlState.localSwingSeq = 0
	ControlState.armedButton = nil
	ControlState.armedSince = nil
	ControlState.resolvedShot = nil
	ControlState.resolvedLabel = nil
	ControlState.charge = 0
	ControlState.locked = false
	ControlState.last = nil
	ControlState.firstPerson = false
	ControlState.zoom = 0.55
end

return ControlState
