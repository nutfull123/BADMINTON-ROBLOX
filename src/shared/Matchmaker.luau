--!strict
-- Pure matchmaking queue picker for 1v1 and 2v2 badminton. No Roblox globals.
-- Deterministic for the same input order; never double-books a player; keeps 2-player parties together.
local Types = require("./Types")

type Side = Types.Side
type Slot = Types.Slot

export type Mode = "1v1" | "2v2"
export type Entry = {
	id: string,
	mode: Mode,
	rating: number,
	partyIds: { number }, -- 1 player in 1v1, 1 or 2 players in 2v2
	since: number, -- queue join timestamp in seconds
}

export type Seat = { userId: number, side: Side, slot: Slot }
export type Match = {
	mode: Mode,
	entryIds: { string },
	seats: { Seat },
	gap: number,
}
export type PickResult = {
	matches: { Match },
	remaining: { Entry },
}

local Matchmaker = {}

Matchmaker.BASE_GAP = 100
Matchmaker.WIDEN_STEP = 50
Matchmaker.WIDEN_SECONDS = 10
Matchmaker.MAX_GAP = 600

-- Allowed rating gap: starts at 100, widens by 50 every 10 s waited, capped at 600.
function Matchmaker.allowedGap(waitSeconds: number): number
	local steps = math.floor(math.max(0, waitSeconds) / Matchmaker.WIDEN_SECONDS)
	return math.min(Matchmaker.MAX_GAP, Matchmaker.BASE_GAP + steps * Matchmaker.WIDEN_STEP)
end

local function validEntry(e: Entry): boolean
	local n = #e.partyIds
	if e.mode == "1v1" then
		return n == 1
	end
	if n == 1 then
		return true
	end
	return n == 2 and e.partyIds[1] ~= e.partyIds[2]
end

local function sharesUser(a: Entry, b: Entry): boolean
	for _, ua in a.partyIds do
		for _, ub in b.partyIds do
			if ua == ub then
				return true
			end
		end
	end
	return false
end

local function entryAvailable(idx: number, e: Entry, usedEntry: { [number]: boolean }, usedUser: { [number]: boolean }): boolean
	if usedEntry[idx] then
		return false
	end
	for _, uid in e.partyIds do
		if usedUser[uid] then
			return false
		end
	end
	return true
end

type Team = {
	indices: { number },
	userIds: { number },
	rating: number,
	earliest: number,
	spread: number, -- 0 for a duo party, |r1 - r2| for two solos
}

local function teamsDisjoint(a: Team, b: Team): boolean
	for _, ia in a.indices do
		for _, ib in b.indices do
			if ia == ib then
				return false
			end
		end
	end
	for _, ua in a.userIds do
		for _, ub in b.userIds do
			if ua == ub then
				return false
			end
		end
	end
	return true
end

local function pick1v1(
	entries: { Entry },
	now: number,
	usedEntry: { [number]: boolean },
	usedUser: { [number]: boolean },
	matches: { Match }
)
	local pool: { number } = {}
	for i, e in entries do
		if e.mode == "1v1" and validEntry(e) then
			table.insert(pool, i)
		end
	end

	while true do
		local bestI, bestJ = 0, 0
		local bestGap, bestEarliest = math.huge, math.huge
		for aPos = 1, #pool - 1 do
			local i = pool[aPos]
			local ea = entries[i]
			if entryAvailable(i, ea, usedEntry, usedUser) then
				for bPos = aPos + 1, #pool do
					local j = pool[bPos]
					local eb = entries[j]
					if entryAvailable(j, eb, usedEntry, usedUser) and not sharesUser(ea, eb) then
						local gap = math.abs(ea.rating - eb.rating)
						local earliest = math.min(ea.since, eb.since)
						if gap <= Matchmaker.allowedGap(now - earliest) then
							if gap < bestGap or (gap == bestGap and earliest < bestEarliest) then
								bestI, bestJ, bestGap, bestEarliest = i, j, gap, earliest
							end
						end
					end
				end
			end
		end
		if bestI == 0 then
			break
		end
		local ea, eb = entries[bestI], entries[bestJ]
		usedEntry[bestI], usedEntry[bestJ] = true, true
		usedUser[ea.partyIds[1]], usedUser[eb.partyIds[1]] = true, true
		table.insert(matches, {
			mode = "1v1",
			entryIds = { ea.id, eb.id },
			seats = {
				{ userId = ea.partyIds[1], side = "near", slot = 1 },
				{ userId = eb.partyIds[1], side = "far", slot = 1 },
			},
			gap = bestGap,
		})
	end
