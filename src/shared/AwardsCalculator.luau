--!strict

local AwardsCalculator = {}

export type PlayerRoundStats = {
	name: string,
	cellsCut: number,
	gnomeHits: number,
	coffeesDrunk: number,
	bumps: number,
}

export type AwardEntry = {
	title: string,
	playerName: string,
	detail: string,
}

local function sortedEntries(statsByUserId: { [number]: PlayerRoundStats }): { { userId: number, stat: PlayerRoundStats } }
	local list = {}
	for userId, stat in pairs(statsByUserId) do
		table.insert(list, { userId = userId, stat = stat })
	end
	table.sort(list, function(a, b)
		return a.userId < b.userId
	end)
	return list
end

function AwardsCalculator.compute(statsByUserId: { [number]: PlayerRoundStats }): { AwardEntry }
	local list = sortedEntries(statsByUserId)
	if #list == 0 then
		return {}
	end

	local awards: { AwardEntry } = {}

	-- 1. Si Paling Rajin (highest cellsCut > 0)
	local topCut = list[1]
	for i = 2, #list do
		if list[i].stat.cellsCut > topCut.stat.cellsCut then
			topCut = list[i]
		end
	end
	if topCut.stat.cellsCut > 0 then
		table.insert(awards, {
			title = "Si Paling Rajin",
			playerName = topCut.stat.name,
			detail = string.format("%d petak rumput", topCut.stat.cellsCut),
		})
	end

	-- 2. Si Tukang Rusak Properti (gnomeHits > 0, or bumps >= 2)
	local topDamage = list[1]
	for i = 2, #list do
		local a = list[i].stat
		local b = topDamage.stat
		if a.gnomeHits > b.gnomeHits or (a.gnomeHits == b.gnomeHits and a.bumps > b.bumps) then
			topDamage = list[i]
		end
	end
	if topDamage.stat.gnomeHits > 0 then
		table.insert(awards, {
			title = "Si Tukang Rusak Properti",
			playerName = topDamage.stat.name,
			detail = string.format("%d kurcaci korban", topDamage.stat.gnomeHits),
		})
	elseif topDamage.stat.bumps >= 2 then
		table.insert(awards, {
			title = "Si Tukang Senggol",
			playerName = topDamage.stat.name,
			detail = string.format("%d tabrakan mower", topDamage.stat.bumps),
		})
	end

	-- 3. Si Pecandu Kopi Saset (coffeesDrunk > 0)
	local topCoffee = list[1]
	for i = 2, #list do
		if list[i].stat.coffeesDrunk > topCoffee.stat.coffeesDrunk then
			topCoffee = list[i]
		end
	end
	if topCoffee.stat.coffeesDrunk > 0 then
		table.insert(awards, {
			title = "Si Pecandu Kopi Saset",
			playerName = topCoffee.stat.name,
			detail = string.format("%d gelas kopi", topCoffee.stat.coffeesDrunk),
		})
	end

	-- 4. Si Pensiunan Santai (lowest cellsCut when >= 2 players and someone else cut more)
	if #list >= 2 and topCut.stat.cellsCut > 0 then
		local lowCut = list[1]
		for i = 2, #list do
			if list[i].stat.cellsCut < lowCut.stat.cellsCut then
				lowCut = list[i]
			end
		end
		if lowCut.userId ~= topCut.userId then
			table.insert(awards, {
				title = "Si Pensiunan Santai",
				playerName = lowCut.stat.name,
				detail = string.format("%d petak rumput", lowCut.stat.cellsCut),
			})
		end
	end

	return awards
end

return AwardsCalculator
