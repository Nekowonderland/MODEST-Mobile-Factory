-- MATTER LINK --
-- Armor equipment that works on the logistic requests of the player like robots would: missing items come
-- from the Data Network, the trash slots go back into it. Every item costs Quatron out of the Quatron Cells
-- in the same armor; they are charged from the Internal Quatron Cube on the levels of the Mobile Factory.
-- The switch for personal logistics of Factorio also stops the link.
--   MFMatterLink:  on the levels, near the Mobile Factory or near a connected Access Point
--   MFMatterLink2: on the whole planet of one of them, faster
-- A cell holds "units" (Quatron with purity 1): a higher purity charges cheaper.
-- Numbers: _mfNetworkConfig.link, map settings MF-link-speed (0 = off) and MF-link-quatron.

ML = {}

local config = _mfNetworkConfig.link

local function setting(name, default)
	local entry = settings.global[name]
	return entry ~= nil and entry.value or default
end

-------------------------------------------------- Equipment --------------------------------------------------

local function gridOf(player)
	local inv = player.get_inventory(defines.inventory.character_armor)
	if inv == nil or #inv < 1 or inv[1].valid_for_read == false then return nil end
	return inv[1].grid
end

-- Best link (config entry) and all cells of a grid --
local function parts(grid)
	local link, cells = nil, {}
	for _, equipment in pairs(grid.equipment) do
		if equipment.type ~= "equipment-ghost" then
			local tier = config.tiers[equipment.name]
			if tier ~= nil and (link == nil or tier.speed > link.speed) then link = tier end
			if equipment.name == "MFQuatronBattery" then table.insert(cells, equipment) end
		end
	end
	return link, cells
end

local function charge(cells)
	local sum = 0
	for _, cell in ipairs(cells) do sum = sum + cell.energy end
	return sum / config.joule
end

-- Put units into the cells, return what didn't fit --
local function fill(cells, units)
	for _, cell in ipairs(cells) do
		local part = math.min(units, (cell.max_energy - cell.energy) / config.joule)
		if part > 0 then
			cell.energy = cell.energy + part * config.joule
			units = units - part
		end
	end
	return units
end

local function drain(cells, units)
	for _, cell in ipairs(cells) do
		local part = math.min(units, cell.energy / config.joule)
		cell.energy = cell.energy - part * config.joule
		units = units - part
	end
end

-- Cells lose their energy when they are taken out: the player gets it back into the next one --
function ML.equipmentRemoved(event)
	local MFPlayer = getMFPlayer(event.player_index)
	local known = MFPlayer ~= nil and MFPlayer.link or nil
	if known == nil or event.equipment ~= "MFQuatronBattery" or event.grid.valid == false or known.grid ~= event.grid.unique_id then return end
	local _, cells = parts(event.grid)
	local now = charge(cells)
	known.refund = (known.refund or 0) + math.max(0, known.charge - now)
	known.charge = now
end

-------------------------------------------------- Connection --------------------------------------------------

