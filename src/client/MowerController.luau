--!strict

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local AudioController = require(script.Parent:WaitForChild("AudioController"))
local HUD = require(script.Parent:WaitForChild("HUD"))
local InputManager = require(script.Parent:WaitForChild("InputManager"))
local ReceiptUI = require(script.Parent:WaitForChild("ReceiptUI"))

local MowerController = {}

local CAMERA_BIND_NAME = "MowerCamera"
local DEFAULT_MAX_ZOOM = 24
local THIRD_PERSON_ZOOM = 12

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

-- Active mower binding (nil when on foot or seated on non-mower)
local activeMower: Model? = nil
local chassis: BasePart? = nil
local driveSeat: VehicleSeat? = nil
local hingeRL: HingeConstraint? = nil
local hingeRR: HingeConstraint? = nil
local steerFL: HingeConstraint? = nil
local steerFR: HingeConstraint? = nil
local firstPersonCamRef: BasePart? = nil
local ignitionKey: BasePart? = nil
local bladeLever: BasePart? = nil
local radioBox: BasePart? = nil
local fuelCap: BasePart? = nil
local dashboardRayParams: RaycastParams

local mowerConnections: { RBXScriptConnection } = {}
local charConnections: { RBXScriptConnection } = {}

local actionRemote: RemoteEvent
local alertRemote: RemoteEvent

local isSeated = false
local isFirstPerson = true
local cameraBound = false
local holdingStart = false
local holdElapsed = 0
local holdTriggered = false
local currentAngularVel = 0
local ftueCompleted = false

-- POV camera state
local lookYawDeg = 0
local lookPitchDeg = 0
local apexYawDeg = 0
local vibAmpCurrent = 0
local vibTime = 0

local function findTaggedMowerAncestor(inst: Instance?): Model?
	if not inst or not inst:IsDescendantOf(workspace) then
		return nil
	end
	local cur: Instance? = inst
	while cur and cur ~= workspace do
		if cur:IsA("Model") and CollectionService:HasTag(cur, Config.MOWER_TAG) and cur:IsDescendantOf(workspace) then
			return cur
		end
		cur = cur.Parent
	end
	return nil
end

local function moveTowards(current: number, target: number, maxDelta: number): number
	if math.abs(target - current) <= maxDelta then
		return target
	end
	return current + math.sign(target - current) * maxDelta
end

local function resetDriveConstraints()
	currentAngularVel = 0
	if hingeRL then
		hingeRL.AngularVelocity = 0
	end
	if hingeRR then
		hingeRR.AngularVelocity = 0
	end
	if steerFL then
		steerFL.TargetAngle = 0
	end
	if steerFR then
		steerFR.TargetAngle = 0
	end
end

local function disconnectList(list: { RBXScriptConnection })
	for i = 1, #list do
		list[i]:Disconnect()
	end
	table.clear(list)
end

local function updateHUDStatus()
	if activeMower then
		local engineOn = activeMower:GetAttribute("EngineOn") == true
		local bladesOn = activeMower:GetAttribute("BladeEngaged") == true
		local fuel = (activeMower:GetAttribute("Fuel") :: number?) or Config.FUEL_MAX
		HUD.setMowerStatus(engineOn, bladesOn)
		HUD.setFuel(fuel, Config.FUEL_MAX)
	else
		HUD.setMowerStatus(false, false)
	end
end

local function updateFtueHint()
	if ftueCompleted then
		HUD.setFtueHint(nil)
		return
	end
	if not isSeated or not activeMower then
		HUD.setFtueHint("Langkah 1: Dekati Mower dan duduk di kursi pengemudi")
		return
	end
	local engineOn = activeMower:GetAttribute("EngineOn") == true
	local bladesOn = activeMower:GetAttribute("BladeEngaged") == true
	if engineOn and bladesOn then
		ftueCompleted = true
		HUD.setFtueHint(nil)
	elseif not engineOn then
		HUD.setFtueHint("Langkah 2: Tahan [E] selama 1.5 detik untuk menyalakan mesin")
	else
		HUD.setFtueHint("Langkah 3: Tekan [F] untuk menyalakan pisau dan mulai memotong!")
	end
end

