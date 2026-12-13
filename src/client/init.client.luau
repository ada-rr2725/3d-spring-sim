--!strict
-- Client entry point. Initialises modules in order and keeps their cleanup functions, per
-- CLAUDE.md. No gameplay logic lives here.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

print("Hello world, from client!")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Fn = require(Shared.Damage.Functionality)

local segmentCount = 0
for _ in Config.Ragdoll.segments do
	segmentCount += 1
end

local Actions = require(script.Input.Actions)
local PogoController = require(script.Pogo.PogoController)
local LimbMonitor = require(script.Pogo.LimbMonitor)
local PoseDriver = require(script.Pogo.PoseDriver)
local PogoAudio = require(script.Pogo.PogoAudio)
local PlayCamera = require(script.Camera.PlayCamera)
local Ghost = require(script.Arena.Ghost)
local DamageFX = require(script.Effects.DamageFX)
local DevOverlay = require(script.Dev.DevOverlay)
local Spectate = require(script.UI.Spectate)

local cleanups: { () -> () } = {}

local actions, actionsCleanup = Actions.start()
table.insert(cleanups, actionsCleanup)

local camera, cameraCleanup = PlayCamera.start()
table.insert(cleanups, cameraCleanup)
-- Spectating drives the camera through PlayCamera's api rather than owning a camera of its own,
-- so watching somebody else frames them exactly the way riding frames you.
table.insert(cleanups, Spectate.start(camera))

table.insert(cleanups, PoseDriver.start(actions))
table.insert(cleanups, PogoController.start(actions))
table.insert(cleanups, LimbMonitor.start())
table.insert(cleanups, PogoAudio.start())
table.insert(cleanups, Ghost.start())
table.insert(cleanups, DamageFX.start())
-- Does nothing outside Studio.
table.insert(cleanups, DevOverlay.start())

-- Reports the damage model, since that is what this build turns on: how many bones can be lost
-- individually, and what a body at zero functionality can still manage.
local wrecked = Fn.scale(0)
print(string.format(
	"Client boot: ortho %d, headroom %d cells, cell %.1f studs (jump clears %.1f cells), " ..
		"%d segments, at 0%%: roll %.2fx charge %.2fx pump %.2fx",
	Config.Camera.playOrthoSize, Config.Camera.headroomCells, Config.Grid.cellSize,
	-- 13.25 studs is the MEASURED ground clearance of the lowest point of rider plus stick on a
	-- full charge at pumpSpeed 50. Do not use the torso's rise here: that overstates what he can
	-- actually get over by about two studs, because his body stretches away from the pad as the
	-- spring releases. Re-measure this if pumpSpeed changes.
	13.25 / Config.Grid.cellSize,
	segmentCount, wrecked.rollSpeed, wrecked.chargeTime, wrecked.pump
))
