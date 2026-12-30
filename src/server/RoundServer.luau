--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AwardsCalculator = require(Shared:WaitForChild("AwardsCalculator"))
local Config = require(Shared:WaitForChild("Config"))
local GrassGridServer = require(script.Parent:WaitForChild("GrassGridServer"))
local MowerServer = require(script.Parent:WaitForChild("MowerServer"))
local FuelServer = require(script.Parent:WaitForChild("FuelServer"))
local StrimmerServer = require(script.Parent:WaitForChild("StrimmerServer"))
local CoffeeServer = require(script.Parent:WaitForChild("CoffeeServer"))

local RoundServer = {}

export type ReceiptPayload = {
	coverage: number,
	elapsedSeconds: number,
	gnomeBroken: boolean,
	basePay: number,
	neatnessBonus: number,
	speedBonus: number,
	fine: number,
	totalPay: number,
	clientComment: string,
	awards: { AwardsCalculator.AwardEntry },
}

local playerStats: { [number]: AwardsCalculator.PlayerRoundStats } = {}

local function ensureStat(player: Player): AwardsCalculator.PlayerRoundStats
	local s = playerStats[player.UserId]
	if not s then
		s = {
			name = player.DisplayName ~= "" and player.DisplayName or player.Name,
			cellsCut = 0,
			gnomeHits = 0,
			coffeesDrunk = 0,
			bumps = 0,
		}
		playerStats[player.UserId] = s
	end
	return s
end

function RoundServer.recordCellsCut(player: Player?, count: number)
	if not player or count <= 0 then
		return
	end
	ensureStat(player).cellsCut += count
end

function RoundServer.recordCoffee(player: Player)
	ensureStat(player).coffeesDrunk += 1
end

function RoundServer.recordBump(player: Player)
	ensureStat(player).bumps += 1
end

function RoundServer.getPlayerStatsSnapshot(): { [number]: AwardsCalculator.PlayerRoundStats }
	return playerStats
end

local roundStateRemote: RemoteEvent
local roundActionRemote: RemoteEvent
local alertRemote: RemoteEvent?
local gnomeInst: Instance?
local initialGnomeCF: CFrame?

local roundStartTime = 0
local gnomeBroken = false
local roundEnded = false
local lastResetTime = 0

local function getPivotCF(inst: Instance): CFrame?
	if inst:IsA("BasePart") then
		return inst.CFrame
	elseif inst:IsA("Model") then
		return inst:GetPivot()
	end
	return nil
end

