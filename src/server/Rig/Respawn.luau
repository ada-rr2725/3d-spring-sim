--!strict
-- What happens to a player AFTER they die: the spectate flag, lobby returns, and the respawn.
--
-- There was no respawn at all before this -- kill() flagged the body dead and left it lying there,
-- so the only way back to a living rider was to restart the whole playtest.
--
-- DEATH IS A CHOICE, NOT A SENTENCE. Dying offers two things and takes neither for you:
--
--   RETURN TO LOBBY  rebuilds you on a fresh pogo in the lobby, free to mess about. Spectating is
--                    still available afterwards -- taking your body back does not give up your
--                    view of the round.
--   SPECTATE         puts you straight into the spectator camera with NO body. You are rebuilt in
--                    the lobby only when you leave spectate.
--
-- And the two compose, which is the part that decides the shape of this module. If you take the
-- lobby first and then choose to spectate, you already HAVE a living body, so leaving spectate must
-- hand that same body back rather than building another -- your man simply stands where he was when
-- you looked away. So "leave spectate" cannot mean "respawn"; it means "respawn only if you have
-- nothing to go back to". That single rule is what makes every order of those two choices work.
--
-- Nothing here is driven by a timer. An automatic respawn would yank the camera off your own death
-- at the exact moment it is worth watching, and being crushed is the best thing this game has.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
local Tags = require(Shared.Tags)
local RiderService = require(script.Parent.RiderService)

local Respawn = {}

-- Does this player have a body that is alive right now?
local function hasLivingBody(player: Player): boolean
	local rider = RiderService.get(player)
	return rider ~= nil and rider.character:GetAttribute("Alive") == true
end

-- Rebuilds the player in the lobby. LoadCharacter fires CharacterRemoving then CharacterAdded,
-- which RiderService is already wired to, so the old pogo is torn down and a fresh rider is built
-- and mounted by the existing path.
function Respawn.toLobby(player: Player): boolean
	if player.Parent ~= Players then
		return false
	end
	local ok, err = pcall(function()
		player:LoadCharacter()
	end)
	if not ok then
		warn(string.format("Respawn.toLobby failed for %s: %s", player.Name, tostring(err)))
		return false
	end

	-- Put him on the lobby spawn. Roblox picks a SpawnLocation for us, but the arena has its own
	-- spawns tagged and we do not want a returning player appearing in the well.
	local spawn = CollectionService:GetTagged(Tags.LobbySpawn)[1]
	local character = player.Character
	if spawn and spawn:IsA("BasePart") and character then
		local rider = RiderService.get(player)
		local root = character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			local offset = (spawn.Position + Vector3.new(0, 5, 0)) - root.Position
			character:PivotTo(character:GetPivot() + offset)
			if rider and rider.pogo then
				rider.pogo.model:PivotTo(rider.pogo.model:GetPivot() + offset)
			end
		end
	end
	return true
end

function Respawn.start(): () -> ()
	local alive = true
	local connections: { RBXScriptConnection } = {}

	local function setSpectating(player: Player, value: boolean, mode: string?)
		player:SetAttribute("Spectating", value)
		player:SetAttribute("SpectateMode", if value then (mode or "follow") else "")
	end

	-- A death does NOT queue a respawn. It publishes that a choice is owed, and waits.
	RiderService.onDeath(function(rider, cause)
		local player = rider.player
		player:SetAttribute("AwaitingChoice", true)
		local _ = cause
	end)

	local function onPlayer(player: Player)
		setSpectating(player, false)
		player:SetAttribute("AwaitingChoice", false)
	end
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	table.insert(connections, Players.PlayerAdded:Connect(onPlayer))

	-- ---- Return to lobby ----------------------------------------------------------------------
	local allowLobby, forgetLobby = Net.rateLimiter(Net.RATE_LIMITS.ReturnToLobby)
	table.insert(connections, Net.returnToLobby().OnServerEvent:Connect(function(player)
		if not alive or not allowLobby(player) then
			return
		end
		-- Already alive and not spectating: nothing to do, and rebuilding would throw away a
		-- perfectly good rider mid-ride.
		if hasLivingBody(player) and player:GetAttribute("Spectating") ~= true then
			return
		end
		setSpectating(player, false)
		player:SetAttribute("AwaitingChoice", false)
		if not hasLivingBody(player) then
			Respawn.toLobby(player)
		end
	end))

	-- ---- Spectate -----------------------------------------------------------------------------
	local allowSpectate, forgetSpectate = Net.rateLimiter(Net.RATE_LIMITS.RequestSpectate)
	table.insert(connections, Net.spectate().OnServerEvent:Connect(function(player, mode)
		if not alive or not allowSpectate(player) then
			return
		end
		if not Net.isValidSpectateMode(mode) then
			return
		end

		if mode == "exit" then
			setSpectating(player, false)
			-- THE RULE THIS MODULE TURNS ON: rebuild only if there is nothing to go back to. A
			-- player who took the lobby first and then looked away still has his man standing
			-- where he left him, and gets him back rather than a new one.
			if not hasLivingBody(player) then
				player:SetAttribute("AwaitingChoice", false)
				Respawn.toLobby(player)
			end
			return
		end

		-- Entering or switching. Allowed while alive in the lobby too -- you can watch the round
		-- without dying for it, and your body just idles wherever you left it.
		setSpectating(player, true, mode :: string)
		player:SetAttribute("AwaitingChoice", false)
	end))

	local function forget(player: Player)
		forgetLobby(player)
		forgetSpectate(player)
	end
	table.insert(connections, Players.PlayerRemoving:Connect(forget))

	print("Respawn: death offers lobby or spectate, no timer")

	return function()
		alive = false
		for _, c in connections do
			c:Disconnect()
		end
		table.clear(connections)
	end
end

return Respawn
