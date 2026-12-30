--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local remotesFolder = ReplicatedStorage:FindFirstChild(Config.REMOTES_FOLDER) :: Folder?
if not remotesFolder then
	remotesFolder = Instance.new("Folder")
	remotesFolder.Name = Config.REMOTES_FOLDER
	remotesFolder.Parent = ReplicatedStorage
end

local GrassGridServer = require(script.Parent:WaitForChild("GrassGridServer"))
local MowerServer = require(script.Parent:WaitForChild("MowerServer"))
local RoundServer = require(script.Parent:WaitForChild("RoundServer"))
local FuelServer = require(script.Parent:WaitForChild("FuelServer"))
local StrimmerServer = require(script.Parent:WaitForChild("StrimmerServer"))
local LobbyServer = require(script.Parent:WaitForChild("LobbyServer"))
local SoftCollisionServer = require(script.Parent:WaitForChild("SoftCollisionServer"))
local CoffeeServer = require(script.Parent:WaitForChild("CoffeeServer"))

GrassGridServer.init(remotesFolder :: Folder)
MowerServer.init(remotesFolder :: Folder)
RoundServer.init(remotesFolder :: Folder)
FuelServer.init(remotesFolder :: Folder)
StrimmerServer.init(remotesFolder :: Folder)
LobbyServer.init(remotesFolder :: Folder)
CoffeeServer.init(remotesFolder :: Folder, function(player: Player)
	RoundServer.recordCoffee(player)
end)
SoftCollisionServer.init(remotesFolder :: Folder, function(player: Player)
	RoundServer.recordBump(player)
end)
SoftCollisionServer.onHardBump(function(mA: Model, mB: Model)
	for _, m in ipairs({ mA, mB }) do
		local seat = m:FindFirstChild("DriveSeat")
		if seat and seat:IsA("VehicleSeat") and seat.Occupant and seat.Occupant.Parent then
			local driver = Players:GetPlayerFromCharacter(seat.Occupant.Parent)
			if driver then
				CoffeeServer.spillForPlayer(driver)
			end
		end
	end
end)

print("[One More Lawn] Server initialized (Sprint 1-1-2 + Sprint 1-3)")
