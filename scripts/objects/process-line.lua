-- PROCESS LINE --
-- A Data Assembler (class DA, self.isLine) for mass production. Its slots are "stages":
--   * a stage holds N machines of the same kind and quality for one recipe. Only ONE hidden machine
--     runs, LuaEntity.local_effect makes it N times as fast and hungry (measured exact up to 50),
--     so a stage costs the same CPU time no matter how many machines it holds
--   * a module slot stands for one module per machine: N machines take N modules
--   * products go through the buffer of the line instead of the network (DA:productMode)
-- Limits: research (lineMaxCount), upkeep per stage = upkeepPerMachine * N ^ upkeepPower
-- (CN.pocketCost), one network channel per stage for everything that enters or leaves the line.

local config = _mfNetworkConfig.line

-- Normal items keep the plain name (old saves), the others get their quality added --
local function bufferKey(name, quality)
	quality = IS.quality(quality)
	return quality == IS.defaultQuality and name or name .. "|" .. quality
end

local function addToBuffer(entry, name, quality, count, spoil)
	entry = IS.entryAdd(entry, name, quality, count, spoil)
	entry.name, entry.quality = name, IS.quality(quality)
	return entry
end

function DA:initLine()
	self.isLine = true
	self.buffer = {items={}, fluids={}} -- items[bufferKey] = entry (item-store.lua) + name, quality, fluids[name] = {amount, temperature}
	self.bufferLimit = config.bufferDefault -- per product, fluids: x fluidFactor
end

function DA:validateLine()
	self.buffer = self.buffer or {items={}, fluids={}}
	self.bufferLimit = self.bufferLimit or config.bufferDefault
	self.lineNeedsCache = nil
	self.filling = nil
	-- Removed items are gone, items of a removed quality become normal --
	local lost = {}
	for key, entry in pairs(self.buffer.items) do
		entry.name = entry.name or key
		if prototypes.item[entry.name] == nil then
			self.buffer.items[key] = nil
		elseif prototypes.quality[IS.quality(entry.quality)] == nil then
			self.buffer.items[key] = nil
			table.insert(lost, entry)
		end
	end
	for _, entry in ipairs(lost) do
		self.buffer.items[entry.name] = addToBuffer(self.buffer.items[entry.name], entry.name, IS.defaultQuality, entry.count, 0)
	end
	for name, _ in pairs(self.buffer.fluids) do
		if prototypes.fluid[name] == nil then self.buffer.fluids[name] = nil end
	end
end

-------------------------------------------------- Scaling --------------------------------------------------

