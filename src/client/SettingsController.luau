--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local AudioController = require(script.Parent:WaitForChild("AudioController"))
local InputManager = require(script.Parent:WaitForChild("InputManager"))
local SettingsUI = require(script.Parent:WaitForChild("SettingsUI"))

local SettingsController = {}

local CURSOR_BIND_NAME = "SettingsCursorUnlock"

local player = Players.LocalPlayer
local cursorBound = false

local function getScreenShake(): boolean
	local v = player:GetAttribute("Setting_ScreenShake")
	if typeof(v) == "boolean" then
		return v
	end
	return true
end

local function getStreamerMode(): boolean
	local v = player:GetAttribute("Setting_StreamerMode")
	if typeof(v) == "boolean" then
		return v
	end
	return false
end

local function getFOV(): number
	local v = player:GetAttribute("Setting_FOV")
	if typeof(v) == "number" then
		return math.clamp(math.round(v), Config.CAMERA_FOV_MIN, Config.CAMERA_FOV_MAX)
	end
	return Config.CAMERA_FOV_DEFAULT
end

local function isOpen(): boolean
	return player:GetAttribute("SettingsOpen") == true
end

local function syncUIAndEffects()
	local shake = getScreenShake()
	local streamer = getStreamerMode()
	local fov = getFOV()
	SettingsUI.syncState(shake, streamer, fov)
	AudioController.setStreamerMode(streamer)
end

local function setCursorUnlockBound(bind: boolean)
	if bind == cursorBound then
		return
	end
	cursorBound = bind
	if bind then
		RunService:BindToRenderStep(CURSOR_BIND_NAME, Enum.RenderPriority.Last.Value, function()
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
			UserInputService.MouseIconEnabled = true
		end)
	else
		RunService:UnbindFromRenderStep(CURSOR_BIND_NAME)
	end
end

local function setOpen(open: boolean)
	player:SetAttribute("SettingsOpen", open)
	SettingsUI.setOpen(open)
	setCursorUnlockBound(open)
	if open then
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
	end
end

function SettingsController.init()
	if player:GetAttribute("Setting_ScreenShake") == nil then
		player:SetAttribute("Setting_ScreenShake", true)
	end
	if player:GetAttribute("Setting_StreamerMode") == nil then
		player:SetAttribute("Setting_StreamerMode", false)
	end
	if player:GetAttribute("Setting_FOV") == nil then
		player:SetAttribute("Setting_FOV", Config.CAMERA_FOV_DEFAULT)
	end
	player:SetAttribute("SettingsOpen", false)

	SettingsUI.init({
		-- On PC KeyboardAndMouse, top-right button ONLY opens (closing is strictly via [M] key per S12-4).
		-- On Touch/Gamepad, top-right button also toggles close so players without a keyboard are never trapped.
		onTopButtonClick = function()
			local pref = InputManager.getPreferredInput()
			if pref == Enum.PreferredInput.Touch or pref == Enum.PreferredInput.Gamepad then
				setOpen(not isOpen())
			elseif not isOpen() then
				setOpen(true)
			end
		end,
		onTouchClose = function()
			local pref = InputManager.getPreferredInput()
			if pref == Enum.PreferredInput.Touch or pref == Enum.PreferredInput.Gamepad then
				setOpen(false)
			end
		end,
		onToggleScreenShake = function()
			player:SetAttribute("Setting_ScreenShake", not getScreenShake())
		end,
		onToggleStreamerMode = function()
			player:SetAttribute("Setting_StreamerMode", not getStreamerMode())
		end,
		onChangeFOV = function(newFov: number)
			local clamped = math.clamp(math.round(newFov), Config.CAMERA_FOV_MIN, Config.CAMERA_FOV_MAX)
			player:SetAttribute("Setting_FOV", clamped)
		end,
		onResetDefault = function()
			player:SetAttribute("Setting_ScreenShake", true)
			player:SetAttribute("Setting_StreamerMode", false)
			player:SetAttribute("Setting_FOV", Config.CAMERA_FOV_DEFAULT)
		end,
	})

	player:GetAttributeChangedSignal("Setting_ScreenShake"):Connect(syncUIAndEffects)
	player:GetAttributeChangedSignal("Setting_StreamerMode"):Connect(syncUIAndEffects)
	player:GetAttributeChangedSignal("Setting_FOV"):Connect(syncUIAndEffects)

	-- ToggleSettings routed via InputManager ([M] on PC, DPadDown on Gamepad)
	InputManager.onPressed("ToggleSettings", function()
		setOpen(not isOpen())
	end)

	SettingsUI.setPreferredInput(InputManager.getPreferredInput())
	InputManager.onPreferredInputChanged(function(pref: Enum.PreferredInput)
		SettingsUI.setPreferredInput(pref)
	end)

	syncUIAndEffects()
	setOpen(false)
	print("[SettingsController] Initialized (S12-4 / FR-09 + IAS)")
end

return SettingsController
