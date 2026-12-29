--!strict

local Players = game:GetService("Players")

local InputManager = require(script.Parent:WaitForChild("InputManager"))

local MobileControlsUI = {}

local COLOR_BG = Color3.fromRGB(24, 27, 22)
local COLOR_BG_HELD = Color3.fromRGB(64, 112, 52)
local COLOR_STROKE = Color3.fromRGB(115, 130, 102)
local COLOR_TEXT = Color3.fromRGB(248, 252, 244)

local screenGui: ScreenGui
local drivingGroup: Frame
local onFootGroup: Frame
local startBtn: TextButton
local trimBtn: TextButton

local function makeRoundButton(parent: Instance, name: string, label: string, sizePx: number, pos: UDim2, cornerRadius: number?): TextButton
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.AnchorPoint = Vector2.new(1, 1)
	btn.Size = UDim2.fromOffset(sizePx, sizePx)
	btn.Position = pos
	btn.BackgroundColor3 = COLOR_BG
	btn.BackgroundTransparency = 0.22
	btn.BorderSizePixel = 0
	btn.AutoButtonColor = false
	btn.Font = Enum.Font.RobotoMono
	btn.TextSize = if sizePx >= 64 then 13 else 12
	btn.TextColor3 = COLOR_TEXT
	btn.Text = label
	btn.TextWrapped = true
	btn.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = if cornerRadius then UDim.new(0, cornerRadius) else UDim.new(1, 0)
	corner.Parent = btn

	local stroke = Instance.new("UIStroke")
	stroke.Color = COLOR_STROKE
	stroke.Thickness = 1.4
	stroke.Parent = btn

	return btn
end

local function attachHoldHighlight(btn: TextButton, actionName: InputManager.ActionName)
	InputManager.onPressed(actionName, function()
		btn.BackgroundColor3 = COLOR_BG_HELD
		btn.BackgroundTransparency = 0.1
	end)
	InputManager.onReleased(actionName, function()
		btn.BackgroundColor3 = COLOR_BG
		btn.BackgroundTransparency = 0.22
	end)
end

local function updateVisibility()
	if not screenGui then
		return
	end
	local isTouch = (InputManager.getPreferredInput() == Enum.PreferredInput.Touch)
	screenGui.Enabled = isTouch
	if not isTouch then
		return
	end

	local isDriving, strimmerEquipped = InputManager.getState()
	drivingGroup.Visible = isDriving
	onFootGroup.Visible = not isDriving
	if trimBtn then
		trimBtn.Visible = (not isDriving) and strimmerEquipped
	end
end

function MobileControlsUI.init()
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

	local existing = playerGui:FindFirstChild("OneMoreLawnMobileControls")
	if existing then
		existing:Destroy()
	end

	screenGui = Instance.new("ScreenGui")
	screenGui.Name = "OneMoreLawnMobileControls"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = true
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.DisplayOrder = 12
	screenGui.Enabled = false
	screenGui.Parent = playerGui

	-- Shared utility buttons on mid-right (CAM & SCAN available both Driving and On-Foot)
	local sharedGroup = Instance.new("Frame")
	sharedGroup.Name = "SharedControls"
	sharedGroup.Size = UDim2.fromScale(1, 1)
	sharedGroup.BackgroundTransparency = 1
	sharedGroup.Parent = screenGui

	local camBtn = makeRoundButton(sharedGroup, "CamButton", "CAM", 58, UDim2.new(1, -20, 1, -172), 14)
	local scanBtn = makeRoundButton(sharedGroup, "ScanButton", "SCAN", 58, UDim2.new(1, -20, 1, -240), 14)
	InputManager.bindUIButton("ToggleCamera", camBtn)
	InputManager.bindUIButton("ScanRemaining", scanBtn)

	-- Driving group (bottom-right cluster: START hold, PISAU, RADIO)
	drivingGroup = Instance.new("Frame")
	drivingGroup.Name = "DrivingControls"
	drivingGroup.Size = UDim2.fromScale(1, 1)
	drivingGroup.BackgroundTransparency = 1
	drivingGroup.Visible = false
	drivingGroup.Parent = screenGui

	startBtn = makeRoundButton(drivingGroup, "StartHoldButton", "START\n(Tahan)", 68, UDim2.new(1, -20, 1, -92))
	local bladesBtn = makeRoundButton(drivingGroup, "BladesButton", "PISAU", 62, UDim2.new(1, -98, 1, -94))
	local radioBtn = makeRoundButton(drivingGroup, "RadioButton", "RADIO", 58, UDim2.new(1, -98, 1, -168), 14)

	InputManager.bindUIButton("IgnitionHold", startBtn)
	InputManager.bindUIButton("ToggleBlades", bladesBtn)
	InputManager.bindUIButton("ToggleRadio", radioBtn)
	attachHoldHighlight(startBtn, "IgnitionHold")

	-- On-Foot group (bottom-right: POTONG hold button, visible ONLY when StrimmerTool equipped)
	onFootGroup = Instance.new("Frame")
	onFootGroup.Name = "OnFootControls"
	onFootGroup.Size = UDim2.fromScale(1, 1)
	onFootGroup.BackgroundTransparency = 1
	onFootGroup.Visible = true
	onFootGroup.Parent = screenGui

	trimBtn = makeRoundButton(onFootGroup, "TrimHoldButton", "POTONG\n(Tahan)", 68, UDim2.new(1, -20, 1, -92))
	trimBtn.Visible = false
	InputManager.bindUIButton("UseStrimmer", trimBtn)
	attachHoldHighlight(trimBtn, "UseStrimmer")

	InputManager.onPreferredInputChanged(function()
		updateVisibility()
	end)
	InputManager.onContextChanged(function()
		updateVisibility()
	end)

	updateVisibility()
	print("[MobileControlsUI] Initialized (S12-2)")
end

return MobileControlsUI
