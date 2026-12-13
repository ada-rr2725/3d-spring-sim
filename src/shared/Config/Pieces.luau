--!strict
-- Tetromino definitions. Cells are {x, y} offsets from the piece origin, y growing upward.
-- Code derives the remaining rotations by rotating about the origin; `rotations` caps how many
-- distinct states exist so rotation state stays canonical.

return {
	shapes = {
		I = { cells = { { 0, 0 }, { 1, 0 }, { 2, 0 }, { 3, 0 } }, rotations = 2, weight = 10 },
		O = { cells = { { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } }, rotations = 1, weight = 10 },
		T = { cells = { { 0, 0 }, { 1, 0 }, { 2, 0 }, { 1, 1 } }, rotations = 4, weight = 10 },
		S = { cells = { { 0, 0 }, { 1, 0 }, { 1, 1 }, { 2, 1 } }, rotations = 2, weight = 10 },
		Z = { cells = { { 1, 0 }, { 2, 0 }, { 0, 1 }, { 1, 1 } }, rotations = 2, weight = 10 },
		J = { cells = { { 0, 0 }, { 1, 0 }, { 2, 0 }, { 0, 1 } }, rotations = 4, weight = 10 },
		L = { cells = { { 0, 0 }, { 1, 0 }, { 2, 0 }, { 2, 1 } }, rotations = 4, weight = 10 },
	},

	-- Draw order is derived from seed + tick, never from math.random, so server and client agree.
	-- Iterated in this order so weighted selection is deterministic across machines.
	order = { "I", "O", "T", "S", "Z", "J", "L" },
}
