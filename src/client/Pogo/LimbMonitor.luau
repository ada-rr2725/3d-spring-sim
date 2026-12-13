--!strict
-- Detects bones giving way, on the owning client, because only the owner can see its own impacts
-- at full fidelity. The server still decides what a report means and rate-limits it.
--
-- TWO DETECTORS, because there are two ways to break and only one of them is an impact.
--
--   1. IMPACT. The one-frame change in a part's speed -- "the slightest overboard in velocity".
--      Mass-independent, so thresholds stay readable while tuning. This catches everything that
--      gets hit, thrown or slammed.
--
--   2. THE WRENCH. A neck folded over against the floor while the body rolls on past it barely
--      changes the head's SPEED at all -- the head is close to stationary, the neck is simply
--      being bent further than it goes. The impact detector is blind to it by construction, and it
--      is the single most characteristic death in the reference: you roll, your head catches, it
--      folds, it goes. So the angle is watched directly, and only counts once the joint is past
--      what it should bend to AND something is still driving it there AND it has been held there
--      long enough that merely whipping through a steep angle mid-flip is survivable.
--
-- Reports are per SEGMENT now, one bone at a time, so an arm can be lost at the shoulder, the
-- elbow or the wrist.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local R = Config.Ragdoll
local D = Config.Damage
local RD = Config.Round
local player = Players.LocalPlayer

local LimbMonitor = {}

-- part name -> segment name. One part per segment now, so this is a straight rename rather than
-- the many-to-one it used to be.
local partToSegment: { [string]: string } = {}
for segmentName, def in R.segments do
	partToSegment[def.part] = segmentName
end

-- Degrees between two parts' up axes: how far the joint between them is bent.
local function bendBetween(a: BasePart, b: BasePart): number
	return math.deg(math.acos(math.clamp(a.CFrame.UpVector:Dot(b.CFrame.UpVector), -1, 1)))
end

function LimbMonitor.start(): () -> ()
	local lastVelocity: { [BasePart]: Vector3 } = {}
	local lastBreakAt: { [string]: number } = {}
	local reported: { [string]: boolean } = {}
	-- How long the neck has been folded past its limit.
	local neckBentSince = 0
	-- Nothing may break during the mount. Being seated on the stick is itself a sharp movement --
	-- his hands are pulled onto the bars and his feet lifted onto the pegs -- and that looked
	-- exactly like an impact: measured, a player arrived in the lobby with his left arm already
	-- torn off and lying on the floor, before he had touched a control.
	local graceUntil = 0
	local watching: Model? = nil

	local function reset()
		table.clear(lastVelocity)
		table.clear(lastBreakAt)
		table.clear(reported)
		neckBentSince = 0
		graceUntil = os.clock() + RD.spawnGrace
	end

	local charConn = player.CharacterAdded:Connect(reset)

	local stepConn = RunService.PostSimulation:Connect(function(dt: number)
		local char = player.Character
		if not char or char:GetAttribute("Alive") == false then
			return
		end
		-- CharacterAdded does not fire for a character that already existed when this started, so
		-- the grace is armed here too rather than only on the signal.
		if watching ~= char then
			watching = char
			reset()
		end

		local now = os.clock()
		if now < graceUntil then
			-- Still seat him first. Velocities keep updating so the frame the grace ends is not
			-- read as one enormous jump from nothing.
			for partName in partToSegment do
				local part = char:FindFirstChild(partName)
				if part and part:IsA("BasePart") then
					lastVelocity[part] = part.AssemblyLinearVelocity
				end
			end
			return
		end
		local remote = Net.limbBreak()

		local function report(segmentName: string)
			local last = lastBreakAt[segmentName] or -math.huge
			if now - last < R.breakCooldown then
				return
			end
			lastBreakAt[segmentName] = now
			reported[segmentName] = true
			remote:FireServer(segmentName)
		end

		-- ---- 1. Impacts ---------------------------------------------------------------------
		local headDeltaV = 0
		for partName, segmentName in partToSegment do
			local part = char:FindFirstChild(partName)
			if not (part and part:IsA("BasePart")) then
				continue
			end

			local v = part.AssemblyLinearVelocity
			local prev = lastVelocity[part]
			lastVelocity[part] = v
			if not prev then
				continue
			end
			local deltaV = (v - prev).Magnitude
			if partName == "Head" then
				headDeltaV = deltaV
			end

			if reported[segmentName] then
				continue
			end
			if char:GetAttribute(segmentName .. "State") ~= "intact" then
				reported[segmentName] = true
				continue
			end
			if deltaV < R.minImpactDeltaV then
				continue
			end

			local def = R.segments[segmentName]
			local group = R.jointGroup[def.joint] or "torso"
			local threshold = R.breakDeltaV[group] or 200
			if deltaV < threshold then
				continue
			end
			report(segmentName)
		end

		-- ---- 2. The wrench ------------------------------------------------------------------
		local head = char:FindFirstChild("Head")
		local chest = char:FindFirstChild("UpperTorso")
		if
			not reported.Head
			and head
			and chest
			and head:IsA("BasePart")
			and chest:IsA("BasePart")
			and char:GetAttribute("HeadState") == "intact"
		then
			local bend = bendBetween(head, chest)
			if bend >= D.headSnapAngle then
				neckBentSince += dt
			else
				neckBentSince = 0
			end

			-- Folded past the limit, held there, and still being driven into it. All three, which
			-- is what makes a low dV threshold safe here: hard riding produces dV spikes of 86
			-- routinely, but never while the neck is folded to 78 degrees.
			--
			-- There is no "or slammed into something hard" branch: a head that gets HIT is already
			-- handled by the impact detector above via breakDeltaV.neck. See Config/Damage.
			if neckBentSince >= D.headSnapHold and headDeltaV >= D.headSnapDeltaV then
				report("Head")
			end
		else
			neckBentSince = 0
		end
	end)

	return function()
		charConn:Disconnect()
		stepConn:Disconnect()
		reset()
	end
end

return LimbMonitor
