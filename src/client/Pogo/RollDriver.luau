--!strict
-- Steering: turns a held direction into rotation of the WHOLE rig.
--
-- WHY THIS IS NOT ONE CONSTRAINT ON THE STICK. It was, and it could not stand the rider back up.
-- Measured, lying at -124 degrees with the full 49,600 of roll torque commanded on the shaft, the
-- stick turned at 0.03 rad/s -- a dead standstill, for five seconds, in both directions. Raising
-- the torque, giving the shaft grip to lever against and weakening the plane lock all changed
-- nothing.
--
-- The reason is mass. The stick is about 2.3 of the rig's 16, and an AngularVelocity applies a pure
-- torque to one ASSEMBLY, turning it about its own centre of mass. Soft holds do not merge
-- assemblies, so "the stick" is all that constraint can turn -- and to turn it, it first has to
-- drag 10.9 mass of sprawled ragdoll that is tethered to it at four points and lying on the floor.
-- It never had the authority, at any torque.
--
-- So the roll is commanded on EVERY assembly in the rig at once -- the stick and each of the
-- rider's own parts -- all to the same angular velocity about the same world axis, with each one's
-- torque ceiling set to its share of the rig's mass. Commanding one rotation rate about one axis
-- across every body IS rigid-body rotation, so it reads as the man and his stick heaving over
-- together rather than as limbs spinning independently. It is the same trick the pump uses to make
-- the jump feel solid: size the force to the mass it is actually moving.
--
-- This is also what Happy Wheels does. Left and right do not turn the vehicle and hope the rider
-- follows; they turn the rider and the vehicle as one thing.
--
-- The IDLE hold stays on the stick alone. Holding every limb's spin at zero whenever the player is
-- not steering would quietly stiffen the entire ragdoll, and the floppiness is the point.

local CollectionService = game:GetService("CollectionService")

local RollDriver = {}

export type Set = {
	rollers: { [BasePart]: AngularVelocity },
	shaft: BasePart,
	character: Model,
	totalMass: number,
}

local function rollerFor(part: BasePart): AngularVelocity
	local existing = part:FindFirstChild("RigRoller")
	if existing and existing:IsA("AngularVelocity") then
		return existing
	end
	local axis = Instance.new("Attachment")
	axis.Name = "RigRollerAxis"
	axis.Parent = part

	local av = Instance.new("AngularVelocity")
	av.Name = "RigRoller"
	av.Attachment0 = axis
	-- World, so every assembly is commanded about the same axis and the result is a rigid turn.
	av.RelativeTo = Enum.ActuatorRelativeTo.World
	-- No reaction: there is nothing to react against but the world, and a reaction here would make
	-- each limb fight its neighbour instead of turning with it.
	av.ReactionTorqueEnabled = false
	av.AngularVelocity = Vector3.zero
	av.MaxTorque = 0
	av.Parent = part
	return av
end

-- Collects one roller per distinct assembly. A part that has come off is skipped and its roller
-- removed: a severed arm on the floor is not his to steer with any more.
function RollDriver.build(shaft: BasePart, character: Model): Set
	local rollers: { [BasePart]: AngularVelocity } = {}
	local total = 0

	local function consider(part: BasePart)
		if CollectionService:HasTag(part, "DetachedLimb") then
			return
		end
		local assembly = part.AssemblyRootPart
		if not assembly or assembly.Anchored or rollers[assembly] then
			return
		end
		rollers[assembly] = rollerFor(assembly)
		total += assembly.AssemblyMass
	end

	consider(shaft)
	for _, d in character:GetDescendants() do
		if d:IsA("BasePart") then
			consider(d)
		end
	end

	return { rollers = rollers, shaft = shaft, character = character, totalMass = math.max(total, 0.01) }
end

-- True when the set no longer describes the rig: a limb came off, or a part's assembly changed.
function RollDriver.isStale(set: Set): boolean
	if not (set.shaft.Parent and set.character.Parent) then
		return true
	end
	for assembly, av in set.rollers do
		if not (av.Parent and assembly.Parent) then
			return true
		end
	end
	for _, d in set.character:GetDescendants() do
		if d:IsA("BasePart") and not CollectionService:HasTag(d, "DetachedLimb") then
			local assembly = d.AssemblyRootPart
			if assembly and not assembly.Anchored and not set.rollers[assembly] then
				return true
			end
		end
	end
	return false
end

-- `budget` is the torque for the WHOLE rig; each assembly gets its share by mass.
-- `shaftOnlyBudget` is for the idle hold, which deliberately touches the stick and nothing else.
-- `excludeShaft` leaves the pogo out of it entirely: the stick gets no commanded rate and no
-- torque, and the budget is shared across his body alone.
--
-- For a rider who has lost his grip. He is not holding the stick, so he cannot turn it, and
-- without this he could still spin it from across the room -- the rollers are built per assembly
-- and the stick is just another assembly to them. His own body still answers, because rolling
-- himself over on the floor is his and has nothing to do with the pogo.
function RollDriver.command(
	set: Set,
	targetZ: number,
	budget: number,
	shaftOnlyBudget: number,
	excludeShaft: boolean?
)
	local shaftAssembly = set.shaft.AssemblyRootPart
	local wholeRig = budget > 0
	-- Share across the body only, or the stick's share is quietly thrown away and he turns weaker
	-- the moment he lets go of it.
	local mass = set.totalMass
	if excludeShaft and shaftAssembly then
		mass = math.max(mass - shaftAssembly.AssemblyMass, 0.01)
	end

	for assembly, av in set.rollers do
		if excludeShaft and assembly == shaftAssembly then
			av.AngularVelocity = Vector3.zero
			av.MaxTorque = 0
			continue
		end
		av.AngularVelocity = Vector3.new(0, 0, targetZ)
		if wholeRig then
			av.MaxTorque = budget * (assembly.AssemblyMass / mass)
		elseif assembly == shaftAssembly then
			av.MaxTorque = shaftOnlyBudget
		else
			av.MaxTorque = 0
		end
	end
end

function RollDriver.destroy(set: Set)
	for _, av in set.rollers do
		local axis = av.Parent and av.Parent:FindFirstChild("RigRollerAxis")
		if axis then
			axis:Destroy()
		end
		av:Destroy()
	end
	table.clear(set.rollers)
end

return RollDriver
