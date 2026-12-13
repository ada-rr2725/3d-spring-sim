--!strict
-- FUNCTIONALITY: one number, 0 to 100, for how much of a rider still works.
--
-- Everything that can go wrong with a body feeds this single scalar, and everything that depends
-- on how wrecked he is reads it back. That is the point of it: without a scalar, "slower roll when
-- hurt" and "no pump with no legs" and "dead when decapitated" are three unrelated special cases
-- scattered across three modules, and they drift apart. With one, they are one rule read three
-- ways, it replicates as a single attribute, and the HUD has something honest to draw.
--
-- SEGMENT BY SEGMENT, NOT LIMB BY LIMB. A rider does not lose "an arm", he loses an arm at the
-- shoulder, or a forearm at the elbow, or just a hand. Each of those is a different injury and
-- costs differently, which is most of what makes dismemberment read as damage rather than as a
-- state flag.
--
-- HOW A COST IS CHARGED. Each break charges the cost of the segment that broke, and nothing for
-- the pieces that come off below it -- a break at the shoulder already means losing the whole arm,
-- so charging the elbow and wrist again would be counting the same arm three times. The cost is
-- therefore read off the MOST PROXIMAL missing segment in each chain. See Ragdoll.chains.
--
-- THE BLEED. Every injury has two parts: a drop the instant it happens, and a slower leak after
-- it, which is the "his arm came off and now he is losing blood" of the brief. The leak is
-- BOUNDED -- it runs for `bleed` points at `bleedRate` a second and then stops -- and that bound
-- is a deliberate design decision, not an oversight:
--
--   An unbounded leak turns every injury into a death sentence on a timer. Lose an arm at
--   twenty seconds and you die at a fixed moment no matter how well you then play, which throws
--   away the comeback and contradicts the rule this game was built on -- that losing a limb is a
--   MOBILITY SETBACK, not an elimination. Bounded, one injury leaves you permanently worse and
--   briefly panicking; several stack their way past zero and finish you. One arm settles at 62,
--   both arms at 24 and off the stick, both arms and a leg is dead.
--
-- Set bleedToDeath below if you want the other game: it makes every leak unbounded.

