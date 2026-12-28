--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local GrassGridServer = require(script.Parent:WaitForChild("GrassGridServer"))

local MowerServer = {}

local mower: Model
local chassis: BasePart
local driveSeat: VehicleSeat
local bladeDeck: BasePart
local hingeRL: HingeConstraint
local hingeRR: HingeConstraint
local steerFL: HingeConstraint
local steerFR: HingeConstraint
local grassParticles: ParticleEmitter?
local sparkParticles: ParticleEmitter?
local sidewalkPart: BasePart?
local actionRemote: RemoteEvent
local alertRemote: RemoteEvent
local initialMowerCFrame: CFrame

local function isPointOverPart(pos: Vector3, part: BasePart): boolean
	local localPos = part.CFrame:PointToObjectSpace(pos)
	local half = part.Size * 0.5
	return math.abs(localPos.X) <= half.X and math.abs(localPos.Z) <= half.Z
end

local function brakeWheels()
	hingeRL.AngularVelocity = 0
	hingeRR.AngularVelocity = 0
	steerFL.TargetAngle = 0
	steerFR.TargetAngle = 0
end

local function setChassisNetworkOwner(player: Player?)
	local ok, err = pcall(function()
		chassis:SetNetworkOwner(player)
	end)
	if not ok then
		warn("[MowerServer] Failed to set NetworkOwner:", err)
	end
end

local function applyEngineState(engineOn: boolean)
	mower:SetAttribute("EngineOn", engineOn)
	if not engineOn then
		brakeWheels()
		-- Blades stop when engine shuts off
		if mower:GetAttribute("BladeEngaged") == true then
			mower:SetAttribute("BladeEngaged", false)
		end
	end
end

local function setCuttingFeedback(cutting: boolean)
	if grassParticles then
		grassParticles.Enabled = cutting
	end
	if mower:GetAttribute("IsCutting") ~= cutting then
		mower:SetAttribute("IsCutting", cutting)
	end
end

local function setSparkFeedback(active: boolean)
	if sparkParticles then
		sparkParticles.Enabled = active
	end
	if mower:GetAttribute("SparkActive") ~= active then
		mower:SetAttribute("SparkActive", active)
	end
end

