--!strict

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local InputManager = {}

export type ActionName =
	"ToggleCamera"
	| "ScanRemaining"
	| "ToggleSettings"
	| "IgnitionHold"
	| "ToggleBlades"
	| "ToggleRadio"
	| "UseStrimmer"

type ContextName = "GlobalContext" | "DrivingContext" | "OnFootContext"

type ActionSpec = {
	context: ContextName,
	keys: { Enum.KeyCode },
	useMouseLeft: boolean?,
}

local ACTION_SPECS: { [ActionName]: ActionSpec } = {
	ToggleCamera = { context = "GlobalContext", keys = { Enum.KeyCode.V, Enum.KeyCode.ButtonY } },
	ScanRemaining = { context = "GlobalContext", keys = { Enum.KeyCode.H, Enum.KeyCode.DPadUp } },
	ToggleSettings = { context = "GlobalContext", keys = { Enum.KeyCode.M, Enum.KeyCode.DPadDown } },
	IgnitionHold = { context = "DrivingContext", keys = { Enum.KeyCode.E, Enum.KeyCode.ButtonX } },
	ToggleBlades = { context = "DrivingContext", keys = { Enum.KeyCode.F, Enum.KeyCode.ButtonR1 } },
	ToggleRadio = { context = "DrivingContext", keys = { Enum.KeyCode.R, Enum.KeyCode.DPadRight } },
	UseStrimmer = { context = "OnFootContext", keys = { Enum.KeyCode.ButtonR2 }, useMouseLeft = true },
}

local pressedCallbacks: { [ActionName]: { () -> () } } = {}
local releasedCallbacks: { [ActionName]: { () -> () } } = {}
local prefCallbacks: { (Enum.PreferredInput) -> () } = {}
local contextCallbacks: { (boolean, boolean) -> () } = {}

local contextEnabled: { [ContextName]: boolean } = {
	GlobalContext = true,
	DrivingContext = false,
	OnFootContext = true,
}

local iasContexts: { [ContextName]: InputContext } = {}
local iasActions: { [ActionName]: InputAction } = {}
local usingNativeIAS = false
local initialized = false
local isDriving = false
local strimmerEquipped = false
local activeMouseLeftFallback = false

local function fireList(map: { [ActionName]: { () -> () } }, actionName: ActionName)
	local list = map[actionName]
	if not list then
		return
	end
	for i = 1, #list do
		task.spawn(list[i])
	end
end

local function notifyContextListeners()
	for i = 1, #contextCallbacks do
		task.spawn(contextCallbacks[i], isDriving, strimmerEquipped)
	end
end

local function applyContextEnabled(name: ContextName, enabled: boolean)
	contextEnabled[name] = enabled
	local ctx = iasContexts[name]
	if ctx then
		ctx.Enabled = enabled
	end
end

local function trySetupNativeIAS(): boolean
	local ok, err = pcall(function()
		local player = Players.LocalPlayer
		local existingFolder = player:FindFirstChild("OneMoreLawnInputs")
		if existingFolder then
			existingFolder:Destroy()
		end

		local root = Instance.new("Folder")
		root.Name = "OneMoreLawnInputs"
		root.Parent = player

		local contextNames: { ContextName } = { "GlobalContext", "DrivingContext", "OnFootContext" }
		for _, ctxName in ipairs(contextNames) do
			local ctx = Instance.new("InputContext")
			ctx.Name = ctxName
			ctx.Enabled = contextEnabled[ctxName]
			ctx.Parent = root
			iasContexts[ctxName] = ctx
		end

		for actionName, spec in pairs(ACTION_SPECS) do
			local act = Instance.new("InputAction")
			act.Name = actionName
			act.Type = Enum.InputActionType.Bool
			act.Parent = iasContexts[spec.context]
			iasActions[actionName] = act

			for _, keyCode in ipairs(spec.keys) do
				local binding = Instance.new("InputBinding")
				binding.Name = keyCode.Name
				binding.KeyCode = keyCode
				binding.Parent = act
			end

			if spec.useMouseLeft then
				local okMouse = pcall(function()
					local mouseKey = (Enum.KeyCode :: any).MouseLeftButton
					if mouseKey then
						local binding = Instance.new("InputBinding")
						binding.Name = "MouseLeftButton"
						binding.KeyCode = mouseKey
						binding.Parent = act
					else
						error("MouseLeftButton unavailable")
					end
				end)
				if not okMouse then
					activeMouseLeftFallback = true
				end
			end

			act.Pressed:Connect(function()
				fireList(pressedCallbacks, actionName)
			end)
			act.Released:Connect(function()
				fireList(releasedCallbacks, actionName)
			end)
		end
	end)

	if not ok then
		warn("[InputManager] Native Input Action System unavailable, falling back to UserInputService:", err)
		table.clear(iasContexts)
		table.clear(iasActions)
		return false
	end

	return true
end

