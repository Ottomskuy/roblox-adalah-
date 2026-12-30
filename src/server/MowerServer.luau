--!strict

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local GrassGridServer = require(script.Parent:WaitForChild("GrassGridServer"))

local MowerServer = {}

type MowerEntry = {
	model: Model,
	chassis: BasePart,
	driveSeat: VehicleSeat,
	bladeDeck: BasePart,
	hingeRL: HingeConstraint,
	hingeRR: HingeConstraint,
	steerFL: HingeConstraint,
	steerFR: HingeConstraint,
	grassParticles: ParticleEmitter?,
	sparkParticles: ParticleEmitter?,
	exhaustSmoke: ParticleEmitter?,
	initialCFrame: CFrame,
	lastSidewalkWarn: number,
	conns: { RBXScriptConnection },
}

local mowersByModel: { [Model]: MowerEntry } = {}
local mowersBySeat: { [VehicleSeat]: MowerEntry } = {}
local tagWatchConns: { [Instance]: RBXScriptConnection } = {}

local sidewalkPart: BasePart? = nil
local actionRemote: RemoteEvent
local alertRemote: RemoteEvent

local function isPointOverPart(pos: Vector3, part: BasePart): boolean
	local localPos = part.CFrame:PointToObjectSpace(pos)
	local half = part.Size * 0.5
	return math.abs(localPos.X) <= half.X and math.abs(localPos.Z) <= half.Z
end

local function brakeWheels(entry: MowerEntry)
	entry.hingeRL.AngularVelocity = 0
	entry.hingeRR.AngularVelocity = 0
	entry.steerFL.TargetAngle = 0
	entry.steerFR.TargetAngle = 0
end

local function setChassisNetworkOwner(entry: MowerEntry, player: Player?)
	local ok, err = pcall(function()
		entry.chassis:SetNetworkOwner(player)
	end)
	if not ok then
		warn("[MowerServer] Failed to set NetworkOwner on", entry.model.Name, ":", err)
	end
end

local function syncExhaustSmoke(entry: MowerEntry)
	local smoke = entry.exhaustSmoke
	if not smoke then
		return
	end
	local engineOn = entry.model:GetAttribute("EngineOn") == true
	local fuel = (entry.model:GetAttribute("Fuel") :: number?) or Config.FUEL_MAX
	smoke.Enabled = engineOn
	smoke.Rate = if fuel <= Config.FUEL_LOW_THRESHOLD then 14 else 7
end

local function applyEngineState(entry: MowerEntry, engineOn: boolean)
	entry.model:SetAttribute("EngineOn", engineOn)
	if not engineOn then
		brakeWheels(entry)
		if entry.model:GetAttribute("BladeEngaged") == true then
			entry.model:SetAttribute("BladeEngaged", false)
		end
	end
	syncExhaustSmoke(entry)
end

local function setCuttingFeedback(entry: MowerEntry, cutting: boolean)
	if entry.grassParticles then
		entry.grassParticles.Enabled = cutting
	end
	if entry.model:GetAttribute("IsCutting") ~= cutting then
		entry.model:SetAttribute("IsCutting", cutting)
	end
end

local function setSparkFeedback(entry: MowerEntry, active: boolean)
	if entry.sparkParticles then
		entry.sparkParticles.Enabled = active
	end
	if entry.model:GetAttribute("SparkActive") ~= active then
		entry.model:SetAttribute("SparkActive", active)
	end
end

