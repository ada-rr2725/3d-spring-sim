--!strict
-- Procedural scenery. Geometry is generated from Config rather than hand-built, which is the
-- pipeline decision for this project; handcrafted set dressing would still belong in Studio.
--
-- Everything is built under a single container so a rebuild is one Destroy, and nothing the user
-- places in Workspace is ever touched except the two stock template objects, by exact name.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Tags = require(Shared.Tags)

local G = Config.Grid
local TH = Config.Theme

local Scenery = {}

local CONTAINER_NAME = "Generated"

local function container(): Folder
	local existing = workspace:FindFirstChild(CONTAINER_NAME)
	if existing then
		existing:Destroy()
	end
	local f = Instance.new("Folder")
	f.Name = CONTAINER_NAME
	f.Parent = workspace
	return f
end

local function slab(name: string, size: Vector3, cf: CFrame, look: { color: Color3, material: Enum.Material }, parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Anchored = true
	p.Color = look.color
	p.Material = look.material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- Invisible front/back walls. This is the 2.5D corridor: ragdolls can twist within it and read as
-- alive, but play stays in the XY plane.
function Scenery.buildCorridor(parent: Instance, centre: Vector3, length: number, height: number)
	local half = G.corridorDepth / 2
	for _, sign in { -1, 1 } do
		local wall = Instance.new("Part")
		wall.Name = "CorridorWall"
		wall.Size = Vector3.new(length, height, 1)
		wall.CFrame = CFrame.new(centre + Vector3.new(0, height / 2, sign * (half + 0.5)))
		wall.Anchored = true
		wall.CanCollide = true
		wall.Transparency = 1
		wall.Parent = parent
		CollectionService:AddTag(wall, Tags.CorridorWall)
	end
end

function Scenery.buildLighting()
	Lighting.Ambient = TH.lighting.ambient
	Lighting.OutdoorAmbient = TH.lighting.outdoorAmbient
	Lighting.Brightness = TH.lighting.brightness
	Lighting.ClockTime = TH.lighting.clockTime
	Lighting.FogColor = TH.lighting.fogColor
	Lighting.FogEnd = TH.lighting.fogEnd
	Lighting.ExposureCompensation = TH.lighting.exposure
	Lighting.GlobalShadows = true

	if not Lighting:FindFirstChildOfClass("Atmosphere") then
		local atmos = Instance.new("Atmosphere")
		atmos.Density = 0.18
		atmos.Haze = 0.55
		atmos.Color = Color3.fromRGB(190, 196, 210)
		atmos.Decay = Color3.fromRGB(70, 76, 92)
		atmos.Parent = Lighting
	end
end

-- The lobby doubles as the practice range: you are on the pogo here with no stakes, which is the
-- only place the movement can be learned. Bumps and a ramp give something to actually practise on.
function Scenery.buildLobby(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Lobby"
	folder.Parent = parent

	local origin = G.lobbyOrigin
	local width = G.lobbyWidth

	slab("LobbyFloor", Vector3.new(width, 2, G.corridorDepth + 2),
		CFrame.new(origin - Vector3.new(0, 1, 0)), TH.lobbyFloor, folder)

	slab("LobbyBack", Vector3.new(width, 26, 1),
		CFrame.new(origin + Vector3.new(0, 12, -(G.corridorDepth / 2 + 1))), TH.wellShell, folder)

	-- Trim strip so the floor plane reads clearly against the back wall.
	slab("LobbyTrim", Vector3.new(width, 0.25, 0.3),
		CFrame.new(origin + Vector3.new(0, 0.1, -(G.corridorDepth / 2 + 0.4))), TH.lobbyAccent, folder)

	-- End walls, so a bad bounce does not launch you off the edge forever.
	for _, sign in { -1, 1 } do
		slab("LobbyEnd", Vector3.new(2, 26, G.corridorDepth + 2),
			CFrame.new(origin + Vector3.new(sign * width / 2, 12, 0)), TH.wellShell, folder)
	end

	-- Practice terrain: a short staircase, a ramp, and a gap to clear.
	for i = 1, 3 do
		slab("Step" .. i, Vector3.new(7, 1.6 * i, G.corridorDepth),
			CFrame.new(origin + Vector3.new(-38 + i * 7, (1.6 * i) / 2, 0)), TH.wellShell, folder)
	end
	slab("Ramp", Vector3.new(18, 1.2, G.corridorDepth),
		CFrame.new(origin + Vector3.new(26, 2.6, 0)) * CFrame.Angles(0, 0, math.rad(-14)),
		TH.wellShell, folder)
	slab("Plinth", Vector3.new(10, 5, G.corridorDepth),
		CFrame.new(origin + Vector3.new(50, 2.5, 0)), TH.wellShell, folder)
	slab("PlinthLip", Vector3.new(10, 0.3, G.corridorDepth),
		CFrame.new(origin + Vector3.new(50, 5.1, 0)), TH.lobbyAccent, folder)

	Scenery.buildCorridor(folder, origin, width, 30)

	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "LobbySpawn"
	spawn.Size = Vector3.new(8, 1, 4)
	spawn.CFrame = CFrame.new(origin + Vector3.new(0, 0.5, 0))
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Enabled = true
	spawn.Transparency = 1
	spawn.CanCollide = false
	spawn.Parent = folder
	CollectionService:AddTag(spawn, Tags.LobbySpawn)

	return folder
end

-- Removes only Studio's two stock template objects, matched by exact name, so the generated
-- world is not sharing space with a default baseplate. Nothing else in Workspace is touched.
function Scenery.clearTemplate()
	for _, name in { "Baseplate", "SpawnLocation" } do
		local inst = workspace:FindFirstChild(name)
		-- Direct children of Workspace only, so nothing inside the generated world is matched.
		if inst and (inst:IsA("BasePart") or inst:IsA("SpawnLocation")) then
			inst:Destroy()
		end
	end
end

-- Returns its cleanup and the generated container, so the arena builds into the same root and a
-- single Destroy still tears the whole world down.
function Scenery.start(): (() -> (), Folder)
	Scenery.clearTemplate()
	Scenery.buildLighting()
	local root = container()
	Scenery.buildLobby(root)

	return function()
		local existing = workspace:FindFirstChild(CONTAINER_NAME)
		if existing then
			existing:Destroy()
		end
	end, root
end

return Scenery
