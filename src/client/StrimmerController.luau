--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local StrimmerController = {}

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local lawnPart: BasePart
local lawnRayParams: RaycastParams
local strimmerCutRemote: RemoteEvent

local activeTool: Tool? = nil
local isTriggerHeld = false
local lastSendTime = 0
local buzzTime = 0
local charConnections: { RBXScriptConnection } = {}

local function clearCharConnections()
	for i = 1, #charConnections do
		charConnections[i]:Disconnect()
	end
	table.clear(charConnections)
end

local function stopTrimming()
	if isTriggerHeld then
		isTriggerHeld = false
		strimmerCutRemote:FireServer(Vector3.zero, false)
	end
end

local function getStrimmerCutPosition(tool: Tool): Vector3?
	-- Prefer crosshair raycast onto LawnSurface within STRIMMER_RANGE
	if camera and lawnPart then
		local origin = camera.CFrame.Position
		local dir = camera.CFrame.LookVector * Config.STRIMMER_RANGE
		local hit = workspace:Raycast(origin, dir, lawnRayParams)
		if hit then
			return hit.Position
		end
	end

	-- Fallback to CutterHead world position if close enough
	local cutterHead = tool:FindFirstChild("CutterHead")
	if cutterHead and cutterHead:IsA("BasePart") then
		local char = player.Character
		local root = if char then char:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
		if root and (root.Position - cutterHead.Position).Magnitude <= Config.STRIMMER_RANGE + 1.5 then
			return cutterHead.Position
		end
	end

	return nil
end

local function bindCharacter(char: Model)
	clearCharConnections()
	activeTool = nil
	stopTrimming()

	local humanoid = char:WaitForChild("Humanoid") :: Humanoid

	-- Auto-unequip StrimmerTool or FuelCanTool when sitting in DriveSeat
	table.insert(charConnections, humanoid:GetPropertyChangedSignal("SeatPart"):Connect(function()
		if humanoid.SeatPart ~= nil then
			local heldStrimmer = char:FindFirstChild(Config.STRIMMER_TOOL)
			local heldCan = char:FindFirstChild(Config.FUEL_CAN_TOOL)
			if heldStrimmer or heldCan then
				stopTrimming()
				humanoid:UnequipTools()
			end
		end
	end))

	local function checkTool(child: Instance)
		if child:IsA("Tool") and child.Name == Config.STRIMMER_TOOL then
			activeTool = child
		end
	end

	for _, child in ipairs(char:GetChildren()) do
		checkTool(child)
	end

	table.insert(charConnections, char.ChildAdded:Connect(checkTool))
	table.insert(charConnections, char.ChildRemoved:Connect(function(child: Instance)
		if child == activeTool then
			activeTool = nil
			stopTrimming()
		end
	end))
end

function StrimmerController.init(remotesFolder: Folder)
	local mapFolder = workspace:WaitForChild(Config.MAP_NAME)
	lawnPart = mapFolder:WaitForChild(Config.LAWN_NAME) :: BasePart

	lawnRayParams = RaycastParams.new()
	lawnRayParams.FilterType = Enum.RaycastFilterType.Include
	lawnRayParams.FilterDescendantsInstances = { lawnPart }

	strimmerCutRemote = remotesFolder:WaitForChild(Config.REMOTE_STRIMMER_CUT) :: RemoteEvent

	if player.Character then
		bindCharacter(player.Character)
	end
	player.CharacterAdded:Connect(bindCharacter)

	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if gameProcessed or not activeTool then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			isTriggerHeld = true
			lastSendTime = 0
		end
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			stopTrimming()
		end
	end)

	-- Throttled cut dispatch to server
	RunService.Heartbeat:Connect(function()
		if not isTriggerHeld or not activeTool then
			return
		end
		local now = os.clock()
		if (now - lastSendTime) < Config.STRIMMER_CUT_INTERVAL then
			return
		end
		lastSendTime = now

		local cutPos = getStrimmerCutPosition(activeTool)
		if cutPos then
			strimmerCutRemote:FireServer(cutPos, true)
		else
			strimmerCutRemote:FireServer(Vector3.zero, false)
		end
	end)

	-- Subtle tactile buzz vibration on camera while strimmer trigger is held
	RunService.RenderStepped:Connect(function(dt: number)
		if not isTriggerHeld or not activeTool or not camera then
			return
		end
		if not Config.ENABLE_ENGINE_VIBRATION then
			return
		end
		buzzTime += dt
		local amp = 0.012
		local offset = CFrame.new(
			math.sin(buzzTime * 78.0) * amp,
			math.cos(buzzTime * 93.0) * amp,
			0
		)
		camera.CFrame = camera.CFrame * offset
	end)

	print("[StrimmerController] Initialized (S112-2)")
end

return StrimmerController
