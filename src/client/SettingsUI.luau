--!strict

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local SettingsUI = {}

export type Callbacks = {
	onTopButtonClick: () -> (),
	onTouchClose: () -> (),
	onToggleScreenShake: () -> (),
	onToggleStreamerMode: () -> (),
	onChangeFOV: (newFov: number) -> (),
	onResetDefault: () -> (),
}

local COLOR_BG = Color3.fromRGB(24, 27, 22)
local COLOR_CARD = Color3.fromRGB(34, 38, 31)
local COLOR_STROKE = Color3.fromRGB(110, 124, 98)
local COLOR_TEXT = Color3.fromRGB(250, 252, 248)
local COLOR_MUTED = Color3.fromRGB(208, 216, 202)
local COLOR_ON_BG = Color3.fromRGB(64, 112, 52)
local COLOR_ON_TEXT = Color3.fromRGB(255, 255, 255)
local COLOR_OFF_BG = Color3.fromRGB(58, 54, 50)
local COLOR_OFF_TEXT = Color3.fromRGB(235, 235, 232)
local COLOR_ACCENT = Color3.fromRGB(178, 238, 128)

local screenGui: ScreenGui
local backdrop: TextButton
local openButton: TextButton
local modalFrame: Frame
local shakeBtn: TextButton
local streamerBtn: TextButton
local fovValueLabel: TextLabel
local sliderTrack: TextButton
local sliderFill: Frame
local sliderKnob: Frame
local closeHint: TextLabel
local touchCloseBtn: TextButton

local draggingSlider = false
local activeCallbacks: Callbacks? = nil

local function styleToggleButton(btn: TextButton, enabled: boolean)
	btn.Text = if enabled then "ON" else "OFF"
	btn.BackgroundColor3 = if enabled then COLOR_ON_BG else COLOR_OFF_BG
	btn.TextColor3 = if enabled then COLOR_ON_TEXT else COLOR_OFF_TEXT
end

local function updateSliderVisual(fov: number)
	local minFov = Config.CAMERA_FOV_MIN
	local maxFov = Config.CAMERA_FOV_MAX
	local clamped = math.clamp(math.round(fov), minFov, maxFov)
	local alpha = (clamped - minFov) / math.max(1, maxFov - minFov)

	if fovValueLabel then
		fovValueLabel.Text = string.format("%d°", clamped)
	end
	if sliderFill then
		sliderFill.Size = UDim2.fromScale(alpha, 1)
	end
	if sliderKnob then
		sliderKnob.Position = UDim2.new(alpha, 0, 0.5, 0)
	end
end

local function computeFovFromX(absX: number): number
	local trackPos = sliderTrack.AbsolutePosition.X
	local trackWidth = math.max(1, sliderTrack.AbsoluteSize.X)
	local alpha = math.clamp((absX - trackPos) / trackWidth, 0, 1)
	local raw = Config.CAMERA_FOV_MIN + alpha * (Config.CAMERA_FOV_MAX - Config.CAMERA_FOV_MIN)
	return math.clamp(math.round(raw), Config.CAMERA_FOV_MIN, Config.CAMERA_FOV_MAX)
end

local function makeRow(parent: Instance, yOffset: number, labelText: string, subText: string): Frame
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, -32, 0, 48)
	row.Position = UDim2.fromOffset(16, yOffset)
	row.BackgroundColor3 = COLOR_CARD
	row.BackgroundTransparency = 0.05
	row.BorderSizePixel = 0
	row.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 5)
	corner.Parent = row

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(78, 88, 70)
	stroke.Thickness = 1
	stroke.Parent = row

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, -96, 0, 22)
	title.Position = UDim2.fromOffset(12, 5)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.RobotoMono
	title.TextSize = 14
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextColor3 = COLOR_TEXT
	title.Text = labelText
	title.Parent = row

	local sub = Instance.new("TextLabel")
	sub.Size = UDim2.new(1, -96, 0, 16)
	sub.Position = UDim2.fromOffset(12, 26)
	sub.BackgroundTransparency = 1
	sub.Font = Enum.Font.RobotoMono
	sub.TextSize = 11
	sub.TextXAlignment = Enum.TextXAlignment.Left
	sub.TextColor3 = COLOR_MUTED
	sub.Text = subText
	sub.Parent = row

	return row
