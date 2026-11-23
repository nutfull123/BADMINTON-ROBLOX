--!strict
-- Career: offline knockout tournaments against bots (pure Luau, no math.random, no os.time).
-- Port of the web repo's src/career/index.ts and src/career/parse.ts.
-- All randomness comes from a generator seeded with Tournament.seed, so a saved tournament replays the same way.
-- Bracket indices (a, b, winner, entrants, rounds, players) are 1-based; counts (unlocked, best, roundReached)
-- keep the web numbers (0 = first round ... roundCount = champion).
local CareerEvents = require("./CareerEvents")
local CareerTuning = require("./CareerTuning")
local Sim = require("./Sim")
local Types = require("./Types")

type BodyType = Types.BodyType
type BotLevel = CareerTuning.BotLevel
type BracketMatch = Types.BracketMatch
type CareerProgress = Types.CareerProgress
type Entrant = Types.Entrant
type Gender = Types.Gender
type MatchEvent = Types.MatchEvent
type Stats = Types.Stats
type TeamPlayer = Types.TeamPlayer
type Tier = CareerTuning.Tier
type TierId = Types.TierId
type Tournament = Types.Tournament

export type RoundName = "R32" | "R16" | "QF" | "SF" | "F"
export type MatchFormat = "1x15" | "3x15" | "3x21"
export type FullFormat = "3x15" | "3x21"

export type HumanMatch = {
	round: number, -- 1-based index into Tournament.rounds
	roundName: RoundName,
	opponent: Entrant,
	partner: TeamPlayer?, -- the bot partner in doubles
	botLevel: BotLevel,
	format: MatchFormat, -- "1x15" before the semi-finals
}

local K = CareerTuning
local TIERS = K.TIERS
local eventsFor = CareerEvents.eventsFor
local isDoubles = CareerEvents.isDoubles
local teamFits = CareerEvents.teamFits
local validateStats = Sim.validateStats

local Career = {}

Career.TIERS = TIERS
Career.eventsFor = eventsFor

local ROUND_NAMES: { RoundName } = { "F" :: RoundName, "SF" :: RoundName, "QF" :: RoundName, "R16" :: RoundName, "R32" :: RoundName } -- counted back from the final
local BODY_TYPES: { BodyType } = { "tall" :: BodyType, "balanced" :: BodyType, "short" :: BodyType }
local EVENTS: { MatchEvent } = { "MS" :: MatchEvent, "WS" :: MatchEvent, "MD" :: MatchEvent, "WD" :: MatchEvent, "XD" :: MatchEvent }
local MAX_TEXT = 40

local function log2Int(n: number): number
	return math.floor(math.log(n, 2) + 0.5)
end

local function findTierIndex(id: string): number?
	for i, t in TIERS do
		if t.id == id then
			return i
		end
	end
	return nil
end

function Career.tierOf(id: TierId): Tier
	local idx = findTierIndex(id)
	assert(idx ~= nil, `unknown tier "{id}"`)
	return TIERS[idx]
end

