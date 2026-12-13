--!strict
-- Escalation curve. Linear early, exponential after ~90s, so every round terminates on its own.
-- `tiers` must stay sorted ascending by atSeconds.
--
-- Three independent dials, because deriving any of them from the others makes the well unplayable:
--   fallInterval      seconds between VOLLEYS of pieces
--   piecesPerVolley   how many drop at once (they are spread across separate columns)
--   fallRows          descent speed in grid rows per second
--
-- Fall speed was originally derived from fallInterval, which gave 0.82 rows/sec -- a piece took
-- 26 seconds to cross the well and exactly one landed in a 30-second test. Speed and spawn rate
-- are genuinely separate feelings: interval controls how BUSY the shaft is, speed controls how
-- long you have to react once you can see a piece. Keep them apart.
--
-- At tier 1 a piece takes 22 / 4.0 = ~5.5s to fall, so roughly two are in the air at once.

return {
	tiers = {
		{ atSeconds = 0, fallInterval = 2.40, piecesPerVolley = 1, fallRows = 4.0 },
		{ atSeconds = 30, fallInterval = 1.90, piecesPerVolley = 1, fallRows = 4.8 },
		{ atSeconds = 60, fallInterval = 1.50, piecesPerVolley = 1, fallRows = 5.6 },
		-- Exponential phase begins here.
		{ atSeconds = 90, fallInterval = 1.10, piecesPerVolley = 2, fallRows = 6.5 },
		{ atSeconds = 120, fallInterval = 0.80, piecesPerVolley = 2, fallRows = 7.5 },
		{ atSeconds = 150, fallInterval = 0.55, piecesPerVolley = 3, fallRows = 9.0 },
	},
}
