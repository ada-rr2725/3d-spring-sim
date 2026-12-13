--!strict
-- The pogo movement system. Runs only on the owning client, against its own character assembly,
-- so there is no network latency between an input and the physics that answers it.
--
-- Feel model:
--   The spring does the work, and holding the input WINDS IT DOWN -- the spring's own free length
--   is dragged toward Config.Pogo.chargeFreeLength, which hauls the rod up into the tube and sinks
--   the rider on the stick. Letting go restores the free length in a single frame, so the spring is
--   suddenly a stud and a half shorter than it wants to be and fires. A pump impulse rides on top
--   of that so the whole rig leaves the ground together.
--
--   WINDING, NOT SOFTENING. The charge used to be a drop in stiffness, which only compressed the
--   spring if something was already pressing on the pad -- so the stick could only be charged while
--   planted upright on the floor, and reading the charge at all meant watching for a sag that never
--   came when you were sideways or in the air. Winding the free length needs no contact and no
--   particular orientation: the spring pulls the rod up by itself, upside down included.
--
--   Timing is now a question of PHASE rather than depth: release while the rig is still settling
--   and the spring's push adds to the rebound; release after you have already started rising and
--   most of it is wasted. That is the skill ceiling -- sync, then lean.
--
--   Limb loss changes HOW you move, it does not end you:
--     arms = grip  -> lean authority; losing both destroys the grips (handled server-side)
--     legs = drive -> pump authority; with none you heave with your body, weakly and slowly

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Tags = require(Shared.Tags)
local RollDriver = require(script.Parent.RollDriver)
local Fn = require(Shared.Damage.Functionality)

local M = Config.Movement
local P = Config.Pogo

local player = Players.LocalPlayer

local PogoController = {}

type Rig = {
	model: Model,
	shaft: BasePart,
	piston: BasePart,
	socket: Attachment,
	head: Attachment,
	spring: SpringConstraint,
	baseStiffness: number,
	baseFreeLength: number,
	pad: BasePart?,
}

local function findOwnPogo(): Rig?
	for _, model in CollectionService:GetTagged(Tags.Pogo) do
		if model:GetAttribute("OwnerUserId") ~= player.UserId then
			continue
		end
		local shaft = model:FindFirstChild("Shaft")
		local piston = model:FindFirstChild("Piston")
		if not (shaft and shaft:IsA("BasePart") and piston and piston:IsA("BasePart")) then
			continue
		end
		local socket = shaft:FindFirstChild("SpringSocket")
		local head = piston:FindFirstChild("SpringHead")
		local spring = shaft:FindFirstChildOfClass("SpringConstraint")
		if socket and head and spring then
			return {
				model = model :: Model,
				shaft = shaft,
				piston = piston,
				socket = socket :: Attachment,
				head = head :: Attachment,
				spring = spring,
				baseStiffness = spring.Stiffness,
				baseFreeLength = spring.FreeLength,
				pad = model:FindFirstChild("FootPad") :: BasePart?,
			}
		end
	end
	return nil
end

-- Gives every body in the rig the SAME change in velocity, by scaling the impulse to each
-- assembly's own mass.
--
-- This is the difference between a jump with weight behind it and a mushy one. A soft hold does not
-- merge assemblies, so the stick and each of the rider's parts are separate bodies: the stick is
-- about 1.9 mass and the rider is 10.9. One impulse on the shaft therefore accelerates the stick
-- hard and leaves the man hanging on springs behind it -- the stick shoots out from under him and
-- the launch reads as remote. Matching delta-v instead makes the whole rig leave the ground as one
-- thing, and it stays correct no matter how the architecture's masses move around later.
-- `shaft` is optional: pass nil to heave the BODY ONLY, leaving the pogo out of it, which is what
-- a rider who has lost his grip is reduced to.
local function launchAll(char: Model, shaft: BasePart?, dv: Vector3)
	local seen: { [BasePart]: boolean } = {}
	local function push(p: BasePart)
		local assembly = p.AssemblyRootPart
		if not assembly or seen[assembly] or assembly.Anchored then
			return
		end
		seen[assembly] = true
		assembly:ApplyImpulse(dv * assembly.AssemblyMass)
	end
	if shaft then
		push(shaft)
	end
	for _, d in char:GetDescendants() do
		-- A limb already lying on the floor is no longer part of him and should stay there.
		if d:IsA("BasePart") and not CollectionService:HasTag(d, Tags.DetachedLimb) then
			push(d)
		end
	end
