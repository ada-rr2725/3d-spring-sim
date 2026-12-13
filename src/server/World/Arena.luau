--!strict
-- The well: a generated service shaft the pieces drop into.
--
-- Geometry comes from Config.Grid so the playfield and the collision shell can never disagree --
-- a wall drawn a stud off from where the grid thinks it is would make a column unplayable in a way
-- that looks like a physics bug. Cell (x, y) centres on
--   originOffset + (x * cellSize, y * cellSize, 0)
-- with y growing upward, so cell (0, 0) is the bottom-left and its floor sits at y = 0.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Tags = require(Shared.Tags)

local G = Config.Grid
local TH = Config.Theme

local Arena = {}

local WALL_THICKNESS = 4

-- World centre of a grid cell.
function Arena.cellToWorld(x: number, y: number): Vector3
	return G.originOffset + Vector3.new(x * G.cellSize, y * G.cellSize, 0)
end

-- The well's inner extents in world space, which every wall is placed against.
function Arena.bounds(): (number, number, number, number)
	local half = G.cellSize / 2
	local left = G.originOffset.X - half
	local right = G.originOffset.X + (G.columns - 1) * G.cellSize + half
	local floor = G.originOffset.Y - half
	local top = G.originOffset.Y + (G.rows - 1) * G.cellSize + half
	return left, right, floor, top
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

-- A single tetromino cell. Used for both falling pieces and settled stack, which keeps them
-- visually identical in shape and lets the settled look be a pure colour change.
function Arena.cellPart(shape: string, settled: boolean): Part
	local p = Instance.new("Part")
	p.Name = settled and "SettledCell" or "PieceCell"
	-- A hair under cellSize so neighbouring cells read as separate blocks rather than one slab,
	-- and so two pieces settling side by side never interpenetrate.
	p.Size = Vector3.new(G.cellSize - 0.12, G.cellSize - 0.12, G.cellSize - 0.12)
	p.Anchored = true
	p.CanCollide = true
	p.Material = TH.pieceMaterial
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth

	local base = TH.pieceColors[shape] or Color3.fromRGB(200, 200, 200)
	if settled then
		-- Settled blocks go inert so the live threat stays the brightest thing on screen.
		p.Color = base:Lerp(Color3.fromRGB(18, 20, 26), TH.settledDarken)
		CollectionService:AddTag(p, Tags.SettledCell)
	else
		p.Color = base
		CollectionService:AddTag(p, Tags.PieceCell)
	end
	return p
end

-- Build the shell. Returns the well root, tagged so clients find it without a path lookup.
function Arena.build(parent: Instance): Model
	local left, right, floor, top = Arena.bounds()
	local width = right - left
	local height = top - floor
	local midX = (left + right) / 2
	local midY = (floor + top) / 2
	local depth = G.corridorDepth + 2

	local well = Instance.new("Model")
	well.Name = "Well"
	-- StreamingEnabled is on, so by default a client only receives parts near its own character.
	-- That silently breaks two things that are not optional: the dead-player overview of the whole
	-- shaft, and the landing telegraph for anyone who is not already standing in the well. Measured
	-- from the lobby, the client had the Well model but ZERO of its parts. Persistent keeps the
	-- shaft and its stack replicated to everyone regardless of where they are.
	well.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	well.Parent = parent

	slab("WellFloor", Vector3.new(width + WALL_THICKNESS * 2, WALL_THICKNESS, depth),
		CFrame.new(midX, floor - WALL_THICKNESS / 2, 0), TH.wellFloor, well)

	for _, side in { { -1, "WellWallLeft" }, { 1, "WellWallRight" } } do
		local sign = side[1] :: number
		local wall = slab(side[2] :: string, Vector3.new(WALL_THICKNESS, height, depth),
			CFrame.new(midX + sign * (width / 2 + WALL_THICKNESS / 2), midY, 0), TH.wellShell, well)
		CollectionService:AddTag(wall, Tags.WellWall)

		-- Hazard rim cap, so the top of the well reads as the danger line from across the shaft.
		slab("WellRim", Vector3.new(WALL_THICKNESS, 1.2, depth),
			CFrame.new(midX + sign * (width / 2 + WALL_THICKNESS / 2), top + 0.6, 0), TH.wellRim, well)
	end

	-- Back plate, so the shaft reads as enclosed rather than floating in skybox.
	slab("WellBack", Vector3.new(width + WALL_THICKNESS * 2, height + 8, 1),
		CFrame.new(midX, midY, -(G.corridorDepth / 2 + 1)), TH.wellShell, well)

	-- Column ticks up the back wall: a quiet readability aid for judging which column a piece
	-- is going to land in, which is the single hardest read in the game.
	for x = 0, G.columns - 1 do
		slab("ColumnTick", Vector3.new(0.18, height, 0.2),
			CFrame.new(Arena.cellToWorld(x, 0).X - G.cellSize / 2, midY, -(G.corridorDepth / 2 + 0.4)),
			TH.lobbyFloor, well)
	end

	-- The 2.5D corridor. Front wall is invisible; it keeps play in the XY plane while letting
	-- ragdolls twist inside the depth and read as alive.
	for _, sign in { -1, 1 } do
		local wall = Instance.new("Part")
		wall.Name = "CorridorWall"
		wall.Size = Vector3.new(width + WALL_THICKNESS * 2, height + 40, 1)
		wall.CFrame = CFrame.new(midX, midY + 20, sign * (G.corridorDepth / 2 + 0.5))
		wall.Anchored = true
		wall.CanCollide = true
		wall.Transparency = 1
		wall.Parent = well
		CollectionService:AddTag(wall, Tags.CorridorWall)
	end

	well:SetAttribute("Columns", G.columns)
	well:SetAttribute("Rows", G.rows)
	well:SetAttribute("CellSize", G.cellSize)
	well:SetAttribute("CorridorDepth", G.corridorDepth)
	CollectionService:AddTag(well, Tags.ArenaWell)

	-- Spawn points spread across the floor so a round does not start with twelve riders stacked
	-- on one cell fighting each other's collision.
	for x = 0, G.columns - 1 do
		local marker = Instance.new("Part")
		marker.Name = "ArenaSpawn"
		marker.Size = Vector3.new(2, 1, 2)
		marker.CFrame = CFrame.new(Arena.cellToWorld(x, 0) + Vector3.new(0, 1, 0))
		marker.Anchored = true
		marker.CanCollide = false
		marker.Transparency = 1
		marker:SetAttribute("Column", x)
		marker.Parent = well
		CollectionService:AddTag(marker, Tags.ArenaSpawn)
	end

	-- Catch volume well below the floor: a ragdoll flung out of the well is reset rather than
	-- left falling forever.
	local catch = Instance.new("Part")
	catch.Name = "OutOfBounds"
	catch.Size = Vector3.new(width * 6, 4, 400)
	catch.CFrame = CFrame.new(midX, floor - 120, 0)
	catch.Anchored = true
	catch.CanCollide = false
	catch.Transparency = 1
	catch.Parent = well
	CollectionService:AddTag(catch, Tags.OutOfBounds)

	return well
end

return Arena