end

local function pick2v2(
	entries: { Entry },
	now: number,
	usedEntry: { [number]: boolean },
	usedUser: { [number]: boolean },
	matches: { Match }
)
	local duos: { number } = {}
	local solos: { number } = {}
	for i, e in entries do
		if e.mode == "2v2" and validEntry(e) then
			if #e.partyIds == 2 then
				table.insert(duos, i)
			else
				table.insert(solos, i)
			end
		end
	end

	while true do
		local teams: { Team } = {}
		for _, i in duos do
			local e = entries[i]
			if entryAvailable(i, e, usedEntry, usedUser) then
				table.insert(teams, {
					indices = { i },
					userIds = { e.partyIds[1], e.partyIds[2] },
					rating = e.rating,
					earliest = e.since,
					spread = 0,
				})
			end
		end
		local availSolos: { number } = {}
		for _, i in solos do
			if entryAvailable(i, entries[i], usedEntry, usedUser) then
				table.insert(availSolos, i)
			end
		end
		for aPos = 1, #availSolos - 1 do
			local i = availSolos[aPos]
			local ea = entries[i]
			for bPos = aPos + 1, #availSolos do
				local j = availSolos[bPos]
				local eb = entries[j]
				if not sharesUser(ea, eb) then
					local spread = math.abs(ea.rating - eb.rating)
					local earliest = math.min(ea.since, eb.since)
					if spread <= Matchmaker.allowedGap(now - earliest) then
						table.insert(teams, {
							indices = { i, j },
							userIds = { ea.partyIds[1], eb.partyIds[1] },
							rating = (ea.rating + eb.rating) / 2,
							earliest = earliest,
							spread = spread,
						})
					end
				end
			end
		end

		local bestA: Team? = nil
		local bestB: Team? = nil
		local bestGap, bestSpread, bestEarliest = math.huge, math.huge, math.huge
		for aPos = 1, #teams - 1 do
			local ta = teams[aPos]
			for bPos = aPos + 1, #teams do
				local tb = teams[bPos]
				if teamsDisjoint(ta, tb) then
					local gap = math.abs(ta.rating - tb.rating)
					local earliest = math.min(ta.earliest, tb.earliest)
					if gap <= Matchmaker.allowedGap(now - earliest) then
						local spread = ta.spread + tb.spread
						if
							gap < bestGap
							or (gap == bestGap and spread < bestSpread)
							or (gap == bestGap and spread == bestSpread and earliest < bestEarliest)
						then
							bestA, bestB, bestGap, bestSpread, bestEarliest = ta, tb, gap, spread, earliest
						end
					end
				end
			end
		end
		if bestA == nil or bestB == nil then
			break
		end
		local ta, tb = bestA :: Team, bestB :: Team
		local entryIds: { string } = {}
		for _, idx in ta.indices do
			usedEntry[idx] = true
			table.insert(entryIds, entries[idx].id)
		end
		for _, idx in tb.indices do
			usedEntry[idx] = true
			table.insert(entryIds, entries[idx].id)
		end
		for _, uid in ta.userIds do
			usedUser[uid] = true
		end
		for _, uid in tb.userIds do
			usedUser[uid] = true
		end
		table.insert(matches, {
			mode = "2v2",
			entryIds = entryIds,
			seats = {
				{ userId = ta.userIds[1], side = "near", slot = 1 },
				{ userId = tb.userIds[1], side = "far", slot = 1 },
				{ userId = ta.userIds[2], side = "near", slot = 2 },
				{ userId = tb.userIds[2], side = "far", slot = 2 },
			},
			gap = bestGap,
		})
	end
end

function Matchmaker.pick(entries: { Entry }, now: number): PickResult
	local usedEntry: { [number]: boolean } = {}
	local usedUser: { [number]: boolean } = {}
	local matches: { Match } = {}

	pick1v1(entries, now, usedEntry, usedUser, matches)
	pick2v2(entries, now, usedEntry, usedUser, matches)

	local remaining: { Entry } = {}
	for i, e in entries do
		if not usedEntry[i] then
			table.insert(remaining, e)
		end
	end
	return { matches = matches, remaining = remaining }
end

return Matchmaker
