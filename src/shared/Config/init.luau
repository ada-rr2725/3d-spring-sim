--!strict
-- Aggregated, frozen tuning tables. Data only: no functions, no behaviour, no requires of
-- anything outside this folder, so Config stays safe to require from either side.

local function deepFreeze(value: any)
	for _, child in value do
		if type(child) == "table" and not table.isfrozen(child) then
			deepFreeze(child)
		end
	end
	table.freeze(value)
end

local Config = {
	Grid = require(script.Grid),
	Pieces = require(script.Pieces),
	Difficulty = require(script.Difficulty),
	Movement = require(script.Movement),
	Ragdoll = require(script.Ragdoll),
	Damage = require(script.Damage),
	Round = require(script.Round),
	Camera = require(script.Camera),
	Pogo = require(script.Pogo),
	Theme = require(script.Theme),
	Poses = require(script.Poses),
	Audio = require(script.Audio),
}

deepFreeze(Config)

export type Config = typeof(Config)

return Config