local function setCharacterHidden(hidden: boolean)
	local char = player.Character
	if not char then
		return
	end
	for _, desc in ipairs(char:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.LocalTransparencyModifier = if hidden then 1 else 0
		elseif desc:IsA("Decal") or desc:IsA("Texture") then
			if hidden then
				if desc:GetAttribute("OrigTransparency") == nil then
					desc:SetAttribute("OrigTransparency", desc.Transparency)
				end
				desc.Transparency = 1
			else
				local orig = desc:GetAttribute("OrigTransparency") :: number?
				if orig ~= nil then
					desc.Transparency = orig
				end
			end
		end
	end
end

local function snapClassicZoom(targetDist: number)
	player.CameraMinZoomDistance = targetDist
	player.CameraMaxZoomDistance = targetDist
	task.defer(function()
		player.CameraMinZoomDistance = 0.5
		player.CameraMaxZoomDistance = DEFAULT_MAX_ZOOM
	end)
end

local function updateDashboardRaycast()
	if not activeMower then
		HUD.setInteractPrompt(nil)
		return
	end

	local origin = camera.CFrame.Position
	local direction = camera.CFrame.LookVector * Config.DASHBOARD_RAYCAST_DISTANCE
	local result = workspace:Raycast(origin, direction, dashboardRayParams)

	if not result then
		HUD.setInteractPrompt(nil)
		return
	end

	local hit = result.Instance
	if ignitionKey and (hit == ignitionKey or hit:IsDescendantOf(ignitionKey)) then
		HUD.setInteractPrompt("[Hold E] Nyalakan/Matikan Mesin")
	elseif bladeLever and (hit == bladeLever or hit:IsDescendantOf(bladeLever)) then
		HUD.setInteractPrompt("[F] Pisau ON/OFF")
	elseif radioBox and (hit == radioBox or hit:IsDescendantOf(radioBox)) then
		HUD.setInteractPrompt("[R] Radio ON/OFF")
	elseif fuelCap and (hit == fuelCap or hit:IsDescendantOf(fuelCap)) then
		HUD.setInteractPrompt("[FuelCap] Tangki Bensin")
	else
		HUD.setInteractPrompt(nil)
	end
end

local function getTargetFOV(): number
	local v = player:GetAttribute("Setting_FOV")
	local fov = if typeof(v) == "number" then v else Config.CAMERA_FOV_DEFAULT
	return math.clamp(fov, Config.CAMERA_FOV_MIN, Config.CAMERA_FOV_MAX)
end

local function isScreenShakeEnabled(): boolean
	return player:GetAttribute("Setting_ScreenShake") ~= false
end

local function isSettingsOpen(): boolean
	return player:GetAttribute("SettingsOpen") == true
end

local function isTouchMode(): boolean
	return InputManager.getPreferredInput() == Enum.PreferredInput.Touch
end

local function updateMowerCamera(dt: number)
	if not isSeated or not isFirstPerson or not activeMower or not firstPersonCamRef or not driveSeat then
		return
	end

	camera.FieldOfView = getTargetFOV()
	local menuOpen = ReceiptUI.isOpen() or isSettingsOpen()
	if menuOpen or isTouchMode() then
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
	else
		UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
		UserInputService.MouseIconEnabled = false
	end

	-- 1. Horizon Lock (~80%)
	local refCF = firstPersonCamRef.CFrame
	local rx, ry, rz = refCF:ToEulerAnglesYXZ()
	local tiltScale = 1 - Config.HORIZON_LOCK_FACTOR
	local baseCF = CFrame.new(refCF.Position) * CFrame.fromEulerAnglesYXZ(rx * tiltScale, ry, rz * tiltScale)

	-- 2. Look-to-Apex
	local engineOn = activeMower:GetAttribute("EngineOn") == true
	local steerInput = if engineOn then driveSeat.SteerFloat else 0
	local targetApex = -steerInput * Config.LOOK_TO_APEX_MAX_DEG
	local smoothAlpha = 1 - math.exp(-Config.LOOK_TO_APEX_SMOOTH * dt)
	apexYawDeg += (targetApex - apexYawDeg) * smoothAlpha

	-- 3. Engine vibration (respects Config flag + player Setting_ScreenShake)
	local vibOffset = Vector3.zero
	if Config.ENABLE_ENGINE_VIBRATION and isScreenShakeEnabled() then
		local isCutting = activeMower:GetAttribute("IsCutting") == true
		local targetAmp = 0
		if engineOn then
			targetAmp = if isCutting then Config.ENGINE_VIBRATION_CUTTING else Config.ENGINE_VIBRATION_IDLE
		end
		vibAmpCurrent += (targetAmp - vibAmpCurrent) * math.min(1, dt * 10)
		if vibAmpCurrent > 0.0005 then
			vibTime += dt
			vibOffset = Vector3.new(
				math.sin(vibTime * 47.0) * vibAmpCurrent * 0.65,
				math.cos(vibTime * 61.0) * vibAmpCurrent,
				0
			)
		end
	else
		vibAmpCurrent = 0
	end

	-- 4. Compose final POV CFrame
	local yawRad = math.rad(lookYawDeg + apexYawDeg)
	local pitchRad = math.rad(lookPitchDeg)
	camera.CFrame = baseCF
		* CFrame.Angles(0, yawRad, 0)
		* CFrame.Angles(pitchRad, 0, 0)
		* CFrame.new(vibOffset)

	setCharacterHidden(true)
	if menuOpen then
		HUD.setInteractPrompt(nil)
	else
		updateDashboardRaycast()
	end
end

local function unbindMowerCamera()
	if cameraBound then
		cameraBound = false
		RunService:UnbindFromRenderStep(CAMERA_BIND_NAME)
	end
end

local function applyCameraState()
	local char = player.Character
	local humanoid = if char then char:FindFirstChildOfClass("Humanoid") else nil

	if isSeated and isFirstPerson and activeMower and firstPersonCamRef then
		lookYawDeg = 0
		lookPitchDeg = 0
		apexYawDeg = 0
		vibAmpCurrent = 0
		camera.CameraType = Enum.CameraType.Scriptable
		camera.FieldOfView = getTargetFOV()
		if isSettingsOpen() or ReceiptUI.isOpen() or isTouchMode() then
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
			UserInputService.MouseIconEnabled = true
		else
			UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
			UserInputService.MouseIconEnabled = false
		end
		HUD.setCrosshairVisible(true)
		setCharacterHidden(true)
		if not cameraBound then
			cameraBound = true
			RunService:BindToRenderStep(CAMERA_BIND_NAME, Enum.RenderPriority.Camera.Value + 1, updateMowerCamera)
		end
		return
	end

	unbindMowerCamera()
	setCharacterHidden(false)
	HUD.setInteractPrompt(nil)
	camera.CameraType = Enum.CameraType.Custom
	if humanoid then
		camera.CameraSubject = humanoid
	end
	player.CameraMode = Enum.CameraMode.Classic
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	UserInputService.MouseIconEnabled = true

	if isSeated then
		camera.FieldOfView = Config.CAMERA_FOV_THIRD_PERSON
		HUD.setCrosshairVisible(false)
		snapClassicZoom(THIRD_PERSON_ZOOM)
	else
		if isFirstPerson then
			camera.FieldOfView = getTargetFOV()
			HUD.setCrosshairVisible(true)
			snapClassicZoom(0.5)
		else
			camera.FieldOfView = Config.CAMERA_FOV_THIRD_PERSON
			HUD.setCrosshairVisible(false)
			snapClassicZoom(THIRD_PERSON_ZOOM)
		end
	end
end

local function unbindActiveMower()
	resetDriveConstraints()
	disconnectList(mowerConnections)
	AudioController.stopStarterCrank(activeMower)
	AudioController.setActiveMower(nil)
	InputManager.setDriving(false)
	HUD.setDrivingState(false)

	activeMower = nil
	chassis = nil
	driveSeat = nil
	hingeRL = nil
	hingeRR = nil
	steerFL = nil
	steerFR = nil
	firstPersonCamRef = nil
	ignitionKey = nil
	bladeLever = nil
	radioBox = nil
	fuelCap = nil
	dashboardRayParams.FilterDescendantsInstances = {}
	isSeated = false
	holdingStart = false
	holdElapsed = 0
	holdTriggered = false
	HUD.setStartProgress(nil)
end

local function bindActiveMower(model: Model, seat: VehicleSeat)
	unbindActiveMower()

	local ch = model:FindFirstChild("Chassis") :: BasePart?
	if not ch then
		return
	end
	local rl = ch:FindFirstChild("Hinge_Wheel_RL") :: HingeConstraint?
	local rr = ch:FindFirstChild("Hinge_Wheel_RR") :: HingeConstraint?
	local sfl = ch:FindFirstChild("Steer_FL") :: HingeConstraint?
	local sfr = ch:FindFirstChild("Steer_FR") :: HingeConstraint?
	if not rl or not rr or not sfl or not sfr then
		warn("[MowerController] Mower missing HingeConstraints:", model:GetFullName())
		return
	end

	activeMower = model
	chassis = ch
	driveSeat = seat
	hingeRL = rl
	hingeRR = rr
	steerFL = sfl
	steerFR = sfr
	firstPersonCamRef = model:FindFirstChild("FirstPersonCamRef") :: BasePart?

	ignitionKey = model:FindFirstChild("IgnitionKey") :: BasePart?
	bladeLever = model:FindFirstChild("BladeLever") :: BasePart?
	radioBox = model:FindFirstChild("RadioBox") :: BasePart?
	fuelCap = model:FindFirstChild("FuelCap") :: BasePart?

	local targets: { Instance } = {}
	if ignitionKey then table.insert(targets, ignitionKey) end
	if bladeLever then table.insert(targets, bladeLever) end
	if radioBox then table.insert(targets, radioBox) end
	if fuelCap then table.insert(targets, fuelCap) end
	dashboardRayParams.FilterDescendantsInstances = targets

	AudioController.setActiveMower(model)
	isSeated = true
	isFirstPerson = true
	InputManager.setDriving(true)
	HUD.setDrivingState(true)

	table.insert(mowerConnections, model:GetAttributeChangedSignal("EngineOn"):Connect(function()
		updateHUDStatus()
		updateFtueHint()
	end))
	table.insert(mowerConnections, model:GetAttributeChangedSignal("BladeEngaged"):Connect(function()
		updateHUDStatus()
		updateFtueHint()
	end))
	table.insert(mowerConnections, model:GetAttributeChangedSignal("Fuel"):Connect(function()
		updateHUDStatus()
	end))
	table.insert(mowerConnections, model.Destroying:Connect(function()
		if activeMower == model then
			unbindActiveMower()
			applyCameraState()
			updateHUDStatus()
			updateFtueHint()
		end
	end))

	updateHUDStatus()
	applyCameraState()
	updateFtueHint()
end

local function refreshSeatBinding()
	local char = player.Character
	local humanoid = if char then char:FindFirstChildOfClass("Humanoid") else nil
	local seatPart = if humanoid then humanoid.SeatPart else nil

	if seatPart and seatPart:IsA("VehicleSeat") and seatPart.Name == "DriveSeat" then
		local mowerModel = findTaggedMowerAncestor(seatPart)
		if mowerModel then
			if activeMower ~= mowerModel then
				bindActiveMower(mowerModel, seatPart)
			end
			return
		end
	end

	if isSeated or activeMower ~= nil then
		unbindActiveMower()
		applyCameraState()
		updateHUDStatus()
		updateFtueHint()
	end
end

local function bindCharacter(char: Model)
	disconnectList(charConnections)
	local humanoid = char:WaitForChild("Humanoid") :: Humanoid
	table.insert(charConnections, humanoid:GetPropertyChangedSignal("SeatPart"):Connect(refreshSeatBinding))
	table.insert(charConnections, humanoid.Seated:Connect(function()
		refreshSeatBinding()
	end))
	refreshSeatBinding()
end

function MowerController.init(remotesFolder: Folder)
	dashboardRayParams = RaycastParams.new()
	dashboardRayParams.FilterType = Enum.RaycastFilterType.Include
	dashboardRayParams.FilterDescendantsInstances = {}

	actionRemote = remotesFolder:WaitForChild(Config.REMOTE_MOWER_ACTION) :: RemoteEvent
	alertRemote = remotesFolder:WaitForChild(Config.REMOTE_MOWER_ALERT) :: RemoteEvent

	alertRemote.OnClientEvent:Connect(function(msg: string)
		HUD.showAlert(msg, 2.5)
	end)

	CollectionService:GetInstanceRemovedSignal(Config.MOWER_TAG):Connect(function(inst: Instance)
		if inst == activeMower then
			unbindActiveMower()
			applyCameraState()
			updateHUDStatus()
			updateFtueHint()
		end
	end)

	if player.Character then
		bindCharacter(player.Character)
	end
	player.CharacterAdded:Connect(bindCharacter)

	player:GetAttributeChangedSignal("Setting_FOV"):Connect(function()
		if isFirstPerson then
			camera.FieldOfView = getTargetFOV()
		end
	end)

	-- Clamped Free-Look while seated in First-Person:
	-- Mouse movement on PC; smooth touch-drag on free screen area for Touch devices.
	UserInputService.InputChanged:Connect(function(input: InputObject, gameProcessed: boolean)
		if gameProcessed or not isSeated or not isFirstPerson or isSettingsOpen() or ReceiptUI.isOpen() then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseMovement then
			lookYawDeg = math.clamp(
				lookYawDeg - input.Delta.X * Config.CAMERA_MOUSE_SENSITIVITY,
				-Config.CAMERA_YAW_LIMIT,
				Config.CAMERA_YAW_LIMIT
			)
			lookPitchDeg = math.clamp(
				lookPitchDeg - input.Delta.Y * Config.CAMERA_MOUSE_SENSITIVITY,
				Config.CAMERA_PITCH_MIN,
				Config.CAMERA_PITCH_MAX
			)
		elseif input.UserInputType == Enum.UserInputType.Touch then
			local touchSens = Config.CAMERA_MOUSE_SENSITIVITY * 1.35
			lookYawDeg = math.clamp(
				lookYawDeg - input.Delta.X * touchSens,
				-Config.CAMERA_YAW_LIMIT,
				Config.CAMERA_YAW_LIMIT
			)
			lookPitchDeg = math.clamp(
				lookPitchDeg - input.Delta.Y * touchSens,
				Config.CAMERA_PITCH_MIN,
				Config.CAMERA_PITCH_MAX
			)
		end
	end)

	-- All discrete & hold actions routed through centralized InputManager (PC / Gamepad / Mobile)
	InputManager.onPressed("ToggleCamera", function()
		if isSettingsOpen() then
			return
		end
		isFirstPerson = not isFirstPerson
		applyCameraState()
	end)

	InputManager.onPressed("IgnitionHold", function()
		if not isSeated or not activeMower or isSettingsOpen() then
			return
		end
		holdingStart = true
		holdElapsed = 0
		holdTriggered = false
		AudioController.playStarterCrank(activeMower)
	end)

	InputManager.onReleased("IgnitionHold", function()
		holdingStart = false
		holdElapsed = 0
		holdTriggered = false
		HUD.setStartProgress(nil)
		AudioController.stopStarterCrank(activeMower)
	end)

	InputManager.onPressed("ToggleBlades", function()
		if not isSeated or not activeMower or isSettingsOpen() then
			return
		end
		actionRemote:FireServer("ToggleBlades")
	end)

	InputManager.onPressed("ToggleRadio", function()
		if not isSeated or not activeMower or isSettingsOpen() then
			return
		end
		actionRemote:FireServer("ToggleRadio")
	end)

	-- Hold-to-start timer & HingeConstraint physics driving with rear-wheel differential
	RunService.Heartbeat:Connect(function(dt: number)
		if not isSeated or not activeMower or not driveSeat or not hingeRL or not hingeRR or not steerFL or not steerFR then
			return
		end

		if holdingStart and not holdTriggered then
			holdElapsed += dt
			HUD.setStartProgress(holdElapsed / Config.START_HOLD_DURATION)
			if holdElapsed >= Config.START_HOLD_DURATION then
				holdTriggered = true
				HUD.setStartProgress(nil)
				actionRemote:FireServer("ToggleEngine")
			end
		end

		local engineOn = activeMower:GetAttribute("EngineOn") == true
		if not engineOn then
			currentAngularVel = 0
			steerFL.TargetAngle = 0
			steerFR.TargetAngle = 0
			hingeRL.AngularVelocity = 0
			hingeRR.AngularVelocity = 0
			return
		end

		local throttle = driveSeat.ThrottleFloat
		local steer = driveSeat.SteerFloat

		local targetAngularVel = -throttle * Config.MAX_WHEEL_ANGULAR_VELOCITY
		local isAccelerating = math.abs(targetAngularVel) > math.abs(currentAngularVel)
			and (currentAngularVel == 0 or math.sign(targetAngularVel) == math.sign(currentAngularVel))
		local rate = if isAccelerating then Config.WHEEL_ACCEL else Config.WHEEL_DECEL
		currentAngularVel = moveTowards(currentAngularVel, targetAngularVel, rate * dt)

		local targetSteerAngle = -steer * Config.MAX_STEER_ANGLE
		steerFL.TargetAngle = targetSteerAngle
		steerFR.TargetAngle = targetSteerAngle

		-- Rear-wheel differential (Physics Note 4A)
		local k = math.tan(math.rad(targetSteerAngle)) * 0.5
		hingeRL.AngularVelocity = currentAngularVel * (1 - k)
		hingeRR.AngularVelocity = currentAngularVel * (1 + k)
	end)

	applyCameraState()
	updateHUDStatus()
	updateFtueHint()
	print("[MowerController] Initialized multi-mower controller (S12-1)")
end

return MowerController
