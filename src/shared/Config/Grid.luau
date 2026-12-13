--!strict
-- Arena well dimensions. Play plane is XY; depth is Z. Starting values; tune in slice 5.

return {
	-- Playfield in cells. Wide enough that ~12 players are not permanently shoulder to shoulder.
	columns = 18,
	rows = 22,

	-- Studs per cell.
	--
	-- CELL WIDTH IS SET BY HOW WIDE THE RIDER IS, and jump height is then matched to it.
	--
	-- Shrinking the grid alone could not satisfy both rules at once, and the numbers say so
	-- exactly. Measured sideways footprint of rider plus stick is 3.45 studs, so a one-column gap
	-- is only usable at a cell of about 4; but clearing three blocks at the old 9.99 studs of
	-- clearance needed a cell of 3.33 or less. At 3.0 a column was narrower than the man standing
	-- in it, which is why a one-wide space was unplayable.
	--
	-- So width wins here -- a gap you cannot stand in is worse than a jump that needs a buff --
	-- and the pogo is tuned up to match. See Movement's pumpSpeed.
	--
	--   rider footprint 3.45 studs -> 0.86 of a cell, so a one-wide column has room to move in
	--   rider height    ~5 studs   -> 1.25 cells tall, the proportion the reference reads at
	--   3 blocks = 12 studs -> clears
	--   4 blocks = 16 studs -> does not, by a wide margin
	--
	-- Everything else is derived from this number, so the grid, pieces, walls, telegraph and both
	-- cameras rescale with it.
	cellSize = 4.0,

	-- 2.5D corridor depth in studs. Invisible front/back walls sit at +/- half this.
	-- Deep enough that ragdolls twist and read as alive, shallow enough that play stays 2D.
	corridorDepth = 5,

	-- Every rider is held to this Z by a per-axis AlignPosition. The play plane.
	planeZ = 0,

	-- World position of cell (0, 0)'s centre, i.e. bottom-left of the well.
	-- Y must stay at cellSize/2 so the well floor sits exactly on y = 0.
	originOffset = Vector3.new(0, 2, 0),

	-- Lobby sits well clear of the arena along X, but on the SAME play plane: there is one
	-- plane in this game (Z = planeZ) and every rider is held to it everywhere.
	lobbyOrigin = Vector3.new(600, 3, 0),
	lobbyWidth = 150,
}
