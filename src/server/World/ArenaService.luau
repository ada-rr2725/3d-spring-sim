--!strict
-- Owns the arena's lifecycle: builds the well, runs the piece director, and publishes the round
-- seed so clients can derive the same sequence.
--
-- Slice 2 runs the well continuously so the threat can be judged on its own. The round loop in
-- slice 4 takes over start/stop and the seed, which is why those are already parameters here
-- rather than baked in.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Tags = require(Shared.Tags)
local Occupancy = require(Shared.Arena.Occupancy)

local Arena = require(script.Parent.Arena)
local PieceDirector = require(script.Parent.PieceDirector)

local ArenaService = {}

local director: PieceDirector.Director? = nil
local wellRoot: Model? = nil

function ArenaService.director(): PieceDirector.Director?
	return director
end

-- Settle listeners live here rather than on the director, because the director is thrown away and
-- rebuilt on every top-out: anything holding its callback directly would go quiet after the first
-- reset without any error to show why.
local settleListeners: { (piece: any, cells: { { x: number, y: number } }) -> () } = {}

function ArenaService.onSettle(fn: (piece: any, cells: { { x: number, y: number } }) -> ()): () -> ()
	table.insert(settleListeners, fn)
	return function()
		local i = table.find(settleListeners, fn)
		if i then
			table.remove(settleListeners, i)
		end
	end
end

function ArenaService.well(): Model?
	return wellRoot
end

-- The instance round state hangs off, found by tag rather than path per CLAUDE.md.
local function roundState(): Configuration
	local existing = CollectionService:GetTagged(Tags.RoundState)[1]
	if existing then
		return existing :: Configuration
	end
	local state = Instance.new("Configuration")
	state.Name = "RoundState"
	state.Parent = ReplicatedStorage
	CollectionService:AddTag(state, Tags.RoundState)
	return state
end

function ArenaService.start(parent: Instance): () -> ()
	local state = roundState()

	local well = Arena.build(parent)
	wellRoot = well

	local pieceFolder = Instance.new("Folder")
	pieceFolder.Name = "Pieces"
	pieceFolder.Parent = well

	local settledFolder = Instance.new("Folder")
	settledFolder.Name = "Settled"
	settledFolder.Parent = well

	-- Seed is an integer so the derived sequence is exact on every machine. os.time() is fine
	-- as a source here because it is published, not re-derived.
	local seed = bit32.band(os.time(), 0x7fffffff)
	local d = PieceDirector.new(seed)
	director = d

	d.onSettle = function(piece, cells)
		for _, fn in settleListeners do
			fn(piece, cells)
		end
	end

	state:SetAttribute("Seed", seed)
	state:SetAttribute("StartTick", os.clock())
	state:SetAttribute("Phase", "Active")
	state:SetAttribute("Tier", 1)

	d.onTopOut = function()
		-- Slice 2 has no round loop yet, so a full well simply resets and starts again. Slice 4
		-- replaces this with the real end-of-round path.
		local nextSeed = bit32.band(seed + d.index * 7919 + 1, 0x7fffffff)
		for _, child in settledFolder:GetChildren() do
			child:Destroy()
		end
		PieceDirector.reset(d, nextSeed)
		state:SetAttribute("Seed", nextSeed)
		state:SetAttribute("StartTick", os.clock())
	end

	d.running = true

	local lastTier = 1
	local conn = RunService.Heartbeat:Connect(function(dt)
		PieceDirector.step(d, dt, pieceFolder, settledFolder)

		local tier = PieceDirector.tierAt(d.elapsed)
		if tier.atSeconds ~= lastTier then
			lastTier = tier.atSeconds
			state:SetAttribute("Tier", tier.atSeconds)
		end
		state:SetAttribute("StackHeight", Occupancy.stackHeight(d.grid))
	end)

	return function()
		conn:Disconnect()
		d.running = false
		director = nil
		wellRoot = nil
		if well.Parent then
			well:Destroy()
		end
	end
end

return ArenaService
