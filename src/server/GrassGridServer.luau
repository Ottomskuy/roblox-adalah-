--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local GrassGridCodec = require(Shared:WaitForChild("GrassGridCodec"))

local GrassGridServer = {}

export type GridInfo = {
	cols: number,
	rows: number,
	cellSize: number,
	targetCoverage: number,
	origin: CFrame,
	size: Vector3,
	totalCells: number,
	totalCuttableCells: number,
}

local gridBuf: buffer
local gridInfo: GridInfo
local cutCount = 0
local pendingDeltas: { GrassGridCodec.CellDelta } = {}
local deltaRemote: RemoteEvent
local snapshotRemote: RemoteFunction
local lawnPart: BasePart
local targetReached = false
local targetReachedCallbacks: { () -> () } = {}
local cellsCutCallbacks: { (Player?, number) -> () } = {}

local function cellIndex(col: number, row: number): number
	return row * gridInfo.cols + col
end

local function cellCenterWorld(col: number, row: number): Vector3
	local halfX = gridInfo.size.X * 0.5
	local halfZ = gridInfo.size.Z * 0.5
	local cx = -halfX + (col + 0.5) * gridInfo.cellSize
	local cz = -halfZ + (row + 0.5) * gridInfo.cellSize
	return gridInfo.origin:PointToWorldSpace(Vector3.new(cx, gridInfo.size.Y * 0.5, cz))
end

local function isWorldPointInsideLawn(worldPos: Vector3): boolean
	local localPos = gridInfo.origin:PointToObjectSpace(worldPos)
	local halfX = gridInfo.size.X * 0.5
	local halfZ = gridInfo.size.Z * 0.5
	return math.abs(localPos.X) <= halfX and math.abs(localPos.Z) <= halfZ
end

function GrassGridServer.getCoverage(): number
	if gridInfo.totalCuttableCells == 0 then
		return 1
	end
	return math.clamp(cutCount / gridInfo.totalCuttableCells, 0, 1)
end

function GrassGridServer.getTargetCoverage(): number
	return gridInfo.targetCoverage
end

function GrassGridServer.onTargetReached(cb: () -> ())
	table.insert(targetReachedCallbacks, cb)
end

function GrassGridServer.onCellsCut(cb: (Player?, number) -> ())
	table.insert(cellsCutCallbacks, cb)
end

function GrassGridServer.getSnapshot()
	return {
		info = gridInfo,
		buffer = gridBuf,
		cutCount = cutCount,
		targetReached = targetReached,
	}
end

function GrassGridServer.resetGrid()
	if not gridInfo or not gridBuf then
		return
	end
	for idx = 0, gridInfo.totalCells - 1 do
		local curState, _ = GrassGridCodec.readCell(gridBuf, idx)
		if curState ~= Config.STATE_BLOCKED then
			GrassGridCodec.writeCell(gridBuf, idx, Config.STATE_TALL, Config.STRIPE_NONE)
		end
	end
	cutCount = 0
	targetReached = false
	table.clear(pendingDeltas)
	lawnPart:SetAttribute("TargetReached", false)
	lawnPart:SetAttribute("Coverage", 0)
end

function GrassGridServer.isDeckOverLawn(deckCFrame: CFrame, cutWidth: number, cutLength: number): boolean
	local halfW = cutWidth * 0.5
	local halfL = cutLength * 0.5
	if isWorldPointInsideLawn(deckCFrame.Position) then
		return true
	end
	local corners = {
		Vector3.new(-halfW, 0, -halfL),
		Vector3.new(halfW, 0, -halfL),
		Vector3.new(-halfW, 0, halfL),
		Vector3.new(halfW, 0, halfL),
	}
	for i = 1, 4 do
		if isWorldPointInsideLawn(deckCFrame:PointToWorldSpace(corners[i])) then
			return true
		end
	end
	return false
end

