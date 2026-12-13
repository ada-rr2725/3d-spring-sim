--!strict
-- Owns the set of riders: their lifecycle, their limb state, and their deaths.
--
-- The body itself lives in RiderRig (joints, muscle tone, collision) and getting on and off the
-- stick lives in RiderMount. This module is the registry and the rules.
--
-- Damage is SEGMENT BY SEGMENT: an arm can be lost at the shoulder, the elbow or the wrist, and
-- whatever is below the break comes off still joined to itself -- a forearm leaves with its hand
-- attached. See Config/Ragdoll.chains.
--
-- Every injury is also charged against one number, FUNCTIONALITY, which is what finally decides
-- whether a rider is finished. Two ways to die of damage, then:
--   instantly    -- losing your head
--   by degrees   -- enough bones gone that the bleed takes functionality to zero
-- Everything short of that only changes how you move:
--   arms = grip  -> lose both hands and the grips are destroyed and you part company with the stick
--   legs = drive -> lose them and you ride on, badly

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Tags = require(Shared.Tags)
local Net = require(Shared.Net)
local RiderRig = require(script.Parent.RiderRig)
local RiderMount = require(script.Parent.RiderMount)
local Fn = require(Shared.Damage.Functionality)

local R = Config.Ragdoll
local D = Config.Damage

local RiderService = {}

type Rider = RiderRig.Rider

local riders: { [Player]: Rider } = {}

-- Thin pass-throughs so callers only ever need this module.
RiderService.setRagdollTone = RiderRig.setRagdollTone
RiderService.mount = RiderMount.mount
RiderService.dismount = RiderMount.dismount

-- ---------------------------------------------------------------------------------------------
-- Limb state
-- ---------------------------------------------------------------------------------------------

local function goneSet(rider: Rider): Fn.Gone
	local gone: Fn.Gone = {}
	for name, state in rider.limbState do
		if state == "gone" then
			gone[name] = true
		end
	end
	return gone
end

-- Recomputes functionality from what is missing and publishes it.
--
-- Note the two sums are deliberately different questions. `charge` costs INJURIES -- only the most
-- proximal break in each limb, so one arm off at the shoulder is one injury. `integrity` measures
-- how much limb is PHYSICALLY MISSING, counting every segment, because that is what decides how
-- much grip or drive he has left. Collapsing them into one number got the balance wrong in both
-- directions at once.
local function publish(rider: Rider)
	local gone = goneSet(rider)
	local charge = Fn.charge(gone)
	rider.charge = charge
	rider.bled = math.min(rider.bled, charge.bleedBudget)

	local level = math.clamp(
		D.maxFunctionality - charge.immediate - rider.bled,
		0,
		D.maxFunctionality
	)
	-- A corpse reads zero, whatever the segment arithmetic says.
	--
	-- Death and dismemberment are charged separately, and a crush does both: kill() zeroes him,
	-- then the reaction tears four limbs off, and each of those detachments publishes again. With
	-- the sum alone, a flattened body reported 46% functionality -- the cost of the limbs it had
	-- lost, with no term at all for having been killed outright.
	if rider.character:GetAttribute("Alive") == false then
		level = 0
	end
	rider.functionality = level

	local char = rider.character
	char:SetAttribute("Functionality", level)
	char:SetAttribute("Condition", Fn.band(level))
	char:SetAttribute("ArmIntegrity", Fn.integrity(gone, "arm"))
	char:SetAttribute("LegIntegrity", Fn.integrity(gone, "leg"))
	-- Signed, so the controller can lean him off-centre toward the side he has lost.
	char:SetAttribute("ArmBias", Fn.bias(gone, "arm"))
	char:SetAttribute("LegBias", Fn.bias(gone, "leg"))
	-- Still published for anything that wants a rough count, but nothing reads these to make a
	-- decision any more -- integrity above is the honest answer once bones go one at a time.
	--
	-- Counted from whether the HAND and FOOT survive, not from whether the grip and stance
	-- constraints exist. Those are created during the mount, which happens AFTER the first
	-- publish, so counting them reported a freshly spawned rider as having no arms and no legs.
	local arms, legs = 0, 0
	for name, segment in R.segments do
		if not gone[name] then
			if segment.grip then
				arms += 1
			elseif segment.stance then
				legs += 1
			end
		end
	end
	char:SetAttribute("ArmsIntact", arms)
	char:SetAttribute("LegsIntact", legs)
