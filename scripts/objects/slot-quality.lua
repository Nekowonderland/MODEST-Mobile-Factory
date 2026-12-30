-- QUALITY OF THE SLOTS --
-- Extends DA (Data Assembler and Process Line). Quality is a mod of its own: everything here also has
-- to work when only "normal" exists, and when a quality disappears from a running game.
--   recipe quality        set in the machine itself (LuaEntity.set_recipe), only ingredients of that quality
--   slot.resourceQuality  furnaces and recyclers: takes this quality and everything below (nil = normal)
--   slot.goodFrom[name]   from this quality on a product is "good": nil = better than the recipe,
--                         "never" = no difference
-- A good product is never destroyed or stuck: it goes to the machines inside that need exactly this
-- quality, else to the network. Everything below follows DA.productMode.

function IS.knownQuality(quality)
	return quality ~= nil and prototypes.quality[quality] ~= nil and quality or IS.defaultQuality
end

function IS.qualityLevel(quality)
	local proto = prototypes.quality[IS.quality(quality)]
	return proto ~= nil and proto.level or 0
end

-- Qualities the force can make, lowest first. Saved in the object (not in a local cache), so every --
-- player of a multiplayer game has the same list; read again once per second --
function DA:qualities()
	if self.qualityList == nil then
		local list = {}
		for name, proto in pairs(prototypes.quality) do
			if name == IS.defaultQuality or (proto.hidden ~= true and self.ent.force.is_quality_unlocked(name)) then table.insert(list, name) end
		end
		table.sort(list, function(x, y)
			local a, b = IS.qualityLevel(x), IS.qualityLevel(y)
			if a ~= b then return a < b end
			return x < y
		end)
		self.qualityList = list
	end
	return self.qualityList
end

-- Without another quality all settings stay hidden --
function DA:usesQuality()
	return #self:qualities() > 1
end

-- The quality itself, normal when it is gone or not unlocked --
function DA:allowedQuality(quality)
	for _, name in ipairs(self:qualities()) do if name == quality then return name end end
	return IS.defaultQuality
end

-- Quality a machine is set to, furnaces count as normal --
function DA.slotQuality(slot)
	local ent = slot.assemblerEnt
	if ent == nil or ent.valid == false or ent.type == "furnace" then return IS.defaultQuality end
	local _, quality = DA.getRecipe(ent)
	return IS.quality(quality)
end

-- Does a furnace take its resource in this quality? --
function DA.takesQuality(slot, quality)
	if quality == IS.defaultQuality then return true end
	return slot.resourceQuality ~= nil and IS.qualityLevel(quality) <= IS.qualityLevel(slot.resourceQuality)
end

function DA.isGood(slot, name, quality)
	quality = IS.quality(quality)
	local from = slot.goodFrom and slot.goodFrom[name]
	if from == "never" then return false end
	if from ~= nil then return IS.qualityLevel(quality) >= IS.qualityLevel(from) end
	-- Without a setting: better than what the machine is set to --
	if quality == IS.defaultQuality then return false end
	return IS.qualityLevel(quality) > IS.qualityLevel(DA.slotQuality(slot))
end

-- DA.productMode for one quality of the product --
function DA.itemMode(slot, name, quality)
	local mode = DA.productMode(slot, name)
	if mode ~= "auto" and mode ~= "network" and DA.isGood(slot, name, quality) then return "auto" end
	return mode
end

function DA:setGoodFrom(slot, name, value)
	slot.goodFrom = slot.goodFrom or {}
	slot.goodFrom[name] = value ~= "auto" and value or nil
end

-- What counts for the Max of a product: the good ones if the player chose a quality, else the --
-- quality of the recipe and better --
function DA:productStock(slot, name, net)
	local from = slot.goodFrom and slot.goodFrom[name]
	local level = IS.qualityLevel(from ~= nil and from ~= "never" and from or DA.slotQuality(slot))
	local stock = 0
	for _, quality in ipairs(self:qualities()) do
		if IS.qualityLevel(quality) >= level then stock = stock + net:hasItem(name, quality) end
	end
	return stock
end

-- Quality a furnace gets next: the one that is already in it, else the best the source has (the --
-- better ones are rare and would never get their turn) --
function DA:nextResourceQuality(slot, inputInv, net)
	local inside = inputInv.get_item_quality_counts(slot.resourceFilter)
	for quality, count in pairs(inside) do if count > 0 then return quality, count end end
	if slot.resourceQuality == nil then return IS.defaultQuality, 0 end
	local list = self:qualities()
	for i = #list, 1, -1 do
		if DA.takesQuality(slot, list[i]) and self:available(slot, net, slot.resourceFilter, list[i]) > 0 then return list[i], 0 end
	end
	return IS.defaultQuality, 0
end

