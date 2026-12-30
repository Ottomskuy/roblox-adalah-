--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local CoffeeServer = {}

local BASE_WALKSPEED = 16

local pickupModel: Model?
local coffeeFxRemote: RemoteEvent
local alertRemote: RemoteEvent?
local lastSipTime: { [Player]: number } = {}
local onCoffeeCallback: ((Player) -> ())?

local function applyWalkSpeed(player: Player, stacks: number)
	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if hum then
		hum.WalkSpeed = BASE_WALKSPEED + stacks * Config.COFFEE_SPEED_BONUS_PER_STACK
	end
end

local function clearPlayerCoffee(player: Player, reason: string?)
	local hadStacks = ((player:GetAttribute("CaffeineStacks") :: number?) or 0) > 0
	player:SetAttribute("CaffeineStacks", 0)
	player:SetAttribute("CaffeineEndsAt", 0)
	applyWalkSpeed(player, 0)
	if hadStacks and reason == "Spill" and coffeeFxRemote then
		coffeeFxRemote:FireClient(player, "Spill", 0)
	end
end

function CoffeeServer.spillForPlayer(player: Player)
	clearPlayerCoffee(player, "Spill")
end

function CoffeeServer.reset()
	table.clear(lastSipTime)
	for _, player in ipairs(Players:GetPlayers()) do
		clearPlayerCoffee(player, nil)
	end
end

function CoffeeServer.init(remotesFolder: Folder, onCoffeeDrunk: ((Player) -> ())?)
	onCoffeeCallback = onCoffeeDrunk
	alertRemote = remotesFolder:FindFirstChild(Config.REMOTE_MOWER_ALERT) :: RemoteEvent?

	coffeeFxRemote = remotesFolder:FindFirstChild(Config.REMOTE_COFFEE_FX) :: RemoteEvent
	if not coffeeFxRemote then
		coffeeFxRemote = Instance.new("RemoteEvent")
		coffeeFxRemote.Name = Config.REMOTE_COFFEE_FX
		coffeeFxRemote.Parent = remotesFolder
	end

	local mapFolder = workspace:WaitForChild(Config.MAP_NAME)
	pickupModel = mapFolder:FindFirstChild(Config.COFFEE_PICKUP_MODEL) :: Model?
	if pickupModel then
		local anchor = pickupModel.PrimaryPart or pickupModel:FindFirstChildWhichIsA("BasePart")
		if anchor then
			local existing = anchor:FindFirstChild("CoffeePrompt")
			if existing then
				existing:Destroy()
			end
			local prompt = Instance.new("ProximityPrompt")
			prompt.Name = "CoffeePrompt"
			prompt.ActionText = "Minum Kopi Saset"
			prompt.ObjectText = "Termos Kopi Pak Tua"
			prompt.HoldDuration = 0.35
			prompt.MaxActivationDistance = 8
			prompt.RequiresLineOfSight = false
			prompt.Parent = anchor

			prompt.Triggered:Connect(function(player: Player)
				local char = player.Character
				local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
				if not hum or hum.Health <= 0 then
					return
				end
				local now = os.clock()
				if (now - (lastSipTime[player] or 0)) < Config.COFFEE_COOLDOWN then
					return
				end
				lastSipTime[player] = now

				local curStacks = (player:GetAttribute("CaffeineStacks") :: number?) or 0
				local nextStacks = math.min(Config.COFFEE_MAX_STACKS, curStacks + 1)
				local endsAt = workspace:GetServerTimeNow() + Config.COFFEE_DURATION

				player:SetAttribute("CaffeineStacks", nextStacks)
				player:SetAttribute("CaffeineEndsAt", endsAt)
				applyWalkSpeed(player, nextStacks)

				if onCoffeeCallback then
					onCoffeeCallback(player)
				end
				coffeeFxRemote:FireClient(player, "Sip", nextStacks)

				if nextStacks >= Config.COFFEE_MAX_STACKS and alertRemote then
					alertRemote:FireClient(player, "Kopi x3! Tangan Pak Tua gemetar hebat!")
				end
			end)
		end
	end

	Players.PlayerAdded:Connect(function(player: Player)
		player:SetAttribute("CaffeineStacks", 0)
		player:SetAttribute("CaffeineEndsAt", 0)
		player.CharacterAdded:Connect(function()
			local stacks = (player:GetAttribute("CaffeineStacks") :: number?) or 0
			applyWalkSpeed(player, stacks)
		end)
	end)
	for _, player in ipairs(Players:GetPlayers()) do
		player:SetAttribute("CaffeineStacks", 0)
		player:SetAttribute("CaffeineEndsAt", 0)
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		lastSipTime[player] = nil
	end)

	-- Buff expiry loop
	task.spawn(function()
		while true do
			task.wait(0.5)
			local serverNow = workspace:GetServerTimeNow()
			for _, player in ipairs(Players:GetPlayers()) do
				local stacks = (player:GetAttribute("CaffeineStacks") :: number?) or 0
				local endsAt = (player:GetAttribute("CaffeineEndsAt") :: number?) or 0
				if stacks > 0 and serverNow >= endsAt then
					clearPlayerCoffee(player, "Expired")
				end
			end
		end
	end)

	print("[CoffeeServer] Initialized (S13-3 Kopi Saset Buff)")
end

return CoffeeServer
