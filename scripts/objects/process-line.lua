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

function DA:initLine()
	self.isLine = true
	self.buffer = {items={}, fluids={}} -- items[name] = {count, expiry}, fluids[name] = {amount, temperature}
	self.bufferLimit = config.bufferDefault -- per product, fluids: x fluidFactor
end

function DA:validateLine()
	self.buffer = self.buffer or {items={}, fluids={}}
	self.bufferLimit = self.bufferLimit or config.bufferDefault
	self.lineNeedsCache = nil
	for name, _ in pairs(self.buffer.items) do
		if prototypes.item[name] == nil then self.buffer.items[name] = nil end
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

-- Everything the stages consume: {["item/iron-plate"] = true, ...} --
function DA:lineNeeds()
	if self.lineNeedsCache ~= nil then return self.lineNeedsCache end
	local needs = {}
	for _, slot in pairs(self.slots) do
		if slot.assemblerEnt ~= nil and slot.assemblerEnt.valid then
			local recipe = DA.getRecipe(slot.assemblerEnt)
			if slot.assemblerEnt.type ~= "furnace" then
				for _, ingredient in pairs(recipe and recipe.ingredients or {}) do needs[ingredient.type .. "/" .. ingredient.name] = true end
			end
			if slot.resourceFilter ~= nil then needs["item/" .. slot.resourceFilter] = true end
			if slot.fuelFilter ~= nil then needs["item/" .. slot.fuelFilter] = true end
		end
	end
	self.lineNeedsCache = needs
	return needs
end

-- Store Items or fluid, return the amount that fits --
function DA:bufferAddItem(name, count, spoil)
	local entry = self.buffer.items[name]
	local added = math.min(count, self.bufferLimit - (entry and entry.count or 0))
	if added <= 0 then return 0 end
	local expiry = IS.expiryFromPercent(name, nil, spoil)
	if entry == nil then
		self.buffer.items[name] = {count=added, expiry=expiry}
	else
		entry.expiry = IS.blendExpiry(entry.expiry, entry.count, expiry, added)
		entry.count = entry.count + added
	end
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
	local entry = IS.quality(quality) == IS.defaultQuality and self.items[name] or nil
	return entry and entry.count or 0
end

function BufferView:getItem(name, count, quality)
	count = math.min(count, self:hasItem(name, quality))
	if count <= 0 then return 0, 0 end
	local entry = self.items[name]
	local spoil = IS.percentFromExpiry(name, nil, entry.expiry)
	entry.count = entry.count - count
	if entry.count <= 0 then self.items[name] = nil end
	return count, spoil
end

-- Items the machine refused: back without a limit --
function BufferView:returnItems(name, count, _, spoil)
	local entry = self.items[name]
	if entry ~= nil then entry.count = entry.count + count
	else self.items[name] = {count=count, expiry=IS.expiryFromPercent(name, nil, spoil)} end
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

-- Move the products the line keeps from a machine into the buffer --
function DA:stageToBuffer(slot, needs)
	local ent = slot.assemblerEnt
	local function keeps(type, name)
		local mode = DA.productMode(slot, name)
		return mode == "internal" or (mode == "auto" and needs[type .. "/" .. name] == true)
	end
	local outInv = DA.outputInv(ent)
	for i = 1, outInv and #outInv or 0 do
		local stack = outInv[i]
		if stack.valid_for_read and keeps("item", stack.name) then
			local quality, spoil = IS.stackInfos(stack)
			if quality == IS.defaultQuality and IS.isPlainStack(stack) then
				local added = self:bufferAddItem(stack.name, stack.count, spoil)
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
		if product.type == "fluid" and keeps("fluid", product.name) then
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

-- Put the whole buffer into the Data Network (the line is removed) --
function DA:returnBuffer()
	for name, entry in pairs(self.buffer.items) do
		self:storeItems(name, entry.count, nil, IS.percentFromExpiry(name, nil, entry.expiry))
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
		if slot.assemblerEnt ~= nil and slot.assemblerEnt.valid and slot.wrongSurface == nil then
			for _, source in ipairs({buffer, net}) do
				self:processSlotInput(slot, source)
				self:fillSlotFluids(slot, source)
				self:processSlotFuel(slot, source)
			end
		end
	end
