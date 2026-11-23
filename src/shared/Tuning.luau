--!strict
-- Every sim tuning number lives here. Units: metres, seconds, m/s, radians unless noted.
-- Tweak the feel in this one file. Port of the web repo's src/sim/tuning.ts.
local Types = require("./Types")

local Tuning = {}

Tuning.STAT_BUDGET = 20 -- speed + power + recovery + stamina must not exceed this
Tuning.STAT_MAX = 10 -- each stat is 0..10

-- ---------- body ----------
-- Indexed by [gender][body]; metres.
Tuning.HEIGHT = table.freeze({
	male = table.freeze({ tall = 1.95, balanced = 1.78, short = 1.63 }),
	female = table.freeze({ tall = 1.82, balanced = 1.68, short = 1.58 }),
}) :: { [string]: { [string]: number } }
Tuning.HEIGHT_REF = 1.78 -- m, the height the reach numbers below are tuned for
function Tuning.heightOf(s: Types.Stats): number
	return Tuning.HEIGHT[s.gender][s.body]
end
Tuning.BODY_SPEED = { tall = 0.92, balanced = 1, short = 1.08 } :: { [string]: number } -- top-speed multiplier
Tuning.BODY_ACCEL = { tall = 0.7, balanced = 1, short = 1.25 } :: { [string]: number } -- acceleration multiplier
Tuning.BODY_TURN = { tall = 0.55, balanced = 1, short = 1.3 } :: { [string]: number } -- how fast velocity direction can change
Tuning.BODY_JUMP = { tall = 0.95, balanced = 1, short = 1.05 } :: { [string]: number } -- jump height multiplier

-- ---------- movement ----------
Tuning.BASE_TOP_SPEED = 4 -- m/s at speed stat 5 on a balanced body
Tuning.SPEED_STAT_SPAN = 0.25 -- speed stat 0 / 10 gives -25% / +25% top speed
Tuning.BASE_ACCEL = 22 -- m/s^2 at speed stat 5 on a balanced body
Tuning.CHARGE_MOVE_FACTOR = 0.6 -- moving while a shot is charging runs at 60% speed
Tuning.AIR_CONTROL = 0.2 -- share of ground acceleration available in the air
Tuning.TURN_RATE = 9 -- rad/s the visual facing turns toward the shuttle (scaled by body turn)
Tuning.FACING_LIMIT = 1.2 -- facing never turns more than this far from the net direction
Tuning.MOVE_DEADZONE = 0.05 -- move input below this counts as no input
Tuning.MOVING_SPEED = 0.3 -- m/s above which action reads 'moving'
Tuning.HALF_MARGIN_X = 0.6 -- how far outside the side line a player may stand
Tuning.HALF_MARGIN_BACK = 0.8 -- how far behind the back line a player may stand
Tuning.NET_CLEARANCE = 0.45 -- closest a player's feet may get to the net plane

-- ---------- racket plane ----------
Tuning.RACKET_FORWARD = 0.5 -- plane distance in front of the feet, toward the net
Tuning.REACH_LATERAL_BASE = 0.9 -- sideways reach at balanced height (racket.x = +-1)
Tuning.REACH_LATERAL_PER_M = 1.0 -- extra sideways reach per metre of height above 1.78
Tuning.RACKET_LOW = 0.3 -- racket head height at racket.y = -1 (about knee)
Tuning.RACKET_TOP_FACTOR = 1.3 -- overhead head height = height * this + RACKET_TOP_OFFSET
Tuning.RACKET_TOP_OFFSET = 0.15
Tuning.SERVE_MAX_CONTACT = 1.15 -- serve contact must be at or below this height (racket head and launch contact are clamped)

