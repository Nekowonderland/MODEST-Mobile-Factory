-- SWAP THE MACHINES OF A SLOT --
-- Extends DA (Data Assembler and Process Line). All machines of a stage are exchanged at once or not
-- at all; recipe, modules, filters, destinations and Max stay. Two ways:
--   by hand:  click the machine of a slot with another one in hand (hand + inventory pay)
--   upgrade:  button of a card or of the whole building, next_upgrade of the machine like the upgrade
--             planner, paid from the Data Network, the old ones go back there

local function hasMachine(slot) return slot.assemblerEnt ~= nil and slot.assemblerEnt.valid end

-------------------------------------------------- Next machine --------------------------------------------------

-- Names of the recipes that make an item, the same on every machine --
local makers = {}
local function canMake(force, item)
	if makers[item] == nil then
		makers[item] = {}
		for name, _ in pairs(prototypes.get_recipe_filtered{{filter="has-product-item", elem_filters={{filter="name", name=item}}}}) do
			-- Recycling something is not making it --
			if string.find(name, "recycling", 1, true) == nil then table.insert(makers[item], name) end
		end
	end
	for _, name in ipairs(makers[item]) do
		if force.recipes[name] ~= nil and force.recipes[name].enabled then return true end
	end
	return false
end

-- One of the crafting categories of the recipe --
local function craftsRecipe(machine, recipeName)
	for _, category in pairs(prototypes.recipe[recipeName].categories) do
		if machine.crafting_categories[category] then return true end
	end
	return false
end

-- Item of the next better machine the force can make and that knows the recipe, or nil --
function DA:nextMachine(slot)
	if hasMachine(slot) == false then return nil end
	local proto = slot.assemblerEnt.prototype.next_upgrade
	local items = proto ~= nil and proto.items_to_place_this or nil
	local item = items ~= nil and items[1] ~= nil and items[1].name or nil
	if item == nil or item == slot.assemblerItemName or DA.isAssemblerItem(item) == false or canMake(self.ent.force, item) == false then return nil end
	local recipe = slot.assemblerEnt.type == "assembling-machine" and DA.getRecipe(slot.assemblerEnt) or nil
	if recipe ~= nil and craftsRecipe(proto, recipe.name) == false then return nil end
	return item
end

-- The whole stage is paid at once: the bandwidth may go into debt and is used up afterwards. --
-- nil without a connection to the pool --
function DA:poolSource()
	local net = self.active and CN.view(self) or nil
	if net == nil then return nil end
	local pool = CN.legacy() and net or net.coupled == true and net.dn or nil
	if pool == nil then return nil end
	return {
		has = function(name, quality) return pool:hasItem(name, quality) end,
		take = function(name, quality, count)
			local got = pool:getItem(name, count, quality)
			net:spendItems(got)
			CN.addTransfer(self, got)
			return got
		end,
	}
end

-------------------------------------------------- Swap --------------------------------------------------

-- Give the new machine the recipe of the old one. Return the reason if it can't work here --
local function prepare(self, slot, new)
	local old = slot.assemblerEnt
	local recipe = DA.getRecipe(old)
	if old.type == "furnace" then
		recipe = slot.resourceFilter ~= nil and DA.furnaceRecipeForResource(new, slot.resourceFilter) or nil
		if slot.resourceFilter ~= nil and recipe == nil then return {"gui-description.DASwapRecipe", new.localised_name} end
	elseif old.type ~= "lab" and recipe ~= nil then
		local fits = craftsRecipe(new.prototype, recipe.name)
		if fits then fits = pcall(new.set_recipe, recipe.name, DA.slotQuality(slot)) end
		local set = fits and DA.getRecipe(new) or nil
		if set == nil or set.name ~= recipe.name then return {"gui-description.DASwapRecipe", new.localised_name} end
	end
	if self:unmetSurfaceCondition(recipe, new.prototype) ~= nil then return {"gui-description.DASwapSurface", new.localised_name} end
	if self.isLine and (slot.count or 1) > 1 and DA.isScalable(new) == false then return {"gui-description.PLNotScalable", new.localised_name} end
	return nil
end

-- Material of the craft that is running, it would be lost with the machine --
local function runningCraft(self, ent)
	if ent.type == "assembling-machine" then
		for _, item in pairs(ent.set_recipe(nil) or {}) do self:storeItems(item.name, item.count, item.quality) end
	elseif ent.type == "furnace" and ent.is_crafting() then
		local recipe, quality = DA.getRecipe(ent)
		for _, ingredient in pairs(recipe ~= nil and recipe.ingredients or {}) do
			if ingredient.type == "item" then self:storeItems(ingredient.name, ingredient.amount, quality) end
		end
	end
end

