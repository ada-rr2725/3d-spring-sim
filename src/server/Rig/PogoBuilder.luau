--!strict
-- Builds a pogo stick: two rigid bodies joined by a prismatic axis and a spring.
--
-- Collision is deliberately minimal. The shaft, the piston ROD and the pad collide with the world;
-- the handle, footbar, collar and the tube's decorative shells do not, which keeps the rider from
-- fighting his own equipment. NoCollisionConstraints then exempt the rider's own parts from the
-- three that do.
--
-- THE ROD HAS TO BE SOLID. It was not, and the gap between a solid pad and a solid tube was a hole
-- in the world: land astride a block and the block passed through the rod and wedged the rig, pad
-- below it and tube above it, with nothing to push against. Making it solid closes the gap -- but
-- the rod lives INSIDE the tube, so it needs an explicit exemption from its own shaft, or the two
-- would be interpenetrating on every frame of the stick's existence.
--
-- The tube is a VISUAL SHELL around an invisible collider. A Part cannot have a hole in it and the
-- stick needs the slot you watch the rod slide up, so the box collider is made invisible and four
-- welded, non-colliding shells are drawn around it. Physics sees the same single box it always did.
--
-- The footbar is NOT solid. The rider's feet are held onto the pegs by force-limited springs, so a
-- solid bar would sit in exactly the space his soles are being pulled into and the two would grind
-- against each other every frame. The springs do the standing; the bar is there to be seen.
--
-- AXES: built unrotated, and the rider is turned to face world +X, so +X is FORWARD, +-Z is his
-- left and right. The handlebar and footbar therefore run along Z, and their forward offsets are
-- along X. See Config/Pogo for the measured geometry these numbers come from.

local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared").Config)
local Tags = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared").Tags)
local CollectionService = game:GetService("CollectionService")

local PogoBuilder = {}

local P = Config.Pogo
local T = Config.Theme.pogo

local function part(name: string, size: Vector3, look: { color: Color3, material: Enum.Material }): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = look.color
	p.Material = look.material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CustomPhysicalProperties = PhysicalProperties.new(P.density, 0.5, 0.15, 1, 1)
	return p
end

local function attachment(parent: BasePart, name: string, cf: CFrame): Attachment
	local a = Instance.new("Attachment")
	a.Name = name
	a.CFrame = cf
	a.Parent = parent
	return a
end

local function weld(a: BasePart, b: BasePart)
	local w = Instance.new("WeldConstraint")
	w.Part0 = a
	w.Part1 = b
	w.Parent = a
end

