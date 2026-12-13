--!strict
-- Body poses, in degrees per joint.
--
-- WHY THIS FILE EXISTS: an AnimationConstraint joint is always trying to reach a target pose
-- (its `Transform`). With no animation playing, that target is the rest pose and never changes,
-- so the rider stands there like a mannequin no matter what happens to him. Driving these poses
-- into the joints is what makes the body visibly bend, brace, curl and flail.
--
-- Because the joints are force-based (IsKinematic = false), a pose is a REQUEST, not a command.
-- The rider pulls toward it with limited torque, so an impact overpowers him and a dead limb
-- ignores it entirely. That is the Happy Wheels look: a body constantly fighting to hold a shape
-- and constantly losing.
--
-- Axis convention: X is the pitch axis on R15 limbs -- the forward/back swing of a shoulder or
-- hip, and the bend of an elbow or knee. Positive X swings a limb FORWARD. Y is twist, Z is the
-- sideways splay. Most of what we need is pitch.
--
-- THE RIDE POSE IS DERIVED, NOT TASTED. Config/Pogo places the handlebar and pegs at measured
-- points; these angles are the arm and leg angles that actually reach them, worked out from the
-- measured R15 rig (arm reach 1.595, leg reach 1.915, shoulder pivot +-1.30/+0.835, hip pivot
-- +-0.45/-0.715). Pose and geometry have to agree: if the pose asks for a shape that does not put
-- his hands where the bar is, the grip springs and the joint servos spend every frame fighting
-- each other and he judders in place.

export type JointPose = { x: number?, y: number?, z: number? }
export type Pose = { [string]: JointPose }

