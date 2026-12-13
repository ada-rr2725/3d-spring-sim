--!strict
-- What damage looks and sounds like, on every client.
--
-- The server decides and tells everyone; this plays it. Both signals are broadcast rather than
-- sent only to the victim, because the whole core loop rests on watching it happen to somebody
-- else -- a crush nobody else hears is a crush that did not happen.
--
-- Built on the modular Audio API (AudioPlayer -> Wire -> AudioEmitter), like the pogo's own voice:
-- `Sound` is discouraged and gets no acoustic simulation. One emitter per event, parented to a
-- throwaway anchor at the impact point, because the thing that made the noise is usually in
-- several pieces by the time the noise finishes.
--
-- NO BLOOD. The burst is dust and grit -- chips of whatever just gave way -- which keeps the hit
-- weighty and legible at the play camera's zoom without being graphic. Scale and timing do the
-- work the gore does in the reference.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local A = Config.Audio
local T = Config.Theme
local localPlayer = Players.LocalPlayer

local DamageFX = {}

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * math.clamp(t, 0, 1)
end

-- A one-shot positional sound at a point in the world.
--
-- Parented to its own anchor rather than to the body, so it survives the body being torn apart,
-- and cleaned up on a timer rather than on an event, because AudioPlayer has no reliable "finished
-- and safe to destroy" signal across versions.
local function boom(at: Vector3, asset: string, volume: number, pitch: number, clip: number, reach: number)
	local anchor = Instance.new("Part")
	anchor.Name = "DamageSound"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1
	anchor.Size = Vector3.one
	anchor.CFrame = CFrame.new(at)
	anchor.Parent = workspace

	local emitter = Instance.new("AudioEmitter")
	emitter.Parent = anchor
	pcall(function()
		(emitter :: any).DistanceAttenuation = { [0] = 1, [reach * 0.25] = 0.6, [reach] = 0 }
	end)

	local player = Instance.new("AudioPlayer")
	player.Asset = asset
	player.Looping = false
	player.Volume = volume
	player.PlaybackSpeed = pitch
	pcall(function()
		(player :: any).PlaybackRegion = NumberRange.new(0, clip)
	end)
	player.Parent = anchor

	local wire = Instance.new("Wire")
	wire.SourceInstance = player
	wire.TargetInstance = emitter
	wire.Parent = player

	player:Play()
	task.delay(clip + 1.5, function()
		anchor:Destroy()
	end)
end

-- Dust and grit, thrown outward once.
local function burst(at: Vector3, strength: number)
	local anchor = Instance.new("Part")
	anchor.Name = "CrushBurst"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1
	anchor.Size = Vector3.one
	anchor.CFrame = CFrame.new(at)
	anchor.Parent = workspace

	local p = Instance.new("ParticleEmitter")
	p.Texture = "rbxasset://textures/particles/smoke_main.dds"
	p.Color = ColorSequence.new(T.pogo.shaft.color, T.lighting.fogColor)
	p.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.5 + 1.5 * strength),
		NumberSequenceKeypoint.new(1, 0.1),
	})
	p.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1),
		NumberSequenceKeypoint.new(1, 1),
	})
	p.Lifetime = NumberRange.new(0.3, 0.75)
	p.Speed = NumberRange.new(14 * strength, 38 * strength)
	-- Spread across the play plane, not spherically: a side-on game wants the debris thrown
	-- sideways where it can be seen, not toward and away from the camera where it cannot.
	p.SpreadAngle = Vector2.new(70, 12)
	p.Rotation = NumberRange.new(0, 360)
	p.RotSpeed = NumberRange.new(-180, 180)
	p.Acceleration = Vector3.new(0, -60, 0)
	p.Drag = 2.5
	p.LightEmission = 0
	p.Enabled = false
	p.Parent = anchor
	p:Emit(math.floor(18 + 34 * strength))

	task.delay(1.6, function()
		anchor:Destroy()
	end)
end

