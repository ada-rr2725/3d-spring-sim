--!strict
-- The rider's body itself: finding its joints, setting its muscle tone, and making it collide.
--
-- Ragdoll here is a property change, not a rebuild. R15 already ships AnimationConstraints and
-- BallSocketConstraints, so we set IsKinematic = false and treat AngularStrength/MaxTorque as
-- muscle tone. The pose driver keeps writing a target pose and the joints only *try* to reach it,
-- which is why he strains, absorbs and gets overpowered instead of snapping between poses.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Fn = require(Shared.Damage.Functionality)

local R = Config.Ragdoll

local RiderRig = {}

export type Tone = { angularStrength: number, angularDamping: number, maxTorque: number }

export type Rider = {
	player: Player,
	character: Model,
	humanoid: Humanoid,
	root: BasePart,
	pogo: any,
	joints: { [string]: AnimationConstraint },
	sockets: { [string]: BallSocketConstraint },
	gripConstraints: { [string]: AlignPosition },
	stanceConstraints: { [string]: AlignPosition },
	mountParts: { Instance },
	-- Keyed by SEGMENT name (e.g. "LeftLowerArm"), one of "intact" | "limp" | "gone".
	limbState: { [string]: string },
	-- 0 to 100. The server owns this; see shared/Damage/Functionality.
	functionality: number,
	-- Points already leaked away by the bleed, capped at `charge.bleedBudget`.
	bled: number,
	charge: { immediate: number, bleedBudget: number, bleedRate: number },
	cleanups: { () -> () },
}

-- ---------------------------------------------------------------------------------------------
-- Joints
-- ---------------------------------------------------------------------------------------------

-- Find joints by CLASS, never by Motor6D. R15 rigs no longer have Motor6Ds at all, and writing
-- C0/C1 on an AnimationConstraint errors -- they are read-only aliases now.
-- The engine parents an AnimationConstraint and its BallSocketConstraint to the SAME part
-- (e.g. LeftHand holds both `LeftWrist` and `LeftWristBallSocket`), so pairing by parent part is
-- exact and survives any renaming of the socket convention. Matching on name alone silently pairs
-- nothing, because the sockets carry a "BallSocket" suffix the joints do not.
function RiderRig.collectJoints(character: Model)
	local joints: { [string]: AnimationConstraint } = {}
	local socketByParent: { [Instance]: BallSocketConstraint } = {}
	for _, d in character:GetDescendants() do
		if d:IsA("AnimationConstraint") then
			joints[d.Name] = d
		elseif d:IsA("BallSocketConstraint") and d.Parent then
			socketByParent[d.Parent] = d
		end
	end

	local sockets: { [string]: BallSocketConstraint } = {}
	for name, joint in joints do
		local socket = joint.Parent and socketByParent[joint.Parent]
		if socket then
			sockets[name] = socket
		end
	end
	return joints, sockets
end

-- Opens up the rig's range of motion. See Config/Ragdoll's `socketLimits` for the measured
-- shipped values and why they had to go: with the neck at 45 degrees and the waist at 20, the
-- head could not reach the floor and the spine could not arch, so half the poses in the game were
-- being refused by geometry before any muscle got involved.
function RiderRig.openJointLimits(rider: Rider)
	for name, socket in rider.sockets do
		local lim = R.socketLimits[name]
		if not lim then
			continue
		end
		-- Order matters: raise the ceiling before widening the range, or the engine clamps the
		-- new bounds against the old ceiling on the way through.
		socket.LimitsEnabled = true
		socket.UpperAngle = lim.upperAngle
		socket.TwistLimitsEnabled = true
		socket.TwistUpperAngle = math.max(lim.twistUpper, socket.TwistLowerAngle)
		socket.TwistLowerAngle = lim.twistLower
		socket.TwistUpperAngle = lim.twistUpper
	end
end

function RiderRig.applyTone(joint: AnimationConstraint, tone: Tone)
	joint.IsKinematic = false
	joint.AngularStrength = tone.angularStrength
	joint.AngularDamping = tone.angularDamping
	joint.MaxTorque = tone.maxTorque
	-- MaxForce stays at its default 0: ball sockets hold joints together, these only rotate.
end

function RiderRig.toneFor(jointName: string): Tone
	local group = R.jointGroup[jointName] or "torso"
	return R.tone[group]