end

-- Once per second --
function DA:lineCompleteUpdate()
	self.lineNeedsCache = nil
	for _, slot in pairs(self.slots) do self:applyScale(slot) end
	self.updateTick = self:lineUpdateTick()
	-- Spoiled Items turn into their spoil result --
	for name, entry in pairs(self.buffer.items) do
		if IS.isExpired(entry.expiry) then
			self.buffer.items[name] = nil
			local result = IS.spoilResult(name)
			if result ~= nil then self:storeItems(result, entry.count) end
		end
	end
	-- Left over from an old recipe: nobody takes it and no stage keeps it inside --
	local net = self.active and CN.view(self) or nil
	if net == nil then return end
	local keep = {}
	for key, _ in pairs(self:lineNeeds()) do keep[key] = true end
	for _, slot in pairs(self.slots) do
		local recipe = DA.slotRecipePrototype(slot)
		for _, product in pairs(recipe and recipe.products or {}) do
			if product.name ~= nil and DA.productMode(slot, product.name) == "internal" then keep[product.type .. "/" .. product.name] = true end
		end
	end
	for name, entry in pairs(self.buffer.items) do
		if keep["item/" .. name] == nil and net:canAcceptItem(name, entry.count) then
			entry.count = entry.count - net:addItems(name, entry.count, nil, IS.percentFromExpiry(name, nil, entry.expiry))
			if entry.count <= 0 then self.buffer.items[name] = nil end
		end
	end
	for name, entry in pairs(self.buffer.fluids) do
		if keep["fluid/" .. name] == nil and net:canAcceptFluid(name, entry.amount) then
			entry.amount = entry.amount - net:addFluid(name, entry.amount, entry.temperature)
			if entry.amount <= 0.0001 then self.buffer.fluids[name] = nil end
		end
	end
end

-------------------------------------------------- Machines and modules --------------------------------------------------

-- Items a player can spend: hand + main inventory --
local function playerHas(player, name, quality)
	local count = 0
	local cursor, inv = player.cursor_stack, player.get_main_inventory()
	if cursor ~= nil and cursor.valid_for_read and cursor.name == name and cursor.quality.name == quality then count = cursor.count end
	if inv ~= nil then count = count + inv.get_item_count{name=name, quality=quality} end
	return count
end

local function playerPay(player, name, quality, count)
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
	count = math.min(count, playerHas(player, slot.assemblerItemName, quality))
	local modules = slot.count > 0 and IS.inventoryEntries(DA.moduleInv(ent)) or {}
	for _, entry in pairs(modules) do
		local possible = math.floor(playerHas(player, entry.name, entry.quality) / entry.count)
		if possible < count then
			count = possible
			player.print({"gui-description.PLModulesMissing", entry.count, IS.richText(entry.name, entry.quality)})
		end
	end
	if count <= 0 then return 0 end
	playerPay(player, slot.assemblerItemName, quality, count)
	for _, entry in pairs(modules) do playerPay(player, entry.name, entry.quality, entry.count * count) end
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
		if installed and (name ~= slot.assemblerItemName or quality ~= slot.assemblerEnt.quality.name) then
			player.print({"gui-description.PLOtherMachine"})
			return
		end
		if installed == false and self:createStageMachine(slot, name, quality) == false then
			player.print({"gui-description.PLWrongMachine"})
			return
		end
		self:addStageMachines(slot, player, all and math.huge or 1)
		return
	end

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
		if playerHas(player, new.name, new.quality) < count then
			player.print({"gui-description.PLModulesMissing", count, IS.richText(new.name, new.quality)})
			return
		end
		modInv[moduleSlot].clear()
		if modInv.insert(new) == 0 then
			-- Not allowed in this machine or for this recipe --
			if old ~= nil then modInv.insert(old) end
			return
		end
		playerPay(player, new.name, new.quality, count)
	else
		modInv[moduleSlot].clear()
	end
	if old ~= nil then self:giveBack(player, old.name, count, old.quality) end
	self:applyScale(slot)
end

-------------------------------------------------- Blueprint --------------------------------------------------

