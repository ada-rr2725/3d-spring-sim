--!strict
-- Decides who dies, and why.
--
-- Crush is a GRID VERDICT, not a physics collision. The falling pieces are anchored and moved by
-- CFrame, so when one of them overlaps a ragdoll the engine resolves the overlap by firing the
-- ragdoll out of the way -- confirmed in testing, where a rider dropped into a landing column was
-- launched to Y=974. That is unfair, unreadable at speed, and expensive. So the grid decides: if a
-- piece settles into the cell a rider occupies, he is crushed, and the visible squash is a
-- scripted reaction to a decision already made.
--
-- Suffocation is the complement: a flood fill from the open top of the well marks every cell air
-- can still reach, and anything it cannot reach is sealed. Sit in a sealed pocket past the grace
-- period and you smother.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local Config = require(ReplicatedStorage.Shared.Config)
local Tags = require(ReplicatedStorage.Shared.Tags)
local Occupancy = require(ReplicatedStorage.Shared.Arena.Occupancy)
local RiderService = require(script.Parent.Parent.Rig.RiderService)
local CrushReaction = require(script.Parent.Parent.Rig.CrushReaction)
local ArenaService = require(script.Parent.ArenaService)
local Arena = require(script.Parent.Arena)

local G = Config.Grid
local R = Config.Round
local RD = Config.Ragdoll

local VerdictService = {}

-- How long each player has been sealed in, so suffocation has a dreadful pause rather than being
-- instant. Keyed by player so it clears itself when they leave.
type SealedClock = { [Player]: number }

-- Which grid cell a world position falls in. Returns nil outside the well entirely.
local function cellAt(position: Vector3): (number?, number?)
	local origin = G.originOffset
	local x = math.floor((position.X - origin.X) / G.cellSize + 0.5)
	local y = math.floor((position.Y - origin.Y) / G.cellSize + 0.5)
	if x < 0 or x >= G.columns or y < 0 or y >= G.rows then
		return nil, nil
	end
	return x, y
end

-- The cells a rider's body actually occupies, and which part put him in each. Checking only the
-- torso misses a rider whose head is in the landing column while his hips are clear, which would
-- read as a piece passing clean through him.
--
-- The PART is kept, not just the cell, because the crush reaction needs to know where on his body
-- the piece came down: a slab landing on his chest and one clipping his head are the same verdict
-- but should not look the same.
-- Parts whose loss is not survivable. Catching any of these under a piece is a crush however
-- little of him the piece took; catching only limbs is an injury.
local VITAL_PARTS: { [string]: boolean } = {
	Head = true,
	UpperTorso = true,
	LowerTorso = true,
	HumanoidRootPart = true,
}

-- Part name -> segment name, so a caught limb can be named to the damage system.
local SEGMENT_OF_PART: { [string]: string } = {}
for segmentName, segment in RD.segments do
	SEGMENT_OF_PART[segment.part] = segmentName
end

-- The centre of a grid cell, in world space -- where the piece that just locked actually is.
local function cellCentre(x: number, y: number): Vector3
	return G.originOffset + Vector3.new(x * G.cellSize, y * G.cellSize, 0)
end