end

-- A joint may only go force-based if a BallSocketConstraint is holding it together. The engine
-- gives AnimationConstraints MaxForce 0 by default -- they supply rotation only -- so a joint with
-- no socket behind it has nothing providing position, and the two parts simply drift apart.
-- On a stock R15 rig that is exactly `Root` (15 joints, 14 sockets), which is why the
-- HumanoidRootPart floats off if you ragdoll everything blindly. Checking for the socket rather
-- than naming Root keeps this correct if the rig ever changes.
function RiderRig.canGoLimp(rider: Rider, jointName: string): boolean
	return rider.sockets[jointName] ~= nil
end

function RiderRig.setRagdollTone(rider: Rider, state: string)
	for name, joint in rider.joints do
		-- `name` is a JOINT, `limbState` is keyed by SEGMENT, so this has to cross between them.
		-- Indexing limbState by the joint name directly -- as this did -- matched nothing ever, so
		-- tone was still being written to joints that were no longer holding anything on.
		local segment = Fn.segmentForJoint(name)
		if segment and rider.limbState[segment] == "gone" then
			continue
		end
		if not RiderRig.canGoLimp(rider, name) then
			joint.IsKinematic = true
			continue
		end
		if state == "alive" then
			RiderRig.applyTone(joint, RiderRig.toneFor(name))
		elseif state == "limp" then
			RiderRig.applyTone(joint, R.limp)
		else
			RiderRig.applyTone(joint, R.dead)
		end
	end
end

-- ---------------------------------------------------------------------------------------------
-- Collision
-- ---------------------------------------------------------------------------------------------

local function exempt(a: BasePart, b: BasePart)
	local ncc = Instance.new("NoCollisionConstraint")
	ncc.Part0 = a
	ncc.Part1 = b
	ncc.Parent = a
end

-- Makes the body a SOLID body. A stock R15 rig has CanCollide false on the head and every limb --
-- measured on this install, all sixteen parts, only the two torso halves and the root box true.
-- That is why the head never hit anything: it was not there as far as the world was concerned.
--
-- Switching them on needs two things done with it, or the rig fights itself. The root box
-- (HumanoidRootPart, a 1.8-cube buried in his hips) physically overlaps both torso halves and both
-- thighs, so it stops colliding and the torso carries him instead. And any two parts that share a
-- joint overlap at that joint by construction, so each connected pair is exempted -- taken from the
-- rig's own joint graph rather than a written list, so it cannot drift out of date.
function RiderRig.setupCollision(character: Model)
	local C = R.collision
	local props = PhysicalProperties.new(0.7, C.friction, C.elasticity, C.frictionWeight, 1)

	-- ONLY the rig's own limbs are made solid, and the limb set is read from the joint graph
	-- rather than from a list of R15 part names, so it cannot drift as the avatar changes.
	--
	-- Making every BasePart in the character solid instead is a trap, and it cost real time. His
	-- accessories -- hat, hair -- are BaseParts in the character too, each RIGIDLY fixed to the
	-- Head by an AccessoryRigidConstraint and each geometrically INSIDE his chest. Turn those
	-- solid and the head is welded in place by its own hat: measured head-to-chest rotation of
	-- 0.01 degrees while the pose was asking for 46, and no amount of neck strength or pose range
	-- shifts it, because the neck was never the thing holding the head. Accessories are costume;
	-- they are forced non-solid here whatever they arrived as.
	local isLimb: { [BasePart]: boolean } = {}
	for _, d in character:GetDescendants() do
		if d:IsA("AnimationConstraint") or d:IsA("BallSocketConstraint") then
			for _, a in { (d :: any).Attachment0, (d :: any).Attachment1 } do
				local part = a and a.Parent
				if part and part:IsA("BasePart") then
					isLimb[part] = true
				end
			end
		end
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		isLimb[root] = true
	end

	for _, d in character:GetDescendants() do
		if not d:IsA("BasePart") then
			continue
		end
		if not isLimb[d] then
			d.CanCollide = false
		elseif d.Name == "HumanoidRootPart" then
			d.CanCollide = C.rootCanCollide
		else
			d.CanCollide = C.limbsCanCollide
			d.CustomPhysicalProperties = props
		end
	end

	-- Joint graph, read from each joint's two ATTACHMENTS rather than from Part0/Part1. Part0 and
	-- Part1 exist on JointInstances (welds, Motor6Ds) and as read-only aliases on an
	-- AnimationConstraint, but NOT on a BallSocketConstraint -- reading it there throws
	-- "Part0 is not a valid member of BallSocketConstraint". Attachment0/Attachment1 come from the
	-- shared Constraint base class, so they are present on every joint type the rig can hold.
	local seen: { [string]: boolean } = {}
	local function partsOf(j: Constraint): (BasePart?, BasePart?)
		local a0, a1 = j.Attachment0, j.Attachment1
		local p0 = a0 and a0.Parent
		local p1 = a1 and a1.Parent
		return (p0 and p0:IsA("BasePart")) and p0 or nil, (p1 and p1:IsA("BasePart")) and p1 or nil
	end
	local function pairOnce(a: BasePart?, b: BasePart?)
		if not (a and b) or a == b then
			return
		end
		local key = (a.Name < b.Name) and (a.Name .. "|" .. b.Name) or (b.Name .. "|" .. a.Name)
		if seen[key] then
			return
		end
		seen[key] = true
		exempt(a, b)
	end

	for _, d in character:GetDescendants() do
		if d:IsA("AnimationConstraint") or d:IsA("BallSocketConstraint") then
			pairOnce(partsOf(d :: any))
		end
	end

	for _, p in C.extraExempt do
		local a, b = character:FindFirstChild(p[1]), character:FindFirstChild(p[2])
		if a and a:IsA("BasePart") and b and b:IsA("BasePart") then
			pairOnce(a, b)
		end
	end
