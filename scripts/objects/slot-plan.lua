-- SLOT PLAN --
-- What a slot of a Data Assembler / Process Line should hold according to its blueprint. A slot --
-- keeps its plan (slot.plan) until machine, count and modules are complete. It is filled from the --
-- player when the building is placed and once per second from the network afterwards. --
-- slot.plan = {item, quality, count, recipe, modules={[module slot] = {name, quality}}, data} --
-- data: the blueprint tags of the slot, its settings are applied together with the machine --

-- Lists with gaps come back from a blueprint with text keys ("1" instead of 1) --
local function numberKeys(list)
	local result = {}
	for key, value in pairs(list or {}) do
		if tonumber(key) ~= nil then result[tonumber(key)] = value end
	end
	return result
end

local function knownQuality(quality)
	return quality ~= nil and prototypes.quality[quality] ~= nil and quality or IS.defaultQuality
end

local function hasMachine(slot)
	return slot.assemblerEnt ~= nil and slot.assemblerEnt.valid
end

-------------------------------------------------- Blueprint --------------------------------------------------

-- Machines and modules come out of the player's inventory, the rest from the network --
function DA:slotsFromBlueprint(tags, player)
	if self.isLine and tags["daBufferLimit"] ~= nil then self:setBufferLimit(tags["daBufferLimit"]) end
	for i, data in pairs(numberKeys(tags["daSlots"])) do
		if data.assemblerItemName ~= nil and DA.isAssemblerItem(data.assemblerItemName) then
			self.slots[i] = self.slots[i] or DA.newSlot(i)
			local qualities = numberKeys(data.moduleQualities)
			local modules = {}
			for mi, name in pairs(numberKeys(data.modules)) do
				if prototypes.item[name] ~= nil then modules[mi] = {name=name, quality=knownQuality(qualities[mi])} end
			end
			self.slots[i].plan = {
				item = data.assemblerItemName,
				quality = knownQuality(data.quality),
				count = self.isLine and math.max(1, math.floor(data.count or 1)) or 1,
				recipe = data.recipe,
				modules = modules,
				data = data,
			}
		end
	end
	if player ~= nil and player.valid then self:fillPlans(DA.playerSource(player)) end
end

-- The blueprint tags of a slot whose machine is still missing --
function DA.planToTags(plan)
	local modules, qualities = {}, {}
	for mi, module in pairs(plan.modules) do modules[mi], qualities[mi] = module.name, module.quality end
	local data = {}
	for key, value in pairs(plan.data) do data[key] = value end
	data.modules, data.moduleQualities = modules, qualities
	return data
end

-------------------------------------------------- Sources --------------------------------------------------

function DA.playerSource(player)
	return {
		has = function(name, quality) return DA.playerHas(player, name, quality) end,
		take = function(name, quality, count) DA.playerPay(player, name, quality, count) return count end,
	}
end

function DA.networkSource(net)
	return {
		has = function(name, quality) return math.floor(math.min(net:hasItem(name, quality), net:itemBudget())) end,
		take = function(name, quality, count) return (net:getItem(name, count, quality)) end,
	}
end

-- Take exactly count items, or nothing --
function DA:planTake(source, name, quality, count)
	if count <= 0 or source.has(name, quality) < count then return false end
	local got = source.take(name, quality, count) or 0
	if got >= count then return true end
	if got > 0 then self:storeItems(name, got, quality) end
	return false
end

-------------------------------------------------- Filling --------------------------------------------------

-- Machines the slot gets with the research of today --
function DA:planTarget(slot)
	local plan = slot.plan
	if not self.isLine then return 1 end
	if hasMachine(slot) and not slot.scalable then return 1 end
	return math.min(plan.count, self:lineMaxCount())
end

-- Build the first machine of a planned slot and give it recipe and settings. The item is not paid here --
function DA:createPlannedMachine(slot)
	local plan = slot.plan
	if self.isLine then
		if self:createStageMachine(slot, plan.item, plan.quality) == false then return false end
	else
		if self.hiddenSurface == nil or not self.hiddenSurface.valid then self:createHiddenSurface() end
		local place = prototypes.item[plan.item].place_result
		slot.assemblerEnt = self.hiddenSurface.create_entity{name=place.name, position=slot.position, force=self.ent.force, quality=plan.quality, create_build_effect_smoke=false}
		if slot.assemblerEnt == nil then return false end
		slot.assemblerItemName = plan.item
		slot.producedCounts = {}
		CN.markDirty(self.ent.surface.index)
	end
	local ent, data = slot.assemblerEnt, plan.data
	-- A furnace finds its recipe itself --
	if plan.recipe ~= nil and ent.type ~= "furnace" and ent.type ~= "lab" and prototypes.recipe[plan.recipe] ~= nil then ent.set_recipe(plan.recipe) end
	if data.limit and data.limit > 0 then slot.limit = data.limit end
	if data.fuelFilter and prototypes.item[data.fuelFilter] then slot.fuelFilter = data.fuelFilter end
	if data.resourceFilter and prototypes.item[data.resourceFilter] then slot.resourceFilter = data.resourceFilter end
	DA.readProductModes(slot, data)
	return true
end

