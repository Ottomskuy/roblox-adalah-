--!strict

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local GrassGridServer = require(script.Parent:WaitForChild("GrassGridServer"))

local MowerServer = {}

type MowerState = {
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
	initialCFrame: CFrame,
	lastSidewalkWarn: number,
	connections: { RBXScriptConnection },
}

local mowers: { [Model]: MowerState } = {}
local ancestryConns: { [Instance]: RBXScriptConnection } = {}
local sidewalkPart: BasePart?
local actionRemote: RemoteEvent
local alertRemote: RemoteEvent

local function isPointOverPart(pos: Vector3, part: BasePart): boolean
	local localPos = part.CFrame:PointToObjectSpace(pos)
	local half = part.Size * 0.5
	return math.abs(localPos.X) <= half.X and math.abs(localPos.Z) <= half.Z
end

local function findTaggedMowerAncestor(inst: Instance?): Model?
	local cur: Instance? = inst
	while cur and cur ~= workspace do
		if cur:IsA("Model") and CollectionService:HasTag(cur, Config.MOWER_TAG) then
			return cur
		end
		cur = cur.Parent
	end
	return nil
end

local function brakeWheels(state: MowerState)
	state.hingeRL.AngularVelocity = 0
	state.hingeRR.AngularVelocity = 0
	state.steerFL.TargetAngle = 0
	state.steerFR.TargetAngle = 0
end

local function setChassisNetworkOwner(state: MowerState, player: Player?)
	local ok, err = pcall(function()
		state.chassis:SetNetworkOwner(player)
	end)
	if not ok then
		warn("[MowerServer] Failed to set NetworkOwner on " .. state.model.Name .. ":", err)
	end
end

local function setCuttingFeedback(state: MowerState, cutting: boolean)
	if state.grassParticles then
		state.grassParticles.Enabled = cutting
	end
	if state.model:GetAttribute("IsCutting") ~= cutting then
		state.model:SetAttribute("IsCutting", cutting)
	end
end

local function setSparkFeedback(state: MowerState, active: boolean)
	if state.sparkParticles then
		state.sparkParticles.Enabled = active
	end
	if state.model:GetAttribute("SparkActive") ~= active then
		state.model:SetAttribute("SparkActive", active)
	end
end

local function applyEngineState(state: MowerState, engineOn: boolean)
	state.model:SetAttribute("EngineOn", engineOn)
	if not engineOn then
		brakeWheels(state)
		if state.model:GetAttribute("BladeEngaged") == true then
			state.model:SetAttribute("BladeEngaged", false)
		end
		setCuttingFeedback(state, false)
		setSparkFeedback(state, false)
	end
end

local function unregisterMower(inst: Instance)
	if not inst:IsA("Model") then
		return
	end
	local state = mowers[inst]
	if not state then
		return
	end
	for i = 1, #state.connections do
		state.connections[i]:Disconnect()
	end
	table.clear(state.connections)
	mowers[inst] = nil
	print("[MowerServer] Unregistered mower:", inst.Name)
end

