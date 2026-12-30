--!strict

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SettingsStore = require(Shared:WaitForChild("SettingsStore"))
local AudioController = require(script.Parent:WaitForChild("AudioController"))
local CoffeeController = require(script.Parent:WaitForChild("CoffeeController"))
local HUD = require(script.Parent:WaitForChild("HUD"))
local LobbyUI = require(script.Parent:WaitForChild("LobbyUI"))
local ReceiptUI = require(script.Parent:WaitForChild("ReceiptUI"))
local SettingsUI = require(script.Parent:WaitForChild("SettingsUI"))

local MowerController = {}

local CAMERA_BIND_NAME = "MowerCamera"
local DEFAULT_MAX_ZOOM = 24
local THIRD_PERSON_ZOOM = 12

local player = Players.LocalPlayer

-- Active mower references (bound dynamically when seated in any tagged "Mower" in Workspace)
local activeMower: Model? = nil
local activeSeat: VehicleSeat? = nil
local hingeRL: HingeConstraint? = nil
local hingeRR: HingeConstraint? = nil
local steerFL: HingeConstraint? = nil
local steerFR: HingeConstraint? = nil
local firstPersonCamRef: BasePart? = nil
local ignitionKey: BasePart? = nil
local bladeLever: BasePart? = nil
local radioBox: BasePart? = nil
local fuelCap: BasePart? = nil
local dashboardRayParams: RaycastParams = RaycastParams.new()
local activeMowerConns: { RBXScriptConnection } = {}
local charConns: { RBXScriptConnection } = {}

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

local function isAnyModalOpen(): boolean
	return ReceiptUI.isOpen() or SettingsUI.isOpen() or LobbyUI.isOpen()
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

local function clearActiveMowerConns()
	for i = 1, #activeMowerConns do
		activeMowerConns[i]:Disconnect()
	end
	table.clear(activeMowerConns)
end

local function updateHUDStatus()
	local m = activeMower
	if not m then
		return
	end
	local engineOn = m:GetAttribute("EngineOn") == true
	local bladesOn = m:GetAttribute("BladeEngaged") == true
	HUD.setMowerStatus(engineOn, bladesOn)
	local fuel = (m:GetAttribute("Fuel") :: number?) or Config.FUEL_MAX
	HUD.setFuel(fuel, Config.FUEL_MAX)
end

local function updateFtueHint()
	if ftueCompleted then
		HUD.setFtueHint(nil)
		return
	end
	local m = activeMower
	local engineOn = if m then m:GetAttribute("EngineOn") == true else false
	local bladesOn = if m then m:GetAttribute("BladeEngaged") == true else false
	if engineOn and bladesOn then
		ftueCompleted = true
		HUD.setFtueHint(nil)
	elseif not isSeated or not m then
		HUD.setFtueHint("Langkah 1: Dekati Mower dan duduk di kursi pengemudi")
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

local function updateDashboardRaycast(cam: Camera)
	local origin = cam.CFrame.Position
	local direction = cam.CFrame.LookVector * Config.DASHBOARD_RAYCAST_DISTANCE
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

