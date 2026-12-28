--!strict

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

GrassGridServer.init(remotesFolder :: Folder)
MowerServer.init(remotesFolder :: Folder)
RoundServer.init(remotesFolder :: Folder)
FuelServer.init(remotesFolder :: Folder)
StrimmerServer.init(remotesFolder :: Folder)

print("[One More Lawn] Server initialized (Sprint 1-1-2)")
