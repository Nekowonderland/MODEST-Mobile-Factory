-- CONSTRUCTION LASERS OF THE MOBILE FACTORY --
-- Two lasers with their own switch, both unlocked by the technology "TechConstructionLaser":
--   * Build Laser: revives ghosts (entities and tiles), applies upgrade orders and fills item
--     requests (modules, fuel, ...). Everything is paid with Items of the Data Network.
--   * Deconstruction Laser: mines everything marked for deconstruction and sends the Items to the
--     Data Network. Items carrying data (e.g. a charged Energy Cube) go into the vehicle's trunk.
-- Both work around the vehicle only and have their own budget (MF:getConstructionSpeed), they do not
-- compete with the Energy/Quatron/Fluid/Logistic Lasers. Constants: utils/settings.lua.

-- Return the radius of the Construction Lasers --
function MF:getConstructionRadius()
	return self:getLaserRadius() * _mfConstructionRadiusFactor
end

-- Return the number of operations per second of each Construction Laser --
function MF:getConstructionSpeed()
	return math.min(_mfConstructionMaxSpeed, _mfConstructionPerLaser * self:getLaserNumber() * self:getLaserPower())
end

-- Draw the Beam and pay for one operation --
local function finishOperation(MF, beam, position)
	MF.ent.surface.create_entity{name=beam, duration=60, position=MF.ent.position, target_position=position, source_position={MF.ent.position.x, MF.ent.position.y}}
	EI.removeEnergy(MF.internalEnergyObj, _mfConstructionEnergy)
end

local function hasEnergy(MF)
	return EI.energy(MF.internalEnergyObj) >= _mfConstructionEnergy
end

-- Is this one of the Mobile Factory vehicles? They are never built or mined by a Laser --
local function isMobileFactory(name)
	return string.match(name, "MobileFactory") ~= nil
end

-- Can the stack be stored as a plain counter? Items with tags are fine as long as they are empty --
local function isPlain(stack)
	if IS.isPlainStack(stack) then return true end
	return stack.is_item_with_tags == true and next(stack.tags) == nil
end

-- Send the whole content of a script inventory to the Data Network, then the trunk, then the ground --
local function storeInventory(MF, inv, surface, position)
	local trunk = MF.ent.get_inventory(defines.inventory.car_trunk)
	for i = 1, #inv do
		local stack = inv[i]
		if stack.valid_for_read and isPlain(stack) then
			local quality, spoil = IS.stackInfos(stack)
			local added = MF.dataNetwork:addItems(stack.name, stack.count, quality, spoil)
			if added >= stack.count then stack.clear() elseif added > 0 then stack.count = stack.count - added end
		end
		if stack.valid_for_read and trunk ~= nil then
			local added = trunk.insert(stack)
			if added >= stack.count then stack.clear() elseif added > 0 then stack.count = stack.count - added end
		end
		if stack.valid_for_read then
			surface.spill_item_stack{position=position, stack=stack, allow_belts=false}
			stack.clear()
		end
	end
end

-- Run func with a temporary script inventory that is always destroyed again --
local function withInventory(size, func)
	local inv = game.create_inventory(size)
	local ok, result = pcall(func, inv)
	inv.destroy()
	if ok == false then error(result, 0) end
	return result
end

-- Return the first Item of the list the Data Network has enough of: {name=, count=} --
local function findItem(MF, items, quality, factor)
	for _, item in pairs(items or {}) do
		local count = item.count * (factor or 1)
		if MF.dataNetwork:hasItem(item.name, quality) >= count then return {name=item.name, count=count} end
	end
	return nil
end

----------------------------------------------- Build Laser -----------------------------------------------
-- All build functions return true if something was done --