local function updateMowerCamera(dt: number)
	local cam = workspace.CurrentCamera
	local m = activeMower
	local seat = activeSeat
	if not cam or not isSeated or not isFirstPerson or not firstPersonCamRef or not m or not seat then
		return
	end

	cam.FieldOfView = SettingsStore.getFov()
	if isAnyModalOpen() then
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
	else
		UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
		UserInputService.MouseIconEnabled = false
	end

	-- 1. Horizon Lock (~80%): keep full yaw of FirstPersonCamRef, attenuate chassis pitch & roll to 20%
	local refCF = firstPersonCamRef.CFrame
	local rx, ry, rz = refCF:ToEulerAnglesYXZ()
	local tiltScale = 1 - Config.HORIZON_LOCK_FACTOR
	local baseCF = CFrame.new(refCF.Position) * CFrame.fromEulerAnglesYXZ(rx * tiltScale, ry, rz * tiltScale)

	-- 2. Smooth Look-to-Apex following steering input
	local engineOn = m:GetAttribute("EngineOn") == true
	local steerInput = if engineOn then seat.SteerFloat else 0
	local targetApex = -steerInput * Config.LOOK_TO_APEX_MAX_DEG
	local smoothAlpha = 1 - math.exp(-Config.LOOK_TO_APEX_SMOOTH * dt)
	apexYawDeg += (targetApex - apexYawDeg) * smoothAlpha

	-- 3. Subtle spring-damped engine vibration + caffeine shake (respects SettingsStore)
	local vibOffset = Vector3.zero
	if Config.ENABLE_ENGINE_VIBRATION and SettingsStore.isScreenShakeEnabled() then
		local isCutting = m:GetAttribute("IsCutting") == true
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
	end
	vibOffset += CoffeeController.getShakeOffset(dt)

	-- 4. Compose final POV CFrame with clamped Free-Look + Look-to-Apex
	local yawRad = math.rad(lookYawDeg + apexYawDeg)
	local pitchRad = math.rad(lookPitchDeg)
	cam.CFrame = baseCF
		* CFrame.Angles(0, yawRad, 0)
		* CFrame.Angles(pitchRad, 0, 0)
		* CFrame.new(vibOffset)

	-- 5. Keep character 100% hidden in seated First-Person so layered clothing/accessories never block view
	setCharacterHidden(true)

	-- 6. Diegetic dashboard raycast prompt
	updateDashboardRaycast(cam)
end

local function unbindMowerCamera()
	if cameraBound then
		cameraBound = false
		RunService:UnbindFromRenderStep(CAMERA_BIND_NAME)
	end
end

local function applyCameraState()
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local char = player.Character
	local humanoid = if char then char:FindFirstChildOfClass("Humanoid") else nil

	if isSeated and isFirstPerson and firstPersonCamRef and activeMower then
		lookYawDeg = 0
		lookPitchDeg = 0
		apexYawDeg = 0
		vibAmpCurrent = 0
		cam.CameraType = Enum.CameraType.Scriptable
		cam.FieldOfView = SettingsStore.getFov()
		if isAnyModalOpen() then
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

	-- Either Seated Third-Person OR On-Foot
	unbindMowerCamera()
	setCharacterHidden(false)
	HUD.setInteractPrompt(nil)
	cam.CameraType = Enum.CameraType.Custom
	if humanoid then
		cam.CameraSubject = humanoid
	end
	player.CameraMode = Enum.CameraMode.Classic
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	UserInputService.MouseIconEnabled = true

	if isSeated then
		cam.FieldOfView = Config.CAMERA_FOV_THIRD_PERSON
		HUD.setCrosshairVisible(false)
		snapClassicZoom(THIRD_PERSON_ZOOM)
	else
		if isFirstPerson then
			cam.FieldOfView = SettingsStore.getFov()
			HUD.setCrosshairVisible(true)
			snapClassicZoom(0.5)
		else
			cam.FieldOfView = Config.CAMERA_FOV_THIRD_PERSON
			HUD.setCrosshairVisible(false)
			snapClassicZoom(THIRD_PERSON_ZOOM)
		end
	end
end

local function findMowerFromSeat(seat: BasePart?): Model?
	if not seat or not seat:IsA("VehicleSeat") then
		return nil
	end
	local curr: Instance? = seat.Parent
	while curr and curr ~= workspace do
		if curr:IsA("Model") and curr:IsDescendantOf(workspace) then
			if CollectionService:HasTag(curr, Config.MOWER_TAG) or curr.Name == Config.MOWER_NAME then
				return curr
			end
		end
		curr = curr.Parent
	end
	return nil
end

local function unbindActiveMower()
	local prevMower = activeMower
	resetDriveConstraints()
	clearActiveMowerConns()

	activeMower = nil
	activeSeat = nil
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
	AudioController.stopStarterCrank(prevMower)
	HUD.setDrivingState(false)
	applyCameraState()
	updateFtueHint()
end