-- ---------- swing and hit ----------
Tuning.SWING_WINDOW = 0.12 -- s the swing can make contact after release
Tuning.SWING_COOLDOWN = 0.35 -- s after a swing starts before the next one may start
Tuning.HIT_RADIUS_BASE = 0.35 -- m, hit radius with assist 0
Tuning.HIT_RADIUS_ASSIST = 0.45 -- m, extra hit radius at assist 1
Tuning.SWEET_RADIUS = 0.12 -- m, contact closer than this to the racket head is perfect
Tuning.WRONG_SIDE_DEADZONE = 0.1 -- racket.x past this on the wrong side makes a basic swing weak

-- ---------- charge ----------
Tuning.CHARGE_FULL_TIME = 1.2 -- s of holding for a full charge
Tuning.LOW_STAMINA_CHARGE_CAP = 0.5 -- max charge at zero stamina (1 at STAMINA_FULL_CHARGE or more)
Tuning.STAMINA_FULL_CHARGE = 0.4 -- stamina level at which the charge cap reaches 1

-- ---------- stamina and fatigue (stamina 0..1) ----------
Tuning.CHARGE_DRAIN = 0.06 -- stamina per second of holding a charge
Tuning.JUMP_COST = 0.03 -- stamina per jump
Tuning.DIVE_COST = 0.08 -- stamina per dive
Tuning.STAMINA_COST_SPAN = 0.1 -- drain scales by 1 + (5 - stamina stat) * this (stat 0 = x1.5, 10 = x0.5)
Tuning.STAMINA_REGEN = 0.03 -- stamina per second when not charging or diving
Tuning.STAMINA_REGEN_SPAN = 0.06 -- regen scales by 1 + (stamina stat - 5) * this
Tuning.LOW_STAMINA = 0.3 -- below this stamina, speed starts to drop
Tuning.LOW_STAMINA_SPEED = 0.75 -- speed multiplier at zero stamina
Tuning.FATIGUE_BUILD = 0.01 -- fatigue per second spent running at full speed
Tuning.FATIGUE_DECAY = 0.01 -- fatigue lost per second standing still
Tuning.FATIGUE_SPEED_LOSS = 0.12 -- top speed lost at full fatigue
Tuning.FATIGUE_REGEN_LOSS = 0.6 -- regen lost at full fatigue
Tuning.FATIGUE_CHARGE_LOSS = 0.2 -- max charge lost at full fatigue
Tuning.BETWEEN_POINTS_STAMINA = 0.25 -- stamina restored by recoverBetweenPoints
Tuning.BETWEEN_POINTS_FATIGUE = 0.25 -- fatigue removed by recoverBetweenPoints

-- ---------- jump ----------
Tuning.JUMP_MIN = 0.3 -- m, jump height at no charge
Tuning.JUMP_MAX = 0.7 -- m, jump height at full charge
Tuning.JUMP_CHARGE_FULL = 0.6 -- s of holding Space for the full jump
Tuning.JUMP_POWER_SPAN = 0.02 -- jump scales by 1 + (power - 5) * this
Tuning.GRAVITY = 9.81 -- m/s^2 for the player's jump arc

-- ---------- dive ----------
Tuning.DIVE_DISTANCE = 1.8 -- m lunged
Tuning.DIVE_TIME = 0.35 -- s the lunge lasts (the one chance to lift)
Tuning.DIVE_RACKET_MAX_Y = 0.5 -- racket head height cap while diving
Tuning.DOWN_RACKET_Y = 0.15 -- racket head height while lying down
Tuning.DIVE_RADIUS_BONUS = 0.3 -- m of extra hit radius while diving
Tuning.DIVE_LIFT_CHARGE = 0.5 -- the lift from a dive is a clear at this charge
Tuning.GET_UP_BASE = 12 -- presses to get up at recovery 0
Tuning.GET_UP_PER_RECOVERY = 0.8 -- presses saved per recovery point
Tuning.GET_UP_MIN = 4 -- fewest presses ever needed