return {
	maxFunctionality = 100,
	-- At or below this he is gone. Kept as a knob rather than a literal zero so a "last legs"
	-- state could be carved out later without hunting for comparisons.
	deathAt = 0,

	-- Set true and every bleed runs forever instead of stopping at its own budget, so any
	-- untreated injury eventually kills. See the note above before switching this on.
	bleedToDeath = false,

	-- Cost per segment. `immediate` is charged the moment it detaches; `bleed` is the further total
	-- it leaks away afterwards, at `bleedRate` points a second.
	--
	-- Sized so the four-way table below comes out where the design wants it:
	--   one arm at the shoulder   100 - 20 - 18 = 62   degraded, still riding
	--   both arms at the shoulder 100 - 76      = 24   off the stick, alive, desperate
	--   one leg at the hip        100 - 24 - 20 = 56   can barely pump
	--   both legs                 100 - 88      = 12   alive, no drive at all
	--   both arms and one leg                   < 0    dead
	-- Legs cost more than arms because legs are the engine: they pump the spring. Arms are grip,
	-- and grip loss is already punished on its own by being thrown off the pogo.
	segmentCost = {
		-- Losing your head is not a cost, it is the end. Charged over the full scale so no
		-- combination of thresholds or floors can leave a headless rider walking around.
		Head = { immediate = 100, bleed = 0, bleedRate = 0 },

		LeftUpperArm = { immediate = 20, bleed = 18, bleedRate = 1.5 },
		LeftLowerArm = { immediate = 12, bleed = 10, bleedRate = 1.0 },
		LeftHand = { immediate = 6, bleed = 4, bleedRate = 0.45 },
		RightUpperArm = { immediate = 20, bleed = 18, bleedRate = 1.5 },
		RightLowerArm = { immediate = 12, bleed = 10, bleedRate = 1.0 },
		RightHand = { immediate = 6, bleed = 4, bleedRate = 0.45 },

		LeftUpperLeg = { immediate = 24, bleed = 20, bleedRate = 1.6 },
		LeftLowerLeg = { immediate = 15, bleed = 13, bleedRate = 1.1 },
		LeftFoot = { immediate = 7, bleed = 5, bleedRate = 0.5 },
		RightUpperLeg = { immediate = 24, bleed = 20, bleedRate = 1.6 },
		RightLowerLeg = { immediate = 15, bleed = 13, bleedRate = 1.1 },
		RightFoot = { immediate = 7, bleed = 5, bleedRate = 0.5 },
	},

	-- How often the bleed is applied, in seconds. Deliberately coarse: this is a slow drain, not a
	-- physics loop, and running it per frame on every rider in the well buys nothing.
	bleedTick = 0.2,

	-- ---- What falling functionality actually costs you ----------------------------------------
	-- Each is the multiplier at ZERO functionality; at 100 they are all 1.0 and the curve between
	-- is `shapeCurve`. Above 1.0 means SLOWER or LONGER, below means WEAKER.
	--
	-- These are deliberately floors rather than zeroes. A rider at 5% who physically cannot move is
	-- just a corpse that has not been told yet, and watching one is not entertainment -- he should
	-- still be able to flail, wriggle and very slowly right himself, because that is the last-ditch
	-- scrabble this game is supposed to be about.
	rollSpeedAtZero = 0.40,
	rollTorqueAtZero = 0.45,
	rollAccelAtZero = 0.40,
	chargeTimeAtZero = 2.4,
	pumpAtZero = 0.35,
	-- Bends the curve. Above 1 keeps you near full strength through the early damage and then falls
	-- away sharply, which reads far better than a straight line: the first injury should frighten
	-- you more than it slows you, and the third should be crippling.
	shapeCurve = 1.6,

	-- ---- Thresholds ---------------------------------------------------------------------------
	-- Named bands, published as an attribute so the HUD, the audio and the pose can all react to a
	-- state change rather than watching a number tick. Ordered high to low; the first one the
	-- rider is at or above wins.
	--
	-- The bands exist because a continuous curve alone is unreadable -- the player feels it but
	-- cannot name it. Crossing into "failing" is something you notice.
	bands = {
		{ at = 85, name = "whole" },
		{ at = 60, name = "hurt" },
		{ at = 35, name = "failing" },
		{ at = 0, name = "critical" },
	},

	-- ---- Head snap ----------------------------------------------------------------------------
	-- The Happy Wheels death: rolling along, the head folds over against the floor and goes. It is
	-- its own detector because the ordinary impact test cannot see it. That test watches the change
	-- in a part's SPEED, and a head being bent round while the body rolls barely changes speed at
	-- all -- the neck is being wrenched, not the head thrown.
	--
	-- So this watches the ANGLE instead, and only treats it as a kill when the neck is already past
	-- what it should bend to AND something is actually driving it there.
	-- MEASURED, not guessed. The neck's hard stop is 95 degrees (Ragdoll.socketLimits), and nine
	-- hard pogo hops with steering -- the most violent thing available outside the well -- peaked
	-- at 52.6 degrees of neck bend. So 78 sits roughly halfway between the worst real play and the
	-- joint's limit: unreachable by riding, unmistakable when the floor folds his head over.
	headSnapAngle = 78,
	-- Change in the head's speed, studs/s in one frame, required alongside that angle. Deliberately
	-- low, and safe only because it is ANDed with the angle: ordinary play produces spikes of 86
	-- all the time, but it never gets anywhere near 78 degrees of bend while doing it.
	headSnapDeltaV = 42,
	-- The head must be held past the angle this long before it counts, so whipping through a steep
	-- angle mid-flip is survivable and being folded against the floor is not.
	headSnapHold = 0.1,

	-- NOTE: there is deliberately NO separate "head slammed into something hard" threshold here.
	-- One was written at 96 studs/s and then measured out: the hardest head impact in nine hops of
	-- ordinary riding was 86.2, a 10% margin on a mechanic whose penalty is INSTANT DEATH, and
	-- falls in the well are far longer than anything the lobby can produce. It was also redundant
	-- -- Ragdoll.breakDeltaV.neck (118) already breaks a neck that gets hit hard enough, and that
	-- number has survived the whole project's play testing. Two rules, one job each: the impact
	-- rule catches heads that get HIT, the angle above catches necks that get FOLDED.
}
