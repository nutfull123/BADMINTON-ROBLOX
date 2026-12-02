--!strict
-- Pure shot-button controls, armed shot state, shot resolution with hysteresis, placement, timing grades,
-- lag credit, auto-return eligibility, and mishit streak tracking (Spec §§3-10, 14). No Roblox globals.
local EquipmentTuning = require("./EquipmentTuning")
local Physics = require("./Physics")
local Tuning = require("./Tuning")
local Types = require("./Types")

type PlayerState = Types.PlayerState
type ShotButton = Types.ShotButton
type ShotType = Types.ShotType
type Side = Types.Side
type Stats = Types.Stats
type TimingGrade = Types.TimingGrade
type Vec3 = Types.Vec3

local ShotControl = {}

ShotControl.HYSTERESIS_M = 0.1
ShotControl.PERFECT_MIN = 0.04
ShotControl.PERFECT_MAX = 0.20
ShotControl.PERFECT_MIN_HOLD = 0.25
ShotControl.MISHIT_LATE_ARM = 0.10
ShotControl.MISHIT_REACH_RATIO = 0.85
ShotControl.LAG_CREDIT_CAP = 0.12
ShotControl.AUTO_RETURN_ACTIVE_WINDOW = 2.0
ShotControl.MISHIT_STREAK_COUNT = 3
ShotControl.MISHIT_STREAK_WINDOW = 10.0
ShotControl.SNAP_FLOOR_NORMAL = EquipmentTuning.SNAP_SAFE_ABOVE
ShotControl.SNAP_FLOOR_STREAK = 40

local EPS = 1e-9

export type ResolvedShot = {
	shot: ShotType,
	basicSide: ("forehand" | "backhand")?,
	wasSmash: boolean?,
}

export type ArmedState = {
	button: ShotButton?,
	pressedAt: number,
	switchedAt: number,
	releasedAt: number?,
	lockedHold: number?,
	wasSmash: boolean?,
}

export type TimingArgs = {
	armedLead: number, -- seconds between arm/switch and contact (with lag credit)
	holdDuration: number, -- seconds the shot button was held before release/contact
	releaseLead: number?, -- seconds before contact when released (with lag credit), nil if still held
	reachRatio: number, -- fraction of player's reach at contact (0..1+)
	staminaNow: number, -- player's stamina at contact (0..1)
	sweetSpot: number?, -- racket sweetSpot gear fraction from Equipment.effectPct
}

export type MishitTracker = {
	times: { number },
}

local function sgnOf(side: Side): number
	return if side == "near" then 1 else -1
end

local function isFinite(n: number): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

-- ---------- shot resolution (Spec §4) ----------

-- Head-height test with 0.1 m hysteresis (+-0.05 m around Tuning.heightOf(stats)) so Attack does not flicker.
function ShotControl.isSmashHeight(stats: Stats, contactY: number, wasSmash: boolean?): boolean
	local h = Tuning.heightOf(stats)
	local half = ShotControl.HYSTERESIS_M * 0.5
	if wasSmash == nil then
		return contactY > h
	elseif wasSmash then
		return contactY >= h - half
	end
	return contactY > h + half
end

-- Single pure function shared by server, HUD, and shuttle ring.
function ShotControl.resolveShot(
	button: ShotButton,
	player: PlayerState,
	contact: Vec3?,
	serving: boolean,
	wasSmash: boolean?
): ResolvedShot
	if serving then
		if button == "soft" then
			return { shot = "serveShort", wasSmash = wasSmash }
		end
		return { shot = "serveLong", wasSmash = wasSmash }
	end
	if button == "lift" then
		return { shot = "clear", wasSmash = wasSmash }
	end
	local c = contact or player.racketHead
	if button == "soft" then
		if math.abs(c.z) <= Physics.COURT.shortServiceLine and c.y < Tuning.NET_TAPE_HEIGHT then
			return { shot = "net", wasSmash = wasSmash }
		end
		return { shot = "drop", wasSmash = wasSmash }
	end
	-- attack button
	local smash = ShotControl.isSmashHeight(player.stats, c.y, wasSmash)
	if smash then
		return { shot = "smash", wasSmash = true }
	end
	local basicSide: "forehand" | "backhand" = if (c.x - player.pos.x) * sgnOf(player.side) >= 0 then "forehand" else "backhand"
	return { shot = "basic", basicSide = basicSide, wasSmash = false }