-- Return true if something changed --
function DA:fillPlan(slot, source)
	local plan = slot.plan
	-- Machine or module of a removed mod --
	if prototypes.item[plan.item] == nil or prototypes.quality[plan.quality] == nil then slot.plan = nil return true end
	local changed = false
	if not hasMachine(slot) then
		if source.has(plan.item, plan.quality) < 1 then return false end
		if self:createPlannedMachine(slot) == false then slot.plan = nil return true end
		if self:planTake(source, plan.item, plan.quality, 1) == false then
			slot.assemblerEnt.destroy()
			slot.assemblerEnt, slot.assemblerItemName, slot.count = nil, nil, nil
			return false
		end
		if self.isLine then slot.count = 1 end
		changed = true
	end

	local modInv = DA.moduleInv(slot.assemblerEnt)
	-- More machines of a stage, each with the modules the stage already has --
	if self.isLine then
		local modules = IS.inventoryEntries(modInv)
		local count = math.min(self:planTarget(slot) - slot.count, source.has(plan.item, plan.quality))
		for _, entry in pairs(modules) do count = math.min(count, math.floor(source.has(entry.name, entry.quality) / entry.count)) end
		if count > 0 and self:planTake(source, plan.item, plan.quality, count) then
			local paid = {}
			local complete = true
			for _, entry in pairs(modules) do
				if self:planTake(source, entry.name, entry.quality, entry.count * count) then table.insert(paid, entry) else complete = false break end
			end
			if complete then
				slot.count = slot.count + count
				changed = true
			else
				-- The bandwidth ran out in between: everything back --
				self:storeItems(plan.item, count, plan.quality)
				for _, entry in pairs(paid) do self:storeItems(entry.name, entry.count * count, entry.quality) end
			end
		end
	end

	for mi, module in pairs(plan.modules) do
		if prototypes.item[module.name] == nil or prototypes.quality[module.quality] == nil or modInv == nil or mi > #modInv then
			plan.modules[mi] = nil
		elseif not modInv[mi].valid_for_read then
			local stack = {name=module.name, quality=module.quality, count=1}
			if not modInv.can_insert(stack) then
				-- Not allowed in this machine or for this recipe --
				plan.modules[mi] = nil
			elseif self:planTake(source, module.name, module.quality, slot.count or 1) then
				modInv[mi].set_stack(stack)
				changed = true
			end
		end
	end
	if self.isLine and changed then self:applyScale(slot) end

	-- Complete. A count above the research limit stays planned and is added after the research --
	if next(DA.planMissing(self, slot)) == nil and (slot.count or 1) >= plan.count then slot.plan = nil changed = true end
	return changed
end

function DA:fillPlans(source)
	local changed = false
	for i = 1, self:slotCount() do
		local slot = self.slots[i]
		if slot ~= nil and slot.plan ~= nil and self:fillPlan(slot, source) then changed = true end
	end
	if changed then
		self.lineNeedsCache = nil
		-- An open window rebuilds its slot cards --
		self.planRevision = (self.planRevision or 0) + 1
	end
end

-- Older versions put the slots of a blueprint with gaps under text keys, where nothing uses them --
function DA:repairSlotKeys()
	local textKeys = {}
	for key, _ in pairs(self.slots) do
		if type(key) == "string" then table.insert(textKeys, key) end
	end
	for _, key in ipairs(textKeys) do
		local slot = self.slots[key]
		if slot ~= nil then
			self.slots[key] = nil
			local i = tonumber(key)
			if i ~= nil and (self.slots[i] == nil or not hasMachine(self.slots[i])) then
				slot.index = i
				slot.position = {i * 6, 0}
				self.slots[i] = slot
			else
				self:takeOutMachines(slot, nil)
			end
			self.planRevision = (self.planRevision or 0) + 1
		end
	end
end

-------------------------------------------------- GUI --------------------------------------------------

-- What a planned slot still needs: {{name, quality, count}, ...} --
function DA:planMissing(slot)
	local plan, list, keys = slot.plan, {}, {}
	if plan == nil then return list end
	local function add(name, quality, count)
		if count <= 0 then return end
		local key = name .. "/" .. quality
		if keys[key] == nil then
			keys[key] = {name=name, quality=quality, count=0}
			table.insert(list, keys[key])
		end
		keys[key].count = keys[key].count + count
	end
	local target = self:planTarget(slot)
	local have = hasMachine(slot) and (slot.count or 1) or 0
	add(plan.item, plan.quality, target - have)
	local modInv = hasMachine(slot) and DA.moduleInv(slot.assemblerEnt) or nil
	for mi = 1, modInv and #modInv or 0 do
		-- More machines need the installed modules once more --
		if modInv[mi].valid_for_read then add(modInv[mi].name, modInv[mi].quality.name, target - have) end
	end
	for mi, module in pairs(plan.modules) do
		if modInv == nil or (mi <= #modInv and not modInv[mi].valid_for_read) then add(module.name, module.quality, target) end
	end
	return list
end

function DA:planCaption(slot)
	local text = {}
	for _, item in ipairs(self:planMissing(slot)) do
		if prototypes.item[item.name] ~= nil then table.insert(text, item.count .. "× " .. IS.richText(item.name, item.quality)) end
	end
	if #text == 0 then return nil end
	return {"gui-description.DAMissing", table.concat(text, "  ")}
end

function DA:updatePlanLabel(GUITable, slot, slotIndex)
	local label = GUITable.vars["D.A.PlanLabel_" .. slotIndex]
	if label == nil or label.valid == false then return end
	local caption = slot.plan ~= nil and self:planCaption(slot) or nil
	label.visible = caption ~= nil
	label.caption = caption or ""
end
