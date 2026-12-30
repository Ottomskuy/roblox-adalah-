--!strict

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local FuelServer = {}

local DRAIN_STEP = 0.2
local POUR_STEP = 0.1

local COLOR_FULL = Color3.fromRGB(70, 215, 85)
local COLOR_MID = Color3.fromRGB(245, 205, 50)
local COLOR_EMPTY = Color3.fromRGB(230, 55, 45)

type FuelMowerEntry = {
	model: Model,
	chassis: BasePart,
	driveSeat: VehicleSeat,
	fuelCap: BasePart?,
	fuelGaugeFill: BasePart?,
	gaugeOrigSize: Vector3,
	gaugeFullSizeX: number,
	pouringPlayers: { [Player]: boolean },
	conns: { RBXScriptConnection },
}

local mowerEntries: { [Model]: FuelMowerEntry } = {}
local tagWatchConns: { [Instance]: RBXScriptConnection } = {}

local fuelCanModel: Model? = nil
local refillStation: BasePart? = nil
local fuelCanTemplate: Tool? = nil
local alertRemote: RemoteEvent

local fuelCanCarried = false

local function syncPouringAttribute(entry: FuelMowerEntry)
	entry.model:SetAttribute("IsPouringFuel", next(entry.pouringPlayers) ~= nil)
end

local function getGaugeColor(ratio: number): Color3
	local r = math.clamp(ratio, 0, 1)
	if r >= 0.5 then
		return COLOR_MID:Lerp(COLOR_FULL, (r - 0.5) * 2)
	end
	return COLOR_EMPTY:Lerp(COLOR_MID, r * 2)
end

local function updateDiegeticGauge(entry: FuelMowerEntry)
	local gauge = entry.fuelGaugeFill
	if not gauge then
		return
	end
	local fuel = (entry.model:GetAttribute("Fuel") :: number?) or 0
	local ratio = math.clamp(fuel / Config.FUEL_MAX, 0, 1)

	if ratio <= 0.005 then
		gauge.Transparency = 1
	else
		gauge.Transparency = 0
		gauge.Size = Vector3.new(math.max(0.02, entry.gaugeFullSizeX * ratio), entry.gaugeOrigSize.Y, entry.gaugeOrigSize.Z)
		gauge.Color = getGaugeColor(ratio)
	end
end

local function setModelVisible(model: Model, visible: boolean)
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.Transparency = if visible then 0 else 1
			desc.CanCollide = visible
		end
	end
end

local function findHeldTool(player: Player, toolName: string): Tool?
	local char = player.Character
	if not char then
		return nil
	end
	local tool = char:FindFirstChild(toolName)
	if tool and tool:IsA("Tool") then
		return tool
	end
	return nil
end

local function findOwnedTool(player: Player, toolName: string): Tool?
	local held = findHeldTool(player, toolName)
	if held then
		return held
	end
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		local tool = backpack:FindFirstChild(toolName)
		if tool and tool:IsA("Tool") then
			return tool
		end
	end
	return nil
end

local function isPlayerWalking(player: Player): boolean
	local char = player.Character
	if not char then
		return false
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	return hum ~= nil and hum.SeatPart == nil and hum.Health > 0
end

local function setupFuelCanPrompt()
	if not fuelCanModel then
		return
	end
	local anchor = fuelCanModel.PrimaryPart or fuelCanModel:FindFirstChild("Handle") :: BasePart?
	if not anchor then
		warn("[FuelServer] FuelCan has no PrimaryPart/Handle")
		return
	end

	local existingPrompt = anchor:FindFirstChild("FuelCanPrompt")
	local prompt: ProximityPrompt
	if existingPrompt and existingPrompt:IsA("ProximityPrompt") then
		prompt = existingPrompt
	else
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = "FuelCanPrompt"
		prompt.ActionText = "Ambil Jeriken"
		prompt.ObjectText = "Jeriken Bensin"
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 8
		prompt.RequiresLineOfSight = false
		prompt.Parent = anchor
	end

	prompt.Triggered:Connect(function(player: Player)
		if not isPlayerWalking(player) or not fuelCanModel then
			return
		end

		local existing = findOwnedTool(player, Config.FUEL_CAN_TOOL)
		if existing then
			local canFuel = (existing:GetAttribute("CurrentFuel") :: number?) or Config.FUEL_MAX
			fuelCanModel:SetAttribute("CurrentFuel", canFuel)
			existing:Destroy()
			fuelCanCarried = false
			setModelVisible(fuelCanModel, true)
			prompt.ActionText = "Ambil Jeriken"
			alertRemote:FireClient(player, "Jeriken diletakkan kembali.")
			return
		end

		if fuelCanCarried then
			alertRemote:FireClient(player, "Jeriken sedang dibawa pemain lain.")
			return
		end

		if not fuelCanTemplate then
			warn("[FuelServer] Missing ReplicatedStorage.StudioAssets.FuelCanTool")
			return
		end

		local clone = fuelCanTemplate:Clone()
		local curFuel = (fuelCanModel:GetAttribute("CurrentFuel") :: number?) or Config.FUEL_MAX
		local maxFuel = (fuelCanModel:GetAttribute("MaxFuel") :: number?) or Config.FUEL_MAX
		clone:SetAttribute("CurrentFuel", curFuel)
		clone:SetAttribute("MaxFuel", maxFuel)

		local backpack = player:FindFirstChildOfClass("Backpack")
		if backpack then
			clone.Parent = backpack
			local char = player.Character
			local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
			if hum then
				hum:EquipTool(clone)
			end
			fuelCanCarried = true
			setModelVisible(fuelCanModel, false)
			prompt.ActionText = "Taruh Jeriken"
			alertRemote:FireClient(player, string.format("Jeriken diambil (isi: %.0f%%).", curFuel))
		else
			clone:Destroy()
		end
	end)
