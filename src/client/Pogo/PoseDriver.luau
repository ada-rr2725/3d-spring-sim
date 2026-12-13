--!strict
-- Drives the rider's body pose, which is what makes him look alive.
--
-- Every joint on an upgraded R15 rig is always pulling toward a target pose. With no animation
-- playing, that target never changes and the rider is a mannequin -- the thing that was wrong
-- before this module existed. Here we set that target ourselves every frame.
--
-- Because the joints are force-based, the pose is a REQUEST the body pulls toward with limited
-- strength. He visibly strains toward it, gets overpowered by hard landings, and a broken joint
-- ignores it completely. The pose never moves him directly; it changes the shape he is fighting
-- to hold, and the physics does the rest.
--
-- Dismounted, that is the whole locomotion system: alternating CURL and EXTEND shifts his mass
-- back and forth along the floor and inches him forward, the way a worm moves. Slow, undignified,
-- and exactly the last-ditch scramble Happy Wheels gives you after an ejection.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Tags = require(Shared.Tags)
local Fn = require(Shared.Damage.Functionality)

local P = Config.Poses
local RG = Config.Ragdoll

local PoseDriver = {}

type Angles = { x: number, y: number, z: number }

-- Every joint named by any pose or overlay, resolved once.
local tracked: { string } = {}
do
	local seen: { [string]: boolean } = {}
	local function note(pose)
		for jointName in pose do
			if not seen[jointName] then
				seen[jointName] = true
				table.insert(tracked, jointName)
			end
		end
	end
	for _, pose in P.poses do
		note(pose)
	end
	for _, overlay in P.leanOverlay do
		note(overlay)
	end
	table.sort(tracked)
end

-- Which bone's condition governs a joint -- now exactly one, since a joint holds exactly one
-- segment on. This used to map a shoulder, elbow and wrist all to the same whole "arm", so a rider
-- with a snapped wrist stopped being posed from the shoulder down. Per segment, only the joints
-- below the break go slack and the rest of the limb keeps holding its shape, which is both correct
-- and far better looking.
--
-- Torso joints return nil: there is no segment to lose, so they are always driven.
local function segmentForJoint(jointName: string): string?
	return Fn.segmentForJoint(jointName)
end

-- The shape he is being asked to hold: a base pose, plus the lean overlay on top of it.
--
-- Leaning has to ADD to whatever he is already doing rather than replace it, because you steer
-- while riding, charging, landing and kicking alike. Keeping it a delta means one overlay per
-- direction instead of a separate pose for every combination -- which would be twenty poses that
-- all have to be kept in agreement with each other by hand.
local function targetAngles(poseName: string, jointName: string, lean: number): Angles
	local pose = P.poses[poseName]
	local j = pose and pose[jointName]
	local x, y, z = 0, 0, 0
	if j then
		x, y, z = j.x or 0, j.y or 0, j.z or 0
	end

	if lean ~= 0 then
		local overlay = (lean > 0) and P.leanOverlay.forward or P.leanOverlay.back
		local d = overlay[jointName]
		if d then
			local w = math.min(math.abs(lean), 1)
			x += (d.x or 0) * w
			y += (d.y or 0) * w
			z += (d.z or 0) * w
		end
	end
	return { x = x, y = y, z = z }
end

