--!strict
-- The telegraph: a mark on the FLOOR under every column a live piece is falling down.
--
-- This is the fairness mechanism. The camera deliberately limits headroom, so you often cannot
-- see a piece until it is close; without the telegraph a death would be unreadable and feel
-- arbitrary. With it, every death is something you were shown and failed to act on, which is the
-- difference between "that was unfair" and "that was my fault".
--
-- ONE MARK PER COLUMN, DRAWN ON THE GROUND -- not one per cell at the height the piece will slot
-- into. Drawing the whole footprint at its resting height left most of the plates hanging in mid
-- air: a vertical I-piece drew four of them stacked up a wall, three of them marking nothing at
-- all. Now each column the piece covers gets a single plate, lying on whatever the surface of that
-- column actually is.
--
-- It is therefore NOT a promise about where the piece stops, and that is deliberate. A piece rests
-- at the height of the highest column it touches, so a T-piece spanning three columns puts marks
-- on three different surfaces and only one of them is what the piece will come to rest on. The
-- other two are still worth drawing: what somebody standing at the bottom of the well needs to
-- know is "something is coming down on top of me", and that is true of every column the piece
-- occupies whether or not the piece gets all the way down to them.
--
-- Purely presentational and client-side. It never decides anything.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Tags = require(Shared.Tags)
local Shapes = require(Shared.Arena.Shapes)

local G = Config.Grid
local TH = Config.Theme

local Ghost = {}

local function cellToWorld(x: number, y: number): Vector3
	return G.originOffset + Vector3.new(x * G.cellSize, y * G.cellSize, 0)
end

-- Highest settled row in each column, so a mark can be laid on the surface rather than buried in
-- the stack or floating above it. Rebuilt only when the stack actually changes.
local tops: { [number]: number } = {}

local function cellIndex(part: BasePart): (number, number)
	return math.floor((part.Position.X - G.originOffset.X) / G.cellSize + 0.5),
		math.floor((part.Position.Y - G.originOffset.Y) / G.cellSize + 0.5)
end

local function refreshTops()
	table.clear(tops)
	for _, cell in CollectionService:GetTagged(Tags.SettledCell) do
		if cell:IsA("BasePart") then
			local col, row = cellIndex(cell)
			if tops[col] == nil or row > tops[col] then
				tops[col] = row
			end
		end
	end
end

-- The first empty row in a column: 0 for an untouched column, so its mark lands on the well floor.
local function surfaceRow(column: number): number
	return (tops[column] or -1) + 1
end

local function surfaceY(column: number): number
	return G.originOffset.Y + surfaceRow(column) * G.cellSize - (G.cellSize / 2 - 0.2)
end

-- One flat marker per COLUMN the piece covers, laid on that column's surface.
local function buildGhost(piece: Model, folder: Folder): Model?
	local shape = piece:GetAttribute("ShapeId") :: string?
	local rotation = piece:GetAttribute("Rotation") :: number?
	local column = piece:GetAttribute("Column") :: number?
	if not (shape and rotation and column) then
		return nil
	end

	local model = Instance.new("Model")
	model.Name = "Ghost"
	local colour = TH.pieceColors[shape] or TH.ghostColor

	-- Collapse the footprint onto the ground: the lowest cell in each column is the one that
	-- would touch down, and it is the only one worth a mark.
	local lowest: { [number]: number } = {}
	for _, c in Shapes.footprint(shape, rotation).cells do
		local col = column + c.x
		if lowest[col] == nil or c.y < lowest[col] then
			lowest[col] = c.y
		end
	end

	for col in lowest do
		local p = Instance.new("Part")
		p.Name = "GhostCell"
		-- Flat plate rather than a cube: it must read as a mark ON the ground, not as another
		-- block you could stand on. Slightly inset so adjacent columns stay legible.
		p.Size = Vector3.new(G.cellSize - 0.5, 0.25, G.cellSize - 0.5)
		p.CFrame = CFrame.new(Vector3.new(cellToWorld(col, 0).X, surfaceY(col), G.planeZ))
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Material = Enum.Material.Neon
		p.Color = colour
		p.Transparency = TH.ghostTransparency
		-- Kept so the mark can be re-laid as the stack grows under the falling piece.
		p:SetAttribute("Column", col)
		p.Parent = model
		CollectionService:AddTag(p, Tags.GhostIndicator)
	end

	model.Parent = folder
	return model