end

local function setupRefillStationPrompt()
	if not refillStation then
		return
	end

	local existingPrompt = refillStation:FindFirstChild("RefillStationPrompt")
	local prompt: ProximityPrompt
	if existingPrompt and existingPrompt:IsA("ProximityPrompt") then
		prompt = existingPrompt
	else
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = "RefillStationPrompt"
		prompt.ActionText = "Isi Ulang Jeriken"
		prompt.ObjectText = "Drum Bensin"
		prompt.HoldDuration = 1.0
		prompt.MaxActivationDistance = 8
		prompt.RequiresLineOfSight = false
		prompt.Parent = refillStation
	end

	prompt.Triggered:Connect(function(player: Player)
		if not isPlayerWalking(player) then
			return
		end
		local tool = findHeldTool(player, Config.FUEL_CAN_TOOL)
		if not tool then
			alertRemote:FireClient(player, "Pegang Jeriken Bensin untuk mengisi ulang.")
			return
		end

		local maxFuel = (tool:GetAttribute("MaxFuel") :: number?) or Config.FUEL_MAX
		tool:SetAttribute("CurrentFuel", maxFuel)
		if fuelCanModel then
			fuelCanModel:SetAttribute("CurrentFuel", maxFuel)
		end
		alertRemote:FireClient(player, "Jeriken terisi penuh (100%)!")
	end)
end

local function setupFuelCapPrompt(entry: FuelMowerEntry)
	local fuelCap = entry.fuelCap
	if not fuelCap then
		return
	end

	local existingPrompt = fuelCap:FindFirstChild("FuelPourPrompt")
	local prompt: ProximityPrompt
	if existingPrompt and existingPrompt:IsA("ProximityPrompt") then
		prompt = existingPrompt
	else
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = "FuelPourPrompt"
		prompt.Enabled = true
		prompt.ActionText = "Tahan untuk Tuang Bensin"
		prompt.ObjectText = "Tangki Mower"
		prompt.HoldDuration = 4.5
		prompt.MaxActivationDistance = 8
		prompt.RequiresLineOfSight = false
		prompt.Parent = fuelCap
	end

	local mower = entry.model

	table.insert(entry.conns, prompt.PromptButtonHoldBegan:Connect(function(player: Player)
		if not isPlayerWalking(player) then
			return
		end

		local tool = findHeldTool(player, Config.FUEL_CAN_TOOL)
		if not tool then
			alertRemote:FireClient(player, "Pegang Jeriken Bensin untuk mengisi tangki.")
			return
		end

		local canFuel = (tool:GetAttribute("CurrentFuel") :: number?) or 0
		if canFuel <= 0 then
			alertRemote:FireClient(player, "Jeriken kosong! Isi ulang di drum hijau.")
			return
		end

		local mowerFuel = (mower:GetAttribute("Fuel") :: number?) or 0
		if mowerFuel >= Config.FUEL_MAX then
			alertRemote:FireClient(player, "Tangki mower sudah penuh!")
			return
		end

		entry.pouringPlayers[player] = true
		syncPouringAttribute(entry)
		task.spawn(function()
			while entry.pouringPlayers[player] do
				task.wait(POUR_STEP)
				if not entry.pouringPlayers[player] or not isPlayerWalking(player) or not mower:IsDescendantOf(workspace) then
					break
				end

				local heldTool = findHeldTool(player, Config.FUEL_CAN_TOOL)
				if not heldTool then
					break
				end

				local curCan = (heldTool:GetAttribute("CurrentFuel") :: number?) or 0
				local curMower = (mower:GetAttribute("Fuel") :: number?) or 0
				local needed = Config.FUEL_MAX - curMower

				if needed <= 0.01 then
					mower:SetAttribute("Fuel", Config.FUEL_MAX)
					alertRemote:FireClient(player, "Tangki mower penuh (100%)!")
					break
				end
				if curCan <= 0.01 then
					heldTool:SetAttribute("CurrentFuel", 0)
					alertRemote:FireClient(player, "Jeriken kosong! Isi ulang di drum hijau.")
					break
				end

				local delta = math.min(Config.FUEL_POUR_RATE * POUR_STEP, curCan, needed)
				heldTool:SetAttribute("CurrentFuel", math.max(0, curCan - delta))
				mower:SetAttribute("Fuel", math.min(Config.FUEL_MAX, curMower + delta))
			end
			entry.pouringPlayers[player] = nil
			syncPouringAttribute(entry)
		end)
	end))

	table.insert(entry.conns, prompt.PromptButtonHoldEnded:Connect(function(player: Player)
		entry.pouringPlayers[player] = nil
		syncPouringAttribute(entry)
	end))