function GrassGridServer.cutArea(deckCFrame: CFrame, cutWidth: number, cutLength: number, actor: Player?): number
	-- Determine stripe direction from mower heading
	local localFwd = gridInfo.origin:VectorToObjectSpace(deckCFrame.LookVector)
	local stripe = if math.abs(localFwd.Z) >= math.abs(localFwd.X)
		then Config.STRIPE_A
		else Config.STRIPE_B

	local halfX = gridInfo.size.X * 0.5
	local halfZ = gridInfo.size.Z * 0.5
	local halfW = cutWidth * 0.5
	local halfL = cutLength * 0.5
	local cellPad = gridInfo.cellSize * 0.45

	-- Project the 4 oriented BladeDeck corners into LawnSurface local space to get tight AABB bounds
	local minLX, maxLX = math.huge, -math.huge
	local minLZ, maxLZ = math.huge, -math.huge
	local localCorners = {
		Vector3.new(-halfW, 0, -halfL),
		Vector3.new(halfW, 0, -halfL),
		Vector3.new(-halfW, 0, halfL),
		Vector3.new(halfW, 0, halfL),
	}
	for i = 1, 4 do
		local worldCorner = deckCFrame:PointToWorldSpace(localCorners[i])
		local lawnLocal = gridInfo.origin:PointToObjectSpace(worldCorner)
		if lawnLocal.X < minLX then minLX = lawnLocal.X end
		if lawnLocal.X > maxLX then maxLX = lawnLocal.X end
		if lawnLocal.Z < minLZ then minLZ = lawnLocal.Z end
		if lawnLocal.Z > maxLZ then maxLZ = lawnLocal.Z end
	end

	local minCol = math.clamp(math.floor((minLX - cellPad + halfX) / gridInfo.cellSize), 0, gridInfo.cols - 1)
	local maxCol = math.clamp(math.floor((maxLX + cellPad + halfX) / gridInfo.cellSize), 0, gridInfo.cols - 1)
	local minRow = math.clamp(math.floor((minLZ - cellPad + halfZ) / gridInfo.cellSize), 0, gridInfo.rows - 1)
	local maxRow = math.clamp(math.floor((maxLZ + cellPad + halfZ) / gridInfo.cellSize), 0, gridInfo.rows - 1)

	local newlyCut = 0
	local deckInv = deckCFrame:Inverse()

	for row = minRow, maxRow do
		for col = minCol, maxCol do
			local idx = cellIndex(col, row)
			local curState, curStripe = GrassGridCodec.readCell(gridBuf, idx)
			if curState == Config.STATE_BLOCKED then
				continue
			end

			-- Exact OBB check against rotated BladeDeck footprint (with slight edge pad)
			local worldPos = cellCenterWorld(col, row)
			local rel = deckInv:PointToWorldSpace(worldPos)
			if math.abs(rel.X) <= (halfW + cellPad) and math.abs(rel.Z) <= (halfL + cellPad) then
				if curState ~= Config.STATE_CUT or curStripe ~= stripe then
					if curState == Config.STATE_TALL then
						cutCount += 1
						newlyCut += 1
					end
					GrassGridCodec.writeCell(gridBuf, idx, Config.STATE_CUT, stripe)
					table.insert(pendingDeltas, {
						index = idx,
						state = Config.STATE_CUT,
						stripe = stripe,
					})
				end
			end
		end
	end

	if newlyCut > 0 then
		for i = 1, #cellsCutCallbacks do
			task.spawn(cellsCutCallbacks[i], actor, newlyCut)
		end
	end

	if not targetReached and GrassGridServer.getCoverage() >= gridInfo.targetCoverage then
		targetReached = true
		lawnPart:SetAttribute("TargetReached", true)
		for i = 1, #targetReachedCallbacks do
			task.spawn(targetReachedCallbacks[i])
		end
	end

	return newlyCut
end

function GrassGridServer.getStripeForDirection(worldDir: Vector3): number
	local localDir = gridInfo.origin:VectorToObjectSpace(worldDir)
	return if math.abs(localDir.Z) >= math.abs(localDir.X)
		then Config.STRIPE_A
		else Config.STRIPE_B
end

function GrassGridServer.cutCircle(worldPos: Vector3, radius: number, stripeDir: number, actor: Player?): number
	local localCenter = gridInfo.origin:PointToObjectSpace(worldPos)
	local halfX = gridInfo.size.X * 0.5
	local halfZ = gridInfo.size.Z * 0.5
	local cellPad = gridInfo.cellSize * 0.4

	local minCol = math.clamp(math.floor((localCenter.X - radius - cellPad + halfX) / gridInfo.cellSize), 0, gridInfo.cols - 1)
	local maxCol = math.clamp(math.floor((localCenter.X + radius + cellPad + halfX) / gridInfo.cellSize), 0, gridInfo.cols - 1)
	local minRow = math.clamp(math.floor((localCenter.Z - radius - cellPad + halfZ) / gridInfo.cellSize), 0, gridInfo.rows - 1)
	local maxRow = math.clamp(math.floor((localCenter.Z + radius + cellPad + halfZ) / gridInfo.cellSize), 0, gridInfo.rows - 1)

	local effectiveR = radius + cellPad * 0.5
	local effectiveR2 = effectiveR * effectiveR
	local newlyCut = 0

	for row = minRow, maxRow do
		for col = minCol, maxCol do
			local idx = cellIndex(col, row)
			local curState, curStripe = GrassGridCodec.readCell(gridBuf, idx)
			if curState == Config.STATE_BLOCKED then
				continue
			end

			local cx = -halfX + (col + 0.5) * gridInfo.cellSize
			local cz = -halfZ + (row + 0.5) * gridInfo.cellSize
			local dx = cx - localCenter.X
			local dz = cz - localCenter.Z

			if (dx * dx + dz * dz) <= effectiveR2 then
				if curState ~= Config.STATE_CUT or curStripe ~= stripeDir then
					if curState == Config.STATE_TALL then
						cutCount += 1
						newlyCut += 1
					end
					GrassGridCodec.writeCell(gridBuf, idx, Config.STATE_CUT, stripeDir)
					table.insert(pendingDeltas, {
						index = idx,
						state = Config.STATE_CUT,
						stripe = stripeDir,
					})
				end
			end
		end
	end

	if newlyCut > 0 then
		for i = 1, #cellsCutCallbacks do
			task.spawn(cellsCutCallbacks[i], actor, newlyCut)
		end
	end

	if not targetReached and GrassGridServer.getCoverage() >= gridInfo.targetCoverage then
		targetReached = true
		lawnPart:SetAttribute("TargetReached", true)
		for i = 1, #targetReachedCallbacks do
			task.spawn(targetReachedCallbacks[i])
		end
	end

	return newlyCut
