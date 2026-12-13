--!strict
-- The testing readout: functionality, every bone's condition, and keys to stage the carnage.
--
-- STUDIO ONLY. Players must never see this -- the functionality system is meant to be felt through
-- the consequences (you charge slower, you roll slower, you bleed out) and not read off a bar. A
-- visible number would turn a panicky scramble into arithmetic. This is for tuning it, not for
-- playing with it.
--
-- Built in code rather than as a StarterGui layout, which is the one place this departs from
-- CLAUDE.md's "keep StarterGui layouts in Studio". The rule is there so handcrafted UI is not
-- fighting generated UI; this is not game UI at all but a debug instrument that MUST NOT EXIST in
-- a real session, and a layout living in StarterGui would ship whether it was wanted or not.
-- Generating it behind an IsStudio check is what makes that guarantee.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local D = Config.Damage
local R = Config.Ragdoll
local player = Players.LocalPlayer

local DevOverlay = {}

-- Bones in body order, so the readout reads like a body rather than like a hash table.
local LAYOUT = {
	{ "Head", "head" },
	{ "LeftUpperArm", "L arm" },
	{ "LeftLowerArm", "L fore" },
	{ "LeftHand", "L hand" },
	{ "RightUpperArm", "R arm" },
	{ "RightLowerArm", "R fore" },
	{ "RightHand", "R hand" },
	{ "LeftUpperLeg", "L thigh" },
	{ "LeftLowerLeg", "L shin" },
	{ "LeftFoot", "L foot" },
	{ "RightUpperLeg", "R thigh" },
	{ "RightLowerLeg", "R shin" },
	{ "RightFoot", "R foot" },
}

-- Keys verified live, by probing which ones actually reach the game.
--
-- They all ARRIVE, but several arrive already flagged as consumed by Roblox's own UI
-- (gameProcessedEvent), and the handler below rightly ignores those -- so an innocent-looking
-- choice is silently dead. Measured as consumed and therefore unusable: F7, Slash, Backquote,
-- Minus, Equals, Insert, Home, End, PageUp, PageDown, Delete, BackSlash. Every key below was
-- measured free. F7 was the original "crush me" and would never once have fired.
local KEYS = {
	{ Enum.KeyCode.F2, "toggle", nil },
	{ Enum.KeyCode.F3, "to well", "well" },
	{ Enum.KeyCode.F4, "to lobby", "lobby" },
	{ Enum.KeyCode.F5, "respawn", "respawn" },
	{ Enum.KeyCode.F6, "take a limb", "maim" },
	{ Enum.KeyCode.F8, "crush me", "crush" },
}

local OK = Color3.fromRGB(104, 214, 132)
local LIMP = Color3.fromRGB(232, 184, 86)
local GONE = Color3.fromRGB(226, 92, 86)
local DIM = Color3.fromRGB(150, 156, 168)

local function label(parent: Instance, size: UDim2, pos: UDim2, text: string, colour: Color3, size_: number): TextLabel
	local t = Instance.new("TextLabel")
	t.Size = size
	t.Position = pos
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.Code
	t.TextSize = size_
	t.TextColor3 = colour
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.Text = text
	t.Parent = parent
	return t
end