end

local SHOT_LABELS: { [ShotType]: string } = {
	smash = "ตบ Smash",
	basic = "ไดร์ฟ",
	drop = "หยอด Drop",
	net = "หน้าเน็ต Net",
	clear = "เคลียร์ Clear",
	serveShort = "เสิร์ฟสั้น Short",
	serveLong = "เสิร์ฟยาว Long",
}

function ShotControl.shotLabel(shot: ShotType, airborne: boolean?): string
	if shot == "smash" and airborne then
		return "กระโดดตบ Jump Smash"
	end
	return SHOT_LABELS[shot] or shot
end

-- ---------- placement (Spec §5) ----------

-- Turns court-axis lateral move input (-1..1, +x is near's right and far's left) into the sim flick.
-- Leaning to the hitter's own right sends the shuttle to the right half of the opponent's court.
function ShotControl.placementFlick(moveX: number, side: Side): { x: number, y: number }
	if not isFinite(moveX) then
		return { x = 0, y = 0 }
	end
	local tilt = sgnOf(side) * math.clamp(moveX, -1, 1)
	return { x = tilt * Tuning.FLICK_FULL, y = 0 }
end

-- ---------- timing grade and lag fairness (Spec §§6, 8) ----------

-- Credits press and release timestamps back by min(RTT / 2, 0.12 s). Rejects invalid/negative RTT.
function ShotControl.lagCredit(rttSeconds: number): number
	if not isFinite(rttSeconds) then
		return 0
	end
	return math.clamp(rttSeconds * 0.5, 0, ShotControl.LAG_CREDIT_CAP)
end

-- Returns the (min, max) releaseLead seconds that earn a perfect timing grade for the given sweetSpot fraction.
function ShotControl.perfectWindow(sweetSpot: number?): (number, number)
	local s = if sweetSpot ~= nil and isFinite(sweetSpot) then sweetSpot else 0
	local scale = math.max(0.1, 1 + s)
	local centre = (ShotControl.PERFECT_MIN + ShotControl.PERFECT_MAX) * 0.5
	local halfWidth = (ShotControl.PERFECT_MAX - ShotControl.PERFECT_MIN) * 0.5 * scale
	return math.max(0, centre - halfWidth), math.max(0, centre + halfWidth)
end

-- Fraction of horizontal/vertical reach used by `contact` (used to grade > 85% reach contacts as mishits).
function ShotControl.reachRatio(player: PlayerState, contact: Vec3, assist: number): number
	local h = Tuning.heightOf(player.stats)
	local lateral = Tuning.REACH_LATERAL_BASE + Tuning.REACH_LATERAL_PER_M * (h - Tuning.HEIGHT_REF)
	local top = h * Tuning.RACKET_TOP_FACTOR + Tuning.RACKET_TOP_OFFSET
	local hitRadius = Tuning.HIT_RADIUS_BASE + math.clamp(assist, 0, 1) * Tuning.HIT_RADIUS_ASSIST
	local maxX = math.max(1e-4, lateral + hitRadius)
	local midY = player.pos.y + (Tuning.RACKET_LOW + top) * 0.5
	local halfY = math.max(1e-4, (top - Tuning.RACKET_LOW) * 0.5 + hitRadius)
	local sgn = sgnOf(player.side)
	local planeZ = player.pos.z - sgn * Tuning.RACKET_FORWARD
	local maxZ = math.max(1e-4, Tuning.LUNGE_REACH * (h / Tuning.HEIGHT_REF) + hitRadius)

	local rx = math.abs(contact.x - player.pos.x) / maxX
	local ry = math.abs(contact.y - midY) / halfY
	local dz = math.abs(contact.z - planeZ)
	local rz = if dz > 1e-4 then dz / maxZ else 0
	return math.max(rx, ry, rz)
