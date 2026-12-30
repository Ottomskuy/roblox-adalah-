--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SettingsStore = require(Shared:WaitForChild("SettingsStore"))
local AudioController = require(script.Parent:WaitForChild("AudioController"))
local HUD = require(script.Parent:WaitForChild("HUD"))

local CoffeeController = {}

local player = Players.LocalPlayer
local badgeLabel: TextLabel
local shakeTime = 0

function CoffeeController.getShakeOffset(dt: number): Vector3
	if not SettingsStore.isScreenShakeEnabled() then
		return Vector3.zero
	end
	local stacks = (player:GetAttribute("CaffeineStacks") :: number?) or 0
	if stacks <= 0 then
		return Vector3.zero
	end
	shakeTime += dt
	local amp = stacks * Config.COFFEE_SHAKE_PER_STACK
	return Vector3.new(
		math.sin(shakeTime * 39.0) * amp,
		math.cos(shakeTime * 53.0) * amp * 0.85,
		0
	)
end

local function updateBadge()
	if not badgeLabel then
		return
	end
	local stacks = (player:GetAttribute("CaffeineStacks") :: number?) or 0
	if stacks <= 0 then
		badgeLabel.Visible = false
		return
	end
	local endsAt = (player:GetAttribute("CaffeineEndsAt") :: number?) or 0
	local rem = math.max(0, math.ceil(endsAt - workspace:GetServerTimeNow()))
	badgeLabel.Text = string.format("Kopi Saset x%d (%ds)", stacks, rem)
	badgeLabel.Visible = true
end

function CoffeeController.init(remotesFolder: Folder)
	local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

	local gui = Instance.new("ScreenGui")
	gui.Name = "OneMoreLawnCoffeeBadge"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 12
	gui.Parent = playerGui

	badgeLabel = Instance.new("TextLabel")
	badgeLabel.Name = "CaffeineBadge"
	badgeLabel.Size = UDim2.fromOffset(210, 32)
	badgeLabel.Position = UDim2.new(1, -230, 1, -52)
	badgeLabel.BackgroundColor3 = Color3.fromRGB(58, 36, 20)
	badgeLabel.BackgroundTransparency = 0.15
	badgeLabel.BorderSizePixel = 0
	badgeLabel.Font = Enum.Font.RobotoMono
	badgeLabel.TextSize = 13
	badgeLabel.TextColor3 = Color3.fromRGB(255, 224, 150)
	badgeLabel.Text = ""
	badgeLabel.Visible = false
	badgeLabel.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = badgeLabel

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(165, 112, 58)
	stroke.Thickness = 1.2
	stroke.Parent = badgeLabel

	local coffeeFxRemote = remotesFolder:WaitForChild(Config.REMOTE_COFFEE_FX) :: RemoteEvent
	coffeeFxRemote.OnClientEvent:Connect(function(kind: string, stacks: number)
		if kind == "Sip" then
			AudioController.playCoffeeSip()
			HUD.showAlert(string.format("Sruput Kopi Saset! (x%d Kecepatan+)", stacks), 2.0)
		elseif kind == "Spill" then
			HUD.showAlert("Aduh! Kopi tumpah gara-gara tabrakan!", 2.5)
		end
		updateBadge()
	end)

	local softBumpRemote = remotesFolder:WaitForChild(Config.REMOTE_SOFT_BUMP) :: RemoteEvent
	softBumpRemote.OnClientEvent:Connect(function()
		AudioController.playSoftBump()
	end)

	player:GetAttributeChangedSignal("CaffeineStacks"):Connect(updateBadge)
	player:GetAttributeChangedSignal("CaffeineEndsAt"):Connect(updateBadge)

	task.spawn(function()
		while true do
			task.wait(0.5)
			if ((player:GetAttribute("CaffeineStacks") :: number?) or 0) > 0 then
				updateBadge()
			end
		end
	end)

	updateBadge()
	print("[CoffeeController] Initialized (S13-3)")
end

return CoffeeController
