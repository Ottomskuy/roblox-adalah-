--!strict

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SocialService = game:GetService("SocialService")
local TeleportService = game:GetService("TeleportService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local LobbyServer = {}

export type MemberInfo = {
	userId: number,
	name: string,
	isHost: boolean,
	partyId: string,
}

export type LobbySnapshot = {
	roomCode: string,
	isPrivate: boolean,
	hostUserId: number?,
	maxPlayers: number,
	members: { MemberInfo },
}

-- Pure state machine exported for deterministic unit testing without Players/TeleportService
function LobbyServer.createStateMachine(roomCodeOverride: string?)
	local roomCode = roomCodeOverride or string.upper(string.sub(string.gsub(HttpService:GenerateGUID(false), "-", ""), 1, 6))
	local isPrivate = false
	local hostUserId: number? = nil
	local kicked: { [number]: boolean } = {}
	local order: { number } = {}
	local membersById: { [number]: MemberInfo } = {}

	local sm = {}

	local function refreshHostFlags()
		for _, uid in ipairs(order) do
			local m = membersById[uid]
			if m then
				m.isHost = (uid == hostUserId)
			end
		end
	end

	function sm.addPlayer(userId: number, name: string, partyId: string?): (boolean, string?)
		if kicked[userId] then
			return false, "Kicked"
		end
		if membersById[userId] then
			return true, nil
		end
		if #order >= Config.MAX_LOBBY_PLAYERS then
			return false, "Full"
		end
		table.insert(order, userId)
		if hostUserId == nil then
			hostUserId = userId
		end
		membersById[userId] = {
			userId = userId,
			name = name,
			isHost = (userId == hostUserId),
			partyId = partyId or "",
		}
		refreshHostFlags()
		return true, nil
	end

	function sm.removePlayer(userId: number)
		if not membersById[userId] then
			return
		end
		membersById[userId] = nil
		local idx = table.find(order, userId)
		if idx then
			table.remove(order, idx)
		end
		if hostUserId == userId then
			hostUserId = order[1]
		end
		refreshHostFlags()
	end

	function sm.kickPlayer(actorUserId: number, targetUserId: number): (boolean, string)
		if actorUserId ~= hostUserId then
			return false, "Hanya Host yang bisa kick pemain."
		end
		if targetUserId == actorUserId then
			return false, "Tidak bisa kick diri sendiri."
		end
		if not membersById[targetUserId] then
			return false, "Pemain tidak ditemukan."
		end
		kicked[targetUserId] = true
		sm.removePlayer(targetUserId)
		return true, "Pemain dikeluarkan dari room."
	end

	function sm.togglePrivacy(actorUserId: number): (boolean, boolean)
		if actorUserId ~= hostUserId then
			return false, isPrivate
		end
		isPrivate = not isPrivate
		return true, isPrivate
	end

	function sm.isKicked(userId: number): boolean
		return kicked[userId] == true
	end

	function sm.getHostUserId(): number?
		return hostUserId
	end

	function sm.getSnapshot(): LobbySnapshot
		local list: { MemberInfo } = {}
		for _, uid in ipairs(order) do
			local m = membersById[uid]
			if m then
				table.insert(list, {
					userId = m.userId,
					name = m.name,
					isHost = m.isHost,
					partyId = m.partyId,
				})
			end
		end
		return {
			roomCode = roomCode,
			isPrivate = isPrivate,
			hostUserId = hostUserId,
			maxPlayers = Config.MAX_LOBBY_PLAYERS,
			members = list,
		}
	end

	return sm
end

local lobbyStateRemote: RemoteEvent
local lobbyActionRemote: RemoteEvent
local alertRemote: RemoteEvent?
local sm = LobbyServer.createStateMachine()

local function broadcastLobby()
	if lobbyStateRemote then
		lobbyStateRemote:FireAllClients(sm.getSnapshot())
	end
end

local function onPlayerAdded(player: Player)
	if sm.isKicked(player.UserId) then
		player:Kick("Kamu telah dikeluarkan oleh Host dari room ini.")
		return
	end
	local partyId = ""
	pcall(function()
		partyId = player.PartyId
	end)
	local ok, reason = sm.addPlayer(player.UserId, player.Name, partyId)
	if not ok and reason == "Full" then
		player:Kick("Room sudah penuh (maksimal 6 pemain).")
		return
	end
	broadcastLobby()
end

function LobbyServer.getPartyMemberCount(player: Player): number
	local partyId = ""
	pcall(function()
		partyId = player.PartyId
	end)
	if partyId == "" then
		return 1
	end
	local ok, list = pcall(function()
		return SocialService:GetPlayersByPartyId(partyId)
	end)
	if ok and type(list) == "table" then
		return math.max(1, #list)
	end
	return 1
end

function LobbyServer.init(remotesFolder: Folder)
	lobbyStateRemote = remotesFolder:FindFirstChild(Config.REMOTE_LOBBY_STATE) :: RemoteEvent
	if not lobbyStateRemote then
		lobbyStateRemote = Instance.new("RemoteEvent")
		lobbyStateRemote.Name = Config.REMOTE_LOBBY_STATE
		lobbyStateRemote.Parent = remotesFolder
	end

	lobbyActionRemote = remotesFolder:FindFirstChild(Config.REMOTE_LOBBY_ACTION) :: RemoteEvent
	if not lobbyActionRemote then
		lobbyActionRemote = Instance.new("RemoteEvent")
		lobbyActionRemote.Name = Config.REMOTE_LOBBY_ACTION
		lobbyActionRemote.Parent = remotesFolder
	end

	alertRemote = remotesFolder:FindFirstChild(Config.REMOTE_MOWER_ALERT) :: RemoteEvent?

	for _, player in ipairs(Players:GetPlayers()) do
		onPlayerAdded(player)
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(function(player: Player)
		sm.removePlayer(player.UserId)
		broadcastLobby()
	end)

	lobbyActionRemote.OnServerEvent:Connect(function(player: Player, action: any, payload: any)
		if action == "RequestSnapshot" then
			lobbyStateRemote:FireClient(player, sm.getSnapshot())
		elseif action == "TogglePrivacy" then
			local ok = sm.togglePrivacy(player.UserId)
			if ok then
				broadcastLobby()
			end
		elseif action == "KickPlayer" then
			if typeof(payload) ~= "number" then
				return
			end
			local ok, msg = sm.kickPlayer(player.UserId, payload)
			if ok then
				local target = Players:GetPlayerByUserId(payload)
				if target then
					target:Kick("Kamu dikeluarkan oleh Host room.")
				end
				broadcastLobby()
			elseif alertRemote then
				alertRemote:FireClient(player, msg)
			end
		elseif action == "CreatePrivateRoom" then
			if player.UserId ~= sm.getHostUserId() then
				if alertRemote then
					alertRemote:FireClient(player, "Hanya Host yang bisa membuat Private Room.")
				end
				return
			end
			-- Use Party API + TeleportAsync with ReservedServer for Private Room
			local targets = Players:GetPlayers()
			local partyId = ""
			pcall(function()
				partyId = player.PartyId
			end)
			if partyId ~= "" then
				local okParty, partyMembers = pcall(function()
					return SocialService:GetPlayersByPartyId(partyId)
				end)
				if okParty and type(partyMembers) == "table" and #partyMembers > 0 then
					targets = partyMembers
				end
			end

			local okTp, errTp = pcall(function()
				local options = Instance.new("TeleportOptions")
				options.ShouldReserveServer = true
				TeleportService:TeleportAsync(game.PlaceId, targets, options)
			end)
			if not okTp and alertRemote then
				alertRemote:FireClient(player, "Private Room butuh game ter-publish (Studio mode: " .. tostring(errTp) .. ")")
			end
		end
	end)

	print("[LobbyServer] Initialized (S13-1 Party API + Kick + Drop-in/out)")
end

return LobbyServer
