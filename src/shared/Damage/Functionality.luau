--!strict
-- The functionality rules, in one place, shared by both sides.
--
-- The SERVER owns the number -- it charges injuries, runs the bleed and decides death, per
-- CLAUDE.md -- and the CLIENT reads it back to scale its own movement. So both sides have to agree
-- exactly what a given number means. Putting the arithmetic in Config would make Config hold
-- behaviour; duplicating it either side would let the two drift. It lives here.
--
-- Nothing in this module touches the DataModel or holds state. Given a set of missing segments it
-- returns numbers, which makes it the one part of the damage system that can be reasoned about
-- without a playtest.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage:WaitForChild("Shared").Config)

local D = Config.Damage
local R = Config.Ragdoll

local Functionality = {}

export type Gone = { [string]: boolean }

export type Charge = {
	-- Points already lost outright.
	immediate: number,
	-- Points still to leak away, and how fast they leak.
	bleedBudget: number,
	bleedRate: number,
}

export type Scale = {
	rollSpeed: number,
	rollTorque: number,
	rollAccel: number,
	chargeTime: number,
	pump: number,
}

-- Total weight of every segment of a kind, and of each kind on each side, computed once. Used as
-- the denominator for integrity, so the cost table stays the single source of "how much does this
-- bone matter" and there is no second list of weights to keep in step with it.
local kindWeight: { [string]: number } = {}
local sideWeight: { [string]: number } = {}
for name, def in R.segments do
	local cost = D.segmentCost[name]
	if cost then
		kindWeight[def.kind] = (kindWeight[def.kind] or 0) + cost.immediate
		local key = def.kind .. def.side
		sideWeight[key] = (sideWeight[key] or 0) + cost.immediate
	end
end

-- What a set of missing segments costs.
--
-- Only the FIRST missing segment in each chain is charged. Losing an arm at the shoulder takes the
-- forearm and hand with it, and charging those as well would count one arm three times -- which
-- would have made a single clean shoulder break instantly fatal.
function Functionality.charge(gone: Gone): Charge
	local immediate, budget, rate = 0, 0, 0
	for _, chain in R.chains do
		for _, segment in chain do
			if gone[segment] then
				local cost = D.segmentCost[segment]
				if cost then
					immediate += cost.immediate
					budget += cost.bleed
					rate += cost.bleedRate
				end
				-- Everything below this in the chain came off with it and is already paid for.
				break
			end
		end
	end
	if D.bleedToDeath and rate > 0 then
		budget = math.huge
	end
	return { immediate = immediate, bleedBudget = budget, bleedRate = rate }
end

-- How much of a kind of limb is left, 0 to 1. This is what movement authority is built on rather
-- than a count of whole limbs, because with per-bone loss "how many arms has he got" has no honest
-- answer -- an arm missing its hand is neither two arms nor one.
-- Pass `side` ("Left"/"Right") to ask about one side only.
function Functionality.integrity(gone: Gone, kind: string, side: string?): number
	local total = if side then sideWeight[kind .. side] else kindWeight[kind]
	if not total or total <= 0 then
		return 1
	end
	local lost = 0
	for name, def in R.segments do
		if def.kind == kind and (side == nil or def.side == side) and gone[name] then
			local cost = D.segmentCost[name]
			if cost then
				lost += cost.immediate
			end
		end
	end
	return math.clamp(1 - lost / total, 0, 1)
end

-- How lopsided the damage is, -1 (all the loss on the right) to +1 (all on the left).
--
-- Damage should be FELT, not just counted: a rider missing one arm hangs off the bar crooked and a
-- rider missing one leg drives crooked. That needs a signed number rather than a total, because a
-- rider who has lost a piece of each side is balanced again even though he is badly hurt.
function Functionality.bias(gone: Gone, kind: string): number
	return Functionality.integrity(gone, kind, "Right") - Functionality.integrity(gone, kind, "Left")
end

-- Movement multipliers for a functionality level. 1.0 everywhere at full health.
--
-- The curve is shaped rather than linear: `shapeCurve` above 1 holds you near full strength
-- through the first injury and then drops away, so the first thing to go frightens you more than
-- it slows you and the third is crippling. A straight line made every injury feel like the same
-- grey mush.
function Functionality.scale(level: number): Scale
	local health = math.clamp(level / math.max(D.maxFunctionality, 1), 0, 1)
	local t = 1 - health ^ D.shapeCurve
	local function toward(atZero: number): number
		return 1 + (atZero - 1) * t
	end
	return {
		rollSpeed = toward(D.rollSpeedAtZero),
		rollTorque = toward(D.rollTorqueAtZero),
		rollAccel = toward(D.rollAccelAtZero),
		chargeTime = toward(D.chargeTimeAtZero),
		pump = toward(D.pumpAtZero),
	}
end

-- Which named band a level falls in. Published as an attribute so presentation can react to a
-- state CHANGE instead of watching a number tick, which is the difference between a HUD that
-- tells you something and one that is just a readout.
function Functionality.band(level: number): string
	for _, b in D.bands do
		if level >= b.at then
			return b.name
		end
	end
	return D.bands[#D.bands].name
end

-- Everything in a chain after `segment`, i.e. what comes off with it. Returns an empty list for a
-- segment that is already the end of its chain.
function Functionality.distal(segment: string): { string }
	for _, chain in R.chains do
		for i, name in chain do
			if name == segment then
				local out = {}
				for j = i + 1, #chain do
					table.insert(out, chain[j])
				end
				return out
			end
		end
	end
	return {}
end

-- Joint name -> the one segment that joint holds on. Built once.
--
-- Needed because joints and segments are indexed differently and several places have to cross
-- between them: muscle tone is applied per JOINT but must skip joints whose segment has already
-- gone, and the pose driver needs to know which segment's condition governs a given joint. An
-- earlier version of that lookup indexed the limb table by joint name, which silently matched
-- nothing at all -- so tone was still being written to joints that no longer held anything.
local jointToSegment: { [string]: string } = {}
for name, def in R.segments do
	jointToSegment[def.joint] = name
end
table.freeze(jointToSegment)

function Functionality.segmentForJoint(jointName: string): string?
	return jointToSegment[jointName]
end

return Functionality