local function resetEntry(entry: MowerEntry)
	local occupant = entry.driveSeat.Occupant
	if occupant then
		occupant.Sit = false
	end
	applyEngineState(entry, false)
	setCuttingFeedback(entry, false)
	setSparkFeedback(entry, false)
	entry.model:SetAttribute("Fuel", Config.FUEL_MAX)
	entry.model:SetAttribute("RadioOn", false)
	syncExhaustSmoke(entry)
	setChassisNetworkOwner(entry, nil)
	brakeWheels(entry)

	for _, desc in ipairs(entry.model:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.AssemblyLinearVelocity = Vector3.zero
			desc.AssemblyAngularVelocity = Vector3.zero
		end
	end
	entry.model:PivotTo(entry.initialCFrame)
end

function MowerServer.resetAllMowers()
	for _, entry in pairs(mowersByModel) do
		if entry.model:IsDescendantOf(workspace) then
			resetEntry(entry)
		end
	end
end

function MowerServer.resetMower()
	MowerServer.resetAllMowers()
end

local function unregisterMower(model: Model)
	local entry = mowersByModel[model]
	if not entry then
		return
	end
	for i = 1, #entry.conns do
		entry.conns[i]:Disconnect()
	end
	table.clear(entry.conns)
	mowersBySeat[entry.driveSeat] = nil
	mowersByModel[model] = nil
end

local function registerMower(inst: Instance)
	if not inst:IsA("Model") or not inst:IsDescendantOf(workspace) then
		return
	end
	if mowersByModel[inst] then
		return
	end

	local chassisInst = inst:FindFirstChild("Chassis")
	local driveSeatInst = inst:FindFirstChild("DriveSeat")
	local bladeDeckInst = inst:FindFirstChild("BladeDeck")
	if not (chassisInst and chassisInst:IsA("BasePart"))
		or not (driveSeatInst and driveSeatInst:IsA("VehicleSeat"))
		or not (bladeDeckInst and bladeDeckInst:IsA("BasePart"))
	then
		warn("[MowerServer] Skipping incomplete mower:", inst:GetFullName())
		return
	end

	local hingeRLInst = chassisInst:FindFirstChild("Hinge_Wheel_RL")
	local hingeRRInst = chassisInst:FindFirstChild("Hinge_Wheel_RR")
	local steerFLInst = chassisInst:FindFirstChild("Steer_FL")
	local steerFRInst = chassisInst:FindFirstChild("Steer_FR")
	if not (hingeRLInst and hingeRLInst:IsA("HingeConstraint"))
		or not (hingeRRInst and hingeRRInst:IsA("HingeConstraint"))
		or not (steerFLInst and steerFLInst:IsA("HingeConstraint"))
		or not (steerFRInst and steerFRInst:IsA("HingeConstraint"))
	then
		warn("[MowerServer] Skipping mower missing HingeConstraints:", inst:GetFullName())
		return
	end

	local grassParticles: ParticleEmitter? = nil
	local grassChute = inst:FindFirstChild("GrassChute")
	if grassChute then
		local attach = grassChute:FindFirstChild("ChuteAttachment")
		if attach then
			local pe = attach:FindFirstChild("GrassParticles")
			if pe and pe:IsA("ParticleEmitter") then
				grassParticles = pe
			end
		end
	end

	local sparkParticles: ParticleEmitter? = nil
	local sparkAttach = bladeDeckInst:FindFirstChild("SparkAttachment")
	if sparkAttach then
		local pe = sparkAttach:FindFirstChild("SparkParticles")
		if pe and pe:IsA("ParticleEmitter") then
			sparkParticles = pe
		end
	end

	local exhaustSmoke: ParticleEmitter? = nil
	local exhaustAtt = chassisInst:FindFirstChild("ExhaustAttachment")
	if exhaustAtt then
		local pe = exhaustAtt:FindFirstChild("ExhaustSmoke")
		if pe and pe:IsA("ParticleEmitter") then
			exhaustSmoke = pe
		end
	end

	local entry: MowerEntry = {
		model = inst,
		chassis = chassisInst,
		driveSeat = driveSeatInst,
		bladeDeck = bladeDeckInst,
		hingeRL = hingeRLInst,
		hingeRR = hingeRRInst,
		steerFL = steerFLInst,
		steerFR = steerFRInst,
		grassParticles = grassParticles,
		sparkParticles = sparkParticles,
		exhaustSmoke = exhaustSmoke,
		initialCFrame = inst:GetPivot(),
		lastSidewalkWarn = 0,
		conns = {},
	}

	mowersByModel[inst] = entry
	mowersBySeat[driveSeatInst] = entry

	local initialEngine = (inst:GetAttribute("EngineOn") :: boolean?) or false
	applyEngineState(entry, initialEngine)
	if inst:GetAttribute("BladeEngaged") == nil then
		inst:SetAttribute("BladeEngaged", false)
	end
	if inst:GetAttribute("RadioOn") == nil then
		inst:SetAttribute("RadioOn", false)
	end
	if inst:GetAttribute("SparkActive") == nil then
		inst:SetAttribute("SparkActive", false)
	end
	if inst:GetAttribute("Fuel") == nil then
		inst:SetAttribute("Fuel", Config.FUEL_MAX)
	end
	brakeWheels(entry)
	setCuttingFeedback(entry, false)
	setSparkFeedback(entry, false)
	syncExhaustSmoke(entry)

	table.insert(entry.conns, inst:GetAttributeChangedSignal("EngineOn"):Connect(function()
		if inst:GetAttribute("EngineOn") ~= true then
			brakeWheels(entry)
			if inst:GetAttribute("BladeEngaged") == true then
				inst:SetAttribute("BladeEngaged", false)
			end
			setCuttingFeedback(entry, false)
			setSparkFeedback(entry, false)
		end
		syncExhaustSmoke(entry)
	end))

	table.insert(entry.conns, inst:GetAttributeChangedSignal("Fuel"):Connect(function()
		syncExhaustSmoke(entry)
	end))

	table.insert(entry.conns, driveSeatInst:GetPropertyChangedSignal("Occupant"):Connect(function()
		local occupant = driveSeatInst.Occupant
		if occupant and occupant.Parent then
			local driver = Players:GetPlayerFromCharacter(occupant.Parent)
			if driver then
				setChassisNetworkOwner(entry, driver)
				return
			end
		end
		setChassisNetworkOwner(entry, nil)
		brakeWheels(entry)
	end))

	table.insert(entry.conns, inst.Destroying:Connect(function()
		unregisterMower(inst)
	end))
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

local function findEntryForPlayer(player: Player): MowerEntry?
	local char = player.Character
	if not char then
		return nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum then
		return nil
	end
	local seat = hum.SeatPart
	if not seat or not seat:IsA("VehicleSeat") then
		return nil
	end
	local entry = mowersBySeat[seat]
	if entry and entry.driveSeat.Occupant == hum then
		return entry
	end
	return nil
end

function MowerServer.init(remotesFolder: Folder)
	local mapFolder = workspace:WaitForChild(Config.MAP_NAME)
	local sw = mapFolder:FindFirstChild(Config.SIDEWALK_NAME)
	sidewalkPart = if sw and sw:IsA("BasePart") then sw else nil

	-- Remotes
	actionRemote = remotesFolder:FindFirstChild(Config.REMOTE_MOWER_ACTION) :: RemoteEvent
	if not actionRemote then
		actionRemote = Instance.new("RemoteEvent")
		actionRemote.Name = Config.REMOTE_MOWER_ACTION
		actionRemote.Parent = remotesFolder
	end

	alertRemote = remotesFolder:FindFirstChild(Config.REMOTE_MOWER_ALERT) :: RemoteEvent
	if not alertRemote then
		alertRemote = Instance.new("RemoteEvent")
		alertRemote.Name = Config.REMOTE_MOWER_ALERT
		alertRemote.Parent = remotesFolder
	end

	-- Register all tagged mowers in Workspace (ignore ReplicatedStorage templates)
	for _, inst in ipairs(CollectionService:GetTagged(Config.MOWER_TAG)) do
		watchTaggedMower(inst)
	end
	CollectionService:GetInstanceAddedSignal(Config.MOWER_TAG):Connect(watchTaggedMower)
	CollectionService:GetInstanceRemovedSignal(Config.MOWER_TAG):Connect(unwatchTaggedMower)

	local defaultMower = workspace:FindFirstChild(Config.MOWER_NAME)
	if defaultMower then
		watchTaggedMower(defaultMower)
	end

	-- Server-authoritative routing by player's current DriveSeat
	actionRemote.OnServerEvent:Connect(function(player: Player, action: string)
		local entry = findEntryForPlayer(player)
		if not entry then
			return
		end
		local mower = entry.model

		if action == "ToggleEngine" then
			local cur = mower:GetAttribute("EngineOn") == true
			if not cur then
				local fuel = (mower:GetAttribute("Fuel") :: number?) or 0
				if fuel <= 0 then
					alertRemote:FireClient(player, "Bensin habis! Ambil jeriken di teras.")
					return
				end
			end
			applyEngineState(entry, not cur)
		elseif action == "ToggleBlades" then
			if mower:GetAttribute("EngineOn") ~= true then
				alertRemote:FireClient(player, "Engine is OFF. Hold [E] to start.")
				return
			end
			local cur = mower:GetAttribute("BladeEngaged") == true
			mower:SetAttribute("BladeEngaged", not cur)
		elseif action == "ToggleRadio" then
			local cur = mower:GetAttribute("RadioOn") == true
			mower:SetAttribute("RadioOn", not cur)
		end
	end)

	-- Independent mowing & sidewalk check loop for all active mowers
	task.spawn(function()
		while true do
			task.wait(Config.CUT_POLL_INTERVAL)
			for _, entry in pairs(mowersByModel) do
				local mower = entry.model
				if not mower:IsDescendantOf(workspace) then
					continue
				end

				local engineOn = mower:GetAttribute("EngineOn") == true
				local bladesOn = mower:GetAttribute("BladeEngaged") == true

				if not engineOn or not bladesOn then
					setCuttingFeedback(entry, false)
					setSparkFeedback(entry, false)
					continue
				end

				local deckCF = entry.bladeDeck.CFrame
				local deckPos = deckCF.Position
				local speed = entry.bladeDeck.AssemblyLinearVelocity.Magnitude

				if sidewalkPart and isPointOverPart(deckPos, sidewalkPart) then
					setCuttingFeedback(entry, false)
					setSparkFeedback(entry, true)
					if os.clock() - entry.lastSidewalkWarn >= 1.5 then
						entry.lastSidewalkWarn = os.clock()
						local msg = "WARNING: Blades engaged over Sidewalk! (Spark risk)"
						warn("[MowerServer] " .. msg)
						local occupant = entry.driveSeat.Occupant
						if occupant and occupant.Parent then
							local plr = Players:GetPlayerFromCharacter(occupant.Parent)
							if plr then
								alertRemote:FireClient(plr, msg)
							end
						end
					end
					continue
				end

				setSparkFeedback(entry, false)

				local cutWidth = (mower:GetAttribute("CutWidth") :: number?) or entry.bladeDeck.Size.X
				if speed >= Config.MIN_CUT_SPEED and GrassGridServer.isDeckOverLawn(deckCF, cutWidth, entry.bladeDeck.Size.Z) then
					local driver: Player? = nil
					local occ = entry.driveSeat.Occupant
					if occ and occ.Parent then
						driver = Players:GetPlayerFromCharacter(occ.Parent)
					end
					local newlyCut = GrassGridServer.cutArea(
						deckCF,
						cutWidth,
						entry.bladeDeck.Size.Z,
						driver
					)
					setCuttingFeedback(entry, newlyCut > 0)
				else
					setCuttingFeedback(entry, false)
				end
			end
		end
	end)

	local count = 0
	for _ in pairs(mowersByModel) do
		count += 1
	end
	print(string.format("[MowerServer] Initialized multi-mower (%d active in Workspace)", count))
end

return MowerServer