local function pivotToCF(inst: Instance, cf: CFrame)
	if inst:IsA("BasePart") then
		inst.AssemblyLinearVelocity = Vector3.zero
		inst.AssemblyAngularVelocity = Vector3.zero
		inst.CFrame = cf
	elseif inst:IsA("Model") then
		inst:PivotTo(cf)
	end
	for _, desc in ipairs(inst:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.AssemblyLinearVelocity = Vector3.zero
			desc.AssemblyAngularVelocity = Vector3.zero
		end
	end
end

local function pickComment(coverage: number, isGnomeBroken: boolean, elapsed: number): string
	if isGnomeBroken then
		return "\"Rumputnya lumayan... TAPI KURCACI KERAMIK SAYA PECAH?! Potong gaji!\""
	elseif coverage >= Config.NEATNESS_BONUS_THRESHOLD and elapsed <= Config.SPEED_BONUS_SECONDS then
		return "\"Garis potongnya lurus banget, cepat pula! Nih bonus kopi saset!\""
	elseif coverage >= Config.NEATNESS_BONUS_THRESHOLD then
		return "\"Rapi luar biasa! Boleh lah besok tetangga sebelah pakai jasamu.\""
	else
		return "\"Lumayan bersih lah untuk kakek-kakek. Lain kali pinggirannya rapiin.\""
	end
end

local function buildReceipt(): ReceiptPayload
	local coverage = GrassGridServer.getCoverage()
	local elapsed = math.max(0, os.clock() - roundStartTime)
	local basePay = Config.BASE_CONTRACT_PAY
	local neatnessBonus = if coverage >= Config.NEATNESS_BONUS_THRESHOLD then Config.NEATNESS_BONUS_PAY else 0
	local speedBonus = if elapsed <= Config.SPEED_BONUS_SECONDS then Config.SPEED_BONUS_PAY else 0
	local fine = if gnomeBroken then Config.GNOME_FINE_AMOUNT else 0
	local totalPay = math.max(0, basePay + neatnessBonus + speedBonus - fine)

	return {
		coverage = coverage,
		elapsedSeconds = elapsed,
		gnomeBroken = gnomeBroken,
		basePay = basePay,
		neatnessBonus = neatnessBonus,
		speedBonus = speedBonus,
		fine = fine,
		totalPay = totalPay,
		clientComment = pickComment(coverage, gnomeBroken, elapsed),
		awards = AwardsCalculator.compute(playerStats),
	}
end

local function resetRound()
	local now = os.clock()
	if now - lastResetTime < 1.5 then
		return
	end
	lastResetTime = now

	GrassGridServer.resetGrid()
	MowerServer.resetAllMowers()
	FuelServer.reset()
	StrimmerServer.reset()
	CoffeeServer.reset()
	table.clear(playerStats)
	for _, p in ipairs(Players:GetPlayers()) do
		ensureStat(p)
	end

	if gnomeInst and initialGnomeCF then
		pivotToCF(gnomeInst, initialGnomeCF)
		gnomeInst:SetAttribute("Broken", false)
	end

	roundStartTime = now
	gnomeBroken = false
	roundEnded = false

	roundStateRemote:FireAllClients("Reset", GrassGridServer.getSnapshot())
	print("[RoundServer] Round reset complete")
end

function RoundServer.init(remotesFolder: Folder)
	roundStateRemote = remotesFolder:FindFirstChild(Config.REMOTE_ROUND_STATE) :: RemoteEvent
	if not roundStateRemote then
		roundStateRemote = Instance.new("RemoteEvent")
		roundStateRemote.Name = Config.REMOTE_ROUND_STATE
		roundStateRemote.Parent = remotesFolder
	end

	roundActionRemote = remotesFolder:FindFirstChild(Config.REMOTE_ROUND_ACTION) :: RemoteEvent
	if not roundActionRemote then
		roundActionRemote = Instance.new("RemoteEvent")
		roundActionRemote.Name = Config.REMOTE_ROUND_ACTION
		roundActionRemote.Parent = remotesFolder
	end

	alertRemote = remotesFolder:FindFirstChild(Config.REMOTE_MOWER_ALERT) :: RemoteEvent?

	local mapFolder = workspace:WaitForChild(Config.MAP_NAME)
	gnomeInst = mapFolder:FindFirstChild(Config.GNOME_NAME)
	if gnomeInst then
		initialGnomeCF = getPivotCF(gnomeInst)
		gnomeInst:SetAttribute("Broken", false)
	end

	roundStartTime = os.clock()
	gnomeBroken = false
	roundEnded = false

	for _, p in ipairs(Players:GetPlayers()) do
		ensureStat(p)
	end
	Players.PlayerAdded:Connect(function(p: Player)
		ensureStat(p)
	end)

	GrassGridServer.onCellsCut(function(actor: Player?, count: number)
		RoundServer.recordCellsCut(actor, count)
	end)

	GrassGridServer.onTargetReached(function()
		if roundEnded then
			return
		end
		roundEnded = true
		local payload = buildReceipt()
		roundStateRemote:FireAllClients("Receipt", payload)
	end)

	roundActionRemote.OnServerEvent:Connect(function(_player: Player, action: string)
		if action == "ResetRound" then
			resetRound()
		end
	end)

	-- Monitor GardenGnome tilt / displacement
	task.spawn(function()
		while true do
			task.wait(0.2)
			if gnomeBroken or not gnomeInst or not initialGnomeCF then
				continue
			end
			local cf = getPivotCF(gnomeInst)
			if not cf then
				continue
			end
			local tilted = cf.UpVector.Y < Config.GNOME_TILT_THRESHOLD
			local displaced = (cf.Position - initialGnomeCF.Position).Magnitude > Config.GNOME_DISPLACE_THRESHOLD
			if tilted or displaced then
				gnomeBroken = true
				gnomeInst:SetAttribute("Broken", true)
				-- Attribute fault to nearest player
				local nearestPlr: Player? = nil
				local bestDist = math.huge
				for _, p in ipairs(Players:GetPlayers()) do
					local ch = p.Character
					local root = if ch then ch:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
					if root then
						local d = (root.Position - cf.Position).Magnitude
						if d < bestDist then
							bestDist = d
							nearestPlr = p
						end
					end
				end
				if nearestPlr then
					ensureStat(nearestPlr).gnomeHits += 1
				end
				roundStateRemote:FireAllClients("GnomeBroken", { fine = Config.GNOME_FINE_AMOUNT })
				if alertRemote then
					alertRemote:FireAllClients(string.format("Aduh! Kurcaci taman jatuh! Denda -$%d", Config.GNOME_FINE_AMOUNT))
				end
			end
		end
	end)

	print("[RoundServer] Initialized (GardenGnome monitor + Receipt/Reset)")
end

return RoundServer
