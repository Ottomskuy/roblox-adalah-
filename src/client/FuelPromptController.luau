--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local FuelPromptController = {}

local player = Players.LocalPlayer
local mower: Model
local fuelCap: BasePart?
local fuelCanModel: Model?
local refillStation: BasePart?
local strimmerPickup: Model?

local charConnections: { RBXScriptConnection } = {}
local toolFuelConn: RBXScriptConnection? = nil
local currentFuelCanTool: Tool? = nil

local function findPrompt(container: Instance?, name: string): ProximityPrompt?
	if not container then
		return nil
	end
	local direct = container:FindFirstChild(name, true)
	if direct and direct:IsA("ProximityPrompt") then
		return direct
	end
	return nil
end

local function clearCharConnections()
	for i = 1, #charConnections do
		charConnections[i]:Disconnect()
	end
	table.clear(charConnections)
	if toolFuelConn then
		toolFuelConn:Disconnect()
		toolFuelConn = nil
	end
	currentFuelCanTool = nil
end

local function updatePrompts()
	local char = player.Character
	local humanoid = if char then char:FindFirstChildOfClass("Humanoid") else nil
	local isSeated = (humanoid ~= nil and humanoid.SeatPart ~= nil)

	local pourPrompt = findPrompt(fuelCap, "FuelPourPrompt")
	local canPrompt = findPrompt(fuelCanModel, "FuelCanPrompt")
	local refillPrompt = findPrompt(refillStation, "RefillStationPrompt")
	local strimmerPrompt = findPrompt(strimmerPickup, "StrimmerPickupPrompt")

	if isSeated then
		-- Hide all world/fuel prompts locally while seated so cockpit is clean and [E] never collides
		if pourPrompt then pourPrompt.Enabled = false end
		if canPrompt then canPrompt.Enabled = false end
		if refillPrompt then refillPrompt.Enabled = false end
		if strimmerPrompt then strimmerPrompt.Enabled = false end
		return
	end

	-- On foot: restore pickup/station prompts
	if canPrompt then canPrompt.Enabled = true end
	if refillPrompt then refillPrompt.Enabled = true end
	if strimmerPrompt then strimmerPrompt.Enabled = true end

	-- Show FuelPourPrompt ONLY when walking, holding FuelCanTool with fuel > 0, and mower needs fuel
	if pourPrompt then
		local heldCan = if char then char:FindFirstChild(Config.FUEL_CAN_TOOL) else nil
		local isHoldingCan = (heldCan ~= nil and heldCan:IsA("Tool"))
		local mowerFuel = (mower:GetAttribute("Fuel") :: number?) or 0
		local canFuel = if isHoldingCan and heldCan
			then ((heldCan:GetAttribute("CurrentFuel") :: number?) or 0)
			else 0

		pourPrompt.Enabled = isHoldingCan
			and (mowerFuel < (Config.FUEL_MAX - 0.1))
			and (canFuel > 0.01)
	end
end

local function watchEquippedFuelCan(tool: Tool?)
	if tool == currentFuelCanTool then
		return
	end
	if toolFuelConn then
		toolFuelConn:Disconnect()
		toolFuelConn = nil
	end
	currentFuelCanTool = tool
	if tool then
		toolFuelConn = tool:GetAttributeChangedSignal("CurrentFuel"):Connect(updatePrompts)
	end
end

local function bindCharacter(char: Model)
	clearCharConnections()

	local humanoid = char:WaitForChild("Humanoid") :: Humanoid

	table.insert(charConnections, humanoid:GetPropertyChangedSignal("SeatPart"):Connect(updatePrompts))
	table.insert(charConnections, humanoid.Seated:Connect(function()
		updatePrompts()
	end))

	local function refreshHeldCan()
		local t = char:FindFirstChild(Config.FUEL_CAN_TOOL)
		watchEquippedFuelCan(if t and t:IsA("Tool") then t else nil)
		updatePrompts()
	end

	table.insert(charConnections, char.ChildAdded:Connect(function(child: Instance)
		if child:IsA("Tool") then
			refreshHeldCan()
		end
	end))
	table.insert(charConnections, char.ChildRemoved:Connect(function(child: Instance)
		if child:IsA("Tool") then
			refreshHeldCan()
		end
	end))

	refreshHeldCan()
end

function FuelPromptController.init()
	mower = workspace:WaitForChild(Config.MOWER_NAME) :: Model
	fuelCap = mower:FindFirstChild("FuelCap") :: BasePart?

	local mapFolder = workspace:WaitForChild(Config.MAP_NAME)
	fuelCanModel = mapFolder:FindFirstChild(Config.FUEL_CAN_MODEL) :: Model?
	refillStation = mapFolder:FindFirstChild(Config.FUEL_REFILL_STATION) :: BasePart?
	strimmerPickup = mapFolder:FindFirstChild(Config.STRIMMER_PICKUP_MODEL) :: Model?

	mower:GetAttributeChangedSignal("Fuel"):Connect(updatePrompts)

	-- Re-evaluate if prompts replicate slightly after client init
	if fuelCap then
		fuelCap.ChildAdded:Connect(function(child: Instance)
			if child:IsA("ProximityPrompt") then
				updatePrompts()
			end
		end)
	end

	if player.Character then
		bindCharacter(player.Character)
	end
	player.CharacterAdded:Connect(bindCharacter)

	updatePrompts()
	print("[FuelPromptController] Initialized")
end

return FuelPromptController