-- Outputs of DA:getSlotIOInfo split into the qualities the modules make on average --
function DA:splitOutputs(slot, outputs)
	local ent = slot.assemblerEnt
	local effects = self:usesQuality() and ent ~= nil and ent.valid and ent.effects or nil
	local effect = effects ~= nil and effects.quality or 0
	if effect <= 0 then return outputs end
	local chances = prototypes.quality[IS.knownQuality(DA.slotQuality(slot))].get_roll_chances(effect, ent.force)
	local list = {}
	for _, info in ipairs(outputs) do
		if info.type ~= "item" then
			table.insert(list, info)
		else
			for _, quality in ipairs(self:qualities()) do
				local chance = chances[quality] or 0
				if chance > 0 then
					table.insert(list, {type="item", name=info.name, quality=quality, rate=info.rate * chance, exact=info.exact * chance, amount=info.amount})
				end
			end
		end
	end
	return list
end

-- A quality mod was removed: back to normal --
function DA:validateQuality()
	self.qualityList = nil
	for _, slot in pairs(self.slots) do
		if slot.resourceQuality ~= nil and prototypes.quality[slot.resourceQuality] == nil then slot.resourceQuality = nil end
		for name, quality in pairs(slot.goodFrom or {}) do
			if prototypes.item[name] == nil or (quality ~= "never" and prototypes.quality[quality] == nil) then slot.goodFrom[name] = nil end
		end
		if slot.plan ~= nil then
			slot.plan.quality = IS.knownQuality(slot.plan.quality)
			for _, module in pairs(slot.plan.modules) do module.quality = IS.knownQuality(module.quality) end
		end
	end
end

-------------------------------------------------- Window --------------------------------------------------

local function qualityName(quality)
	local proto = prototypes.quality[quality]
	return {"", "[quality=" .. quality .. "] ", proto ~= nil and proto.localised_name or quality}
end

-- Drop-down with qualities, choices are saved in tags.choices --
function DA.addChoice(GUITable, parent, name, caption, tooltip, choices, texts, current, tags)
	local row = GAPI.addFlow(GUITable, "", parent, "horizontal")
	row.style.vertical_align = "center"
	row.style.horizontal_spacing = 8
	GAPI.addLabel(GUITable, "", row, caption, SB.grey, tooltip).style.left_margin = 68
	local selected = 1
	for i, choice in ipairs(choices) do if choice == current then selected = i end end
	tags.choices = choices
	GAPI.addDropDown(GUITable, name, row, texts, selected, false, tooltip, tags).style.width = 190
end

-- Highest quality a furnace or recycler takes --
function DA:addResourceQuality(GUITable, parent, slot, slotIndex)
	if self:usesQuality() == false or slot.resourceFilter == nil or slot.assemblerEnt.type ~= "furnace" then return end
	local texts = {}
	for i, quality in ipairs(self:qualities()) do texts[i] = qualityName(quality) end
	DA.addChoice(GUITable, parent, "D.A.ResourceQuality_" .. slotIndex, {"gui-description.DAResourceQuality"}, {"gui-description.DAResourceQualityTT"}, self:qualities(), texts, slot.resourceQuality or IS.defaultQuality, {ID=self.entID, slotIndex=slotIndex})
end

function DA:addGoodFrom(GUITable, parent, slot, slotIndex, k, name)
	if self:usesQuality() == false then return end
	local choices, texts = {"auto"}, {{"gui-description.DAGoodAuto"}}
	for _, quality in ipairs(self:qualities()) do
		if quality ~= IS.defaultQuality then
			table.insert(choices, quality)
			table.insert(texts, qualityName(quality))
		end
	end
	table.insert(choices, "never")
	table.insert(texts, {"gui-description.DAGoodNever"})
	DA.addChoice(GUITable, parent, "D.A.GoodFrom_" .. slotIndex .. "_" .. k, {"gui-description.DAGoodFrom"}, {"gui-description.DAGoodFromTT"}, choices, texts, slot.goodFrom and slot.goodFrom[name] or "auto", {ID=self.entID, slotIndex=slotIndex, product=name})
end

-- Return true if the event was one of the drop-downs above (a click on them also arrives here) --
function DA.qualityInteraction(event)
	local element = event.element
	local good = string.find(element.name, "D.A.GoodFrom_", 1, true)
	if good == nil and string.find(element.name, "D.A.ResourceQuality_", 1, true) == nil then return false end
	local obj = storage.dataAssemblerTable[element.tags.ID]
	if valid(obj) == false then return true end
	local slot = obj.slots[element.tags.slotIndex]
	local choice = element.tags.choices[element.selected_index]
	if slot == nil or choice == nil then return true end
	if good ~= nil then
		obj:setGoodFrom(slot, element.tags.product, choice)
	else
		slot.resourceQuality = choice ~= IS.defaultQuality and choice or nil
	end
	obj.lineNeedsCache = nil
	return true
end
