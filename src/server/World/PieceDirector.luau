--!strict
-- Drives the falling pieces and owns the occupancy grid.
--
-- OWNERSHIP: the server is authoritative for the grid and for where a piece settles. The piece
-- SEQUENCE is not sent -- both sides derive it from (seed, index) via Arena.Sequence -- but each
-- live piece carries its landing row as an attribute rather than having clients recompute it.
-- That is a deliberate narrowing of the plan's "derive the grid on both sides": the sequence is
-- pure integer maths and safe to derive, whereas a client's grid copy can drift by a piece if it
-- joins late or drops a frame, and a drifted grid draws the telegraph in the WRONG PLACE -- which
-- is worse than useless, because players commit to a dodge based on it. One integer per live
-- piece is a trivial cost for removing that whole class of bug.
--
-- Pieces are Anchored and moved by CFrame: they are kinematic hazards, never simulated bodies.
-- A simulated block resolving overlap against a ragdoll ejects it unpredictably, which reads as
-- a physics glitch rather than a crush. (Confirmed in testing: dropping a rider into a landing
-- column launched it 970 studs into the air.)

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Tags = require(Shared.Tags)
local Occupancy = require(Shared.Arena.Occupancy)
local Sequence = require(Shared.Arena.Sequence)
local Shapes = require(Shared.Arena.Shapes)

local Arena = require(script.Parent.Arena)

local G = Config.Grid
local D = Config.Difficulty

export type LivePiece = {
	model: Model,
	shape: string,
	rotation: number,
	column: number,
	width: number,
	height: number,
	restingY: number,
	-- Fractional row, counted down from the spawn row.
	y: number,
}

export type Director = {
	grid: Occupancy.Grid,
	live: { LivePiece },
	index: number,
	seed: number,
	elapsed: number,
	sinceVolley: number,
	running: boolean,
	onSettle: ((piece: LivePiece, cells: { { x: number, y: number } }) -> ())?,
	onTopOut: (() -> ())?,
}

local PieceDirector = {}
PieceDirector.__index = PieceDirector

-- Pieces start above the rim so they descend into view rather than appearing mid-well.
local SPAWN_ROWS_ABOVE = 2

function PieceDirector.new(seed: number): Director
	return setmetatable({
		grid = Occupancy.new(G.columns, G.rows),
		live = {},
		index = 0,
		seed = seed,
		elapsed = 0,
		sinceVolley = math.huge, -- drop the first volley immediately
		running = false,
		onSettle = nil,
		onTopOut = nil,
	}, PieceDirector) :: any
end

-- The difficulty tier in force at `t` seconds. Tiers are sorted ascending, so the last one whose
-- threshold has passed wins.
function PieceDirector.tierAt(t: number)
	local tier = D.tiers[1]
	for _, candidate in D.tiers do
		if t >= candidate.atSeconds then
			tier = candidate
		end
	end
	return tier
end

local function horizontallyOverlaps(a: LivePiece, column: number, width: number): boolean
	return column <= a.column + a.width - 1 and a.column <= column + width - 1
end

-- Place a piece's parts at its current (fractional) row.
local function positionPiece(piece: LivePiece)
	for _, part in piece.model:GetChildren() do
		if part:IsA("BasePart") then
			local cx = part:GetAttribute("CellX") :: number
			local cy = part:GetAttribute("CellY") :: number
			part.CFrame = CFrame.new(
				Arena.cellToWorld(piece.column + cx, 0).X,
				G.originOffset.Y + (piece.y + cy) * G.cellSize,
				0
			)
		end
	end
end

-- Recompute where a piece will come to rest and republish it, so the telegraph follows changes
-- in the stack beneath it. Called after every settle: a piece already in the air must not keep
-- promising a landing row that another piece has since filled.
local function refreshResting(self: Director, piece: LivePiece)
	local resting = Occupancy.restingY(self.grid, piece.shape, piece.rotation, piece.column, math.floor(piece.y))
	if resting ~= piece.restingY then
		piece.restingY = resting
		piece.model:SetAttribute("RestingY", resting)
	end
end

