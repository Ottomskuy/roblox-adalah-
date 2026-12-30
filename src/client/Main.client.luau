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

local AudioController = require(script.Parent:WaitForChild("AudioController"))
local CoffeeController = require(script.Parent:WaitForChild("CoffeeController"))
local HUD = require(script.Parent:WaitForChild("HUD"))
local GrassGridRenderer = require(script.Parent:WaitForChild("GrassGridRenderer"))
local LobbyUI = require(script.Parent:WaitForChild("LobbyUI"))
local MowerController = require(script.Parent:WaitForChild("MowerController"))
local ReceiptUI = require(script.Parent:WaitForChild("ReceiptUI"))
local SettingsUI = require(script.Parent:WaitForChild("SettingsUI"))
local StrimmerController = require(script.Parent:WaitForChild("StrimmerController"))
local FuelPromptController = require(script.Parent:WaitForChild("FuelPromptController"))

HUD.init()
SettingsUI.init()
LobbyUI.init(remotesFolder)
AudioController.init(remotesFolder)
CoffeeController.init(remotesFolder)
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

-- Fuel HUD sync is now handled per active mower inside MowerController

print("[One More Lawn] Client initialized (Sprint 1-1-2)")
