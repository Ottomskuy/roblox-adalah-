--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local HUD = {}

local screenGui: ScreenGui
local statusPanel: Frame
local hintLabel: TextLabel
local crosshair: Frame
local statusLabel: TextLabel
local coverageLabel: TextLabel
local fuelLabel: TextLabel
local alertLabel: TextLabel
local targetBanner: TextLabel
local ftueLabel: TextLabel
local promptLabel: TextLabel
local startBarBg: Frame
local startBarFill: Frame
local alertHideToken = 0
local isFuelLow = false
local isFuelEmpty = false
local isDriving = false
local isStrimmerEquipped = false
local currentPref: Enum.PreferredInput = Enum.PreferredInput.KeyboardAndMouse

local function refreshContextualHUD()
	if not statusPanel or not statusLabel or not coverageLabel or not fuelLabel or not hintLabel then
		return
	end

	statusLabel.Visible = isDriving
	fuelLabel.Visible = isDriving
	coverageLabel.Visible = true

	if currentPref == Enum.PreferredInput.Touch then
		hintLabel.Visible = false
		statusPanel.AnchorPoint = Vector2.new(0, 0)
		statusPanel.Position = UDim2.new(0, 16, 0, 64)
		statusPanel.Size = UDim2.fromOffset(250, 0)
		return
	end

	hintLabel.Visible = true
	statusPanel.AnchorPoint = Vector2.new(0, 1)
	statusPanel.Position = UDim2.new(0, 20, 1, -20)

	if currentPref == Enum.PreferredInput.Gamepad then
		if isDriving then
			hintLabel.Text = "[X] Start | [RB] Blades | [D-Right] Radio | [Y] Cam | [D-Up] Scan"
			statusPanel.Size = UDim2.fromOffset(465, 0)
		elseif isStrimmerEquipped then
			hintLabel.Text = "Hold [R2] Trim | [Y] Cam | [D-Up] Scan"
			statusPanel.Size = UDim2.fromOffset(310, 0)
		else
			hintLabel.Text = "[Y] Cam | [D-Up] Scan"
			statusPanel.Size = UDim2.fromOffset(230, 0)
		end
	else
		if isDriving then
			hintLabel.Text = "Hold [E] Start | [F] Blades | [R] Radio | [V] Cam | [H] Scan"
			statusPanel.Size = UDim2.fromOffset(445, 0)
		elseif isStrimmerEquipped then
			hintLabel.Text = "Hold [LMB] Trim | [V] Cam | [H] Scan"
			statusPanel.Size = UDim2.fromOffset(300, 0)
		else
			hintLabel.Text = "[V] Cam | [H] Scan"
			statusPanel.Size = UDim2.fromOffset(220, 0)
		end
	end
end

