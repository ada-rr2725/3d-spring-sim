--!strict
-- Pogo stick build, spring and the geometry of the riding pose.
--
-- Two rigid bodies:
--   Shaft assembly -- shaft + handle + footbar + collar, welded.
--   Piston         -- inner rod + pad, sliding inside the shaft on a prismatic + spring.
--
-- AXES. The stick is built unrotated and the rider is then turned -90 degrees about Y, which puts
-- his forward down world +X and his shoulders along world +-Z. So in this file:
--   +X = FORWARD (the way he faces)   +Y = up   +-Z = his left/right
-- The handlebar and footbar therefore run along Z, which is what sells 2.5D rather than flat 2D.
--
-- GEOMETRY RULE: the spring socket sits INSIDE the shaft (socketY), not at its base, so the piston
-- telescopes up into the tube instead of dangling below it. Getting this wrong makes the stick
-- about twice the rider's height and builds it through the floor.
--   piston top = socketY - freeLength;  pad bottom = that - pistonSize.Y - footPadSize.Y
--
-- THE RIDING POSE IS GEOMETRY, NOT ANIMATION. Every number below was derived from a measured R15
-- rig, not guessed. Measured, in root-object space (up, forward):
--   shoulder pivot  +-1.30 side, +0.835 up, -0.10 fwd      arm reach shoulder->hand  1.595
--   hip pivot       +-0.45 side, -0.715 up, +0.11 fwd      leg reach hip->sole       1.915
--   foot sole       -2.63 up (legs straight)               head crown  +1.95 up
-- The targets are then chosen to put him in a Happy Wheels riding stance and the stick is built
-- to meet them:
--   hands  +-1.05 side,  0.00 up, +1.05 fwd  -> arms reach FORWARD, elbows bent ~35 deg
--   soles  +-0.48 side, -2.10 up, +0.34 fwd  -> knees bent ~86 deg, a real CROUCH
-- The soles target is deliberately high. The Happy Wheels pogo rider is not stood upright on his
-- stick, he is folded into a crouch over it, and pulling his soles up to within 2.1 studs of his
-- hips is what produces that. It also leaves his legs pre-loaded, so a landing has somewhere to
-- compress TO.
-- An earlier pass had the handle at root -0.80 while his hands hung at root -0.76, i.e. a bar at
-- his hips. He gripped it with straight arms at his sides, which is why he read as a mannequin
-- standing near a stick rather than a rider leaning on one.