local function bindActiveMower(mowerModel: Model, seat: VehicleSeat)
	if activeMower == mowerModel and isSeated then
		return
	end
	clearActiveMowerConns()

	local chassisInst = mowerModel:WaitForChild("Chassis", 5)
	if not chassisInst or not chassisInst:IsA("BasePart") then
		return
	end
	local rl = chassisInst:WaitForChild("Hinge_Wheel_RL", 5)
	local rr = chassisInst:WaitForChild("Hinge_Wheel_RR", 5)
	local fl = chassisInst:WaitForChild("Steer_FL", 5)
	local fr = chassisInst:WaitForChild("Steer_FR", 5)
	if not (rl and rl:IsA("HingeConstraint"))
		or not (rr and rr:IsA("HingeConstraint"))
		or not (fl and fl:IsA("HingeConstraint"))
		or not (fr and fr:IsA("HingeConstraint"))
	then
		return
	end

	-- Re-verify player is still sitting in this seat after WaitForChild
	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if not hum or hum.SeatPart ~= seat then
		return
	end

	activeMower = mowerModel
	activeSeat = seat
	hingeRL = rl
	hingeRR = rr
	steerFL = fl
	steerFR = fr

	local camRef = mowerModel:FindFirstChild("FirstPersonCamRef")
	firstPersonCamRef = if camRef and camRef:IsA("BasePart") then camRef else nil
	local ik = mowerModel:FindFirstChild("IgnitionKey")
	ignitionKey = if ik and ik:IsA("BasePart") then ik else nil
	local bl = mowerModel:FindFirstChild("BladeLever")
	bladeLever = if bl and bl:IsA("BasePart") then bl else nil
	local rb = mowerModel:FindFirstChild("RadioBox")
	radioBox = if rb and rb:IsA("BasePart") then rb else nil
	local fc = mowerModel:FindFirstChild("FuelCap")
	fuelCap = if fc and fc:IsA("BasePart") then fc else nil

	dashboardRayParams = RaycastParams.new()
	dashboardRayParams.FilterType = Enum.RaycastFilterType.Include
	local targets: { Instance } = {}
	if ignitionKey then table.insert(targets, ignitionKey) end
	if bladeLever then table.insert(targets, bladeLever) end
	if radioBox then table.insert(targets, radioBox) end
	if fuelCap then table.insert(targets, fuelCap) end
	dashboardRayParams.FilterDescendantsInstances = targets

	table.insert(activeMowerConns, mowerModel:GetAttributeChangedSignal("EngineOn"):Connect(function()
		updateHUDStatus()
		updateFtueHint()
	end))
	table.insert(activeMowerConns, mowerModel:GetAttributeChangedSignal("BladeEngaged"):Connect(function()
		updateHUDStatus()
		updateFtueHint()
	end))
	table.insert(activeMowerConns, mowerModel:GetAttributeChangedSignal("Fuel"):Connect(function()
		updateHUDStatus()
	end))
	table.insert(activeMowerConns, mowerModel.AncestryChanged:Connect(function()
		if not mowerModel:IsDescendantOf(workspace) then
			unbindActiveMower()
		end
	end))

	isSeated = true
	isFirstPerson = true
	holdingStart = false
	holdElapsed = 0
	holdTriggered = false
	currentAngularVel = 0
	HUD.setStartProgress(nil)
	HUD.setDrivingState(true)
	updateHUDStatus()
	applyCameraState()
	updateFtueHint()
end

local function refreshSeatState()
	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	local seat = if hum then hum.SeatPart else nil
	local targetMower = findMowerFromSeat(seat)

	if targetMower and seat and seat:IsA("VehicleSeat") then
		if activeMower ~= targetMower or not isSeated then
			task.spawn(bindActiveMower, targetMower, seat)
		end
	else
		if isSeated or activeMower ~= nil then
			unbindActiveMower()
		end
	end
end

local function clearCharConns()
	for i = 1, #charConns do
		charConns[i]:Disconnect()
	end
	table.clear(charConns)
end

local function bindCharacter(char: Model)
	clearCharConns()
	local hum = char:WaitForChild("Humanoid") :: Humanoid
	table.insert(charConns, hum:GetPropertyChangedSignal("SeatPart"):Connect(refreshSeatState))
	table.insert(charConns, hum.Seated:Connect(function()
		refreshSeatState()
	end))
	table.insert(charConns, hum.Died:Connect(function()
		if isSeated or activeMower ~= nil then
			unbindActiveMower()
		end
	end))
	refreshSeatState()