-- Entity or Tile Ghost --
local function buildGhost(MF, ghost)
	if ghost.type == "entity-ghost" and isMobileFactory(ghost.ghost_name) then return false end
	local surface, position = ghost.surface, ghost.position
	local quality = IS.quality(ghost.quality)
	local item = findItem(MF, ghost.ghost_prototype.items_to_place_this, quality)
	if item == nil then return false end
	if ghost.type == "entity-ghost" and surface.can_place_entity{name=ghost.ghost_name, position=position, direction=ghost.direction, force=ghost.force, build_check_type=defines.build_check_type.ghost_revive} == false then return false end

	-- Pay first: the built event may already use the Data Network --
	local removed, spoil = MF.dataNetwork:getItem(item.name, item.count, quality)
	return withInventory(100, function(inv)
		local collided = ghost.revive{raise_revive=true, overflow=inv}
		if collided == nil then
			-- Something is in the way (no refund if another mod removed the ghost, it gives the Item back itself) --
			if ghost.valid == false then return true end
			MF.dataNetwork:returnItems(item.name, removed, quality, spoil)
			return false
		end
		for _, entry in pairs(collided) do
			inv.insert{name=entry.name, count=entry.count, quality=entry.quality}
		end
		storeInventory(MF, inv, surface, position)
		finishOperation(MF, "BuildBeam", position)
		return true
	end)
end

-- Entity marked for upgrade --
local function buildUpgrade(MF, entity)
	local target, targetQuality = entity.get_upgrade_target()
	if target == nil then return false end
	-- Structures with saved content would lose it --
	local obj = storage.entsTable[entity.unit_number]
	if obj ~= nil and obj.contentToItemTags ~= nil then return false end
	local surface, position = entity.surface, entity.position
	local quality = IS.quality(targetQuality)
	-- Both ends of an Underground Belt are upgraded together --
	local pair = entity.type == "underground-belt" and entity.neighbours ~= nil
	local item = findItem(MF, target.items_to_place_this, quality, pair and 2 or 1)
	if item == nil then return false end
	return withInventory(200, function(inv)
		local first, second = entity.apply_upgrade(nil, inv)
		if first == nil then return false end
		local count = item.count
		if pair and second == nil then count = count / 2 end
		MF.dataNetwork:getItem(item.name, count, quality)
		storeInventory(MF, inv, surface, position)
		finishOperation(MF, "BuildBeam", position)
		return true
	end)
end

-- Item requests of a built Entity (modules, fuel, ammo, ...) --
local function buildItemRequest(MF, proxy)
	local target = proxy.proxy_target
	if target == nil or target.valid == false then return false end
	local surface, position = proxy.surface, proxy.position
	local changed = false

	-- Take the Items out that should be removed --
	local removalPlan = {}
	for _, plan in pairs(proxy.removal_plan or {}) do
		local left = {}
		for _, pos in pairs(plan.items.in_inventory or {}) do
			local inv = target.get_inventory(pos.inventory)
			local stack = inv ~= nil and inv[pos.stack + 1] or nil
			if stack ~= nil and stack.valid_for_read then
				local count = math.min(stack.count, pos.count or 1)
				if isPlain(stack) and MF.dataNetwork:canAcceptItem(stack.name, count, IS.quality(stack.quality)) then
					local quality, spoil = IS.stackInfos(stack)
					local added = MF.dataNetwork:addItems(stack.name, count, quality, spoil)
					if added >= stack.count then stack.clear() else stack.count = stack.count - added end
					if added > 0 then changed = true end
					if added < count then pos.count = count - added; table.insert(left, pos) end
				else
					table.insert(left, pos)
				end
			end
		end
		if #left > 0 or (plan.items.grid_count or 0) > 0 then
			plan.items.in_inventory = left
			table.insert(removalPlan, plan)
		end
	end

	-- Insert the requested Items --
	local insertPlan = {}
	for _, plan in pairs(proxy.insert_plan or {}) do
		local name = type(plan.id.name) == "string" and plan.id.name or plan.id.name.name
		local quality = IS.quality(plan.id.quality)
		local left = {}
		for _, pos in pairs(plan.items.in_inventory or {}) do
			local inv = target.get_inventory(pos.inventory)
			local stack = inv ~= nil and inv[pos.stack + 1] or nil
			local wanted = pos.count or 1
			if stack ~= nil then
				local present = 0
				local free = true
				if stack.valid_for_read then
					present = stack.count
					free = stack.name == name and IS.quality(stack.quality) == quality
				end
				if free then
					local count = math.min(wanted, prototypes.item[name].stack_size - present)
					local got, spoil = 0, 0
					if count > 0 then got, spoil = MF.dataNetwork:getItem(name, count, quality) end
					if got > 0 then
						if stack.set_stack(IS.stackDef(name, present + got, quality, spoil)) then
							wanted = wanted - got
							changed = true
						else
							MF.dataNetwork:returnItems(name, got, quality, spoil)
						end
					end
				end
				if wanted > 0 then pos.count = wanted; table.insert(left, pos) end
			end
		end
		if #left > 0 or (plan.items.grid_count or 0) > 0 then
			plan.items.in_inventory = left
			table.insert(insertPlan, plan)
		end
	end

	if changed == false then return false end
	if #removalPlan == 0 and #insertPlan == 0 then
		proxy.destroy()
	else
		-- An empty plan can remove the proxy, write the filled one first --
		if #insertPlan > 0 then
			proxy.insert_plan = insertPlan
			if proxy.valid then proxy.removal_plan = removalPlan end
		else
			proxy.removal_plan = removalPlan
			if proxy.valid then proxy.insert_plan = insertPlan end
		end
	end
	finishOperation(MF, "BuildBeam", position)
	return true
