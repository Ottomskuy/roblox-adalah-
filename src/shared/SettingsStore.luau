--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local SettingsStore = {}

export type SettingsState = {
	screenShake: boolean,
	streamerMode: boolean,
	fov: number,
}

local state: SettingsState = {
	screenShake = true,
	streamerMode = false,
	fov = Config.CAMERA_FOV_DEFAULT,
}

local listeners: { (SettingsState) -> () } = {}

local function notify()
	local snapshot = SettingsStore.get()
	for i = 1, #listeners do
		task.spawn(listeners[i], snapshot)
	end
end

function SettingsStore.get(): SettingsState
	return {
		screenShake = state.screenShake,
		streamerMode = state.streamerMode,
		fov = state.fov,
	}
end

function SettingsStore.isScreenShakeEnabled(): boolean
	return state.screenShake
end

function SettingsStore.isStreamerModeEnabled(): boolean
	return state.streamerMode
end

function SettingsStore.getFov(): number
	return state.fov
end

function SettingsStore.setScreenShake(enabled: boolean)
	local val = enabled == true
	if state.screenShake ~= val then
		state.screenShake = val
		notify()
	end
end

function SettingsStore.setStreamerMode(enabled: boolean)
	local val = enabled == true
	if state.streamerMode ~= val then
		state.streamerMode = val
		notify()
	end
end

function SettingsStore.setFov(fov: number)
	local clamped = math.clamp(math.round(fov), Config.CAMERA_FOV_MIN, Config.CAMERA_FOV_MAX)
	if state.fov ~= clamped then
		state.fov = clamped
		notify()
	end
end

function SettingsStore.resetDefaults()
	state.screenShake = true
	state.streamerMode = false
	state.fov = Config.CAMERA_FOV_DEFAULT
	notify()
end

function SettingsStore.onChanged(cb: (SettingsState) -> ()): () -> ()
	table.insert(listeners, cb)
	return function()
		local idx = table.find(listeners, cb)
		if idx then
			table.remove(listeners, idx)
		end
	end
end

return SettingsStore
