--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SettingsStore = require(Shared:WaitForChild("SettingsStore"))

local SettingsUI = {}

local screenGui: ScreenGui
local backdrop: TextButton
local modal: Frame
local openState = false
local openedListeners: { () -> () } = {}

local shakeBtn: TextButton
local streamerBtn: TextButton
local fovLabel: TextLabel
local fovFill: Frame

local function refreshControls()
	if not shakeBtn then
		return
	end
	local st = SettingsStore.get()

	shakeBtn.Text = if st.screenShake then "ON" else "OFF"
	shakeBtn.BackgroundColor3 = if st.screenShake
		then Color3.fromRGB(68, 140, 58)
		else Color3.fromRGB(115, 58, 52)

	streamerBtn.Text = if st.streamerMode then "ON (Mute Radio)" else "OFF"
	streamerBtn.BackgroundColor3 = if st.streamerMode
		then Color3.fromRGB(68, 140, 58)
		else Color3.fromRGB(74, 78, 70)

	fovLabel.Text = string.format("FOV Kamera: %d°", st.fov)
	local ratio = (st.fov - Config.CAMERA_FOV_MIN) / math.max(1, Config.CAMERA_FOV_MAX - Config.CAMERA_FOV_MIN)
	fovFill.Size = UDim2.fromScale(math.clamp(ratio, 0, 1), 1)
end

function SettingsUI.isOpen(): boolean
	return openState
end

function SettingsUI.onOpened(cb: () -> ())
	table.insert(openedListeners, cb)
end

function SettingsUI.setOpen(open: boolean)
	openState = open
	if backdrop then
		backdrop.Visible = open
	end
	if modal then
		modal.Visible = open
	end
	if open then
		for i = 1, #openedListeners do
			openedListeners[i]()
		end
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
	end
end

function SettingsUI.close()
	SettingsUI.setOpen(false)
end

