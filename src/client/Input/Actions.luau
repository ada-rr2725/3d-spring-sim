--!strict
-- Input via the Input Action System. ContextActionService is being sunset, and UserInputService
-- events are the wrong tool for gameplay, so everything routes through InputAction.
--
-- Three Bool actions, not a Direction1D axis: a Direction1D binding can only take KeyCodes for
-- its Up/Down, so it cannot be driven by an on-screen button. Mobile is the primary platform
-- here, so lean is two Bool actions that a UIButton can bind to.
--
-- Device layout comes from UserInputService.PreferredInput, never from TouchEnabled.

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Actions = {}

local player = Players.LocalPlayer

local function makeAction(parent: Instance, name: string): InputAction
	local action = Instance.new("InputAction")
	action.Name = name
	action.Type = Enum.InputActionType.Bool
	action.Parent = parent
	return action
end

local function keyBinding(action: InputAction, name: string, key: Enum.KeyCode)
	local b = Instance.new("InputBinding")
	b.Name = name
	b.KeyCode = key
	b.Parent = action
end

local function touchBinding(action: InputAction, button: GuiButton)
	local b = Instance.new("InputBinding")
	b.Name = "TouchBinding"
	b.UIButton = button
	b.Parent = action
end

local function controlButton(parent: ScreenGui, name: string, pos: UDim2, size: UDim2, label: string): TextButton
	local b = Instance.new("TextButton")
	b.Name = name
	b.AnchorPoint = Vector2.new(0.5, 1)
	b.Position = pos
	b.Size = size
	b.BackgroundColor3 = Color3.fromRGB(24, 26, 32)
	b.BackgroundTransparency = 0.25
	b.BorderSizePixel = 0
	b.Text = label
	b.TextColor3 = Color3.fromRGB(235, 238, 245)
	b.TextScaled = true
	b.AutoButtonColor = true
	b.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 14)
	corner.Parent = b

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(221, 171, 46)
	stroke.Thickness = 2
	stroke.Transparency = 0.45
	stroke.Parent = b

	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 10)
	pad.PaddingBottom = UDim.new(0, 10)
	pad.Parent = b

	return b
end

function Actions.start()
	local playerGui = player:WaitForChild("PlayerGui")

	local gui = Instance.new("ScreenGui")
	gui.Name = "TouchControls"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.Parent = playerGui

	local leftBtn = controlButton(gui, "LeanLeftButton", UDim2.new(0, 100, 1, -28), UDim2.new(0, 104, 0, 104), "◀")
	local rightBtn = controlButton(gui, "LeanRightButton", UDim2.new(0, 220, 1, -28), UDim2.new(0, 104, 0, 104), "▶")
	local pumpBtn = controlButton(gui, "PumpButton", UDim2.new(1, -110, 1, -28), UDim2.new(0, 132, 0, 132), "PUMP")
	-- Shown only once you are off the stick: alternating these is the worm crawl.
	local curlBtn = controlButton(gui, "CurlButton", UDim2.new(1, -110, 1, -172), UDim2.new(0, 124, 0, 104), "CURL")
	local extendBtn = controlButton(gui, "ExtendButton", UDim2.new(1, -242, 1, -172), UDim2.new(0, 124, 0, 104), "REACH")

	-- A high-priority sinking context so our keys never also drive the default character scripts.
	local context = Instance.new("InputContext")
	context.Name = "PogoContext"
	context.Priority = 2500
	context.Sink = true
	context.Parent = player

	local leanLeft = makeAction(context, "LeanLeft")
	keyBinding(leanLeft, "KeyboardBinding", Enum.KeyCode.A)
	keyBinding(leanLeft, "ArrowBinding", Enum.KeyCode.Left)
	keyBinding(leanLeft, "GamepadBinding", Enum.KeyCode.DPadLeft)
	touchBinding(leanLeft, leftBtn)

	local leanRight = makeAction(context, "LeanRight")
	keyBinding(leanRight, "KeyboardBinding", Enum.KeyCode.D)
	keyBinding(leanRight, "ArrowBinding", Enum.KeyCode.Right)
	keyBinding(leanRight, "GamepadBinding", Enum.KeyCode.DPadRight)
	touchBinding(leanRight, rightBtn)

	local pump = makeAction(context, "Pump")
	keyBinding(pump, "KeyboardBinding", Enum.KeyCode.Space)
	keyBinding(pump, "GamepadBinding", Enum.KeyCode.ButtonA)
	touchBinding(pump, pumpBtn)

	-- Body poses for when you are off the stick. Happy Wheels maps these to Up and Down after an
	-- ejection -- Up straightens the arms and legs, Down curls into a ball -- and alternating them
	-- is the only way a dismounted rider moves. Same idea, same keys.
	local curl = makeAction(context, "Curl")
	keyBinding(curl, "KeyboardBinding", Enum.KeyCode.S)
	keyBinding(curl, "ArrowBinding", Enum.KeyCode.Down)
	keyBinding(curl, "GamepadBinding", Enum.KeyCode.ButtonB)
	touchBinding(curl, curlBtn)

	local extend = makeAction(context, "Extend")
	keyBinding(extend, "KeyboardBinding", Enum.KeyCode.W)
	keyBinding(extend, "ArrowBinding", Enum.KeyCode.Up)
	keyBinding(extend, "GamepadBinding", Enum.KeyCode.ButtonY)
	touchBinding(extend, extendBtn)

	context.Enabled = true

	local dismounted = false
	local function refreshLayout()
		local touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
		leftBtn.Visible = touch
		rightBtn.Visible = touch
		-- Pump is meaningless off the stick; curl and reach are meaningless on it. Swapping them
		-- keeps the touch layout to three buttons however you are travelling.
		pumpBtn.Visible = touch and not dismounted
		curlBtn.Visible = touch and dismounted
		extendBtn.Visible = touch and dismounted
	end
	refreshLayout()
	local layoutConn = UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(refreshLayout)

	local api = {
		-- -1 (left) .. 1 (right). Both held cancels out, which is correct and feels right.
		lean = function(): number
			local l = leanLeft:GetState() and 1 or 0
			local r = leanRight:GetState() and 1 or 0
			return r - l
		end,
		pumpHeld = function(): boolean
			return pump:GetState() == true
		end,
		pumpPressed = pump.Pressed,
		pumpReleased = pump.Released,
		curl = function(): boolean
			return curl:GetState() == true
		end,
		extend = function(): boolean
			return extend:GetState() == true
		end,
		-- Lets the HUD swap between stick controls and scramble controls.
		setDismounted = function(value: boolean)
			if dismounted ~= value then
				dismounted = value
				refreshLayout()
			end
		end,
	}

	local function cleanup()
		layoutConn:Disconnect()
		context:Destroy()
		gui:Destroy()
	end

	return api, cleanup
end

export type ActionApi = typeof((Actions.start()))

return Actions