-- ---------- shot launch ----------
Tuning.RANDOM_SPREAD_ANGLE = (3 * math.pi) / 180 -- rad of aim error on a non-perfect shot
Tuning.RANDOM_SPREAD_DEPTH = 0.8 -- m of landing-depth error on a non-perfect shot
Tuning.PERFECT_SPREAD = 0.15 -- perfect shots keep this share of the spread
Tuning.PERFECT_FLATTEN = (6 * math.pi) / 180 -- rad flatter (so quicker) arc on a perfect shot
Tuning.FLICK_MAX_ANGLE = (25 * math.pi) / 180 -- rad of left/right aim at full flick
Tuning.FLICK_FULL = 3 -- racketVel.x (units/s) that counts as a full flick
Tuning.SPEED_CAP = 62 -- m/s launch speed cap at power 5
Tuning.SPEED_CAP_POWER_SPAN = 0.02 -- cap scales by 1 + (power - 5) * this
Tuning.SPEED_MIN = 3 -- m/s lowest launch speed the solver tries

Tuning.CLEAR_DEPTH_NEAR = 1.5 -- m from the back line at zero charge
Tuning.CLEAR_DEPTH_FAR = 0.3 -- m from the back line at full charge
Tuning.CLEAR_ELEVATIONS_DEG = {48, 56, 40, 64, 34} -- clear launch angles tried, preferred first

Tuning.DROP_DEPTH_MIN = 0.5 -- m past the net at zero charge
Tuning.DROP_DEPTH_MAX = 3 -- m past the net at full charge
Tuning.DROP_ELEVATIONS_DEG = {-5, 0, 8, 16, 25, 35, 50, 65} -- launch angles tried, flattest first

Tuning.SMASH_SPEED_MIN = 45 -- m/s at zero charge, power 5
Tuning.SMASH_SPEED_MAX = 80 -- m/s at full charge, power 5
Tuning.SMASH_POWER_SPAN = 0.03 -- speed scales by 1 + (power - 5) * this
Tuning.SMASH_PERFECT_BONUS = 1.1 -- speed multiplier on a perfect smash
Tuning.SMASH_SPEED_HARD_CAP = 90 -- m/s, never faster
Tuning.SMASH_DEPTH_FLAT = 5 -- m past the net when hit from a low contact
Tuning.SMASH_DEPTH_STEEP = 2.8 -- m past the net when hit from a high contact
Tuning.SMASH_STEEP_FROM = 2 -- m contact height where the smash starts to steepen
Tuning.SMASH_STEEP_TO = 3.4 -- m contact height of the steepest smash

Tuning.BASIC_DEPTH = 5 -- m past the net of a flat drive
Tuning.BASIC_ELEVATIONS_DEG = {3, 7, 12, 18, 26, 38, 50} -- flat drive launch angles tried, flattest first
Tuning.WEAK_DEPTH = 2.5 -- m past the net of a wrong-side basic swing
Tuning.WEAK_ELEVATIONS_DEG = {35, 45, 55} -- weak shot launch angles tried (lobbed and slow)

Tuning.NET_TAPE_HEIGHT = 1.524 -- m, contact above this is a kill
Tuning.KILL_SPEED = 22 -- m/s of a net kill
Tuning.KILL_DEPTH = 2.2 -- m past the net where a kill lands
Tuning.TUMBLE_DEPTH = 0.5 -- m past the net where a tumble lands
Tuning.TUMBLE_ELEVATIONS_DEG = {20, 30, 40, 50, 60, 70, 80} -- tumble launch angles tried
Tuning.PUSH_FLICK_UP = 3 -- racketVel.y (units/s) that counts as strongly up (push deep)
Tuning.PUSH_DEPTH = 5 -- m past the net of a net push
Tuning.PUSH_ELEVATIONS_DEG = {20, 30, 40, 50, 60, 70} -- push launch angles tried, flattest first