function PoseDriver.start(actions: any): () -> ()
	local player = Players.LocalPlayer

	local joints: { [string]: AnimationConstraint } = {}
	local current: { [string]: Angles } = {}
	local boundTo: Model? = nil
	local nextRebind = 0
	local lastPose: string? = nil

	local function bind(char: Model)
		table.clear(joints)
		table.clear(current)
		for _, d in char:GetDescendants() do
			if d:IsA("AnimationConstraint") then
				joints[d.Name] = d
			end
		end
		for _, name in tracked do
			current[name] = { x = 0, y = 0, z = 0 }
		end
		boundTo = char
	end

	-- Which shape he is trying to hold right now.
	local function choosePose(char: Model): string
		if char:GetAttribute("Mounted") ~= true then
			-- Off the stick: the player drives the worm directly.
			if actions.extend and actions.extend() then
				return "extend"
			elseif actions.curl and actions.curl() then
				return "curl"
			end
			return "slack"
		end
		-- On the stick the controller publishes what it is doing, so the pose follows the
		-- bounce rather than guessing at it.
		local state = char:GetAttribute("Pose")
		if state == "charge" or state == "drive" or state == "land" then
			return state :: string
		end
		return "ride"
	end

	local conn = RunService.PreSimulation:Connect(function(dt: number)
		local char = player.Character
		if not char or not char.Parent then
			boundTo = nil
			return
		end
		if boundTo ~= char then
			bind(char)
		elseif nextRebind < os.clock() then
			-- A character exists before its joints finish replicating from the server, so the
			-- first bind can legitimately find NOTHING and would then cache that emptiness
			-- forever -- the pose driver runs every frame writing to an empty table and the rider
			-- never moves. Re-bind while any joint we pose is still missing.
			nextRebind = os.clock() + 0.25
			for _, name in tracked do
				if not (joints[name] and joints[name].Parent) then
					bind(char)
					break
				end
			end
		end

		local poseName = choosePose(char)
		-- Published by PogoController: -1 is leaning back (away from the stick), +1 is leaning
		-- forward (punching the bars over). Zero while dismounted, where lean means nothing.
		local lean = 0
		if char:GetAttribute("Mounted") == true then
			lean = tonumber(char:GetAttribute("Lean")) or 0
		end

		-- Changing shape has to WAKE him -- but only when he is off the stick. A body lying still
		-- has its assemblies asleep, and a sleeping assembly ignores the joint torques a pose
		-- applies, which is why the dismounted scramble was once measured moving exactly 0.00 studs
		-- over three full curl/extend cycles. Each limb is its own assembly once ragdolled, so
		-- every part needs the nudge, not just the torso.
		--
		-- Mounted he is sitting on a live spring and never sleeps, and the mounted poses now change
		-- several times a second as he lands, charges and kicks -- so nudging there would be
		-- injecting free energy into the rig on every pump.
		if poseName ~= lastPose then
			lastPose = poseName
			if char:GetAttribute("Mounted") ~= true then
				for _, d in char:GetDescendants() do
					if d:IsA("BasePart") and not d.Anchored then
						d.AssemblyLinearVelocity += Vector3.new(0, 0.03, 0)
					end
				end
			end
		end

		-- Off the stick, changing shape IS the locomotion, so it blends far harder there.
		local rate = if char:GetAttribute("Mounted") == true then P.blendRate else P.scrambleBlendRate
		local alpha = math.clamp(dt * rate, 0, 1)

		for _, name in tracked do
			local joint = joints[name]
			local cur = current[name]
			if not (joint and joint.Parent and cur) then
				continue
			end
			-- A broken or detached limb has no strength to hold a shape, so asking it to is
			-- pointless; leaving its target alone lets it dangle honestly.
			local segment = segmentForJoint(name)
			if segment then
				local state = char:GetAttribute(segment .. "State")
				if state == "limp" or state == "gone" then
					continue
				end
			end

			local tgt = targetAngles(poseName, name, lean)
			cur.x += (tgt.x - cur.x) * alpha
			cur.y += (tgt.y - cur.y) * alpha
			cur.z += (tgt.z - cur.z) * alpha

			-- SET rather than multiply. The engine docs show `Transform = extra * Transform` for
			-- layering on top of a playing animation, which relies on the Animator rewriting
			-- Transform first. Nothing is animating this rig, so multiplying would compound every
			-- frame and spin the limb up without limit.
			joint.Transform = CFrame.Angles(math.rad(cur.x), math.rad(cur.y), math.rad(cur.z))
		end
	end)

	return function()
		conn:Disconnect()
		table.clear(joints)
		table.clear(current)
	end
end

return PoseDriver