-- receiver: player who gets the old machines, nil = Data Network. Return nil or the reason why not --
function DA:swapMachines(slot, itemName, quality, source, receiver)
	if hasMachine(slot) == false then return nil end
	local old, oldItem, count = slot.assemblerEnt, slot.assemblerItemName, slot.count or 1
	if DA.isAssemblerItem(itemName) == false then return {"gui-description.DAWrongAssembler"} end
	local place = prototypes.item[itemName].place_result
	if self.isLine and place.type == "lab" then return {"gui-description.PLWrongMachine"} end
	if place.type ~= old.type then return {"gui-description.DASwapKind", place.localised_name, old.localised_name} end
	local stock = source.has(itemName, quality)
	if stock < count then return {"gui-description.DASwapMissing", count - stock, IS.richText(itemName, quality), count} end

	-- Build and check the new one first: until it is paid nothing changes --
	local new = self.hiddenSurface.create_entity{name=place.name, position=slot.position, force=self.ent.force, quality=quality, create_build_effect_smoke=false}
	if new == nil then return {"gui-description.DAWrongAssembler"} end
	local reason = prepare(self, slot, new)
	if reason == nil and self:planTake(source, itemName, quality, count) == false then reason = {"gui-description.DASwapMissing", count, IS.richText(itemName, quality), count} end
	if reason ~= nil then
		new.destroy()
		return reason
	end

	-- Modules: same slot, what doesn't fit goes back --
	local oldModules, newModules = DA.moduleInv(old), DA.moduleInv(new)
	for i = 1, oldModules ~= nil and #oldModules or 0 do
		local stack = oldModules[i]
		if stack.valid_for_read then
			local module = {name=stack.name, quality=stack.quality.name, count=1}
			if newModules ~= nil and i <= #newModules and newModules.can_insert(module) then
				newModules[i].set_stack(module)
			else
				self:giveBack(receiver, module.name, count, module.quality)
			end
			stack.clear()
		end
	end

	-- The machines first: they fit into the room the new ones left in the storage --
	self:giveBack(receiver, oldItem, count, old.quality.name)
	self:storeMachineContent(old)
	runningCraft(self, old)
	old.destroy()

	slot.assemblerEnt, slot.assemblerItemName = new, itemName
	slot.producedCounts, slot.scale = {}, nil
	-- Fuel the new machine doesn't burn --
	if slot.fuelFilter ~= nil then
		local burner, fuel = new.prototype.burner_prototype, prototypes.item[slot.fuelFilter]
		if burner == nil or fuel == nil or Util.fuelFits(fuel, burner) == false then slot.fuelFilter = nil end
	end
	-- Machines of a blueprint that are still missing: the new kind from now on --
	if slot.plan ~= nil then
		slot.plan.item, slot.plan.quality = itemName, quality
		slot.plan.data.assemblerItemName, slot.plan.data.quality = itemName, quality
	end
	if self.isLine then
		slot.scalable = DA.isScalable(new)
		self:applyScale(slot)
		self.lineNeedsCache = nil
	end
	self:checkSlotConditions(slot)
	return nil
end

-- By hand. Return true if the click was a swap (done or refused with a message) --
function DA:swapByHand(slot, player)
	local cursor = player.cursor_stack
	if hasMachine(slot) == false or cursor == nil or cursor.valid_for_read == false or DA.isAssemblerItem(cursor.name) == false then return false end
	local name, quality = cursor.name, cursor.quality.name
	if name == slot.assemblerItemName and quality == slot.assemblerEnt.quality.name then return false end
	local reason = self:swapMachines(slot, name, quality, DA.playerSource(player), player)
	if reason ~= nil then player.print(reason) end
	return true
end

-- Upgrade button: one slot, without slotIndex the whole building (one step each) --
function DA:upgradeClicked(slotIndex, player)
	local source = self:poolSource()
	if source == nil then
		player.print({"gui-description.DAUpgradeOffline"})
		return
	end
	local done = 0
	for i = slotIndex or 1, slotIndex or self:slotCount() do
		local slot = self.slots[i]
		local item = slot ~= nil and self:nextMachine(slot) or nil
		if item ~= nil then
			local reason = self:swapMachines(slot, item, slot.assemblerEnt.quality.name, source, nil)
			if reason == nil then done = done + 1 else player.print({"gui-description.DAUpgradeSlot", i, reason}) end
		end
	end
	if slotIndex == nil and done > 0 then player.print({"gui-description.DAUpgradeDone", done}) end
end

-------------------------------------------------- Window --------------------------------------------------

function DA:upgradeTooltip(slot)
	local item = self:nextMachine(slot)
	if item == nil then return nil end
	local quality = slot.assemblerEnt.quality.name
	return {"gui-description.DAUpgradeTT", IS.richText(item, quality), prototypes.item[item].localised_name, slot.count or 1, Util.toRNumber(self.dataNetwork:hasItem(item, quality))}
end

function DA:addUpgradeButton(GUITable, parent, slot, slotIndex)
	local tooltip = self:upgradeTooltip(slot)
	if tooltip == nil then return end
	GAPI.addButton(GUITable, "D.A.Upgrade_" .. slotIndex, parent, "item/upgrade-planner", "item/upgrade-planner", tooltip, 22, true, true, nil, nil, {ID=self.entID, slotIndex=slotIndex})
end

function DA:updateUpgradeButton(GUITable, slot, slotIndex)
	local button = GUITable.vars["D.A.Upgrade_" .. slotIndex]
	if button ~= nil and button.valid then button.tooltip = self:upgradeTooltip(slot) or "" end
end

-- Button of the whole building: only while there is something to upgrade --
function DA:updateUpgradeAll(GUITable)
	local button = GUITable.vars["D.A.UpgradeAll"]
	if button == nil or button.valid == false then return end
	local count = 0
	for _, slot in pairs(self.slots or {}) do if self:nextMachine(slot) ~= nil then count = count + 1 end end
	button.enabled = count > 0
	button.tooltip = count > 0 and {"gui-description.DAUpgradeAllTT", count} or {"gui-description.DAUpgradeNone"}
end