end

local function makeToggleButton(parent: Instance): TextButton
	local btn = Instance.new("TextButton")
	btn.AnchorPoint = Vector2.new(1, 0.5)
	btn.Size = UDim2.fromOffset(64, 28)
	btn.Position = UDim2.new(1, -12, 0.5, 0)
	btn.AutoButtonColor = true
	btn.BorderSizePixel = 0
	btn.Font = Enum.Font.RobotoMono
	btn.TextSize = 13
	btn.Text = "ON"
	btn.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 4)
	corner.Parent = btn

	local stroke = Instance.new("UIStroke")
	stroke.Color = COLOR_STROKE
	stroke.Thickness = 1
	stroke.Parent = btn

	return btn
end

function SettingsUI.init(callbacks: Callbacks)
	activeCallbacks = callbacks

	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

	local existing = playerGui:FindFirstChild("OneMoreLawnSettings")
	if existing then
		existing:Destroy()
	end

	screenGui = Instance.new("ScreenGui")
	screenGui.Name = "OneMoreLawnSettings"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = true
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.DisplayOrder = 20
	screenGui.Parent = playerGui

	-- Invisible modal backdrop (Modal = true unlocks cursor in First-Person without darkening screen)
	backdrop = Instance.new("TextButton")
	backdrop.Name = "ModalBackdrop"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.Position = UDim2.fromScale(0, 0)
	backdrop.BackgroundTransparency = 1
	backdrop.BorderSizePixel = 0
	backdrop.Text = ""
	backdrop.AutoButtonColor = false
	backdrop.Active = true
	backdrop.Modal = true
	backdrop.ZIndex = 1
	backdrop.Visible = false
	backdrop.Parent = screenGui

	-- Top-right minimalist [M] Settings button (clicking opens only; closing is strictly via [M] key)
	openButton = Instance.new("TextButton")
	openButton.Name = "OpenSettingsButton"
	openButton.AnchorPoint = Vector2.new(1, 0)
	openButton.Size = UDim2.fromOffset(126, 30)
	openButton.Position = UDim2.new(1, -16, 0, 14)
	openButton.BackgroundColor3 = COLOR_BG
	openButton.BackgroundTransparency = 0.15
	openButton.BorderSizePixel = 0
	openButton.Font = Enum.Font.RobotoMono
	openButton.TextSize = 13
	openButton.TextColor3 = COLOR_TEXT
	openButton.Text = "[M] Settings"
	openButton.ZIndex = 11
	openButton.Parent = screenGui

	local btnCorner = Instance.new("UICorner")
	btnCorner.CornerRadius = UDim.new(0, 5)
	btnCorner.Parent = openButton

	local btnStroke = Instance.new("UIStroke")
	btnStroke.Color = COLOR_STROKE
	btnStroke.Thickness = 1
	btnStroke.Parent = openButton

	openButton.MouseButton1Click:Connect(function()
		if activeCallbacks then
			activeCallbacks.onTopButtonClick()
		end
	end)

	-- Centered minimalist Settings panel (always above backdrop via ZIndex = 10)
	modalFrame = Instance.new("Frame")
	modalFrame.Name = "SettingsPanel"
	modalFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	modalFrame.Size = UDim2.fromOffset(390, 298)
	modalFrame.Position = UDim2.fromScale(0.5, 0.5)
	modalFrame.BackgroundColor3 = COLOR_BG
	modalFrame.BackgroundTransparency = 0.06
	modalFrame.BorderSizePixel = 0
	modalFrame.Active = true
	modalFrame.ZIndex = 10
	modalFrame.Visible = false
	modalFrame.Parent = screenGui

	local panelCorner = Instance.new("UICorner")
	panelCorner.CornerRadius = UDim.new(0, 7)
	panelCorner.Parent = modalFrame

	local panelStroke = Instance.new("UIStroke")
	panelStroke.Color = COLOR_STROKE
	panelStroke.Thickness = 1.2
	panelStroke.Parent = modalFrame

	-- Header (no X button — close strictly via [M] key)
	local header = Instance.new("TextLabel")
	header.Size = UDim2.new(1, -32, 0, 36)
	header.Position = UDim2.fromOffset(16, 8)
	header.BackgroundTransparency = 1
	header.Font = Enum.Font.RobotoMono
	header.TextSize = 16
	header.TextXAlignment = Enum.TextXAlignment.Left
	header.TextColor3 = COLOR_TEXT
	header.Text = "SETTINGS  //  PAK TUA"
	header.Parent = modalFrame

	local divider = Instance.new("Frame")
	divider.Size = UDim2.new(1, -32, 0, 1)
	divider.Position = UDim2.fromOffset(16, 46)
	divider.BackgroundColor3 = COLOR_STROKE
	divider.BackgroundTransparency = 0.35
	divider.BorderSizePixel = 0
	divider.Parent = modalFrame

	-- Row 1: Screen Shake
	local shakeRow = makeRow(modalFrame, 58, "Screen Shake", "Getaran mesin mower & strimmer")
	shakeBtn = makeToggleButton(shakeRow)
	shakeBtn.MouseButton1Click:Connect(function()
		if activeCallbacks then
			activeCallbacks.onToggleScreenShake()
		end
	end)

	-- Row 2: Streamer Mode
	local streamerRow = makeRow(modalFrame, 114, "Streamer Mode", "Bisukan musik radio (bebas klaim)")
	streamerBtn = makeToggleButton(streamerRow)
	streamerBtn.MouseButton1Click:Connect(function()
		if activeCallbacks then
			activeCallbacks.onToggleStreamerMode()
		end
	end)

	-- Row 3: Camera FOV Slider (70 - 95)
	local fovRow = Instance.new("Frame")
	fovRow.Size = UDim2.new(1, -32, 0, 68)
	fovRow.Position = UDim2.fromOffset(16, 170)
	fovRow.BackgroundColor3 = COLOR_CARD
	fovRow.BackgroundTransparency = 0.05
	fovRow.BorderSizePixel = 0
	fovRow.Parent = modalFrame

	local fovCorner = Instance.new("UICorner")
	fovCorner.CornerRadius = UDim.new(0, 5)
	fovCorner.Parent = fovRow

	local fovStroke = Instance.new("UIStroke")
	fovStroke.Color = Color3.fromRGB(78, 88, 70)
	fovStroke.Thickness = 1
	fovStroke.Parent = fovRow

	local fovTitle = Instance.new("TextLabel")
	fovTitle.Size = UDim2.new(1, -80, 0, 22)
	fovTitle.Position = UDim2.fromOffset(12, 6)
	fovTitle.BackgroundTransparency = 1
	fovTitle.Font = Enum.Font.RobotoMono
	fovTitle.TextSize = 14
	fovTitle.TextXAlignment = Enum.TextXAlignment.Left
	fovTitle.TextColor3 = COLOR_TEXT
	fovTitle.Text = "Camera FOV (First-Person)"
	fovTitle.Parent = fovRow

	fovValueLabel = Instance.new("TextLabel")
	fovValueLabel.Name = "FovValue"
	fovValueLabel.AnchorPoint = Vector2.new(1, 0)
	fovValueLabel.Size = UDim2.fromOffset(60, 22)
	fovValueLabel.Position = UDim2.new(1, -12, 0, 6)
	fovValueLabel.BackgroundTransparency = 1
	fovValueLabel.Font = Enum.Font.RobotoMono
	fovValueLabel.TextSize = 14
	fovValueLabel.TextXAlignment = Enum.TextXAlignment.Right
	fovValueLabel.TextColor3 = COLOR_ACCENT
	fovValueLabel.Text = "82°"
	fovValueLabel.Parent = fovRow

	local minLbl = Instance.new("TextLabel")
	minLbl.Size = UDim2.fromOffset(30, 14)
	minLbl.Position = UDim2.fromOffset(12, 48)
	minLbl.BackgroundTransparency = 1
	minLbl.Font = Enum.Font.RobotoMono
	minLbl.TextSize = 10
	minLbl.TextXAlignment = Enum.TextXAlignment.Left
	minLbl.TextColor3 = COLOR_MUTED
	minLbl.Text = string.format("%d°", Config.CAMERA_FOV_MIN)
	minLbl.Parent = fovRow

	local maxLbl = Instance.new("TextLabel")
	maxLbl.AnchorPoint = Vector2.new(1, 0)
	maxLbl.Size = UDim2.fromOffset(30, 14)
	maxLbl.Position = UDim2.new(1, -12, 0, 48)
	maxLbl.BackgroundTransparency = 1
	maxLbl.Font = Enum.Font.RobotoMono
	maxLbl.TextSize = 10
	maxLbl.TextXAlignment = Enum.TextXAlignment.Right
	maxLbl.TextColor3 = COLOR_MUTED
	maxLbl.Text = string.format("%d°", Config.CAMERA_FOV_MAX)
	maxLbl.Parent = fovRow

	sliderTrack = Instance.new("TextButton")
	sliderTrack.Name = "FovSliderTrack"
	sliderTrack.Size = UDim2.new(1, -24, 0, 10)
	sliderTrack.Position = UDim2.fromOffset(12, 34)
	sliderTrack.BackgroundColor3 = Color3.fromRGB(58, 64, 52)
	sliderTrack.BorderSizePixel = 0
	sliderTrack.AutoButtonColor = false
	sliderTrack.Text = ""
	sliderTrack.Parent = fovRow

	local trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(1, 0)
	trackCorner.Parent = sliderTrack

	sliderFill = Instance.new("Frame")
	sliderFill.Name = "Fill"
	sliderFill.Size = UDim2.fromScale(0.5, 1)
	sliderFill.BackgroundColor3 = COLOR_ACCENT
	sliderFill.BorderSizePixel = 0
	sliderFill.Parent = sliderTrack

	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(1, 0)
	fillCorner.Parent = sliderFill

	sliderKnob = Instance.new("Frame")
	sliderKnob.Name = "Knob"
	sliderKnob.AnchorPoint = Vector2.new(0.5, 0.5)
	sliderKnob.Size = UDim2.fromOffset(14, 14)
	sliderKnob.Position = UDim2.new(0.5, 0, 0.5, 0)
	sliderKnob.BackgroundColor3 = COLOR_TEXT
	sliderKnob.BorderSizePixel = 0
	sliderKnob.Parent = sliderTrack

	local knobCorner = Instance.new("UICorner")
	knobCorner.CornerRadius = UDim.new(1, 0)
	knobCorner.Parent = sliderKnob

	local knobStroke = Instance.new("UIStroke")
	knobStroke.Color = COLOR_BG
	knobStroke.Thickness = 1.5
	knobStroke.Parent = sliderKnob

	local function applySliderAt(x: number)
		local fov = computeFovFromX(x)
		updateSliderVisual(fov)
		if activeCallbacks then
			activeCallbacks.onChangeFOV(fov)
		end
	end

	sliderTrack.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			draggingSlider = true
			applySliderAt(input.Position.X)
		end
	end)

	UserInputService.InputChanged:Connect(function(input: InputObject)
		if not draggingSlider then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
			applySliderAt(input.Position.X)
		end
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			draggingSlider = false
		end
	end)

	-- Footer: Reset Default + Clear [M] close instruction
	local resetBtn = Instance.new("TextButton")
	resetBtn.Name = "ResetDefaultButton"
	resetBtn.Size = UDim2.fromOffset(132, 30)
	resetBtn.Position = UDim2.fromOffset(16, 252)
	resetBtn.BackgroundColor3 = COLOR_OFF_BG
	resetBtn.BorderSizePixel = 0
	resetBtn.Font = Enum.Font.RobotoMono
	resetBtn.TextSize = 12
	resetBtn.TextColor3 = COLOR_TEXT
	resetBtn.Text = "Reset Default"
	resetBtn.Parent = modalFrame

	local resetCorner = Instance.new("UICorner")
	resetCorner.CornerRadius = UDim.new(0, 4)
	resetCorner.Parent = resetBtn

	local resetStroke = Instance.new("UIStroke")
	resetStroke.Color = COLOR_STROKE
	resetStroke.Thickness = 1
	resetStroke.Parent = resetBtn

	resetBtn.MouseButton1Click:Connect(function()
		if activeCallbacks then
			activeCallbacks.onResetDefault()
		end
	end)

	closeHint = Instance.new("TextLabel")
	closeHint.AnchorPoint = Vector2.new(1, 0)
	closeHint.Size = UDim2.fromOffset(200, 30)
	closeHint.Position = UDim2.new(1, -16, 0, 252)
	closeHint.BackgroundTransparency = 1
	closeHint.Font = Enum.Font.RobotoMono
	closeHint.TextSize = 12
	closeHint.TextXAlignment = Enum.TextXAlignment.Right
	closeHint.TextColor3 = COLOR_TEXT
	closeHint.Text = "Tekan [M] untuk menutup"
	closeHint.Parent = modalFrame

	-- Touch / Gamepad only close button (hidden on PC KeyboardAndMouse to preserve S12-4 [M]-only close)
	touchCloseBtn = Instance.new("TextButton")
	touchCloseBtn.Name = "TouchCloseButton"
	touchCloseBtn.AnchorPoint = Vector2.new(1, 0)
	touchCloseBtn.Size = UDim2.fromOffset(96, 30)
	touchCloseBtn.Position = UDim2.new(1, -16, 0, 252)
	touchCloseBtn.BackgroundColor3 = COLOR_ON_BG
	touchCloseBtn.BorderSizePixel = 0
	touchCloseBtn.Font = Enum.Font.RobotoMono
	touchCloseBtn.TextSize = 13
	touchCloseBtn.TextColor3 = COLOR_ON_TEXT
	touchCloseBtn.Text = "Tutup"
	touchCloseBtn.Visible = false
	touchCloseBtn.Parent = modalFrame

	local tcCorner = Instance.new("UICorner")
	tcCorner.CornerRadius = UDim.new(0, 4)
	tcCorner.Parent = touchCloseBtn

	local tcStroke = Instance.new("UIStroke")
	tcStroke.Color = COLOR_STROKE
	tcStroke.Thickness = 1
	tcStroke.Parent = touchCloseBtn

	touchCloseBtn.MouseButton1Click:Connect(function()
		if activeCallbacks then
			activeCallbacks.onTouchClose()
		end
	end)
end

function SettingsUI.setPreferredInput(pref: Enum.PreferredInput)
	local isNonKeyboard = (pref == Enum.PreferredInput.Touch or pref == Enum.PreferredInput.Gamepad)
	if closeHint then
		closeHint.Visible = not isNonKeyboard
	end
	if touchCloseBtn then
		touchCloseBtn.Visible = isNonKeyboard
	end
	if openButton then
		if pref == Enum.PreferredInput.Touch then
			openButton.Text = "Settings"
		elseif pref == Enum.PreferredInput.Gamepad then
			openButton.Text = "[D-Down] Menu"
		else
			openButton.Text = "[M] Settings"
		end
	end
end

function SettingsUI.setOpen(open: boolean)
	if backdrop then
		backdrop.Visible = open
	end
	if modalFrame then
		modalFrame.Visible = open
	end
	if not open then
		draggingSlider = false
	end
end

function SettingsUI.syncState(screenShake: boolean, streamerMode: boolean, fov: number)
	if shakeBtn then
		styleToggleButton(shakeBtn, screenShake)
	end
	if streamerBtn then
		styleToggleButton(streamerBtn, streamerMode)
	end
	updateSliderVisual(fov)
end

return SettingsUI
