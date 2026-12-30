--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AssetService = game:GetService("AssetService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local GrassGridCodec = require(Shared:WaitForChild("GrassGridCodec"))
local HUD = require(script.Parent:WaitForChild("HUD"))

local GrassGridRenderer = {}

type GridInfo = {
	cols: number,
	rows: number,
	cellSize: number,
	targetCoverage: number,
	origin: CFrame,
	size: Vector3,
	totalCells: number,
	totalCuttableCells: number,
}

local gridInfo: GridInfo
local clientBuf: buffer
local lawnPart: BasePart
local tuftParts: { [number]: BasePart } = {}
local highlightParts: { [number]: BasePart } = {}
local highlightFolder: Folder?
local highlightToken = 0
local stripeImage: EditableImage?
local pixelSize = 1 -- 1 pixel per cell on EditableImage

local function colorForCell(state: number, stripe: number, index: number?): Color3
	if state == Config.STATE_TALL then
		if index ~= nil then
			local tint = ((index * 37) % 11 - 5) / 255
			return Color3.new(
				math.clamp(Config.COLOR_TALL.R + tint, 0, 1),
				math.clamp(Config.COLOR_TALL.G + tint * 1.2, 0, 1),
				math.clamp(Config.COLOR_TALL.B + tint * 0.6, 0, 1)
			)
		end
		return Config.COLOR_TALL
	end
	if stripe == Config.STRIPE_B then
		return Config.COLOR_CUT_STRIPE_B
	end
	return Config.COLOR_CUT_STRIPE_A
end

local function heightForCell(state: number, index: number): number
	if state == Config.STATE_TALL then
		local jitter = (((index * 53) % 7) - 3) * 0.045
		return Config.TUFT_HEIGHT_TALL + jitter
	end
	return Config.TUFT_HEIGHT_CUT
end

local function cellLocalXZ(index: number): (number, number)
	local col = index % gridInfo.cols
	local row = math.floor(index / gridInfo.cols)
	local halfX = gridInfo.size.X * 0.5
	local halfZ = gridInfo.size.Z * 0.5
	return -halfX + (col + 0.5) * gridInfo.cellSize, -halfZ + (row + 0.5) * gridInfo.cellSize
end

local function clearHighlights()
	for idx, marker in pairs(highlightParts) do
		marker:Destroy()
		highlightParts[idx] = nil
	end
end

local function triggerUncutScan()
	if not clientBuf or not gridInfo then
		return
	end

	clearHighlights()
	highlightToken += 1
	local myToken = highlightToken

	if not highlightFolder then
		local f = Instance.new("Folder")
		f.Name = "ClientGrassHighlights"
		f.Parent = workspace
		highlightFolder = f
	end

	local remaining = 0
	local markerH = 1.6
	local markerW = gridInfo.cellSize * 0.72

	for idx = 0, gridInfo.totalCells - 1 do
		local state, _ = GrassGridCodec.readCell(clientBuf, idx)
		if state == Config.STATE_TALL then
			remaining += 1
			local cx, cz = cellLocalXZ(idx)
			local marker = Instance.new("Part")
			marker.Anchored = true
			marker.CanCollide = false
			marker.CanQuery = false
			marker.CanTouch = false
			marker.CastShadow = false
			marker.Material = Enum.Material.Neon
			marker.Color = Config.COLOR_SCAN_HIGHLIGHT
			marker.Transparency = 0.35
			marker.Size = Vector3.new(markerW, markerH, markerW)
			marker.CFrame = gridInfo.origin * CFrame.new(cx, gridInfo.size.Y * 0.5 + markerH * 0.5 + 0.1, cz)
			marker.Parent = highlightFolder
			highlightParts[idx] = marker
		end
	end

	if remaining == 0 then
		HUD.showAlert("Kacamata Baca: Semua rumput sudah terpotong!", 2.5)
	else
		HUD.showAlert(string.format("Kacamata Baca: %d petak rumput tersisa", remaining), Config.SCAN_HIGHLIGHT_DURATION)
	end

	task.delay(Config.SCAN_HIGHLIGHT_DURATION, function()
		if highlightToken == myToken then
			clearHighlights()
		end
	end)
end

local function updateCellVisual(index: number, state: number, stripe: number)
	if clientBuf then
		GrassGridCodec.writeCell(clientBuf, index, state, stripe)
	end

	-- Remove active scan highlight immediately when cut
	if state ~= Config.STATE_TALL and highlightParts[index] then
		highlightParts[index]:Destroy()
		highlightParts[index] = nil
	end

	if state == Config.STATE_BLOCKED then
		return
	end

	local color = colorForCell(state, stripe, index)

	-- Update lightweight 3D grass tuft height & color
	local tuft = tuftParts[index + 1]
	if tuft then
		local cx, cz = cellLocalXZ(index)
		local h = heightForCell(state, index)
		tuft.Size = Vector3.new(gridInfo.cellSize * 0.96, h, gridInfo.cellSize * 0.96)
		tuft.CFrame = gridInfo.origin * CFrame.new(cx, gridInfo.size.Y * 0.5 + h * 0.5, cz)
		tuft.Color = color
	end

	-- Update EditableImage pixel for crisp ground stripe map
	if stripeImage then
		local col = index % gridInfo.cols
		local row = math.floor(index / gridInfo.cols)
		local ok = pcall(function()
			stripeImage:WritePixelsBuffer(
				Vector2.new(col * pixelSize, row * pixelSize),
				Vector2.new(pixelSize, pixelSize),
				buffer.fromstring(string.char(
					math.round(color.R * 255),
					math.round(color.G * 255),
					math.round(color.B * 255),
					255
				))
			)
		end)
		if not ok then
			stripeImage = nil
		end
	end
end

local function buildVisuals(initialBuf: buffer)
	local mapFolder = workspace:WaitForChild(Config.MAP_NAME)
	lawnPart = mapFolder:WaitForChild(Config.LAWN_NAME) :: BasePart

	-- Try EditableImage overlay on LawnSurface Top face (graceful fallback if unavailable)
	local ok, img = pcall(function()
		return AssetService:CreateEditableImage({
			Size = Vector2.new(gridInfo.cols * pixelSize, gridInfo.rows * pixelSize),
		})
	end)
	if ok and img then
		stripeImage = img
		local existing = lawnPart:FindFirstChild("StripeOverlay")
		if existing then
			existing:Destroy()
		end
		local decal = Instance.new("Texture")
		decal.Name = "StripeOverlay"
		decal.Face = Enum.NormalId.Top
		decal.StudsPerTileU = gridInfo.size.X
		decal.StudsPerTileV = gridInfo.size.Z
		decal.Parent = lawnPart
		pcall(function()
			decal.TextureContent = Content.fromObject(img)
		end)
	end

	-- Container for client-side lightweight 3D grass cells (never replicates to server)
	local oldFolder = workspace:FindFirstChild("ClientGrassVisuals")
	if oldFolder then
		oldFolder:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "ClientGrassVisuals"
	folder.Parent = workspace

	tuftParts = {}

	for idx = 0, gridInfo.totalCells - 1 do
		local state, stripe = GrassGridCodec.readCell(initialBuf, idx)
		if state ~= Config.STATE_BLOCKED then
			local cx, cz = cellLocalXZ(idx)
			local h = heightForCell(state, idx)

			local part = Instance.new("Part")
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
			part.Material = Enum.Material.Grass
			part.Color = colorForCell(state, stripe, idx)
			part.Size = Vector3.new(gridInfo.cellSize * 0.96, h, gridInfo.cellSize * 0.96)
			part.CFrame = gridInfo.origin * CFrame.new(cx, gridInfo.size.Y * 0.5 + h * 0.5, cz)
			part.Parent = folder

			tuftParts[idx + 1] = part
		end

		if (idx + 1) % 300 == 0 then
			task.wait()
		end
	end
end

function GrassGridRenderer.applyFullSnapshot(snapshot: any)
	clearHighlights()
	gridInfo = snapshot.info
	clientBuf = snapshot.buffer :: buffer
	for idx = 0, gridInfo.totalCells - 1 do
		local state, stripe = GrassGridCodec.readCell(clientBuf, idx)
		updateCellVisual(idx, state, stripe)
	end
	local denom = math.max(1, gridInfo.totalCuttableCells or gridInfo.totalCells)
	local cov = math.clamp(snapshot.cutCount / denom, 0, 1)
	HUD.setCoverage(cov, gridInfo.targetCoverage, snapshot.targetReached)
end

function GrassGridRenderer.init(remotesFolder: Folder)
	local snapshotRemote = remotesFolder:WaitForChild(Config.REMOTE_GRASS_SNAPSHOT) :: RemoteFunction
	local deltaRemote = remotesFolder:WaitForChild(Config.REMOTE_GRASS_DELTA) :: RemoteEvent

	local snapshot = snapshotRemote:InvokeServer()
	gridInfo = snapshot.info
	clientBuf = snapshot.buffer :: buffer
	local denom = math.max(1, gridInfo.totalCuttableCells or gridInfo.totalCells)
	local cov = math.clamp(snapshot.cutCount / denom, 0, 1)
	HUD.setCoverage(cov, gridInfo.targetCoverage, snapshot.targetReached)

	buildVisuals(clientBuf)

	deltaRemote.OnClientEvent:Connect(function(encoded: buffer, coverage: number, targetReached: boolean)
		local deltas = GrassGridCodec.decodeDeltas(encoded)
		for i = 1, #deltas do
			local d = deltas[i]
			updateCellVisual(d.index, d.state, d.stripe)
		end
		HUD.setCoverage(coverage, gridInfo.targetCoverage, targetReached)
	end)

	-- "Kacamata Baca Pak Tua" shortcut [H]
	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if gameProcessed then
			return
		end
		if input.KeyCode == Config.KEY_SCAN_REMAINING then
			triggerUncutScan()
		end
	end)
end

return GrassGridRenderer