return {
	-- Chunky on purpose: the stick has to read instantly at the play camera's zoom, and a thin
	-- rod with a small pad disappears against the well behind it.
	shaftSize = Vector3.new(0.5, 3.0, 0.5),
	handleSize = Vector3.new(0.34, 0.34, 2.3),
	footbarSize = Vector3.new(0.5, 0.3, 1.8),
	-- THE BOUNCE ROD, and it is long. Travel is the pogo: a short rod bottoms out almost at once
	-- and every jump feels the same, which is the main reason the bounce had no range to it. This
	-- rod plus the spring below give 1.25 studs of usable retraction against the old 0.85 -- about
	-- half again as much stroke to compress into and release out of.
	pistonSize = Vector3.new(0.34, 1.9, 0.34),
	-- Long in the LEAN axis, because this is the rig's whole footprint, and SYMMETRIC about the
	-- tube, because an off-centre foot plate looks broken even when it is correct.
	--
	-- The two goals fight. The plate has to cover the rig's balance point, and the balance point is
	-- simply the centre of mass of everything except the plate itself -- which is dominated by 10.9
	-- mass of rider sitting behind the tube. An earlier pass solved that by sliding the plate
	-- backwards under him, which balanced perfectly and read as a mistake.
	--
	-- So the offset is gone and the LENGTH does the work instead. Measured live rather than
	-- guessed: balance point 0.42 studs behind the tube, centre of mass 3.53 studs above the sole,
	-- so a plate centred on the tube needs a half-length of about 1.1 to keep the same backwards
	-- tipping window the offset version had -- atan(0.68 / 3.53) = 10.9 degrees, against 11.1 before.
	-- THE SHORTEST PLATE THE RIG CAN ACTUALLY STAND ON, and that is a measured floor rather than a
	-- preference. The plate has to reach past the rig's balance point -- the centre of mass of
	-- everything except the plate itself -- and with 10.9 mass of rider riding behind the tube that
	-- point sits about 0.23 studs back of the tube axis. A plate matching the tube's own 0.5 width
	-- was tried: it left a stability window of 0.3 of a degree, and he was measured lying at -75
	-- degrees before the spawn had even finished, every time.
	--
	-- 1.3 puts the window at about 7.8 degrees, against the 11.1 of the old off-centre plate -- but
	-- the rig now rests at 0.6 degrees instead of 4.5, so there is MORE real room than before. Three
	-- things fight here and only two can be had at once: a tube-width plate, a rider well behind the
	-- tube, and a rig that stands up on its own. Shrink this further and the third one goes.
	footPadSize = Vector3.new(1.3, 0.3, 1.05),

	-- Handle: high on the shaft and carried FORWARD on a stem, BMX-bar style. The forward offset
	-- is the whole reason his arms reach out instead of hanging down, and it is deliberately on the
	-- handle rather than on the shaft axis -- moving the shaft forward instead would carry the pad
	-- out from under his centre of mass and topple him on spawn.
	handleY = 1.40,
	-- This number is NOT free: it is mountOffset.X subtracted from where his hands have to be.
	-- Hands have 1.595 studs of reach from a shoulder at +0.835 up, and the grip must land inside
	-- that with the elbow still bent, which puts the bar at root +1.02 forward, 0.00 up -- a
	-- 1.40-stud reach. The bar therefore sits at 1.02 - mountOffset.X on the stick, so every time
	-- the rider moves back, the bar moves back with him by the same amount. Get this wrong and he
	-- is reaching for a bar he physically cannot touch, and the grip springs drag him off the pegs.
	--
	-- At 0.32 the bar sits just proud of the tube, which is what a real pogo handle looks like --
	-- close to a T-bar through the top of the tube rather than the forward BMX stem the earlier,
	-- more upright pose needed.
	handleForwardX = 0.32,

	-- Footbar: low on the shaft, and kept just FORWARD of the tube axis even though the rider now
	-- sits well behind it. This is a load-path number, not a cosmetic one.
	--
	-- His weight reaches the stick through two places: his hands on the bar and his soles on the
	-- pegs, and the stance holds carry much the larger share -- measured straining 0.14 off the pegs
	-- while his hands sat 0.00 off the bar. So wherever the pegs are is roughly where his weight
	-- lands on the stick. At -0.25, behind the axis, that weight stood the whole rig off balance
	-- backwards: it settled at 9.5 degrees of backward lean and the first landing drove it straight
	-- through to 83, i.e. flat on his back, without the player touching anything.
	--
	-- Forward of the axis the same load leans him very slightly the other way, into the 25 degrees
	-- of forward room rather than the 12 of backward room. His legs end a little straighter for it
	-- (soles at root +0.95, a 1.62-stud reach of a possible 1.92) but still clearly bent.
	footbarY = -0.84,
	footbarForwardX = 0.10,

	-- Where the spring/prismatic socket sits inside the shaft.
	--
	-- RAISED from -0.2 so the piston can retract ALL THE WAY into the tube. The socket is the top of
	-- the spring's travel, so it sets how far up the rod can go: with the socket near the bottom of
	-- the shaft the rod bottomed out with the pad still three quarters of a stud clear of the collar,
	-- i.e. visibly not fully retracted. At +0.25 the pad's top face arrives 0.03 of a stud under the
	-- collar's underside at full compression -- it tucks right up against the ring.
	socketY = 0.25,

	-- Half-span of the hands on the bar and the feet on the pegs. The grip span is WIDE on purpose:
	-- his shoulders are +-1.30 apart, so pulling his hands in to a narrow bar eats his arm reach and
	-- forces the elbow into a deep bend no matter where the bar sits.
	gripSpanZ = 1.05,
	footSpanZ = 0.48,

	-- Shaft centre relative to the rider's HumanoidRootPart when mounted.
	--
	-- X is the forward offset of the SHAFT from the rider's root, so a BIGGER number sits him
	-- further BEHIND the tube. At 0.10 the tube ran up his centre line and he read as standing on
	-- top of it; 0.55 got his torso clear of it; 0.85 put the tube properly out in front of his
	-- shins. 0.70 is a step back from that, bought deliberately: every stud of setback pushes the
	-- balance point 0.71 of a stud backwards and so forces a longer foot plate, and a plate that
	-- reads as a skateboard deck costs more than the extra 0.15 of setback was worth.
	--
	-- This is NOT a free parameter, and it is the hub that three others hang off. Moving 10.9 mass
	-- of rider back moves the whole rig's balance point back by 10.9/15.3 = 0.71 of the same
	-- distance, and the rig balances on a plate barely a stud half-long. So whenever this changes:
	--   handleForwardX  = 1.02 - this      (keep the bar inside his arm reach)
	--   footbarForwardX = slightly POSITIVE  (keep his weight forward of the axis -- see there)
	--   footPadSize.X   = long enough to cover the balance point with room to land on
	-- Change one without the others and he either cannot reach the bar or falls over backwards.
	-- Both failure modes have now been measured, so they are not hypothetical.
	mountOffset = Vector3.new(0.70, -1.40, 0),
	-- The plate used to be slid backwards to sit under the rider's weight. It balanced and it
	-- looked wrong -- a visibly off-centre foot on an otherwise symmetrical stick. The plate is
	-- centred now and footPadSize.X carries the balance instead; see the note there. Kept as a knob
	-- rather than deleted because it is a real degree of freedom, just one that should stay at zero.
	padForwardX = 0.0,
	-- Rider's root sits this far above the shaft centre; used to place him on a freshly built stick.
	-- Set so the pegs land exactly at his posed soles, so the stance holds start satisfied.
	rootAboveShaft = 1.40,

	-- ---- The window in the tube ---------------------------------------------------------------
	-- Happy Wheels' pogo has a slot cut down the tube and you watch the rod slide up inside it. That
	-- readout is most of what makes the charge legible, so it is built rather than implied.
	--
	-- A part cannot have a hole in it, so the tube is built as FOUR welded shells around an
	-- invisible box collider: a solid upper section, two side rails with a gap between them, and a
	-- backing plate on the far side from the camera so the gap reads as a dark cavity rather than a
	-- hole through to the arena. The collider itself is unchanged, so none of this touches physics.
	--
	-- The slot runs from the shaft's bottom face upward, so the rod's top edge sits just inside the
	-- bottom of the window at rest and travels up through it as the spring winds down.
	tubeSlotHeight = 1.2,
	-- Each rail's thickness along the forward axis. The gap left between them is
	-- shaftSize.X - 2*tubeRailThickness = 0.24, narrower than the 0.34 rod, so the rod shows THROUGH
	-- a slot instead of sitting flush in a channel.
	tubeRailThickness = 0.13,
	tubeBackThickness = 0.08,

	density = 1.6,
	-- The PAD and piston get their own, much higher density. The pad is the rig's only contact with
	-- the world and it was carrying 14 mass of rider-and-stick on an 0.83-mass assembly, which the
	-- solver resolved by letting it sink: measured punching 1.10 studs THROUGH the lobby floor on
	-- the first landing. A heavier contact body holds its ground.
	-- Eased from 4.0 when the plate grew to 2.6 long. Density times a bigger volume is a heavier
	-- plate, and the launch deliberately does not throw the plate upward -- so the spring drags it,
	-- and the hop fell from 10.2 studs to 8.5 for no reason the player could see. 3.2 over the
	-- larger plate still leaves it 2.6 mass, well above the 1.9 that was already holding its ground
	-- against the floor, so nothing is given back on the sinking this number exists to prevent.
	-- Scaled with the plate so its MASS stays near 2.5 whatever its size. The plate is the rig's
	-- only contact with the world and a light one sinks -- an 0.83-mass plate was measured punching
	-- 1.10 studs through the lobby floor -- while a heavy one is dragged up by the spring after every
	-- launch and quietly costs hop height. Density is the knob that keeps mass fixed as length moves.
	padDensity = 6.0,

	-- ---- Contact ----------------------------------------------------------------------------
	-- THE STICKY PAD. This is the single value that decides whether leaning and pumping carries you
	-- anywhere. The pad was friction 0.5 at weight 1 against a floor of 0.3 at weight 1, and the
	-- engine blends them as (f0*w0 + f1*w1)/(w0+w1) -- so the contact was 0.40, i.e. ice. Tilt and
	-- pump on ice and the pad skids backwards out from under you and you go nowhere.
	--
	-- A high weight makes the pad DOMINATE the blend, so the grip no longer depends on what the
	-- floor happens to be made of: 2.0 at weight 30 against the lobby floor gives 1.94. The pad then
	-- bites, the rig vaults over the contact point, and a lean turns into real distance.
	padFriction = 2.0,
	padFrictionWeight = 30,
	-- The pad should not bounce on its own; the SPRING is the bounce.
	padElasticity = 0.1,

	-- The shaft is the opposite case: it only touches the world when you have wiped out, and there
	-- it wants to SLIDE so that roll can lever you back upright instead of catching on the floor.
	shaftFriction = 0.2,
	shaftFrictionWeight = 8,

	spring = {
		-- The spring is the game: landing compresses it, a well-timed pump adds to the rebound.
		--
		-- Stiffness is set so the rider RESTS at roughly 0.3 compression, leaving most of the
		-- travel available for landings and pumps. At 5200 he rested at 0.54 -- over half the
		-- spring already used up just standing there, which left almost no pump window.
		-- Rider weight is about 11 mass * 196.2 gravity = ~2150; over this longer stroke, resting
		-- at 0.375 studs of a 1.25-stud travel needs stiffness ~5800.
		stiffness = 7400,
		-- DAMPING IS A RATIO, AND IT WAS NOT A CHOICE. Critical damping for this rig is
		-- 2*sqrt(k*m) = 2*sqrt(7400*14.1) = about 646, so a `Damping` of 90 was a damping ratio of
		-- 0.14 -- an essentially undamped spring. Measured, it rang between 0.00 and 0.60
		-- compression on a 0.15-second period from the first frame, and that ringing is what threw
		-- the rig over: lean climbed 0 -> 5 -> 13 -> 30 -> 78 degrees in a second with nobody
		-- touching it. It was never toppling because it was unbalanced; it was toppling because it
		-- was bouncing.
		--
		-- 350 is a ratio of about 0.54: two or three visible cycles and then still. Note this costs
		-- the jump nothing, because the launch comes from the pump impulse rather than from the
		-- spring's own rebound -- the spring's job is to STORE and to time, not to throw.
		-- 350 was a ratio of 0.54: two or three visible cycles and then still. 260 is about 0.40 --
		-- still nothing like the 0.14 that used to throw the rig over on its own, but noticeably
		-- livelier off the stop, which is what "the spring feels faster" actually means.
		damping = 260,
		freeLength = 1.7,
		-- Bottom of the stroke. 0.45 left a quarter of the rod still hanging out of the tube with
		-- the spring fully shut; 0.18 takes the pad's top face up to the collar. Combined with the
		-- raised socket that is 1.52 studs of travel against the old 1.25.
		minLength = 0.18,
		maxLength = 1.9,
	},

	-- How short the spring is WOUND DOWN to at full charge. This is the charge mechanism: holding
	-- the input drags the spring's own free length down toward this, which hauls the rod up into the
	-- tube whatever the stick happens to be resting on -- or not resting on at all. Letting go
	-- restores the free length in one frame, and the spring is then a stud and a half shorter than
	-- it wants to be.
	--
	-- Slightly above minLength on purpose: winding it into its own hard stop wastes the last of the
	-- charge pressing against a wall instead of storing it.
	chargeFreeLength = 0.24,

	-- Prismatic hard stops. Deliberately a shade wider than the spring's own limits so the SPRING is
	-- what the rod stops against, not a second constraint arguing with it.
	travelLower = 0.15,
	travelUpper = 1.9,

	-- ---- Holding the rider on -----------------------------------------------------------------
	-- Hands and feet are held by FORCE-LIMITED AlignPositions, not by ball sockets or welds.
	--
	-- This is the structural fix for the rig detonating. Ball sockets are hard constraints, and
	-- pinning hands and feet to a stick whose rider is also joined to it through his own body makes
	-- a CLOSED LOOP of stiff constraints. The solver then has several disagreeing opinions about
	-- where one hand belongs and resolves them with an enormous correction impulse: measured sitting
	-- perfectly still for eight frames, then jumping 0 -> -9.73 rad/s in a single frame and
	-- escalating to 77 rad/s while launching itself upward.
	--
	-- A force-limited spring cannot do that. It pulls toward the target with a ceiling and gives up
	-- past it, so there is nothing to blow up -- and a grip that can be OVERPOWERED is exactly what
	-- the game wants: a block to the chest should tear you off the bars.
	--
	-- Both grips and stances carry REACTION, so the forces are momentum-conserving. An earlier
	-- pass turned the grips' reaction off to break the force loop and that was a mistake worth
	-- remembering: a one-way AlignPosition is a reactionless thruster, so it lifted the rider
	-- bodily and his pinned feet towed the stick up behind him until the pad floated 11.8 studs
	-- off the ground. Deleting a reaction does not break a loop, it creates energy.
	--
	-- The force CEILINGS are what keep this honest instead. They are sized to carry him and no
	-- more: his whole weight is about 2150, so the two stances together have well under 10x margin
	-- and a hard enough hit still wins. That is the point -- a grip that cannot be torn loose is
	-- not a grip, it is a weld.
	-- RESPONSIVENESS IS ALSO THE MOUNT. These holds have to drag his hands over a stud onto the
	-- bars and lift his feet onto the pegs on the first frame he exists, and doing that FAST throws
	-- his mass around on a rig that balances inside about nine degrees: measured rocking to 7.8
	-- degrees of lean within three tenths of a second of spawning, which is most of the budget gone
	-- before the player has done anything. Slower is both calmer and better looking -- he reaches
	-- for the bars over a fifth of a second instead of snapping onto them.
	gripForce = 7000,
	gripResponsiveness = 25,
	stanceForce = 14000,
	stanceResponsiveness = 35,

	-- ---- Plane --------------------------------------------------------------------------------
	-- Plane lock. Per-axis AlignPosition on Z only, plus a PrimaryAxisOnly AlignOrientation that
	-- stops out-of-plane tipping while leaving in-plane lean completely free.
	planeForceZ = 90000,
	planeResponsiveness = 35,
	-- The RIDER gets his own, much weaker, Z-only hold. The stick is locked to the play plane, but
	-- with his trunk no longer pinned to it he can now wander out of plane on his own. Weak on
	-- purpose: it should recentre his mass over a second or so while still letting his limbs twist
	-- out of the plane, which is what stops a side-on rig reading as a flat cut-out.
	riderPlaneForceZ = 12000,
	riderPlaneResponsiveness = 16,

	-- HOLDING HIM SIDE-ON. Pinning his Z POSITION was never enough: nothing constrained which way
	-- he was POINTING, so a downed rider would settle lying head-first into the screen. Measured
	-- in that state his chest's up vector was 0.99 along Z -- his whole body axis square to the
	-- camera -- which in a side-on game foreshortens him into an unreadable blob and hides every
	-- scramble shape, since those are silhouettes.
	--
	-- This is applied to his TRUNK only, as a single-axis constraint, so he still tumbles freely
	-- in the plane and every limb still twists out of it. A side-on rig that cannot is a cut-out.
	riderFacingTorque = 9000,
	riderFacingResponsiveness = 11,

	-- HOW FAR A HAND MAY BE DRAGGED OFF THE BAR BEFORE IT LETS GO, in studs.
	--
	-- The grip is a force-limited spring, not a weld, so when the stick jams on geometry and the
	-- rider keeps shoving, the hand stretches away from the handle and the arm ends up spanning
	-- half the screen with nothing holding it. It looks broken and it is: a hand that far from the
	-- bar is not gripping anything. Past this, the grip is destroyed properly, which dismounts him
	-- through the normal route and lets the scramble take over.
	gripBreakDistance = 4.5,
	-- Checked a few times a second, not every frame: it is a sanity check on a stuck rig, and an
	-- impact can legitimately stretch the spring for a frame or two.
	gripBreakInterval = 0.2,
	-- How fast a hand or foot is allowed to travel while being pulled onto the stick. Without a
	-- ceiling the mount SNAPS him into position in one frame; with one, he visibly reaches for the
	-- bars and puts his feet on the pegs.
	attachMaxVelocity = 8,
	-- ---- The spawn settle --------------------------------------------------------------------
	-- Seconds the shaft is held ANCHORED after the stick is built, while the grips and stances drag
	-- the rider onto it.
	--
	-- He spawns with straight legs and his arms at his sides -- soles at root -2.63, hands at root
	-- -0.76 -- and the holds then have to pull those onto pegs and bars most of a stud away. Doing
	-- that to a free-standing stick throws it: the reaction to hauling 10.9 mass of rider into a
	-- crouch is applied to a 4.4-mass stick balanced inside about fifteen degrees, and it was
	-- measured leaving him at -10 degrees of lean on a good spawn and flat on his back on a bad one,
	-- before the player had touched a control. The further back he rides, the worse it gets, because
	-- the holds have further to pull him.
	--
	-- Anchoring removes the reaction entirely for as long as it takes: the rider is pulled into the
	-- stance against an immovable stick, and the stick is only let go once he is already in place.
	-- Everything downstream copes with a briefly anchored shaft -- the launch and the steering both
	-- skip anchored assemblies, and the steering rebuilds itself when the assembly reappears.
	spawnSettleTime = 0.45,
	-- Only has to stop the stick tipping OUT of the play plane, which is a light job. It was
	-- 55000, within ten per cent of the roll torque, which is a bad smell whatever else is true:
	-- two actuators of the same strength on the same body will eventually fight.
	uprightTorque = 30000,
	uprightResponsiveness = 28,
}
