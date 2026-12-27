--!strict

local GrassGridCodec = {}

-- Each cell uses 2 bytes:
--   offset + 0 (u8): state (0 = cut, 1 = tall)
--   offset + 1 (u8): stripe direction (0 = none, 1 = stripe A, 2 = stripe B)
local BYTES_PER_CELL = 2
local BYTES_PER_DELTA = 4 -- u16 cellIndex + u8 state + u8 stripe

GrassGridCodec.BYTES_PER_CELL = BYTES_PER_CELL
GrassGridCodec.BYTES_PER_DELTA = BYTES_PER_DELTA

export type CellDelta = {
	index: number,
	state: number,
	stripe: number,
}

function GrassGridCodec.createBuffer(totalCells: number, initialState: number): buffer
	local buf = buffer.create(totalCells * BYTES_PER_CELL)
	for i = 0, totalCells - 1 do
		local offset = i * BYTES_PER_CELL
		buffer.writeu8(buf, offset, initialState)
		buffer.writeu8(buf, offset + 1, 0)
	end
	return buf
end

function GrassGridCodec.readCell(buf: buffer, index: number): (number, number)
	local offset = index * BYTES_PER_CELL
	return buffer.readu8(buf, offset), buffer.readu8(buf, offset + 1)
end

function GrassGridCodec.writeCell(buf: buffer, index: number, state: number, stripe: number)
	local offset = index * BYTES_PER_CELL
	buffer.writeu8(buf, offset, state)
	buffer.writeu8(buf, offset + 1, stripe)
end

function GrassGridCodec.encodeDeltas(deltas: { CellDelta }): buffer
	local count = #deltas
	local buf = buffer.create(count * BYTES_PER_DELTA)
	for i = 1, count do
		local d = deltas[i]
		local offset = (i - 1) * BYTES_PER_DELTA
		buffer.writeu16(buf, offset, d.index)
		buffer.writeu8(buf, offset + 2, d.state)
		buffer.writeu8(buf, offset + 3, d.stripe)
	end
	return buf
end

function GrassGridCodec.decodeDeltas(buf: buffer): { CellDelta }
	local len = buffer.len(buf)
	local count = math.floor(len / BYTES_PER_DELTA)
	local deltas = table.create(count)
	for i = 0, count - 1 do
		local offset = i * BYTES_PER_DELTA
		table.insert(deltas, {
			index = buffer.readu16(buf, offset),
			state = buffer.readu8(buf, offset + 2),
			stripe = buffer.readu8(buf, offset + 3),
		})
	end
	return deltas
end

return GrassGridCodec