-- Machines a stage may hold (research) --
function DA:lineMaxCount()
	local level = CN.researchLevel(self.ent.force, config.prefix, #config.maxCounts)
	return level > 0 and config.maxCounts[level] or config.baseCount
end

-- Can this machine be sped up at all? Burner machines without an effect receiver ignore effects --
local function isScalable(ent)
	ent.local_effect = {speed=1}
	local scalable = ent.speed_bonus >= 0.99
	ent.local_effect = {speed=0}
	return scalable
end

DA.isScalable = isScalable

-- Make the hidden machine work like slot.count machines, its modules included --
function DA:applyScale(slot)
	local ent = slot.assemblerEnt
	if ent == nil or ent.valid == false then return end
	local count = slot.count or 1
	if count <= 1 then
		if slot.scale ~= nil then ent.local_effect = {speed=0, consumption=0} end
		slot.scale = nil
		return
	end
	-- Own bonus (modules) without the -80% floor, read on top of a large effect --
	ent.local_effect = {speed=100, consumption=100}
	local speed, consumption = ent.speed_bonus - 100, ent.consumption_bonus - 100
	-- A few recipes forbid speed effects: the stage works like one machine --
	if speed < -50 or consumption < -50 then
		ent.local_effect = {speed=0, consumption=0}
		slot.scale = 1
		return
	end
	local single = math.max(0.2, 1 + speed)
	ent.local_effect = {
		speed = count * single - 1 - speed,
		consumption = count * math.max(0.2, 1 + consumption) - 1 - consumption,
	}
	-- What really arrived --
	slot.scale = (1 + ent.speed_bonus) / single
end

-- Crafts per second of a stage --
local function craftRate(slot, recipe)
	if recipe == nil or recipe.energy <= 0 then return 0 end
	return slot.assemblerEnt.crafting_speed / recipe.energy
end

-- Ingredients for two updates, at least the usual four crafts --
function DA:lineBufferCrafts(slot, recipe)
	return math.max(4, math.ceil(craftRate(slot, recipe) * self.updateTick / 60 * 2) + 1)
end

-- Fluid boxes hold four crafts, item slots one stack: fast stages must be served more often --
function DA:lineUpdateTick()
	local ticks = DA.updateTick
	for _, slot in pairs(self.slots) do
		local recipe = DA.slotRecipePrototype(slot)
		local rate = recipe ~= nil and craftRate(slot, recipe) or 0
		if rate > 0 then
			local crafts = math.huge
			for _, ingredient in pairs(recipe.ingredients) do
				if ingredient.type == "fluid" then
					crafts = math.min(crafts, 4)
				else
					crafts = math.min(crafts, math.max(2, math.floor(prototypes.item[ingredient.name].stack_size / ingredient.amount)))
				end
			end
			for _, product in pairs(recipe.products) do
				if product.type == "fluid" then crafts = math.min(crafts, 2) end
			end
			if crafts < math.huge then ticks = math.min(ticks, math.floor(crafts * 0.75 * 60 / rate)) end
		end
	end
	return math.max(1, ticks)
end

-------------------------------------------------- Buffer --------------------------------------------------

function DA:setBufferLimit(value)
	self.bufferLimit = math.min(config.bufferMax, math.max(1, math.floor(value or config.bufferDefault)))
end

-- Everything the stages consume: {["item/iron-plate/normal"] = true, ["fluid/water/normal"] = true, ...} --
local function needKey(type, name, quality) return type .. "/" .. name .. "/" .. IS.quality(quality) end

function DA:lineNeeds()
	if self.lineNeedsCache ~= nil then return self.lineNeedsCache end
	local needs = {}
	for _, slot in pairs(self.slots) do
		if slot.assemblerEnt ~= nil and slot.assemblerEnt.valid then
			local recipe = DA.getRecipe(slot.assemblerEnt)
			if slot.assemblerEnt.type ~= "furnace" then
				local quality = DA.slotQuality(slot)
				for _, ingredient in pairs(recipe and recipe.ingredients or {}) do needs[needKey(ingredient.type, ingredient.name, ingredient.type == "item" and quality or nil)] = true end
			end
			if slot.resourceFilter ~= nil then
				for _, quality in ipairs(self:qualities()) do
					if DA.takesQuality(slot, quality) then needs[needKey("item", slot.resourceFilter, quality)] = true end
				end
			end
			if slot.fuelFilter ~= nil then needs[needKey("item", slot.fuelFilter)] = true end
		end
	end
	self.lineNeedsCache = needs
	return needs
end

-- Store Items or fluid, return the amount that fits --
function DA:bufferAddItem(name, count, quality, spoil)
	local key = bufferKey(name, quality)
	local entry = self.buffer.items[key]
	local added = math.min(count, self.bufferLimit - (entry and entry.count or 0))
	if added <= 0 then return 0 end
	self.buffer.items[key] = addToBuffer(entry, name, quality, added, spoil)
	return added
end

function DA:bufferAddFluid(name, amount, temperature)
	local entry = self.buffer.fluids[name]
	local stored = entry and entry.amount or 0
	local added = math.min(amount, self.bufferLimit * config.fluidFactor - stored)
	if added <= 0 then return 0 end
	if entry == nil then
		self.buffer.fluids[name] = {amount=added, temperature=temperature or 15}
	else
		entry.temperature = (entry.temperature * stored + (temperature or 15) * added) / (stored + added)
		entry.amount = stored + added
	end
	return added
end

-- The buffer with the item/fluid functions of the network, so the stages are filled by the same --
-- code (processSlotInput, fillSlotFluids, ...). limitNet: the real network for the slot limits --
local BufferView = {isBuffer=true}
BufferView.__index = BufferView

function BufferView:itemBudget() return math.huge end
function BufferView:fluidBudget() return math.huge end

function BufferView:hasItem(name, quality)
	local entry = self.items[bufferKey(name, quality)]
	return entry and entry.count or 0
end

function BufferView:freshItem(name, quality, share)
	return IS.entryFresh(self.items[bufferKey(name, quality)], name, IS.quality(quality), share)
end

function BufferView:getItem(name, count, quality, fresh)
	count = math.min(count, self:hasItem(name, quality))
	if count <= 0 then return 0, 0 end
	local key = bufferKey(name, quality)
	local entry = self.items[key]
	local _, spoil = IS.entryTake(entry, name, IS.quality(quality), count, fresh)
	if entry.count <= 0 then self.items[key] = nil end
	return count, spoil
end

-- Items the machine refused: back without a limit --
function BufferView:returnItems(name, count, quality, spoil)
	local key = bufferKey(name, quality)
	self.items[key] = addToBuffer(self.items[key], name, quality, count, spoil)
	return count
end

function BufferView:hasFluid(name)
	local entry = self.fluids[name]
	return entry and entry.amount or 0
end

function BufferView:getFluid(name, amount)
	local entry = self.fluids[name]
	if entry == nil then return 0 end
	amount = math.min(amount, entry.amount)
	entry.amount = entry.amount - amount
	if entry.amount <= 0.0001 then self.fluids[name] = nil end
	return amount, entry.temperature
end

-- Does a product of this stage go into the buffer? Items: of this quality --
local function keepsInside(slot, type, name, needs, quality)
	local mode = DA.itemMode(slot, name, quality)
	return mode == "internal" or ((mode == "auto" or mode == "overflow") and needs[needKey(type, name, quality)] == true)
end

-- Everything the buffer can hold, in stage order (plus leftovers of an old recipe): {{type, name, quality}, ...} --
function DA:bufferProducts()
	local list, known = {}, {}
	local function add(type, name, quality)
		local key = needKey(type, name, quality)
		if known[key] then return end
		known[key] = true
		table.insert(list, {type=type, name=name, quality=quality})
	end
	local needs = self:lineNeeds()
	for i = 1, self:slotCount() do
		local slot = self.slots[i]
		local recipe = slot ~= nil and DA.slotRecipePrototype(slot) or nil
		for _, product in pairs(recipe and recipe.products or {}) do
			if product.type == "fluid" and keepsInside(slot, "fluid", product.name, needs) then add("fluid", product.name) end
			if product.type == "item" then
				-- The quality of the recipe, better ones only if a stage wants them --
				local own = DA.slotQuality(slot)
				for _, quality in ipairs(self:qualities()) do
					if IS.qualityLevel(quality) >= IS.qualityLevel(own) and (quality == own or needs[needKey("item", product.name, quality)]) and keepsInside(slot, "item", product.name, needs, quality) then add("item", product.name, quality) end
				end
			end
		end
	end
	for key, entry in pairs(self.buffer.items) do add("item", entry.name or key, IS.quality(entry.quality)) end
	for name, _ in pairs(self.buffer.fluids) do add("fluid", name) end
	return list
end

-- Move the products the line keeps from a machine into the buffer --
function DA:stageToBuffer(slot, needs)
	local ent = slot.assemblerEnt
	local outInv = DA.outputInv(ent)
	for i = 1, outInv and #outInv or 0 do
		local stack = outInv[i]
		if stack.valid_for_read then
			local quality, spoil = IS.stackInfos(stack)
			if keepsInside(slot, "item", stack.name, needs, quality) and IS.isPlainStack(stack) then
				local added = self:bufferAddItem(stack.name, stack.count, quality, spoil)
				if added > 0 then
					DA.countProduced(slot, stack.name, added)
					if added >= stack.count then stack.clear() else stack.count = stack.count - added end
				end
			end
		end
	end
	local recipe = DA.getRecipe(ent)
	local products = nil
	for _, product in pairs(recipe and recipe.products or {}) do
		if product.type == "fluid" and keepsInside(slot, "fluid", product.name, needs) then
			products = products or {}
			products[product.name] = true
		end
	end
	if products == nil then return end
	for i = 1, FB.count(ent) do
		local fluid = FB.get(ent, i)
		if fluid ~= nil and products[fluid.name] == true then
			local added = self:bufferAddFluid(fluid.name, fluid.amount, fluid.temperature)
			if added > 0 then
				DA.countProduced(slot, fluid.name, added)
				fluid.amount = fluid.amount - added
				FB.set(ent, i, fluid.amount > 0.0001 and fluid or nil)
			end
		end
	end
end

-- "Fill from storage": products a stage needs are fetched from the Data Network until each one is --
-- full or the storage has no more. Runs over several updates, limited by the bandwidth like every --
-- other transfer; raw resources are not kept in the buffer and not fetched. --
-- Room and stock of one product (the reserve for breeding stays in the storage) --
function DA:fillState(product, net)
	if product.type == "fluid" then
		return self.bufferLimit * config.fluidFactor - BufferView.hasFluid(self.buffer, product.name), net:hasFluid(product.name)
	end
	local stock = net:hasItem(product.name, product.quality) - self.dataNetwork:reserve(product.name)
	return self.bufferLimit - BufferView.hasItem(self.buffer, product.name, product.quality), stock
end

-- Everything that can be fetched right now: {[needKey] = product} or nil --
function DA:fillList(net)
	local list, needs = nil, self:lineNeeds()
	for _, product in ipairs(self:bufferProducts()) do
		local key = needKey(product.type, product.name, product.quality)
		if needs[key] == true then
			local room, stock = self:fillState(product, net)
			if room >= 1 and stock >= 1 then
				list = list or {}
				list[key] = product
			end
		end
	end
	return list
end

function DA:fillFromStorage(net)
	for key, product in pairs(self.filling) do
		local room, stock = self:fillState(product, net)
		-- A product is done when it was full once, the stages keep using it up --
		if self:lineNeeds()[key] ~= true or room < 1 or stock < 1 then
			self.filling[key] = nil
		elseif product.type == "fluid" then
			local amount = math.min(room, stock, net:fluidBudget())
			if amount > 0 then
				local got, temperature = net:getFluid(product.name, amount)
				self:bufferAddFluid(product.name, got, temperature or prototypes.fluid[product.name].default_temperature)
			end
		else
			local count = math.floor(math.min(room, stock, net:itemBudget()))
			if count > 0 then
				local got, spoil = net:getItem(product.name, count, product.quality)
				if got > 0 then self:bufferAddItem(product.name, got, product.quality, spoil) end
			end
		end
	end
	if next(self.filling) == nil then self.filling = nil end
end

-- Button: start, or stop while it is running --
function DA:fillClicked(player)
	if self.filling ~= nil then
		self.filling = nil
		return
	end
	local net = self.active and CN.view(self) or nil
	if net ~= nil then self.filling = self:fillList(net) end
	if self.filling == nil and player ~= nil then
		player.create_local_flying_text{text={"gui-description." .. (net == nil and "PLFillOffline" or "PLFillNothing")}, create_at_cursor=true}
	end
end

-- Put the whole buffer into the Data Network (the line is removed) --
function DA:returnBuffer()
	for key, entry in pairs(self.buffer.items) do
		local name = entry.name or key
		for _, group in ipairs(IS.entryList(entry, name, IS.quality(entry.quality))) do self:storeItems(name, group.count, entry.quality, group.spoilPercent) end
	end
	for name, entry in pairs(self.buffer.fluids) do
		self.dataNetwork:addFluid(name, entry.amount, entry.temperature)
	end
	self.buffer = {items={}, fluids={}}
end

-------------------------------------------------- Update --------------------------------------------------

function DA:updateLine(net)
	local needs = self:lineNeeds()
	local buffer = setmetatable({items=self.buffer.items, fluids=self.buffer.fluids, limitNet=net}, BufferView)
	-- Products first, so the machines never block: buffer, then the network for the rest --
	for _, slot in pairs(self.slots) do
		if slot.assemblerEnt ~= nil and slot.assemblerEnt.valid then
			self:stageToBuffer(slot, needs)
			self:processSlotOutput(slot, net)
			self:drainSlotFluids(slot, net)
		end
	end
	-- Ingredients: buffer, then the network for what is still missing --
	for _, slot in pairs(self.slots) do
		if slot.assemblerEnt ~= nil and slot.assemblerEnt.valid and self:takesInput(slot) then
			for _, source in ipairs({buffer, net}) do
				self:processSlotInput(slot, source)
				self:fillSlotFluids(slot, source)
				self:processSlotFuel(slot, source)
			end
		end
	end
	-- The machines come first, the rest of the bandwidth fills the buffer --
	if self.filling ~= nil then self:fillFromStorage(net) end
end

-- Once per second --
function DA:lineCompleteUpdate()
	self.lineNeedsCache = nil
	for _, slot in pairs(self.slots) do self:applyScale(slot) end
	self.updateTick = self:lineUpdateTick()
	-- Spoiled Items turn into their spoil result --
	for key, entry in pairs(self.buffer.items) do
		local count = IS.entrySpoiled(entry, entry.name or key, IS.quality(entry.quality))
		if entry.count <= 0 then self.buffer.items[key] = nil end
		local result = count > 0 and IS.spoilResult(entry.name or key) or nil
		if result ~= nil then self:storeItems(result, count, entry.quality) end
	end
	-- Left over from an old recipe: nobody takes it and no stage keeps it inside --
	local net = self.active and CN.view(self) or nil
	if net == nil then return end
	local keep = {}
	for key, _ in pairs(self:lineNeeds()) do keep[key] = true end
	for _, slot in pairs(self.slots) do
		local recipe = DA.slotRecipePrototype(slot)
		for _, product in pairs(recipe and recipe.products or {}) do
			if product.type == "fluid" and DA.productMode(slot, product.name) == "internal" then keep[needKey("fluid", product.name)] = true end
			if product.type == "item" then
				for _, quality in ipairs(self:qualities()) do
					if DA.itemMode(slot, product.name, quality) == "internal" then keep[needKey("item", product.name, quality)] = true end
				end
			end
		end
	end
	for key, entry in pairs(self.buffer.items) do
		local name, quality = entry.name or key, IS.quality(entry.quality)
		if keep[needKey("item", name, quality)] == nil and net:canAcceptItem(name, entry.count, quality) then
			for _, group in ipairs(IS.entryList(entry, name, quality)) do
				IS.entryTake(entry, name, quality, net:addItems(name, group.count, quality, group.spoilPercent))
			end
			if entry.count <= 0 then self.buffer.items[key] = nil end
		end
	end
	for name, entry in pairs(self.buffer.fluids) do
		if keep[needKey("fluid", name)] == nil and net:canAcceptFluid(name, entry.amount) then
			entry.amount = entry.amount - net:addFluid(name, entry.amount, entry.temperature)
			if entry.amount <= 0.0001 then self.buffer.fluids[name] = nil end
		end
	end
end

-------------------------------------------------- Machines and modules --------------------------------------------------

-- Items a player can spend: hand + main inventory --
function DA.playerHas(player, name, quality)
	local count = 0
	local cursor, inv = player.cursor_stack, player.get_main_inventory()
	if cursor ~= nil and cursor.valid_for_read and cursor.name == name and cursor.quality.name == quality then count = cursor.count end
	if inv ~= nil then count = count + inv.get_item_count{name=name, quality=quality} end
	return count
end

function DA.playerPay(player, name, quality, count)
	local cursor, inv = player.cursor_stack, player.get_main_inventory()
	if count > 0 and cursor ~= nil and cursor.valid_for_read and cursor.name == name and cursor.quality.name == quality then
		local taken = math.min(count, cursor.count)
		if taken >= cursor.count then cursor.clear() else cursor.count = cursor.count - taken end
		count = count - taken
	end
	if count > 0 and inv ~= nil then inv.remove{name=name, quality=quality, count=count} end
end

-- Create the hidden machine of an empty stage. Return false if this machine can't work here --
function DA:createStageMachine(slot, itemName, quality)
	local proto = prototypes.item[itemName]
	local place = proto and proto.place_result
	if place == nil or (place.type ~= "assembling-machine" and place.type ~= "furnace") then return false end
	if self.hiddenSurface == nil or not self.hiddenSurface.valid then self:createHiddenSurface() end
	local ent = self.hiddenSurface.create_entity{name=place.name, position=slot.position, force=self.ent.force, quality=quality, create_build_effect_smoke=false}
	if ent == nil then return false end
	slot.assemblerEnt = ent
	slot.assemblerItemName = itemName
	slot.scalable = isScalable(ent)
	slot.count = 0
	slot.producedCounts = {}
	CN.markDirty(self.ent.surface.index)
	return true
end

-- Add up to count machines from the player, one more module per module slot for each of them --
function DA:addStageMachines(slot, player, count)
	local ent = slot.assemblerEnt
	local quality = ent.quality.name
	local maxCount = slot.scalable and self:lineMaxCount() or 1
	count = math.min(count, maxCount - slot.count)
	if count <= 0 then
		player.print(slot.scalable and {"gui-description.PLMaxCount", maxCount} or {"gui-description.PLNotScalable", ent.localised_name})
		return 0
	end
	count = math.min(count, DA.playerHas(player, slot.assemblerItemName, quality))
	local modules = slot.count > 0 and IS.inventoryEntries(DA.moduleInv(ent)) or {}
	for _, entry in pairs(modules) do
		local possible = math.floor(DA.playerHas(player, entry.name, entry.quality) / entry.count)
		if possible < count then
			count = possible
			player.print({"gui-description.PLModulesMissing", entry.count, IS.richText(entry.name, entry.quality)})
		end
	end
	if count <= 0 then return 0 end
	DA.playerPay(player, slot.assemblerItemName, quality, count)
	for _, entry in pairs(modules) do DA.playerPay(player, entry.name, entry.quality, entry.count * count) end
	slot.count = slot.count + count
	self:applyScale(slot)
	return count
end

-- Machine button: with a machine in hand add one (shift: as many as possible), with an empty --
-- hand take one out (shift: all) --
function DA:lineMachineClicked(slotIndex, player, all)
	local slot = self.slots and self.slots[slotIndex]
	if slot == nil or player == nil then return end
	local cursor = player.cursor_stack
	local installed = slot.assemblerEnt ~= nil and slot.assemblerEnt.valid
	self.lineNeedsCache = nil

	if cursor ~= nil and cursor.valid_for_read then
		local name, quality = cursor.name, cursor.quality.name
		-- A planned stage: this machine brings its recipe and settings along --
		if installed == false and slot.plan ~= nil and slot.plan.item == name and slot.plan.quality == quality and self:createPlannedMachine(slot) then
			self:addStageMachines(slot, player, all and math.huge or 1)
			return
		end
		if installed and (name ~= slot.assemblerItemName or quality ~= slot.assemblerEnt.quality.name) then
			-- Another machine: swap the whole stage (scripts/objects/machine-swap.lua) --
			if self:swapByHand(slot, player) == false then player.print({"gui-description.PLWrongMachine"}) end
			return
		end
		if installed == false and self:createStageMachine(slot, name, quality) == false then
			player.print({"gui-description.PLWrongMachine"})
			return
		end
		if installed == false then slot.plan = nil end
		self:addStageMachines(slot, player, all and math.huge or 1)
		return
	end

	-- Taking something out by hand (or clicking an empty stage) cancels the plan, else it would come back --
	slot.plan = nil
	if installed == false then return end
	if all or slot.count <= 1 then
		self:takeOutMachines(slot, player)
		CN.markDirty(self.ent.surface.index)
		return
	end
	self:giveBack(player, slot.assemblerItemName, 1, slot.assemblerEnt.quality)
	for _, entry in pairs(IS.inventoryEntries(DA.moduleInv(slot.assemblerEnt))) do
		self:giveBack(player, entry.name, entry.count, entry.quality)
	end
	slot.count = slot.count - 1
	self:applyScale(slot)
end

-- Module button: one module per machine of the stage in, or all of them out --
function DA:lineModuleClicked(slotIndex, moduleSlot, player)
	local slot = self.slots and self.slots[slotIndex]
	if slot == nil or slot.assemblerEnt == nil or not slot.assemblerEnt.valid or player == nil then return end
	local modInv = DA.moduleInv(slot.assemblerEnt)
	if modInv == nil or moduleSlot > #modInv then return end
	local count = slot.count
	local old = nil
	if modInv[moduleSlot].valid_for_read then
		old = {name=modInv[moduleSlot].name, quality=modInv[moduleSlot].quality.name, count=1}
	end
	local cursor = player.cursor_stack
	if cursor ~= nil and cursor.valid_for_read then
		if cursor.type ~= "module" then return end
		local new = {name=cursor.name, quality=cursor.quality.name, count=1}
		if DA.playerHas(player, new.name, new.quality) < count then
			player.print({"gui-description.PLModulesMissing", count, IS.richText(new.name, new.quality)})
			return
		end
		modInv[moduleSlot].clear()
		if modInv.insert(new) == 0 then
			-- Not allowed in this machine or for this recipe --
			if old ~= nil then modInv.insert(old) end
			return
		end
		DA.playerPay(player, new.name, new.quality, count)
	else
		modInv[moduleSlot].clear()
		slot.plan = nil
	end
	if old ~= nil then self:giveBack(player, old.name, count, old.quality) end
	self:applyScale(slot)
end

-------------------------------------------------- GUI --------------------------------------------------

function DA:lineMachineTooltip(slot)
	if (slot.assemblerEnt == nil or not slot.assemblerEnt.valid) and slot.plan ~= nil then return {"gui-description.DAPlannedTT"} end
	if slot.assemblerEnt == nil or not slot.assemblerEnt.valid then return {"gui-description.PLEmptyStageTT", self:lineMaxCount()} end
	return {"gui-description.PLStageTT", slot.assemblerEnt.localised_name, slot.count, slot.scalable and self:lineMaxCount() or 1}
end

local tabWidth = 440

-- Right side of the window (Data Assembler and Process Line): production (buffer of a line, --
-- balance), network + energy, help. --
-- Return the parents for the network/energy part and the rest, filled by DA:getTooltipInfos --
function DA:createTabs(GUITable, infoFrame, height)
	local tabbedPane = GAPI.addTabbedPane(GUITable, "PLTabs", infoFrame, "", "", false, 1)
	local function addTab(name)
		local flow = GAPI.addTab(GUITable, "PLTab" .. name, tabbedPane, {"gui-description.PLTab" .. name}, nil, false)
		-- Space around the text of the tab and its content --
		local tab = tabbedPane["PLTab" .. name .. "tab"]
		tab.style.left_padding = 10
		tab.style.right_padding = 10
		-- The tab bar takes the place of the subtitle of the other columns --
		local pane = GAPI.addScrollPane(GUITable, "", flow, height, false, nil, "auto")
		pane.style.minimal_height = height
		pane.style.left_padding = 6
		pane.style.right_padding = 6
		pane.style.width = tabWidth + 32
		return pane
	end
	self:createProductionInfos(GUITable, addTab("Production"))
	local network, info = addTab("Network"), addTab("Info")
	tabbedPane.selected_tab_index = 1
	local help = GAPI.addLabel(GUITable, "", info, {self.isLine and "gui-description.PLHelp" or "gui-description.DAHelp"}, _mfWhite)
	help.style.single_line = false
	help.style.maximal_width = tabWidth
	return network, info
end

function DA:createBufferInfos(GUITable, parent)
	GAPI.addSubtitle(GUITable, "", parent, {"gui-description.PLBuffer"})
	local row = GAPI.addFlow(GUITable, "", parent, "horizontal", false)
	row.style.vertical_align = "center"
	GAPI.addLabel(GUITable, "", row, {"gui-description.PLBufferLimit"}, _mfOrange, {"gui-description.PLBufferLimitTT", config.fluidFactor, config.bufferMax})
	local field = GAPI.addTextField(GUITable, "D.A.BufferLimit", row, tostring(self.bufferLimit), {"gui-description.PLBufferLimitTT", config.fluidFactor, config.bufferMax}, false, true, false, false, false, {ID=self.entID})
	field.style.width = 80
	GAPI.addSimpleButton(GUITable, "D.A.FillBuffer", row, "", "", true, {ID=self.entID}).style.left_margin = 12
	GAPI.addTable(GUITable, "DA.BufferTable", parent, 4, true).style.horizontal_spacing = 8
	GUITable.vars["DA.BufferKeys"] = nil
end

function DA:createProductionInfos(GUITable, parent)
	if self.isLine then self:createBufferInfos(GUITable, parent) end
	GAPI.addSubtitle(GUITable, "", parent, {"gui-description.PLBalance"})
	local balance = GAPI.addTable(GUITable, "DA.BalanceTable", parent, 5, true)
	balance.style.horizontal_spacing = 10
	for column = 2, 5 do balance.style.column_alignments[column] = "right" end
	GUITable.vars["DA.BalanceKeys"] = nil
end

-- Theoretical balance of the building per minute, all machines at full speed: --
-- {{type, name, need, prod, intern}, ...} in stage order. intern = the part of need the other --
-- machines in it cover, products sent to "network only" or destroyed don't count for it --
function DA:balance()
	local list, rows = {}, {}
	local function row(info)
		local key = needKey(info.type, info.name, info.quality)
		if rows[key] == nil then
			rows[key] = {type=info.type, name=info.name, quality=IS.quality(info.quality), key=key, need=0, prod=0, inside=0}
			table.insert(list, rows[key])
		end
		return rows[key]
	end
	for i = 1, self:slotCount() do
		local slot = self.slots[i]
		if slot ~= nil then
			local inputs, outputs = self:getSlotIOInfo(slot)
			for _, info in ipairs(inputs) do
				-- Labs have no rate --
				if info.exact ~= nil then
					local r = row(info)
					r.need = r.need + info.exact
				end
			end
			for _, info in ipairs(self:splitOutputs(slot, outputs)) do
				local r = row(info)
				r.prod = r.prod + info.exact
				local mode = DA.itemMode(slot, info.name, info.quality)
				if mode ~= "network" and mode ~= "void" then r.inside = r.inside + info.exact end
			end
		end
	end
	for _, r in ipairs(list) do r.intern = math.min(r.need, r.inside) end
	return list
end

-- Resource | Need | Prod | From intern | Stock (what the machines can take from the Data Network) --
function DA:updateBalance(GUITable)
	local content = GUITable.vars["DA.BalanceTable"]
	if content == nil or content.valid == false then return end
	local list = self:balance()
	local keys = ""
	for _, r in ipairs(list) do keys = keys .. r.key .. ";" end
	if GUITable.vars["DA.BalanceKeys"] ~= keys then
		GUITable.vars["DA.BalanceKeys"] = keys
		content.clear()
		for _, name in ipairs({"Resource", "Need", "Prod", "Intern", "Stock"}) do
			GAPI.addLabel(GUITable, "", content, {"gui-description.PLBalance" .. name}, _mfOrange, {name == "Stock" and "gui-description.PLBalanceStockTT" or "gui-description.PLBalanceTT"})
		end
		for _, r in ipairs(list) do
			local name = prototypes[r.type][r.name].localised_name
			local label = GAPI.addLabel(GUITable, "", content, {"", r.type == "item" and IS.richText(r.name, r.quality) or "[fluid=" .. r.name .. "]", " ", name}, _mfWhite, name)
			label.style.maximal_width = 140
			for _ = 1, 4 do
				local number = GAPI.addLabel(GUITable, "", content, "", _mfWhite)
				number.style.minimal_width = 55
				number.style.horizontal_align = "right"
			end
		end
	end
	local cells = content.children
	local net = self.active and CN.view(self) or self.dataNetwork
	for i, r in ipairs(list) do
		cells[i * 5 + 2].caption = r.need > 0 and Util.toRNumber(r.need) or "-"
		cells[i * 5 + 3].caption = r.prod > 0 and Util.toRNumber(r.prod) or "-"
		cells[i * 5 + 4].caption = r.need > 0 and Util.toRNumber(r.intern) or "-"
		-- Green: covered, yellow: made in the line, but not enough of it stays inside --
		local covered = r.intern >= r.need * 0.9999
		cells[i * 5 + 4].style.font_color = (r.need <= 0 or r.prod <= 0) and _mfWhite or covered and _mfGreen or _mfYellow
		-- Yellow: old stock that is hardly used, the machines inside cover the whole need (calculated) --
		local stock = net ~= nil and (r.type == "fluid" and net:hasFluid(r.name) or r.type == "item" and net:hasItem(r.name, r.quality)) or 0
		local unused = stock >= 1 and r.need > 0 and r.intern > 0 and covered
		local cell = cells[i * 5 + 5]
		cell.caption = stock >= 1 and Util.toRNumber(math.floor(stock)) or "-"
		cell.style.font_color = unused and _mfYellow or _mfWhite
		cell.tooltip = {unused and "gui-description.PLBalanceOldStockTT" or "gui-description.PLBalanceStockTT"}
	end
end

-- One fixed cell per product, also when it is empty: the window must not jump while the buffer --
-- fills and empties. The cells are only rebuilt when a recipe or a destination changes --
function DA:updateBufferInfos(GUITable)
	local content = GUITable.vars["DA.BufferTable"]
	if content == nil or content.valid == false then return end
	local button = GUITable.vars["D.A.FillBuffer"]
	if button ~= nil and button.valid then
		button.caption = {"gui-description." .. (self.filling ~= nil and "PLFillStop" or "PLFill")}
		button.tooltip = {"gui-description." .. (self.filling ~= nil and "PLFillStopTT" or "PLFillTT")}
	end
	local products = self:bufferProducts()
	local keys = ""
	for _, product in ipairs(products) do keys = keys .. needKey(product.type, product.name, product.quality) .. ";" end
	if GUITable.vars["DA.BufferKeys"] ~= keys then
		GUITable.vars["DA.BufferKeys"] = keys
		content.clear()
		for _, product in ipairs(products) do
			local label = GAPI.addLabel(GUITable, "", content, "", _mfWhite, prototypes[product.type][product.name].localised_name)
			label.style.minimal_width = 100
		end
		if #products == 0 then GAPI.addLabel(GUITable, "", content, {"gui-description.Empty"}, _mfWhite) end
	end
	for i, product in ipairs(products) do
		local amount, limit = 0, self.bufferLimit
		if product.type == "fluid" then
			local entry = self.buffer.fluids[product.name]
			amount, limit = entry and entry.amount or 0, limit * config.fluidFactor
		else
			local entry = self.buffer.items[bufferKey(product.name, product.quality)]
			amount = entry and entry.count or 0
		end
		content.children[i].caption = (product.type == "item" and IS.richText(product.name, product.quality) or "[fluid=" .. product.name .. "]") .. " " .. Util.toRNumber(math.floor(amount)) .. " / " .. Util.toRNumber(limit)
	end
end
