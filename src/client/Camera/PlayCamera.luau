--!strict
-- Side-on orthographic camera.
--
-- Orthographic is the current recommended way to do a 2D view, and it is also the fairness dial:
-- OrthographicMode.Vertical means the visible height is identical studs on every device, so
-- headroom -- how much warning you get about a piece above you -- cannot vary by screen.
--
-- The camera centres BELOW the rider, which pushes him up the frame and deliberately limits what
-- is visible overhead. That is the "you cannot look up" tension, made consistent rather than random.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)

local C = Config.Camera
local G = Config.Grid

local player = Players.LocalPlayer

local PlayCamera = {}

-- ---- Overview framing, worked out once from the grid ---------------------------------------
-- Span the whole well and then some: `overviewPadCells` of air above it, and a fixed FRACTION of
-- the view left empty below the floor for the spectator bar to sit in. The fraction makes the
-- bottom margin scale with the view, which is what keeps the floor clear of a HUD measured in
-- pixels. Solving size = wellSpan + topPad + fraction*size gives the division below.
local FLOOR_Y = G.originOffset.Y - G.cellSize / 2
local WELL_TOP_Y = G.originOffset.Y + G.rows * G.cellSize - G.cellSize / 2
local TOP_PAD = C.overviewPadCells * G.cellSize
local OVERVIEW_SIZE = (WELL_TOP_Y - FLOOR_Y + TOP_PAD) / (1 - C.overviewBottomFraction)
local OVERVIEW_CENTRE_Y =
	(WELL_TOP_Y + TOP_PAD + FLOOR_Y - OVERVIEW_SIZE * C.overviewBottomFraction) / 2

export type Mode = "play" | "overview"

function PlayCamera.start()
	local camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable
	camera.ProjectionType = Enum.ProjectionType.Orthographic
	camera.OrthographicMode = Enum.OrthographicMode.Vertical
	camera.OrthographicSize = C.playOrthoSize
	camera.FieldOfViewMode = Enum.FieldOfViewMode.Vertical

	local mode: Mode = "play"
	local followTarget: Model? = nil
	local smoothed: Vector3? = nil
	local currentSize = C.playOrthoSize

	-- WHO THE CAMERA WATCHES.
	--
	-- Alive, it is the hips: the centre of mass of a man on a stick, and the steadiest thing to
	-- follow while he bounces.
	--
	-- DEAD, IT IS THE HEAD, and that is the whole point of this function. A crush takes the body
	-- apart -- the torso is flattened and pinned where it died and the limbs are thrown clear --
	-- so framing on the hips means the camera sits on a motionless squashed slab while everything
	-- worth watching leaves the frame. Following the head keeps the one piece of him that still
	-- reads as a person in shot, and it is also the piece that gets thrown, so the camera rides
	-- the explosion instead of watching it happen off to one side.
	--
	-- Falls back to the hips if the head has been destroyed outright, and to anything solid left
	-- if even that has gone, so the view never freezes on nothing.
	local function focusPart(): BasePart?
		local target = followTarget or player.Character
		if not target or not target.Parent then
			return nil
		end
		local dead = target:GetAttribute("Alive") == false
		if dead then
			local head = target:FindFirstChild("Head")
			if head and head:IsA("BasePart") then
				return head
			end
		end
		local root = target:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			return root
		end
		if dead then
			for _, d in target:GetChildren() do
				if d:IsA("BasePart") then
					return d
				end
			end
		end
		return nil
	end

	-- Roblox's own camera script grabs CameraType back whenever the character respawns, and it can
	-- swap CurrentCamera out from under us entirely. Setting this up once at boot therefore lasted
	-- only until the first spawn, which is why play was still being framed by the default
	-- perspective camera. Re-assert it every frame instead; the writes are no-ops once it holds.
	local function enforce(): Camera
		local cam = workspace.CurrentCamera or camera
		if cam.CameraType ~= Enum.CameraType.Scriptable then
			cam.CameraType = Enum.CameraType.Scriptable
		end
		-- Try for a true orthographic camera, but do not depend on it. On this Studio build the
		-- write is silently rejected and the camera stays perspective, which is why the zoom
		-- setting appeared to do nothing at all: the whole framing path was dead. Attempt it, then
		-- measure what we actually got and frame accordingly.
		if cam.ProjectionType ~= Enum.ProjectionType.Orthographic then
			pcall(function()
				cam.ProjectionType = Enum.ProjectionType.Orthographic
				cam.OrthographicMode = Enum.OrthographicMode.Vertical
				cam.FieldOfViewMode = Enum.FieldOfViewMode.Vertical
			end)
		end
		return cam
	end

	-- With perspective, distance IS zoom: how far back the camera must sit for `height` studs to
	-- exactly fill the frame. Keeps the framing identical whichever projection we end up with.
	local function distanceFor(height: number): number
		return (height / 2) / math.tan(math.rad(C.fallbackFieldOfView) / 2)
	end

	local conn = RunService.RenderStepped:Connect(function(dt: number)
		camera = enforce()
		local desiredSize = (mode == "overview") and OVERVIEW_SIZE or C.playOrthoSize
		currentSize += (desiredSize - currentSize) * math.clamp(dt / C.spectateTransition, 0, 1)
		local isOrtho = camera.ProjectionType == Enum.ProjectionType.Orthographic
		if isOrtho then
			camera.OrthographicSize = currentSize
		else
			camera.FieldOfView = C.fallbackFieldOfView
		end

		local focus: Vector3
		if mode == "overview" then
			-- The whole well at once, framed low so the HUD does not cover the floor.
			focus = Vector3.new(
				G.originOffset.X + (G.columns * G.cellSize) / 2 - G.cellSize / 2,
				OVERVIEW_CENTRE_Y,
				0
			)
		else
			local part = focusPart()
			if not part then
				return
			end
			-- Push the rider up the frame so there is only `headroomCells` of warning above him.
			local drop = math.max(currentSize / 2 - C.headroomCells * G.cellSize, 0)
			focus = part.Position - Vector3.new(0, drop, 0)
		end

		if smoothed then
			-- A thrown head moves far faster than a rider does, so the usual lazy follow would
			-- lose it entirely for the second that matters most. Tighten up once he is dead.
			local damping = C.followDamping
			local subject = followTarget or player.Character
			if subject and subject:GetAttribute("Alive") == false then
				damping = C.deathFollowDamping
			end
			local alpha = math.clamp(dt / math.max(damping, 1e-3), 0, 1)
			smoothed = smoothed:Lerp(focus, alpha)
		else
			smoothed = focus
		end

		local centre = smoothed :: Vector3
		local back = isOrtho and C.planeDistance or distanceFor(currentSize)
		camera.CFrame = CFrame.lookAt(
			Vector3.new(centre.X, centre.Y, G.planeZ + back),
			Vector3.new(centre.X, centre.Y, G.planeZ)
		)
	end)

	local api = {
		setMode = function(next: Mode)
			mode = next
		end,
		setFollowTarget = function(target: Model?)
			followTarget = target
			smoothed = nil
		end,
		getMode = function(): Mode
			return mode
		end,
	}

	return api, function()
		conn:Disconnect()
		camera.ProjectionType = Enum.ProjectionType.Perspective
		camera.CameraType = Enum.CameraType.Custom
	end
end

return PlayCamera
