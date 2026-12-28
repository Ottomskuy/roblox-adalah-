--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local AudioController = require(script.Parent:WaitForChild("AudioController"))
local HUD = require(script.Parent:WaitForChild("HUD"))
local ReceiptUI = require(script.Parent:WaitForChild("ReceiptUI"))

local MowerController = {}

local CAMERA_BIND_NAME = "MowerCamera"
local DEFAULT_MAX_ZOOM = 24
local THIRD_PERSON_ZOOM = 12

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local mower: Model
local chassis: BasePart
local driveSeat: VehicleSeat
local hingeRL: HingeConstraint
local hingeRR: HingeConstraint
local steerFL: HingeConstraint
local steerFR: HingeConstraint
local firstPersonCamRef: BasePart?
local ignitionKey: BasePart?
local bladeLever: BasePart?
local radioBox: BasePart?
local fuelCap: BasePart?
local dashboardRayParams: RaycastParams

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

local function updateHUDStatus()
	local engineOn = mower:GetAttribute("EngineOn") == true
	local bladesOn = mower:GetAttribute("BladeEngaged") == true
	HUD.setMowerStatus(engineOn, bladesOn)
end

local function updateFtueHint()
	if ftueCompleted then
		HUD.setFtueHint(nil)
		return
	end
	local engineOn = mower:GetAttribute("EngineOn") == true
	local bladesOn = mower:GetAttribute("BladeEngaged") == true
	if engineOn and bladesOn then
		ftueCompleted = true
		HUD.setFtueHint(nil)
	elseif not isSeated then
		HUD.setFtueHint("Langkah 1: Dekati Mower dan duduk di kursi pengemudi")
	elseif not engineOn then
		HUD.setFtueHint("Langkah 2: Tahan [E] selama 1.5 detik untuk menyalakan mesin")
	else
		HUD.setFtueHint("Langkah 3: Tekan [F] untuk menyalakan pisau dan mulai memotong!")
	end
end

-- Hide 100% of character (including MeshParts, UpperTorso, Accessories, Layered Clothing, Decals/Textures)
-- in seated First-Person so nothing blocks the camera; restore cleanly in Third-Person or when exiting seat.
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

local function updateMowerCamera(dt: number)
	if not isSeated or not isFirstPerson or not firstPersonCamRef then
		return
	end

	camera.FieldOfView = math.clamp(Config.CAMERA_FOV_DEFAULT, Config.CAMERA_FOV_MIN, Config.CAMERA_FOV_MAX)
	if ReceiptUI.isOpen() then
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
	local engineOn = mower:GetAttribute("EngineOn") == true
	local steerInput = if engineOn then driveSeat.SteerFloat else 0
	local targetApex = -steerInput * Config.LOOK_TO_APEX_MAX_DEG
	local smoothAlpha = 1 - math.exp(-Config.LOOK_TO_APEX_SMOOTH * dt)
	apexYawDeg += (targetApex - apexYawDeg) * smoothAlpha

	-- 3. Subtle spring-damped engine vibration (toggleable via Config)
	local vibOffset = Vector3.zero
	if Config.ENABLE_ENGINE_VIBRATION then
		local isCutting = mower:GetAttribute("IsCutting") == true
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

	-- 4. Compose final POV CFrame with clamped Free-Look + Look-to-Apex
	local yawRad = math.rad(lookYawDeg + apexYawDeg)
	local pitchRad = math.rad(lookPitchDeg)
	camera.CFrame = baseCF
		* CFrame.Angles(0, yawRad, 0)
		* CFrame.Angles(pitchRad, 0, 0)
		* CFrame.new(vibOffset)

	-- 5. Keep character 100% hidden in seated First-Person so layered clothing/accessories never block view
	setCharacterHidden(true)

	-- 6. Diegetic dashboard raycast prompt
	updateDashboardRaycast()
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

	if isSeated and isFirstPerson and firstPersonCamRef then
		lookYawDeg = 0
		lookPitchDeg = 0
		apexYawDeg = 0
		vibAmpCurrent = 0
		camera.CameraType = Enum.CameraType.Scriptable
		camera.FieldOfView = math.clamp(Config.CAMERA_FOV_DEFAULT, Config.CAMERA_FOV_MIN, Config.CAMERA_FOV_MAX)
		UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
		UserInputService.MouseIconEnabled = false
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
	camera.CameraType = Enum.CameraType.Custom
	if humanoid then
		camera.CameraSubject = humanoid
	end
	player.CameraMode = Enum.CameraMode.Classic
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	UserInputService.MouseIconEnabled = true

	if isSeated then
		-- Seated Third-Person
		camera.FieldOfView = Config.CAMERA_FOV_THIRD_PERSON
		HUD.setCrosshairVisible(false)
		snapClassicZoom(THIRD_PERSON_ZOOM)
	else
		-- On-Foot (Classic mode; [V] toggles FP/TP distance)
		if isFirstPerson then
			camera.FieldOfView = math.clamp(Config.CAMERA_FOV_DEFAULT, Config.CAMERA_FOV_MIN, Config.CAMERA_FOV_MAX)
			HUD.setCrosshairVisible(true)
			snapClassicZoom(0.5)
		else
			camera.FieldOfView = Config.CAMERA_FOV_THIRD_PERSON
			HUD.setCrosshairVisible(false)
			snapClassicZoom(THIRD_PERSON_ZOOM)
		end
	end
