--!strict
-- Shared type definitions, ported from the web repo's src/types.ts (game logic only; no rendering, camera,
-- input bindings, settings pages or network messages).
-- Luau arrays are 1-based, so every index is 1-based here: Slot is 1 or 2 (the web's 0 | 1; Luau has no
-- numeric literal types, so the type is plain number), and indices
-- into Tournament.entrants (BracketMatch.a / b / winner) start at 1. Counts (CareerProgress.unlocked, best)
-- are counts, not indices, and keep the web numbers.
-- Units: metres, seconds, m/s. Axes: x = across the court (+x is the near player's right when facing the
-- net), y = up, z = along the court. Net plane is z = 0. Near (human) half is z > 0, far half is z < 0.

export type Vec3 = { x: number, y: number, z: number }

export type Side = "near" | "far"
export type ServiceCourt = "right" | "left"
export type Slot = number -- always 1 or 2: partner index within a side; singles uses 1 only

-- MS men's singles, WS women's singles, MD men's doubles, WD women's doubles, XD mixed doubles.
export type MatchEvent = "MS" | "WS" | "MD" | "WD" | "XD"

-- ---------- rules ----------

export type MatchConfig = {
	pointsToWin: number, -- 15 or 21
	deuceAt: number, -- 14 or 20: from deuceAt-all, win by 2
	cap: number, -- 21 or 30: first to cap wins
	gamesToWin: number, -- 2 (best of 3)
	intervalAt: number, -- 8 or 11: interval when leader first reaches it; end change in deciding game
}

export type GameScore = { near: number, far: number }

export type MatchState = {
	config: MatchConfig,
	score: GameScore, -- current game
	completedGames: { GameScore },
	gamesWon: GameScore,
	server: Side,
	serviceCourt: ServiceCourt, -- court the server serves from (right on even own score)
	endsSwapped: boolean, -- true when players stand on the opposite ends from game 1
	intervalNow: boolean, -- true right after the rally that triggered an interval
	winner: Side?, -- nil until the match is over
	doubles: boolean,
	-- Doubles (BWF Law 11): which partner of each side stands in that side's right service court.
	-- Singles: always { near = 1, far = 1 } and slot 1 serves and receives.
	rightCourt: { near: Slot, far: Slot },
}

-- ---------- physics ----------

-- drag: multiplier on the air drag (worn shuttle > 1); nil means 1, so equipment-free play is unchanged.
export type ShuttleState = { pos: Vec3, vel: Vec3, drag: number? }

export type ShuttleEvent =
	{ kind: "none" }
	| { kind: "net" } -- hit the net, rally ends on its side
	| { kind: "floor", at: Vec3 } -- touched the floor at `at`

-- ---------- sim ----------

export type BodyType = "tall" | "balanced" | "short"
export type Gender = "male" | "female"

export type Stats = {
	gender: Gender, -- look and height range only; the stat budget is the same
	body: BodyType,
	speed: number, -- 0..10
	power: number, -- 0..10
	recovery: number, -- 0..10
	stamina: number, -- 0..10   speed+power+recovery+stamina <= STAT_BUDGET (20)
}

export type ShotType = "basic" | "smash" | "drop" | "clear" | "net" | "serveShort" | "serveLong"
export type ShotButton = "attack" | "soft" | "lift"
export type TimingGrade = "perfect" | "normal" | "mishit"

-- One frame of player intent. Produced by input for the human and by the bot.
export type Intent = {
	move: { x: number, z: number }, -- -1..1 each, already resolved to court axes
	racket: { x: number, y: number }, -- -1..1: x backhand(-1)..forehand(+1), y low(-1)..overhead(+1)
	racketVel: { x: number, y: number }, -- racket motion per second in the same units (the "flick")
	charging: ShotType?, -- shot whose button is held
	chargeTime: number, -- seconds the current charge has been held
	release: ShotType?, -- shot released this frame (swing now)
	basicSwing: ("forehand" | "backhand")?, -- pressed this frame
	jumpCharge: number, -- seconds jump has been held, 0 if not
	jumpRelease: boolean, -- jump released this frame
	dive: boolean, -- dive pressed this frame (also mash to get up)
	netShot: boolean, -- net shot pressed this frame
	grade: TimingGrade?, -- server timing grade for human swings; nil for bots
}

export type PlayerAction = "idle" | "moving" | "charging" | "swinging" | "airborne" | "diving" | "down"

export type PlayerState = {
	side: Side,
	slot: Slot, -- partner index on its side (1 in singles)
	stats: Stats,
	pos: Vec3, -- feet
	vel: Vec3,
	facing: number, -- radians, 0 = facing the net
	racketHead: Vec3, -- world position of the racket head
	action: PlayerAction,
	staminaNow: number, -- 0..1
	fatigue: number, -- 0..1, builds over long rallies
	getUpPressesLeft: number, -- while action == "down"
}

export type HitResult = {
	shot: ShotType,
	perfect: boolean,
	launch: ShuttleState, -- shuttle state right after contact
	charge: number, -- 0..1, what the swing was charged to (equipment wear)
	weak: boolean, -- wrong-side basic swing
}

-- What a player's equipment does to a shot, as fractions (Equipment.effectPct) plus the shuttle's state.
-- nil in Sim and Shots means no equipment. repulsion is 1, or REPULSION_BROKEN after a string snaps.
export type Gear = {
	power: number,
	control: number,
	sweetSpot: number,
	swing: number,
	touch: number,
	repulsion: number,
	wobble: number, -- 0..1, worn shuttle
	drag: number, -- shuttle drag multiplier
	moveSpeed: number?,
	shoeRecovery: number?,
	shoeStamina: number?,
	shoeGrip: number?,
}

-- Racket aid for the human (web src/types.ts AimView): where the racket face is, where the incoming shuttle is
-- right now, which side the racket is on, and whether it is close enough to hit. Added for the sim port (R1b).
export type AimView = {
	racket: Vec3,
	target: Vec3?,
	side: "forehand" | "backhand",
	onTarget: boolean,
}

-- ---------- career (offline tournaments against bots and earned stat points) ----------

export type TierId = "club" | "regional" | "national" | "masters" -- unlocked in this order
export type TeamPlayer = { name: string, stats: Stats } -- fictional bot names only
export type Entrant = {
	id: string,
	human: boolean, -- true for the player's side (in doubles: the player + a bot partner)
	players: { TeamPlayer }, -- 1 in singles, 2 in doubles; for the human entrant players[1] is the character
}
export type BracketMatch = {
	a: number, -- 1-based index into Tournament.entrants
	b: number,
	winner: number?, -- 1-based index of a or b, nil while not played
	score: string?, -- e.g. "15-12" or "15-12 13-15 15-9"; nil while not played
}
export type Tournament = {
	tier: TierId,
	event: MatchEvent,
	seed: number, -- drives the draw, bot stats and simulated results
	entrants: { Entrant }, -- 8, 16 or 32
	rounds: { { BracketMatch } }, -- rounds[1] = first round ... last = final; later rounds fill in as decided
	status: "playing" | "won" | "out",
}
export type CareerProgress = {
	unlocked: number, -- how many tiers are open, 1..4 (club is always open)
	best: { [TierId]: number }, -- best round reached per tier: 0 = first round ... #rounds = champion
	current: Tournament?,
}

return {}
