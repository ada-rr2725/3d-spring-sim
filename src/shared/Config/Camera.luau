--!strict
-- Orthographic side-on camera. "Zoom" is ortho size, not distance, so the spectator overview is
-- a single property change away from the play camera.

return {
	-- Vertical extent in studs during play: how much of the world fits top to bottom. The rider is
	-- about 5 studs tall, so 70 made him a twelfth of the screen -- too far out to read his body
	-- at all. 18 was the other way: close enough to read every joint, too close to see where the
	-- next piece was going. 25 keeps him at a fifth of the screen height -- still much nearer than
	-- the original framing -- while giving back the headroom the telegraph needs.
	playOrthoSize = 25,
	-- The overview is DERIVED from the grid rather than given as a fixed extent, so it cannot
	-- drift out of step when cellSize changes. These two say how much margin to leave.
	--
	-- Cells of clear space above the top of the well.
	overviewPadCells = 1,
	-- Fraction of the view height left empty BELOW the well floor. The spectator bar occupies the
	-- bottom 72 pixels of the screen -- about a tenth of it -- and was sitting over the floor of
	-- the well, which is exactly where the last survivors are.
	--
	-- 0.16 measured as only 4 points of clearance over the bar on a 588-pixel viewport, and the
	-- bar is a fixed pixel height so its share of the screen GROWS as the window gets shorter.
	-- 0.20 keeps the floor clear on a letterboxed window too.
	overviewBottomFraction = 0.20,

	-- Cells of visible headroom above the player. The core fairness dial: the ghost telegraph
	-- tells you WHERE a piece lands, this decides how much warning you get about WHEN.
	headroomCells = 3,

	followDamping = 0.12,
	-- Tighter follow once he is dead, because the camera is then tracking his head through a
	-- crush and a thrown head covers ground far faster than a rider on a stick does.
	deathFollowDamping = 0.05,
	-- Studs the camera sits back from the play plane. Only used when the camera is genuinely
	-- orthographic; in the perspective fallback the distance is computed from the view height
	-- instead, because with perspective the distance IS the zoom.
	planeDistance = 90,

	-- Lens angle for the perspective fallback. Narrow, so the view stays nearly flat and reads
	-- like a 2D side-on game rather than a 3D scene with visible depth.
	fallbackFieldOfView = 36,

	-- Seconds to ease between play and overview framing when spectating.
	spectateTransition = 0.35,
}
