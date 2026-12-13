--!strict
-- Putting the rider on the stick, and taking him off it.
--
-- THE SHAPE OF THE PROBLEM. The rider has to be held onto a stick while still being a ragdoll, and
-- those two things fight. Three earlier attempts and what each one actually did:
--
--   1. Hands AND feet AND torso pinned rigidly. Stable, and a statue: every limb became a chain
--      anchored at both ends, so the arms and legs could not change length and therefore could not
--      bend. Measured: elbows sat at 179.5 degrees, dead straight, while being told to bend to 28.
--   2. Hands and feet pinned with ball sockets, torso held by a strong orientation servo. The
--      stick, his body and the servos formed a CLOSED LOOP of stiff constraints, and the solver
--      resolved their disagreement with an enormous correction: measured sitting perfectly still
--      for eight frames, then jumping 0 -> -9.73 rad/s in ONE frame and escalating to 77 rad/s
--      while launching itself upward. Not toppling -- detonating.
--   3. Core welded to the shaft, hands gripping, legs loose. Stable and controllable, and the trade
--      was the ragdoll: hips, waist, chest and head were one rigid block with the stick, so his
--      head could not bend, could not hit the floor, and landings could not squash him.
--
-- WHAT IS HERE INSTEAD. Nothing is rigid and nothing is a hard constraint. Hands and feet are held
-- by FORCE-LIMITED AlignPositions and the chest by a weak AlignOrientation. Every hold has a force
-- ceiling, so every one of them can be OVERPOWERED -- which is the game: a block to the chest
-- should tear you off the bars. What makes this safe where attempt 2 was not is that a capped PD
-- spring cannot hand the solver a contradiction to resolve; it pulls, it runs out of force, it
-- gives up.
--
-- A WRONG TURN WORTH RECORDING. The first version of this tried to guarantee stability by removing
-- the grips' reaction force, on the theory that a one-way force breaks the loop the detonation
-- needed. It does break the loop, and it is also physically impossible: an AlignPosition with no
-- reaction is a reactionless thruster. It pulled his hand toward the bar with up to 7000 of force
-- and nothing anywhere pushed back, so it LIFTED HIM -- and his feet, pinned to the pegs with
-- reaction on, dragged the whole stick up with him until the pad hovered 11.8 studs off the floor
-- at rest. The same yank tore his left arm off during the mount. You cannot break a force loop by
-- deleting a reaction, because that creates energy out of nothing.
--
-- So grips and stances both carry reaction now, and the loop is closed and momentum-conserving.
-- The chest servo that used to be here is gone entirely; see the note further down for why it had
-- to go and what holds his posture instead.
--
-- The grip and stance TARGETS come from Config/Pogo's measured geometry, never from wherever the
-- limb happened to spawn. An earlier version recorded the hand's spawn position as the grip point,
-- which was self-satisfying and therefore perfectly stable, and meant his hands were held at his
-- hips: he gripped nothing, his arms never reached, and he read as a mannequin stood near a stick.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local PogoBuilder = require(script.Parent.PogoBuilder)
local RiderRig = require(script.Parent.RiderRig)

local P = Config.Pogo
local R = Config.Ragdoll

local RiderMount = {}

type Rider = RiderRig.Rider

local function bodyAttachment(part: BasePart, name: string, cf: CFrame): Attachment
	local existing = part:FindFirstChild(name)
	if existing and existing:IsA("Attachment") then
		existing.CFrame = cf
		return existing
	end
	local a = Instance.new("Attachment")
	a.Name = name
	a.CFrame = cf
	a.Parent = part
	return a
end

-- A hold that PULLS rather than pins. Force-limited, speed-limited, and overpowerable.
local function pullTo(
	name: string,
	from: Attachment,
	to: Attachment,
	force: number,
	responsiveness: number,
	reaction: boolean,
	parent: Instance
): AlignPosition
	local ap = Instance.new("AlignPosition")
	ap.Name = name
	ap.Attachment0 = from
	ap.Attachment1 = to
	ap.RigidityEnabled = false
	ap.ApplyAtCenterOfMass = false
	ap.MaxForce = force
	ap.MaxVelocity = P.attachMaxVelocity
	ap.Responsiveness = responsiveness
	-- Reaction must be ON for anything holding his weight, or the hold becomes a thruster. See the
	-- file header for what happened when it was not.
	ap.ReactionForceEnabled = reaction
	ap.Parent = parent
	return ap
end

