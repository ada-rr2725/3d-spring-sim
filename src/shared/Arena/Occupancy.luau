--!strict
-- The occupancy grid: which cells of the well are filled.
--
-- This is the authority on where a piece lands, and later on who gets crushed and who suffocates.
-- It is deliberately plain data with pure functions over it -- no instances, no side effects --
-- so the server can own it, a client can keep a copy for telegraphs, and both get the same answer.
--
-- Coordinates are integer cells: x in [0, columns), y in [0, rows), y growing UPWARD so y = 0 is
-- the floor of the well. Keep every index in this module integral; a fractional index would read
-- as empty and silently drop a piece through the stack.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shapes = require(ReplicatedStorage.Shared.Arena.Shapes)

export type Grid = {
	columns: number,
	rows: number,
	-- Flat array, index = y * columns + x + 1. Flat beats nested tables here: one allocation,
	-- and the flood fill in suffocation walks it far more cheaply.
	filled: { boolean },
}

local Occupancy = {}

local function indexOf(grid: Grid, x: number, y: number): number
	return y * grid.columns + x + 1
end

function Occupancy.new(columns: number, rows: number): Grid
	local filled = table.create(columns * rows, false)
	return { columns = columns, rows = rows, filled = filled }
end

function Occupancy.inBounds(grid: Grid, x: number, y: number): boolean
	return x >= 0 and x < grid.columns and y >= 0 and y < grid.rows
end

function Occupancy.isFilled(grid: Grid, x: number, y: number): boolean
	if not Occupancy.inBounds(grid, x, y) then
		return false
	end
	return grid.filled[indexOf(grid, x, y)] == true
end

function Occupancy.setFilled(grid: Grid, x: number, y: number, value: boolean)
	if Occupancy.inBounds(grid, x, y) then
		grid.filled[indexOf(grid, x, y)] = value
	end
end

function Occupancy.clear(grid: Grid)
	table.clear(grid.filled)
	for i = 1, grid.columns * grid.rows do
		grid.filled[i] = false
	end
end

-- Would this footprint overlap the stack, or leave the well sideways or through the floor?
-- Above the top of the well is NOT a collision: pieces spawn above the rim and descend in.
function Occupancy.collides(grid: Grid, shape: string, rotation: number, originX: number, originY: number): boolean
	for _, c in Shapes.footprint(shape, rotation).cells do
		local x, y = originX + c.x, originY + c.y
		if x < 0 or x >= grid.columns or y < 0 then
			return true
		end
		if y < grid.rows and Occupancy.isFilled(grid, x, y) then
			return true
		end
	end
	return false
end

-- The y the piece comes to rest at if dropped from `fromY` down this column.
--
-- Walks down one row at a time rather than solving per-column heights, because a piece with an
-- overhang (J, L, S, Z rotated) can tuck UNDER an existing ledge, and a per-column height map
-- would float it on top of the ledge instead. Slower, correct.
function Occupancy.restingY(grid: Grid, shape: string, rotation: number, originX: number, fromY: number): number
	local y = math.max(math.floor(fromY), 0)
	-- If it is already overlapping, do not search downward -- report where it is.
	if Occupancy.collides(grid, shape, rotation, originX, y) then
		return y
	end
	while y > 0 and not Occupancy.collides(grid, shape, rotation, originX, y - 1) do
		y -= 1
	end
	return y
end

-- Write a piece into the stack. Returns the cells actually filled, so the caller can build the
-- matching parts without recomputing the footprint.
function Occupancy.settle(grid: Grid, shape: string, rotation: number, originX: number, originY: number): { { x: number, y: number } }
	local written = {}
	for _, c in Shapes.footprint(shape, rotation).cells do
		local x, y = originX + c.x, originY + c.y
		if Occupancy.inBounds(grid, x, y) then
			Occupancy.setFilled(grid, x, y, true)
			table.insert(written, { x = x, y = y })
		end
	end
	return written
end

-- The highest filled row, or -1 for an empty well. Used to tell when the stack has reached the
-- rim and the round has to end.
function Occupancy.stackHeight(grid: Grid): number
	for y = grid.rows - 1, 0, -1 do
		for x = 0, grid.columns - 1 do
			if Occupancy.isFilled(grid, x, y) then
				return y
			end
		end
	end
	return -1
end

-- Every empty cell that CANNOT reach the top of the well through other empty cells.
--
-- This is the suffocation test (slice 3): a rider sitting in one of these is sealed in. Flood
-- fills inward from the open top and returns the complement, which is cheaper and far less
-- fiddly than trying to detect enclosed pockets directly.
function Occupancy.sealedCells(grid: Grid): { [number]: boolean }
	local reachable: { [number]: boolean } = {}
	local stack: { number } = {}

	-- Seed from every empty cell on the top row: that is open sky.
	local top = grid.rows - 1
	for x = 0, grid.columns - 1 do
		if not Occupancy.isFilled(grid, x, top) then
			local i = indexOf(grid, x, top)
			reachable[i] = true
			table.insert(stack, i)
		end
	end

	while #stack > 0 do
		local i = table.remove(stack) :: number
		local zero = i - 1
		local y = zero // grid.columns
		local x = zero % grid.columns
		-- Four-connected: a diagonal gap is not an escape route you could ragdoll through.
		local neighbours = { { x - 1, y }, { x + 1, y }, { x, y - 1 }, { x, y + 1 } }
		for _, n in neighbours do
			local nx, ny = n[1], n[2]
			if Occupancy.inBounds(grid, nx, ny) and not Occupancy.isFilled(grid, nx, ny) then
				local ni = indexOf(grid, nx, ny)
				if not reachable[ni] then
					reachable[ni] = true
					table.insert(stack, ni)
				end
			end
		end
	end

	local sealed: { [number]: boolean } = {}
	for y = 0, grid.rows - 1 do
		for x = 0, grid.columns - 1 do
			local i = indexOf(grid, x, y)
			if not grid.filled[i] and not reachable[i] then
				sealed[i] = true
			end
		end
	end
	return sealed
end

-- Cell index for callers that hold onto sealedCells() results.
function Occupancy.cellIndex(grid: Grid, x: number, y: number): number
	return indexOf(grid, x, y)
end

return Occupancy