function HUD.init()
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

	screenGui = Instance.new("ScreenGui")
	screenGui.Name = "OneMoreLawnHUD"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = true
	screenGui.DisplayOrder = 10
	screenGui.Parent = playerGui

	-- Minimalist center crosshair dot (visible in First-Person only)
	crosshair = Instance.new("Frame")
	crosshair.Name = "Crosshair"
	crosshair.AnchorPoint = Vector2.new(0.5, 0.5)
	crosshair.Size = UDim2.fromOffset(7, 7)
	crosshair.Position = UDim2.fromScale(0.5, 0.5)
	crosshair.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	crosshair.BackgroundTransparency = 0
	crosshair.BorderSizePixel = 0
	crosshair.Parent = screenGui

	local dotCorner = Instance.new("UICorner")
	dotCorner.CornerRadius = UDim.new(1, 0)
	dotCorner.Parent = crosshair

	local dotStroke = Instance.new("UIStroke")
	dotStroke.Color = Color3.fromRGB(0, 0, 0)
	dotStroke.Thickness = 1.5
	dotStroke.Transparency = 0.1
	dotStroke.Parent = crosshair

	-- Diegetic dashboard interaction prompt (just below crosshair)
	promptLabel = Instance.new("TextLabel")
	promptLabel.Name = "InteractPrompt"
	promptLabel.AnchorPoint = Vector2.new(0.5, 0)
	promptLabel.Size = UDim2.fromOffset(340, 28)
	promptLabel.Position = UDim2.new(0.5, 0, 0.5, 18)
	promptLabel.BackgroundColor3 = Color3.fromRGB(16, 18, 14)
	promptLabel.BackgroundTransparency = 0.2
	promptLabel.BorderSizePixel = 0
	promptLabel.Font = Enum.Font.RobotoMono
	promptLabel.TextSize = 14
	promptLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	promptLabel.Text = ""
	promptLabel.Visible = false
	promptLabel.Parent = screenGui

	local promptCorner = Instance.new("UICorner")
	promptCorner.CornerRadius = UDim.new(0, 5)
	promptCorner.Parent = promptLabel

	local promptStroke = Instance.new("UIStroke")
	promptStroke.Color = Color3.fromRGB(90, 100, 82)
	promptStroke.Thickness = 1
	promptStroke.Parent = promptLabel

	-- Bottom-left contextual status panel (auto-resizes cleanly via UIListLayout + AutomaticSize.Y)
	statusPanel = Instance.new("Frame")
	statusPanel.Name = "StatusPanel"
	statusPanel.AnchorPoint = Vector2.new(0, 1)
	statusPanel.Size = UDim2.fromOffset(220, 0)
	statusPanel.AutomaticSize = Enum.AutomaticSize.Y
	statusPanel.Position = UDim2.new(0, 20, 1, -20)
	statusPanel.BackgroundColor3 = Color3.fromRGB(22, 24, 20)
	statusPanel.BackgroundTransparency = 0.25
	statusPanel.BorderSizePixel = 0
	statusPanel.Parent = screenGui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = statusPanel

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(80, 90, 72)
	stroke.Thickness = 1
	stroke.Parent = statusPanel

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 8)
	padding.PaddingBottom = UDim.new(0, 8)
	padding.PaddingLeft = UDim.new(0, 10)
	padding.PaddingRight = UDim.new(0, 10)
	padding.Parent = statusPanel

	local listLayout = Instance.new("UIListLayout")
	listLayout.FillDirection = Enum.FillDirection.Vertical
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Padding = UDim.new(0, 4)
	listLayout.Parent = statusPanel

	statusLabel = Instance.new("TextLabel")
	statusLabel.Name = "Status"
	statusLabel.LayoutOrder = 1
	statusLabel.Size = UDim2.new(1, 0, 0, 22)
	statusLabel.BackgroundTransparency = 1
	statusLabel.Font = Enum.Font.RobotoMono
	statusLabel.TextSize = 15
	statusLabel.TextXAlignment = Enum.TextXAlignment.Left
	statusLabel.TextColor3 = Color3.fromRGB(235, 240, 228)
	statusLabel.Text = "Engine: OFF  |  Blades: OFF"
	statusLabel.Visible = false
	statusLabel.Parent = statusPanel

	coverageLabel = Instance.new("TextLabel")
	coverageLabel.Name = "Coverage"
	coverageLabel.LayoutOrder = 2
	coverageLabel.Size = UDim2.new(1, 0, 0, 20)
	coverageLabel.BackgroundTransparency = 1
	coverageLabel.Font = Enum.Font.RobotoMono
	coverageLabel.TextSize = 14
	coverageLabel.TextXAlignment = Enum.TextXAlignment.Left
	coverageLabel.TextColor3 = Color3.fromRGB(162, 212, 118)
	coverageLabel.Text = "Coverage: 0.0% / 95%"
	coverageLabel.Parent = statusPanel

	fuelLabel = Instance.new("TextLabel")
	fuelLabel.Name = "Fuel"
	fuelLabel.LayoutOrder = 3
	fuelLabel.Size = UDim2.new(1, 0, 0, 20)
	fuelLabel.BackgroundTransparency = 1
	fuelLabel.Font = Enum.Font.RobotoMono
	fuelLabel.TextSize = 14
	fuelLabel.TextXAlignment = Enum.TextXAlignment.Left
	fuelLabel.TextColor3 = Color3.fromRGB(220, 232, 206)
	fuelLabel.Text = "Fuel: 100%"
	fuelLabel.Visible = false
	fuelLabel.Parent = statusPanel

	hintLabel = Instance.new("TextLabel")
	hintLabel.Name = "Hint"
	hintLabel.LayoutOrder = 4
	hintLabel.Size = UDim2.new(1, 0, 0, 18)
	hintLabel.BackgroundTransparency = 1
	hintLabel.Font = Enum.Font.RobotoMono
	hintLabel.TextSize = 12
	hintLabel.TextXAlignment = Enum.TextXAlignment.Left
	hintLabel.TextColor3 = Color3.fromRGB(190, 198, 182)
	hintLabel.Text = "[V] Cam | [H] Scan"
	hintLabel.Parent = statusPanel

	-- Hold-to-start progress bar (bottom-center, hidden when idle)
	startBarBg = Instance.new("Frame")
	startBarBg.Name = "StartBar"
	startBarBg.Size = UDim2.fromOffset(220, 10)
	startBarBg.Position = UDim2.new(0.5, -110, 1, -130)
	startBarBg.BackgroundColor3 = Color3.fromRGB(30, 32, 28)
	startBarBg.BorderSizePixel = 0
	startBarBg.Visible = false
	startBarBg.Parent = screenGui

	local barCorner = Instance.new("UICorner")
	barCorner.CornerRadius = UDim.new(0, 4)
	barCorner.Parent = startBarBg

	startBarFill = Instance.new("Frame")
	startBarFill.Name = "Fill"
	startBarFill.Size = UDim2.fromScale(0, 1)
	startBarFill.BackgroundColor3 = Color3.fromRGB(145, 210, 96)
	startBarFill.BorderSizePixel = 0
	startBarFill.Parent = startBarBg

	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0, 4)
	fillCorner.Parent = startBarFill

	-- Transient warning label (top-center)
	alertLabel = Instance.new("TextLabel")
	alertLabel.Name = "Alert"
	alertLabel.Size = UDim2.fromOffset(480, 34)
	alertLabel.Position = UDim2.new(0.5, -240, 0, 24)
	alertLabel.BackgroundColor3 = Color3.fromRGB(45, 30, 18)
	alertLabel.BackgroundTransparency = 0.2
	alertLabel.BorderSizePixel = 0
	alertLabel.Font = Enum.Font.RobotoMono
	alertLabel.TextSize = 14
	alertLabel.TextColor3 = Color3.fromRGB(255, 210, 120)
	alertLabel.Text = ""
	alertLabel.Visible = false
	alertLabel.Parent = screenGui

	local alertCorner = Instance.new("UICorner")
	alertCorner.CornerRadius = UDim.new(0, 6)
	alertCorner.Parent = alertLabel

	-- Target coverage reached banner
	targetBanner = Instance.new("TextLabel")
	targetBanner.Name = "TargetBanner"
	targetBanner.Size = UDim2.fromOffset(420, 42)
	targetBanner.Position = UDim2.new(0.5, -210, 0, 66)
	targetBanner.BackgroundColor3 = Color3.fromRGB(26, 42, 24)
	targetBanner.BackgroundTransparency = 0.15
	targetBanner.BorderSizePixel = 0
	targetBanner.Font = Enum.Font.RobotoMono
	targetBanner.TextSize = 16
	targetBanner.TextColor3 = Color3.fromRGB(180, 240, 130)
	targetBanner.Text = "LAWN COMPLETE! Target coverage reached."
	targetBanner.Visible = false
	targetBanner.Parent = screenGui

	local bannerCorner = Instance.new("UICorner")
	bannerCorner.CornerRadius = UDim.new(0, 6)
	bannerCorner.Parent = targetBanner

	-- FTUE 30s onboarding hint banner (top-center, auto-dismisses once player begins cutting)
	ftueLabel = Instance.new("TextLabel")
	ftueLabel.Name = "FtueHint"
	ftueLabel.Size = UDim2.fromOffset(520, 34)
	ftueLabel.Position = UDim2.new(0.5, -260, 0, 22)
	ftueLabel.BackgroundColor3 = Color3.fromRGB(22, 26, 20)
	ftueLabel.BackgroundTransparency = 0.15
	ftueLabel.BorderSizePixel = 0
	ftueLabel.Font = Enum.Font.RobotoMono
	ftueLabel.TextSize = 14
	ftueLabel.TextColor3 = Color3.fromRGB(255, 228, 128)
	ftueLabel.Text = ""
	ftueLabel.Visible = false
	ftueLabel.Parent = screenGui

	local ftueCorner = Instance.new("UICorner")
	ftueCorner.CornerRadius = UDim.new(0, 6)
	ftueCorner.Parent = ftueLabel

	local ftueStroke = Instance.new("UIStroke")
	ftueStroke.Color = Color3.fromRGB(190, 165, 78)
	ftueStroke.Thickness = 1.2
	ftueStroke.Parent = ftueLabel

	RunService.RenderStepped:Connect(function()
		if not fuelLabel then
			return
		end
		if isFuelEmpty then
			local pulse = 0.5 + 0.5 * math.sin(os.clock() * 8)
			fuelLabel.TextColor3 = Color3.fromRGB(235, 65, 55):Lerp(Color3.fromRGB(255, 165, 145), pulse * 0.45)
		elseif isFuelLow then
			local pulse = 0.5 + 0.5 * math.sin(os.clock() * 5.5)
			fuelLabel.TextColor3 = Color3.fromRGB(240, 110, 70):Lerp(Color3.fromRGB(255, 210, 120), pulse)
		end
	end)

	refreshContextualHUD()