function SettingsUI.init()
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

	screenGui = Instance.new("ScreenGui")
	screenGui.Name = "OneMoreLawnSettings"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = true
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.DisplayOrder = 18
	screenGui.Parent = playerGui

	-- Transparent full-screen Modal backdrop: unlocks First-Person cursor and closes Settings on outside click
	backdrop = Instance.new("TextButton")
	backdrop.Name = "ModalBackdrop"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.Position = UDim2.fromScale(0, 0)
	backdrop.BackgroundTransparency = 1
	backdrop.BorderSizePixel = 0
	backdrop.Text = ""
	backdrop.AutoButtonColor = false
	backdrop.Modal = true
	backdrop.Active = true
	backdrop.ZIndex = 1
	backdrop.Visible = false
	backdrop.Parent = screenGui

	-- Compact top-right toggle pill (positioned clear of LobbyToggle at x=-270..-128)
	local toggleBtn = Instance.new("TextButton")
	toggleBtn.Name = "SettingsToggle"
	toggleBtn.Size = UDim2.fromOffset(112, 30)
	toggleBtn.Position = UDim2.new(1, -120, 0, 16)
	toggleBtn.BackgroundColor3 = Color3.fromRGB(22, 24, 20)
	toggleBtn.BackgroundTransparency = 0.18
	toggleBtn.BorderSizePixel = 0
	toggleBtn.Font = Enum.Font.RobotoMono
	toggleBtn.TextSize = 12
	toggleBtn.TextColor3 = Color3.fromRGB(235, 240, 228)
	toggleBtn.Text = "[M] Settings"
	toggleBtn.ZIndex = 12
	toggleBtn.Parent = screenGui

	local tCorner = Instance.new("UICorner")
	tCorner.CornerRadius = UDim.new(0, 6)
	tCorner.Parent = toggleBtn

	local tStroke = Instance.new("UIStroke")
	tStroke.Color = Color3.fromRGB(85, 95, 78)
	tStroke.Thickness = 1
	tStroke.Parent = toggleBtn

	modal = Instance.new("Frame")
	modal.Name = "SettingsModal"
	modal.Size = UDim2.fromOffset(330, 236)
	modal.Position = UDim2.new(1, -346, 0, 54)
	modal.BackgroundColor3 = Color3.fromRGB(22, 24, 20)
	modal.BackgroundTransparency = 0.08
	modal.BorderSizePixel = 0
	modal.Active = true
	modal.ZIndex = 10
	modal.Visible = false
	modal.Parent = screenGui

	local mCorner = Instance.new("UICorner")
	mCorner.CornerRadius = UDim.new(0, 8)
	mCorner.Parent = modal

	local mStroke = Instance.new("UIStroke")
	mStroke.Color = Color3.fromRGB(100, 112, 92)
	mStroke.Thickness = 1.2
	mStroke.Parent = modal

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, -24, 0, 28)
	title.Position = UDim2.fromOffset(12, 10)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.RobotoMono
	title.TextSize = 15
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextColor3 = Color3.fromRGB(245, 242, 228)
	title.Text = "PENGATURAN (FR-09)"
	title.Parent = modal

	-- Row 1: Screen Shake
	local shakeLabel = Instance.new("TextLabel")
	shakeLabel.Size = UDim2.fromOffset(170, 28)
	shakeLabel.Position = UDim2.fromOffset(14, 48)
	shakeLabel.BackgroundTransparency = 1
	shakeLabel.Font = Enum.Font.RobotoMono
	shakeLabel.TextSize = 13
	shakeLabel.TextXAlignment = Enum.TextXAlignment.Left
	shakeLabel.TextColor3 = Color3.fromRGB(218, 225, 210)
	shakeLabel.Text = "Getaran Kamera"
	shakeLabel.Parent = modal

	shakeBtn = Instance.new("TextButton")
	shakeBtn.Size = UDim2.fromOffset(118, 28)
	shakeBtn.Position = UDim2.fromOffset(196, 48)
	shakeBtn.BorderSizePixel = 0
	shakeBtn.Font = Enum.Font.RobotoMono
	shakeBtn.TextSize = 12
	shakeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	shakeBtn.Parent = modal
	local sCorner = Instance.new("UICorner")
	sCorner.CornerRadius = UDim.new(0, 5)
	sCorner.Parent = shakeBtn

	-- Row 2: Streamer Mode
	local streamerLabel = Instance.new("TextLabel")
	streamerLabel.Size = UDim2.fromOffset(170, 28)
	streamerLabel.Position = UDim2.fromOffset(14, 86)
	streamerLabel.BackgroundTransparency = 1
	streamerLabel.Font = Enum.Font.RobotoMono
	streamerLabel.TextSize = 13
	streamerLabel.TextXAlignment = Enum.TextXAlignment.Left
	streamerLabel.TextColor3 = Color3.fromRGB(218, 225, 210)
	streamerLabel.Text = "Streamer Mode"
	streamerLabel.Parent = modal

	streamerBtn = Instance.new("TextButton")
	streamerBtn.Size = UDim2.fromOffset(118, 28)
	streamerBtn.Position = UDim2.fromOffset(196, 86)
	streamerBtn.BorderSizePixel = 0
	streamerBtn.Font = Enum.Font.RobotoMono
	streamerBtn.TextSize = 12
	streamerBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	streamerBtn.Parent = modal
	local stCorner = Instance.new("UICorner")
	stCorner.CornerRadius = UDim.new(0, 5)
	stCorner.Parent = streamerBtn

	-- Row 3: FOV Control
	fovLabel = Instance.new("TextLabel")
	fovLabel.Size = UDim2.new(1, -28, 0, 22)
	fovLabel.Position = UDim2.fromOffset(14, 126)
	fovLabel.BackgroundTransparency = 1
	fovLabel.Font = Enum.Font.RobotoMono
	fovLabel.TextSize = 13
	fovLabel.TextXAlignment = Enum.TextXAlignment.Left
	fovLabel.TextColor3 = Color3.fromRGB(218, 225, 210)
	fovLabel.Text = "FOV Kamera: 82°"
	fovLabel.Parent = modal

	local minusBtn = Instance.new("TextButton")
	minusBtn.Size = UDim2.fromOffset(32, 24)
	minusBtn.Position = UDim2.fromOffset(14, 152)
	minusBtn.BackgroundColor3 = Color3.fromRGB(54, 58, 50)
	minusBtn.BorderSizePixel = 0
	minusBtn.Font = Enum.Font.RobotoMono
	minusBtn.TextSize = 15
	minusBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	minusBtn.Text = "-"
	minusBtn.Parent = modal
	local m1 = Instance.new("UICorner")
	m1.CornerRadius = UDim.new(0, 4)
	m1.Parent = minusBtn

	local fovTrack = Instance.new("Frame")
	fovTrack.Size = UDim2.fromOffset(224, 10)
	fovTrack.Position = UDim2.fromOffset(54, 159)
	fovTrack.BackgroundColor3 = Color3.fromRGB(45, 48, 42)
	fovTrack.BorderSizePixel = 0
	fovTrack.Parent = modal
	local t1 = Instance.new("UICorner")
	t1.CornerRadius = UDim.new(0, 4)
	t1.Parent = fovTrack

	fovFill = Instance.new("Frame")
	fovFill.Size = UDim2.fromScale(0.5, 1)
	fovFill.BackgroundColor3 = Color3.fromRGB(145, 210, 96)
	fovFill.BorderSizePixel = 0
	fovFill.Parent = fovTrack
	local f1 = Instance.new("UICorner")
	f1.CornerRadius = UDim.new(0, 4)
	f1.Parent = fovFill

	local plusBtn = Instance.new("TextButton")
	plusBtn.Size = UDim2.fromOffset(32, 24)
	plusBtn.Position = UDim2.fromOffset(284, 152)
	plusBtn.BackgroundColor3 = Color3.fromRGB(54, 58, 50)
	plusBtn.BorderSizePixel = 0
	plusBtn.Font = Enum.Font.RobotoMono
	plusBtn.TextSize = 15
	plusBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	plusBtn.Text = "+"
	plusBtn.Parent = modal
	local p1 = Instance.new("UICorner")
	p1.CornerRadius = UDim.new(0, 4)
	p1.Parent = plusBtn

	local resetBtn = Instance.new("TextButton")
	resetBtn.Size = UDim2.fromOffset(145, 30)
	resetBtn.Position = UDim2.fromOffset(14, 192)
	resetBtn.BackgroundColor3 = Color3.fromRGB(64, 68, 60)
	resetBtn.BorderSizePixel = 0
	resetBtn.Font = Enum.Font.RobotoMono
	resetBtn.TextSize = 12
	resetBtn.TextColor3 = Color3.fromRGB(235, 240, 228)
	resetBtn.Text = "Reset Default"
	resetBtn.Parent = modal
	local r1 = Instance.new("UICorner")
	r1.CornerRadius = UDim.new(0, 5)
	r1.Parent = resetBtn

	local closeBtn = Instance.new("TextButton")
	closeBtn.Size = UDim2.fromOffset(145, 30)
	closeBtn.Position = UDim2.fromOffset(170, 192)
	closeBtn.BackgroundColor3 = Color3.fromRGB(92, 102, 84)
	closeBtn.BorderSizePixel = 0
	closeBtn.Font = Enum.Font.RobotoMono
	closeBtn.TextSize = 12
	closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	closeBtn.Text = "Tutup"
	closeBtn.Modal = true
	closeBtn.Parent = modal
	local c1 = Instance.new("UICorner")
	c1.CornerRadius = UDim.new(0, 5)
	c1.Parent = closeBtn

	backdrop.MouseButton1Click:Connect(function()
		SettingsUI.close()
	end)
	toggleBtn.MouseButton1Click:Connect(function()
		SettingsUI.setOpen(not openState)
	end)
	closeBtn.MouseButton1Click:Connect(function()
		SettingsUI.close()
	end)
	shakeBtn.MouseButton1Click:Connect(function()
		SettingsStore.setScreenShake(not SettingsStore.isScreenShakeEnabled())
	end)
	streamerBtn.MouseButton1Click:Connect(function()
		SettingsStore.setStreamerMode(not SettingsStore.isStreamerModeEnabled())
	end)
	minusBtn.MouseButton1Click:Connect(function()
		SettingsStore.setFov(SettingsStore.getFov() - 2)
	end)
	plusBtn.MouseButton1Click:Connect(function()
		SettingsStore.setFov(SettingsStore.getFov() + 2)
	end)
	resetBtn.MouseButton1Click:Connect(function()
		SettingsStore.resetDefaults()
	end)

	-- Keyboard shortcut [M] toggles Settings in both First-Person and Third-Person
	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if input.KeyCode ~= Enum.KeyCode.M then
			return
		end
		if UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if not openState and gameProcessed then
			return
		end
		SettingsUI.setOpen(not openState)
	end)

	SettingsStore.onChanged(function()
		refreshControls()
	end)
	refreshControls()
end

return SettingsUI
