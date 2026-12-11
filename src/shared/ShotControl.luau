--!strict
-- Pure shot-button controls, armed shot state, shot resolution with hysteresis, placement, timing grades,
-- lag credit, auto-return eligibility, and mishit streak tracking (Spec §§3-10, 14). No Roblox globals.
local Assist = require("./Assist")
local EquipmentTuning = require("./EquipmentTuning")
local Interp = require("./Interp")
local Physics = require("./Physics")
local Tuning = require("./Tuning")
local Types = require("./Types")

type Intent = Types.Intent
type PlayerState = Types.PlayerState
type ShotButton = Types.ShotButton
type ShotType = Types.ShotType
type ShuttleState = Types.ShuttleState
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
ShotControl.AUTO_RETURN_WINDOW = 0.04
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

-- Power shots carry charge (Spec §16.2): smash (incl. jump smash), clear, short serve and long serve.
-- Basic drive, drop and net shot have no charge.
function ShotControl.isPowerShot(shot: ShotType?): boolean
	return shot == "smash" or shot == "clear" or shot == "serveShort" or shot == "serveLong"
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

-- Range of the drawn shuttle's time to contact in which a release is graded perfect (Spec §16.1).
function ShotControl.perfectSeenWindow(sweetSpot: number?, rttSeconds: number): (number, number)
	local lo, hi = ShotControl.perfectWindow(sweetSpot)
	local d = Interp.RENDER_DELAY
	local c = ShotControl.lagCredit(rttSeconds)
	local u = if isFinite(rttSeconds) then math.max(0, rttSeconds) * 0.5 else 0
	return d + u + math.max(0, lo - c), hi + d + u - c
end

-- The drawn shuttle's time to contact (16.1), taken from the newest server state instead of the drawn pose (16.4):
-- `player` and `shuttle` as they are at server time `poseT` (the latest snapshot, advanced toward `serverNow`). The
-- drawn shuttle follows the same path RENDER_DELAY behind, so its time to contact is the server's plus that delay.
-- Returns nil when there is no intercept, else the time and the contact point.
function ShotControl.drawnTimeToContact(player: PlayerState, shuttle: ShuttleState, poseT: number, serverNow: number): (number?, Vec3?)
	local ic = Assist.intercept(player, shuttle)
	if ic == nil then
		return nil, nil
	end
	local behind = if isFinite(serverNow - poseT) then math.max(0, serverNow - poseT) else 0
	return ic.time - behind + Interp.RENDER_DELAY, ic.pos
end

-- Perfect cue (16.1, 16.4): true when releasing the held shot now would be graded perfect, so the drawn time to
-- contact is inside perfectSeenWindow and the shot has been held at least PERFECT_MIN_HOLD. `holdSeconds` is nil
-- when no shot is held or it was already released (a tap or a locked release cannot be perfect).
function ShotControl.perfectCue(drawnTtc: number?, sweetSpot: number?, rttSeconds: number, holdSeconds: number?): boolean
	if drawnTtc == nil or not isFinite(drawnTtc) or holdSeconds == nil then
		return false
	end
	if holdSeconds < ShotControl.PERFECT_MIN_HOLD - EPS then
		return false
	end
	local lo, hi = ShotControl.perfectSeenWindow(sweetSpot, rttSeconds)
	return drawnTtc >= lo - EPS and drawnTtc <= hi + EPS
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
		return ("mishit" :: any) :: TimingGrade
	end
	if args.releaseLead ~= nil and args.holdDuration >= ShotControl.PERFECT_MIN_HOLD - EPS then
		local lo, hi = ShotControl.perfectWindow(args.sweetSpot)
		if args.releaseLead >= lo - EPS and args.releaseLead <= hi + EPS then
			return ("perfect" :: any) :: TimingGrade
		end
	end
	return ("normal" :: any) :: TimingGrade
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

export type HumanStepArgs = {
	player: PlayerState,
	shuttle: ShuttleState,
	move: { x: number, z: number },
	jumpCharge: number,
	jumpRelease: boolean,
	dive: boolean,
	armed: ArmedState,
	lastActiveAge: number,
	now: number,
	rttSeconds: number,
	sweetSpot: number,
	assist: number,
	stage: "serve" | "serveFlight" | "rally",
	isServer: boolean,
	ranked: boolean?,
	allowAutoReturn: boolean?,
}

