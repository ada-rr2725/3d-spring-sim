--!strict
-- The dead player's interface: the choice offered on death, and the spectator controls.
--
-- Three states, driven entirely by two server-owned attributes on the Player (`AwaitingChoice` and
-- `Spectating`) so the client never decides for itself that it is dead or watching:
--
--   AWAITING CHOICE   just died. Offers SPECTATE or RETURN TO LOBBY and takes neither for you.
--   SPECTATING        the spectator bar: who you are watching, how to change it, and how to leave.
--   ALIVE             a small SPECTATE button, always there. Watching the round is not a privilege
--                     of the dead -- take your body back to the lobby and you can still look.
--
-- The camera is driven through PlayCamera's existing api rather than reimplemented. Following
-- somebody else is the ordinary play camera pointed at a different model, which is why spectating
-- frames a rider exactly the way riding does; the overview is its own mode.
--
-- FOMO is the thing this is built against. The pitch called out spectating the wrong player and
-- missing the moment, so switching target is one key, and the whole-well overview is always one
-- key away from any target.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)

local localPlayer = Players.LocalPlayer

local Spectate = {}

local INK = Color3.fromRGB(236, 238, 243)
local DIM = Color3.fromRGB(158, 164, 176)
local PANEL = Color3.fromRGB(18, 20, 26)
local ACCENT = Color3.fromRGB(226, 92, 86)