function RiderMount.mount(rider: Rider)
	if rider.pogo then
		return
	end

	local origin = rider.root.Position

	-- Find the floor under the rider so the stick is stood ON the ground rather than built
	-- through it. Without this the pad spawns below the lobby floor and the whole rig sinks.
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { rider.character }
	local hit = workspace:Raycast(origin, Vector3.new(0, -80, 0), rayParams)
	local groundY = hit and hit.Position.Y or (origin.Y - 3)

	local pogo = PogoBuilder.build(CFrame.new(origin + P.mountOffset))

	-- Stand the pad on the floor, on the single play plane -- and stand it with the spring ALREADY
	-- at the length his weight will hold it at.
	--
	-- The previous version left the pad 0.15 studs clear and let it drop. That is a free fall into
	-- a spring on every spawn, and it rang: measured bouncing between 0.00 and 0.60 compression
	-- from the first frame and tipping the whole rig over inside a second. Starting at rest means
	-- there is no transient to survive.
	--
	-- The sag is computed from the ACTUAL masses rather than stored as a number, so it stays right
	-- if the rider's avatar scale or the stick's density ever changes. Mass is read part by part
	-- because the model is not in the world yet and has no assemblies to ask.
	--
	-- Only what actually PRESSES ON the spring counts. The piston and the pad hang off the bottom of
	-- it and are held up by the ground, not by the spring, so including them overstated the sag; the
	-- tube's decorative shells are massless and contribute nothing at all.
	local carried = 0
	for _, d in rider.character:GetDescendants() do
		if d:IsA("BasePart") then
			carried += d.Mass
		end
	end
	for _, d in pogo.model:GetDescendants() do
		if d:IsA("BasePart") and not d.Massless and d ~= pogo.piston and d ~= pogo.pad then
			carried += d.Mass
		end
	end
	local stroke = P.spring.freeLength - P.spring.minLength
	local sag = math.clamp(carried * workspace.Gravity / P.spring.stiffness, 0, stroke * 0.8)

	local shaftCentre = Vector3.new(
		origin.X + P.mountOffset.X,
		groundY + pogo.padBottomReach - sag,
		Config.Grid.planeZ
	)
	pogo.model:PivotTo(CFrame.new(shaftCentre))

	-- Now put the pad back on the floor. Dropping the shaft by the sag took the pad down with it,
	-- so the pad spawned BURIED -- measured 0.27 studs inside the lobby floor, and the engine's
	-- penetration resolution kicked it out hard enough to throw the rig from -7 degrees of lean to
	-- +60 in three tenths of a second. Compressing a spring means moving the PISTON up the shaft,
	-- not moving the whole stick down through the world.
	--
	-- Set both parts rather than relying on the weld to carry the pad: the model is not in the
	-- world yet, so there is no assembly for a CFrame write to move.
	local lift = Vector3.new(0, sag, 0)
	pogo.piston.CFrame = pogo.piston.CFrame + lift
	pogo.pad.CFrame = pogo.pad.CFrame + lift

	-- Face the rider down +X (screen-right) and seat him on the stick before any hold is made, so
	-- each one starts close to satisfied instead of yanking him across the room. rootAboveShaft is
	-- set so the pegs land exactly at his POSED soles, not his resting ones -- he spawns with
	-- straight legs about a third of a stud low, and the stance holds lift him into the stance.
	rider.character:PivotTo(
		CFrame.new(shaftCentre + Vector3.new(-P.mountOffset.X, P.rootAboveShaft, 0))
			* CFrame.Angles(0, math.rad(-90), 0)
	)

	-- Held still while the rider is pulled onto it. Without this, the reaction to dragging him out
	-- of his spawn pose and into the riding crouch is dumped into a free-standing stick and tips it
	-- over before anyone has touched a control. See Config/Pogo.spawnSettleTime.
	pogo.shaft.Anchored = true

	-- The owning client finds its stick by this attribute, not by a path lookup.
	pogo.model:SetAttribute("OwnerUserId", rider.player.UserId)
	pogo.model.Parent = workspace

	task.delay(P.spawnSettleTime, function()
		-- The rider may have died, respawned or been torn off the stick inside the settle window.
		if pogo.shaft.Parent and rider.pogo == pogo then
			pogo.shaft.Anchored = false
		end
	end)

	-- The rider's own parts must not collide with the stick he is riding. This matters far more now
	-- that his limbs collide with the world at all -- without it his newly solid arms and legs
	-- would be fighting the shaft every frame.
	for _, collider in pogo.colliders do
		for _, d in rider.character:GetDescendants() do
			if d:IsA("BasePart") then
				RiderRig.exempt(collider, d)
			end
		end
	end

	rider.pogo = pogo

	-- ---- Hands on the bars ------------------------------------------------------------------
	-- Pulled to the geometric grip points, so the arms have to REACH: at spawn his hands hang at
	-- his hips about 1.3 studs short of the bar, and the pull plus the ride pose's shoulder angles
	-- bring them up and forward together. The two have to agree, which is why Config/Poses derives
	-- its angles from the same measurements that place the bar.
	for side, target in pogo.grips do
		local hand = rider.character:FindFirstChild(side .. "Hand")
		if hand and hand:IsA("BasePart") then
			local onHand = bodyAttachment(hand, "PogoGrip", CFrame.new())
			rider.gripConstraints[side] =
				pullTo("Grip" .. side, onHand, target, P.gripForce, P.gripResponsiveness, true, hand)
		end
	end

	-- ---- Feet on the pegs -------------------------------------------------------------------
	-- The attachment sits at the SOLE, not the foot's centre, so he stands ON the pegs rather than
	-- through them. These carry his weight and push back on the stick as they do it -- that
	-- reaction is what compresses the spring, and without it there is no pogo at all, just a stick
	-- that happens to be near a man.
	for side, target in pogo.stances do
		local foot = rider.character:FindFirstChild(side .. "Foot")
		if foot and foot:IsA("BasePart") then
			local onFoot = bodyAttachment(foot, "PogoStance", CFrame.new(0, -foot.Size.Y / 2, 0))
			rider.stanceConstraints[side] =
				pullTo("Stance" .. side, onFoot, target, P.stanceForce, P.stanceResponsiveness, true, foot)
		end
	end

	-- ---- NO CHEST SERVO. POSTURE IS MUSCLE TONE. --------------------------------------------
	-- There was an AlignOrientation here holding his chest to the stick's angle, to stop him folding
	-- into a heap. It was the single biggest destabiliser in the rig, and measured plainly:
	--
	--   baseline                    lean 82.9 deg at 1 s   topples
	--   trunk hold disabled         lean  3.4 deg at 1 s   stays up
	--   trunk hold, reaction ON     lean 15.2 at 1 s, 80.9 at 3 s   still topples
	--
	-- Making it physical did not save it, because the problem was never the missing reaction. It was
	-- the authority: at 5500 it was the same order of magnitude as gravity's toppling torque on this
	-- rig (m*g*h = about 12600 at full lever), so a servo meant to tidy his posture was quietly
	-- steering a thing that balances inside nine degrees.
	--
	-- Posture now comes from his own joint tone instead -- see Config/Ragdoll's `tone`. That is the
	-- right lever by construction: a joint torque is INTERNAL, so it conserves momentum and can
	-- never tip the rig it is inside, no matter how strong. An external servo bolted between his
	-- chest and the stick can, and did. The reason he can hold himself up at all now is that his
	-- hands are finally on the bar -- the old version pinned them at his hips, so his arms carried
	-- nothing and something else had to.

	-- Keeping him in the play plane is NOT done here. It used to be, and being registered in
	-- `mountParts` meant dismount destroyed it -- so losing his grip also unpinned him from the
	-- 2.5D plane. It now belongs to the body for its whole life: see RiderRig.holdToPlane.

	-- Soft holds do NOT merge assemblies, so the shaft, the piston and every one of the rider's
	-- parts are separate bodies. Each must be simulated by the owning client or the bounce feels
	-- remote, so hand the stick over explicitly rather than relying on a hold to carry ownership.
	pcall(function()
		pogo.shaft:SetNetworkOwner(rider.player)
		pogo.piston:SetNetworkOwner(rider.player)
	end)

	rider.character:SetAttribute("Mounted", true)
