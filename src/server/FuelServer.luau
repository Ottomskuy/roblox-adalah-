--!strict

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

local mower: Model
local chassis: BasePart
local driveSeat: VehicleSeat
local fuelCap: BasePart?
local fuelGaugeFill: BasePart?
local gaugeFullSizeX = 0.62
local gaugeOrigSize = Vector3.new(0.62, 0.22, 0.04)

local fuelCanModel: Model?
local refillStation: BasePart?
local fuelCanTemplate: Tool?
local alertRemote: RemoteEvent

local fuelCanCarried = false
local pouringPlayers: { [Player]: boolean } = {}

local function syncPouringAttribute()
	if mower then
		mower:SetAttribute("IsPouringFuel", next(pouringPlayers) ~= nil)
	end
end

local function getGaugeColor(ratio: number): Color3
	local r = math.clamp(ratio, 0, 1)
	if r >= 0.5 then
		return COLOR_MID:Lerp(COLOR_FULL, (r - 0.5) * 2)
	end
	return COLOR_EMPTY:Lerp(COLOR_MID, r * 2)
end

local function updateDiegeticGauge()
	if not fuelGaugeFill then
		return
	end
	local fuel = (mower:GetAttribute("Fuel") :: number?) or 0
	local ratio = math.clamp(fuel / Config.FUEL_MAX, 0, 1)

	if ratio <= 0.005 then
		fuelGaugeFill.Transparency = 1
	else
		fuelGaugeFill.Transparency = 0
		fuelGaugeFill.Size = Vector3.new(math.max(0.02, gaugeFullSizeX * ratio), gaugeOrigSize.Y, gaugeOrigSize.Z)
		fuelGaugeFill.Color = getGaugeColor(ratio)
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

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "FuelCanPrompt"
	prompt.ActionText = "Ambil Jeriken"
	prompt.ObjectText = "Jeriken Bensin"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = false
	prompt.Parent = anchor

	prompt.Triggered:Connect(function(player: Player)
		if not isPlayerWalking(player) then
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

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "RefillStationPrompt"
	prompt.ActionText = "Isi Ulang Jeriken"
	prompt.ObjectText = "Drum Bensin"
	prompt.HoldDuration = 1.0
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = false
	prompt.Parent = refillStation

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

local function setupFuelCapPrompt()
	if not fuelCap then
		return
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "FuelPourPrompt"
	prompt.Enabled = true
	prompt.ActionText = "Tahan untuk Tuang Bensin"
	prompt.ObjectText = "Tangki Mower"
	prompt.HoldDuration = 4.5
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = false
	prompt.Parent = fuelCap

	prompt.PromptButtonHoldBegan:Connect(function(player: Player)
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

		pouringPlayers[player] = true
		syncPouringAttribute()
		task.spawn(function()
			while pouringPlayers[player] do
				task.wait(POUR_STEP)
				if not pouringPlayers[player] or not isPlayerWalking(player) then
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
			pouringPlayers[player] = nil
			syncPouringAttribute()
		end)
	end)

	prompt.PromptButtonHoldEnded:Connect(function(player: Player)
		pouringPlayers[player] = nil
		syncPouringAttribute()
	end)
end

function FuelServer.reset()
	table.clear(pouringPlayers)
	syncPouringAttribute()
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
	if mower then
		mower:SetAttribute("Fuel", Config.FUEL_MAX)
	end
	updateDiegeticGauge()
end

function FuelServer.init(remotesFolder: Folder)
	mower = workspace:WaitForChild(Config.MOWER_NAME) :: Model
	chassis = mower:WaitForChild("Chassis") :: BasePart
	driveSeat = mower:WaitForChild("DriveSeat") :: VehicleSeat
	fuelCap = mower:FindFirstChild("FuelCap") :: BasePart?
	fuelGaugeFill = mower:FindFirstChild("FuelGaugeFill") :: BasePart?

	if fuelGaugeFill then
		gaugeOrigSize = fuelGaugeFill.Size
		gaugeFullSizeX = (fuelGaugeFill:GetAttribute("FullSizeX") :: number?) or gaugeOrigSize.X
	end

	local mapFolder = workspace:WaitForChild(Config.MAP_NAME)
	fuelCanModel = mapFolder:FindFirstChild(Config.FUEL_CAN_MODEL) :: Model?
	refillStation = mapFolder:FindFirstChild(Config.FUEL_REFILL_STATION) :: BasePart?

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

	if mower:GetAttribute("Fuel") == nil then
		mower:SetAttribute("Fuel", Config.FUEL_MAX)
	end
	if mower:GetAttribute("IsPouringFuel") == nil then
		mower:SetAttribute("IsPouringFuel", false)
	end

	mower:GetAttributeChangedSignal("Fuel"):Connect(updateDiegeticGauge)
	updateDiegeticGauge()

	setupFuelCanPrompt()
	setupRefillStationPrompt()
	setupFuelCapPrompt()

	Players.PlayerRemoving:Connect(function(player: Player)
		pouringPlayers[player] = nil
		syncPouringAttribute()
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

			local speed = chassis.AssemblyLinearVelocity.Magnitude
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
				local occ = driveSeat.Occupant
				if occ and occ.Parent then
					local driver = Players:GetPlayerFromCharacter(occ.Parent)
					if driver then
						alertRemote:FireClient(driver, "Bensin habis! Ambil jeriken di teras.")
					end
				end
			end
		end
	end)

	print("[FuelServer] Initialized (S112-1)")
end

return FuelServer
