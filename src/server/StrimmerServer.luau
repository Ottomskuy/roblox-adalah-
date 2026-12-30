--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local GrassGridServer = require(script.Parent:WaitForChild("GrassGridServer"))

local StrimmerServer = {}

local strimmerPickup: Model?
local strimmerTemplate: Tool?
local strimmerCutRemote: RemoteEvent
local alertRemote: RemoteEvent

local strimmerCarried = false
local lastCutTime: { [Player]: number } = {}

local function setModelVisible(model: Model, visible: boolean)
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.Transparency = if visible then 0 else 1
			desc.CanCollide = visible
		end
	end
end

local function findHeldStrimmer(player: Player): Tool?
	local char = player.Character
	if not char then
		return nil
	end
	local tool = char:FindFirstChild(Config.STRIMMER_TOOL)
	if tool and tool:IsA("Tool") then
		return tool
	end
	return nil
end

local function findOwnedStrimmer(player: Player): Tool?
	local held = findHeldStrimmer(player)
	if held then
		return held
	end
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		local tool = backpack:FindFirstChild(Config.STRIMMER_TOOL)
		if tool and tool:IsA("Tool") then
			return tool
		end
	end
	return nil
end

local function getTrimParticles(tool: Tool): ParticleEmitter?
	local cutter = tool:FindFirstChild("CutterHead")
	if not cutter then
		return nil
	end
	local attach = cutter:FindFirstChild("TrimAttachment")
	if not attach then
		return nil
	end
	local emitter = attach:FindFirstChild("TrimParticles")
	if emitter and emitter:IsA("ParticleEmitter") then
		return emitter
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

local function setupPickupPrompt()
	if not strimmerPickup then
		return
	end
	local anchor = strimmerPickup.PrimaryPart or strimmerPickup:FindFirstChild("Shaft") :: BasePart?
	if not anchor then
		warn("[StrimmerServer] StrimmerPickup has no PrimaryPart/Shaft")
		return
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "StrimmerPickupPrompt"
	prompt.ActionText = "Ambil Strimmer"
	prompt.ObjectText = "String Trimmer"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = false
	prompt.Parent = anchor

	prompt.Triggered:Connect(function(player: Player)
		if not isPlayerWalking(player) then
			return
		end

		local existing = findOwnedStrimmer(player)
		if existing then
			existing:Destroy()
			strimmerCarried = false
			setModelVisible(strimmerPickup, true)
			prompt.ActionText = "Ambil Strimmer"
			alertRemote:FireClient(player, "Strimmer diletakkan kembali.")
			return
		end

		if strimmerCarried then
			alertRemote:FireClient(player, "Strimmer sedang dipakai pemain lain.")
			return
		end

		if not strimmerTemplate then
			warn("[StrimmerServer] Missing ReplicatedStorage.StudioAssets.StrimmerTool")
			return
		end

		local clone = strimmerTemplate:Clone()
		local emitter = getTrimParticles(clone)
		if emitter then
			emitter.Enabled = false
		end

		local backpack = player:FindFirstChildOfClass("Backpack")
		if backpack then
			clone.Parent = backpack
			local char = player.Character
			local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
			if hum then
				hum:EquipTool(clone)
			end
			strimmerCarried = true
			setModelVisible(strimmerPickup, false)
			prompt.ActionText = "Taruh Strimmer"
			alertRemote:FireClient(player, "Strimmer diambil! Tahan Klik Kiri di atas rumput.")
		else
			clone:Destroy()
		end
	end)
end

function StrimmerServer.reset()
	table.clear(lastCutTime)
	for _, player in ipairs(Players:GetPlayers()) do
		local owned = findOwnedStrimmer(player)
		if owned then
			owned:Destroy()
		end
	end
	strimmerCarried = false
	if strimmerPickup then
		setModelVisible(strimmerPickup, true)
		local anchor = strimmerPickup.PrimaryPart or strimmerPickup:FindFirstChild("Shaft")
		local prompt = if anchor then anchor:FindFirstChild("StrimmerPickupPrompt") else nil
		if prompt and prompt:IsA("ProximityPrompt") then
			prompt.ActionText = "Ambil Strimmer"
		end
	end
end

function StrimmerServer.init(remotesFolder: Folder)
	local mapFolder = workspace:WaitForChild(Config.MAP_NAME)
	strimmerPickup = mapFolder:FindFirstChild(Config.STRIMMER_PICKUP_MODEL) :: Model?

	local studioAssets = ReplicatedStorage:FindFirstChild(Config.STUDIO_ASSETS_FOLDER)
	if studioAssets then
		local t = studioAssets:FindFirstChild(Config.STRIMMER_TOOL)
		if t and t:IsA("Tool") then
			strimmerTemplate = t
		end
	end

	alertRemote = remotesFolder:WaitForChild(Config.REMOTE_MOWER_ALERT) :: RemoteEvent

	strimmerCutRemote = remotesFolder:FindFirstChild(Config.REMOTE_STRIMMER_CUT) :: RemoteEvent
	if not strimmerCutRemote then
		strimmerCutRemote = Instance.new("RemoteEvent")
		strimmerCutRemote.Name = Config.REMOTE_STRIMMER_CUT
		strimmerCutRemote.Parent = remotesFolder
	end

	strimmerCutRemote.OnServerEvent:Connect(function(player: Player, targetPos: any, isActive: any)
		local tool = findHeldStrimmer(player)
		if not tool then
			return
		end
		local emitter = getTrimParticles(tool)

		if isActive ~= true then
			if emitter then
				emitter.Enabled = false
			end
			return
		end

		if typeof(targetPos) ~= "Vector3" or not isPlayerWalking(player) then
			if emitter then
				emitter.Enabled = false
			end
			return
		end

		local char = player.Character
		local root = if char then char:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
		if not root then
			return
		end

		if (root.Position - targetPos).Magnitude > (Config.STRIMMER_RANGE + 3.5) then
			if emitter then
				emitter.Enabled = false
			end
			return
		end

		local now = os.clock()
		local prev = lastCutTime[player] or 0
		if (now - prev) < (Config.STRIMMER_CUT_INTERVAL * 0.75) then
			return
		end
		lastCutTime[player] = now

		local stripeDir = GrassGridServer.getStripeForDirection(root.CFrame.LookVector)
		local newlyCut = GrassGridServer.cutCircle(targetPos, Config.STRIMMER_RADIUS, stripeDir, player)
		if emitter then
			emitter.Enabled = (newlyCut > 0)
		end
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		lastCutTime[player] = nil
		local owned = findOwnedStrimmer(player)
		if owned and strimmerPickup then
			strimmerCarried = false
			setModelVisible(strimmerPickup, true)
			local anchor = strimmerPickup.PrimaryPart or strimmerPickup:FindFirstChild("Shaft")
			local prompt = if anchor then anchor:FindFirstChild("StrimmerPickupPrompt") else nil
			if prompt and prompt:IsA("ProximityPrompt") then
				prompt.ActionText = "Ambil Strimmer"
			end
		end
	end)

	setupPickupPrompt()
	print("[StrimmerServer] Initialized (S112-2)")
end

return StrimmerServer