end

local function onSeatedChanged()
	local char = player.Character
	local humanoid = if char then char:FindFirstChildOfClass("Humanoid") else nil
	local nowSeated = (humanoid ~= nil and driveSeat.Occupant == humanoid)

	if nowSeated ~= isSeated then
		isSeated = nowSeated
		holdingStart = false
		holdElapsed = 0
		holdTriggered = false
		HUD.setStartProgress(nil)

		if isSeated then
			-- Always enter First-Person POV by default when sitting on mower
			isFirstPerson = true
			updateHUDStatus()
		else
			resetDriveConstraints()
		end
		applyCameraState()
		updateFtueHint()
	end
end

function MowerController.init(remotesFolder: Folder)
	mower = workspace:WaitForChild(Config.MOWER_NAME) :: Model
	chassis = mower:WaitForChild("Chassis") :: BasePart
	driveSeat = mower:WaitForChild("DriveSeat") :: VehicleSeat
	hingeRL = chassis:WaitForChild("Hinge_Wheel_RL") :: HingeConstraint
	hingeRR = chassis:WaitForChild("Hinge_Wheel_RR") :: HingeConstraint
	steerFL = chassis:WaitForChild("Steer_FL") :: HingeConstraint
	steerFR = chassis:WaitForChild("Steer_FR") :: HingeConstraint
	firstPersonCamRef = mower:FindFirstChild("FirstPersonCamRef") :: BasePart?

	-- Diegetic dashboard parts ONLY (Include filter prevents avatar / SlideHull from blocking raycast)
	ignitionKey = mower:FindFirstChild("IgnitionKey") :: BasePart?
	bladeLever = mower:FindFirstChild("BladeLever") :: BasePart?
	radioBox = mower:FindFirstChild("RadioBox") :: BasePart?
	fuelCap = mower:FindFirstChild("FuelCap") :: BasePart?

	dashboardRayParams = RaycastParams.new()
	dashboardRayParams.FilterType = Enum.RaycastFilterType.Include
	local targets: { Instance } = {}
	if ignitionKey then table.insert(targets, ignitionKey) end
	if bladeLever then table.insert(targets, bladeLever) end
	if radioBox then table.insert(targets, radioBox) end
	if fuelCap then table.insert(targets, fuelCap) end
	dashboardRayParams.FilterDescendantsInstances = targets

	actionRemote = remotesFolder:WaitForChild(Config.REMOTE_MOWER_ACTION) :: RemoteEvent
	alertRemote = remotesFolder:WaitForChild(Config.REMOTE_MOWER_ALERT) :: RemoteEvent

	mower:GetAttributeChangedSignal("EngineOn"):Connect(function()
		updateHUDStatus()
		updateFtueHint()
	end)
	mower:GetAttributeChangedSignal("BladeEngaged"):Connect(function()
		updateHUDStatus()
		updateFtueHint()
	end)
	driveSeat:GetPropertyChangedSignal("Occupant"):Connect(onSeatedChanged)

	alertRemote.OnClientEvent:Connect(function(msg: string)
		HUD.showAlert(msg, 2.5)
	end)

	-- Clamped mouse Free-Look while seated in First-Person
	UserInputService.InputChanged:Connect(function(input: InputObject, gameProcessed: boolean)
		if gameProcessed or not isSeated or not isFirstPerson then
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

		-- [V] toggles First-Person / Third-Person both on foot and seated
		if input.KeyCode == Config.KEY_TOGGLE_CAMERA then
			isFirstPerson = not isFirstPerson
			applyCameraState()
			return
		end

		if not isSeated then
			return
		end

		if input.KeyCode == Config.KEY_START_ENGINE then
			holdingStart = true
			holdElapsed = 0
			holdTriggered = false
			AudioController.playStarterCrank()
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
			AudioController.stopStarterCrank()
		end
	end)

	-- Hold-to-start timer & HingeConstraint physics driving with rear-wheel differential
	RunService.Heartbeat:Connect(function(dt: number)
		if not isSeated then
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

		local engineOn = mower:GetAttribute("EngineOn") == true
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

		-- Both rear wheel hinges share WorldAxis = (+1, 0, 0) while forward is -Z,
		-- so negative AngularVelocity rolls the mower forward.
		local targetAngularVel = -throttle * Config.MAX_WHEEL_ANGULAR_VELOCITY
		local isAccelerating = math.abs(targetAngularVel) > math.abs(currentAngularVel)
			and (currentAngularVel == 0 or math.sign(targetAngularVel) == math.sign(currentAngularVel))
		local rate = if isAccelerating then Config.WHEEL_ACCEL else Config.WHEEL_DECEL
		currentAngularVel = moveTowards(currentAngularVel, targetAngularVel, rate * dt)

		-- Front steer servos have WorldAxis = (0, +1, 0); positive angle turns left (-X),
		-- while DriveSeat.SteerFloat = +1 is right (D), so negate steer.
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
	onSeatedChanged()
	updateFtueHint()
end

return MowerController