end

local function unregisterMower(model: Model)
	local entry = mowerEntries[model]
	if not entry then
		return
	end
	table.clear(entry.pouringPlayers)
	for i = 1, #entry.conns do
		entry.conns[i]:Disconnect()
	end
	table.clear(entry.conns)
	mowerEntries[model] = nil
end

local function registerMower(inst: Instance)
	if not inst:IsA("Model") or not inst:IsDescendantOf(workspace) then
		return
	end
	if mowerEntries[inst] then
		return
	end

	local chassisInst = inst:FindFirstChild("Chassis")
	local driveSeatInst = inst:FindFirstChild("DriveSeat")
	if not (chassisInst and chassisInst:IsA("BasePart"))
		or not (driveSeatInst and driveSeatInst:IsA("VehicleSeat"))
	then
		return
	end

	local fuelCapInst = inst:FindFirstChild("FuelCap")
	local fuelGaugeInst = inst:FindFirstChild("FuelGaugeFill")
	local fuelCap = if fuelCapInst and fuelCapInst:IsA("BasePart") then fuelCapInst else nil
	local fuelGaugeFill = if fuelGaugeInst and fuelGaugeInst:IsA("BasePart") then fuelGaugeInst else nil

	local gaugeOrigSize = Vector3.new(0.62, 0.22, 0.04)
	local gaugeFullSizeX = 0.62
	if fuelGaugeFill then
		gaugeOrigSize = fuelGaugeFill.Size
		gaugeFullSizeX = (fuelGaugeFill:GetAttribute("FullSizeX") :: number?) or gaugeOrigSize.X
	end

	local entry: FuelMowerEntry = {
		model = inst,
		chassis = chassisInst,
		driveSeat = driveSeatInst,
		fuelCap = fuelCap,
		fuelGaugeFill = fuelGaugeFill,
		gaugeOrigSize = gaugeOrigSize,
		gaugeFullSizeX = gaugeFullSizeX,
		pouringPlayers = {},
		conns = {},
	}

	mowerEntries[inst] = entry

	if inst:GetAttribute("Fuel") == nil then
		inst:SetAttribute("Fuel", Config.FUEL_MAX)
	end
	if inst:GetAttribute("IsPouringFuel") == nil then
		inst:SetAttribute("IsPouringFuel", false)
	end

	table.insert(entry.conns, inst:GetAttributeChangedSignal("Fuel"):Connect(function()
		updateDiegeticGauge(entry)
	end))
	table.insert(entry.conns, inst.Destroying:Connect(function()
		unregisterMower(inst)
	end))

	updateDiegeticGauge(entry)
	setupFuelCapPrompt(entry)
end