end

function Ghost.start(): () -> ()
	local folder = Instance.new("Folder")
	folder.Name = "Ghosts"
	folder.Parent = workspace:FindFirstChild("Generated") or workspace

	local ghosts: { [Model]: Model } = {}
	local pulse = 0
	refreshTops()
	-- The stack only changes when a piece locks, so the surface map is rebuilt on that signal
	-- rather than being recomputed every frame for every mark.
	local settledAdded = CollectionService:GetInstanceAddedSignal(Tags.SettledCell):Connect(refreshTops)
	local settledGone = CollectionService:GetInstanceRemovedSignal(Tags.SettledCell):Connect(refreshTops)

	local function track(piece: Instance)
		if not piece:IsA("Model") then
			return
		end
		local g = buildGhost(piece, folder)
		if g then
			ghosts[piece] = g
		end
	end

	local function untrack(piece: Instance)
		if not piece:IsA("Model") then
			return
		end
		local g = ghosts[piece]
		if g then
			g:Destroy()
			ghosts[piece] = nil
		end
	end

	for _, piece in CollectionService:GetTagged(Tags.TetrisPiece) do
		track(piece)
	end
	local addedConn = CollectionService:GetInstanceAddedSignal(Tags.TetrisPiece):Connect(track)
	local removedConn = CollectionService:GetInstanceRemovedSignal(Tags.TetrisPiece):Connect(untrack)

	-- Urgency pulse: the closer a piece is to its landing row, the harder its ghost flashes.
	-- Distance alone is hard to judge in an orthographic side view, so the telegraph carries the
	-- timing as well as the position.
	local stepConn = RunService.PostSimulation:Connect(function(dt)
		pulse += dt
		for piece, g in ghosts do
			if not piece.Parent then
				untrack(piece)
				continue
			end
			local restingY = piece:GetAttribute("RestingY") :: number?
			local primary = piece.PrimaryPart
			if not (restingY and primary) then
				continue
			end
			local currentY = (primary.Position.Y - G.originOffset.Y) / G.cellSize
			local rows = math.max(currentY - restingY, 0)
			-- Fast flash inside three rows, lazy shimmer further out.
			local urgency = math.clamp(1 - rows / 6, 0, 1)
			local rate = 2 + urgency * 14
			local wave = (math.sin(pulse * rate) + 1) / 2
			local base = TH.ghostTransparency * (1 - urgency * 0.55)
			for _, cell in g:GetChildren() do
				if cell:IsA("BasePart") then
					cell.Transparency = math.clamp(base - wave * 0.18 * urgency, 0, 1)
					-- Keep the mark on the surface. A piece landing in a neighbouring column can
					-- raise the ground under this one while this piece is still falling, and a
					-- mark left at the old height would then be buried inside the new stack.
					local col = cell:GetAttribute("Column")
					if type(col) == "number" then
						local want = surfaceY(col)
						if math.abs(cell.Position.Y - want) > 0.01 then
							cell.CFrame = CFrame.new(Vector3.new(cell.Position.X, want, cell.Position.Z))
						end
					end
				end
			end
		end
	end)

	return function()
		addedConn:Disconnect()
		removedConn:Disconnect()
		settledAdded:Disconnect()
		settledGone:Disconnect()
		stepConn:Disconnect()
		folder:Destroy()
		table.clear(ghosts)
	end
end

return Ghost