local function round(inst: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = inst
end

local function button(parent: Instance, text: string, size: UDim2, pos: UDim2, accent: boolean): TextButton
	local b = Instance.new("TextButton")
	b.Size = size
	b.Position = pos
	b.BackgroundColor3 = if accent then ACCENT else Color3.fromRGB(44, 48, 58)
	b.BorderSizePixel = 0
	b.AutoButtonColor = true
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 14
	b.TextColor3 = INK
	b.Text = text
	b.Parent = parent
	round(b, 5)
	return b
end

local function text(parent: Instance, str: string, size: UDim2, pos: UDim2, px: number, colour: Color3): TextLabel
	local t = Instance.new("TextLabel")
	t.Size = size
	t.Position = pos
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.GothamMedium
	t.TextSize = px
	t.TextColor3 = colour
	t.Text = str
	t.Parent = parent
	return t
end

-- Everyone worth watching: alive, with a body, and not you.
local function candidates(): { Player }
	local out = {}
	for _, p in Players:GetPlayers() do
		if p ~= localPlayer and p.Character and p.Character:GetAttribute("Alive") ~= false then
			table.insert(out, p)
		end
	end
	table.sort(out, function(a, b)
		return a.UserId < b.UserId
	end)
	return out
end

function Spectate.start(camera: any): () -> ()
	local gui = Instance.new("ScreenGui")
	gui.Name = "SpectateUI"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 50
	gui.Parent = localPlayer:WaitForChild("PlayerGui")

	-- ---- The choice on death ------------------------------------------------------------------
	local choice = Instance.new("Frame")
	choice.Size = UDim2.fromOffset(330, 132)
	choice.Position = UDim2.new(0.5, -165, 0.5, -66)
	choice.BackgroundColor3 = PANEL
	choice.BackgroundTransparency = 0.08
	choice.BorderSizePixel = 0
	choice.Visible = false
	choice.Parent = gui
	round(choice, 8)

	text(choice, "ELIMINATED", UDim2.fromOffset(290, 22), UDim2.fromOffset(20, 16), 19, INK).TextXAlignment =
		Enum.TextXAlignment.Left
	local causeLabel = text(choice, "", UDim2.fromOffset(290, 18), UDim2.fromOffset(20, 40), 13, DIM)
	causeLabel.TextXAlignment = Enum.TextXAlignment.Left

	local spectateBtn = button(choice, "SPECTATE", UDim2.fromOffset(140, 36), UDim2.fromOffset(20, 76), true)
	local lobbyBtn = button(choice, "RETURN TO LOBBY", UDim2.fromOffset(150, 36), UDim2.fromOffset(170, 76), false)

	-- ---- The spectator bar --------------------------------------------------------------------
	local bar = Instance.new("Frame")
	bar.Size = UDim2.fromOffset(470, 46)
	bar.Position = UDim2.new(0.5, -235, 1, -72)
	bar.BackgroundColor3 = PANEL
	bar.BackgroundTransparency = 0.12
	bar.BorderSizePixel = 0
	bar.Visible = false
	bar.Parent = gui
	round(bar, 8)

	local watching = text(bar, "", UDim2.fromOffset(170, 18), UDim2.fromOffset(14, 6), 13, INK)
	watching.TextXAlignment = Enum.TextXAlignment.Left
	local watchHint = text(bar, "Q / E switch  ·  Tab overview  ·  Esc leave",
		UDim2.fromOffset(190, 14), UDim2.fromOffset(14, 24), 11, DIM)
	watchHint.TextXAlignment = Enum.TextXAlignment.Left

	local prevBtn = button(bar, "<", UDim2.fromOffset(34, 30), UDim2.fromOffset(210, 8), false)
	local nextBtn = button(bar, ">", UDim2.fromOffset(34, 30), UDim2.fromOffset(248, 8), false)
	local overviewBtn = button(bar, "OVERVIEW", UDim2.fromOffset(94, 30), UDim2.fromOffset(286, 8), false)
	local leaveBtn = button(bar, "LEAVE", UDim2.fromOffset(70, 30), UDim2.fromOffset(386, 8), true)

	-- ---- The always-there spectate button -----------------------------------------------------
	local watchBtn = button(gui, "SPECTATE", UDim2.fromOffset(104, 30), UDim2.new(1, -118, 0, 14), false)
	watchBtn.BackgroundTransparency = 0.25
	watchBtn.Visible = false

	-- ---- State --------------------------------------------------------------------------------
	local index = 1
	local mode: string = "follow"

	local function requestMode(next: string)
		mode = next
		Net.spectate():FireServer(next)
	end

	-- Points the camera wherever we are meant to be looking.
	local function applyCamera()
		if localPlayer:GetAttribute("Spectating") ~= true then
			camera.setMode("play")
			camera.setFollowTarget(nil)
			return
		end
		if mode == "overview" then
			camera.setMode("overview")
			camera.setFollowTarget(nil)
			watching.Text = "the whole well"
			return
		end
		local list = candidates()
		if #list == 0 then
			-- Nobody left to follow, so the only honest view is the whole well. Falling back
			-- rather than freezing on a corpse: a camera stuck on a dead man tells you nothing.
			camera.setMode("overview")
			camera.setFollowTarget(nil)
			watching.Text = "nobody riding"
			return
		end
		index = ((index - 1) % #list) + 1
		local target = list[index]
		camera.setMode("play")
		camera.setFollowTarget(target.Character)
		watching.Text = "watching " .. target.DisplayName
	end

	local function cycle(step: number)
		local list = candidates()
		if #list == 0 then
			return
		end
		index = ((index - 1 + step) % #list) + 1
		if mode ~= "follow" then
			requestMode("follow")
		end
		applyCamera()
	end

	spectateBtn.Activated:Connect(function()
		requestMode("follow")
	end)
	lobbyBtn.Activated:Connect(function()
		Net.returnToLobby():FireServer()
	end)
	watchBtn.Activated:Connect(function()
		requestMode("follow")
	end)
	prevBtn.Activated:Connect(function()
		cycle(-1)
	end)
	nextBtn.Activated:Connect(function()
		cycle(1)
	end)
	overviewBtn.Activated:Connect(function()
		requestMode(if mode == "overview" then "follow" else "overview")
		applyCamera()
	end)
	leaveBtn.Activated:Connect(function()
		requestMode("exit")
	end)

	local inputConn = UserInputService.InputBegan:Connect(function(input, processed)
		if processed or input.UserInputType ~= Enum.UserInputType.Keyboard then
			return
		end
		if localPlayer:GetAttribute("Spectating") ~= true then
			return
		end
		if input.KeyCode == Enum.KeyCode.Q then
			cycle(-1)
		elseif input.KeyCode == Enum.KeyCode.E then
			cycle(1)
		elseif input.KeyCode == Enum.KeyCode.Tab then
			requestMode(if mode == "overview" then "follow" else "overview")
			applyCamera()
		elseif input.KeyCode == Enum.KeyCode.Escape then
			requestMode("exit")
		end
	end)

	-- One place decides what is on screen, from the server's attributes, every frame. Cheap, and
	-- it means a state change on the server can never leave the UI showing the wrong thing.
	local lastSpectating: boolean? = nil
	local lastAwaiting: boolean? = nil
	local stepConn = RunService.RenderStepped:Connect(function()
		local spectating = localPlayer:GetAttribute("Spectating") == true
		local awaiting = localPlayer:GetAttribute("AwaitingChoice") == true
		local serverMode = localPlayer:GetAttribute("SpectateMode")
		if spectating and type(serverMode) == "string" and serverMode ~= "" and serverMode ~= mode then
			mode = serverMode
		end

		choice.Visible = awaiting and not spectating
		bar.Visible = spectating
		watchBtn.Visible = not spectating and not awaiting

		if choice.Visible then
			local char = localPlayer.Character
			local cause = char and char:GetAttribute("DeathCause")
			causeLabel.Text = if type(cause) == "string" and cause ~= ""
				then "you were " .. cause
				else "you are out"
		end
		if spectating then
			overviewBtn.Text = if mode == "overview" then "FOLLOW" else "OVERVIEW"
			applyCamera()
		end

		if spectating ~= lastSpectating or awaiting ~= lastAwaiting then
			lastSpectating, lastAwaiting = spectating, awaiting
			if not spectating then
				applyCamera()
			end
		end
	end)

	return function()
		inputConn:Disconnect()
		stepConn:Disconnect()
		gui:Destroy()
	end
end

return Spectate