local function watchTaggedMower(inst: Instance)
	if not inst:IsA("Model") then
		return
	end
	if inst:IsDescendantOf(workspace) then
		registerMower(inst)
	end
	if not tagWatchConns[inst] then
		tagWatchConns[inst] = inst.AncestryChanged:Connect(function()
			if inst:IsDescendantOf(workspace) then
				registerMower(inst)
			else
				unregisterMower(inst)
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
		unregisterMower(inst)
	end
end

function FuelServer.reset()
	for _, player in ipairs(Players:GetPlayers()) do
		local owned = findOwnedTool(player, Config.FUEL_CAN_TOOL)
		if owned then
			owned:Destroy()
		end
	end
	fuelCanCarried = false
	if fuelCanModel then
		fuelCanModel:SetAttribute("CurrentFuel", Config.FUEL_MAX)
		setModelVisible(fuelCanModel, true)
		local anchor = fuelCanModel.PrimaryPart or fuelCanModel:FindFirstChild("Handle")
		local prompt = if anchor then anchor:FindFirstChild("FuelCanPrompt") else nil
		if prompt and prompt:IsA("ProximityPrompt") then
			prompt.ActionText = "Ambil Jeriken"
		end
	end
	for _, entry in pairs(mowerEntries) do
		table.clear(entry.pouringPlayers)
		syncPouringAttribute(entry)
		entry.model:SetAttribute("Fuel", Config.FUEL_MAX)
		updateDiegeticGauge(entry)
	end
end

function FuelServer.init(remotesFolder: Folder)
	local mapFolder = workspace:WaitForChild(Config.MAP_NAME)
	local fc = mapFolder:FindFirstChild(Config.FUEL_CAN_MODEL)
	fuelCanModel = if fc and fc:IsA("Model") then fc else nil
	local rsPart = mapFolder:FindFirstChild(Config.FUEL_REFILL_STATION)
	refillStation = if rsPart and rsPart:IsA("BasePart") then rsPart else nil

	local studioAssets = ReplicatedStorage:FindFirstChild(Config.STUDIO_ASSETS_FOLDER)
	if studioAssets then
		local t = studioAssets:FindFirstChild(Config.FUEL_CAN_TOOL)
		if t and t:IsA("Tool") then
			fuelCanTemplate = t
		end
	end

	alertRemote = remotesFolder:WaitForChild(Config.REMOTE_MOWER_ALERT) :: RemoteEvent

	if not remotesFolder:FindFirstChild(Config.REMOTE_FUEL_ACTION) then
		local ev = Instance.new("RemoteEvent")
		ev.Name = Config.REMOTE_FUEL_ACTION
		ev.Parent = remotesFolder
	end

	setupFuelCanPrompt()
	setupRefillStationPrompt()

	for _, inst in ipairs(CollectionService:GetTagged(Config.MOWER_TAG)) do
		watchTaggedMower(inst)
	end
	CollectionService:GetInstanceAddedSignal(Config.MOWER_TAG):Connect(watchTaggedMower)
	CollectionService:GetInstanceRemovedSignal(Config.MOWER_TAG):Connect(unwatchTaggedMower)

	local defaultMower = workspace:FindFirstChild(Config.MOWER_NAME)
	if defaultMower then
		watchTaggedMower(defaultMower)
	end

	Players.PlayerRemoving:Connect(function(player: Player)
		for _, entry in pairs(mowerEntries) do
			if entry.pouringPlayers[player] then
				entry.pouringPlayers[player] = nil
				syncPouringAttribute(entry)
			end
		end
		local owned = findOwnedTool(player, Config.FUEL_CAN_TOOL)
		if owned and fuelCanModel then
			local curFuel = (owned:GetAttribute("CurrentFuel") :: number?) or Config.FUEL_MAX
			fuelCanModel:SetAttribute("CurrentFuel", curFuel)
			fuelCanCarried = false
			setModelVisible(fuelCanModel, true)
			local anchor = fuelCanModel.PrimaryPart or fuelCanModel:FindFirstChild("Handle")
			local prompt = if anchor then anchor:FindFirstChild("FuelCanPrompt") else nil
			if prompt and prompt:IsA("ProximityPrompt") then
				prompt.ActionText = "Ambil Jeriken"
			end
		end
	end)

	task.spawn(function()
		while true do
			task.wait(DRAIN_STEP)
			for _, entry in pairs(mowerEntries) do
				local mower = entry.model
				if not mower:IsDescendantOf(workspace) then
					continue
				end
				if mower:GetAttribute("EngineOn") ~= true then
					continue
				end

				local curFuel = (mower:GetAttribute("Fuel") :: number?) or 0
				if curFuel <= 0 then
					mower:SetAttribute("Fuel", 0)
					mower:SetAttribute("EngineOn", false)
					mower:SetAttribute("BladeEngaged", false)
					continue
				end

				local speed = entry.chassis.AssemblyLinearVelocity.Magnitude
				local rate = if speed >= Config.MIN_CUT_SPEED then Config.FUEL_DRAIN_MOVING else Config.FUEL_DRAIN_IDLE
				if mower:GetAttribute("BladeEngaged") == true then
					rate += Config.FUEL_DRAIN_BLADES_EXTRA
				end

				local nextFuel = math.max(0, curFuel - rate * DRAIN_STEP)
				mower:SetAttribute("Fuel", nextFuel)

				if nextFuel <= 0 then
					mower:SetAttribute("Fuel", 0)
					mower:SetAttribute("EngineOn", false)
					mower:SetAttribute("BladeEngaged", false)
					local occ = entry.driveSeat.Occupant
					if occ and occ.Parent then
						local driver = Players:GetPlayerFromCharacter(occ.Parent)
						if driver then
							alertRemote:FireClient(driver, "Bensin habis! Ambil jeriken di teras.")
						end
					end
				end
			end
		end
	end)

	local count = 0
	for _ in pairs(mowerEntries) do
		count += 1
	end
	print(string.format("[FuelServer] Initialized multi-mower (%d active in Workspace)", count))
end

return FuelServer