local function setupFallbackUIS()
	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if gameProcessed then
			return
		end
		for actionName, spec in pairs(ACTION_SPECS) do
			if not contextEnabled[spec.context] then
				continue
			end
			if spec.useMouseLeft and input.UserInputType == Enum.UserInputType.MouseButton1 then
				fireList(pressedCallbacks, actionName)
				continue
			end
			for _, keyCode in ipairs(spec.keys) do
				if input.KeyCode == keyCode then
					fireList(pressedCallbacks, actionName)
					break
				end
			end
		end
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject)
		for actionName, spec in pairs(ACTION_SPECS) do
			if spec.useMouseLeft and input.UserInputType == Enum.UserInputType.MouseButton1 then
				fireList(releasedCallbacks, actionName)
				continue
			end
			for _, keyCode in ipairs(spec.keys) do
				if input.KeyCode == keyCode then
					fireList(releasedCallbacks, actionName)
					break
				end
			end
		end
	end)
end

function InputManager.getPreferredInput(): Enum.PreferredInput
	return UserInputService.PreferredInput
end

function InputManager.onPreferredInputChanged(cb: (Enum.PreferredInput) -> ()): () -> ()
	table.insert(prefCallbacks, cb)
	return function()
		local idx = table.find(prefCallbacks, cb)
		if idx then
			table.remove(prefCallbacks, idx)
		end
	end
end

function InputManager.onPressed(actionName: ActionName, cb: () -> ()): () -> ()
	local list = pressedCallbacks[actionName]
	if not list then
		list = {}
		pressedCallbacks[actionName] = list
	end
	table.insert(list, cb)
	return function()
		local idx = table.find(list, cb)
		if idx then
			table.remove(list, idx)
		end
	end
end

function InputManager.onReleased(actionName: ActionName, cb: () -> ()): () -> ()
	local list = releasedCallbacks[actionName]
	if not list then
		list = {}
		releasedCallbacks[actionName] = list
	end
	table.insert(list, cb)
	return function()
		local idx = table.find(list, cb)
		if idx then
			table.remove(list, idx)
		end
	end
end

function InputManager.bindUIButton(actionName: ActionName, button: GuiButton)
	local spec = ACTION_SPECS[actionName]
	if not spec then
		return
	end

	if usingNativeIAS and iasActions[actionName] then
		local ok = pcall(function()
			local binding = Instance.new("InputBinding")
			binding.Name = "UI_" .. button.Name
			binding.UIButton = button
			binding.Parent = iasActions[actionName]
		end)
		if ok then
			return
		end
	end

	-- Fallback direct GuiButton press/release binding
	local isDown = false
	button.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType ~= Enum.UserInputType.Touch and input.UserInputType ~= Enum.UserInputType.MouseButton1 then
			return
		end
		if not contextEnabled[spec.context] then
			return
		end
		isDown = true
		fireList(pressedCallbacks, actionName)
	end)
	button.InputEnded:Connect(function(input: InputObject)
		if not isDown then
			return
		end
		if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
			isDown = false
			fireList(releasedCallbacks, actionName)
		end
	end)
end

function InputManager.setDriving(driving: boolean)
	if isDriving == driving then
		return
	end
	isDriving = driving
	applyContextEnabled("DrivingContext", driving)
	applyContextEnabled("OnFootContext", not driving)
	notifyContextListeners()
end

function InputManager.setStrimmerEquipped(equipped: boolean)
	if strimmerEquipped == equipped then
		return
	end
	strimmerEquipped = equipped
	notifyContextListeners()
end

function InputManager.getState(): (boolean, boolean)
	return isDriving, strimmerEquipped
end

function InputManager.onContextChanged(cb: (boolean, boolean) -> ()): () -> ()
	table.insert(contextCallbacks, cb)
	return function()
		local idx = table.find(contextCallbacks, cb)
		if idx then
			table.remove(contextCallbacks, idx)
		end
	end
end

function InputManager.isUsingNativeIAS(): boolean
	return usingNativeIAS
end

function InputManager.init()
	if initialized then
		return
	end
	initialized = true

	usingNativeIAS = trySetupNativeIAS()
	if not usingNativeIAS then
		setupFallbackUIS()
	elseif activeMouseLeftFallback then
		-- Hybrid fallback ONLY for left-click if MouseLeftButton KeyCode was unavailable
		UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
			if gameProcessed or not contextEnabled.OnFootContext then
				return
			end
			if input.UserInputType == Enum.UserInputType.MouseButton1 then
				fireList(pressedCallbacks, "UseStrimmer")
			end
		end)
		UserInputService.InputEnded:Connect(function(input: InputObject)
			if input.UserInputType == Enum.UserInputType.MouseButton1 then
				fireList(releasedCallbacks, "UseStrimmer")
			end
		end)
	end

	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
		local pref = UserInputService.PreferredInput
		for i = 1, #prefCallbacks do
			task.spawn(prefCallbacks[i], pref)
		end
	end)

	print(string.format(
		"[InputManager] Initialized (IAS=%s, PreferredInput=%s)",
		tostring(usingNativeIAS),
		tostring(UserInputService.PreferredInput)
	))
end

return InputManager