end

RiderService.publish = publish

-- Breaks a segment: the joint goes limp first (it dangles and drags) and only then detaches, so a
-- break reads as a break rather than an instant pop.
function RiderService.breakLimb(rider: Rider, segmentName: string)
	local def = R.segments[segmentName]
	if not def or rider.limbState[segmentName] ~= "intact" then
		return
	end
	rider.limbState[segmentName] = "limp"
	rider.character:SetAttribute(segmentName .. "State", "limp")

	local joint = rider.joints[def.joint]
	if joint then
		RiderRig.applyTone(joint, R.limp)
	end

	task.delay(R.limpBeforeDetach, function()
		if rider.limbState[segmentName] ~= "limp" or not rider.character.Parent then
			return
		end
		RiderService.detachLimb(rider, segmentName)
	end)
end

-- Takes a segment off, and everything below it in the same limb with it.
--
-- Only THIS segment's joint is disabled. The pieces further down stay joined to one another, which
-- is the whole point of segmenting the body: snap an elbow and the forearm tumbles away with the
-- hand still on the end of it, rather than a hand being left hanging in mid-air where the wrist
-- used to be.
function RiderService.detachLimb(rider: Rider, segmentName: string, scatter: Vector3?)
	local def = R.segments[segmentName]
	if not def or rider.limbState[segmentName] == "gone" then
		return
	end

	-- Break the joint that holds the whole group on.
	local joint = rider.joints[def.joint]
	if joint then
		joint.Enabled = false
	end
	local socket = rider.sockets[def.joint]
	if socket then
		socket.Enabled = false
	end

	local falling = { segmentName }
	for _, distal in Fn.distal(segmentName) do
		table.insert(falling, distal)
	end

	local lostGrip, lostStance = false, false
	for _, name in falling do
		local piece = R.segments[name]
		if not piece or rider.limbState[name] == "gone" then
			continue
		end
		rider.limbState[name] = "gone"
		rider.character:SetAttribute(name .. "State", "gone")

		local part = rider.character:FindFirstChild(piece.part)
		if part and part:IsA("BasePart") then
			CollectionService:AddTag(part, Tags.DetachedLimb)
			part.CanCollide = true
			if scatter then
				-- SET the velocity, do not apply an impulse. An impulse in the same frame that the
				-- joint is disabled gets eaten: the constraint is still live for that step and
				-- simply absorbs it, which is why the first version of this threw limbs at a
				-- measured 0-2 studs/s. Assigning velocity is immediate and mass-independent, and
				-- `scatter` is already a speed.
				part.AssemblyLinearVelocity = scatter
				part.AssemblyAngularVelocity =
					Vector3.new(0, 0, (math.random() - 0.5) * 2 * R.crushScatterSpin)
				-- Let the debris out THROUGH the slab that just landed on it. A crush buries these
				-- parts inside an anchored piece, so a solid limb is trapped in geometry however
				-- hard it is thrown -- the other half of why nothing flew. Non-solid just long
				-- enough to clear, then solid again so it tumbles and settles honestly.
				part.CanCollide = false
				task.delay(R.crushDebrisGhostTime, function()
					if part.Parent then
						part.CanCollide = true
					end
				end)
			end
			-- Tidied up after a while, or a long round leaves the well carpeted in arms.
			task.delay(R.detachedLifetime, function()
				if part.Parent then
					pcall(function()
						part:Destroy()
					end)
				end
			end)
		end

		-- The hand IS the grip and the foot IS the stance, so losing either -- directly or because
		-- something above it broke -- is what actually ends that hold. Keying this off the hand
		-- rather than off "an arm was damaged" is why a lost forearm costs you the handle too.
		if piece.grip then
			lostGrip = true
			local c = rider.gripConstraints[piece.side]
			if c then
				c:Destroy()
				rider.gripConstraints[piece.side] = nil
			end
		end
		if piece.stance then
			lostStance = true
			local c = rider.stanceConstraints[piece.side]
			if c then
				c:Destroy()
				rider.stanceConstraints[piece.side] = nil
			end
		end

		Net.limbLost():FireAllClients(rider.player, name)
	end
	local _ = lostStance

	publish(rider)

	-- No hands left, nothing holding the bars.
	if lostGrip and not (rider.gripConstraints.Left or rider.gripConstraints.Right) then
		RiderMount.dismount(rider)
	end
	if segmentName == "Head" and R.headLossIsFatal then
		RiderService.kill(rider, "decapitated")
	elseif rider.functionality <= D.deathAt then
		RiderService.kill(rider, "mangled")
	end