end

function MowerController.init(remotesFolder: Folder)
	actionRemote = remotesFolder:WaitForChild(Config.REMOTE_MOWER_ACTION) :: RemoteEvent
	alertRemote = remotesFolder:WaitForChild(Config.REMOTE_MOWER_ALERT) :: RemoteEvent

	alertRemote.OnClientEvent:Connect(function(msg: string)
		HUD.showAlert(msg, 2.5)
	end)

	-- Clamped mouse Free-Look while seated in First-Person (paused when Settings/Lobby/Receipt modal is open)
	UserInputService.InputChanged:Connect(function(input: InputObject, gameProcessed: boolean)
		if gameProcessed or not isSeated or not isFirstPerson or isAnyModalOpen() then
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
		end
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if gameProcessed then
			return
		end

		if input.KeyCode == Config.KEY_TOGGLE_CAMERA then
			isFirstPerson = not isFirstPerson
			applyCameraState()
			return
		end

		if not isSeated or not activeMower then
			return
		end

		if input.KeyCode == Config.KEY_START_ENGINE then
			holdingStart = true
			holdElapsed = 0
			holdTriggered = false
			AudioController.playStarterCrank(activeMower)
		elseif input.KeyCode == Config.KEY_TOGGLE_BLADES then
			actionRemote:FireServer("ToggleBlades")
		elseif input.KeyCode == Config.KEY_RADIO then
			actionRemote:FireServer("ToggleRadio")
		end
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.KeyCode == Config.KEY_START_ENGINE then
			holdingStart = false
			holdElapsed = 0
			holdTriggered = false
			HUD.setStartProgress(nil)
			AudioController.stopStarterCrank(activeMower)
		end
	end)

	-- Update on-foot First-Person FOV live when SettingsStore changes
	SettingsStore.onChanged(function(st)
		local cam = workspace.CurrentCamera
		if cam and isFirstPerson and not isSeated then
			cam.FieldOfView = st.fov
		end
	end)

	-- Hold-to-start timer & HingeConstraint physics driving with rear-wheel differential
	RunService.Heartbeat:Connect(function(dt: number)
		local m = activeMower
		local seat = activeSeat
		local rl = hingeRL
		local rr = hingeRR
		local fl = steerFL
		local fr = steerFR
		if not isSeated or not m or not seat or not rl or not rr or not fl or not fr then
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

		local engineOn = m:GetAttribute("EngineOn") == true
		if not engineOn then
			currentAngularVel = 0
			fl.TargetAngle = 0
			fr.TargetAngle = 0
			rl.AngularVelocity = 0
			rr.AngularVelocity = 0
			return
		end

		local throttle = seat.ThrottleFloat
		local steer = seat.SteerFloat

		local targetAngularVel = -throttle * Config.MAX_WHEEL_ANGULAR_VELOCITY
		local isAccelerating = math.abs(targetAngularVel) > math.abs(currentAngularVel)
			and (currentAngularVel == 0 or math.sign(targetAngularVel) == math.sign(currentAngularVel))
		local rate = if isAccelerating then Config.WHEEL_ACCEL else Config.WHEEL_DECEL
		currentAngularVel = moveTowards(currentAngularVel, targetAngularVel, rate * dt)

		local targetSteerAngle = -steer * Config.MAX_STEER_ANGLE
		fl.TargetAngle = targetSteerAngle
		fr.TargetAngle = targetSteerAngle

		-- Rear-wheel differential (Physics Note 4A)
		local k = math.tan(math.rad(targetSteerAngle)) * 0.5
		rl.AngularVelocity = currentAngularVel * (1 - k)
		rr.AngularVelocity = currentAngularVel * (1 + k)
	end)

	if player.Character then
		bindCharacter(player.Character)
	end
	player.CharacterAdded:Connect(bindCharacter)

	HUD.setDrivingState(false)
	applyCameraState()
	updateFtueHint()
end

return MowerController
