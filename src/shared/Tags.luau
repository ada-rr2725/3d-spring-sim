--!strict
-- CollectionService tag names. Single source of truth so a typo is a type error, not a silent
-- no-op. Per CLAUDE.md all lookups go through tags + attributes, never deep paths.

return table.freeze({
	-- Arena
	ArenaWell = "ArenaWell",
	WellWall = "WellWall",
	CorridorWall = "CorridorWall",
	TetrisPiece = "TetrisPiece",
	PieceCell = "PieceCell",
	SettledCell = "SettledCell",
	GhostIndicator = "GhostIndicator",
	OutOfBounds = "OutOfBounds",

	-- Spawning
	ArenaSpawn = "ArenaSpawn",
	LobbySpawn = "LobbySpawn",
	SpectatorAnchor = "SpectatorAnchor",

	-- Rider
	Pogo = "Pogo",
	PogoShaft = "PogoShaft",
	PogoPiston = "PogoPiston",
	PogoRider = "PogoRider",
	BreakableJoint = "BreakableJoint",
	DetachedLimb = "DetachedLimb",

	-- State
	RoundState = "RoundState",
})