-- Camera shake, falling off with distance, so a crush across the well is felt as a thump and one
-- on top of you is felt properly.
local function shake(at: Vector3, strength: number): () -> ()
	local camera = workspace.CurrentCamera
	if not camera then
		return function() end
	end
	local distance = (camera.CFrame.Position - at).Magnitude
	local falloff = math.clamp(1 - distance / A.crushDistance, 0, 1)
	local amount = strength * falloff
	if amount <= 0.02 then
		return function() end
	end

	local elapsed = 0
	local duration = 0.34
	local conn
	conn = RunService.PostSimulation:Connect(function(dt: number)
		elapsed += dt
		local decay = math.max(1 - elapsed / duration, 0)
		if decay <= 0 then
			conn:Disconnect()
			return
		end
		-- Applied to the camera's CFrame after PlayCamera has already written it this frame, so
		-- the two do not fight: the camera decides where to look and this rattles it there.
		local kick = 1.6 * amount * decay
		local cam = workspace.CurrentCamera
		if cam then
			cam.CFrame = cam.CFrame * CFrame.new(
				(math.random() - 0.5) * kick,
				(math.random() - 0.5) * kick,
				0
			)
		end
	end)
	return function()
		conn:Disconnect()
	end
end

function DamageFX.start(): () -> ()
	local shakes: { () -> () } = {}

	-- A crush fires thirteen limb-lost events on the same frame as the crush itself. Letting each
	-- one play its own snap meant fifteen sounds at once, which is not a crunch -- it is mush, and
	-- it buries the crack and the oof that are supposed to BE the moment. So a crush claims the
	-- noise for a beat: the limbs still burst and still fly, they just do not each announce
	-- themselves. A limb lost on its own, away from a crush, is unaffected.
	local silenceSnapsUntil = 0

	local crushConn = Net.crushed().OnClientEvent:Connect(function(victim: Player, at: Vector3, square: number)
		if typeof(at) ~= "Vector3" then
			return
		end
		silenceSnapsUntil = os.clock() + A.crushSnapSilence
		local strength = math.clamp(tonumber(square) or 1, 0, 1)
		burst(at, 0.45 + 0.55 * strength)
		boom(
			at,
			A.crushAsset,
			lerp(A.crushVolume[1], A.crushVolume[2], strength),
			lerp(A.crushPitch[1], A.crushPitch[2], strength),
			A.crushClip,
			A.crushDistance
		)
		-- The oof goes OVER the crack rather than instead of it: same position, same moment.
		boom(
			at,
			A.oofAsset,
			lerp(A.oofVolume[1], A.oofVolume[2], strength),
			lerp(A.oofPitch[1], A.oofPitch[2], strength),
			A.oofClip,
			A.crushDistance
		)
		-- Your own death shakes harder than someone else's, which is the one place this is allowed
		-- to be unfair: it is the difference between information and a punch in the chest.
		local own = (victim == localPlayer) and 1.0 or 0.55
		table.insert(shakes, shake(at, (0.5 + 0.5 * strength) * own))
	end)

	local snapConn = Net.limbLost().OnClientEvent:Connect(function(victim: Player, segment: string)
		if not Net.isValidLimb(segment) then
			return
		end
		local character = victim.Character
		local def = Config.Ragdoll.segments[segment]
		local part = character and def and character:FindFirstChild(def.part)
		if not (part and part:IsA("BasePart")) then
			return
		end
		-- The head going is the loud one; a hand is barely a tick.
		local weight = if segment == "Head" then 1.0 else 0.45
		if os.clock() >= silenceSnapsUntil then
			boom(
				part.Position,
				A.snapAsset,
				lerp(A.snapVolume[1], A.snapVolume[2], weight),
				lerp(A.snapPitch[1], A.snapPitch[2], weight),
				A.snapClip,
				A.audibleDistance
			)
		end
		-- The burst is NOT silenced: the debris still has to be seen leaving.
		burst(part.Position, 0.25 * weight)
	end)

	return function()
		crushConn:Disconnect()
		snapConn:Disconnect()
		for _, stop in shakes do
			stop()
		end
		table.clear(shakes)
	end
end

return DamageFX