end

------------------------------------------- Deconstruction Laser -------------------------------------------
-- All mine functions return true if something was done --

-- Tile marked for deconstruction --
local function mineTile(MF, proxy)
	local surface, position = proxy.surface, proxy.position
	local tile = surface.get_tile(position.x, position.y)
	local mined = tile.prototype.mineable_properties
	local hidden = tile.hidden_tile
	if hidden == nil or mined.minable ~= true then return false end
	local doubleHidden = tile.double_hidden_tile
	for _, product in pairs(mined.products or {}) do
		if product.type == "item" and MF.dataNetwork:canAcceptItem(product.name, product.amount or 1) == false then return false end
	end
	surface.set_tiles({{name=hidden, position=tile.position}}, true, false, true, true)
	if doubleHidden ~= nil then surface.set_hidden_tile(tile.position, doubleHidden) end
	for _, product in pairs(mined.products or {}) do
		if product.type == "item" then MF.dataNetwork:addItems(product.name, product.amount or 1) end
	end
	if proxy.valid then proxy.destroy() end
	finishOperation(MF, "DeconstructBeam", position)
	return true
end

-- Cliff marked for deconstruction, costs its explosives --
local function mineCliff(MF, cliff)
	local explosive = cliff.prototype.cliff_explosive_prototype
	if explosive == nil or MF.dataNetwork:hasItem(explosive) < 1 then return false end
	local position = cliff.position
	if cliff.destroy{do_cliff_correction=true, raise_destroy=true} == false then return false end
	MF.dataNetwork:getItem(explosive, 1)
	finishOperation(MF, "DeconstructBeam", position)
	return true
end

-- Item lying on the ground --
local function mineGroundItem(MF, entity)
	local stack = entity.stack
	local surface, position = entity.surface, entity.position
	if isPlain(stack) and MF.dataNetwork:canAcceptItem(stack.name, stack.count, IS.quality(stack.quality)) == false then return false end
	return withInventory(1, function(inv)
		-- Items with data that fit nowhere stay on the ground --
		local trunk = MF.ent.get_inventory(defines.inventory.car_trunk)
		if isPlain(stack) == false and (trunk == nil or trunk.can_insert(stack) == false) then return false end
		inv[1].set_stack(stack)
		entity.destroy()
		storeInventory(MF, inv, surface, position)
		finishOperation(MF, "DeconstructBeam", position)
		return true
	end)
end

