--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local remotesFolder = ReplicatedStorage:WaitForChild(Config.REMOTES_FOLDER) :: Folder

-- Use Classic camera mode so player can switch between First-Person and Third-Person ([V] or scroll),
-- starting at First-Person distance by default.
local localPlayer = Players.LocalPlayer
localPlayer.CameraMode = Enum.CameraMode.Classic
localPlayer.CameraMinZoomDistance = 0.5
localPlayer.CameraMaxZoomDistance = 0.5
task.defer(function()
	localPlayer.CameraMaxZoomDistance = 24
end)

local camera = workspace.CurrentCamera
if camera then
	camera.FieldOfView = math.clamp(Config.CAMERA_FOV_DEFAULT, Config.CAMERA_FOV_MIN, Config.CAMERA_FOV_MAX)
end

local InputManager = require(script.Parent:WaitForChild("InputManager"))
local AudioController = require(script.Parent:WaitForChild("AudioController"))
local HUD = require(script.Parent:WaitForChild("HUD"))
local GrassGridRenderer = require(script.Parent:WaitForChild("GrassGridRenderer"))
local MowerController = require(script.Parent:WaitForChild("MowerController"))
local ReceiptUI = require(script.Parent:WaitForChild("ReceiptUI"))
local StrimmerController = require(script.Parent:WaitForChild("StrimmerController"))
local FuelPromptController = require(script.Parent:WaitForChild("FuelPromptController"))
local SettingsController = require(script.Parent:WaitForChild("SettingsController"))
local MobileControlsUI = require(script.Parent:WaitForChild("MobileControlsUI"))

-- Initialize InputManager FIRST so all controllers and UIs bind cleanly to IAS + PreferredInput
InputManager.init()

HUD.init()
HUD.setPreferredInput(InputManager.getPreferredInput())
InputManager.onPreferredInputChanged(HUD.setPreferredInput)

AudioController.init(remotesFolder)
SettingsController.init()
GrassGridRenderer.init(remotesFolder)
ReceiptUI.init(
	remotesFolder,
	function(snapshot)
		GrassGridRenderer.applyFullSnapshot(snapshot)
	end,
	function()
		AudioController.playGnomeBreak()
	end,
	function()
		AudioController.playReceiptPrint()
	end
)
MowerController.init(remotesFolder)
StrimmerController.init(remotesFolder)
FuelPromptController.init()
MobileControlsUI.init()

print("[One More Lawn] Client initialized (Sprint 1-2: Multi-Mower + IAS + Mobile)")
