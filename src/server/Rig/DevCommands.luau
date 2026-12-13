--!strict
-- Testing commands: jump into the well, respawn, tear a limb off, get crushed.
--
-- These exist because the interesting half of this game is currently almost impossible to look at.
-- Crushing, limbs coming apart and dying all happen in the well, and there is no round loop yet to
-- put anybody there -- every crush verified so far had to be staged by placing a rider in the well
-- by hand through a console. This turns that into a keypress.
--
-- STUDIO ONLY, REFUSED ON THE SERVER. The gate is here and not in the overlay that sends the
-- commands, because a client declining to ask is not a control: anyone can fire a RemoteEvent at
-- will. A live remote that teleports a player, resurrects them or dismembers them on demand is a
-- gift to anyone who finds it, so the handler simply does not function outside Studio. The rate
-- limit stays on as well -- a limit that only exists in production is a limit nobody has tested.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Tags = require(Shared.Tags)
local RiderService = require(script.Parent.RiderService)
local CrushReaction = require(script.Parent.CrushReaction)

local G = Config.Grid
local R = Config.Ragdoll

local DevCommands = {}

-- The highest settled cell in a column, or -1 for an empty column.
local function stackTop(column: number): number
	local top = -1
	for _, cell in CollectionService:GetTagged(Tags.SettledCell) do
		if cell:IsA("BasePart") then
			local c = math.floor((cell.Position.X - G.originOffset.X) / G.cellSize + 0.5)
			if c == column then
				top = math.max(top, math.floor((cell.Position.Y - G.originOffset.Y) / G.cellSize + 0.5))
			end
		end
	end
	return top
end

-- Drops the rider into the well, standing on top of whatever has already piled up.
--
-- Picks the LOWEST column, which is both the fairest place to land and the one most likely to be
-- filled next -- so the wait for something to land on you is short, which is the entire point.
local function toWell(rider: any)
	local bestCol, bestTop = math.floor(G.columns / 2), math.huge
	for col = 0, G.columns - 1 do
		local top = stackTop(col)
		if top < bestTop then
			bestCol, bestTop = col, top
		end
	end
	local target = Vector3.new(
		G.originOffset.X + bestCol * G.cellSize,
		G.originOffset.Y + (bestTop + 1) * G.cellSize + 3,
		0
	)
	local character = rider.character
	local offset = target - character.HumanoidRootPart.Position
	character:PivotTo(character:GetPivot() + offset)
	if rider.pogo then
		rider.pogo.model:PivotTo(rider.pogo.model:GetPivot() + offset)
	end
end

local function toLobby(rider: any)
	local spawn = CollectionService:GetTagged(Tags.LobbySpawn)[1]
	if not (spawn and spawn:IsA("BasePart")) then
		return
	end
	local character = rider.character
	local target = spawn.Position + Vector3.new(0, 5, 0)
	local offset = target - character.HumanoidRootPart.Position
	character:PivotTo(character:GetPivot() + offset)
	if rider.pogo then
		rider.pogo.model:PivotTo(rider.pogo.model:GetPivot() + offset)
	end
end

-- Tears off one bone that is still attached, working inward, so repeated presses dismantle him
-- piece by piece instead of taking a whole arm on the first go.
local ORDER = {
	"LeftHand", "RightHand", "LeftFoot", "RightFoot",
	"LeftLowerArm", "RightLowerArm", "LeftLowerLeg", "RightLowerLeg",
	"LeftUpperArm", "RightUpperArm", "LeftUpperLeg", "RightUpperLeg",
	"Head",
}

local function maim(rider: any)
	for _, segment in ORDER do
		if rider.limbState[segment] == "intact" then
			RiderService.breakLimb(rider, segment)
			return
		end
	end
end

function DevCommands.start(): () -> ()
	-- Not Studio: the remote exists so clients never error waiting on it, and does nothing.
	if not RunService:IsStudio() then
		return function() end
	end

	local connections: { RBXScriptConnection } = {}
	local allow, forget = Net.rateLimiter(Net.RATE_LIMITS.DevCommand)

	table.insert(connections, Net.devCommand().OnServerEvent:Connect(function(player, command)
		if not allow(player) then
			return
		end
		if not Net.isValidDevCommand(command) then
			return
		end

		-- respawn is the one command that has to work on a CORPSE; the rest need a live rider.
		if command == "respawn" then
			pcall(function()
				player:LoadCharacter()
			end)
			return
		end

		local rider = RiderService.get(player)
		if not rider or rider.character:GetAttribute("Alive") == false then
			return
		end

		if command == "well" then
			toWell(rider)
		elseif command == "lobby" then
			toLobby(rider)
		elseif command == "maim" then
			maim(rider)
		elseif command == "crush" then
			-- The real reaction, exactly as a settling piece would trigger it, so what you see
			-- here is what the well does rather than a demo of it.
			local at = rider.character.HumanoidRootPart.Position
			RiderService.kill(rider, "crushed")
			CrushReaction.apply(rider, at, 1, RiderService.detachLimb)
		end
	end))

	table.insert(connections, Players.PlayerRemoving:Connect(forget))
	print(string.format(
		"DevCommands: Studio only, active. %d segments dismantlable, crush scatter %d studs/s",
		#ORDER, R.crushScatterSpeed
	))

	return function()
		for _, c in connections do
			c:Disconnect()
		end
		table.clear(connections)
	end
end

return DevCommands