-- Entity marked for deconstruction --
local function mineEntity(MF, entity)
	if entity.type == "deconstructible-tile-proxy" then return mineTile(MF, entity) end
	if entity.type == "cliff" then return mineCliff(MF, entity) end
	if entity.type == "item-entity" then return mineGroundItem(MF, entity) end
	if isMobileFactory(entity.name) or entity.minable == false then return false end

	local surface, position = entity.surface, entity.position
	local unit = entity.unit_number
	local obj = unit ~= nil and (storage.entsTable[unit] or storage.objectsTable[unit]) or nil
	-- A filled Resource Catcher turns into another Item, only the Player can take it --
	if obj ~= nil and entity.name == "ResourceCatcher" and obj.filled == true then return false end

	-- The storage must have room for the products and the content --
	local size = 20
	for _, product in pairs(entity.prototype.mineable_properties.products or {}) do
		if product.type == "item" and MF.dataNetwork:canAcceptItem(product.name, product.amount or product.amount_max or 1) == false then return false end
	end
	for i = 1, entity.get_max_inventory_index() do
		local content = entity.get_inventory(i)
		if content ~= nil then
			size = size + #content
			for _, entry in pairs(IS.inventoryEntries(content)) do
				if MF.dataNetwork:canAcceptItem(entry.name, entry.count, entry.quality) == false then return false end
			end
		end
	end

	return withInventory(size + 1, function(inv)
		-- Mining by script has no event buffer: save the content of the Object into a separate Item --
		-- (same as contentToItemTags in Event.somethingWasRemoved) --
		local saved = inv[#inv]
		local objTable = _mfTagsTable[entity.name] ~= nil and _G[_mfTagsTable[entity.name]] or obj
		if obj ~= nil and objTable.contentToItemTags ~= nil then
			local products = entity.prototype.mineable_properties.products
			if products ~= nil and products[1] ~= nil and products[1].type == "item" then
				saved.set_stack{name=products[1].name, count=1, quality=entity.quality.name}
				objTable.contentToItemTags(obj, saved)
				if isPlain(saved) then
					saved.clear()
				else
					local trunk = MF.ent.get_inventory(defines.inventory.car_trunk)
					if trunk == nil or trunk.can_insert(saved) == false then return false end
				end
			end
		end

		if entity.mine{inventory=inv, force=true, raise_destroyed=true} == false then
			saved.clear()
			return false
		end
		-- The saved Item replaces the empty one that was just mined --
		if saved.valid_for_read and isPlain(saved) == false then
			for i = 1, #inv - 1 do
				local stack = inv[i]
				if stack.valid_for_read and stack.name == saved.name and isPlain(stack) then
					stack.count = stack.count - 1
					break
				end
			end
		end
		storeInventory(MF, inv, surface, position)
		finishOperation(MF, "DeconstructBeam", position)
		return true
	end)
end

-------------------------------------------------- Update --------------------------------------------------

-- Work through a list until the budget is used up, return the remaining budget --
local function work(MF, entities, budget, func)
	for _, entity in pairs(entities) do
		if budget <= 0 or hasEnergy(MF) == false then return 0 end
		if entity.valid and func(MF, entity) == true then budget = budget - 1 end
	end
	return budget
end

-- Budget of this update (every _eventTick15 ticks), fractions are carried over to the next one --
local function nextBudget(MF, key)
	local budget = MF:getConstructionSpeed() * _eventTick15 / 60 + (MF[key] or 0)
	MF[key] = budget % 1
	return math.floor(budget)
end

-- Update both Construction Lasers --
function MF:updateConstructionLasers()
	if self.buildLaserActivated ~= true and self.deconstructLaserActivated ~= true then return end
	local force = getForce(self.player)
	if Util.technologyUnlocked("TechConstructionLaser", force) == false then return end
	local surface, position, radius = self.ent.surface, self.ent.position, self:getConstructionRadius()

	-- Deconstruct first: it can clear the way for ghosts --
	if self.deconstructLaserActivated == true then
		-- Trees, rocks, cliffs and Items on the ground belong to the neutral force --
		work(self, surface.find_entities_filtered{position=position, radius=radius, force={force, "neutral"}, to_be_deconstructed=true}, nextBudget(self, "deconstructBudget"), mineEntity)
	end

	if self.buildLaserActivated == true then
		local budget = nextBudget(self, "buildBudget")
		-- Tiles first: other ghosts may need them (landfill, foundations) --
		for _, filter in ipairs({{type="tile-ghost"}, {type="entity-ghost"}}) do
			if budget > 0 then
				budget = work(self, surface.find_entities_filtered{position=position, radius=radius, force=force, type=filter.type}, budget, buildGhost)
			end
		end
		if budget > 0 then
			budget = work(self, surface.find_entities_filtered{position=position, radius=radius, force=force, to_be_upgraded=true}, budget, buildUpgrade)
		end
		if budget > 0 then
			work(self, surface.find_entities_filtered{position=position, radius=radius, force=force, type="item-request-proxy"}, budget, buildItemRequest)
		end
	end
end