-- Builds the sim Intent for a human player on one server step from armed shot state, auto-racket,
-- predicted intercept window, lag credit, placement, timing grade, and auto-return rules.
function ShotControl.buildHumanStepIntent(args: HumanStepArgs): { intent: Intent, swung: boolean }
	local player = args.player
	local armed = args.armed
	local intent: Intent = {
		move = { x = args.move.x, z = args.move.z },
		racket = Assist.autoRacket(player, args.shuttle),
		racketVel = { x = 0, y = 0 },
		charging = nil,
		chargeTime = 0,
		release = nil,
		basicSwing = nil,
		jumpCharge = args.jumpCharge,
		jumpRelease = args.jumpRelease,
		dive = args.dive,
		netShot = false,
		grade = nil,
	}

	if args.stage == "serve" then
		if armed.button ~= nil then
			local hold = ShotControl.holdSeconds(armed, args.now)
			if args.isServer then
				local res = ShotControl.resolveShot(armed.button, player, nil, true, armed.wasSmash)
				if armed.releasedAt ~= nil then
					intent.release = res.shot
					intent.chargeTime = hold
					intent.racketVel = ShotControl.placementFlick(args.move.x, player.side)
					intent.grade = "normal" :: TimingGrade
					return { intent = intent, swung = true }
				end
				intent.charging = res.shot
				intent.chargeTime = hold
			elseif armed.releasedAt == nil then
				local res = ShotControl.resolveShot(armed.button, player, nil, false, armed.wasSmash)
				if ShotControl.isPowerShot(res.shot) then
					intent.charging = res.shot
					intent.chargeTime = hold
				end
			end
		end
		return { intent = intent, swung = false }
	end

	local ic = Assist.intercept(player, args.shuttle)
	if ic == nil then
		armed.wasSmash = nil
		if armed.button ~= nil and armed.releasedAt == nil then
			local res = ShotControl.resolveShot(armed.button, player, nil, false, nil)
			if ShotControl.isPowerShot(res.shot) then
				intent.charging = res.shot
				intent.chargeTime = ShotControl.holdSeconds(armed, args.now)
			end
		end
		return { intent = intent, swung = false }
	end

	local pSim = player :: any
	local canSwing = pSim.swing == nil and (pSim.swingCooldown or 0) <= 0 and player.action ~= "down"
	if ic.time <= Tuning.SWING_WINDOW then
		if player.action == "diving" and not pSim.diveSwung then
			intent.release = "clear"
			intent.racketVel = ShotControl.placementFlick(args.move.x, player.side)
			return { intent = intent, swung = armed.button ~= nil }
		end
		-- Swing only at a contact the racket can reach (past the plane the contact is the shuttle itself, time 0). A
		-- still-held shot waits until a later release could no longer be perfect, so the whole window counts (§6).
		local credit = ShotControl.lagCredit(args.rttSeconds)
		local rRatio = ShotControl.reachRatio(player, ic.pos, args.assist)
		local perfectFrom = ShotControl.perfectWindow(args.sweetSpot)
		local ready = armed.releasedAt ~= nil or ic.time <= math.max(0, perfectFrom - credit)
		if armed.button ~= nil and canSwing and rRatio <= 1 and ready then
			local res = ShotControl.resolveShot(armed.button, player, ic.pos, false, armed.wasSmash)
			armed.wasSmash = res.wasSmash
			local contactTime = args.now + ic.time
			local armedLead = (contactTime - armed.switchedAt) + credit
			local releaseLead = if armed.releasedAt ~= nil then (contactTime - armed.releasedAt) + credit else nil
			local holdDuration = if armed.lockedHold ~= nil
				then armed.lockedHold
				else math.max(0, (contactTime - armed.pressedAt) + credit)
			local grade: TimingGrade = ShotControl.timingGrade({
				armedLead = armedLead,
				holdDuration = holdDuration,
				releaseLead = releaseLead,
				reachRatio = rRatio,
				staminaNow = player.staminaNow,
				sweetSpot = args.sweetSpot,
			})
			intent.racketVel = ShotControl.placementFlick(args.move.x, player.side)
			intent.grade = grade :: any
			if res.shot == "basic" then
				intent.basicSwing = res.basicSide
				intent.chargeTime = 0
			else
				intent.release = res.shot
				intent.chargeTime = if ShotControl.isPowerShot(res.shot) then holdDuration else 0
			end
			return { intent = intent, swung = true }
		end
		if armed.button == nil and ic.time <= ShotControl.AUTO_RETURN_WINDOW and args.allowAutoReturn == true and canSwing and rRatio <= 1 and ShotControl.canAutoReturn(args.lastActiveAge, args.ranked) then
			local res = ShotControl.resolveShot("attack", player, ic.pos, false, false)
			if res.basicSide ~= nil then
				intent.basicSwing = res.basicSide
			else
				local sgn = sgnOf(player.side)
				intent.basicSwing = if (ic.pos.x - player.pos.x) * sgn >= 0 then "forehand" else "backhand"
			end
			intent.chargeTime = 0
			intent.racketVel = ShotControl.placementFlick(args.move.x, player.side)
			intent.grade = "normal" :: TimingGrade
			return { intent = intent, swung = false }
		end
	end

	if armed.button ~= nil and armed.releasedAt == nil then
		local res = ShotControl.resolveShot(armed.button, player, ic.pos, false, armed.wasSmash)
		armed.wasSmash = res.wasSmash
		if ShotControl.isPowerShot(res.shot) then
			intent.charging = res.shot
			intent.chargeTime = ShotControl.holdSeconds(armed, args.now)
		end
	end
	return { intent = intent, swung = false }
end

return ShotControl