local function near(a, b, range)
	return range == nil or (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 <= range * range
end

-- Is the network in reach? Return "inside", "near" or nil and the Interplanetary Uplink in use --
function ML.connection(character, MF, tier)
	local surface, position = character.surface, character.position
	if getMFBySurface(surface) == MF then return "inside" end
	if MF.ent ~= nil and MF.ent.valid and MF.ent.surface == surface and near(MF.ent.position, position, tier.range) then return "near" end
	local link = nil
	for _, ap in pairs(storage.networkAccessPointTable) do
		if ap.ent ~= nil and ap.ent.valid and ap.dataNetwork == MF.dataNetwork and ap.ent.surface == surface
			and near(ap.ent.position, position, tier.range) and CN.isCoupled(ap) and CN.isPowered(ap) then
			local remote = CN.remoteLink(ap)
			if remote == nil then return "near" end
			link = remote
		end
	end
	if link ~= nil then return "near", link end
	return nil
end

-------------------------------------------------- Transfer --------------------------------------------------

-- What the player carries: like Factorio everything but the trash slots --
local carried = {"character_main", "character_guns", "character_ammo", "character_armor"}
local function countOf(player, name, quality)
	local count = 0
	for _, key in ipairs(carried) do
		local inv = player.get_inventory(defines.inventory[key])
		if inv ~= nil then count = count + inv.get_item_count({name=name, quality=quality}) end
	end
	local cursor = player.cursor_stack
	if cursor ~= nil and cursor.valid_for_read and cursor.name == name and cursor.quality.name == quality then count = count + cursor.count end
	return count
end

-- Items on their way by robots --
local function onTheWay(point, name, quality)
	local count = 0
	for _, entry in pairs(point.targeted_items_deliver) do
		if entry.name == name and IS.quality(entry.quality) == quality then count = count + entry.count end
	end
	return count
end

local function sendTrash(player, dn, budget)
	local moved = 0
	local trash = player.get_inventory(defines.inventory.character_trash)
	for _, entry in ipairs(IS.inventoryEntries(trash)) do
		local count = math.min(entry.count, budget - moved)
		if count <= 0 then break end
		if dn:canAcceptItem(entry.name, count, entry.quality) then
			local removed, spoil = IS.takeFromInventory(trash, entry.name, entry.quality, count)
			local added = removed > 0 and dn:addItems(entry.name, removed, entry.quality, spoil) or 0
			if added < removed then trash.insert(IS.stackDef(entry.name, removed - added, entry.quality, spoil)) end
			moved = moved + added
		end
	end
	return moved
end

local function fetchRequests(player, point, dn, budget)
	local moved = 0
	local main = player.get_main_inventory()
	if main == nil then return 0 end
	for _, filter in pairs(point.filters or {}) do
		if moved >= budget then break end
		if filter.name ~= nil and (filter.type == nil or filter.type == "item") and prototypes.item[filter.name] ~= nil and filter.count > 0 then
			-- A request always has one exact quality, Factorio allows no ranges here --
			local name, quality = filter.name, IS.quality(filter.quality)
			local missing = filter.count - countOf(player, name, quality)
			if missing > 0 then missing = missing - onTheWay(point, name, quality) end
			local stock = dn:hasItem(name, quality)
			-- The reserve for breeding stays in the network --
			if quality == IS.defaultQuality then stock = math.min(stock, dn:hasItem(name) - dn:reserve(name)) end
			local count = math.min(missing, stock, budget - moved, main.get_insertable_count({name=name, quality=quality}))
			if count > 0 then
				local removed, spoil = dn:getItem(name, count, quality)
				local inserted = removed > 0 and main.insert(IS.stackDef(name, removed, quality, spoil)) or 0
				if inserted < removed then dn:returnItems(name, removed - inserted, quality, spoil) end
				moved = moved + inserted
			end
		end
	end
	return moved
end

-------------------------------------------------- Update --------------------------------------------------

function ML.updatePlayer(player)
	local speed = setting("MF-link-speed", config.speed)
	if speed <= 0 or player.character == nil then return end
	local MFPlayer, MF = getMFPlayer(player.name), getMF(player.name)
	if MFPlayer == nil or MF == nil or MF.dataNetwork == nil then return end
	local grid = gridOf(player)
	if grid == nil then return end
	local tier, cells = parts(grid)
	if tier == nil and #cells == 0 then return end
	MFPlayer.link = MFPlayer.link or {}
	local state = MFPlayer.link

	if (state.refund or 0) > 0 then state.refund = fill(cells, state.refund) end
	local place, remote = ML.connection(player.character, MF, tier or config.tiers.MFMatterLink)

	-- Charge --
	local cube = MF.internalQuatronObj
	if place == "inside" and cube ~= nil and cube.ent ~= nil and cube.ent.valid then
		local divisor = math.max(1, EI.energyLevel(cube) or 1) ^ _mfNetworkConfig.quatronCostPower
		local units = math.min(config.chargeSpeed, EI.energy(cube) * divisor)
		local used = units > 0 and units - fill(cells, units) or 0
		if used > 0 then EI.removeEnergy(cube, used / divisor) end
	end

	local point = player.character.get_requester_point()
	if tier ~= nil and place ~= nil and point ~= nil and point.enabled then
		local price = setting("MF-link-quatron", config.quatron)
		local stock = charge(cells)
		local budget = math.floor(speed * tier.speed)
		if price > 0 then budget = math.min(budget, math.floor(stock / price + 0.0001)) end
		if remote ~= nil then budget = math.min(budget, remote:budget()) end
		if budget > 0 then
			local moved = sendTrash(player, MF.dataNetwork, budget)
			moved = moved + fetchRequests(player, point, MF.dataNetwork, budget - moved)
			if moved > 0 then
				drain(cells, moved * price)
				if remote ~= nil then remote:spend(moved) end
			end
			state.empty = nil
		elseif price > 0 and stock < price and state.empty ~= true then
			-- Say it once --
			state.empty = true
			player.print({"gui-description.MLEmpty"})
		end
	end
	state.grid, state.charge = grid.unique_id, charge(cells)
end

function ML.update()
	for _, player in pairs(game.connected_players) do ML.updatePlayer(player) end
end
