--!strict
-- The sound of the stick, for every stick in the well.
--
-- Built on the modular Audio API: an AudioPlayer per sound, Wired to one AudioEmitter parented to
-- the shaft, so each stick is a positional speaker. `Sound` is discouraged now and gets no
-- acoustic simulation.
--
-- DRIVEN BY THE SPRING, NOT BY INPUT. See Config/Audio for the reasoning: a pump is an input only
-- the owning client sees, but a spring firing is visible in replicated physics on every client. So
-- this watches the rate of change of compression on every pogo it can see -- fast extension is a
-- release, fast compression is a landing -- and the whole well becomes audible with no remotes.
-- It also means the sound physically cannot disagree with what the stick just did.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Tags = require(Shared.Tags)
local SpringRead = require(script.Parent.SpringRead)

local A = Config.Audio

local localPlayer = Players.LocalPlayer

local PogoAudio = {}

type Voice = {
	shaft: BasePart,
	socket: Attachment,
	head: Attachment,
	spring: AudioPlayer,
	land: AudioPlayer,
	lastComp: number,
	-- Downward speed on the previous frame, so a landing can be told from a settle.
	lastFall: number,
	nextAllowed: number,
}

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * math.clamp(t, 0, 1)
end

-- Roblox's own character sounds, turned off.
--
-- Every avatar spawns with nine stock `Sound` objects on its root part -- jump, land, footsteps,
-- falling, getting up -- played by a `RbxCharacterSounds` script in PlayerScripts off Humanoid
-- STATE CHANGES. That is fine for a walking character and wrong for this one: the rider is a
-- permanent ragdoll, so his Humanoid state flickers between Physics, FreeFall and GettingUp
-- continuously and the stock sounds fire more or less constantly. The flat thud heard on every
-- touchdown alongside the pogo's own two voices was `action_jump_land`, not anything of ours.
--
-- Both halves have to go: the script, so nothing plays them again, and the instances, so anything
-- already holding a reference has nothing to play.
local function silenceStockSounds(): () -> ()
	local scripts = localPlayer:FindFirstChildOfClass("PlayerScripts")
	local stock = scripts and scripts:FindFirstChild("RbxCharacterSounds")
	if stock then
		stock:Destroy()
	end

	local function strip(char: Model)
		for _, d in char:GetDescendants() do
			if d:IsA("Sound") then
				d:Stop()
				d.Volume = 0
				d:Destroy()
			end
		end
	end
	if localPlayer.Character then
		strip(localPlayer.Character)
	end
	local conn = localPlayer.CharacterAdded:Connect(strip)
	return function()
		conn:Disconnect()
	end
end

local function player(asset: string, parent: Instance, emitter: Instance, clip: number?): AudioPlayer
	local p = Instance.new("AudioPlayer")
	-- `Asset`, not `AssetId`: AssetId is deprecated and hidden.
	p.Asset = asset
	p.Looping = false
	-- Start at the quiet end of its own range rather than at the default 1.0, so a play that
	-- somehow beats `fire` to it cannot arrive at full blast.
	p.Volume = A.releaseVolume[1]
	-- Play only the front of the sample when asked. pcall'd because PlaybackRegion is newer than
	-- AudioPlayer itself and this must not take the whole sound system down on an older build --
	-- the worst case without it is simply the full-length sample.
	if clip then
		pcall(function()
			(p :: any).PlaybackRegion = NumberRange.new(0, clip)
		end)
	end
	p.Parent = parent

	local wire = Instance.new("Wire")
	wire.SourceInstance = p
	wire.TargetInstance = emitter
	wire.Parent = p
	return p
end