end

-- Things that want to know when a rider dies.
--
-- A list rather than a direct call into a respawn module, because WHAT HAPPENS NEXT is not this
-- module's business: in the lobby death means a fresh pogo in three seconds, and in an active round
-- it will mean spectating until the round ends. RiderService decides that you died; something else
-- decides what that costs you.
local deathListeners: { (Rider, string) -> () } = {}

function RiderService.onDeath(fn: (Rider, string) -> ())
	table.insert(deathListeners, fn)
end

function RiderService.kill(rider: Rider, cause: string)
	if rider.character:GetAttribute("Alive") == false then
		return
	end
	rider.functionality = 0
	rider.character:SetAttribute("Functionality", 0)
	rider.character:SetAttribute("Condition", "dead")
	rider.character:SetAttribute("Alive", false)
	rider.character:SetAttribute("DeathCause", cause)
	RiderRig.setRagdollTone(rider, "dead")
	RiderMount.dismount(rider)
	Net.eliminated():FireAllClients(rider.player, cause)

	-- Spawned, so one listener erroring cannot stop the others or unwind the kill itself.
	for _, fn in deathListeners do
		task.spawn(fn, rider, cause)
	end
end

-- ---------------------------------------------------------------------------------------------
-- Lifecycle
-- ---------------------------------------------------------------------------------------------