Tuning.SERVE_SHORT_PAST_LINE_MIN = 0.15 -- m past the short service line at zero charge
Tuning.SERVE_SHORT_PAST_LINE_MAX = 0.7 -- m past the short service line at full charge
Tuning.SERVE_SHORT_ELEVATIONS_DEG = {15, 25, 35, 45, 60} -- short serve launch angles tried
Tuning.SERVE_LONG_FROM_LINE_MIN = 0.6 -- m before the back line at zero charge
Tuning.SERVE_LONG_FROM_LINE_MAX = 0.15 -- m before the back line at full charge
Tuning.SERVE_LONG_ELEVATIONS_DEG = {55, 48, 62, 40} -- long serve launch angles tried

Tuning.SOLVE_TOLERANCE = 0.25 -- m landing error the solver accepts
Tuning.SOLVE_ITERATIONS = 20 -- bisection steps per search
Tuning.ANGLE_SEARCH_MIN_DEG = -85 -- steepest downward angle the smash/kill solver tries
Tuning.ANGLE_SEARCH_MAX_DEG = 60 -- steepest upward angle the smash/kill solver tries (low contacts must still clear the net)

-- ---------- assist modes (sim/assist.ts, game/) ----------
Tuning.ASSIST_GAME_SPEED = { easy = 0.75, normal = 1, pro = 1, timing = 1 } :: { [string]: number } -- simulation time per real second
Tuning.ASSIST_PULL = 0.5 -- easy mode: strength (0..1) of the pull toward the predicted landing spot, added to WASD
Tuning.ASSIST_LOOKAHEAD = 2.5 -- s the auto racket looks ahead along the shuttle flight
Tuning.ASSIST_LOOKAHEAD_STEP = 1 / 60 -- s per look-ahead step (coarse on purpose: cheap)
Tuning.ASSIST_SLOW_RADIUS = 0.3 -- m from the target inside which assisted movement eases off
Tuning.ASSIST_HOME_DEPTH = 3.2 -- m behind the net where timing mode parks the player between shots
Tuning.ASSIST_INCOMING_SPEED = 0.5 -- m/s of shuttle speed toward the player that counts as an incoming shot

-- ---------- footwork (sim/index.ts, read by render through sim/footwork.ts) ----------
Tuning.FOOTWORK_RECOVERY_SPAN = 0.4 -- split hop and lunge delay scale by 1 + (5 - recovery) / 5 * this (stat 10 = x0.6)
Tuning.SPLIT_INCOMING_SPEED = 2 -- m/s of shuttle speed toward the player that counts as the opponent hitting
Tuning.SPLIT_MAX_SPEED = 2 -- m/s: a player already moving faster than this skips the split step
Tuning.SPLIT_HOP_TIME = 0.28 -- s the split hop lasts at recovery 5
Tuning.SPLIT_WINDOW = 0.32 -- s after the opponent's contact within which landing earns the boost
Tuning.SPLIT_BOOST_TIME = 0.3 -- s the reaction boost lasts after landing
Tuning.SPLIT_BOOST_ACCEL = 1.5 -- acceleration multiplier during the reaction boost
Tuning.FOOTWORK_MIN_SPEED = 1 -- m/s below which a move is not a chasse or crossover
Tuning.CHASSE_MAX_SPEED = 4.5 -- m/s above which sideways movement is a run, not a shuffle
Tuning.CHASSE_SIDEWAYS = 0.8 -- share of speed along x that counts as mostly sideways
Tuning.CROSSOVER_MIN_SPEED = 2.5 -- m/s backward (away from the net) that starts a crossover step
Tuning.CROSSOVER_SPEED_MUL = 1.08 -- backward speed multiplier while crossing over
Tuning.CHASSE_STEP_LENGTH = 0.9 -- m of travel per full chasse or crossover cycle (phase 0..1)
Tuning.LUNGE_REACH = 0.3 -- m of extra forward racket reach at balanced height (scales with height)
Tuning.LUNGE_RECOVERY = 0.25 -- s of no movement after a lunge at recovery 5
Tuning.LUNGE_MIN_SPEED = 1 -- m/s toward the net needed to lunge
Tuning.RECOVER_TIME = 0.35 -- s the "recover" label lasts after a swing

return Tuning