local function buildPieceModel(piece: LivePiece): Model
	local model = Instance.new("Model")
	model.Name = "Piece_" .. piece.shape
	for _, c in Shapes.footprint(piece.shape, piece.rotation).cells do
		local part = Arena.cellPart(piece.shape, false)
		part.Name = `Cell_{c.x}_{c.y}`
		part:SetAttribute("CellX", c.x)
		part:SetAttribute("CellY", c.y)
		part.Parent = model
		if not model.PrimaryPart then
			model.PrimaryPart = part
		end
	end
	model:SetAttribute("ShapeId", piece.shape)
	model:SetAttribute("Rotation", piece.rotation)
	model:SetAttribute("Column", piece.column)
	-- The telegraph reads this. See the OWNERSHIP note at the top of the file.
	model:SetAttribute("RestingY", piece.restingY)
	CollectionService:AddTag(model, Tags.TetrisPiece)
	return model
end

function PieceDirector.spawn(self: Director, parent: Instance): LivePiece
	local spec = Sequence.pieceAt(self.seed, self.index)
	self.index += 1

	local footprint = Shapes.footprint(spec.shape, spec.rotation)
	local restingY = Occupancy.restingY(self.grid, spec.shape, spec.rotation, spec.column, G.rows - 1)

	-- Start above the rim, and above any live piece sharing these columns, so two pieces in the
	-- same column never pass through one another on the way down.
	local spawnY = G.rows - 1 + SPAWN_ROWS_ABOVE
	for _, other in self.live do
		if horizontallyOverlaps(other, spec.column, footprint.width) then
			spawnY = math.max(spawnY, other.y + other.height + 1)
		end
	end

	local piece: LivePiece = {
		model = nil :: any,
		shape = spec.shape,
		rotation = spec.rotation,
		column = spec.column,
		width = footprint.width,
		height = footprint.height,
		restingY = restingY,
		y = spawnY,
	}
	piece.model = buildPieceModel(piece)
	positionPiece(piece)
	piece.model.Parent = parent
	table.insert(self.live, piece)
	return piece
end

-- Convert a live piece into settled stack and fire the settle callback.
local function settle(self: Director, piece: LivePiece, parent: Instance)
	-- Final guard: resolve the landing row against the grid as it is RIGHT NOW. Without this,
	-- two pieces that were in the air together can both write into the same cells.
	refreshResting(self, piece)

	local cells = Occupancy.settle(self.grid, piece.shape, piece.rotation, piece.column, piece.restingY)
	for _, cell in cells do
		local part = Arena.cellPart(piece.shape, true)
		part.CFrame = CFrame.new(Arena.cellToWorld(cell.x, cell.y))
		part:SetAttribute("CellX", cell.x)
		part:SetAttribute("CellY", cell.y)
		part.Parent = parent
	end
	piece.model:Destroy()

	-- Everything still falling may now land higher than it promised.
	for _, other in self.live do
		refreshResting(self, other)
	end

	if self.onSettle then
		self.onSettle(piece, cells)
	end

	if Occupancy.stackHeight(self.grid) >= G.rows - 1 and self.onTopOut then
		self.onTopOut()
	end
end

function PieceDirector.step(self: Director, dt: number, pieceParent: Instance, settledParent: Instance)
	if not self.running then
		return
	end
	self.elapsed += dt
	self.sinceVolley += dt

	local tier = PieceDirector.tierAt(self.elapsed)

	for i = #self.live, 1, -1 do
		local piece = self.live[i]
		-- The list can be emptied UNDERNEATH this loop. Settling a piece can top the stack out,
		-- and ArenaService answers a top-out by calling PieceDirector.reset, which clears
		-- `self.live` -- so the next index read nil and the step crashed with "attempt to index nil
		-- with 'y'", killing the arena for the rest of the round. Once the arena has been reset
		-- there is nothing left in this frame's list worth stepping, so stop.
		if piece == nil then
			break
		end
		piece.y -= tier.fallRows * dt
		if piece.y <= piece.restingY then
			piece.y = piece.restingY
			positionPiece(piece)
			table.remove(self.live, i)
			settle(self, piece, settledParent)
		else
			positionPiece(piece)
		end
	end

	if self.sinceVolley >= tier.fallInterval then
		self.sinceVolley = 0
		for _ = 1, tier.piecesPerVolley do
			PieceDirector.spawn(self, pieceParent)
		end
	end
end

function PieceDirector.reset(self: Director, seed: number)
	for _, piece in self.live do
		piece.model:Destroy()
	end
	table.clear(self.live)
	Occupancy.clear(self.grid)
	self.index = 0
	self.seed = seed
	self.elapsed = 0
	self.sinceVolley = math.huge
end

return PieceDirector
