--!strict
-- Round pacing. Short rounds and near-zero dead time are the anti-toxicity lever.

return {
	-- Lobby intermission between rounds, in seconds.
	intermission = 20,
	-- Hard cap on a round. The difficulty curve should normally end it well before this.
	roundHardCap = 180,
	-- Minimum players before a round will start.
	minPlayers = 2,
	playerCap = 12,

	-- Seconds sealed in a gap before suffocation kills. Long enough to escape, short enough to dread.
	suffocationSeconds = 3,
	-- Grace after spawning where eliminations are ignored.
	spawnGrace = 1.5,
	-- How often the suffocation flood fill runs, in seconds. The fill walks the whole grid, and
	-- the stack only changes when a piece lands, so running it every frame would buy nothing.
	suffocationCheckInterval = 0.25,
	-- Studs below the well floor at which a flung ragdoll counts as lost rather than falling
	-- forever. Generous, so a big bounce inside the well is never mistaken for an escape.
	outOfBoundsDrop = 60,

	-- NO respawn timer, deliberately. Death offers a choice -- lobby or spectate -- and waits for
	-- it, because an automatic respawn would yank the camera off your own death at the one moment
	-- it is worth watching. Dead time stays near zero because the choice is one click, not because
	-- a clock runs out. See server/Rig/Respawn.
	-- Winner moment. No scoreboard, no stats, no persistence in v1.
	crownDuration = 4,
}