-- Every part of him a piece could land on, trunk and limbs alike.
local BODY_PARTS: { string } = {}
do
	local seen: { [string]: boolean } = {}
	for name in VITAL_PARTS do
		if not seen[name] then
			seen[name] = true
			BODY_PARTS[#BODY_PARTS + 1] = name
		end
	end
	for _, segment in RD.segments do
		if not seen[segment.part] then
			seen[segment.part] = true
			BODY_PARTS[#BODY_PARTS + 1] = segment.part
		end
	end
end

-- DOES THIS PIECE ACTUALLY COVER THIS PART, rather than merely share a cell with it?
--
-- The old test asked which cell each part's CENTRE fell in, and that is what made getting crushed
-- feel cheap. Rounding a part to its centre cell rounds his whole body UP to cell granularity: he
-- is about 5 studs tall, but his head and his torso centres land in two different 4-stud cells, so
-- he presented an 8-stud target -- half again his own height -- and a piece landing anywhere in
-- that block killed him whether or not it came near him.
--
-- Comparing boxes instead means a piece has to genuinely overlap him. Size is used unrotated,
-- which slightly UNDERSTATES a tilted limb; that is the right way to be wrong here, since it errs
-- towards sparing him rather than towards killing him on a graze.
-- Which grid cells his body sits in, by index. Used for SUFFOCATION, where cell granularity is
-- the right resolution: being sealed in a pocket is a question about where he is, not about
-- whether a particular slab is touching him. Crush does not use this -- see partMeetsCell.
local function bodyCellIndices(character: Model): { [number]: boolean }
	local indices: { [number]: boolean } = {}
	for _, name in BODY_PARTS do
		local part = character:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			local x, y = cellAt(part.Position)
			if x and y then
				indices[y * G.columns + x + 1] = true
			end
		end
	end
	return indices
end

local CELL_INSET = 0.35

local function partMeetsCell(part: BasePart, x: number, y: number): boolean
	local centre = cellCentre(x, y)
	-- Trimmed in on every side, so brushing the boundary is not a hit.
	local half = G.cellSize / 2 - CELL_INSET
	local hx, hy = part.Size.X / 2, part.Size.Y / 2
	return part.Position.X + hx > centre.X - half
		and part.Position.X - hx < centre.X + half
		and part.Position.Y + hy > centre.Y - half
		and part.Position.Y - hy < centre.Y + half
end

function VerdictService.start(): () -> ()
	local sealedFor: SealedClock = {}
	local connections: { RBXScriptConnection } = {}

	-- CRUSH. The director tells us which cells a piece just locked into; if a living rider's body
	-- is in any of them, he was standing where the piece landed.
	local function onSettled(_piece: any, cells: { { x: number, y: number } })
		for _, player in Players:GetPlayers() do
			local rider = RiderService.get(player)
			if not (rider and rider.character:GetAttribute("Alive") ~= false) then
				continue
			end

			-- How many of his body's cells the piece took, and where. More cells overlapped means
			-- it came down squarely on him rather than catching an edge, which is what decides how
			-- hard the reaction reads.
			local impact: Vector3? = nil
			local vital = false
			local caught: { BasePart } = {}
			local seenPart: { [BasePart]: boolean } = {}
			local total = 0
			for _, name in BODY_PARTS do
				local part = rider.character:FindFirstChild(name)
				if not (part and part:IsA("BasePart")) then
					continue
				end
				total += 1
				for _, cell in cells do
					if not partMeetsCell(part, cell.x, cell.y) then
						continue
					end
					if not seenPart[part] then
						seenPart[part] = true
						caught[#caught + 1] = part
						if VITAL_PARTS[name] then
							vital = true
						end
					end
					-- Topmost overlapped cell: the piece came from above, so that is where it met
					-- him. Using his own part position instead would put the burst inside the body.
					local centre = cellCentre(cell.x, cell.y)
					if not impact or centre.Y > impact.Y then
						impact = centre
					end
				end
			end
			local hits = #caught

			if hits == 0 or not impact then
				continue
			end
			local share = hits / math.max(total, 1)

			-- A PIECE LANDING ON YOU IS NOT AUTOMATICALLY FATAL. It used to be: a single
			-- overlapping cell killed, so clipping a foot under a corner was as lethal as taking a
			-- slab across the chest, and the limb-loss system almost never got to happen in a real
			-- round.
			--
			-- THE TEST IS WHAT IT CAUGHT, NOT HOW MUCH. A fraction-of-the-body threshold was tried
			-- first and is the wrong instrument at this scale: measured, a standing rider occupies
			-- only two or three cells in total, so any threshold worth having rounds off to "one
			-- cell kills" and the injury case still never happens. What it hit is also simply the
			-- better question -- a slab across your chest is fatal and a slab on your foot is not,
			-- whatever proportion of you that happens to be.
			if vital then
				-- The verdict first, so nothing the reaction does can change the outcome, and a
				-- second piece landing in the same tick cannot kill him twice.
				RiderService.kill(rider, "crushed")
				CrushReaction.apply(rider, impact, share, RiderService.detachLimb)
			else
				-- Torn off, not broken: a slab coming down does not leave you a limp arm to think
				-- about. Thrown clear of the piece and out into the plane, same as a crush, so it
				-- reads as the same kind of event at a smaller scale. He may still die of it --
				-- detachLimb settles that through the functionality model, not here.
				for _, part in caught do
					local segment = SEGMENT_OF_PART[part.Name]
					if segment and rider.limbState[segment] ~= "gone" then
						local delta = part.Position - impact
						local flat = Vector3.new(delta.X, 0, 0)
						if flat.Magnitude < 0.1 then
							flat = Vector3.new(if math.random() < 0.5 then -1 else 1, 0, 0)
						end
						local away = (flat.Unit + Vector3.new(0, RD.crushScatterLift, 0)).Unit
						RiderService.detachLimb(rider, segment, away * RD.crushScatterSpeed)
					end
				end
			end
		end
	end

	-- Registered with the arena, not the director, so it survives every top-out reset.
	local stopListening = ArenaService.onSettle(onSettled)

	-- SUFFOCATION. Recomputed on a slow tick: the flood fill walks the whole grid, and the stack
	-- only changes when a piece lands, so there is nothing to gain from doing it every frame.
	local accumulated = 0
	connections[#connections + 1] = RunService.PostSimulation:Connect(function(dt: number)
		accumulated += dt
		if accumulated < R.suffocationCheckInterval then
			return
		end
		accumulated = 0

		local d = ArenaService.director()
		if not d then
			return
		end
		local sealed = Occupancy.sealedCells(d.grid)

		for _, player in Players:GetPlayers() do
			local rider = RiderService.get(player)
			if not rider or rider.character:GetAttribute("Alive") == false then
				sealedFor[player] = nil
				continue
			end

			local inPocket = false
			for index in bodyCellIndices(rider.character) do
				if sealed[index] then
					inPocket = true
					break
				end
			end

			if inPocket then
				sealedFor[player] = (sealedFor[player] or 0) + R.suffocationCheckInterval
				-- Tell the client how close it is, so the HUD can show the panic building.
				rider.character:SetAttribute("SealedFor", sealedFor[player])
				if sealedFor[player] >= R.suffocationSeconds then
					RiderService.kill(rider, "suffocated")
					sealedFor[player] = nil
				end
			elseif sealedFor[player] then
				sealedFor[player] = nil
				rider.character:SetAttribute("SealedFor", 0)
			end
		end
	end)

	-- OUT OF BOUNDS. A ragdoll flung clear of the well is not a death, it is a bug escaping; put
	-- him back rather than leaving him falling forever.
	connections[#connections + 1] = RunService.PostSimulation:Connect(function()
		local _left, _right, wellFloor, _top = Arena.bounds()
		local floor = wellFloor - R.outOfBoundsDrop
		for _, player in Players:GetPlayers() do
			local rider = RiderService.get(player)
			if rider and rider.character:GetAttribute("Alive") ~= false then
				local root = rider.root
				if root.Position.Y < floor then
					RiderService.kill(rider, "lost")
				end
			end
		end
	end)

	connections[#connections + 1] = Players.PlayerRemoving:Connect(function(player: Player)
		sealedFor[player] = nil
	end)

	return function()
		stopListening()
		for _, c in connections do
			c:Disconnect()
		end
		table.clear(sealedFor)
	end
end

return VerdictService
