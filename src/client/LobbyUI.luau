--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SettingsUI = require(script.Parent:WaitForChild("SettingsUI"))

local LobbyUI = {}

local screenGui: ScreenGui
local backdrop: TextButton
local toggleBtn: TextButton
local drawer: Frame
local headerInfo: TextLabel
local membersList: Frame
local privacyBtn: TextButton
local privateRoomBtn: TextButton
local lobbyActionRemote: RemoteEvent
local openState = false
local latestSnapshot: any = nil

local function renderMembers(snapshot: any)
	if not membersList then
		return
	end
	for _, child in ipairs(membersList:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	local localUserId = Players.LocalPlayer.UserId
	local isLocalHost = (snapshot.hostUserId == localUserId)
	local members = snapshot.members or {}

	toggleBtn.Text = string.format("[L] Lobby (%d/%d)", #members, snapshot.maxPlayers or Config.MAX_LOBBY_PLAYERS)
	local visText = if snapshot.isPrivate then "PRIVATE" else "PUBLIC"
	headerInfo.Text = string.format("Kode: %s  |  %s", tostring(snapshot.roomCode or "------"), visText)
	privacyBtn.Visible = isLocalHost
	privateRoomBtn.Visible = isLocalHost
	privacyBtn.Text = if snapshot.isPrivate then "Ubah ke Public" else "Set Private Flag"

	for idx, m in ipairs(members) do
		local row = Instance.new("Frame")
		row.Size = UDim2.new(1, 0, 0, 26)
		row.Position = UDim2.fromOffset(0, (idx - 1) * 30)
		row.BackgroundColor3 = Color3.fromRGB(32, 35, 30)
		row.BorderSizePixel = 0
		row.Parent = membersList

		local rCorner = Instance.new("UICorner")
		rCorner.CornerRadius = UDim.new(0, 4)
		rCorner.Parent = row

		local tag = if m.isHost then "[HOST] " else ""
		local partyTag = if m.partyId and m.partyId ~= "" then " [Party]" else ""
		local nameLbl = Instance.new("TextLabel")
		nameLbl.Size = UDim2.new(1, -68, 1, 0)
		nameLbl.Position = UDim2.fromOffset(8, 0)
		nameLbl.BackgroundTransparency = 1
		nameLbl.Font = Enum.Font.RobotoMono
		nameLbl.TextSize = 12
		nameLbl.TextXAlignment = Enum.TextXAlignment.Left
		nameLbl.TextColor3 = Color3.fromRGB(232, 236, 224)
		nameLbl.Text = tag .. tostring(m.name) .. partyTag
		nameLbl.Parent = row

		if isLocalHost and m.userId ~= localUserId then
			local kickBtn = Instance.new("TextButton")
			kickBtn.Size = UDim2.fromOffset(54, 20)
			kickBtn.Position = UDim2.new(1, -60, 0, 3)
			kickBtn.BackgroundColor3 = Color3.fromRGB(165, 58, 48)
			kickBtn.BorderSizePixel = 0
			kickBtn.Font = Enum.Font.RobotoMono
			kickBtn.TextSize = 11
			kickBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
			kickBtn.Text = "Kick"
			kickBtn.Parent = row

			local kCorner = Instance.new("UICorner")
			kCorner.CornerRadius = UDim.new(0, 4)
			kCorner.Parent = kickBtn

			kickBtn.MouseButton1Click:Connect(function()
				lobbyActionRemote:FireServer("KickPlayer", m.userId)
			end)
		end
	end
end

function LobbyUI.isOpen(): boolean
	return openState
end

function LobbyUI.setOpen(open: boolean)
	if open and SettingsUI.isOpen() then
		SettingsUI.close()
	end
	openState = open
	if backdrop then
		backdrop.Visible = open
	end
	if drawer then
		drawer.Visible = open
	end
	if open then
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
	end
end

function LobbyUI.close()
	LobbyUI.setOpen(false)
end

function LobbyUI.init(remotesFolder: Folder)
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

	local lobbyStateRemote = remotesFolder:WaitForChild(Config.REMOTE_LOBBY_STATE) :: RemoteEvent
	lobbyActionRemote = remotesFolder:WaitForChild(Config.REMOTE_LOBBY_ACTION) :: RemoteEvent

	screenGui = Instance.new("ScreenGui")
	screenGui.Name = "OneMoreLawnLobby"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = true
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.DisplayOrder = 17
	screenGui.Parent = playerGui

	-- Transparent full-screen Modal backdrop: unlocks First-Person cursor and closes Lobby on outside click
	backdrop = Instance.new("TextButton")
	backdrop.Name = "ModalBackdrop"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.Position = UDim2.fromScale(0, 0)
	backdrop.BackgroundTransparency = 1
	backdrop.BorderSizePixel = 0
	backdrop.Text = ""
	backdrop.AutoButtonColor = false
	backdrop.Modal = true
	backdrop.Active = true
	backdrop.ZIndex = 1
	backdrop.Visible = false
	backdrop.Parent = screenGui

	-- Compact top-right pill to the left of SettingsToggle (x=-270..-128, 8px gap before SettingsToggle at -120)
	toggleBtn = Instance.new("TextButton")
	toggleBtn.Name = "LobbyToggle"
	toggleBtn.Size = UDim2.fromOffset(142, 30)
	toggleBtn.Position = UDim2.new(1, -270, 0, 16)
	toggleBtn.BackgroundColor3 = Color3.fromRGB(22, 24, 20)
	toggleBtn.BackgroundTransparency = 0.18
	toggleBtn.BorderSizePixel = 0
	toggleBtn.Font = Enum.Font.RobotoMono
	toggleBtn.TextSize = 12
	toggleBtn.TextColor3 = Color3.fromRGB(235, 240, 228)
	toggleBtn.Text = "[L] Lobby (1/6)"
	toggleBtn.ZIndex = 12
	toggleBtn.Parent = screenGui

	local tCorner = Instance.new("UICorner")
	tCorner.CornerRadius = UDim.new(0, 6)
	tCorner.Parent = toggleBtn

	local tStroke = Instance.new("UIStroke")
	tStroke.Color = Color3.fromRGB(85, 95, 78)
	tStroke.Thickness = 1
	tStroke.Parent = toggleBtn

	drawer = Instance.new("Frame")
	drawer.Name = "LobbyDrawer"
	drawer.Size = UDim2.fromOffset(310, 290)
	drawer.Position = UDim2.new(1, -326, 0, 54)
	drawer.BackgroundColor3 = Color3.fromRGB(22, 24, 20)
	drawer.BackgroundTransparency = 0.08
	drawer.BorderSizePixel = 0
	drawer.Active = true
	drawer.ZIndex = 10
	drawer.Visible = false
	drawer.Parent = screenGui

	local dCorner = Instance.new("UICorner")
	dCorner.CornerRadius = UDim.new(0, 8)
	dCorner.Parent = drawer

	local dStroke = Instance.new("UIStroke")
	dStroke.Color = Color3.fromRGB(100, 112, 92)
	dStroke.Thickness = 1.2
	dStroke.Parent = drawer

	headerInfo = Instance.new("TextLabel")
	headerInfo.Size = UDim2.new(1, -24, 0, 24)
	headerInfo.Position = UDim2.fromOffset(12, 10)
	headerInfo.BackgroundTransparency = 1
	headerInfo.Font = Enum.Font.RobotoMono
	headerInfo.TextSize = 13
	headerInfo.TextXAlignment = Enum.TextXAlignment.Left
	headerInfo.TextColor3 = Color3.fromRGB(255, 224, 128)
	headerInfo.Text = "Kode: ------  |  PUBLIC"
	headerInfo.Parent = drawer

	membersList = Instance.new("Frame")
	membersList.Size = UDim2.new(1, -24, 0, 182)
	membersList.Position = UDim2.fromOffset(12, 40)
	membersList.BackgroundTransparency = 1
	membersList.Parent = drawer

	privacyBtn = Instance.new("TextButton")
	privacyBtn.Size = UDim2.fromOffset(138, 30)
	privacyBtn.Position = UDim2.fromOffset(12, 246)
	privacyBtn.BackgroundColor3 = Color3.fromRGB(64, 72, 58)
	privacyBtn.BorderSizePixel = 0
	privacyBtn.Font = Enum.Font.RobotoMono
	privacyBtn.TextSize = 11
	privacyBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	privacyBtn.Text = "Set Private Flag"
	privacyBtn.Parent = drawer
	local pCorner = Instance.new("UICorner")
	pCorner.CornerRadius = UDim.new(0, 5)
	pCorner.Parent = privacyBtn

	privateRoomBtn = Instance.new("TextButton")
	privateRoomBtn.Size = UDim2.fromOffset(142, 30)
	privateRoomBtn.Position = UDim2.fromOffset(156, 246)
	privateRoomBtn.BackgroundColor3 = Color3.fromRGB(58, 128, 52)
	privateRoomBtn.BorderSizePixel = 0
	privateRoomBtn.Font = Enum.Font.RobotoMono
	privateRoomBtn.TextSize = 11
	privateRoomBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	privateRoomBtn.Text = "Private Server"
	privateRoomBtn.Parent = drawer
	local prCorner = Instance.new("UICorner")
	prCorner.CornerRadius = UDim.new(0, 5)
	prCorner.Parent = privateRoomBtn

	backdrop.MouseButton1Click:Connect(function()
		LobbyUI.close()
	end)
	toggleBtn.MouseButton1Click:Connect(function()
		LobbyUI.setOpen(not openState)
	end)
	privacyBtn.MouseButton1Click:Connect(function()
		lobbyActionRemote:FireServer("TogglePrivacy")
	end)
	privateRoomBtn.MouseButton1Click:Connect(function()
		lobbyActionRemote:FireServer("CreatePrivateRoom")
	end)

	-- Mutual exclusion: opening Settings closes Lobby if open (avoids circular require)
	SettingsUI.onOpened(function()
		if openState then
			LobbyUI.close()
		end
	end)

	-- Keyboard shortcut [L] toggles Lobby in both First-Person and Third-Person
	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if input.KeyCode ~= Enum.KeyCode.L then
			return
		end
		if UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if not openState and not SettingsUI.isOpen() and gameProcessed then
			return
		end
		LobbyUI.setOpen(not openState)
	end)

	lobbyStateRemote.OnClientEvent:Connect(function(snapshot: any)
		latestSnapshot = snapshot
		renderMembers(snapshot)
	end)

	lobbyActionRemote:FireServer("RequestSnapshot")
	if latestSnapshot then
		renderMembers(latestSnapshot)
	end
end

return LobbyUI