end

function HUD.setPreferredInput(pref: Enum.PreferredInput)
	currentPref = pref
	refreshContextualHUD()
end

function HUD.setDrivingState(driving: boolean)
	if isDriving == driving then
		return
	end
	isDriving = driving
	refreshContextualHUD()
end

function HUD.setStrimmerEquipped(equipped: boolean)
	if isStrimmerEquipped == equipped then
		return
	end
	isStrimmerEquipped = equipped
	refreshContextualHUD()
end

function HUD.setFuel(fuel: number, maxFuel: number)
	if not fuelLabel then
		return
	end
	local pct = math.clamp(math.round((fuel / math.max(1, maxFuel)) * 100), 0, 100)
	isFuelEmpty = (fuel <= 0.01)
	isFuelLow = (not isFuelEmpty) and (fuel <= Config.FUEL_LOW_THRESHOLD)

	if isFuelEmpty then
		fuelLabel.Text = "Fuel: 0% (HABIS)"
	else
		fuelLabel.Text = string.format("Fuel: %d%%", pct)
		if not isFuelLow then
			fuelLabel.TextColor3 = Color3.fromRGB(220, 232, 206)
		end
	end
end

function HUD.setMowerStatus(engineOn: boolean, bladesOn: boolean)
	if not statusLabel then
		return
	end
	local engText = if engineOn then "ON" else "OFF"
	local bldText = if bladesOn then "ON" else "OFF"
	statusLabel.Text = string.format("Engine: %s  |  Blades: %s", engText, bldText)