-- Machines and modules come out of the player's inventory; a stage gets as many as there are --
function DA:lineFromBlueprint(tags, player)
	if tags["daBufferLimit"] ~= nil then self:setBufferLimit(tags["daBufferLimit"]) end
	if player == nil or not player.valid or player.get_main_inventory() == nil then return end
	for key, data in pairs(tags["daSlots"]) do
		local i = tonumber(key)
		local quality = data.quality ~= nil and prototypes.quality[data.quality] ~= nil and data.quality or IS.defaultQuality
		if i ~= nil and i <= self:slotCount() and prototypes.item[data.assemblerItemName] ~= nil
			and playerHas(player, data.assemblerItemName, quality) > 0 then
			self.slots[i] = self.slots[i] or DA.newSlot(i)
			local slot = self.slots[i]
			if self:createStageMachine(slot, data.assemblerItemName, quality) then
				self:addStageMachines(slot, player, data.count or 1)
				if data.recipe ~= nil and slot.assemblerEnt.type ~= "furnace" and prototypes.recipe[data.recipe] ~= nil then slot.assemblerEnt.set_recipe(data.recipe) end
				local modInv = DA.moduleInv(slot.assemblerEnt)
				for mi, name in pairs(data.modules or {}) do
					local modQuality = data.moduleQualities and data.moduleQualities[mi] or IS.defaultQuality
					if modInv ~= nil and prototypes.item[name] ~= nil and prototypes.quality[modQuality] ~= nil
						and playerHas(player, name, modQuality) >= slot.count
						and modInv.insert{name=name, quality=modQuality, count=1} > 0 then
						playerPay(player, name, modQuality, slot.count)
					end
				end
				if data.limit and data.limit > 0 then slot.limit = data.limit end
				if data.fuelFilter and prototypes.item[data.fuelFilter] then slot.fuelFilter = data.fuelFilter end
				if data.resourceFilter and prototypes.item[data.resourceFilter] then slot.resourceFilter = data.resourceFilter end
				DA.readProductModes(slot, data)
				self:applyScale(slot)
			end
		end
	end
	self.lineNeedsCache = nil
end

-------------------------------------------------- GUI --------------------------------------------------

function DA:lineMachineTooltip(slot)
	if slot.assemblerEnt == nil or not slot.assemblerEnt.valid then return {"gui-description.PLEmptyStageTT", self:lineMaxCount()} end
	return {"gui-description.PLStageTT", slot.assemblerEnt.localised_name, slot.count, slot.scalable and self:lineMaxCount() or 1}
end

function DA:createLineInfos(GUITable, infoFrame)
	local help = GAPI.addLabel(GUITable, "", infoFrame, {"gui-description.PLHelp"}, _mfWhite)
	help.style.single_line = false
	help.style.maximal_width = 260
	GAPI.addSubtitle(GUITable, "", infoFrame, {"gui-description.PLBuffer"})
	local row = GAPI.addFlow(GUITable, "", infoFrame, "horizontal", false)
	row.style.vertical_align = "center"
	GAPI.addLabel(GUITable, "", row, {"gui-description.PLBufferLimit"}, _mfWhite, {"gui-description.PLBufferLimitTT", config.fluidFactor, config.bufferMax})
	local field = GAPI.addTextField(GUITable, "D.A.BufferLimit", row, tostring(self.bufferLimit), {"gui-description.PLBufferLimitTT", config.fluidFactor, config.bufferMax}, false, true, false, false, false, {ID=self.entID})
	field.style.width = 80
	local content = GAPI.addLabel(GUITable, "DA.BufferContent", infoFrame, "", _mfWhite, nil, true)
	content.style.single_line = false
end

function DA:updateLineInfos(GUITable)
	local label = GUITable.vars["DA.BufferContent"]
	if label == nil or label.valid == false then return end
	local lines = {}
	for name, entry in pairs(self.buffer.items) do
		table.insert(lines, "[item=" .. name .. "] " .. Util.toRNumber(entry.count) .. " / " .. Util.toRNumber(self.bufferLimit))
	end
	for name, entry in pairs(self.buffer.fluids) do
		table.insert(lines, "[fluid=" .. name .. "] " .. Util.toRNumber(entry.amount) .. " / " .. Util.toRNumber(self.bufferLimit * config.fluidFactor))
	end
	label.caption = #lines > 0 and table.concat(lines, "\n") or {"gui-description.Empty"}
end
