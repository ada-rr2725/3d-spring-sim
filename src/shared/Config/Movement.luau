--!strict
-- Pogo control feel. The most important file in the project.
--
-- Limb loss is a MOVEMENT MODIFIER, not a death sentence:
--   arms = GRIP   -- they hold you to the handle. Lose both and you come off entirely.
--   legs = DRIVE  -- they pump the spring. Lose them and you can still ride, badly.
-- Losing one of a pair also biases you to that side, so damage is felt, not just counted.

return {
	-- ---- Bounce -------------------------------------------------------------------------------
	-- A pump is specified as a LAUNCH SPEED in studs/s, not as an impulse, and is then applied to
	-- every body in the rig in proportion to its own mass so they all gain the same speed.
	--
	-- Impulses were the wrong unit twice over. The shaft assembly's mass changes with the
	-- architecture -- it was 6.54 while the rider's core was welded to it and is about 1.9 now that
	-- he merely holds on -- so every impulse number silently retuned itself whenever the rig
	-- changed. Worse, an impulse applied to the shaft ALONE accelerates a 1.9-mass stick while 10.9
	-- mass of rider trails behind on springs: the stick shoots out from under him and the jump feels
	-- mushy and remote. Giving the stick and the rider the same delta-v makes them leave the ground
	-- together, which is what "oomph" actually is.
	--
	-- Hop height is v^2 / (2g) with g = 196.2, so height = v^2 / 392.4 -- but the launch does NOT
	-- include the pad, because the pad is supposed to push off the ground rather than be thrown
	-- upward with him. The spring then has to drag that 2.9-mass pad up after the rig, which costs
	-- about 18% of the launch speed. Measured: 37.5 studs/s commanded gave a 1.99-stud hop, against
	-- 3.6 predicted, and 37.5 * 13/15.9 = 30.7 studs/s accounts for it almost exactly.
	--
	-- So the figure below is sized with that loss included:
	--   weak tap        ~0.55x of 42 = 23 studs/s  ->  19 after the pad  ->  0.9 studs
	--   good pump       ~1.25x of 42 = 53          ->  43               ->  4.7 studs
	--   charged+perfect ~1.9x of 42 = 80           ->  65               ->  10.8 studs
	-- A ~12x spread in height across the timing window is what makes the timing worth learning.
	-- 42 -> 44 to cover the rest of the heavier foot plate; see Config/Pogo.padDensity. The loss is
	-- predictable rather than mysterious: the hop scales with the share of the rig the launch
	-- actually accelerates, which is 15.3 of (15.3 + the plate assembly), squared.
	-- Raised from 44 once the cell went to 4 studs. A three-block formation is now 12 studs, and
	-- at 44 the measured clearance was 9.99 -- so the escape the player was promised did not
	-- exist. Tuned against the measurement rather than the formula, for the reason given above:
	-- only about a fifth of this speed becomes height, so the arithmetic does not predict it.
	--
	-- Measured: 44 -> 9.99 studs, 53 -> 15.07, so roughly 0.56 studs of clearance per unit. 53
	-- was too much -- it left a four-block wall only 0.93 studs out of reach, and a wall that
	-- nearly works is worse than one that plainly does not. 50 lands near 13.5:
	--
	--   3 blocks = 12 studs -> clears with about a stud and a half spare
	--   4 blocks = 16 studs -> stays about two and a half studs out of reach
	pumpSpeed = 50,
	-- TIMING IS NOW PHASE, NOT DEPTH. The old window asked how compressed the spring was when you
	-- let go, which stopped meaning anything once holding the input started winding the spring down
	-- by itself -- you were always deep in the window, so the bonus was free.
	--
	-- What still distinguishes a good release is which way the rig is MOVING. Let go while it is
	-- still settling onto the stick and the spring's push works with the rebound; let go once you
	-- are already rising at this speed or faster and the bonus is gone, because the spring is
	-- extending into a gap you have already opened. Roughly: pump as you land, not after.
	pumpSyncSpeed = 18,
	-- Pump strength by how well the release was synced (0..1 -> multiplier).
	pumpPerfectBonus = 0.9,
	-- Floor and charge share of the pump. scale = (base + charge*power) * (1 + bonus*quality),
	-- so the usable range is about 0.55x to 1.9x.
	pumpBaseScale = 0.55,
	pumpChargeScale = 0.45,
	-- Mistimed in the air you get a scrap of a kick, enough to adjust and not enough to save you.
	airKickSpeed = 3.5,

	-- Holding the input winds the spring down, which is what makes charging VISIBLE: the rod climbs
	-- the slot in the tube and he sinks on the stick. See Config/Pogo.chargeFreeLength.
	chargeTime = 0.42,
	chargeCurve = 1.55,
	-- Winding the spring down has to beat the rider's own weight pressing the other way, and a
	-- spring that is BOTH shortened and softened cannot retract at all -- which is what the old
	-- 0.30 stiffness drop did. Stiffening slightly while wound also makes the release harder, since
	-- the force it fires with is stiffness times how far it has been wound past where it wants to
	-- be. Modest on purpose: this multiplies an already large number.
	chargeStiffnessScale = 1.2,
	-- How long the body holds the thrown-open shape after a pump, so the kick is visible.
	drivePoseTime = 0.22,

	-- ---- Landing ------------------------------------------------------------------------------
	-- The weight of gravity, made visible. Coming down hard drives a deep `land` crouch -- hips
	-- dropping, knees folding, chest pitching over the bars -- held for longer the harder the
	-- impact. The pose is only a REQUEST, so on a big drop the landing overpowers him and he
	-- collapses further than asked before fighting his way back up. That is the whole effect.
	landImpactSpeed = 22,
	landPoseTimeMin = 0.18,
	landPoseTimeMax = 0.55,
	-- Impact speed at which the landing crouch is held for landPoseTimeMax.
	landHeavySpeed = 70,

	-- ---- Roll (Happy Wheels lean) -------------------------------------------------------------
	-- Roll is driven by a TARGET ROTATION SPEED, not by a push. Pushing was the wrong tool: the
	-- strength needed to lever the rig off the floor was, on a light rig, enough to add 7 rad/s in
	-- a single frame, so the speed ceiling was overshot before it could ever be checked and a
	-- 0.7-second tap put him flat on his face. Asking for a speed instead means the ceiling is
	-- the thing being commanded, so it cannot be exceeded, and it behaves the same on any
	-- framerate or rig weight.

	-- Degrees per second of roll while a direction is held. 115 took three full seconds to come
	-- round, which read as slow and, worse, as weightless -- the rig reached that rate in one frame
	-- and then held it exactly, so a turn had no beginning and no end to it. 195 brings a full
	-- rotation down to about 1.8 seconds, which is Happy Wheels' rate of flip.
	rollSpeed = 195,
	-- How fast the commanded rate is allowed to CHANGE, in radians per second per second. This is
	-- the momentum: the spin winds up over roughly a third of a second instead of arriving whole,
	-- and when the key is let go the torque budget drops to nothing rather than the rate being
	-- commanded back to zero -- so whatever spin has been built up carries on turning and has to be
	-- caught with the opposite key. Raise it for a twitchier rig, lower it for a heavier one.
	rollAccel = 11.0,
	-- The torque budget for the WHOLE RIG, shared out between its assemblies by mass -- not a
	-- figure for the stick. See client/Pogo/RollDriver for why that distinction decides whether
	-- the rider can ever stand up: at 32000 on the stick ALONE he was measured turning at 0.03
	-- rad/s while lying at -124 degrees, i.e. completely stuck, because the stick is only 2.3 of
	-- the rig's 16 mass and had to drag the other 13.7 off the floor by itself.
	--
	-- Sized against the job: righting the rig from flat needs about 16000 (m*g*h at full lever).
	-- At 70000 it worked but turned like a MOTOR -- measured holding a dead-steady -2.00 rad/s
	-- against the commanded 2.007 the whole way round, so gravity never got a say and levering
	-- uphill off your back felt identical to rolling downhill. At 40000 the margin is about 2.4x:
	-- still always recoverable, but you can feel it labour through the top of the lift, which is
	-- where the effort should read.
	--
	-- It still only ever buys SPEED, never more than `rollSpeed`, so a big number here cannot turn
	-- into spinning.
	rollTorque = 40000,
	-- Roll authority with the pogo foot off the ground. Air control is real but weaker, so a bad
	-- launch cannot be fully corrected in flight.
	airRollScale = 0.45,

	-- ---- Idle hold --------------------------------------------------------------------------
	-- With no key held, the STICK is asked to hold ZERO spin -- not to stand up. This is the
	-- difference between damping and assistance: a rig leaning at 60 degrees with no spin stays
	-- leaning at 60 degrees, it is not pulled upright. All this does is stop jitter and keep a
	-- small wobble from running away by itself.
	--
	-- Deliberately WEAK: gravity's toppling torque grows with lean, so this wins only near
	-- vertical and loses past roughly 25 degrees. Past that you are falling, and only roll will
	-- save you.
	-- SIZED AGAINST GRAVITY, NOT GUESSED. The toppling torque is m*g*h*sin(lean): the rig is about
	-- 14 mass with its centre 4.6 studs above the pad, so gravity pushes with 1097 at 5 degrees,
	-- 1751 at 8, and 4370 at 20. At 1600 this lost at about 7 degrees, which is inside the pad's
	-- own balance window, so he fell over on his own every time. At 2600 he holds to roughly 12
	-- degrees and still loses decisively past that.
	--
	-- This is NOT an upright assist, and the distinction is the whole design: it commands zero
	-- SPIN, never zero ANGLE. Sat at 20 degrees with no spin he stays at 20 degrees and keeps
	-- going over, because gravity's 4370 beats it. All it buys is that standing still is standing
	-- still rather than a slow-motion fall.
	idleHoldTorque = 2600,
	-- ...but not INSTANTLY, or there is no momentum. 2600 against the stick's own small inertia is
	-- so far above what stopping a spin costs that letting go of the key was measured killing 3.41
	-- rad/s inside 0.08 of a second -- the rig simply stopped mid-flip, which is what made the roll
	-- feel weightless and switch-like. So the hold FADES IN over this long after the key is
	-- released, leaving the rig to carry its own spin first.
	--
	-- And the fade is scaled by how much spin was actually built: let go of a full-speed flip and
	-- you get all of this to coast through, nudge the rig a few degrees and you get almost none of
	-- it. That keeps the momentum without costing the small corrections near vertical any
	-- precision, which is where this hold earns its 2600 in the first place.
	rollCoastTime = 0.55,
	-- The hold's strength during that fade. Low enough to be no brake at all; above zero so the
	-- stick is never completely unmanaged.
	rollCoastTorque = 180,
	-- Note this is applied to the STICK ONLY, while `rollTorque` is applied to everything. Holding
	-- every limb's spin at zero whenever the player is not steering would quietly stiffen the
	-- entire ragdoll, and the floppiness is the whole point of the game.

	-- Flat on your back is a RECOVERABLE state, not a death. Lying down, roll alone has to be able
	-- to lever the rig back over its own centre of mass: that needs torque greater than the weight
	-- it is lifting, which was measured at about 5400 when held horizontal. The margin above that
	-- is what makes recovery possible but effortful.
	--
	-- Extra torque available only while actually down, so getting up is achievable without making
	-- the upright rig feel twitchy.
	floorRecoveryBonus = 1.55,
	-- Tilt past which the rider counts as "down" and the recovery bonus applies, in radians.
	-- 1.05 rad is 60 degrees -- well past saving by a normal correction.
	floorRecoveryAngle = 1.05,

	-- ---- Limb consequences --------------------------------------------------------------------
	-- ---- Off the stick ------------------------------------------------------------------------
	-- What a rider who has lost his grip can still do for himself.
	--
	-- He CANNOT touch the pogo. Not charge it, not fire it, not steer it: his hands are gone, or at
	-- least no longer on the bars, and a stick nobody is holding does not answer to anybody. What
	-- he gets instead is this -- a feeble heave of his own body, wound up exactly the way the pogo
	-- is (hold to build, release to fire, hold to the top for the most you can get).
	--
	-- Sized to be nearly useless ON PURPOSE. Losing the pogo is supposed to be close to fatal, and
	-- the heave is a last scrabble rather than a second mode of travel. A full-charge pump on the
	-- stick clears about ten studs; a full-charge heave off it clears under one. Enough to flop
	-- over a lip or out from under an edge if you are lucky, never enough to get around.
	scramble = {
		-- Slower to wind up than the pogo's 0.42, because he is heaving with his whole body rather
		-- than loading a spring, and the delay is most of what makes it feel desperate.
		chargeTime = 0.6,
		-- Upward speed, studs/s, at FULL charge.
		--
		-- TUNED AGAINST MEASUREMENT, not against the formula, because the formula lies here. A
		-- clean body thrown at v rises v^2/2g, but this is a floppy ragdoll lying on the floor:
		-- much of the impulse goes into limbs swinging and the torso rotating rather than into
		-- lifting him, and the loss grows with the speed. Measured: 19 gave about 1.0 stud and 30
		-- gave about 1.35, both well under their 0.9 and 2.3 predictions.
		--
		-- 40 lands him around 2.5 studs in practice -- against 11.4 for a charged pogo pump, so
		-- roughly a fifth of it. Worth pressing, and still nowhere near a way to get around: a
		-- well cell is 6 studs, so no amount of heaving will climb a block.
		jerkSpeed = 40,
		-- Floor, as a fraction of jerkSpeed, so an untimed tap is worth almost nothing (about six
		-- centimetres of lift) and holding to the top is worth having.
		jerkBaseScale = 0.3,
		-- Gap between heaves. Without it the jerk becomes a hover, which is the one thing it must
		-- never be.
		cooldown = 0.45,
	},

	limb = {
		-- AUTHORITY COMES FROM INTEGRITY, NOT FROM A COUNT. These used to be lookup tables indexed
		-- by how many arms and legs were attached, which stopped having an answer the moment bones
		-- started coming off one at a time: an arm missing only its hand is neither two arms nor
		-- one. Integrity is the fraction of a limb kind still attached, weighted by how much each
		-- bone matters (see Config/Damage.segmentCost), so a lost hand costs a little and a lost
		-- thigh costs a lot.
		--
		--   lean authority  = leanFloor  + (1 - leanFloor)  * armIntegrity
		--   drive authority = driveFloor + (1 - driveFloor) * legIntegrity
		--
		-- The floors reproduce the old end points almost exactly -- one whole arm gone used to give
		-- 0.48 lean and now gives 0.50, one leg used to give 0.58 drive and now gives 0.61 -- so
		-- this is a change of model rather than a retune.
		--
		-- leanFloor is zero: with nothing left to hold the bars you have no business steering.
		leanFloor = 0.0,
		-- driveFloor is not, because with no legs at all you can still heave with your body. Weak,
		-- slow, and very funny.
		driveFloor = 0.22,
		-- Bias torque at FULL one-sided loss, scaled by how lopsided the damage actually is. Lose
		-- a piece of each side and these cancel, which is correct -- you are badly hurt but even.
		sagTorque = 420,
		skewTorque = 280,
		-- Righting is your own body fighting the fall, so damage costs you that too. Floor is
		-- non-zero because your feet are still on the pegs even with no arms left.
		rightingFloor = 0.35,
		-- Missing legs means less to push the footbar with, so the pump is slower to build. Applied
		-- in proportion to lost leg integrity, on top of the general slowdown that falling
		-- functionality causes -- two different reasons to be slow, and both should bite.
		noLegChargeScale = 1.9,
	},

	-- ---- Grip ---------------------------------------------------------------------------------
	-- Hands are held to the handle by force-limited springs; all the give comes from those plus the
	-- arm joints' tone. Losing the last arm destroys the remaining grip and you part company.
	regripDelay = 0.75,
	remountRange = 9,

	-- ---- Plane --------------------------------------------------------------------------------
	-- Damping applied to any residual out-of-plane drift on the rider's own parts.
	planeDriftDamping = 0.18,

	-- Coyote window where a pump still registers just after leaving the ground.
	bounceGraceTime = 0.09,
	-- How far below the pad we probe for ground.
	groundProbeDepth = 1.1,
}