end

local function filterNonCuttableCells(): number
	local overlapParams = OverlapParams.new()
	overlapParams.FilterType = Enum.RaycastFilterType.Exclude
	local excludeList: { Instance } = { lawnPart }
	local mower = workspace:FindFirstChild(Config.MOWER_NAME)
	if mower then
		table.insert(excludeList, mower)
	end
	overlapParams.FilterDescendantsInstances = excludeList

	local checkSize = Vector3.new(gridInfo.cellSize * 0.85, 3.8, gridInfo.cellSize * 0.85)
	local cuttable = 0

	for row = 0, gridInfo.rows - 1 do
		for col = 0, gridInfo.cols - 1 do
			local idx = cellIndex(col, row)
			local topPos = cellCenterWorld(col, row)
			local boxCF = CFrame.new(topPos + Vector3.new(0, 2.05, 0))
			local hits = workspace:GetPartBoundsInBox(boxCF, checkSize, overlapParams)

			local blocked = false
			for i = 1, #hits do
				local hit = hits[i]
				-- Static collidable obstacles (trees, rocks, house, fence, sidewalk) block cutting
				if hit.Anchored and hit.CanCollide then
					blocked = true
					break
				end
			end

			if blocked then
				GrassGridCodec.writeCell(gridBuf, idx, Config.STATE_BLOCKED, Config.STRIPE_NONE)
			else
				cuttable += 1
			end
		end
	end

	return cuttable
end

function GrassGridServer.init(remotesFolder: Folder)
	local mapFolder = workspace:WaitForChild(Config.MAP_NAME)
	lawnPart = mapFolder:WaitForChild(Config.LAWN_NAME) :: BasePart

	local cellSize = (lawnPart:GetAttribute("CellSize") :: number?) or Config.DEFAULT_CELL_SIZE
	local targetCoverage = (lawnPart:GetAttribute("TargetCoverage") :: number?) or Config.DEFAULT_TARGET_COVERAGE
	local size = lawnPart.Size

	local cols = math.max(1, math.floor(size.X / cellSize))
	local rows = math.max(1, math.floor(size.Z / cellSize))
	local totalCells = cols * rows

	gridInfo = {
		cols = cols,
		rows = rows,
		cellSize = cellSize,
		targetCoverage = targetCoverage,
		origin = lawnPart.CFrame,
		size = size,
		totalCells = totalCells,
		totalCuttableCells = totalCells,
	}

	gridBuf = GrassGridCodec.createBuffer(totalCells, Config.STATE_TALL)
	local cuttable = filterNonCuttableCells()
	gridInfo.totalCuttableCells = cuttable

	cutCount = 0
	targetReached = false
	lawnPart:SetAttribute("TargetReached", false)
	lawnPart:SetAttribute("Coverage", 0)

	-- Remotes
	deltaRemote = remotesFolder:FindFirstChild(Config.REMOTE_GRASS_DELTA) :: RemoteEvent
	if not deltaRemote then
		deltaRemote = Instance.new("RemoteEvent")
		deltaRemote.Name = Config.REMOTE_GRASS_DELTA
		deltaRemote.Parent = remotesFolder
	end

	snapshotRemote = remotesFolder:FindFirstChild(Config.REMOTE_GRASS_SNAPSHOT) :: RemoteFunction
	if not snapshotRemote then
		snapshotRemote = Instance.new("RemoteFunction")
		snapshotRemote.Name = Config.REMOTE_GRASS_SNAPSHOT
		snapshotRemote.Parent = remotesFolder
	end

	snapshotRemote.OnServerInvoke = function(_player: Player)
		return GrassGridServer.getSnapshot()
	end

	-- Batched delta broadcast loop
	task.spawn(function()
		while true do
			task.wait(Config.BATCH_INTERVAL)
			if #pendingDeltas > 0 then
				local batch = pendingDeltas
				pendingDeltas = {}
				local encoded = GrassGridCodec.encodeDeltas(batch)
				local cov = GrassGridServer.getCoverage()
				lawnPart:SetAttribute("Coverage", cov)
				deltaRemote:FireAllClients(encoded, cov, targetReached)
			end
		end
	end)

	print(string.format(
		"[GrassGridServer] Initialized %dx%d grid (%d cuttable / %d total, %d blocked, CellSize=%.1f, Target=%.0f%%)",
		cols, rows, cuttable, totalCells, totalCells - cuttable, cellSize, targetCoverage * 100
	))
end

return GrassGridServer