function Career.roundCount(t: { entrants: { Entrant } }): number
	return log2Int(#t.entrants)
end

function Career.newCareer(): CareerProgress
	return { unlocked = 1, best = {}, current = nil }
end

function Career.canEnter(career: CareerProgress, tier: TierId): boolean
	local idx = findTierIndex(tier)
	return idx ~= nil and idx <= career.unlocked
end

-- ---------- seeded random (mulberry32, exact 32-bit math) ----------

type Rng = () -> number

local function imul32(a: number, b: number): number
	local aLo = bit32.band(a, 0xFFFF)
	local aHi = bit32.rshift(a, 16)
	local bLo = bit32.band(b, 0xFFFF)
	local bHi = bit32.rshift(b, 16)
	local mid = bit32.band(aHi * bLo + aLo * bHi, 0xFFFF)
	return bit32.band(bit32.lshift(mid, 16) + aLo * bLo, 0xFFFFFFFF)
end

local function mulberry32(seed: number): Rng
	local a = bit32.band(seed, 0xFFFFFFFF)
	return function(): number
		a = bit32.band(a + 0x6D2B79F5, 0xFFFFFFFF)
		local t = imul32(bit32.bxor(a, bit32.rshift(a, 15)), bit32.bor(1, a))
		t = bit32.bxor(bit32.band(t + imul32(bit32.bxor(t, bit32.rshift(t, 7)), bit32.bor(61, t)), 0xFFFFFFFF), t)
		return bit32.bxor(t, bit32.rshift(t, 14)) / 4294967296
	end
end

-- A generator for (seed, salts...): the same inputs always give the same stream.
local function rngFor(seed: number, ...: number): Rng
	local h = bit32.band(seed, 0xFFFFFFFF)
	for _, s in { ... } do
		h = bit32.band(imul32(bit32.bxor(h, bit32.band(s, 0xFFFFFFFF)), 0x9E3779B1) + 0x7F4A7C15, 0xFFFFFFFF)
	end
	return mulberry32(h)
end

local function randInt(rng: Rng, n: number): number
	return math.floor(rng() * n) -- 0..n-1
end

local function pick<V>(rng: Rng, list: { V }): V
	return list[randInt(rng, #list) + 1]
end

-- ---------- bots ----------

local function botStats(rng: Rng, tier: Tier, gender: Gender): Stats
	local spread = K.BOT_POINTS_SPREAD
	local total = tier.botPoints + randInt(rng, 2 * spread + 1) - spread
	total = math.max(K.BOT_POINTS_MIN, math.min(K.BOT_POINTS_MAX, total))
	local speed, power, recovery, stamina = 0, 0, 0, 0
	local left = total
	while left > 0 do -- one point at a time to a random stat that is not full yet
		local idx = randInt(rng, 4)
		if idx == 0 and speed < 10 then
			speed += 1
			left -= 1
		elseif idx == 1 and power < 10 then
			power += 1
			left -= 1
		elseif idx == 2 and recovery < 10 then
			recovery += 1
			left -= 1
		elseif idx == 3 and stamina < 10 then
			stamina += 1
			left -= 1
		end
	end
	return {
		gender = gender,
		body = BODY_TYPES[randInt(rng, #BODY_TYPES) + 1],
		speed = speed,
		power = power,
		recovery = recovery,
		stamina = stamina,
	}
end

local function botName(rng: Rng, taken: { [string]: boolean }): string
	local name = ""
	for _ = 1, 30 do
		name = `{pick(rng, K.FIRST_SYLLABLES)}{pick(rng, K.FIRST_ENDINGS)} {pick(rng, K.LAST_SYLLABLES)}{pick(rng, K.LAST_ENDINGS)}`
		if not taken[name] then
			break
		end
	end
	taken[name] = true
	return name
end

-- ---------- the draw ----------

function Career.createTournament(tier: TierId, event: MatchEvent, human: TeamPlayer, seed: number): Tournament
	local allowed = false
	for _, ev: MatchEvent in eventsFor(human.stats.gender) do
		if ev == event then
			allowed = true
			break
		end
	end
	if not allowed then
		error(`{event} does not fit a {human.stats.gender} character`)
	end
	local td = Career.tierOf(tier)
	local rng = rngFor(seed)
	local taken: { [string]: boolean } = { [human.name] = true }
	local doubles = isDoubles(event)

	local function teamGenders(): { Gender }
		if event == "XD" then
			return { "male" :: Gender, "female" }
		end
		local g: Gender = if event == "MS" or event == "MD" then "male" else "female"
		if doubles then
			return { g, g }
		end
		return { g }
	end

	local function bot(g: Gender): TeamPlayer
		return { name = botName(rng, taken), stats = botStats(rng, td, g) }
	end

	local humanPlayers: { TeamPlayer } = {
		{
			name = human.name,
			stats = {
				gender = human.stats.gender,
				body = human.stats.body,
				speed = human.stats.speed,
				power = human.stats.power,
				recovery = human.stats.recovery,
				stamina = human.stats.stamina,
			},
		},
	}
	if doubles then
		-- partner: same gender in MD/WD, the other in XD
		local g: Gender = if event == "XD"
			then (if human.stats.gender == "male" then "female" else "male")
			else human.stats.gender
		table.insert(humanPlayers, bot(g))
	end

	local entrants: { Entrant } = {}
	local humanSlot = randInt(rng, td.size) + 1
	for i = 1, td.size do
		local players: { TeamPlayer }
		if i == humanSlot then
			players = humanPlayers
		else
			players = {}
			for _, g: Gender in teamGenders() do
				table.insert(players, bot(g))
			end
		end
		table.insert(entrants, { id = `e{i}`, human = i == humanSlot, players = players })
	end

	local first: { BracketMatch } = {}
	for i = 1, td.size, 2 do
		table.insert(first, { a = i, b = i + 1, winner = nil, score = nil })
	end
	return { tier = tier, event = event, seed = seed, entrants = entrants, rounds = { first }, status = "playing" }
end

-- ---------- playing ----------

local function humanIndex(t: Tournament): number
	for i, e in t.entrants do
		if e.human then
			return i
		end
	end
	return 0
end

local function hasHuman(t: Tournament, m: BracketMatch): boolean
	local hi = humanIndex(t)
	return m.a == hi or m.b == hi
end

function Career.humanMatch(t: Tournament, fullFormat: FullFormat): HumanMatch?
	if t.status ~= "playing" then
		return nil
	end
	local round = #t.rounds
	local currentRound = t.rounds[round]
	if currentRound == nil then
		return nil
	end
	local found: BracketMatch? = nil
	for _, x in currentRound do
		if hasHuman(t, x) and x.winner == nil then
			found = x
			break
		end
	end
	if found == nil then
		return nil
	end
	local hi = humanIndex(t)
	local oppIdx = if found.a == hi then found.b else found.a
	local opponent = t.entrants[oppIdx]
	local left = Career.roundCount(t) - round + 1 -- 1 = final
	local format: MatchFormat = if left <= 2 then fullFormat else "1x15"
	return {
		round = round,
		roundName = ROUND_NAMES[left],
		opponent = opponent,
		partner = t.entrants[hi].players[2],
		botLevel = Career.tierOf(t.tier).botLevel,
		format = format,
	}
end

-- Mean total of the team's players; singles is just the player's own total.
local function strength(e: Entrant): number
	local sum = 0
	for _, p in e.players do
		sum += p.stats.speed + p.stats.power + p.stats.recovery + p.stats.stamina
	end
	return sum / #e.players
end

local function winChance(a: Entrant, b: Entrant): number
	return 1 / (1 + 10 ^ ((strength(b) - strength(a)) / K.ELO_SCALE))
end

-- One game to 15: the loser's points are mostly 3..13, sometimes a deuce finish (16-14 .. 21-19).
local function gamePoints(rng: Rng): (number, number)
	if rng() < 0.2 then
		local l = 14 + randInt(rng, 6)
		return l + 2, l
	end
	return 15, 3 + math.floor((rng() + rng()) * 5.5)
end

-- Score in a-b order, e.g. "15-11" or "13-15 15-9 15-12".
local function simScore(rng: Rng, aWins: boolean, games: number): string
	local results: { boolean } = { aWins }
	if games == 3 then
		results = { aWins, aWins }
		if rng() < 0.3 then
			results = if rng() < 0.5 then { not aWins, aWins, aWins } else { aWins, not aWins, aWins }
		end
	end
	local parts: { string } = {}
	for _, aTook in results do
		local w, l = gamePoints(rng)
		table.insert(parts, if aTook then `{w}-{l}` else `{l}-{w}`)
	end
	return table.concat(parts, " ")
end

local function flipScore(score: string): string
	local parts: { string } = {}
	for _, g in string.split(score, " ") do
		local ab = string.split(g, "-")
		table.insert(parts, `{ab[2]}-{ab[1]}`)
	end
	return table.concat(parts, " ")
end

local function copyTournament(t: Tournament): Tournament
	local rounds: { { BracketMatch } } = {}
	for _, round in t.rounds do
		local rCopy: { BracketMatch } = {}
		for _, m in round do
			table.insert(rCopy, { a = m.a, b = m.b, winner = m.winner, score = m.score })
		end
		table.insert(rounds, rCopy)
	end
	return {
		tier = t.tier,
		event = t.event,
		seed = t.seed,
		entrants = t.entrants,
		rounds = rounds,
		status = t.status,
	}
end

local function simulateMatch(t: Tournament, r: number, i: number)
	local m = t.rounds[r][i]
	if m.winner ~= nil then
		return
	end
	local rng = rngFor(t.seed, r, i)
	local aWins = rng() < winChance(t.entrants[m.a], t.entrants[m.b])
	m.winner = if aWins then m.a else m.b
	m.score = simScore(rng, aWins, if Career.roundCount(t) - r + 1 <= 2 then 3 else 1)
end

local function settle(t: Tournament, won: boolean, score: string?): Tournament
	local nextT = copyTournament(t)
	if nextT.status ~= "playing" then
		return nextT
	end
	local hi = humanIndex(nextT)
	local r = #nextT.rounds
	local mine: BracketMatch? = nil
	for _, m in nextT.rounds[r] do
		if hasHuman(nextT, m) and m.winner == nil then
			mine = m
			break
		end
	end
	if mine == nil then
		return nextT
	end
	local opp = if mine.a == hi then mine.b else mine.a
	mine.winner = if won then hi else opp
	-- stored in a-b order; the caller's score is from the player's side
	mine.score = if score == nil then nil elseif mine.a == hi then score else flipScore(score)
	for i = 1, #nextT.rounds[r] do
		simulateMatch(nextT, r, i)
	end
	while true do
		local round = nextT.rounds[r]
		if #round == 1 then
			nextT.status = if round[1].winner == hi then "won" else "out"
			return nextT
		end
		local nextRound: { BracketMatch } = {}
		for i = 1, #round // 2 do
			table.insert(nextRound, {
				a = round[2 * i - 1].winner :: number,
				b = round[2 * i].winner :: number,
				winner = nil,
				score = nil,
			})
		end
		table.insert(nextT.rounds, nextRound)
		r += 1
		if won then
			return nextT -- the player plays this round
		end
		for i = 1, #nextT.rounds[r] do
			simulateMatch(nextT, r, i) -- out: finish the bracket
		end
	end
end

-- `score` is from the player's side ("15-11" or "13-15 15-9 15-12"); recorded in the bracket in a-b order.
function Career.recordHumanResult(t: Tournament, won: boolean, score: string): Tournament
	return settle(t, won, score)
end

-- Leaving the tournament counts as losing the current round: no score, and finishTournament gives no bonus.
function Career.abandonTournament(t: Tournament): Tournament
	return settle(t, false, nil)
end

-- ---------- points and results ----------

-- Last round the player took part in: 0 = first round ... roundCount = champion.
function Career.roundReached(t: Tournament): number
	if t.status == "won" then
		return Career.roundCount(t)
	end
	local last = 0
	for r, round in t.rounds do
		for _, m in round do
			if hasHuman(t, m) then
				last = r - 1
				break
			end
		end
	end
	return last
end

function Career.matchPoints(botLevel: BotLevel, won: boolean): number
	return K.WIN_POINTS[botLevel] * (if won then 1 else K.LOSS_FRACTION)
end

-- champion full, finalist half, semi-finalist a quarter, otherwise nothing.
function Career.placementBonus(tier: TierId, reached: number, rounds: number): number
	local champion = K.CHAMPION_BONUS[tier]
	if reached >= rounds then
		return champion
	end
	if reached == rounds - 1 then
		return champion * K.FINALIST_FRACTION
	end
	if reached == rounds - 2 then
		return champion * K.SEMI_FRACTION
	end
	return 0
end

function Career.finishTournament(
	career: CareerProgress,
	t: Tournament
): { career: CareerProgress, bonus: number, unlocked: TierId? }
	if t.status == "playing" then
		return { career = career, bonus = 0, unlocked = nil }
	end
	local reached = Career.roundReached(t)
	local rounds = Career.roundCount(t)
	local hi = humanIndex(t)
	local abandoned = false
	if t.status == "out" then
		for _, m in t.rounds[reached + 1] do
			if hasHuman(t, m) and m.winner ~= hi and m.score == nil then
				abandoned = true
				break
			end
		end
	end
	local bonus = if abandoned then 0 else Career.placementBonus(t.tier, reached, rounds)
	local ti = findTierIndex(t.tier) :: number
	local opensNext = reached >= rounds - 2 and ti == career.unlocked and ti < #TIERS
	local best: { [TierId]: number } = table.clone(career.best)
	best[t.tier] = math.max(best[t.tier] or 0, reached)
	return {
		career = {
			unlocked = career.unlocked + (if opensNext then 1 else 0),
			best = best,
			current = nil,
		},
		bonus = bonus,
		unlocked = if opensNext then TIERS[ti + 1].id else nil,
	}
end

-- ---------- parsing (untrusted save data) ----------

local function isInt(v: any, min: number, max: number): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge and math.floor(v) == v and v >= min and v <= max
end

local function isArray(v: any): boolean
	if type(v) ~= "table" then
		return false
	end
	local count = 0
	for k in v do
		if type(k) ~= "number" or k < 1 or math.floor(k) ~= k then
			return false
		end
		count += 1
	end
	return count == #v
end

local function parseStats(raw: any): Stats?
	if type(raw) ~= "table" then
		return nil
	end
	if type(raw.gender) ~= "string" or type(raw.body) ~= "string" then
		return nil
	end
	if type(raw.speed) ~= "number" or type(raw.power) ~= "number" or type(raw.recovery) ~= "number" or type(raw.stamina) ~= "number" then
		return nil
	end
	local s: Stats = {
		gender = raw.gender :: Gender,
		body = raw.body :: BodyType,
		speed = raw.speed,
		power = raw.power,
		recovery = raw.recovery,
		stamina = raw.stamina,
	}
	if validateStats(s, K.BOT_BUDGET) ~= nil then
		return nil
	end
	return s
end

local function textOk(v: any): boolean
	if type(v) ~= "string" then
		return false
	end
	local len = utf8.len(v)
	return len ~= nil and len <= MAX_TEXT
end

local function parseEntrant(raw: any): Entrant?
	if type(raw) ~= "table" or not textOk(raw.id) or type(raw.human) ~= "boolean" then
		return nil
	end
	if not isArray(raw.players) then
		return nil
	end
	local players: { TeamPlayer } = {}
	for _, p in raw.players do
		if type(p) ~= "table" or not textOk(p.name) then
			return nil
		end
		local stats = parseStats(p.stats)
		if stats == nil then
			return nil
		end
		table.insert(players, { name = p.name, stats = stats })
	end
	return { id = raw.id, human = raw.human, players = players }
end

local function parseMatch(raw: any, size: number): BracketMatch?
	if type(raw) ~= "table" or not isInt(raw.a, 1, size) or not isInt(raw.b, 1, size) or raw.a == raw.b then
		return nil
	end
	if raw.winner ~= nil and raw.winner ~= raw.a and raw.winner ~= raw.b then
		return nil
	end
	if raw.score ~= nil and not textOk(raw.score) then
		return nil
	end
	return { a = raw.a, b = raw.b, winner = raw.winner, score = raw.score }
end

local function parseTournament(raw: any): Tournament?
	if type(raw) ~= "table" then
		return nil
	end
	local tierIdx = if type(raw.tier) == "string" then findTierIndex(raw.tier) else nil
	local event: MatchEvent? = nil
	if type(raw.event) == "string" then
		for _, e: MatchEvent in EVENTS do
			if e == raw.event then
				event = e
				break
			end
		end
	end
	if tierIdx == nil or event == nil or not isInt(raw.seed, -(2 ^ 31), 2 ^ 32) then
		return nil
	end
	if raw.status ~= "playing" and raw.status ~= "won" and raw.status ~= "out" then
		return nil
	end
	local tier = TIERS[tierIdx]
	if not isArray(raw.entrants) or #raw.entrants ~= tier.size or not isArray(raw.rounds) then
		return nil
	end
	local size = tier.size
	local total = log2Int(size)

	local entrants: { Entrant } = {}
	local seenIds: { [string]: boolean } = {}
	local humanCount = 0
	local hi = 0
	for i, e in raw.entrants do
		local p = parseEntrant(e)
		if p == nil then
			return nil
		end
		local genders: { Gender } = {}
		for _, pl in p.players do
			table.insert(genders, pl.stats.gender)
		end
		if not teamFits(event, genders) then
			return nil
		end
		if seenIds[p.id] then
			return nil
		end
		seenIds[p.id] = true
		if p.human then
			humanCount += 1
			hi = i
		end
		table.insert(entrants, p)
	end
	if humanCount ~= 1 then
		return nil
	end

	if #raw.rounds < 1 or #raw.rounds > total then
		return nil
	end
	local rounds: { { BracketMatch } } = {}
	for r = 1, #raw.rounds do
		local rawRound = raw.rounds[r]
		local expectedLen = size // (2 ^ r)
		if not isArray(rawRound) or #rawRound ~= expectedLen then
			return nil
		end
		local round: { BracketMatch } = {}
		for _, m in rawRound do
			local pm = parseMatch(m, size)
			if pm == nil then
				return nil
			end
			table.insert(round, pm)
		end
		if r == 1 then
			local seen: { [number]: boolean } = {}
			local seenCount = 0
			for _, m in round do
				if not seen[m.a] then
					seen[m.a] = true
					seenCount += 1
				end
				if not seen[m.b] then
					seen[m.b] = true
					seenCount += 1
				end
			end
			if seenCount ~= size then
				return nil
			end
		else
			local prev = rounds[r - 1]
			for i, m in round do
				if m.a ~= prev[2 * i - 1].winner or m.b ~= prev[2 * i].winner then
					return nil
				end
			end
		end
		if r < #raw.rounds then
			for _, m in round do
				if m.winner == nil then
					return nil
				end
			end
		end
		table.insert(rounds, round)
	end

	local last = rounds[#rounds]
	local status: "playing" | "won" | "out" = if raw.status == "playing"
		then "playing"
		elseif raw.status == "won" then "won"
		else "out"
	if status == "playing" then
		local mineCount = 0
		local mineWinner: number? = nil
		for _, m in last do
			if m.a == hi or m.b == hi then
				mineCount += 1
				mineWinner = m.winner
			end
		end
		if mineCount ~= 1 or mineWinner ~= nil then
			return nil
		end
		for r = 1, #rounds - 1 do
			for _, m in rounds[r] do
				if (m.a == hi or m.b == hi) and m.winner ~= hi then
					return nil
				end
			end
		end
	else
		if #rounds ~= total then
			return nil
		end
		for _, m in last do
			if m.winner == nil then
				return nil
			end
		end
		if (last[1].winner == hi) ~= (status == "won") then
			return nil
		end
	end

	return {
		tier = tier.id,
		event = event,
		seed = raw.seed :: number,
		entrants = entrants,
		rounds = rounds,
		status = status,
	}
end

local function parseCareerInner(raw: any): CareerProgress?
	if type(raw) ~= "table" or not isInt(raw.unlocked, 1, #TIERS) or type(raw.best) ~= "table" then
		return nil
	end
	local best: { [TierId]: number } = {}
	for key, value in raw.best do
		if type(key) ~= "string" then
			return nil
		end
		local ti = findTierIndex(key)
		if ti == nil then
			return nil
		end
		local tier = TIERS[ti]
		if not isInt(value, 0, log2Int(tier.size)) then
			return nil
		end
		best[tier.id] = value
	end
	if raw.current == nil then
		return { unlocked = raw.unlocked, best = best, current = nil }
	end
	local current = parseTournament(raw.current)
	if current == nil then
		return nil
	end
	local ti = findTierIndex(current.tier) :: number
	if ti > raw.unlocked then -- played a locked tier
		return nil
	end
	return { unlocked = raw.unlocked, best = best, current = current }
end

-- Returns a clean CareerProgress, or nil when anything is wrong. Never throws.
function Career.parseCareer(raw: any): CareerProgress?
	local ok, result = pcall(parseCareerInner, raw)
	if not ok then
		return nil
	end
	return result
end

return Career