end

function HUD.setCoverage(coverage: number, targetCoverage: number, targetReached: boolean)
	if not coverageLabel then
		return
	end
	coverageLabel.Text = string.format("Coverage: %.1f%% / %.0f%%", coverage * 100, targetCoverage * 100)
	if targetBanner then
		targetBanner.Visible = targetReached
	end
end

function HUD.setStartProgress(alpha: number?)
	if not startBarBg or not startBarFill then
		return
	end
	if alpha == nil or alpha <= 0 then
		startBarBg.Visible = false
		startBarFill.Size = UDim2.fromScale(0, 1)
	else
		startBarBg.Visible = true
		startBarFill.Size = UDim2.fromScale(math.clamp(alpha, 0, 1), 1)
	end
end

function HUD.setCrosshairVisible(visible: boolean)
	if crosshair then
		crosshair.Visible = visible
	end
end

function HUD.setInteractPrompt(text: string?)
	if not promptLabel then
		return
	end
	if text and text ~= "" then
		promptLabel.Text = text
		promptLabel.Visible = true
	else
		promptLabel.Visible = false
	end
end

function HUD.setFtueHint(text: string?)
	if not ftueLabel then
		return
	end
	if text and text ~= "" then
		ftueLabel.Text = text
		ftueLabel.Visible = true
	else
		ftueLabel.Visible = false
	end
end

function HUD.showAlert(message: string, durationSec: number?)
	if not alertLabel then
		return
	end
	alertHideToken += 1
	local myToken = alertHideToken
	alertLabel.Text = message
	alertLabel.Visible = true
	task.delay(durationSec or 2.5, function()
		if alertHideToken == myToken and alertLabel then
			alertLabel.Visible = false
		end
	end)
end

return HUD
