--!strict

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local FuelPromptController = {}

type WatchedMower = {
	model: Model,
	fuelCap: BasePart?,
	connections: { RBXScriptConnection },
}

local player = Players.LocalPlayer
local watchedMowers: { [Model]: WatchedMower } = {}
local ancestryConns: { [Instance]: RBXScriptConnection } = {}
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

	local canPrompt = findPrompt(fuelCanModel, "FuelCanPrompt")
	local refillPrompt = findPrompt(refillStation, "RefillStationPrompt")
	local strimmerPrompt = findPrompt(strimmerPickup, "StrimmerPickupPrompt")

	if isSeated then
		for _, entry in pairs(watchedMowers) do
			local pourPrompt = findPrompt(entry.fuelCap, "FuelPourPrompt")
			if pourPrompt then pourPrompt.Enabled = false end
		end
		if canPrompt then canPrompt.Enabled = false end
		if refillPrompt then refillPrompt.Enabled = false end
		if strimmerPrompt then strimmerPrompt.Enabled = false end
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

	for _, entry in pairs(watchedMowers) do
		local pourPrompt = findPrompt(entry.fuelCap, "FuelPourPrompt")
		if pourPrompt then
			local mowerFuel = (entry.model:GetAttribute("Fuel") :: number?) or 0
			pourPrompt.Enabled = isHoldingCan
				and (mowerFuel < (Config.FUEL_MAX - 0.1))
				and (canFuel > 0.01)
		end
	end
end

local function unregisterMower(inst: Instance)
	if not inst:IsA("Model") then
		return
	end
	local entry = watchedMowers[inst]
	if not entry then
		return
	end
	for i = 1, #entry.connections do
		entry.connections[i]:Disconnect()
	end
	table.clear(entry.connections)
	watchedMowers[inst] = nil
end

local function registerMower(inst: Instance)
	if not inst:IsA("Model") or watchedMowers[inst] then
		return
	end
	if not inst:IsDescendantOf(workspace) then
		return
	end
	local fuelCap = inst:FindFirstChild("FuelCap") :: BasePart?
	local entry: WatchedMower = {
		model = inst,
		fuelCap = fuelCap,
		connections = {},
	}
	watchedMowers[inst] = entry

	local function bindFuelCap(cap: BasePart)
		entry.fuelCap = cap
		table.insert(entry.connections, cap.ChildAdded:Connect(function(child: Instance)
			if child:IsA("ProximityPrompt") then
				updatePrompts()
			end
		end))
		updatePrompts()
	end

	table.insert(entry.connections, inst:GetAttributeChangedSignal("Fuel"):Connect(updatePrompts))
	if fuelCap then
		bindFuelCap(fuelCap)
	end
	-- Handle StreamingEnabled where FuelCap replicates after the Model
	table.insert(entry.connections, inst.ChildAdded:Connect(function(child: Instance)
		if child.Name == "FuelCap" and child:IsA("BasePart") then
			bindFuelCap(child)
		end
	end))
	table.insert(entry.connections, inst.Destroying:Connect(function()
		unregisterMower(inst)
	end))

	updatePrompts()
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
	fuelCanModel = mapFolder:FindFirstChild(Config.FUEL_CAN_MODEL) :: Model?
	refillStation = mapFolder:FindFirstChild(Config.FUEL_REFILL_STATION) :: BasePart?
	strimmerPickup = mapFolder:FindFirstChild(Config.STRIMMER_PICKUP_MODEL) :: Model?

	local function watchTaggedMower(inst: Instance)
		if not inst:IsA("Model") or ancestryConns[inst] then
			return
		end
		ancestryConns[inst] = inst.AncestryChanged:Connect(function()
			if inst:IsDescendantOf(workspace) then
				registerMower(inst)
			else
				unregisterMower(inst)
			end
		end)
		if inst:IsDescendantOf(workspace) then
			registerMower(inst)
		end
	end

	local function unwatchTaggedMower(inst: Instance)
		local conn = ancestryConns[inst]
		if conn then
			conn:Disconnect()
			ancestryConns[inst] = nil
		end
		unregisterMower(inst)
	end

	for _, inst in ipairs(CollectionService:GetTagged(Config.MOWER_TAG)) do
		watchTaggedMower(inst)
	end
	CollectionService:GetInstanceAddedSignal(Config.MOWER_TAG):Connect(watchTaggedMower)
	CollectionService:GetInstanceRemovedSignal(Config.MOWER_TAG):Connect(unwatchTaggedMower)

	if player.Character then
		bindCharacter(player.Character)
	end
	player.CharacterAdded:Connect(bindCharacter)

	updatePrompts()
	print("[FuelPromptController] Initialized multi-mower prompts (S12-1)")
end

return FuelPromptController
