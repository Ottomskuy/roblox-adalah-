--!strict

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local FuelPromptController = {}

local player = Players.LocalPlayer
local trackedMowers: { [Model]: { RBXScriptConnection } } = {}
local tagWatchConns: { [Instance]: RBXScriptConnection } = {}

local fuelCanModel: Model? = nil
local refillStation: BasePart? = nil
local strimmerPickup: Model? = nil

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

	local canPrompt = findPrompt(fuelCanModel, "FuelCanPrompt")
	local refillPrompt = findPrompt(refillStation, "RefillStationPrompt")
	local strimmerPrompt = findPrompt(strimmerPickup, "StrimmerPickupPrompt")

	if isSeated then
		if canPrompt then canPrompt.Enabled = false end
		if refillPrompt then refillPrompt.Enabled = false end
		if strimmerPrompt then strimmerPrompt.Enabled = false end
		for mower in pairs(trackedMowers) do
			local pourPrompt = findPrompt(mower:FindFirstChild("FuelCap"), "FuelPourPrompt")
			if pourPrompt then
				pourPrompt.Enabled = false
			end
		end
		return
	end

	if canPrompt then canPrompt.Enabled = true end
	if refillPrompt then refillPrompt.Enabled = true end
	if strimmerPrompt then strimmerPrompt.Enabled = true end

	local heldCan = if char then char:FindFirstChild(Config.FUEL_CAN_TOOL) else nil
	local isHoldingCan = (heldCan ~= nil and heldCan:IsA("Tool"))
	local canFuel = if isHoldingCan and heldCan
		then ((heldCan:GetAttribute("CurrentFuel") :: number?) or 0)
		else 0

	for mower in pairs(trackedMowers) do
		local pourPrompt = findPrompt(mower:FindFirstChild("FuelCap"), "FuelPourPrompt")
		if pourPrompt then
			local mowerFuel = (mower:GetAttribute("Fuel") :: number?) or 0
			pourPrompt.Enabled = isHoldingCan
				and (mowerFuel < (Config.FUEL_MAX - 0.1))
				and (canFuel > 0.01)
		end
	end
end

local function untrackMower(model: Model)
	local conns = trackedMowers[model]
	if not conns then
		return
	end
	for i = 1, #conns do
		conns[i]:Disconnect()
	end
	table.clear(conns)
	trackedMowers[model] = nil
end

local function trackMower(inst: Instance)
	if not inst:IsA("Model") or not inst:IsDescendantOf(workspace) then
		return
	end
	if trackedMowers[inst] then
		return
	end

	local conns: { RBXScriptConnection } = {}
	trackedMowers[inst] = conns

	table.insert(conns, inst:GetAttributeChangedSignal("Fuel"):Connect(updatePrompts))
	table.insert(conns, inst.DescendantAdded:Connect(function(desc: Instance)
		if desc:IsA("ProximityPrompt") and desc.Name == "FuelPourPrompt" then
			updatePrompts()
		end
	end))
	table.insert(conns, inst.Destroying:Connect(function()
		untrackMower(inst)
	end))

	updatePrompts()
end

local function watchTaggedMower(inst: Instance)
	if not inst:IsA("Model") then
		return
	end
	if inst:IsDescendantOf(workspace) then
		trackMower(inst)
	end
	if not tagWatchConns[inst] then
		tagWatchConns[inst] = inst.AncestryChanged:Connect(function()
			if inst:IsDescendantOf(workspace) then
				trackMower(inst)
			else
				untrackMower(inst)
			end
		end)
	end
end

local function unwatchTaggedMower(inst: Instance)
	local conn = tagWatchConns[inst]
	if conn then
		conn:Disconnect()
		tagWatchConns[inst] = nil
	end
	if inst:IsA("Model") then
		untrackMower(inst)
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
	local mapFolder = workspace:WaitForChild(Config.MAP_NAME)
	local fc = mapFolder:FindFirstChild(Config.FUEL_CAN_MODEL)
	fuelCanModel = if fc and fc:IsA("Model") then fc else nil
	local rsPart = mapFolder:FindFirstChild(Config.FUEL_REFILL_STATION)
	refillStation = if rsPart and rsPart:IsA("BasePart") then rsPart else nil
	local spModel = mapFolder:FindFirstChild(Config.STRIMMER_PICKUP_MODEL)
	strimmerPickup = if spModel and spModel:IsA("Model") then spModel else nil

	for _, inst in ipairs(CollectionService:GetTagged(Config.MOWER_TAG)) do
		watchTaggedMower(inst)
	end
	CollectionService:GetInstanceAddedSignal(Config.MOWER_TAG):Connect(watchTaggedMower)
	CollectionService:GetInstanceRemovedSignal(Config.MOWER_TAG):Connect(unwatchTaggedMower)

	local defaultMower = workspace:FindFirstChild(Config.MOWER_NAME)
	if defaultMower then
		watchTaggedMower(defaultMower)
	end

	if player.Character then
		bindCharacter(player.Character)
	end
	player.CharacterAdded:Connect(bindCharacter)

	updatePrompts()
	print("[FuelPromptController] Initialized multi-mower")
end

return FuelPromptController