end

-- Has a hand been dragged so far off the handle that it cannot be said to be holding it?
--
-- The grip is a force-limited spring rather than a weld, which is what lets an impact wrench him
-- around instead of snapping the rig. The cost is that a stick jammed in geometry, with the player
-- still shoving at it, stretches that spring without limit: the hand ends up yards from the bar
-- with a straight line of arm between them. Past a threshold the honest thing is to let go.
--
-- Returns the number of grips that gave way, so the caller can dismount him if none are left.
function RiderMount.checkGripStretch(rider: Rider): number
	local broken = 0
	for side, grip in rider.gripConstraints do
		local a0, a1 = grip.Attachment0, grip.Attachment1
		if a0 and a1 then
			if (a0.WorldPosition - a1.WorldPosition).Magnitude > P.gripBreakDistance then
				grip:Destroy()
				rider.gripConstraints[side] = nil
				broken += 1
			end
		end
	end
	return broken
end

function RiderMount.dismount(rider: Rider)
	for side, c in rider.gripConstraints do
		c:Destroy()
		rider.gripConstraints[side] = nil
	end
	for side, c in rider.stanceConstraints do
		c:Destroy()
		rider.stanceConstraints[side] = nil
	end
	-- Letting go of the chest is what makes ejection read as a ragdoll rather than as a rider who
	-- happens to be in the air.
	for i = #rider.mountParts, 1, -1 do
		local inst = rider.mountParts[i]
		if inst then
			inst:Destroy()
		end
		rider.mountParts[i] = nil
	end
	rider.character:SetAttribute("Mounted", false)
end

return RiderMount
