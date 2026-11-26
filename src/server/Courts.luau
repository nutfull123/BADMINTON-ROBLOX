--!strict
-- Which session runs on which court, and which player is in which session. One session per court (a match or a
-- practice: both have the same methods), a player in at most one. Courts steps every session on Heartbeat, drops
-- players who left a session, and releases the court when its session is finished (the InUse attribute on the court
-- folder follows). Match.server routes MatchInput/MatchRequest through sessionOf; other systems (Career.server)
-- start a session and claim a free court.
local RunService = game:GetService("RunService")

local CourtView = require(script.Parent:WaitForChild("CourtView")) :: any

local sessions: { [number]: any } = {}
local byPlayer: { [Player]: any } = {}
local listeners: { (courtId: number, busy: boolean, session: any) -> () } = {}

local Courts = {}

local function notify(courtId: number, busy: boolean, session: any)
	for _, cb in listeners do
		local ok, err = (pcall :: any)(cb, courtId, busy, session)
		if not ok then
			warn(`Courts listener failed: {tostring(err)}`)
		end
	end
end

-- Called with (courtId, busy, session) whenever a court is claimed (busy) or released (not busy).
function Courts.onChanged(callback: (courtId: number, busy: boolean, session: any) -> ())
	table.insert(listeners, callback)
end

function Courts.handle(courtId: number): any
	return CourtView.handles[courtId]
end

function Courts.sessionAt(courtId: number): any
	return sessions[courtId]
end

function Courts.sessionOf(player: Player): any
	return byPlayer[player]
end

-- The lowest free court id, or nil when all four are busy.
function Courts.freeCourt(): number?
	for id = 1, #CourtView.handles do
		if sessions[id] == nil then
			return id
		end
	end
	return nil
end

-- Takes the court for `session`; `players` are routed to it (default: session.player). False when the court is busy
-- or a player is already in a session; nothing changes then.
function Courts.claim(courtId: number, session: any, players: { Player }?): boolean
	local who: { Player } = players or { session.player :: Player }
	if CourtView.handles[courtId] == nil or sessions[courtId] ~= nil then
		return false
	end
	for _, p in who do
		if byPlayer[p] ~= nil then
			return false
		end
	end
	sessions[courtId] = session
	for _, p in who do
		byPlayer[p] = session
	end
	CourtView.handles[courtId].folder:SetAttribute("InUse", true)
	notify(courtId, true, session)
	return true
end

function Courts.release(courtId: number)
	local s = sessions[courtId]
	if s == nil then
		return
	end
	sessions[courtId] = nil
	for p, theirs in byPlayer do
		if theirs == s then
			byPlayer[p] = nil
		end
	end
	CourtView.handles[courtId].folder:SetAttribute("InUse", false)
	notify(courtId, false, s)
end

for id in CourtView.handles do
	CourtView.handles[id].folder:SetAttribute("InUse", false)
end

RunService.Heartbeat:Connect(function(dt: number)
	for id, s in sessions do
		local stepOk, err = pcall(s.step, dt)
		if not stepOk then -- never leave the court locked by a bug: end the session, the players keep their coins
			warn("match step failed: " .. tostring(err))
			pcall(s.stop, "error")
		end
		for p, theirs in byPlayer do
			if theirs == s and (s.finished or not s.has(p)) then -- the session ended, or this player left it
				byPlayer[p] = nil
			end
		end
		if s.finished then
			Courts.release(id)
		end
	end
end)

return Courts
