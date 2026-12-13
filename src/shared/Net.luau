--!strict
-- Remote definitions and validation. Per CLAUDE.md the server never trusts a client amount:
-- every payload below is bounds-checked here before any system acts on it.
--
-- v1 deliberately has very few remotes. Movement is entirely local to the owning client (it owns
-- its own character assembly), so none of it crosses the wire.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(script.Parent.Config)

local Net = {}

-- Rate limits, in calls per second per player. Anything above is dropped, not queued.
Net.RATE_LIMITS = table.freeze({
	-- Raised with the segment count: a rider has thirteen breakable bones now rather than five
	-- limbs, and a single hard crush can legitimately report several of them in quick succession.
	-- Still a hard ceiling, and still per player.
	ReportLimbBreak = 20,
	RequestRemount = 2,
	-- Developer commands. Studio only -- see Net.devCommand -- but still rate-limited, because a
	-- limit that only exists in production is a limit nobody has ever tested.
	DevCommand = 8,
	RequestSpectate = 6,
	-- Returning to the lobby rebuilds a character, so it is the most expensive thing a client can
	-- ask for and gets the tightest limit.
	ReturnToLobby = 2,
})

local FOLDER_NAME = "Net"

-- DERIVED, not typed out again. This list used to be five limb names written by hand next to a
-- table of five limb names in Config, and the moment the body went from five limbs to thirteen
-- segments the two disagreed -- which fails safe, but fails: every genuine break report would have
-- been rejected as invalid and nothing would ever have come off.
local VALID_SEGMENTS: { [string]: boolean } = {}
for name in Config.Ragdoll.segments do
	VALID_SEGMENTS[name] = true
end
table.freeze(VALID_SEGMENTS)

-- follow/overview enter or switch spectating; exit leaves it.
--
-- `exit` is part of the same remote rather than its own, because leaving spectate and choosing a
-- spectate mode are the same decision seen from two sides, and splitting them would let a client
-- be in spectate according to one remote and out of it according to the other.
local VALID_SPECTATE = table.freeze({ follow = true, overview = true, exit = true })

local function container(): Folder
	if RunService:IsServer() then
		local existing = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
		if existing then
			return existing :: Folder
		end
		local folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = ReplicatedStorage
		return folder
	end
	return ReplicatedStorage:WaitForChild(FOLDER_NAME, 20) :: Folder
end

local function remote(name: string, className: string): Instance
	local parent = container()
	if RunService:IsServer() then
		local existing = parent:FindFirstChild(name)
		if existing then
			return existing
		end
		local created = Instance.new(className)
		created.Name = name
		created.Parent = parent
		return created
	end
	return parent:WaitForChild(name, 20)
end

-- Client -> server: "this joint of mine gave way". The client owns its own physics, so it is the
-- only party that can see the impact; the server still decides what it means.
function Net.limbBreak(): RemoteEvent
	return remote("ReportLimbBreak", "RemoteEvent") :: RemoteEvent
end

-- Client -> server: "put me back on a pogo" (lobby only).
function Net.remount(): RemoteEvent
	return remote("RequestRemount", "RemoteEvent") :: RemoteEvent
end

-- Client -> server: put me back in the lobby on a fresh pogo.
--
-- Separate from the spectate remote because it is a different decision with a different cost:
-- spectating is a camera, this rebuilds a body. Death offers both, and taking the lobby does not
-- stop you spectating afterwards.
function Net.returnToLobby(): RemoteEvent
	return remote("ReturnToLobby", "RemoteEvent") :: RemoteEvent
end

-- Client -> server: spectate target changed.
function Net.spectate(): RemoteEvent
	return remote("RequestSpectate", "RemoteEvent") :: RemoteEvent
end

-- Server -> all: an elimination happened, with its cause, for effects and the kill feed.
function Net.eliminated(): RemoteEvent
	return remote("Eliminated", "RemoteEvent") :: RemoteEvent
end

-- Server -> all: a limb actually came off, so every client can play the effect.
function Net.limbLost(): RemoteEvent
	return remote("LimbLost", "RemoteEvent") :: RemoteEvent
end

-- Client -> server: a testing command -- jump into the well, respawn, tear a limb off, crush me.
--
-- STUDIO ONLY, and enforced on the SERVER rather than by the client declining to send. A remote
-- that teleports a player, resurrects them or dismembers them on request is an exploit handed over
-- gift-wrapped if it is live in production, and "the client would never ask" is not a control --
-- anyone can fire a RemoteEvent. The handler refuses outright unless it is running in Studio.
function Net.devCommand(): RemoteEvent
	return remote("DevCommand", "RemoteEvent") :: RemoteEvent
end

-- Server -> all: somebody was crushed, with where and how hard.
--
-- Its own channel rather than a flag on `Eliminated` because a crush is the only death with a
-- POSITION and a FORCE worth sending: the effect has to burst at the point of impact and scale
-- with how square the hit was, and neither of those can be worked out from the body afterwards --
-- by the time a client sees the ragdoll, the pieces have already been thrown.
function Net.crushed(): RemoteEvent
	return remote("Crushed", "RemoteEvent") :: RemoteEvent
end

function Net.isValidLimb(value: unknown): boolean
	return type(value) == "string" and VALID_SEGMENTS[value] == true
end

-- The developer commands, and the only strings the server will act on.
local VALID_DEV_COMMANDS = table.freeze({
	well = true, lobby = true, respawn = true, maim = true, crush = true,
})

function Net.isValidDevCommand(value: unknown): boolean
	return type(value) == "string" and VALID_DEV_COMMANDS[value] == true
end

function Net.isValidSpectateMode(value: unknown): boolean
	return type(value) == "string" and VALID_SPECTATE[value] == true
end

-- Simple per-player token bucket. Returns a checker plus a cleanup for PlayerRemoving.
-- A TOKEN BUCKET, not a minimum gap between calls.
--
-- This was a minimum gap of 1/callsPerSecond, and that is a different and wrong rule. At twenty
-- calls a second it allowed one call every fifty milliseconds, so several reports in the SAME
-- FRAME lost all but the first -- measured: three legitimate limb breaks sent together, one
-- applied, two silently discarded. Harmless when a body had five limbs that each broke whole; a
-- real bug now that it has thirteen bones and a hard impact can genuinely break several at once.
--
-- A bucket keeps the sustained ceiling exactly where it was -- `callsPerSecond` on average, still
-- a hard cap, still per player, so the remote is still rate-limited as CLAUDE.md requires -- while
-- letting a burst through in one frame, which is what the events it guards actually look like.
function Net.rateLimiter(callsPerSecond: number)
	local rate = math.max(callsPerSecond, 0.001)
	-- Burst allowance. One second's worth, so a single violent frame can report everything it
	-- legitimately found and a flood still averages out to the cap.
	local capacity = math.max(rate, 1)
	local tokens: { [Instance]: number } = {}
	local stamp: { [Instance]: number } = {}

	local function allow(player: Instance): boolean
		local now = os.clock()
		local have = tokens[player]
		if have == nil then
			have = capacity
		else
			have = math.min(have + (now - (stamp[player] or now)) * rate, capacity)
		end
		stamp[player] = now
		if have < 1 then
			tokens[player] = have
			return false
		end
		tokens[player] = have - 1
		return true
	end

	local function forget(player: Instance)
		tokens[player] = nil
		stamp[player] = nil
	end

	return allow, forget
end

return Net
