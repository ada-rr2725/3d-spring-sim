--!strict
-- What a crush LOOKS like. The decision was already made elsewhere.
--
-- Crush is a grid verdict, not a collision: the falling pieces are anchored and driven by CFrame,
-- so letting the engine resolve a piece overlapping a ragdoll fires the ragdoll across the map --
-- measured once at Y=974. VerdictService therefore decides, from the occupancy grid, that a rider
-- was standing where a piece locked. This module is everything that happens next, and none of it
-- is allowed to change the outcome.
--
-- THE JOB IS TO BE UNMISSABLE. A crush that quietly sets Alive=false is the single worst moment
-- this game could have: the whole pitch rests on watching somebody else get flattened. So it
-- squashes the torso, takes limbs off, and throws them clear, in that order, on the same frame the
-- verdict lands. The gore of the reference is replaced by scale and timing -- a hard squash, four
-- limbs tumbling away, a dry crack -- which reads as brutal without being graphic.
--
-- SQUASH IS A SIZE WRITE, NOT A FORCE. Pressing a ragdoll flat with physics means fighting the
-- solver over a body that is also jointed to itself, which is slow and looks like jitter. Writing
-- Size directly is instant, free, and cannot fail.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Tags = require(Shared.Tags)

local R = Config.Ragdoll

local CrushReaction = {}

-- Torso parts get squashed; limbs get thrown. The head is deliberately NOT squashed -- a flattened
-- head reads as a bug rather than as damage, and it is about to come off anyway.
local SQUASH_PARTS = { "UpperTorso", "LowerTorso", "HumanoidRootPart" }

