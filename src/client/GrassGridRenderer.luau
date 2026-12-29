--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AssetService = game:GetService("AssetService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local GrassGridCodec = require(Shared:WaitForChild("GrassGridCodec"))
local HUD = require(script.Parent:WaitForChild("HUD"))
local InputManager = require(script.Parent:WaitForChild("InputManager"))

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

-- Each cuttable cell uses 2 crossed WedgeParts (2 x 8 = 16 tris < 20 tris budget).
-- Precomputed tall & cut transforms allow instant state toggles and ResetRound with zero reallocation.
type CellVisual = {
	bladeA: WedgePart,
	bladeB: WedgePart,
	tallCFA: CFrame,
	tallCFB: CFrame,
	tallSizeA: Vector3,
	tallSizeB: Vector3,
	tallColorA: Color3,
	tallColorB: Color3,
	cutCFA: CFrame,
	cutCFB: CFrame,
	cutSize: Vector3,
}

-- Semi-transparent EditableImage RGBA tints over LawnSurface (Material=Grass, Color=RGB(76,160,56)):
-- Keeping alpha < 1.0 on EVERY state lets the real Grass material texture show through everywhere.
-- STATE_TALL and STATE_BLOCKED share the exact same subtle tint (alpha=0.14) so zero square blotches appear.
local TINT_UNCUT_COLOR = Color3.fromRGB(42, 74, 28)
local TINT_UNCUT_ALPHA = 0.14 -- 36/255: 86% real Grass texture visible, subtly deeper wild meadow

local TINT_STRIPE_A_COLOR = Color3.fromRGB(154, 232, 92)
local TINT_STRIPE_A_ALPHA = 0.44 -- 112/255: bright freshly-mown stripe with 56% Grass texture visible

local TINT_STRIPE_B_COLOR = Color3.fromRGB(102, 184, 62)
local TINT_STRIPE_B_ALPHA = 0.26 -- 66/255: deeper contrasting stripe with 74% Grass texture visible

-- 3D WedgePart wild grass shades harmonized with LawnSurface RGB(76,160,56) + Golden Hour lighting
local WILD_COLOR_DEEP = Color3.fromRGB(62, 126, 44)
local WILD_COLOR_MID = Color3.fromRGB(74, 144, 52)
local WILD_COLOR_WARM = Color3.fromRGB(92, 156, 58)

local BASE_TUFT_HEIGHT = 1.05
local BLADE_THICKNESS = 0.14
local CUT_TILE_HEIGHT = 0.04

local gridInfo: GridInfo
local clientBuf: buffer
local lawnPart: BasePart
local cellVisuals: { [number]: CellVisual } = {}
local highlightParts: { [number]: BasePart } = {}
local highlightFolder: Folder?
local highlightToken = 0
local stripeImage: EditableImage?
local pixelSize = 1 -- 1 pixel per cell on EditableImage

local function hash01(col: number, row: number, salt: number): number
	local n = math.sin(col * 127.1 + row * 311.7 + salt * 74.7) * 43758.5453123
	return n - math.floor(n)
end

local function wildColorForCell(col: number, row: number, salt: number): Color3
	local t = hash01(col, row, salt)
	if t < 0.5 then
		return WILD_COLOR_DEEP:Lerp(WILD_COLOR_MID, t * 2)
	end
	return WILD_COLOR_MID:Lerp(WILD_COLOR_WARM, (t - 0.5) * 2)
end

local function tintForCell(state: number, stripe: number): (Color3, number)
	if state == Config.STATE_CUT then
		if stripe == Config.STRIPE_B then
			return TINT_STRIPE_B_COLOR, TINT_STRIPE_B_ALPHA
		end
		return TINT_STRIPE_A_COLOR, TINT_STRIPE_A_ALPHA
	end
	-- Identical subtle blending for both STATE_TALL and STATE_BLOCKED (no mismatched square blotches)
	return TINT_UNCUT_COLOR, TINT_UNCUT_ALPHA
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

local function writeStripePixel(index: number, color: Color3, alpha: number)
	if not stripeImage then
		return
	end
	local col = index % gridInfo.cols
	local row = math.floor(index / gridInfo.cols)
	local aByte = math.clamp(math.round(alpha * 255), 0, 255)
	local ok = pcall(function()
		stripeImage:WritePixelsBuffer(
			Vector2.new(col * pixelSize, row * pixelSize),
			Vector2.new(pixelSize, pixelSize),
			buffer.fromstring(string.char(
				math.round(color.R * 255),
				math.round(color.G * 255),
				math.round(color.B * 255),
				aByte
			))
		)
	end)
	if not ok then
		stripeImage = nil
	end
end

local function applyCellVisualState(visual: CellVisual, state: number, stripe: number)
	if state == Config.STATE_TALL then
		visual.bladeA.Size = visual.tallSizeA
		visual.bladeA.CFrame = visual.tallCFA
		visual.bladeA.Color = visual.tallColorA
		visual.bladeA.Transparency = 0

		visual.bladeB.Size = visual.tallSizeB
		visual.bladeB.CFrame = visual.tallCFB
		visual.bladeB.Color = visual.tallColorB
		visual.bladeB.Transparency = 0
	else
		if stripeImage then
			-- EditableImage renders semi-transparent stripes over LawnSurface Grass texture;
			-- hide 3D blades instantly with zero allocation.
			visual.bladeA.Transparency = 1
			visual.bladeB.Transparency = 1
		else
			-- Fallback if EditableImage API is unavailable: semi-transparent interlocked flat stripe tint
			local cutColor, cutAlpha = tintForCell(state, stripe)
			local tileTransparency = 1 - cutAlpha
			visual.bladeA.Size = visual.cutSize
			visual.bladeA.CFrame = visual.cutCFA
			visual.bladeA.Color = cutColor
			visual.bladeA.Transparency = tileTransparency

			visual.bladeB.Size = visual.cutSize
			visual.bladeB.CFrame = visual.cutCFB
			visual.bladeB.Color = cutColor
			visual.bladeB.Transparency = tileTransparency
		end
	end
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

	-- Always write semi-transparent tint for ALL states (including STATE_BLOCKED) so ground blends uniformly
	local tintColor, tintAlpha = tintForCell(state, stripe)
	writeStripePixel(index, tintColor, tintAlpha)

	if state == Config.STATE_BLOCKED then
		return
	end

	local visual = cellVisuals[index + 1]
	if visual then
		applyCellVisualState(visual, state, stripe)
	end
end

local function makeBladePart(parent: Instance): WedgePart
	local wedge = Instance.new("WedgePart")
	wedge.Anchored = true
	wedge.CanCollide = false
	wedge.CanTouch = false
	wedge.CanQuery = false
	wedge.CastShadow = false
	wedge.Material = Enum.Material.SmoothPlastic
	wedge.TopSurface = Enum.SurfaceType.Smooth
	wedge.BottomSurface = Enum.SurfaceType.Smooth
	wedge.Parent = parent
	return wedge
end

local function buildVisuals(initialBuf: buffer)
	local mapFolder = workspace:WaitForChild(Config.MAP_NAME)
	lawnPart = mapFolder:WaitForChild(Config.LAWN_NAME) :: BasePart

	-- Semi-transparent EditableImage Texture overlay on LawnSurface Top face
	-- (Texture on BasePart naturally inherits full PBR shadows & Golden Hour lighting)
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
		decal.Transparency = 0
		decal.Parent = lawnPart
		pcall(function()
			decal.TextureContent = Content.fromObject(img)
		end)
	end

	-- Container for client-side stylized low-poly 3D grass (never replicates to server)
	local oldFolder = workspace:FindFirstChild("ClientGrassVisuals")
	if oldFolder then
		oldFolder:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "ClientGrassVisuals"
	folder.Parent = workspace

	table.clear(cellVisuals)
	local topY = gridInfo.size.Y * 0.5
	local cutSize = Vector3.new(gridInfo.cellSize * 0.99, CUT_TILE_HEIGHT, gridInfo.cellSize * 0.99)
	local builtCells = 0

	for idx = 0, gridInfo.totalCells - 1 do
		local state, stripe = GrassGridCodec.readCell(initialBuf, idx)

		-- Write uniform semi-transparent ground tint for EVERY cell (including STATE_BLOCKED)
		local tintColor, tintAlpha = tintForCell(state, stripe)
		writeStripePixel(idx, tintColor, tintAlpha)

		if state ~= Config.STATE_BLOCKED then
			local col = idx % gridInfo.cols
			local row = math.floor(idx / gridInfo.cols)
			local cx, cz = cellLocalXZ(idx)

			-- Deterministic per-cell variation (consistent across joins & resets)
			local yaw = hash01(col, row, 1) * math.pi * 2
			local hScaleA = 0.84 + hash01(col, row, 2) * 0.34
			local hScaleB = 0.80 + hash01(col, row, 3) * 0.34
			local jitterX = (hash01(col, row, 4) - 0.5) * gridInfo.cellSize * 0.30
			local jitterZ = (hash01(col, row, 5) - 0.5) * gridInfo.cellSize * 0.30
			local tiltA = math.rad(7 + hash01(col, row, 6) * 10)
			local tiltB = math.rad(-(7 + hash01(col, row, 7) * 10))
			local bladeSpanA = gridInfo.cellSize * (0.76 + hash01(col, row, 8) * 0.22)
			local bladeSpanB = gridInfo.cellSize * (0.72 + hash01(col, row, 9) * 0.22)

			local hA = BASE_TUFT_HEIGHT * hScaleA
			local hB = BASE_TUFT_HEIGHT * hScaleB
			local tallSizeA = Vector3.new(BLADE_THICKNESS, hA, bladeSpanA)
			local tallSizeB = Vector3.new(BLADE_THICKNESS, hB, bladeSpanB)

			local basePos = Vector3.new(cx + jitterX, topY, cz + jitterZ)
			local tallCFA = gridInfo.origin
				* CFrame.new(basePos + Vector3.new(0, hA * 0.46, 0))
				* CFrame.Angles(0, yaw, tiltA)
			local tallCFB = gridInfo.origin
				* CFrame.new(basePos + Vector3.new(0, hB * 0.46, 0))
				* CFrame.Angles(0, yaw + math.pi * 0.5, tiltB)

			local cutBase = gridInfo.origin * CFrame.new(cx, topY + CUT_TILE_HEIGHT * 0.5, cz)
			local cutCFA = cutBase
			local cutCFB = cutBase * CFrame.Angles(math.pi, 0, 0)

			local bladeA = makeBladePart(folder)
			local bladeB = makeBladePart(folder)

			local visual: CellVisual = {
				bladeA = bladeA,
				bladeB = bladeB,
				tallCFA = tallCFA,
				tallCFB = tallCFB,
				tallSizeA = tallSizeA,
				tallSizeB = tallSizeB,
				tallColorA = wildColorForCell(col, row, 10),
				tallColorB = wildColorForCell(col, row, 11),
				cutCFA = cutCFA,
				cutCFB = cutCFB,
				cutSize = cutSize,
			}

			cellVisuals[idx + 1] = visual
			applyCellVisualState(visual, state, stripe)
			builtCells += 1
		end

		if (idx + 1) % 250 == 0 then
			task.wait()
		end
	end

	print(string.format(
		"[GrassGridRenderer] Built textured-blend grass: %d cells, %d WedgeParts (~%d tris, EditableImage=%s, alpha={uncut=%.2f, A=%.2f, B=%.2f})",
		builtCells,
		builtCells * 2,
		builtCells * 16,
		tostring(stripeImage ~= nil),
		TINT_UNCUT_ALPHA,
		TINT_STRIPE_A_ALPHA,
		TINT_STRIPE_B_ALPHA
	))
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

	-- "Kacamata Baca Pak Tua" via InputManager (Keyboard [H], Gamepad D-Up, Mobile SCAN)
	InputManager.onPressed("ScanRemaining", triggerUncutScan)
end

return GrassGridRenderer