-- Builds the stick at `baseCFrame` (the shaft's centre). Returns the model plus the handles the
-- rider systems need, so nothing downstream has to do a path lookup.
function PogoBuilder.build(baseCFrame: CFrame)
	local model = Instance.new("Model")
	model.Name = "Pogo"

	local shaft = part("Shaft", P.shaftSize, T.shaft)
	shaft.CFrame = baseCFrame
	-- Low friction on purpose: the shaft only touches the world once you have already wiped out,
	-- and there it needs to SLIDE so roll can lever you back up rather than catching on the floor.
	shaft.CustomPhysicalProperties =
		PhysicalProperties.new(P.density, P.shaftFriction, 0.15, P.shaftFrictionWeight, 1)
	-- Invisible: the four shells below are what you actually see. Keeping the collider as one plain
	-- box means the slot costs nothing in physics.
	shaft.Transparency = 1
	shaft.Parent = model
	model.PrimaryPart = shaft

	-- ---- The tube's visible shell, with the slot ---------------------------------------------
	local slotH = P.tubeSlotHeight
	local slotTop = -P.shaftSize.Y / 2 + slotH -- slot runs from the bottom face upward
	local function shell(name: string, size: Vector3, offset: Vector3, look): Part
		local sp = part(name, size, look)
		sp.CFrame = baseCFrame * CFrame.new(offset)
		sp.CanCollide = false
		sp.CanQuery = false
		sp.CanTouch = false
		sp.Massless = true
		sp.Parent = model
		weld(shaft, sp)
		return sp
	end

	-- Solid section above the slot.
	shell(
		"TubeUpper",
		Vector3.new(P.shaftSize.X, P.shaftSize.Y - slotH, P.shaftSize.Z),
		Vector3.new(0, slotTop + (P.shaftSize.Y - slotH) / 2, 0),
		T.shaft
	)
	-- Two rails either side of the slot, leaving a gap narrower than the rod so the rod reads as
	-- being BEHIND a slot rather than flush in a channel.
	local railX = P.shaftSize.X / 2 - P.tubeRailThickness / 2
	for _, sign in { -1, 1 } do
		shell(
			sign < 0 and "TubeRailAft" or "TubeRailFore",
			Vector3.new(P.tubeRailThickness, slotH, P.shaftSize.Z),
			Vector3.new(sign * railX, slotTop - slotH / 2, 0),
			T.shaft
		)
	end
	-- Backing plate on the far side from the camera (the play camera sits at +Z and looks toward
	-- -Z), so the slot shows a dark cavity with the rod in it instead of a hole through to the
	-- arena behind.
	shell(
		"TubeBack",
		Vector3.new(P.shaftSize.X, slotH, P.tubeBackThickness),
		Vector3.new(0, slotTop - slotH / 2, -(P.shaftSize.Z - P.tubeBackThickness) / 2),
		T.piston
	)

	-- Carried forward on a stem so his arms reach OUT to it. The forward offset lives on the
	-- handle, never on the shaft axis: moving the shaft forward instead would take the pad out from
	-- under his centre of mass and topple the rig before the player touched a control.
	local handle = part("Handle", P.handleSize, T.grip)
	handle.CFrame = baseCFrame * CFrame.new(P.handleForwardX, P.handleY, 0)
	handle.CanCollide = false
	handle.Parent = model
	weld(shaft, handle)

	local footbar = part("Footbar", P.footbarSize, T.grip)
	footbar.CFrame = baseCFrame * CFrame.new(P.footbarForwardX, P.footbarY, 0)
	-- Not solid; the stance springs hold his feet here. See the file header.
	footbar.CanCollide = false
	footbar.Parent = model
	weld(shaft, footbar)

	-- A short stem joining the bar back to the shaft, so the forward offset reads as part of the
	-- stick rather than a bar floating in mid-air.
	-- Only worth building when the bar is carried far enough forward to need one. With the bar
	-- nearly on the tube axis a "stem" is a stub shorter than the tube is wide, and it would sit
	-- inside the slot reading as debris in the window.
	if P.handleForwardX > 0.25 then
		local stem = part("HandleStem", Vector3.new(P.handleForwardX, 0.22, 0.22), T.shaft)
		stem.CFrame = baseCFrame * CFrame.new(P.handleForwardX / 2, P.handleY, 0)
		stem.CanCollide = false
		stem.Parent = model
		weld(shaft, stem)
	end

	-- Only worth building when the pegs are carried far enough forward to need one. The 0.10 they
	-- sit at now is shorter than the tube is wide, so a stub would just read as debris in the slot.
	if P.footbarForwardX > 0.25 then
		local pegStem = part("PegStem", Vector3.new(P.footbarForwardX, 0.22, 0.22), T.shaft)
		pegStem.CFrame = baseCFrame * CFrame.new(P.footbarForwardX / 2, P.footbarY, 0)
		pegStem.CanCollide = false
		pegStem.Parent = model
		weld(shaft, pegStem)
	end

	-- Decorative spring collar, so the compression is readable at a glance.
	local collar = part("Collar", Vector3.new(0.62, 0.3, 0.62), T.spring)
	collar.CFrame = baseCFrame * CFrame.new(0, -P.shaftSize.Y / 2, 0)
	collar.CanCollide = false
	collar.Parent = model
	weld(shaft, collar)

	-- The socket is inside the tube, so the piston telescopes up into the shaft.
	local pistonTop = P.socketY - P.spring.freeLength
	local piston = part("Piston", P.pistonSize, T.piston)
	piston.CFrame = baseCFrame * CFrame.new(0, pistonTop - P.pistonSize.Y / 2, 0)
	-- Solid, so there is no gap between the pad and the tube for the world to wedge itself into.
	piston.CanCollide = true
	-- Heavy, with the pad: this assembly is the rig's only contact with the world, and a light one
	-- sinks through the floor under the load the spring puts on it.
	piston.CustomPhysicalProperties = PhysicalProperties.new(P.padDensity, 0.3, 0.1, 1, 1)
	piston.Parent = model

	-- THE STICKY PAD. High friction at a high weight so the pad dominates the contact blend and
	-- grips whatever it lands on. This is what turns a lean into distance instead of a skid.
	local pad = part("FootPad", P.footPadSize, T.grip)
	-- Offset BACK along the forward axis, so the contact patch sits under the combined centre of
	-- mass now that the rider rides behind the tube. See Config/Pogo.padForwardX.
	pad.CFrame = piston.CFrame * CFrame.new(P.padForwardX, -P.pistonSize.Y / 2, 0)
	pad.CustomPhysicalProperties =
		PhysicalProperties.new(P.padDensity, P.padFriction, P.padElasticity, P.padFrictionWeight, 1)
	-- INVISIBLE, but every bit of it is still there.
	--
	-- A real pogo stick has no broad flat plate on the bottom, and seeing one looks wrong. The
	-- plate is not decoration though -- it is the entire reason the rig balances, because the
	-- contact patch has to reach under the combined centre of mass of a rider sitting behind the
	-- tube. Hiding it keeps the mass, the friction, the collision and the balance exactly as
	-- measured and only takes away the look of it, which is the same trick the tube already uses
	-- (an invisible collider wearing visible shells).
	pad.Transparency = 1
	pad.Parent = model
	weld(piston, pad)

	-- Prismatic axis + spring between the shaft's base and the piston's head.
	-- Attachment X is the actuated axis for a PrismaticConstraint, so point X down the shaft.
	local downAxis = CFrame.fromMatrix(Vector3.zero, Vector3.new(0, -1, 0), Vector3.new(1, 0, 0))
	local shaftSocket = attachment(shaft, "SpringSocket", CFrame.new(0, P.socketY, 0) * downAxis)
	local pistonHead = attachment(piston, "SpringHead", CFrame.new(0, P.pistonSize.Y / 2, 0) * downAxis)

	local prismatic = Instance.new("PrismaticConstraint")
	prismatic.Attachment0 = shaftSocket
	prismatic.Attachment1 = pistonHead
	prismatic.LimitsEnabled = true
	prismatic.LowerLimit = P.travelLower
	prismatic.UpperLimit = P.travelUpper
	prismatic.Parent = shaft

	local spring = Instance.new("SpringConstraint")
	spring.Attachment0 = shaftSocket
	spring.Attachment1 = pistonHead
	spring.Stiffness = P.spring.stiffness
	spring.Damping = P.spring.damping
	spring.FreeLength = P.spring.freeLength
	spring.LimitsEnabled = true
	spring.MinLength = P.spring.minLength
	spring.MaxLength = P.spring.maxLength
	spring.Parent = shaft

	-- Grip and stance points. Hands take the bar at opposite depths; feet take the pegs. These are
	-- the ONLY definition of where his hands and feet belong -- RiderService pulls them here rather
	-- than recording wherever they happened to spawn.
	local grips = {
		Left = attachment(handle, "GripLeft", CFrame.new(0, 0, -P.gripSpanZ)),
		Right = attachment(handle, "GripRight", CFrame.new(0, 0, P.gripSpanZ)),
	}
	-- Soles sit on TOP of the pegs, so the stance target is half a bar above its centre.
	local stances = {
		Left = attachment(footbar, "StanceLeft", CFrame.new(0, P.footbarSize.Y / 2, -P.footSpanZ)),
		Right = attachment(footbar, "StanceRight", CFrame.new(0, P.footbarSize.Y / 2, P.footSpanZ)),
	}

	-- Plane lock, both in OneAttachment mode against world axes.
	-- Attachment X points along the shaft's local Z, i.e. the sideways (out-of-plane) axis.
	local sideways = CFrame.fromMatrix(Vector3.zero, Vector3.new(0, 0, 1), Vector3.new(0, 1, 0))
	local planeAnchor = attachment(shaft, "PlaneAnchor", sideways)

	local hold = Instance.new("AlignPosition")
	hold.Name = "PlaneHold"
	hold.Mode = Enum.PositionAlignmentMode.OneAttachment
	hold.Attachment0 = planeAnchor
	hold.ForceLimitMode = Enum.ForceLimitMode.PerAxis
	hold.ForceRelativeTo = Enum.ActuatorRelativeTo.World
	-- Z only: X and Y are left entirely to gameplay physics.
	hold.MaxAxesForce = Vector3.new(0, 0, P.planeForceZ)
	hold.Responsiveness = P.planeResponsiveness
	hold.Position = Vector3.new(0, 0, Config.Grid.planeZ)
	hold.Parent = shaft

	local upright = Instance.new("AlignOrientation")
	upright.Name = "PlaneUpright"
	upright.Mode = Enum.OrientationAlignmentMode.OneAttachment
	upright.Attachment0 = planeAnchor
	-- Only the sideways axis is held to world Z. Rotation about it -- the lean -- stays free.
	upright.PrimaryAxisOnly = true
	upright.PrimaryAxis = Vector3.new(0, 0, 1)
	upright.MaxTorque = P.uprightTorque
	upright.Responsiveness = P.uprightResponsiveness
	upright.Parent = shaft

	-- The rod slides inside the tube and the pad tucks up under its collar, so both are permanently
	-- overlapping the shaft collider. Now that they are solid they must be told to ignore it, or the
	-- solver spends every frame trying to push the stick out of itself.
	for _, other in { piston, pad } do
		local ncc = Instance.new("NoCollisionConstraint")
		ncc.Part0 = shaft
		ncc.Part1 = other
		ncc.Parent = shaft
	end

	CollectionService:AddTag(model, Tags.Pogo)
	CollectionService:AddTag(shaft, Tags.PogoShaft)
	CollectionService:AddTag(piston, Tags.PogoPiston)

	-- How far the pad's underside sits below the shaft centre, at the spring's FREE length.
	-- Placement uses this to stand the stick on the ground instead of through it.
	--
	-- Walked through rather than guessed, because being wrong here buries the stick in the floor
	-- and the engine's penetration resolution then kicks the whole rig over before the player can
	-- touch anything. Two versions of this line were wrong by two different amounts:
	--
	--   piston spans pistonTop down by pistonSize.Y, so its bottom face is pistonTop - pistonSize.Y
	--   the pad's CENTRE is welded at that bottom face
	--   the pad's UNDERSIDE is therefore that, minus half the pad's thickness
	--
	-- With this geometry that is 3.95 studs. Using a whole footPadSize.Y buried it by 0.15; using
	-- pistonSize.Y/2 left it 0.95 short, which measured as the pad spawning 0.95 studs inside the
	-- lobby floor.
	local padBottomReach = -(pistonTop - P.pistonSize.Y - P.footPadSize.Y / 2)

	return {
		model = model,
		padBottomReach = padBottomReach,
		shaft = shaft,
		piston = piston,
		pad = pad,
		handle = handle,
		footbar = footbar,
		spring = spring,
		prismatic = prismatic,
		grips = grips,
		stances = stances,
		-- Parts that collide with the world and therefore need rider exemptions.
		colliders = { shaft, piston, pad },
	}
end

export type Pogo = typeof(PogoBuilder.build(CFrame.new()))

return PogoBuilder