local function registerMower(inst: Instance)
	if not inst:IsA("Model") or mowers[inst] then
		return
	end
	if not inst:IsDescendantOf(workspace) then
		return
	end

	local chassis = inst:FindFirstChild("Chassis") :: BasePart?
	local driveSeat = inst:FindFirstChild("DriveSeat") :: VehicleSeat?
	local bladeDeck = inst:FindFirstChild("BladeDeck") :: BasePart?
	if not chassis or not driveSeat or not bladeDeck then
		warn("[MowerServer] Skipping tagged Mower missing Chassis/DriveSeat/BladeDeck:", inst:GetFullName())
		return
	end

	local hingeRL = chassis:FindFirstChild("Hinge_Wheel_RL") :: HingeConstraint?
	local hingeRR = chassis:FindFirstChild("Hinge_Wheel_RR") :: HingeConstraint?
	local steerFL = chassis:FindFirstChild("Steer_FL") :: HingeConstraint?
	local steerFR = chassis:FindFirstChild("Steer_FR") :: HingeConstraint?
	if not hingeRL or not hingeRR or not steerFL or not steerFR then
		warn("[MowerServer] Skipping tagged Mower missing HingeConstraints:", inst:GetFullName())
		return
	end

	local grassParticles: ParticleEmitter? = nil
	local grassChute = inst:FindFirstChild("GrassChute")
	if grassChute then
		local attach = grassChute:FindFirstChild("ChuteAttachment")
		if attach then
			grassParticles = attach:FindFirstChild("GrassParticles") :: ParticleEmitter?
		end
	end

	local sparkParticles: ParticleEmitter? = nil
	local sparkAttach = bladeDeck:FindFirstChild("SparkAttachment")
	if sparkAttach then
		sparkParticles = sparkAttach:FindFirstChild("SparkParticles") :: ParticleEmitter?
	end

	local state: MowerState = {
		model = inst,
		chassis = chassis,
		driveSeat = driveSeat,
		bladeDeck = bladeDeck,
		hingeRL = hingeRL,
		hingeRR = hingeRR,
		steerFL = steerFL,
		steerFR = steerFR,
		grassParticles = grassParticles,
		sparkParticles = sparkParticles,
		initialCFrame = inst:GetPivot(),
		lastSidewalkWarn = 0,
		connections = {},
	}

	mowers[inst] = state

	-- Ensure default attributes
	local initialEngine = (inst:GetAttribute("EngineOn") :: boolean?) or false
	if inst:GetAttribute("BladeEngaged") == nil then
		inst:SetAttribute("BladeEngaged", false)
	end
	if inst:GetAttribute("Fuel") == nil then
		inst:SetAttribute("Fuel", Config.FUEL_MAX)
	end
	if inst:GetAttribute("RadioOn") == nil then
		inst:SetAttribute("RadioOn", false)
	end
	if inst:GetAttribute("SparkActive") == nil then
		inst:SetAttribute("SparkActive", false)
	end
	if inst:GetAttribute("IsCutting") == nil then
		inst:SetAttribute("IsCutting", false)
	end
	applyEngineState(state, initialEngine)
	brakeWheels(state)
	setCuttingFeedback(state, false)
	setSparkFeedback(state, false)

	table.insert(state.connections, inst:GetAttributeChangedSignal("EngineOn"):Connect(function()
		if inst:GetAttribute("EngineOn") ~= true then
			brakeWheels(state)
			if inst:GetAttribute("BladeEngaged") == true then
				inst:SetAttribute("BladeEngaged", false)
			end
			setCuttingFeedback(state, false)
			setSparkFeedback(state, false)
		end
	end))

	table.insert(state.connections, driveSeat:GetPropertyChangedSignal("Occupant"):Connect(function()
		local occupant = driveSeat.Occupant
		if occupant and occupant.Parent then
			occupant:UnequipTools()
			local driver = Players:GetPlayerFromCharacter(occupant.Parent)
			if driver then
				setChassisNetworkOwner(state, driver)
				return
			end
		end
		setChassisNetworkOwner(state, nil)
		brakeWheels(state)
	end))

	table.insert(state.connections, inst.Destroying:Connect(function()
		unregisterMower(inst)
	end))

	print("[MowerServer] Registered mower:", inst.Name)
end

