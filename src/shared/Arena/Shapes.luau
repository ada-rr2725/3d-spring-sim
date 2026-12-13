--!strict
-- Tetromino geometry. Pure integer maths on the cell tables in Config.Pieces, so the server and
-- every client derive byte-identical shapes with nothing on the wire.
--
-- Cells are {x, y} offsets with y growing UPWARD, matching the grid and the world. Rotations are
-- derived here rather than stored so Config.Pieces stays a readable list of seven shapes.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)

export type Cell = { x: number, y: number }
export type Footprint = {
	cells: { Cell },
	width: number,
	height: number,
}

local Shapes = {}

-- Rotation is expensive relative to how often it is asked for and never changes, so every
-- (shape, rotation) footprint is built once on first use and reused after.
local cache: { [string]: Footprint } = {}

-- Rotate 90 degrees counter-clockwise about the origin: (x, y) -> (-y, x). Integer in, integer
-- out, which is what keeps this identical on every machine.
local function rotateOnce(cells: { Cell }): { Cell }
	local out = table.create(#cells)
	for i, c in cells do
		out[i] = { x = -c.y, y = c.x }
	end
	return out
end

-- Shift a rotated shape back so its lowest cell sits at x = 0, y = 0. Without this, rotation
-- would drift the piece sideways and a column index would stop meaning the same thing.
local function normalise(cells: { Cell }): Footprint
	local minX, minY = math.huge, math.huge
	local maxX, maxY = -math.huge, -math.huge
	for _, c in cells do
		minX = math.min(minX, c.x)
		minY = math.min(minY, c.y)
		maxX = math.max(maxX, c.x)
		maxY = math.max(maxY, c.y)
	end
	local out = table.create(#cells)
	for i, c in cells do
		out[i] = { x = c.x - minX, y = c.y - minY }
	end
	return {
		cells = out,
		width = (maxX - minX) + 1,
		height = (maxY - minY) + 1,
	}
end

-- How many distinct rotation states a shape has (O has 1, I/S/Z have 2, the rest 4). Callers use
-- this to keep a rotation index canonical instead of letting it wander.
function Shapes.rotationCount(shapeId: string): number
	local shape = Config.Pieces.shapes[shapeId]
	return shape and shape.rotations or 1
end

-- The footprint of a shape at a rotation, normalised to the bottom-left. `rotation` is taken
-- modulo the shape's rotation count, so callers may pass any integer.
function Shapes.footprint(shapeId: string, rotation: number): Footprint
	local shape = Config.Pieces.shapes[shapeId]
	if not shape then
		error(`Shapes.footprint: unknown shape "{shapeId}"`)
	end

	local steps = rotation % Shapes.rotationCount(shapeId)
	local key = `{shapeId}:{steps}`
	local hit = cache[key]
	if hit then
		return hit
	end

	local cells: { Cell } = table.create(#shape.cells)
	for i, pair in shape.cells do
		cells[i] = { x = pair[1], y = pair[2] }
	end
	for _ = 1, steps do
		cells = rotateOnce(cells)
	end

	local footprint = normalise(cells)
	table.freeze(footprint.cells)
	table.freeze(footprint)
	cache[key] = footprint
	return footprint
end

return Shapes