local function setupCharacter(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	local root = character:WaitForChild("HumanoidRootPart") :: BasePart

	-- Switch the Humanoid state machine off rather than hacking WalkSpeed or ChangeState.
	-- All movement in this game is our own physics.
	pcall(function()
		(humanoid :: any).EvaluateStateMachine = false
	end)
	humanoid.BreakJointsOnDeath = false

	-- The default Animate script plays walk and jump clips that fight the ragdoll pose.
	local animate = character:FindFirstChild("Animate")
	if animate then
		animate:Destroy()
	end

	local joints, sockets = RiderRig.collectJoints(character)

	local rider: Rider = {
		player = player,
		character = character,
		humanoid = humanoid,
		root = root,
		pogo = nil,
		joints = joints,
		sockets = sockets,
		gripConstraints = {},
		stanceConstraints = {},
		mountParts = {},
		limbState = {},
		functionality = D.maxFunctionality,
		bled = 0,
		charge = { immediate = 0, bleedBudget = 0, bleedRate = 0 },
		cleanups = {},
	}
	for segmentName in R.segments do
		rider.limbState[segmentName] = "intact"
		character:SetAttribute(segmentName .. "State", "intact")
	end

	for name, joint in joints do
		CollectionService:AddTag(joint, Tags.BreakableJoint)
		joint:SetAttribute("Group", R.jointGroup[name] or "torso")
	end

	character:SetAttribute("Alive", true)
	character:SetAttribute("DeathCause", "")
	CollectionService:AddTag(character, Tags.PogoRider)

	riders[player] = rider
	publish(rider)
	-- Order matters: make the body solid and toned BEFORE mounting, so the holds are created
	-- against a body that already has its final collision and joint behaviour.
	RiderRig.setupCollision(character)
	RiderRig.openJointLimits(rider)
	RiderRig.setRagdollTone(rider, "alive")
	-- Before mounting, and deliberately not part of the mount: this one has to outlive it.
	RiderRig.holdToPlane(rider)
	RiderMount.mount(rider)

	return rider
end

local function teardown(player: Player)
	local rider = riders[player]
	if not rider then
		return
	end
	for _, fn in rider.cleanups do
		task.spawn(fn)
	end
	if rider.pogo then
		rider.pogo.model:Destroy()
	end
	riders[player] = nil
end

function RiderService.get(player: Player): Rider?
	return riders[player]
end

function RiderService.all(): { [Player]: Rider }
	return riders
end

function RiderService.start(): () -> ()
	local connections: { RBXScriptConnection } = {}

	local function onPlayer(player: Player)
		table.insert(connections, player.CharacterAdded:Connect(function(character)
			teardown(player)
			setupCharacter(player, character)
		end))
		table.insert(connections, player.CharacterRemoving:Connect(function()
			teardown(player)
		end))
		if player.Character then
			teardown(player)
			setupCharacter(player, player.Character)
		end
	end

	table.insert(connections, Players.PlayerAdded:Connect(onPlayer))
	table.insert(connections, Players.PlayerRemoving:Connect(teardown))
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end

	-- Client -> server limb reports. The owning client is the only party that can see its own
	-- impacts, but the server still decides what they mean, and the rate limit is non-negotiable.
	local allowBreak, forgetBreak = Net.rateLimiter(Net.RATE_LIMITS.ReportLimbBreak)
	table.insert(connections, Net.limbBreak().OnServerEvent:Connect(function(player, limbName)
		if not allowBreak(player) then
			return
		end
		if not Net.isValidLimb(limbName) then
			return
		end
		local rider = riders[player]
		if rider and rider.character:GetAttribute("Alive") then
			RiderService.breakLimb(rider, limbName :: string)
		end
	end))
	table.insert(connections, Players.PlayerRemoving:Connect(forgetBreak))

	-- ---- The bleed --------------------------------------------------------------------------
	-- Each injury leaks a fixed further number of points away after the drop it caused, then
	-- stops. That bound is the difference between "losing an arm makes you worse" and "losing an
	-- arm kills you on a timer" -- see Config/Damage for why this game wants the former.
	--
	-- Coarse on purpose: a slow drain has nothing to gain from running per frame, and this walks
	-- every rider in the well.
	local sinceBleed = 0
	table.insert(connections, RunService.PostSimulation:Connect(function(dt: number)
		sinceBleed += dt
		if sinceBleed < D.bleedTick then
			return
		end
		local step = sinceBleed
		sinceBleed = 0

		for _, rider in riders do
			if rider.character:GetAttribute("Alive") == false then
				continue
			end
			local charge = rider.charge
			if charge.bleedRate <= 0 or rider.bled >= charge.bleedBudget then
				continue
			end
			rider.bled = math.min(rider.bled + charge.bleedRate * step, charge.bleedBudget)
			publish(rider)
			if rider.functionality <= D.deathAt then
				RiderService.kill(rider, "bled")
			end
		end
	end))

	-- A hand dragged right off the handlebar lets go. See RiderMount.checkGripStretch for why the
	-- grip can stretch at all; this is the watchdog that stops a stuck rig from drawing a rider
	-- with his arms stretched across the screen, and routes him into the scramble instead.
	local sinceGrip = 0
	table.insert(connections, RunService.PostSimulation:Connect(function(dt: number)
		sinceGrip += dt
		if sinceGrip < Config.Pogo.gripBreakInterval then
			return
		end
		sinceGrip = 0

		for _, rider in riders do
			if rider.character:GetAttribute("Mounted") ~= true then
				continue
			end
			if RiderMount.checkGripStretch(rider) > 0 then
				if next(rider.gripConstraints) == nil then
					-- Nothing left holding the bar, so take him off it properly rather than
					-- leaving him mounted with no grips.
					RiderMount.dismount(rider)
				end
				publish(rider)
			end
		end
	end))

	return function()
		for _, c in connections do
			c:Disconnect()
		end
		for player in riders do
			teardown(player)
		end
	end
end

export type RiderHandle = Rider

return RiderService