end

function ShotControl.timingGrade(args: TimingArgs): TimingGrade
	if
		args.armedLead < ShotControl.MISHIT_LATE_ARM - EPS
		or args.reachRatio > ShotControl.MISHIT_REACH_RATIO + EPS
		or args.staminaNow <= 0
	then
		return "mishit"
	end
	if args.releaseLead ~= nil and args.holdDuration >= ShotControl.PERFECT_MIN_HOLD - EPS then
		local lo, hi = ShotControl.perfectWindow(args.sweetSpot)
		if args.releaseLead >= lo - EPS and args.releaseLead <= hi + EPS then
			return "perfect"
		end
	end
	return "normal"
end

-- ---------- armed shot state and shot switch (Spec §3) ----------

function ShotControl.newArmed(): ArmedState
	return {
		button = nil,
		pressedAt = 0,
		switchedAt = 0,
		releasedAt = nil,
		lockedHold = nil,
		wasSmash = nil,
	}
end

-- Arms a shot button or switches an already-armed shot while preserving accumulated charge time.
function ShotControl.press(state: ArmedState, button: ShotButton, now: number)
	if state.button == nil then
		state.button = button
		state.pressedAt = now
		state.switchedAt = now
		state.releasedAt = nil
		state.lockedHold = nil
		return
	end
	if state.button == button and state.releasedAt == nil then
		return -- already holding this exact button
	end
	local carried = state.lockedHold or math.max(0, now - state.pressedAt)
	state.button = button
	state.pressedAt = now - carried
	state.switchedAt = now
	state.releasedAt = nil
	state.lockedHold = nil
end

-- Early release locks the charge accumulated so far; the shot stays armed until played or rally end.
function ShotControl.release(state: ArmedState, now: number)
	if state.button == nil or state.releasedAt ~= nil then
		return
	end
	state.releasedAt = now
	state.lockedHold = math.max(0, now - state.pressedAt)
end

function ShotControl.holdSeconds(state: ArmedState, now: number): number
	if state.button == nil then
		return 0
	end
	if state.lockedHold ~= nil then
		return state.lockedHold
	end
	return math.max(0, now - state.pressedAt)
end

function ShotControl.clearArmed(state: ArmedState, keepHysteresis: boolean?)
	state.button = nil
	state.pressedAt = 0
	state.switchedAt = 0
	state.releasedAt = nil
	state.lockedHold = nil
	if not keepHysteresis then
		state.wasSmash = nil
	end
end

-- ---------- auto-return and mishit streak (Spec §§7, 9) ----------

function ShotControl.canAutoReturn(timeSinceActive: number, ranked: boolean?): boolean
	if ranked == true or not isFinite(timeSinceActive) then
		return false
	end
	return timeSinceActive >= -EPS and timeSinceActive <= ShotControl.AUTO_RETURN_ACTIVE_WINDOW + EPS
end

function ShotControl.newMishitTracker(): MishitTracker
	return { times = {} }
end

local function pruneMishits(tracker: MishitTracker, now: number)
	local keep: { number } = {}
	for _, t in tracker.times do
		if now - t <= ShotControl.MISHIT_STREAK_WINDOW + EPS then
			table.insert(keep, t)
		end
	end
	tracker.times = keep
end

function ShotControl.snapFloor(tracker: MishitTracker, now: number): number
	pruneMishits(tracker, now)
	return if #tracker.times >= ShotControl.MISHIT_STREAK_COUNT
		then ShotControl.SNAP_FLOOR_STREAK
		else ShotControl.SNAP_FLOOR_NORMAL
end

function ShotControl.recordHitGrade(tracker: MishitTracker, grade: TimingGrade, now: number): number
	if grade == "mishit" then
		table.insert(tracker.times, now)
	end
	return ShotControl.snapFloor(tracker, now)
end

return ShotControl