function DevOverlay.start(): () -> ()
	if not RunService:IsStudio() then
		return function() end
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "DevOverlay"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 1000
	gui.Parent = player:WaitForChild("PlayerGui")

	local panel = Instance.new("Frame")
	panel.Size = UDim2.fromOffset(250, 330)
	panel.Position = UDim2.fromOffset(12, 12)
	panel.BackgroundColor3 = Color3.fromRGB(16, 18, 23)
	panel.BackgroundTransparency = 0.18
	panel.BorderSizePixel = 0
	panel.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = panel

	label(panel, UDim2.fromOffset(230, 16), UDim2.fromOffset(12, 8), "FUNCTIONALITY  [studio only]", DIM, 11)

	local number = label(panel, UDim2.fromOffset(120, 34), UDim2.fromOffset(12, 24), "100", OK, 30)
	local band = label(panel, UDim2.fromOffset(110, 16), UDim2.fromOffset(120, 36), "whole", DIM, 13)

	-- The bar.
	local track = Instance.new("Frame")
	track.Size = UDim2.fromOffset(226, 8)
	track.Position = UDim2.fromOffset(12, 62)
	track.BackgroundColor3 = Color3.fromRGB(44, 48, 56)
	track.BorderSizePixel = 0
	track.Parent = panel
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = OK
	fill.BorderSizePixel = 0
	fill.Parent = track

	local wear = label(panel, UDim2.fromOffset(230, 14), UDim2.fromOffset(12, 76),
		"roll 1.00x  charge 1.00x  pump 1.00x", DIM, 11)
	local integ = label(panel, UDim2.fromOffset(230, 14), UDim2.fromOffset(12, 92),
		"arms 1.00  legs 1.00", DIM, 11)
	local state = label(panel, UDim2.fromOffset(230, 14), UDim2.fromOffset(12, 108), "alive", OK, 12)

	-- One row per bone.
	local rows: { [string]: TextLabel } = {}
	for i, entry in LAYOUT do
		local col = (i - 1) % 2
		local row = math.floor((i - 1) / 2)
		rows[entry[1]] = label(panel, UDim2.fromOffset(112, 13),
			UDim2.fromOffset(12 + col * 114, 130 + row * 14), entry[2], OK, 11)
	end

	local hintY = 130 + math.ceil(#LAYOUT / 2) * 14 + 6
	local hints = {}
	for _, k in KEYS do
		table.insert(hints, string.format("%s %s", (k[1] :: Enum.KeyCode).Name, k[2]))
	end
	label(panel, UDim2.fromOffset(230, 13), UDim2.fromOffset(12, hintY),
		table.concat(hints, "\n"), DIM, 11).Size = UDim2.fromOffset(230, 13 * #KEYS)
	panel.Size = UDim2.fromOffset(250, hintY + 13 * #KEYS + 10)

	local visible = true
	local inputConn = UserInputService.InputBegan:Connect(function(input, processed)
		if processed or input.UserInputType ~= Enum.UserInputType.Keyboard then
			return
		end
		for _, k in KEYS do
			if input.KeyCode == k[1] then
				if k[3] == nil then
					visible = not visible
					panel.Visible = visible
				else
					Net.devCommand():FireServer(k[3])
				end
				return
			end
		end
	end)

	local Fn = require(Shared.Damage.Functionality)
	local stepConn = RunService.RenderStepped:Connect(function()
		if not visible then
			return
		end
		local char = player.Character
		if not char then
			return
		end
		local level = tonumber(char:GetAttribute("Functionality")) or 0
		local alive = char:GetAttribute("Alive") ~= false
		local colour = if level >= 60 then OK elseif level >= 35 then LIMP else GONE

		number.Text = string.format("%d", math.floor(level + 0.5))
		number.TextColor3 = colour
		band.Text = tostring(char:GetAttribute("Condition") or "?")
		fill.Size = UDim2.fromScale(math.clamp(level / D.maxFunctionality, 0, 1), 1)
		fill.BackgroundColor3 = colour

		local w = Fn.scale(level)
		wear.Text = string.format("roll %.2fx  charge %.2fx  pump %.2fx",
			w.rollSpeed, w.chargeTime, w.pump)
		integ.Text = string.format("arms %.2f  legs %.2f  bleed %.1f/s",
			tonumber(char:GetAttribute("ArmIntegrity")) or 1,
			tonumber(char:GetAttribute("LegIntegrity")) or 1,
			-- Reconstructed from what is missing, since the rate itself is server-side bookkeeping.
			(function()
				local gone = {}
				for name in R.segments do
					if char:GetAttribute(name .. "State") == "gone" then
						gone[name] = true
					end
				end
				return Fn.charge(gone).bleedRate
			end)())

		if alive then
			state.Text = "alive"
			state.TextColor3 = OK
		else
			state.Text = "DEAD - " .. tostring(char:GetAttribute("DeathCause") or "?")
			state.TextColor3 = GONE
		end

		for name, row in rows do
			local s = char:GetAttribute(name .. "State")
			row.TextColor3 = if s == "gone" then GONE elseif s == "limp" then LIMP else OK
		end
	end)

	return function()
		inputConn:Disconnect()
		stepConn:Disconnect()
		gui:Destroy()
	end
end

return DevOverlay
