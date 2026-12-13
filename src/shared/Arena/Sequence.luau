--!strict
-- The piece sequence, derived from (seed, index) alone.
--
-- Nothing about which piece falls next is ever sent over the wire: the server and every client
-- call pieceAt() with the same seed and index and get the same answer. That keeps the sequence
-- free to replicate, lets a client draw a telegraph the instant a piece exists, and sidesteps
-- attribute limits entirely.
--
-- PRECISION: Luau numbers are doubles, so `a * b` for two 32-bit values silently loses low bits
-- once the product passes 2^53 -- and two machines can lose DIFFERENT bits. Every multiply here
-- goes through mul32, which splits the operand into 16-bit halves so each partial product stays
-- well inside the exact-integer range. Using a plain `*` here would desync the two sides rarely
-- and unreproducibly, which is the worst kind of bug to go looking for later.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)
local Shapes = require(ReplicatedStorage.Shared.Arena.Shapes)

export type Piece = {
	shape: string,
	rotation: number,
	column: number,
}

local Sequence = {}

local MASK = 0xffffffff

-- 32-bit multiply, exact. See the PRECISION note above for why this is not just `a * b`.
local function mul32(a: number, b: number): number
	local high = bit32.band(a, 0xffff0000) / 0x10000
	local low = bit32.band(a, 0xffff)
	-- high * b is at most 2^16 * 2^32 = 2^48, and low * b likewise: both exact in a double.
	-- bit32.lshift reduces its argument mod 2^32 first, which is exactly the truncation we want.
	return bit32.band(bit32.lshift(high * b, 16) + low * b, MASK)
end

-- Bob Jenkins / "lowbias32" style finaliser: good avalanche, pure integer, no engine RNG.
-- math.random is deliberately NOT used anywhere in this module -- it is per-machine state and
-- would make the sequence unreproducible.
local function hash32(x: number): number
	x = bit32.band(x, MASK)
	x = bit32.bxor(x, bit32.rshift(x, 16))
	x = mul32(x, 0x7feb352d)
	x = bit32.bxor(x, bit32.rshift(x, 15))
	x = mul32(x, 0x846ca68b)
	x = bit32.bxor(x, bit32.rshift(x, 16))
	return x
end

-- Independent random streams off one (seed, index) pair. `salt` separates the draws so the shape
-- roll cannot correlate with the column roll and quietly bias the level.
local function stream(seed: number, index: number, salt: number): number
	return hash32(bit32.bxor(hash32(bit32.bxor(mul32(index, 0x9e3779b1), seed)), mul32(salt, 0x85ebca6b)))
end

-- A roll in [0, range), unbiased enough for seven shapes and eighteen columns.
local function roll(seed: number, index: number, salt: number, range: number): number
	return stream(seed, index, salt) % range
end

-- Total shape weight, summed once. Config is frozen, so this can never go stale.
local totalWeight = 0
for _, id in Config.Pieces.order do
	totalWeight += Config.Pieces.shapes[id].weight
end

-- Which piece is the `index`-th of the round. Deterministic, side-effect free, safe to call from
-- anywhere on either side as often as you like.
function Sequence.pieceAt(seed: number, index: number): Piece
	-- Shape: weighted draw walked in Config.Pieces.order, which is a fixed list rather than a
	-- table iteration, because pairs() order is not guaranteed to match across machines.
	local pick = roll(seed, index, 1, totalWeight)
	local shape = Config.Pieces.order[#Config.Pieces.order]
	local running = 0
	for _, id in Config.Pieces.order do
		running += Config.Pieces.shapes[id].weight
		if pick < running then
			shape = id
			break
		end
	end

	local rotation = roll(seed, index, 2, Shapes.rotationCount(shape))

	-- Column is the piece's LEFT edge, clamped so the whole footprint stays inside the well.
	local width = Shapes.footprint(shape, rotation).width
	local span = math.max(Config.Grid.columns - width + 1, 1)
	local column = roll(seed, index, 3, span)

	return { shape = shape, rotation = rotation, column = column }
end

return Sequence