local function resetSingleMower(state: MowerState)
	local occupant = state.driveSeat.Occupant
	if occupant then
		occupant.Sit = false
	end
	applyEngineState(state, false)
	setCuttingFeedback(state, false)
	setSparkFeedback(state, false)
	state.model:SetAttribute("Fuel", Config.FUEL_MAX)
	state.model:SetAttribute("RadioOn", false)
	state.lastSidewalkWarn = 0

	for _, desc in ipairs(state.model:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.AssemblyLinearVelocity = Vector3.zero
			desc.AssemblyAngularVelocity = Vector3.zero
		end
	end
	state.model:PivotTo(state.initialCFrame)
	setChassisNetworkOwner(state, nil)
end

function MowerServer.resetAllMowers()
	for _, state in pairs(mowers) do
		resetSingleMower(state)
	end
end

-- Backwards-compatible alias
function MowerServer.resetMower()
	MowerServer.resetAllMowers()
end

function MowerServer.getMowerStates(): { [Model]: MowerState }
	return mowers
end

function MowerServer.init(remotesFolder: Folder)
	local mapFolder = workspace:WaitForChild(Config.MAP_NAME)
	sidewalkPart = mapFolder:FindFirstChild(Config.SIDEWALK_NAME) :: BasePart?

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

	-- Register existing & future tagged mowers (ignoring templates outside Workspace)
	for _, inst in ipairs(CollectionService:GetTagged(Config.MOWER_TAG)) do
		watchTaggedMower(inst)
	end
	CollectionService:GetInstanceAddedSignal(Config.MOWER_TAG):Connect(watchTaggedMower)
	CollectionService:GetInstanceRemovedSignal(Config.MOWER_TAG):Connect(unwatchTaggedMower)

	-- Server-authoritative routing strictly via sender's Humanoid.SeatPart -> tagged Mower ancestor
	actionRemote.OnServerEvent:Connect(function(player: Player, action: string)
		local character = player.Character
		if not character then
			return
		end
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not humanoid then
			return
		end
		local seatPart = humanoid.SeatPart
		if not seatPart or seatPart.Name ~= "DriveSeat" then
			return
		end

		local mowerModel = findTaggedMowerAncestor(seatPart)
		if not mowerModel then
			return
		end
		local state = mowers[mowerModel]
		if not state or state.driveSeat ~= seatPart then
			return
		end

		if action == "ToggleEngine" then
			local cur = mowerModel:GetAttribute("EngineOn") == true
			if not cur then
				local fuel = (mowerModel:GetAttribute("Fuel") :: number?) or 0
				if fuel <= 0 then
					alertRemote:FireClient(player, "Bensin habis! Ambil jeriken di teras.")
					return
				end
			end
			applyEngineState(state, not cur)
		elseif action == "ToggleBlades" then
			if mowerModel:GetAttribute("EngineOn") ~= true then
				alertRemote:FireClient(player, "Engine is OFF. Hold [E] to start.")
				return
			end
			local cur = mowerModel:GetAttribute("BladeEngaged") == true
			mowerModel:SetAttribute("BladeEngaged", not cur)
		elseif action == "ToggleRadio" then
			local cur = mowerModel:GetAttribute("RadioOn") == true
			mowerModel:SetAttribute("RadioOn", not cur)
		end
	end)

	-- Independent mowing & sidewalk check loop across all registered mowers
	task.spawn(function()
		while true do
			task.wait(Config.CUT_POLL_INTERVAL)
			local now = os.clock()

			for _, state in pairs(mowers) do
				local mowerModel = state.model
				local engineOn = mowerModel:GetAttribute("EngineOn") == true
				local bladesOn = mowerModel:GetAttribute("BladeEngaged") == true

				if not engineOn or not bladesOn then
					setCuttingFeedback(state, false)
					setSparkFeedback(state, false)
					continue
				end

				local deckCF = state.bladeDeck.CFrame
				local deckPos = deckCF.Position
				local speed = state.bladeDeck.AssemblyLinearVelocity.Magnitude

				-- Check sidewalk warning + sparks
				if sidewalkPart and isPointOverPart(deckPos, sidewalkPart) then
					setCuttingFeedback(state, false)
					setSparkFeedback(state, true)
					if now - state.lastSidewalkWarn >= 1.5 then
						state.lastSidewalkWarn = now
						local msg = "WARNING: Blades engaged over Sidewalk! (Spark risk)"
						warn("[MowerServer] [" .. mowerModel.Name .. "] " .. msg)
						local occupant = state.driveSeat.Occupant
						if occupant and occupant.Parent then
							local plr = Players:GetPlayerFromCharacter(occupant.Parent)
							if plr then
								alertRemote:FireClient(plr, msg)
							end
						end
					end
					continue
				end

				setSparkFeedback(state, false)

				-- Cut lawn if moving (checks full rotated BladeDeck OBB)
				local cutWidth = (mowerModel:GetAttribute("CutWidth") :: number?) or state.bladeDeck.Size.X
				if speed >= Config.MIN_CUT_SPEED and GrassGridServer.isDeckOverLawn(deckCF, cutWidth, state.bladeDeck.Size.Z) then
					local newlyCut = GrassGridServer.cutArea(deckCF, cutWidth, state.bladeDeck.Size.Z)
					setCuttingFeedback(state, newlyCut > 0)
				else
					setCuttingFeedback(state, false)
				end
			end
		end
	end)

	print("[MowerServer] Initialized multi-mower system (tag=" .. Config.MOWER_TAG .. ")")
end

return MowerServer
