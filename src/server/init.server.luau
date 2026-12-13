--!strict
-- Server entry point. Initialises modules in order and keeps their cleanup functions, per
-- CLAUDE.md. Nothing here holds gameplay logic of its own.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

print("Rojo sync active!")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local Scenery = require(script.World.Scenery)
local ArenaService = require(script.World.ArenaService)
local VerdictService = require(script.World.VerdictService)
local RiderService = require(script.Rig.RiderService)
local Respawn = require(script.Rig.Respawn)
local DevCommands = require(script.Rig.DevCommands)

-- Remotes must exist before any client waits on them.
Net.limbBreak()
Net.remount()
Net.spectate()
Net.eliminated()
Net.limbLost()
Net.crushed()
Net.devCommand()
Net.returnToLobby()

local segmentCount = 0
for _ in Config.Ragdoll.segments do
	segmentCount += 1
end

local cleanups: { () -> () } = {}

local sceneryCleanup, generated = Scenery.start()
table.insert(cleanups, sceneryCleanup)
table.insert(cleanups, ArenaService.start(generated))
table.insert(cleanups, VerdictService.start())
table.insert(cleanups, RiderService.start())
-- After RiderService: it registers the death hook that Respawn listens on.
table.insert(cleanups, Respawn.start())
table.insert(cleanups, DevCommands.start())

print(string.format(
	"Boot: %dx%d well @ %d studs/cell, corridor %d, %d tiers, cap %d, %d joints, %d segments",
	Config.Grid.columns, Config.Grid.rows, Config.Grid.cellSize, Config.Grid.corridorDepth,
	#Config.Difficulty.tiers, Config.Round.playerCap, #Config.Ragdoll.joints, segmentCount
))

game:BindToClose(function()
	for _, fn in cleanups do
		pcall(fn)
	end
end)
