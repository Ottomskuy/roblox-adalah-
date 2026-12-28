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
local HUD = require(script.Parent:WaitForChild("HUD"))
local GrassGridRenderer = require(script.Parent:WaitForChild("GrassGridRenderer"))
local MowerController = require(script.Parent:WaitForChild("MowerController"))
local ReceiptUI = require(script.Parent:WaitForChild("ReceiptUI"))
local StrimmerController = require(script.Parent:WaitForChild("StrimmerController"))
local FuelPromptController = require(script.Parent:WaitForChild("FuelPromptController"))

HUD.init()
AudioController.init(remotesFolder)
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

local mower = workspace:WaitForChild(Config.MOWER_NAME) :: Model
local function syncFuelHUD()
	local fuel = (mower:GetAttribute("Fuel") :: number?) or Config.FUEL_MAX
	HUD.setFuel(fuel, Config.FUEL_MAX)
end
mower:GetAttributeChangedSignal("Fuel"):Connect(syncFuelHUD)
syncFuelHUD()

print("[One More Lawn] Client initialized (Sprint 1-1-2)")
