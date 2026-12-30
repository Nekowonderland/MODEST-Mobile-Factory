-- FRESHNESS OF THE SLOTS --
-- Extends DA (Data Assembler and Process Line) for Items that spoil (Gleba). Without such Items
-- nothing here changes anything and no setting is shown. The age groups are in item-store.lua.
--   small stocks       machines only get what they use up in a part of the shelf life
--   slot.freshFirst    the machine takes the freshest Items instead of the oldest
--   DN:reserve(name)   Items only for machines that make the same Item again (bacteria, eggs)

-- Part of the shelf life the stock inside a machine may last --
local stockShare = 0.25
-- The reserve counts as fresh up to this spoil percent, see DA:refreshReserve --
local freshShare = 0.5

-------------------------------------------------- Small stocks --------------------------------------------------

-- Crafts a machine keeps of an ingredient, less when it would spoil before it is used --
function DA.freshCrafts(ent, recipe, name, quality, crafts)
	local shelf = IS.spoilTicks(name, quality)
	if shelf <= 0 then return crafts end
	local craftTicks = recipe.energy / math.max(0.001, ent.crafting_speed) * 60
	return math.min(crafts, math.max(2, math.floor(shelf * stockShare / craftTicks)))
end

-- Fuel a machine keeps: a stack, or less when it spoils (nutrients) --
function DA.fuelTarget(ent, name)
	local proto = prototypes.item[name]
	if proto == nil then return 0 end
	local shelf = IS.spoilTicks(name)
	if shelf <= 0 then return proto.stack_size end
	local burner = ent.prototype.burner_prototype
	local perTick = (ent.prototype.get_max_energy_usage(ent.quality.name) or 0) * math.max(0.2, 1 + ent.consumption_bonus) / math.max(0.001, burner ~= nil and burner.effectivity or 1)
	return math.min(proto.stack_size, math.max(2, math.ceil(shelf * stockShare * perTick / math.max(1, proto.fuel_value))))
end

-- Burnt and spoiled fuel, spoiled science packs of a lab --
function DA.wasteInv(ent)
	if ent.type == "lab" then return ent.get_inventory(defines.inventory.lab_trash) end
	return ent.burner ~= nil and ent.burner.burnt_result_inventory or nil
end

-------------------------------------------------- Reserve for breeding --------------------------------------------------

-- Does the machine need the Item to make the same Item again? --
local function breeds(slot, name)
	local recipe = DA.slotRecipePrototype(slot)
	if recipe == nil then return false end
	local makes, takes = false, slot.fuelFilter == name
	for _, product in pairs(recipe.products) do if product.type == "item" and product.name == name then makes = true end end
	for _, ingredient in pairs(recipe.ingredients) do if ingredient.type == "item" and ingredient.name == name then takes = true end end
	return makes and takes
end

-- Items of a source this machine may take --
function DA:available(slot, net, name, quality)
	local stock = net:hasItem(name, quality)
	local reserve = self.dataNetwork:reserve(name)
	if reserve <= 0 or breeds(slot, name) then return stock end
	return math.max(0, stock - reserve)
end

-- The Max is reached, but the reserve is getting old: go on until it is fresh again --
function DA:refreshReserve(slot, product, net)
	if product.type ~= "item" then return false end
	local reserve = self.dataNetwork:reserve(product.name)
	if reserve <= 0 or breeds(slot, product.name) == false then return false end
	return net.freshItem ~= nil and net:freshItem(product.name, DA.slotQuality(slot), freshShare) < reserve
end

-- For blueprints: the reserves of the Items this machine breeds --
function DA:slotReserves(slot)
	local list = nil
	local recipe = DA.slotRecipePrototype(slot)
	for _, product in pairs(recipe ~= nil and recipe.products or {}) do
		if product.type == "item" and self.dataNetwork:reserve(product.name) > 0 and breeds(slot, product.name) then
			list = list or {}
			list[product.name] = self.dataNetwork:reserve(product.name)
		end
	end
	return list
end

-- A reserve the player already set for this network stays --
function DA:readReserves(list)
	for name, amount in pairs(list or {}) do
		if prototypes.item[name] ~= nil and self.dataNetwork:reserve(name) <= 0 then self.dataNetwork:setReserve(name, tonumber(amount)) end
	end
end

-------------------------------------------------- Window --------------------------------------------------

local function takesSpoiling(self, slot)
	if slot.fuelFilter ~= nil and IS.spoilTicks(slot.fuelFilter) > 0 then return true end
	for _, info in ipairs((self:getSlotIOInfo(slot))) do
		if info.type == "item" and IS.spoilTicks(info.name) > 0 then return true end
	end
	return false
end

-- The card is built again when these settings appear or disappear --
function DA:freshKey(slot)
	if slot.assemblerEnt == nil or slot.assemblerEnt.valid == false then return "" end
	return takesSpoiling(self, slot) and "spoils" .. tostring(slot.fuelFilter) or ""
end

function DA:addFreshFirst(GUITable, parent, slot, slotIndex)
	if takesSpoiling(self, slot) == false then return end
	DA.addChoice(GUITable, parent, "D.A.FreshFirst_" .. slotIndex, {"gui-description.DAFreshness"}, {"gui-description.DAFreshnessTT"}, {"old", "fresh"}, {{"gui-description.DAFreshnessOld"}, {"gui-description.DAFreshnessFresh"}}, slot.freshFirst and "fresh" or "old", {ID=self.entID, slotIndex=slotIndex})
end

function DA:addReserve(GUITable, parent, slot, slotIndex, k, name)
	if IS.spoilTicks(name) <= 0 or breeds(slot, name) == false then return end
	local row = GAPI.addFlow(GUITable, "", parent, "horizontal")
	row.style.vertical_align = "center"
	row.style.horizontal_spacing = 8
	GAPI.addLabel(GUITable, "", row, {"gui-description.DAReserve"}, SB.grey, {"gui-description.DAReserveTT"}).style.left_margin = 68
	local reserve = self.dataNetwork:reserve(name)
	local field = GAPI.addTextField(GUITable, "D.A.Reserve_" .. slotIndex .. "_" .. k, row, reserve > 0 and tostring(reserve) or "", {"gui-description.DAReserveTT"}, false, true, false, false, false, {ID=self.entID, slotIndex=slotIndex, product=name})
	field.style.width = 75
end

-- Return true if the event was one of the elements above --
function DA.freshInteraction(event)
	local element = event.element
	local fresh = string.find(element.name, "D.A.FreshFirst_", 1, true)
	if fresh == nil and string.find(element.name, "D.A.Reserve_", 1, true) == nil then return false end
	local obj = storage.dataAssemblerTable[element.tags.ID]
	if valid(obj) == false then return true end
	local slot = obj.slots[element.tags.slotIndex]
	if slot == nil then return true end
	if fresh ~= nil then
		slot.freshFirst = element.tags.choices[element.selected_index] == "fresh" or nil
	else
		obj.dataNetwork:setReserve(element.tags.product, tonumber(element.text))
	end
	return true
end
