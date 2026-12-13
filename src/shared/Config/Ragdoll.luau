--!strict
-- Ragdoll via the Avatar Joint Upgrade. R15 characters already ship 15 AnimationConstraints and
-- 14 BallSocketConstraints, so we create nothing: we flip IsKinematic to false and treat
-- AngularStrength/MaxTorque as MUSCLE TONE.
--
-- This is the whole trick. The Animator keeps writing a target pose every frame; a force-based
-- joint only *tries* to reach it, within MaxTorque. So the rider actively holds himself together
-- and a hard enough hit overpowers him. That is the Happy Wheels feel -- not limp, but losing.
--
-- Three states per joint:
--   toned    -> alive, fighting to hold the pose
--   limp     -> broken but still attached; the limb dangles and drags
--   detached -> constraint + ball socket disabled; the limb comes off

return {
	-- Verified against a live R15 rig. `Root` is easy to miss and matters: it is the ONE joint
	-- with no BallSocketConstraint behind it, so it must stay kinematic. Made force-based with
	-- MaxForce 0 and no socket, nothing holds HumanoidRootPart to LowerTorso and the root --
	-- which the camera follows -- simply drifts away from the body.
	joints = {
		"Root", "Waist", "Neck",
		"LeftShoulder", "LeftElbow", "LeftWrist",
		"RightShoulder", "RightElbow", "RightWrist",
		"LeftHip", "LeftKnee", "LeftAnkle",
		"RightHip", "RightKnee", "RightAnkle",
	},

	jointGroup = {
		Root = "torso", Waist = "torso", Neck = "neck",
		LeftShoulder = "arm", LeftElbow = "arm", LeftWrist = "arm",
		RightShoulder = "arm", RightElbow = "arm", RightWrist = "arm",
		LeftHip = "leg", LeftKnee = "leg", LeftAnkle = "leg",
		RightHip = "leg", RightKnee = "leg", RightAnkle = "leg",
	},

	-- Engine defaults are AngularStrength 1, AngularDamping 1, MaxTorque 3000, MaxForce 0.
	-- MaxForce stays 0: ball sockets hold joints together, these only supply rotation.
	--
	-- STRENGTH IS A FREQUENCY, NOT A PERCENTAGE: AngularStrength = f / 60 Hz. The first pass used
	-- 0.85 to 1.45, i.e. joints tracking their target at 51-87 Hz, which is so stiff the body
	-- cannot visibly bend -- it reads as a mannequin welded to the stick, and no amount of impact
	-- makes it flex. These values sit at 7-21 Hz: firm enough to hold a shape, soft enough that
	-- you can SEE him straining, absorbing landings and getting overpowered.
	--
	-- Torso stays stiffest because the docs warn a joint at the root of a chain under-sees the
	-- mass hanging off it and will oscillate otherwise.
	-- STRENGTH vs TORQUE do different jobs, and getting either wrong looks identical from outside
	-- -- a rider who will not move:
	--   AngularStrength = how hard the joint tracks its target pose. It is a frequency, f/60 Hz.
	--   MaxTorque       = the ceiling on force it may use to get there.
	--
	-- These limbs are not free-hanging: they hold a stick and carry a torso, so moving one means
	-- moving the rider's whole weight. MEASURED in-engine, driving a 70-degree elbow target and
	-- reading the angle the arm actually reached (178 = dead straight, 142 = what a rigid joint
	-- achieves, so 142 is the ceiling):
	--
	--     strength 0.5  torque  7000  ->  178   nothing happens at all
	--     strength 0.8  torque 15000  ->  161
	--     strength 1.2  torque 25000  ->  154
	--     strength 1.6  torque 35000  ->  149
	--     strength 2.2  torque 50000  ->  147   diminishing returns
	--
	-- Two earlier passes sat at the dead end of that table -- 0.85-1.45 strength but only
	-- 2600-5200 torque, then 0.22/1500 -- and in both the pose was requested every frame and
	-- silently never happened. The rider stood there rigid while being told to crouch.
	--
	-- These values sit near the knee of the curve: enough authority to actually move himself,
	-- soft enough to keep visible give. Legs are strongest -- they carry him and drive every pump.
	-- Sat at the top of the measured range: a rider on the floor has to fold his limbs against
	-- his own weight AND the ground, which is the hardest case and the one the dismounted
	-- scramble lives in. Below this the pose is requested and only partly reached.
	-- NO TRUNK SERVO. There was a `trunk` block here feeding an AlignOrientation that held his
	-- chest to the stick's angle. It is gone, and the measurement is worth keeping: with it the rig
	-- was at 82.9 degrees of lean one second after spawning, and without it 3.4 degrees. An external
	-- servo between his chest and the stick has authority over the whole rig's balance; his own
	-- joint tone does not, because an internal torque conserves momentum. Posture lives in `tone`
	-- below, and dying is just dropping `tone` to `dead`.

	-- ---- Joint range of motion -------------------------------------------------------------
	-- THE LIMITS SHIP CLOSED. Every BallSocketConstraint on a stock R15 rig is set up for a polite
	-- animated avatar, not a ragdoll, and MEASURED on this install they are tight enough to refuse
	-- most of what this game asks for before any servo gets a say:
	--
	--   joint      shipped swing / twist      what it means
	--   Neck        45 deg / +-40             the head can barely nod; it can never reach the floor
	--   Waist       20 deg / -40..20          the spine is practically rigid -- no arch, no fold
	--   Hip         40 deg / -5..80           the `land` crouch asks for 84 and gets clipped
	--   Knee         5 deg / -120..-5         the `land` crouch sits exactly on the wall
	--   Ankle       10 deg / +-10             the foot cannot roll at all under a crouch
	--
	-- So the deep crouch and the arching lean were impossible as geometry, whatever the poses said.
	-- These are opened up to ragdoll ranges. They stay ENABLED, though: with limits off entirely the
	-- limbs invert through themselves and the rig reads as broken rather than loose.
	--
	-- Both the swing cone AND the twist range are widened on every joint, because which of the two
	-- carries a given bend depends on how the engine happened to orient that joint's attachments --
	-- the elbow, for instance, does its bending on TWIST (5..120) and uses the cone only for play.
	-- Widening both means a pose can never be silently clamped by the axis we did not expect.
	socketLimits = {
		-- The head is the showpiece. 95 degrees of swing lets it fold right down past his shoulders
		-- and hit the ground when he goes over, which is the single most visible piece of ragdoll on
		-- the rig and the thing a Happy Wheels player is actually watching for.
		Neck = { upperAngle = 95, twistLower = -75, twistUpper = 75 },
		-- Enough spine to arch backwards when he leans away from the stick and to fold over the bars
		-- when he leans into it. Both of those are lean overlay poses that were being refused.
		-- Widened from 45 to 75 for the dismounted BRIDGE. Arching hard enough to lift his own
		-- weight off the floor needs far more spine than leaning on the stick ever did. Note which
		-- end comes up: with his shoulders and head planted and NO HANDS to press with -- losing
		-- both is the only way to come off the stick -- the arch has to raise his PELVIS, so this
		-- is the only joint in the body that can open a gap under him at all.
		Waist = { upperAngle = 75, twistLower = -60, twistUpper = 50 },
		-- Widened from 135 to 155 so the scramble can put his arms genuinely ABOVE the shoulder
		-- line. Measured: an arm reaches an elevation of roughly (angle - 96) degrees, so 135 only
		-- just cleared horizontal and anything asking for more was silently clamped.
		LeftShoulder = { upperAngle = 155, twistLower = -100, twistUpper = 100 },
		RightShoulder = { upperAngle = 155, twistLower = -100, twistUpper = 100 },
		-- Lower bound just past zero, not at it: an arm punched straight for the forward lean needs
		-- to reach full extension, and a hair beyond stops it jamming against its own limit.
		LeftElbow = { upperAngle = 35, twistLower = -5, twistUpper = 145 },
		RightElbow = { upperAngle = 35, twistLower = -5, twistUpper = 145 },
		LeftWrist = { upperAngle = 50, twistLower = -40, twistUpper = 40 },
		RightWrist = { upperAngle = 50, twistLower = -40, twistUpper = 40 },
		LeftHip = { upperAngle = 70, twistLower = -35, twistUpper = 115 },
		RightHip = { upperAngle = 70, twistLower = -35, twistUpper = 115 },
		LeftKnee = { upperAngle = 20, twistLower = -140, twistUpper = 5 },
		RightKnee = { upperAngle = 20, twistLower = -140, twistUpper = 5 },
		LeftAnkle = { upperAngle = 35, twistLower = -40, twistUpper = 40 },
		RightAnkle = { upperAngle = 35, twistLower = -40, twistUpper = 40 },
	},

	-- ---- Collision -------------------------------------------------------------------------
	-- A stock R15 rig has CanCollide FALSE on the head and every limb -- measured, all sixteen
	-- parts. Only the two torso halves and the root box collide. So a ragdoll built on a stock rig
	-- has a head that passes straight through the floor, arms that sweep through walls and legs that
	-- never catch on anything: it reads as a cloth doll, not a body. Turning these on is what lets
	-- his head actually bend down and SLAM into the ground, which is the moment the whole comedy
	-- hangs on.
	--
	-- The root box has to go the other way. HumanoidRootPart is a 1.8-cube sitting inside his hips
	-- and physically overlapping both torso halves and both thighs; with the limbs non-colliding
	-- that never mattered, but switch them on and it fights his own legs every frame. The torso
	-- halves carry his collision instead.
	--
	-- Parts that share a joint always overlap at that joint, so every connected pair gets a
	-- NoCollisionConstraint, derived from the rig's own joint graph rather than a hand-written list
	-- so it stays correct if the rig ever changes.
	collision = {
		rootCanCollide = false,
		limbsCanCollide = true,
		-- Pairs that do not share a joint but still sit close enough to grind. Upper limbs against
		-- the far torso half, and the head against the shoulders when the arms come up.
		extraExempt = {
			{ "LeftUpperArm", "LowerTorso" }, { "RightUpperArm", "LowerTorso" },
			{ "LeftUpperLeg", "UpperTorso" }, { "RightUpperLeg", "UpperTorso" },
			{ "LeftUpperArm", "Head" }, { "RightUpperArm", "Head" },
			{ "LeftUpperLeg", "RightUpperLeg" },
		},
		-- The body needs grip on the floor or the dismounted curl/extend scramble just polishes it.
		friction = 1.1,
		frictionWeight = 6,
		elasticity = 0.05,
	},

	tone = {
		-- Now that no closed force loop exists (see `trunk` above and Config/Pogo's reaction split),
		-- these no longer have to be throttled for stability -- the previous pass cut them hard
		-- because stiff servos sitting in a loop with the hand and foot pins PUMPED energy and the
		-- rig cartwheeled at 7 rad/s untouched. With the loop open, tone can be set for LOOK.
		--
		-- Legs are the strongest: with nothing welded, his whole 10.9 mass now stands on his own
		-- knees, and they also drive every pump. Below about 24000 he slowly folds under his own
		-- weight and ends up sitting on the pegs.
		--
		-- The NECK is deliberately the loosest joint in the body, far looser than anything else here.
		-- A firm neck holds the head in place and the head is then just a hat; a loose one lets it
		-- whip on every impact, swing down past his shoulders and hit the floor when he goes over.
		-- That is the single most visible piece of ragdoll on the whole rig.
		--
		-- It was 0.35 / 2600, and that was TOO loose to steer at all. Measured against the other
		-- joints over a twelve-second ride: the elbow was asked for 32 degrees and reached 17.2
		-- (54%), the spine asked 18 and reached 12.6 (70%), and the neck asked -4 and reached
		-- -0.1 -- two and a half per cent. The head did not move at any point in the whole run.
		-- At 0.65 / 5200 he can look where he is going and snap his head on impact, while still
		-- being far and away the loosest joint in the rig (arms and legs sit at 1.00-1.30 and
		-- 15000-26000), so it is still the first thing to flail and the thing that flails most.
		torso = { angularStrength = 1.00, angularDamping = 1.50, maxTorque = 16000 },
		neck = { angularStrength = 0.65, angularDamping = 0.90, maxTorque = 5200 },
		arm = { angularStrength = 1.00, angularDamping = 1.35, maxTorque = 15000 },
		leg = { angularStrength = 1.30, angularDamping = 1.45, maxTorque = 26000 },
	},

	-- Broken but attached. Not fully zero: a trace of damping stops dead limbs buzzing.
	limp = { angularStrength = 0, angularDamping = 0.35, maxTorque = 0 },

	-- Fully limp, used on death before the body settles.
	dead = { angularStrength = 0, angularDamping = 0.25, maxTorque = 0 },

	-- Break metric is the one-frame change in a limb's speed, in studs/s -- "slightest overboard
	-- in velocity". Mass-independent so it stays readable while tuning.
	breakDeltaV = {
		neck = 118,
		torso = 240,
		arm = 150,
		leg = 182,
	},

	-- Ignore micro-jitter; only genuine impacts are considered.
	minImpactDeltaV = 55,
	-- Per-joint cooldown so one impact cannot break the same joint repeatedly.
	breakCooldown = 0.35,

	-- A broken joint dangles this long before the limb is allowed to come off, so a break reads
	-- as a break rather than an instant pop.
	limpBeforeDetach = 0.45,
	detachedLifetime = 7,

	-- ---- Segments -----------------------------------------------------------------------------
	-- ONE SEGMENT PER BONE, not one per limb. Each entry is a single part and the joint that holds
	-- it on, so an arm can be lost at the shoulder, the elbow or the wrist and those are three
	-- different injuries with three different costs. The old model had five limbs, each of which
	-- came off whole at its root joint, which meant a forearm could never be taken off on its own.
	--
	-- `kind` is what the segment is FOR, which is how movement authority is worked out:
	--   arm  -> grip. These hold you to the handle.
	--   leg  -> drive. These pump the spring.
	--   head -> fatal.
	-- `grip`/`stance` mark the segment that physically holds the stick on that side, so losing it
	-- (or anything above it) is what destroys the hold.
	segments = {
		Head = { joint = "Neck", part = "Head", kind = "head", side = "" },

		LeftUpperArm = { joint = "LeftShoulder", part = "LeftUpperArm", kind = "arm", side = "Left" },
		LeftLowerArm = { joint = "LeftElbow", part = "LeftLowerArm", kind = "arm", side = "Left" },
		LeftHand = { joint = "LeftWrist", part = "LeftHand", kind = "arm", side = "Left", grip = true },
		RightUpperArm = { joint = "RightShoulder", part = "RightUpperArm", kind = "arm", side = "Right" },
		RightLowerArm = { joint = "RightElbow", part = "RightLowerArm", kind = "arm", side = "Right" },
		RightHand = { joint = "RightWrist", part = "RightHand", kind = "arm", side = "Right", grip = true },

		LeftUpperLeg = { joint = "LeftHip", part = "LeftUpperLeg", kind = "leg", side = "Left" },
		LeftLowerLeg = { joint = "LeftKnee", part = "LeftLowerLeg", kind = "leg", side = "Left" },
		LeftFoot = { joint = "LeftAnkle", part = "LeftFoot", kind = "leg", side = "Left", stance = true },
		RightUpperLeg = { joint = "RightHip", part = "RightUpperLeg", kind = "leg", side = "Right" },
		RightLowerLeg = { joint = "RightKnee", part = "RightLowerLeg", kind = "leg", side = "Right" },
		RightFoot = { joint = "RightAnkle", part = "RightFoot", kind = "leg", side = "Right", stance = true },
	},

	-- ---- Chains -------------------------------------------------------------------------------
	-- Each limb, listed PROXIMAL FIRST. This single ordering does three jobs, which is why it is
	-- here rather than being three separate tables that could disagree:
	--
	--   1. CASCADE. Break a segment and everything after it in its chain comes off too -- snap an
	--      elbow and the forearm leaves with the hand still attached to it. Without this, a severed
	--      elbow would leave a hand floating where the wrist used to be.
	--   2. COSTING. Only the FIRST missing segment in a chain is charged (see Config/Damage), so
	--      one arm off at the shoulder is one injury, not three.
	--   3. HOLDS. Losing anything at or above the hand destroys that side's grip, because the hand
	--      is no longer connected to the body that was hanging off it.
	chains = {
		head = { "Head" },
		leftArm = { "LeftUpperArm", "LeftLowerArm", "LeftHand" },
		rightArm = { "RightUpperArm", "RightLowerArm", "RightHand" },
		leftLeg = { "LeftUpperLeg", "LeftLowerLeg", "LeftFoot" },
		rightLeg = { "RightUpperLeg", "RightLowerLeg", "RightFoot" },
	},

	-- Losing your head is fatal. Losing everything else only changes how you move -- until the
	-- functionality it costs you runs out, which is the slow way to die of the same thing.
	headLossIsFatal = true,

	-- ---- Crush --------------------------------------------------------------------------------
	-- Crush is a GRID verdict, so all of this is the scripted reaction to a decision already made
	-- rather than anything the physics works out for itself. See server/Rig/CrushReaction.
	crushSquashScale = 0.18,
	crushSquashTime = 0.12,
	crushDisablesCollision = true,
	-- How many segments are thrown clear. The whole point of a crush is that it is unsurvivable and
	-- obvious, so it takes limbs off rather than quietly setting a flag -- but not ALL of them, or
	-- there is no body left to read as a body.
	-- NOTE: there is deliberately NO "share of the body" threshold for a crush. One was tried and
	-- removed -- a standing rider occupies only two or three cells, so any such threshold collapses
	-- to "one cell kills" and the injury case can never happen. VerdictService decides on WHAT a
	-- piece caught instead: torso or head is fatal, limbs are torn off. That does not depend on
	-- cell size, so it cannot rot the next time the grid is rescaled.

	-- How many pieces a crush throws. 13 is everything there is -- both hands, both feet, all four
	-- lower bones, all four upper bones, and the head -- so a crush takes him completely apart
	-- rather than removing a tidy four limbs and leaving a mannequin.
	--
	-- This MUST stay at least as long as CrushReaction's SCATTER_ORDER, which ends with the head:
	-- a lower number silently truncates that list from the end, and the head is what the camera
	-- follows through the whole thing.
	crushDetachCount = 13,
	-- Studs/s given to each piece that leaves, away from the crush. Scaled by how square the hit
	-- was, so a glancing crush scatters less than a direct one.
	crushScatterSpeed = 82,
	-- Upward share of that, so pieces arc instead of sliding away along the floor.
	crushScatterLift = 0.55,
	-- Spin given to each piece, rad/s, so they tumble rather than gliding.
	crushScatterSpin = 14,
	-- How long thrown debris passes through things, so it can escape the slab that just landed on
	-- it. A crushed limb starts INSIDE an anchored piece; solid, it cannot go anywhere at all.
	-- Seconds a thrown limb is allowed through geometry, so it can escape the slab it is buried
	-- inside instead of being held in place by it.
	--
	-- WAS 0.35, AND THAT IS WHY LIMBS FELL THROUGH THE FLOOR. They leave at over 90 studs/s, so a
	-- third of a second of free passage is thirty studs of travel -- straight down through the
	-- well and out of the world. It only has to clear one cell, which takes a couple of frames.
	crushDebrisGhostTime = 0.06,
}