end

-- Is the pad pressing on anything? Asked of the WORLD, not of the spring.
--
-- Compression used to stand in for this, and it cannot any more: winding the spring down compresses
-- it with nothing underneath at all, so the old test would have called a rider grounded while he
-- was tumbling through the air with the input held.
--
-- The query is a thin slab just under the pad's sole, expressed in the PAD's own frame, so it
-- rotates with the stick. That is deliberate: a pad planted against a wall while the rider lies on
-- his side is contact, and he should be able to shove off it.
local contactParams = OverlapParams.new()
contactParams.FilterType = Enum.RaycastFilterType.Exclude

local function padInContact(pad: BasePart, char: Model, pogo: Model): boolean
	contactParams.FilterDescendantsInstances = { char, pogo }
	local depth = M.groundProbeDepth
	local slab = pad.CFrame * CFrame.new(0, -(pad.Size.Y + depth) / 2, 0)
	local hits = workspace:GetPartBoundsInBox(
		slab,
		Vector3.new(pad.Size.X * 0.9, depth, pad.Size.Z * 0.9),
		contactParams
	)
	return #hits > 0
end

function PogoController.start(actions): () -> ()
	local rig: Rig? = nil
	local charge = 0
	local lastGroundedAt = -math.huge
	local pumpQueued = false
	-- How long the body keeps the driven-open shape after a pump fires.
	local driveUntil = 0
	-- How long the body keeps the deep landing crouch.
	local landUntil = 0
	local wasGrounded = true
	local lastDownSpeed = 0
	-- Steering acts on every assembly in the rig, not just the stick. See RollDriver for why.
	local rollSet: RollDriver.Set? = nil
	local nextRollCheck = 0
	-- Commanded spin, ramped rather than applied outright. See the roll block for why.
	local rollRate = 0
	-- When the idle hold is allowed to be at full strength again after a roll. Until then the rig
	-- is left to carry whatever spin it built up.
	local holdFullAt = 0
	-- Off-the-stick heave: its own charge, so losing his grip never hands him a pre-charged body,
	-- and its own cooldown so the heave cannot become a hover.
	local scrambleCharge = 0
	local scrambleReadyAt = 0
	local wasMounted = true

	local function character(): Model?
		local c = player.Character
		return (c and c.Parent) and c or nil
	end

	local pressedConn = actions.pumpPressed:Connect(function()
		charge = 0
	end)
	local releasedConn = actions.pumpReleased:Connect(function()
		pumpQueued = true
	end)

	local stepConn = RunService.PreSimulation:Connect(function(dt: number)
		local char = character()
		if not char or char:GetAttribute("Alive") == false then
			return
		end

		if not rig or not rig.model.Parent then
			rig = findOwnPogo()
		end
		local r = rig
		if not r then
			return
		end
		-- The stick is anchored for a moment after it is built, while the grips pull him into the
		-- riding stance. Nothing here applies while it is: the launch and the steering both ignore
		-- anchored assemblies anyway, and building a roll set now would just have to be thrown away.
		if r.shaft.Anchored then
			return
		end

		-- Steering needs authority over the whole rig, so there is one roller per assembly. The set
		-- is rechecked rather than rebuilt every frame -- assemblies only change when he respawns
		-- or loses a limb, and rebuilding 15 constraints per frame would be absurd.
		if not rollSet or rollSet.character ~= char or rollSet.shaft ~= r.shaft then
			if rollSet then
				RollDriver.destroy(rollSet)
			end
			rollSet = RollDriver.build(r.shaft, char)
			nextRollCheck = os.clock() + 0.5
		elseif os.clock() > nextRollCheck then
			nextRollCheck = os.clock() + 0.5
			if RollDriver.isStale(rollSet) then
				RollDriver.destroy(rollSet)
				rollSet = RollDriver.build(r.shaft, char)
			end
		end

		-- DAMAGE DRIVES AUTHORITY, and all of it is server-owned, so none of this is a guess.
		--
		-- Two separate effects, deliberately kept apart. INTEGRITY is how much of a limb kind is
		-- still attached and governs what that kind is for -- arms are grip, legs are drive.
		-- FUNCTIONALITY is the whole body's condition and slows everything down regardless of which
		-- bones went. A rider with both legs but half his functionality bled away pumps at full
		-- leg authority and still charges slowly, which is the distinction the single number this
		-- replaces could not make.
		local armIntegrity = tonumber(char:GetAttribute("ArmIntegrity")) or 1
		local legIntegrity = tonumber(char:GetAttribute("LegIntegrity")) or 1
		local condition = tonumber(char:GetAttribute("Functionality")) or Config.Damage.maxFunctionality
		local wear = Fn.scale(condition)

		local leanAuthority = M.limb.leanFloor + (1 - M.limb.leanFloor) * armIntegrity
		local driveAuthority = M.limb.driveFloor + (1 - M.limb.driveFloor) * legIntegrity

		local pad = r.pad
		local grounded = (pad ~= nil) and padInContact(pad, char, r.model) or false
		if grounded then
			lastGroundedAt = os.clock()
		end
		local coyote = (os.clock() - lastGroundedAt) <= M.bounceGraceTime

		-- ---- Landing ----------------------------------------------------------------------
		-- THE WEIGHT OF GRAVITY. Touching down is measured, not guessed: the impact is the
		-- downward speed the rig had on the LAST frame it was still airborne, because by the time
		-- contact registers the spring has already begun taking it away. Harder landings hold the
		-- deep crouch for longer, so a long drop visibly squashes him and a hop does not.
		if grounded and not wasGrounded and lastDownSpeed > M.landImpactSpeed then
			local heaviness = math.clamp(
				(lastDownSpeed - M.landImpactSpeed) / math.max(M.landHeavySpeed - M.landImpactSpeed, 1),
				0,
				1
			)
			landUntil = os.clock() + M.landPoseTimeMin
				+ (M.landPoseTimeMax - M.landPoseTimeMin) * heaviness
		end
		wasGrounded = grounded
		if not grounded then
			lastDownSpeed = math.max(-r.shaft.AssemblyLinearVelocity.Y, 0)
		end

		-- ---- Charge -----------------------------------------------------------------------
		-- Holding WINDS THE SPRING DOWN: its free length is dragged toward chargeFreeLength, which
		-- pulls the rod up into the tube and the rider down onto the stick. It needs no ground
		-- contact and no particular orientation -- the spring does it to itself -- so the charge
		-- reads the same whether he is planted, airborne or upside down.
		--
		-- Stiffness is left alone and, while winding, nudged UP: the spring has to overcome the
		-- rider's own weight to retract at all, and a softened spring cannot.
		-- ---- Is he actually holding the thing? --------------------------------------------
		-- Server-owned, so this is never a guess. Everything below branches on it, because a rider
		-- who has lost his grip has NO claim on the pogo at all -- he cannot wind its spring, fire
		-- it, steer it or lean on it. The controller never asked until now, so a man lying on the
		-- floor with both hands torn off could still charge and launch a stick he was nowhere near.
		local mounted = char:GetAttribute("Mounted") == true
		if mounted ~= wasMounted then
			wasMounted = mounted
			-- Hand the spring back the moment he loses it, or it stays wound wherever it was.
			r.spring.FreeLength = r.baseFreeLength
			r.spring.Stiffness = r.baseStiffness
			charge = 0
			scrambleCharge = 0
			rollRate = 0
			if not mounted then
				-- CUT THE STICK'S SPIN DEAD, here and now.
				--
				-- Taking the torque away is not enough and was the bug: the roller stops PUSHING,
				-- but nothing takes away the angular momentum already in the stick, so it coasted
				-- on for several seconds still turning the way you had been turning it -- which
				-- looks exactly like it is still obeying you. Braking it with torque instead would
				-- mean a constraint fighting rotation, and that same constraint would then stop the
				-- loose stick from ever toppling over. Zeroing once, on the frame he loses it, is
				-- what makes it immediate, and gravity has it from there.
				r.shaft.AssemblyAngularVelocity = Vector3.zero
			end
		end

		local held = actions.pumpHeld()
		if mounted and held then
			-- Slower to build for two independent reasons: less leg left to push the footbar with,
			-- and a body that is generally failing.
			local legDrag = 1 + (M.limb.noLegChargeScale - 1) * (1 - legIntegrity)
			local chargeTime = M.chargeTime * legDrag * wear.chargeTime
			charge = math.min(charge + dt / math.max(chargeTime, 0.01), 1)
			local wound = charge * driveAuthority
			r.spring.FreeLength = r.baseFreeLength
				+ (P.chargeFreeLength - r.baseFreeLength) * wound
			r.spring.Stiffness = r.baseStiffness * (1 + (M.chargeStiffnessScale - 1) * wound)
		elseif mounted then
			r.spring.FreeLength = r.baseFreeLength
			r.spring.Stiffness = r.baseStiffness
		end

		-- ---- The scramble heave -----------------------------------------------------------
		-- Winds exactly like the pogo -- hold to build, hold to the top for the most there is --
		-- and is worth almost nothing, which is the point. See Config/Movement.scramble.
		if not mounted and held then
			-- Still scaled by condition, so a man bleeding out heaves even more feebly.
			scrambleCharge = math.min(
				scrambleCharge + dt / math.max(M.scramble.chargeTime * wear.chargeTime, 0.01),
				1
			)
		end

		-- Publish what the body should be doing so PoseDriver can shape it. Going through an
		-- attribute keeps the two modules independent: the controller owns the physics, the pose
		-- driver owns the look, and neither reaches into the other.
		--
		-- Priority: the pump kick beats a landing, a landing beats charging, charging beats riding.
		-- Landing outranks charge so a hard arrival always reads on the body even if the player is
		-- already holding the next pump.
		local now = os.clock()
		if not mounted then
			-- Nothing to publish. Off the stick the POSE DRIVER owns his shape outright, reading
			-- the curl and reach keys directly, and it ignores this attribute entirely while
			-- dismounted -- so writing the mounted shapes here would be dead, and writing scramble
			-- shapes here would be a second opinion on something that already has an owner.
		elseif driveUntil > now then
			char:SetAttribute("Pose", "drive")
		elseif landUntil > now then
			char:SetAttribute("Pose", "land")
		elseif held then
			char:SetAttribute("Pose", "charge")
		else
			char:SetAttribute("Pose", "ride")
		end

		-- ---- Pump -------------------------------------------------------------------------
		if pumpQueued and not mounted then
			-- OFF THE STICK: a heave of his own body, and nothing here touches the pogo.
			pumpQueued = false
			local SC = M.scramble
			if now >= scrambleReadyAt then
				scrambleReadyAt = now + SC.cooldown
				local power = scrambleCharge ^ M.chargeCurve
				local scale = SC.jerkBaseScale + (1 - SC.jerkBaseScale) * power
				-- ALONG THE TORSO, not straight up in world space. Deliberately NOT along any
				-- axis of the stick -- he is not attached to it, and heaving along its up vector
				-- would fling him sideways whenever it happened to be lying flat, as though it
				-- were still carrying him. His own chest is the thing he can still aim: arch,
				-- roll, and the heave goes where he is pointing. That is what turns the thrust
				-- from a hop into the other half of the scramble, because it is how he covers
				-- ground rather than just leaving the floor.
				--
				-- Flattened into the play plane, since this is a 2.5D game and any Z component
				-- would only push him into the invisible corridor walls. If the chest happens to
				-- be facing straight down the Z axis there is no direction left to flatten, so it
				-- falls back to up rather than cancelling his one escape attempt to nothing.
				local chest = char:FindFirstChild("UpperTorso") or char:FindFirstChild("HumanoidRootPart")
				local aim = Vector3.new(0, 1, 0)
				if chest and chest:IsA("BasePart") then
					local look = chest.CFrame.LookVector
					local flat = Vector3.new(look.X, look.Y, 0)
					if flat.Magnitude > 0.1 then
						aim = flat.Unit
					end
				end
				launchAll(char, nil, aim * (SC.jerkSpeed * scale * wear.pump))
				driveUntil = now + M.drivePoseTime
			end
			scrambleCharge = 0
		elseif pumpQueued then
			pumpQueued = false
			local power = (charge ^ M.chargeCurve)
			-- Releasing the wound spring is the launch; restoring the free length here rather than
			-- waiting for the next frame means the spring and the impulse fire on the same tick.
			r.spring.FreeLength = r.baseFreeLength
			r.spring.Stiffness = r.baseStiffness
			if grounded or coyote then
				-- SYNC, not depth. The spring is already compressed by the charge, so how far it is
				-- compressed no longer says anything about timing. What does is which way the rig is
				-- travelling when you let go: still settling onto the stick and the spring's push
				-- adds to the rebound, already on the way up and most of it is spent.
				local upSpeed = r.shaft.AssemblyLinearVelocity:Dot(r.shaft.CFrame.UpVector)
				local quality = math.clamp(1 - upSpeed / M.pumpSyncSpeed, 0, 1)
				local scale = (M.pumpBaseScale + M.pumpChargeScale * power)
					* (1 + M.pumpPerfectBonus * quality)
					* driveAuthority
					* wear.pump
				-- Along the STICK's own up axis, which is what turns a lean into horizontal
				-- distance: tilted forward, part of the launch goes forward.
				launchAll(char, r.shaft, r.shaft.CFrame.UpVector * (M.pumpSpeed * scale))
			else
				launchAll(char, r.shaft, r.shaft.CFrame.UpVector * (M.airKickSpeed * driveAuthority))
			end
			charge = 0
			-- Hold the open, driven-through shape briefly so the kick reads on the body.
			driveUntil = now + M.drivePoseTime
			landUntil = 0
		end

		-- ---- Roll ---------------------------------------------------------------------------
		-- Happy Wheels roll: a continuous turn while the key is held, and NOTHING when it is not.
		-- The rider is never stood back up for free. Falling flat is a normal, recoverable state.
		-- NO STEERING OFF THE STICK. Not of the pogo, and not of himself either: once he is off,
		-- his entire movement vocabulary is the two scramble shapes, flipped against each other to
		-- shuffle along the floor. Letting him keep rolling his own body gave him a third verb that
		-- does not exist in the reference and made the scramble far too capable.
		local roll = if mounted then actions.lean() * leanAuthority else 0
		-- Hand the lean to the pose driver so the BODY shows which way you are committing: leaning
		-- back pulls him off the stick with his arms out straight and his spine arched, leaning
		-- forward punches the bars away from him. Scaled by lean authority, so a one-armed rider
		-- throws his weight about less convincingly too.
		char:SetAttribute("Lean", roll)
		-- Swap the touch buttons between stick controls and scramble controls. Actions has exposed
		-- this since it was written and nothing ever called it, so touch players never once got the
		-- scramble layout.
		actions.setDismounted(not mounted)

		-- How far from upright, 0 = standing, 90 = flat, 180 = inverted. Taken from the UP axis.
		-- An earlier version measured asin(RightVector.Y), which cannot tell upright from upside
		-- down -- it read a small, innocent angle while the handle was four studs BELOW the pad.
		local lean = math.acos(math.clamp(r.shaft.CFrame.UpVector.Y, -1, 1))

		local set = rollSet
		if set then
			local target = 0
			local budget = 0
			if roll ~= 0 then
				target = -roll * math.rad(M.rollSpeed) * wear.rollSpeed
				budget = M.rollTorque * wear.rollTorque
				if not grounded then
					budget *= M.airRollScale
				end
				-- Down on the floor you get extra leverage, so a wipeout is something you climb
				-- out of rather than something you wait out.
				if lean > M.floorRecoveryAngle then
					budget *= M.floorRecoveryBonus
				end
				-- A rider lying still has his body asleep, and a sleeping body ignores applied
				-- torque -- measured as a dead two-second pause before anything moved. Every
				-- assembly needs waking, not just the stick, because each limb sleeps separately.
				if r.shaft.AssemblyLinearVelocity.Magnitude < 0.1 then
					for assembly in set.rollers do
						assembly.AssemblyLinearVelocity += Vector3.new(0, 0.02, 0)
					end
				end
			end
			-- SPIN UP, don't snap to speed. Commanding the full rate outright is what made the roll
			-- read as a motor: the rig went from still to its top speed inside a frame and held it
			-- dead steady, so there was no weight to it and no sense of winding into a flip. Ramping
			-- the commanded rate gives the turn a beginning, and because letting go drops the torque
			-- budget to nothing rather than commanding zero, whatever spin he has built up CARRIES.
			local accel = M.rollAccel * wear.rollAccel
			rollRate += math.clamp(target - rollRate, -accel * dt, accel * dt)
			if roll == 0 then
				rollRate = 0
			else
				-- Bank a coast window proportional to the spin built so far, to be spent once the
				-- key is let go. A full-speed flip earns all of it; a small correction earns almost
				-- none, so precision near vertical is untouched.
				local spin = math.abs(rollRate)
					/ math.max(math.rad(M.rollSpeed) * wear.rollSpeed, 0.01)
				holdFullAt = now + M.rollCoastTime * math.clamp(spin, 0, 1)
			end

			-- The idle hold fades in rather than slamming on, so the rig carries its own spin out
			-- of a flip instead of stopping dead the frame the key comes up.
			local fade = math.clamp(1 - (holdFullAt - now) / math.max(M.rollCoastTime, 0.01), 0, 1)
			local hold = M.rollCoastTorque + (M.idleHoldTorque - M.rollCoastTorque) * fade

			-- budget is for the WHOLE rig and gets split by mass; the idle hold is stick-only, so
			-- that letting go of the controls leaves his body completely loose.
			if mounted then
				RollDriver.command(set, rollRate, budget, hold, false)
			else
				-- Everything released: no commanded rate, no torque anywhere, stick excluded. He
				-- is a loose body on the floor with two shapes and nothing else.
				RollDriver.command(set, 0, 0, 0, true)
			end
		end

		-- ---- Damage bias ------------------------------------------------------------------
		-- Lopsided damage means you hang and drive crooked, in proportion to how lopsided it is.
		-- Signed, so losing a piece of each side cancels out: still badly hurt, no longer wonky.
		local armBias = tonumber(char:GetAttribute("ArmBias")) or 0
		local legBias = tonumber(char:GetAttribute("LegBias")) or 0
		local twist = armBias * M.limb.sagTorque + legBias * M.limb.skewTorque
		-- Only while he is on it: this is the weight of a lopsided body hanging off the bars, and
		-- there is no such weight once he is not hanging off anything.
		if mounted and math.abs(twist) > 1 then
			r.shaft:ApplyAngularImpulse(Vector3.new(0, 0, twist * dt))
		end
	end)

	return function()
		pressedConn:Disconnect()
		releasedConn:Disconnect()
		stepConn:Disconnect()
		if rollSet then
			RollDriver.destroy(rollSet)
		end
		if rig then
			rig.spring.Stiffness = rig.baseStiffness
			rig.spring.FreeLength = rig.baseFreeLength
		end
	end
end

return PogoController
