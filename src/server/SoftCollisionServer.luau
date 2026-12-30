--!strict

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local SoftCollisionServer = {}

local POLL_INTERVAL = 0.1
local PAIR_DISTANCE = 7.5

local mowers: { Model } = {}
local tagWatchConns: { [Instance]: RBXScriptConnection } = {}
local lastPairBump: { [string]: number } = {}
local bumpRemote: RemoteEvent
local hardBumpCallbacks: { (Model, Model, number) -> () } = {}

-- Pure helpers exported for deterministic unit tests
function SoftCollisionServer.clampVelocity(vel: Vector3, maxSpeed: number): Vector3
	local mag = vel.Magnitude
	if mag > maxSpeed and mag > 0.0001 then
		return vel.Unit * maxSpeed
	end
	return vel
end

function SoftCollisionServer.computeSoftPush(posA: Vector3, posB: Vector3, relSpeed: number): Vector3
	local delta = Vector3.new(posA.X - posB.X, 0, posA.Z - posB.Z)
	local dist = delta.Magnitude
	local dir = if dist > 0.01 then delta.Unit else Vector3.new(1, 0, 0)
	local pushMag = math.clamp(relSpeed * 0.35, 3, 12)
	return dir * pushMag
end

local function unregisterMower(inst: Instance)
	if not inst:IsA("Model") then
		return
	end
	local idx = table.find(mowers, inst)
	if idx then
		table.remove(mowers, idx)
	end
end

local function registerMower(inst: Instance)
	if not inst:IsA("Model") or not inst:IsDescendantOf(workspace) then
		return
	end
	if not table.find(mowers, inst) then
		table.insert(mowers, inst)
	end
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
	unregisterMower(inst)
end

local function getChassis(mower: Model): BasePart?
	local c = mower:FindFirstChild("Chassis")
	if c and c:IsA("BasePart") then
		return c
	end
	return mower.PrimaryPart
end

local function getDriver(mower: Model): Player?
	local seat = mower:FindFirstChild("DriveSeat")
	if not seat or not seat:IsA("VehicleSeat") then
		return nil
	end
	local occ = seat.Occupant
	if occ and occ.Parent then
		return Players:GetPlayerFromCharacter(occ.Parent)
	end
	return nil
end

function SoftCollisionServer.onHardBump(cb: (Model, Model, number) -> ())
	table.insert(hardBumpCallbacks, cb)
end

function SoftCollisionServer.init(remotesFolder: Folder, onBumpStats: ((Player) -> ())?)
	bumpRemote = remotesFolder:FindFirstChild(Config.REMOTE_SOFT_BUMP) :: RemoteEvent
	if not bumpRemote then
		bumpRemote = Instance.new("RemoteEvent")
		bumpRemote.Name = Config.REMOTE_SOFT_BUMP
		bumpRemote.Parent = remotesFolder
	end

	for _, inst in ipairs(CollectionService:GetTagged(Config.MOWER_TAG)) do
		watchTaggedMower(inst)
	end
	CollectionService:GetInstanceAddedSignal(Config.MOWER_TAG):Connect(watchTaggedMower)
	CollectionService:GetInstanceRemovedSignal(Config.MOWER_TAG):Connect(unwatchTaggedMower)

	local defaultMower = workspace:FindFirstChild(Config.MOWER_NAME)
	if defaultMower then
		watchTaggedMower(defaultMower)
	end

	task.spawn(function()
		while true do
			task.wait(POLL_INTERVAL)

			-- 1. Anti-fling velocity clamp on all active Workspace mowers
			for i = #mowers, 1, -1 do
				local m = mowers[i]
				if not m:IsDescendantOf(workspace) then
					table.remove(mowers, i)
					continue
				end
				local ch = getChassis(m)
				if ch then
					local clamped = SoftCollisionServer.clampVelocity(ch.AssemblyLinearVelocity, Config.SOFT_BUMP_MAX_SPEED)
					if clamped ~= ch.AssemblyLinearVelocity then
						ch.AssemblyLinearVelocity = clamped
					end
					if ch.AssemblyAngularVelocity.Magnitude > 8 then
						ch.AssemblyAngularVelocity = ch.AssemblyAngularVelocity.Unit * 8
					end
				end
			end

			-- 2. Pairwise soft collision between active mowers
			if #mowers < 2 then
				continue
			end
			local now = os.clock()
			for i = 1, #mowers - 1 do
				local mA = mowers[i]
				local cA = getChassis(mA)
				if not cA then
					continue
				end
				for j = i + 1, #mowers do
					local mB = mowers[j]
					local cB = getChassis(mB)
					if not cB then
						continue
					end
					local dist = (cA.Position - cB.Position).Magnitude
					if dist > PAIR_DISTANCE then
						continue
					end
					local relSpeed = (cA.AssemblyLinearVelocity - cB.AssemblyLinearVelocity).Magnitude
					if relSpeed < Config.SOFT_BUMP_MIN_REL_SPEED then
						continue
					end

					local key = if mA:GetDebugId() < mB:GetDebugId()
						then mA:GetDebugId() .. ":" .. mB:GetDebugId()
						else mB:GetDebugId() .. ":" .. mA:GetDebugId()
					if (now - (lastPairBump[key] or 0)) < Config.SOFT_BUMP_COOLDOWN then
						continue
					end
					lastPairBump[key] = now

					local push = SoftCollisionServer.computeSoftPush(cA.Position, cB.Position, relSpeed)
					cA.AssemblyLinearVelocity = SoftCollisionServer.clampVelocity(
						cA.AssemblyLinearVelocity * 0.6 + push,
						Config.SOFT_BUMP_MAX_SPEED
					)
					cB.AssemblyLinearVelocity = SoftCollisionServer.clampVelocity(
						cB.AssemblyLinearVelocity * 0.6 - push,
						Config.SOFT_BUMP_MAX_SPEED
					)

					local dA = getDriver(mA)
					local dB = getDriver(mB)
					if dA then
						bumpRemote:FireClient(dA, relSpeed)
						if onBumpStats then onBumpStats(dA) end
					end
					if dB then
						bumpRemote:FireClient(dB, relSpeed)
						if onBumpStats then onBumpStats(dB) end
					end

					if relSpeed >= Config.SOFT_BUMP_SPILL_SPEED then
						for k = 1, #hardBumpCallbacks do
							task.spawn(hardBumpCallbacks[k], mA, mB, relSpeed)
						end
					end
				end
			end
		end
	end)

	print(string.format("[SoftCollisionServer] Initialized (S13-2 Anti-fling + Co-op Bump, %d active)", #mowers))
end

return SoftCollisionServer