return {
	-- Blend rate toward a newly selected pose, in pose-units per second. Low enough that a
	-- change of pose reads as the body moving, not as a snap between two mannequins.
	blendRate = 7.5,

	-- DISMOUNTED, the blend is the movement. Flipping between the two scramble shapes is the only
	-- way a downed rider shifts his own weight along the floor, so a leisurely blend is not a
	-- stylistic choice -- it is the difference between throwing himself and oozing. Fast enough to
	-- read as a convulsion rather than a transition.
	scrambleBlendRate = 26,

	poses = {
		-- RIDING, AND IT IS A CROUCH. The Happy Wheels pogo rider is not stood upright on his
		-- stick, he is folded over it: knees deeply bent, hips low, chest hunched down to the bars,
		-- arms reaching forward with about 35 degrees of elbow. An earlier pass had him at 53 degrees
		-- of knee, which is a man standing with soft legs, not a man crouching on a pogo.
		--
		-- The crouch also pre-loads him: his legs are already folded, so a landing has somewhere to
		-- compress TO instead of arriving at a straight leg and jarring.
		ride = {
			Waist = { x = 18 },
			Neck = { x = -12 },
			LeftShoulder = { x = 50, z = -9 },
			RightShoulder = { x = 50, z = 9 },
			LeftElbow = { x = 32 },
			RightElbow = { x = 32 },
			LeftHip = { x = 52 },
			RightHip = { x = 52 },
			LeftKnee = { x = -86 },
			RightKnee = { x = -86 },
		},

		-- Crouched on a charged pump: knees folded right up, hunched over the bars, coiled and
		-- obviously loading. Held while the input is held, which is the charge made visible on the
		-- body at the same moment the spring visibly sinks under him.
		charge = {
			Waist = { x = 34 },
			Neck = { x = 36 },
			LeftShoulder = { x = 62, z = -12 },
			RightShoulder = { x = 62, z = 12 },
			LeftElbow = { x = 54 },
			RightElbow = { x = 54 },
			LeftHip = { x = 72 },
			RightHip = { x = 72 },
			LeftKnee = { x = -112 },
			RightKnee = { x = -112 },
		},

		-- The kick at the top of a pump: legs driven straight, body thrown open. The biggest single
		-- change of shape in the set, because this is the frame the player should SEE the jump in.
		drive = {
			Waist = { x = -12 },
			Neck = { x = -34 },
			LeftShoulder = { x = 40, z = -6 },
			RightShoulder = { x = 40, z = 6 },
			LeftElbow = { x = 12 },
			RightElbow = { x = 12 },
			LeftHip = { x = 10 },
			RightHip = { x = 10 },
			LeftKnee = { x = -18 },
			RightKnee = { x = -18 },
		},

		-- ABSORBING A LANDING. The deepest crouch in the set: hips dropping right down, knees folded
		-- past the charge, chest pitched over the bars, elbows collapsing. Driven on contact in
		-- proportion to how hard he came down, so a long fall visibly squashes him and a hop barely
		-- registers. Because the pose is only a request, a big drop overpowers him and he folds PAST
		-- this before fighting his way back up -- that is the weight of gravity reading on the body.
		land = {
			Waist = { x = 42 },
			Neck = { x = 44 },
			LeftShoulder = { x = 70, z = -14 },
			RightShoulder = { x = 70, z = 14 },
			LeftElbow = { x = 66 },
			RightElbow = { x = 66 },
			LeftHip = { x = 84 },
			RightHip = { x = 84 },
			LeftKnee = { x = -120 },
			RightKnee = { x = -120 },
		},

		-- ---- Dismounted locomotion -------------------------------------------------------------
		-- Off the stick you are not dead, you are a worm. There are exactly TWO shapes, and
		-- alternating them is the whole of your movement: no steering, no rolling, no stick. Flip
		-- between them and you shuffle along the floor, slowly and ridiculously.
		--
		-- THE ANGLES BELOW ARE MEASURED, NOT REASONED. The first attempt assumed straight up was
		-- -90, which was wrong by a quarter turn and put the arms DOWN and BEHIND him -- the
		-- opposite of what was wanted. Probing the rig for where a bone actually ends up:
		--
		--   a limb reaches an elevation of about (|angle| - 96) degrees above the shoulder or hip
		--   positive angles swing it round the FRONT, negative ones round the BACK
		--
		-- So 96 is roughly horizontal, and anything under that is still below the joint. Both
		-- shapes now ask for 140, putting the arms about 44 degrees clear above the shoulders --
		-- forward in one shape, back in the other. The shoulder stop had to be widened from 135 to
		-- 155 to allow it; see Config/Ragdoll's socketLimits.

		-- CONTRACTED: the bridge. Arms bent back behind the head, knees folded, and the spine
		-- arched the WRONG way -- chest thrown up and open, like a volleyball spiker cocked at the
		-- top of a jump just before the strike. It is the opposite of curling into a ball, which
		-- is what this pose used to be: a tucked ball reads as a man protecting himself, and an
		-- arch reads as a man loading up to throw himself somewhere.
		curl = {
			-- A REAL BRIDGE, not a flat arch. Lying on his back, this has to drive his own torso
			-- clear of the floor: head and shoulders planted at one end, feet planted at the
			-- other, daylight under his back. That needs all three of a hard spinal arch, hip
			-- extension to push the pelvis up, and knees folded far enough to get the feet back
			-- underneath him -- drop any one of them and he just lies there arching.
			-- Hard enough to pick his own hips up off the floor, but no harder: the lift saturates.
			-- Measured clearance under the pelvis was 0.59 studs at -52 and 0.54 at -70, so arching
			-- further only rotates his chest, it does not raise him -- how high the pelvis gets is
			-- set by the LEGS, with his feet planted and his thighs angled, not by the spine. -60
			-- takes the most visible arch that is not fighting the stop for nothing.
			Waist = { x = -60 },
			-- Head tipped right back so the CROWN takes weight: that is the top anchor, and at -42
			-- it was not reaching the floor at all -- measured 0.72 studs clear of it.
			Neck = { x = -62 },
			-- Above the shoulders and BEHIND, so they plant behind his head and press.
			LeftShoulder = { x = -146, z = -16 },
			RightShoulder = { x = -146, z = 16 },
			-- MOSTLY STRAIGHT, not folded up. Folded at 104 the arms were decoration: the
			-- forearms hung in the air and carried nothing, so the arch lifted his pelvis (+0.56
			-- over the chest, measured) while his chest stayed flat on the floor. Opening the
			-- elbow puts the forearms ON the ground behind his head, where they can actually prop
			-- his shoulders up -- which is the difference between arching and bridging.
			LeftElbow = { x = 58 },
			RightElbow = { x = 58 },
			-- Hip extension is what actually lifts him. Stop is 70.
			LeftHip = { x = -58 },
			RightHip = { x = -58 },
			-- Shins folded hard so the feet come back under the hips to push from.
			LeftKnee = { x = -104 },
			RightKnee = { x = -104 },
		},

		-- EXTENDED: everything thrown open and straight, the opposite of the bridge in every joint.
		-- Arms above the shoulders and out IN FRONT of him, legs straight as if standing.
		extend = {
			Waist = { x = -8 },
			Neck = { x = -12 },
			-- Positive, so they swing round the front and finish above the shoulder line.
			LeftShoulder = { x = 140, z = -10 },
			RightShoulder = { x = 140, z = 10 },
			-- Straight: an extended arm has no bend in it.
			LeftElbow = { x = 0 },
			RightElbow = { x = 0 },
			-- Standing-straight legs, rocked 15 degrees back.
			LeftHip = { x = -15 },
			RightHip = { x = -15 },
			LeftKnee = { x = 0 },
			RightKnee = { x = 0 },
		},

		-- Nothing held: loose, slightly slumped. Not limp -- a conscious body doing nothing.
		slack = {
			Waist = { x = 12 },
			Neck = { x = 8 },
			LeftShoulder = { x = 16, z = -8 },
			RightShoulder = { x = 16, z = 8 },
			LeftElbow = { x = 22 },
			RightElbow = { x = 22 },
			LeftHip = { x = 14 },
			RightHip = { x = 14 },
			LeftKnee = { x = -24 },
			RightKnee = { x = -24 },
		},
	},

	-- ---- LEANING, ON THE BODY ------------------------------------------------------------------
	-- Steering in Happy Wheels is not just the stick rotating -- the RIDER visibly does something
	-- different in each direction, and it is the body that tells you which way you are committing.
	-- He faces right always, so:
	--
	--   lean LEFT  (back)    he throws his weight AWAY from the stick. His hands stay on the bars,
	--                        so as his chest goes back his arms are pulled out straight, his back
	--                        arches, his chin comes up and his legs straighten as he hangs off it.
	--   lean RIGHT (forward) he PUNCHES the bars away from him. Arms drive straight out, chest
	--                        folds down over the stick, head drops, knees fold deeper as he drives
	--                        the top of the stick forward -- which is what tips it right.
	--
	-- These are DELTAS in degrees, added on top of whatever base pose is running and scaled by how
	-- hard the lean is held. Deltas rather than poses of their own because leaning has to combine
	-- with riding, charging, landing and kicking -- you steer while you do all of those, and a
	-- separate pose per combination would be twenty poses that all have to agree with each other.
	leanOverlay = {
		-- Pulling away from the stick: arms out straight, spine arched back.
		back = {
			Waist = { x = -34 },
			Neck = { x = -34 },
			LeftShoulder = { x = 20, z = -6 },
			RightShoulder = { x = 20, z = 6 },
			LeftElbow = { x = -24 },
			RightElbow = { x = -24 },
			LeftHip = { x = -16 },
			RightHip = { x = -16 },
			LeftKnee = { x = 22 },
			RightKnee = { x = 22 },
		},

		-- Pushing the stick over: arms punched straight, folded down over the bars.
		--
		-- THESE WERE DOUBLED, because leaning right looked identical to doing nothing. The reason
		-- is that these are deltas on top of the base pose, and the base pose is ALREADY a crouch
		-- hunched forward over the bars (ride has Waist +18). So +24 of extra fold was a small
		-- change to a shape that was mostly there, while leaning back is -34 from +18, which
		-- swings him 52 degrees through vertical from hunched to arched. One read as a dramatic
		-- change and the other barely read at all, even though the numbers looked comparable.
		--
		-- Going the other way has to be just as big a change, so he now folds right down over the
		-- stick: chest low, head dropped, knees deep, arms driving the bars away.
		forward = {
			Waist = { x = 48 },
			Neck = { x = 54 },
			LeftShoulder = { x = -24, z = -4 },
			RightShoulder = { x = -24, z = 4 },
			LeftElbow = { x = -40 },
			RightElbow = { x = -40 },
			LeftHip = { x = 30 },
			RightHip = { x = 30 },
			LeftKnee = { x = -36 },
			RightKnee = { x = -36 },
		},
	},
}