function MowerServer.resetMower()
	local occupant = driveSeat.Occupant
	if occupant then
		occupant.Sit = false
	end
	applyEngineState(false)
	setCuttingFeedback(false)
	setSparkFeedback(false)
	mower:SetAttribute("Fuel", 100)
	mower:SetAttribute("RadioOn", false)

	for _, desc in ipairs(mower:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.AssemblyLinearVelocity = Vector3.zero
			desc.AssemblyAngularVelocity = Vector3.zero
		end
	end
	if initialMowerCFrame then
		mower:PivotTo(initialMowerCFrame)
	end
end

function MowerServer.init(remotesFolder: Folder)
	mower = workspace:WaitForChild(Config.MOWER_NAME) :: Model
	initialMowerCFrame = mower:GetPivot()
	chassis = mower:WaitForChild("Chassis") :: BasePart
	driveSeat = mower:WaitForChild("DriveSeat") :: VehicleSeat
	bladeDeck = mower:WaitForChild("BladeDeck") :: BasePart

	-- Exact HingeConstraint names under Chassis (verified from Studio rig)
	hingeRL = chassis:WaitForChild("Hinge_Wheel_RL") :: HingeConstraint
	hingeRR = chassis:WaitForChild("Hinge_Wheel_RR") :: HingeConstraint
	steerFL = chassis:WaitForChild("Steer_FL") :: HingeConstraint
	steerFR = chassis:WaitForChild("Steer_FR") :: HingeConstraint

	local grassChute = mower:FindFirstChild("GrassChute")
	if grassChute then
		local attach = grassChute:FindFirstChild("ChuteAttachment")
		if attach then
			grassParticles = attach:FindFirstChild("GrassParticles") :: ParticleEmitter?
		end
	end

	local sparkAttach = bladeDeck:FindFirstChild("SparkAttachment")
	if sparkAttach then
		sparkParticles = sparkAttach:FindFirstChild("SparkParticles") :: ParticleEmitter?
	end

	local mapFolder = workspace:WaitForChild(Config.MAP_NAME)
	sidewalkPart = mapFolder:FindFirstChild(Config.SIDEWALK_NAME) :: BasePart?

	-- Ensure initial attributes & parked brake state
	local initialEngine = (mower:GetAttribute("EngineOn") :: boolean?) or false
	applyEngineState(initialEngine)
	if mower:GetAttribute("BladeEngaged") == nil then
		mower:SetAttribute("BladeEngaged", false)
	end
	if mower:GetAttribute("RadioOn") == nil then
		mower:SetAttribute("RadioOn", false)
	end
	if mower:GetAttribute("SparkActive") == nil then
		mower:SetAttribute("SparkActive", false)
	end
	brakeWheels()
	setCuttingFeedback(false)
	setSparkFeedback(false)

	mower:GetAttributeChangedSignal("EngineOn"):Connect(function()
		if mower:GetAttribute("EngineOn") ~= true then
			brakeWheels()
			if mower:GetAttribute("BladeEngaged") == true then
				mower:SetAttribute("BladeEngaged", false)
			end
			setCuttingFeedback(false)
			setSparkFeedback(false)
		end
	end)

	-- Manage NetworkOwnership & auto-brake when driver sits or exits
	driveSeat:GetPropertyChangedSignal("Occupant"):Connect(function()
		local occupant = driveSeat.Occupant
		if occupant and occupant.Parent then
			local driver = Players:GetPlayerFromCharacter(occupant.Parent)
			if driver then
				setChassisNetworkOwner(driver)
				return
			end
		end
		-- Driver exited: return ownership to server and apply brake
		setChassisNetworkOwner(nil)
		brakeWheels()
	end)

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

	-- Handle client requests (validated server-side)
	actionRemote.OnServerEvent:Connect(function(player: Player, action: string)
		local occupant = driveSeat.Occupant
		if not occupant then
			return
		end
		local character = player.Character
		if not character or occupant.Parent ~= character then
			return
		end

		if action == "ToggleEngine" then
			local cur = mower:GetAttribute("EngineOn") == true
			if not cur then
				local fuel = (mower:GetAttribute("Fuel") :: number?) or 0
				if fuel <= 0 then
					alertRemote:FireClient(player, "Bensin habis! Ambil jeriken di teras.")
					return
				end
			end
			applyEngineState(not cur)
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

	-- Mowing & sidewalk check loop
	task.spawn(function()
		local lastSidewalkWarn = 0
		while true do
			task.wait(Config.CUT_POLL_INTERVAL)
			local engineOn = mower:GetAttribute("EngineOn") == true
			local bladesOn = mower:GetAttribute("BladeEngaged") == true

			if not engineOn or not bladesOn then
				setCuttingFeedback(false)
				setSparkFeedback(false)
				continue
			end

			local deckCF = bladeDeck.CFrame
			local deckPos = deckCF.Position
			local speed = bladeDeck.AssemblyLinearVelocity.Magnitude

			-- Check sidewalk warning + sparks
			if sidewalkPart and isPointOverPart(deckPos, sidewalkPart) then
				setCuttingFeedback(false)
				setSparkFeedback(true)
				if os.clock() - lastSidewalkWarn >= 1.5 then
					lastSidewalkWarn = os.clock()
					local msg = "WARNING: Blades engaged over Sidewalk! (Spark risk)"
					warn("[MowerServer] " .. msg)
					local occupant = driveSeat.Occupant
					if occupant and occupant.Parent then
						local plr = Players:GetPlayerFromCharacter(occupant.Parent)
						if plr then
							alertRemote:FireClient(plr, msg)
						end
					end
				end
				continue
			end

			setSparkFeedback(false)

			-- Cut lawn if moving (checks full rotated BladeDeck OBB)
			local cutWidth = (mower:GetAttribute("CutWidth") :: number?) or bladeDeck.Size.X
			if speed >= Config.MIN_CUT_SPEED and GrassGridServer.isDeckOverLawn(deckCF, cutWidth, bladeDeck.Size.Z) then
				local newlyCut = GrassGridServer.cutArea(
					deckCF,
					cutWidth,
					bladeDeck.Size.Z
				)
				setCuttingFeedback(newlyCut > 0)
			else
				setCuttingFeedback(false)
			end
		end
	end)

	print("[MowerServer] Initialized and bound to Workspace.Mower")
end

return MowerServer