end

RiderRig.exempt = exempt

-- ---- Keeping him in the play plane, for his whole life ---------------------------------------
-- This used to be created by RiderMount and registered in `mountParts`, which dismount destroys
-- wholesale -- so the moment a rider lost his grip he lost his plane constraint too and was free
-- to drift and turn out of the 2.5D plane entirely. It belongs to the BODY, not to the mount, so
-- it lives here and lasts as long as the character does.
--
-- Two separate jobs:
--   the position hold keeps his trunk at Z = planeZ, on Z only;
--   the facing hold keeps his trunk's side axis pointing along world Z, which is what stops him
--   lying into the screen while still leaving him free to rotate about that axis -- i.e. to pitch,
--   topple and roll over in the plane, which is the whole movement vocabulary.
function RiderRig.holdToPlane(rider: Rider)
	local P = Config.Pogo
	local root = rider.root

	local anchor = Instance.new("Attachment")
	anchor.Name = "RiderPlaneAnchor"
	anchor.Parent = root

	local hold = Instance.new("AlignPosition")
	hold.Name = "RiderPlaneHold"
	hold.Mode = Enum.PositionAlignmentMode.OneAttachment
	hold.Attachment0 = anchor
	hold.ForceLimitMode = Enum.ForceLimitMode.PerAxis
	hold.ForceRelativeTo = Enum.ActuatorRelativeTo.World
	hold.MaxAxesForce = Vector3.new(0, 0, P.riderPlaneForceZ)
	hold.Responsiveness = P.riderPlaneResponsiveness
	hold.Position = Vector3.new(0, 0, Config.Grid.planeZ)
	hold.Parent = root

	-- A root part facing +X has its own local X axis pointing along world +Z, so an identity
	-- attachment already has its primary axis on the character's side axis: exactly the axis that
	-- has to stay square to the camera.
	local facing = Instance.new("AlignOrientation")
	facing.Name = "RiderFacingHold"
	facing.Mode = Enum.OrientationAlignmentMode.OneAttachment
	facing.Attachment0 = anchor
	-- Only the primary axis, so rotation ABOUT it stays completely free.
	facing.PrimaryAxisOnly = true
	facing.ReactionTorqueEnabled = false
	facing.MaxTorque = P.riderFacingTorque
	facing.Responsiveness = P.riderFacingResponsiveness
	facing.CFrame = CFrame.fromMatrix(Vector3.zero, Vector3.new(0, 0, 1), Vector3.new(0, 1, 0))
	facing.Parent = root

	table.insert(rider.cleanups, function()
		facing:Destroy()
		hold:Destroy()
		anchor:Destroy()
	end)
end

return RiderRig