-- Which segments are thrown clear, most expendable first.
--
-- Ordered rather than random so a crush always looks like a crush: the extremities go first and
-- the big bones after, which leaves a recognisable flattened torso behind however many come off.
-- Taking limbs at random sometimes left a rider with one arm and a head and no body language.
--
-- Hands and feet were added when the count went from four to everything: four limbs coming off
-- read as a body being disassembled, where the whole set coming apart at once reads as a body
-- being destroyed, which is the moment this is for.
local SCATTER_ORDER = {
	"LeftHand",
	"RightHand",
	"LeftFoot",
	"RightFoot",
	"LeftLowerArm",
	"RightLowerArm",
	"LeftLowerLeg",
	"RightLowerLeg",
	"LeftUpperArm",
	"RightUpperArm",
	"LeftUpperLeg",
	"RightUpperLeg",
	-- THE HEAD GOES LAST, and it has to go at all, because the camera locks onto it the moment he
	-- dies (see PlayCamera's focusPart). The torso is pinned where it was flattened so the corpse
	-- cannot sink through the floor, so a head still jointed to it cannot move -- and the camera
	-- would then hold on a motionless head while the rest of him flew out of shot, which is the
	-- opposite of the intended effect. Detaching it is safe at this point: RiderService.kill has
	-- already run and returns early once Alive is false, so this cannot relabel the death as a
	-- decapitation.
	"Head",
}

-- The head is thrown deliberately softly. Everything else is debris and should leave hard, but
-- the camera is riding the head, and a head leaving at full scatter speed is simply gone before
-- the player has registered what happened.
local HEAD_SCATTER_SCALE = 0.42

-- Squashes the torso toward the crush plane and holds it there.
local function squash(character: Model, scale: number, seconds: number)
	for _, name in SQUASH_PARTS do
		local part = character:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			local target = Vector3.new(
				part.Size.X,
				math.max(part.Size.Y * scale, 0.05),
				part.Size.Z
			)
			-- Tweened rather than set, so there is a visible instant of giving way. Twelve
			-- hundredths of a second is about three frames: enough to read, too short to dodge.
			TweenService:Create(part, TweenInfo.new(seconds, Enum.EasingStyle.Quad), {
				Size = target,
			}):Play()
		end
	end
end

-- `detach` is RiderService.detachLimb, passed in rather than required.
--
-- RiderService requires this module to run a crush, so requiring it back would be a cycle. Taking
-- the one function it needs as an argument keeps the dependency pointing one way, which matters
-- more here than brevity: a require cycle in Luau fails at load with an error that names neither
-- module usefully.
export type Detach = (any, string, Vector3?) -> ()

-- Runs the whole reaction. `at` is where the piece came down, `squareness` is 0 to 1 for how
-- directly it landed on him -- a glancing clip scatters less than a slab straight down the middle.
function CrushReaction.apply(rider: any, at: Vector3, squareness: number, detach: Detach)
	local character = rider.character
	local square = math.clamp(squareness, 0, 1)

	-- ANNOUNCED FIRST, BEFORE ANYTHING IS TAKEN OFF HIM. This used to be the last line of the
	-- function, which was wrong in a way that only showed up in the audio: detaching the limbs
	-- fires a limb-lost event each, so all thirteen reached the client BEFORE it had been told a
	-- crush was happening, and its "hush the individual snaps during a crush" window opened too
	-- late to hush anything. The crush is the event; the limbs coming off are its consequences.
	--
	-- Told to every client, not just the victim's: watching somebody else get flattened is the
	-- point of the game, and the effect needs the impact POSITION, which cannot be recovered from
	-- the body afterwards because the pieces are about to be thrown.
	Net.crushed():FireAllClients(rider.player, at, square)

	squash(character, R.crushSquashScale, R.crushSquashTime)

	-- Collision off, so a flattened body is not then kicked around by the piece sitting on top of
	-- it -- and PINNED, so it stays where it was flattened.
	--
	-- Collision off alone was not enough and had the opposite effect to the one intended: with
	-- nothing to rest on, the corpse fell straight through the floor and was measured 132 studs
	-- below the lobby a second after dying. You are given a moment to look at your own death
	-- before choosing what to do next, so the body sinking out of the world is exactly the wrong
	-- thing for it to do. Anchoring costs nothing -- it is dead, nothing else will move it -- and
	-- the limbs thrown clear are separate assemblies, so they still fly.
	if R.crushDisablesCollision then
		for _, d in character:GetDescendants() do
			if d:IsA("BasePart") and not CollectionService:HasTag(d, Tags.DetachedLimb) then
				d.CanCollide = false
			end
		end
		for _, name in SQUASH_PARTS do
			local part = character:FindFirstChild(name)
			if part and part:IsA("BasePart") then
				part.Anchored = true
			end
		end
	end

	-- Throw limbs clear, away from the impact and upward, so they arc instead of sliding.
	local thrown = 0
	for _, segment in SCATTER_ORDER do
		if thrown >= R.crushDetachCount then
			break
		end
		if rider.limbState[segment] ~= "gone" then
			local part = character:FindFirstChild(R.segments[segment].part)
			local away = Vector3.new(0, 1, 0)
			if part and part:IsA("BasePart") then
				local delta = part.Position - at
				-- Flattened in the play plane: the scatter has to stay in the plane the camera can
				-- see, or limbs vanish into the depth the player cannot watch them in.
				local flat = Vector3.new(delta.X, 0, 0)
				if flat.Magnitude < 0.1 then
					flat = Vector3.new(if math.random() < 0.5 then -1 else 1, 0, 0)
				end
				-- Spread the fan so they do not all leave on the same line. Without this the whole
				-- set departs as one clump, which reads as a single object rather than a body
				-- coming apart.
				local lift = R.crushScatterLift * (0.5 + math.random() * 1.3)
				away = (flat.Unit + Vector3.new(0, lift, 0)).Unit
			end
			-- Speed varies per limb for the same reason, and the floor is higher than it was: a
			-- limb that merely topples off does not read as an explosion.
			local speed = R.crushScatterSpeed * (0.8 + 0.45 * square) * (0.85 + math.random() * 0.4)
			if segment == "Head" then
				speed *= HEAD_SCATTER_SCALE
				-- And upward rather than outward, so it arcs up into frame instead of being fired
				-- off sideways past the edge of the screen.
				away = (away + Vector3.new(0, 1.1, 0)).Unit
			end
			detach(rider, segment, away * speed)
			thrown += 1
		end
	end

end

return CrushReaction