local function buildVoice(model: Model): Voice?
	local shaft = model:FindFirstChild("Shaft")
	local piston = model:FindFirstChild("Piston")
	if not (shaft and shaft:IsA("BasePart") and piston and piston:IsA("BasePart")) then
		return nil
	end
	local socket = shaft:FindFirstChild("SpringSocket")
	local head = piston:FindFirstChild("SpringHead")
	if not (socket and socket:IsA("Attachment") and head and head:IsA("Attachment")) then
		return nil
	end

	local emitter = Instance.new("AudioEmitter")
	emitter.Name = "PogoEmitter"
	emitter.Parent = shaft
	-- Rolloff shape. The property has changed name across versions, so try the curve form first
	-- and fall back to the mode enum rather than assuming either exists on this build.
	local ok = pcall(function()
		(emitter :: any).DistanceAttenuation = { [0] = 1, [A.rolloffStart] = 1, [A.audibleDistance] = 0 }
	end)
	if not ok then
		pcall(function()
			(emitter :: any).DistanceAttenuationMode = Enum.AudioDistanceAttenuationMode.Inverse
		end)
	end

	return {
		shaft = shaft,
		socket = socket,
		head = head,
		spring = player(A.springAsset, shaft, emitter),
		-- Clipped to its opening impact: the rest of this sample is decay and a stray clang.
		land = player(A.landAsset, shaft, emitter, A.landClip),
		lastComp = SpringRead.compression(socket, head),
		lastFall = 0,
		nextAllowed = 0,
	}
end

local function fire(p: AudioPlayer, volume: { number }, pitch: { number }, strength: number)
	p.Volume = lerp(volume[1], volume[2], strength)
	p.PlaybackSpeed = lerp(pitch[1], pitch[2], strength)
	p.TimePosition = 0
	p:Play()
end

function PogoAudio.start(): () -> ()
	-- 3D audio needs a listener; without one the emitters are silent. The engine creates the
	-- AudioDeviceOutput to go with it automatically.
	pcall(function()
		SoundService.DefaultListenerLocation = Enum.ListenerLocation.Camera
	end)

	local unsilence = silenceStockSounds()

	local voices: { [Model]: Voice } = {}

	local function forget(model: Model)
		voices[model] = nil
	end

	local addedConn = CollectionService:GetInstanceAddedSignal(Tags.Pogo):Connect(function(inst)
		if inst:IsA("Model") then
			local v = buildVoice(inst)
			if v then
				voices[inst] = v
			end
		end
	end)
	local removedConn = CollectionService:GetInstanceRemovedSignal(Tags.Pogo):Connect(function(inst)
		if inst:IsA("Model") then
			forget(inst)
		end
	end)
	for _, inst in CollectionService:GetTagged(Tags.Pogo) do
		if inst:IsA("Model") then
			local v = buildVoice(inst)
			if v then
				voices[inst] = v
			end
		end
	end

	-- PostSimulation, so compression is read AFTER physics has moved the spring this frame.
	local stepConn = RunService.PostSimulation:Connect(function(dt: number)
		if dt <= 0 then
			return
		end
		local now = os.clock()
		for model, v in voices do
			if not model.Parent then
				forget(model)
				continue
			end
			local comp = SpringRead.compression(v.socket, v.head)
			-- Positive = compressing (landing), negative = extending (firing).
			local rate = (comp - v.lastComp) / dt
			local was = v.lastComp
			v.lastComp = comp

			-- The rig's own motion, which is the corroboration the spring rate on its own does not
			-- give. Rise is along the STICK'S up axis, so it counts a launch at any angle; fall is
			-- plain world-down, because a landing is a landing however you are facing.
			local vel = v.shaft.AssemblyLinearVelocity
			local rise = vel:Dot(v.shaft.CFrame.UpVector)
			local fell = v.lastFall
			v.lastFall = math.max(-vel.Y, 0)

			if now < v.nextAllowed then
				continue
			end

			if
				rate <= -A.releaseRate
				and was >= A.releaseMinCompression
				and rise >= A.releaseMinRise
			then
				local strength = (-rate - A.releaseRate) / math.max(A.releaseRateMax - A.releaseRate, 1)
				fire(v.spring, A.releaseVolume, A.releasePitch, strength)
				v.nextAllowed = now + A.debounce
			elseif rate >= A.landRate and fell >= A.landMinFall then
				local strength = (rate - A.landRate) / math.max(A.landRateMax - A.landRate, 1)
				fire(v.land, A.landVolume, A.landPitch, strength)
				v.nextAllowed = now + A.debounce
			end
		end
	end)

	return function()
		unsilence()
		addedConn:Disconnect()
		removedConn:Disconnect()
		stepConn:Disconnect()
		for model, v in voices do
			v.spring:Destroy()
			v.land:Destroy()
			voices[model] = nil
		end
	end
end

return PogoAudio
