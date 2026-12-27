-- DEEP STORAGE OBJECT --
-- Holds one Item (the filter). Without Quality Cards it holds one quality of it; every inserted
-- Quality Card (MFQualityCard, via the GUI) lets it hold one more quality, up to all qualities
-- the game has (IS.qualityCount(), quality mods may add or remove some). The Items are counted
-- per quality in self.contents; inventoryCount is the total of all qualities.

-- Create the Deep Storage base object --
DSR = {
	ent = nil,
	player = "",
	MF = nil,
	entID = 0,
	updateTick = 80,
	lastUpdate = 0,
	inventoryItem = nil,
	inventoryCount = 0, -- total of all qualities
	contents = nil, -- [quality name] = {count=n, expiry=tick or nil}, see scripts/network/item-store.lua
	cards = 0, -- inserted Quality Cards
	-- inventoryQuality / inventoryExpiry: old single quality format, converted by DSR:migrate() --
	ID = 0,
	filter = nil,
	max = nil
}

-- Constructor --
function DSR:new(object)
	if object == nil then return end
	local t = {}
	local mt = {}
	setmetatable(t, mt)
	mt.__index = DSR
	t.ent = object
	if object.last_user == nil then return end
	t.player = object.last_user.name
	t.MF = getMFBySurface(object.surface)
	t.entID = object.unit_number
	t.ID = getEntID(storage.deepStorageTable)
	t.contents = {}
	t.cards = 0
	t.MF.dataNetwork.DSRTable[object.unit_number] = t
	t.MF.dataNetwork.DSRIndexDirty = true
	UpSys.addObj(t)
	return t
end

-- Reconstructor --
function DSR:rebuild(object)
	if object == nil then return end
	local mt = {}
	mt.__index = DSR
	setmetatable(object, mt)
end

-- Destructor --
function DSR:remove()
	-- Remove from the Update System --
	UpSys.removeObj(self)
	-- Remove from the MF Object --
	self.MF.dataNetwork.DSRTable[self.ent.unit_number] = nil
	self.MF.dataNetwork.DSRIndexDirty = true
end

-- Tell the Data Network that the item index has to be rebuilt (filter or content changed) --
function DSR:markIndexDirty()
	if self.MF ~= nil and self.MF.dataNetwork ~= nil then
		self.MF.dataNetwork.DSRIndexDirty = true
	end
end

-- Is valid --
function DSR:valid()
	if self.ent ~= nil and self.ent.valid then return true end
	return false
end

-- Copy Settings --
function DSR:copySettings(obj)
	self.filter = obj.filter
	self:markIndexDirty()
end

-- Convert the old single quality format (inventoryQuality, inventoryExpiry) --
function DSR:migrate()
	if self.contents ~= nil then return end
	self.contents = {}
	if self.inventoryItem ~= nil and (self.inventoryCount or 0) > 0 then
		self.contents[self.inventoryQuality or IS.defaultQuality] = {count=self.inventoryCount, expiry=self.inventoryExpiry}
	end
	self.inventoryQuality = nil
	self.inventoryExpiry = nil
	self.cards = self.cards or 0
end

-- Recount the total and forget the Item when everything is gone --
function DSR:recount()
	local total = 0
	for quality, entry in pairs(self.contents) do
		if entry.count <= 0 then self.contents[quality] = nil else total = total + entry.count end
	end
	self.inventoryCount = total
	if total <= 0 and self.inventoryItem ~= nil then
		self.inventoryItem = nil
		self:markIndexDirty()
	end
end

-- Item Tags to Content --
function DSR:itemTagsToContent(tags)
	self.contents = {}
	self.inventoryItem = tags.inventoryItem or nil
	self.filter = tags.filter or nil
	self.cards = tags.cards or 0
	if self.inventoryItem ~= nil then
		if tags.contents ~= nil then
			for _, entry in pairs(tags.contents) do
				self.contents[entry.quality] = {count=entry.count, expiry=IS.expiryFromPercent(self.inventoryItem, entry.quality, entry.spoilPercent)}
			end
		elseif (tags.inventoryCount or 0) > 0 then
			-- Old item tags: one quality --
			local quality = tags.inventoryQuality or IS.defaultQuality
			self.contents[quality] = {count=tags.inventoryCount, expiry=IS.expiryFromPercent(self.inventoryItem, quality, tags.spoilPercent)}
		end
	end
	self:recount()
	self:validate()
end

-- Content to Item Tags --
function DSR:contentToItemTags(tags)
	self:migrate()
	if self.inventoryItem ~= nil or self.filter ~= nil or (self.cards or 0) > 0 then
		local list = {}
		for quality, entry in pairs(self.contents) do
			table.insert(list, {quality=quality, count=entry.count, spoilPercent=IS.percentFromExpiry(self.inventoryItem, quality, entry.expiry)})
		end
		tags.set_tag("Infos", {inventoryItem=self.inventoryItem, contents=list, cards=self.cards, filter=self.filter})
		tags.custom_description = {"", tags.prototype.localised_description, {"item-description.DeepStorageC", self.inventoryItem or self.filter or "-", self.inventoryCount or 0}}
	end
end

-- Update --
function DSR:update()
	-- Set the lastUpdate variable --
	self.lastUpdate = game.tick
	
	-- Check the Validity --
	if valid(self) == false then
		self:remove()
		return
	end

	self:migrate()

	-- Display the Item Icon --
	if self.inventoryItem == nil and self.filter == nil then return true end
	local sprite = "item/" .. (self.inventoryItem or self.filter)
	rendering.draw_sprite{sprite=sprite, target=self.ent, surface=self.ent.surface, time_to_live=self.updateTick + 1, target_offset={0,-0.35}, render_layer=131}
end

-- Tooltip Infos --
function DSR:getTooltipInfos(GUITable, mainFrame, justCreated)


	if justCreated == true then

		-- Set the GUI Title --
		GUITable.vars.GUITitle.caption = {"", {"gui-description.DeepStorage"}, " ", self.ID}

		-- Create the Inventory Frame --
		local inventoryFrame = GAPI.addFrame(GUITable, "InventoryFrame", mainFrame, "vertical", true)
		inventoryFrame.style = "MFFrame1"
		inventoryFrame.style.vertically_stretchable = true
		inventoryFrame.style.left_padding = 3
		inventoryFrame.style.right_padding = 3
		inventoryFrame.style.left_margin = 3
		inventoryFrame.style.right_margin = 3
		inventoryFrame.style.width = 200

		-- Add the Title --
		GAPI.addSubtitle(GUITable, "", inventoryFrame, {"gui-description.Inventory"})

		-- Create the Inventory Table --
		GAPI.addTable(GUITable, "InventoryTable", inventoryFrame, 1, true)

		-- Create the Settings Frame --
		local settingsFrame = GAPI.addFrame(GUITable, "SettingsFrame", mainFrame, "vertical", true)
		settingsFrame.style = "MFFrame1"
		settingsFrame.style.vertically_stretchable = true
		settingsFrame.style.left_padding = 3
		settingsFrame.style.right_padding = 3
		settingsFrame.style.right_margin = 3
		settingsFrame.style.width = 160

		-- Add the Title --
		GAPI.addSubtitle(GUITable, "", settingsFrame, {"gui-description.Settings"})

		-- Create the Filter Selection --
		GAPI.addLabel(GUITable, "", settingsFrame, {"", {"gui-description.FilterSelect"}, ":"}, nil, {"gui-description.TargetedStorage"}, false, nil, _mfLabelType.yellowTitle)
		local filter = GAPI.addFilter(GUITable, "D.S.R.Filter", settingsFrame, nil, true, "item", 40, {ID=self.ent.unit_number})
		GUITable.vars.filter = filter

		-- Create the Max amout Textfield --
		GAPI.addLabel(GUITable, "", settingsFrame, {"gui-description.DSDTMaxItemsAmount"}, nil, {"gui-description.DSDTMaxItemsAmountTT"}, false, nil, _mfLabelType.yellowTitle)
		local textfield = GAPI.addTextField(GUITable, "D.S.R.Max", settingsFrame, self.max, "", false, true, false, false, false, {ID=self.ent.unit_number})
		textfield.style.bottom_margin = 5
		textfield.style.width = 120

	end

	-- Get the Table --
	local inventoryTable = GUITable.vars.InventoryTable

	-- Clear the Table --
	inventoryTable.clear()

	self:migrate()

	-- Get the Item Name --
	local itemName = nil
	if self.inventoryItem ~= nil then
		itemName = Util.getLocItemName(self.inventoryItem)
	elseif self.filter ~= nil then
		itemName = Util.getLocItemName(self.filter)
	else
		itemName = {"gui-description.Empty"}
	end

	-- Create the Item Name Label --
	GAPI.addLabel(GUITable, "", inventoryTable, {"gui-description.DSDTItemName", itemName}, _mfOrange)

	-- Create the Item Amount Label --
	local text = {"gui-description.DSDTAmount", Util.toRNumber(self.inventoryCount or 0)}
	if self.max ~= nil then
		text = {"gui-description.DSDTAmount2", Util.toRNumber(self.inventoryCount or 0), Util.toRNumber(self.max)}
	end
	GAPI.addLabel(GUITable, "", inventoryTable, text, _mfOrange)

	-- One line per stored quality --
	for _, entry in pairs(self:contentList()) do
		GAPI.addLabel(GUITable, "", inventoryTable, {"", IS.richText(self.inventoryItem, entry.quality), " ", Util.toRNumber(entry.count)}, _mfOrange)
	end

	-- Quality Cards (only when the game has more than one quality) --
	if self:maxCards() > 0 or (self.cards or 0) > 0 then
		local stored = #self:contentList()
		local color = stored > self:qualitySlots() and _mfRed or _mfOrange
		GAPI.addLabel(GUITable, "", inventoryTable, {"gui-description.DSRQualities", stored, self:qualitySlots()}, color, {"gui-description.DSRQualitiesTT"})
		GAPI.addLabel(GUITable, "", inventoryTable, {"gui-description.DSRCards", self.cards or 0, self:maxCards()}, _mfOrange, {"gui-description.DSRQualitiesTT"})
		-- Two buttons side by side, sized to fit the frame --
		local flow = GAPI.addFlow(GUITable, "", inventoryTable, "horizontal")
		flow.style.horizontal_spacing = 4
		local add = GAPI.addSimpleButton(GUITable, "D.S.R.CardAdd", flow, {"gui-description.DSRCardAdd"}, {"gui-description.DSRCardAddTT"}, false, {ID=self.ent.unit_number})
		local remove = GAPI.addSimpleButton(GUITable, "D.S.R.CardRemove", flow, {"gui-description.DSRCardRemove"}, {"gui-description.DSRCardRemoveTT"}, false, {ID=self.ent.unit_number})
		for _, button in pairs({add, remove}) do
			button.style.minimal_width = 0
			button.style.width = 88
		end
	end

	-- Create the Filter Label --
	local filterName = self.filter ~= nil and Util.getLocItemName(self.filter) or {"gui-description.None"}
	GAPI.addLabel(GUITable, "", inventoryTable, {"gui-description.DSDTFilter", filterName}, _mfOrange)

	-- Update the Filter --
	GUITable.vars.filter.elem_value = self.filter

end

-- Highest number of Quality Cards that make sense: one per extra quality of the game --
function DSR:maxCards()
	return IS.qualityCount() - 1
end

-- Number of qualities this storage may hold: 1 + inserted Quality Cards --
-- (cards above the current maximum, e.g. after a quality mod was removed, don't count) --
function DSR:qualitySlots()
	return 1 + math.max(0, math.min(self.cards or 0, self:maxCards()))
end

-- Return a list of all stored qualities: {quality=, count=}, normal first, then by name --
function DSR:contentList()
	self:migrate()
	local list = {}
	for quality, entry in pairs(self.contents) do
		if entry.count > 0 then table.insert(list, {quality=quality, count=entry.count}) end
	end
	table.sort(list, function(x, y)
		if x.quality == y.quality then return false end
		if x.quality == IS.defaultQuality then return true end
		if y.quality == IS.defaultQuality then return false end
		return x.quality < y.quality
	end)
	return list
end

-- Return the number of item present inside the Inventory --
function DSR:hasItem(name, quality)
	if self.inventoryItem == nil or self.inventoryItem ~= name then return 0 end
	self:migrate()
	local entry = self.contents[IS.quality(quality)]
	return entry and entry.count or 0
end

-- Return if the Item can be accepted --
-- Note: this only checks whether there's ANY room, not whether the full requested
-- count fits. addItem() below already caps to whatever space is actually available,
-- so rejecting here just because the full count wouldn't fit used to permanently
-- deadlock a storage the moment it had less free space than a single incoming batch.
function DSR:canAccept(name, count, quality)
	if self.filter == nil then return false end
	if self.filter ~= nil and self.filter ~= name then return false end
	if self.inventoryItem ~= nil and self.inventoryItem ~= name then return false end
	if self.max ~= nil and self.max <= self.inventoryCount then return false end
	self:migrate()
	-- Qualities: 1 + Quality Cards. With more stored qualities than slots (a card was taken --
	-- out) the storage takes nothing new until it is below the limit again --
	local stored = 0
	for _, entry in pairs(self.contents) do
		if entry.count > 0 then stored = stored + 1 end
	end
	local slots = self:qualitySlots()
	if stored > slots then return false end
	local entry = self.contents[IS.quality(quality)]
	if entry ~= nil and entry.count > 0 then return true end
	return stored < slots
end

-- Return the amount of space available --
function DSR:availableSpace()
	return (self.max or 999999999999999999999999999) - self.inventoryCount
end

-- Add Items --
function DSR:addItem(name, count, quality, spoilPercent)
	if self:canAccept(name, count, quality) ~= true then return 0 end
	local inserted = math.min(count, self:availableSpace())
	if inserted <= 0 then return 0 end
	quality = IS.quality(quality)
	local entry = self.contents[quality]
	local expiry = IS.expiryFromPercent(name, quality, spoilPercent)
	if entry == nil then
		self.contents[quality] = {count=inserted, expiry=expiry}
	else
		entry.expiry = IS.blendExpiry(entry.expiry, entry.count, expiry, inserted)
		entry.count = entry.count + inserted
	end
	if self.inventoryItem == nil then
		self.inventoryItem = name
		self:markIndexDirty()
	end
	self.inventoryCount = self.inventoryCount + inserted
	return inserted
end

-- Remove Items, return the amount removed and its spoil percent --
function DSR:getItem(name, count, quality)
	if self.inventoryItem == nil or self.inventoryItem ~= name then return 0, 0 end
	self:migrate()
	quality = IS.quality(quality)
	local entry = self.contents[quality]
	if entry == nil or entry.count <= 0 then return 0, 0 end
	local removed = math.min(count, entry.count)
	local spoilPercent = IS.percentFromExpiry(name, quality, entry.expiry)
	entry.count = entry.count - removed
	self:recount()
	return removed, spoilPercent
end

-- Take every fully spoiled quality out and return what it turned into: list of {name, quality, count} --
-- The spoil result usually doesn't match this storage's filter, so the Data Network re-adds it --
function DSR:takeSpoiled()
	if self.inventoryItem == nil then return nil end
	self:migrate()
	local result = IS.spoilResult(self.inventoryItem)
	local list = nil
	for quality, entry in pairs(self.contents) do
		if entry.count > 0 and IS.isExpired(entry.expiry) then
			if result ~= nil then
				list = list or {}
				table.insert(list, {name=result, quality=quality, count=entry.count})
			end
			entry.count = 0
		end
	end
	self:recount()
	return list
end

-- Settings To Blueprint Tags --
function DSR:settingsToBlueprintTags()
	local tags = {}
	tags["selfFilter"] = self.filter
	return tags
end

-- Blueprint Tags To Settings --
function DSR:blueprintTagsToSettings(tags)
	self.filter = tags["selfFilter"]
	self:markIndexDirty()
end

-- Check stored data, and remove invalid record
function DSR:validate()
	self:migrate()
	-- Remove the Item if it doesn't exist anymore --
	if self.inventoryItem ~= nil and prototypes.item[self.inventoryItem] == nil then
		self.inventoryItem = nil
		self.contents = {}
	end

	-- Qualities that don't exist anymore (quality mod removed) become normal --
	for quality, entry in pairs(self.contents) do
		if prototypes.quality[quality] == nil then
			self.contents[quality] = nil
			local normal = self.contents[IS.defaultQuality]
			if normal == nil then
				self.contents[IS.defaultQuality] = {count=entry.count, expiry=nil}
			else
				normal.count = normal.count + entry.count
			end
		end
	end
	self:recount()

	-- Remove the Item Filter if it doesn't exist anymore --
	if self.filter ~= nil and prototypes.item[self.filter] == nil then
		self.filter = nil
	end
	self:markIndexDirty()
end

-- Called if the Player interacted with the GUI --
function DSR.interaction(event)
	-- Insert / take out a Quality Card --
	if event.element.name == "D.S.R.CardAdd" or event.element.name == "D.S.R.CardRemove" then
		local deepStorage = storage.deepStorageTable[event.element.tags.ID]
		local player = getPlayer(event.player_index)
		if deepStorage == nil or player == nil or prototypes.item["MFQualityCard"] == nil then return end
		local inv = player.get_main_inventory()
		if inv == nil then return end
		deepStorage:migrate()
		if event.element.name == "D.S.R.CardAdd" then
			if (deepStorage.cards or 0) >= deepStorage:maxCards() then
				player.print({"gui-description.DSRCardsFull"})
			elseif inv.remove({name="MFQualityCard", count=1}) > 0 then
				deepStorage.cards = (deepStorage.cards or 0) + 1
			else
				player.print({"gui-description.DSRNoCard"})
			end
		elseif (deepStorage.cards or 0) > 0 then
			if inv.insert({name="MFQualityCard", count=1}) > 0 then
				deepStorage.cards = deepStorage.cards - 1
			end
		end
		GUI.updateAllGUIs(true)
		return
	end
	-- If this is a Deep Storage Filter --
	if string.match(event.element.name, "D.S.R.Filter") then
		local id = event.element.tags.ID
		local deepStorage = storage.deepStorageTable[id]
		if deepStorage == nil then return end
		if event.element.elem_value ~= nil then
			deepStorage.filter = event.element.elem_value
		else
			deepStorage.filter = nil
			if deepStorage.inventoryCount <= 0 then
				deepStorage.inventoryItem = nil
			end
		end
		deepStorage:markIndexDirty()
		GUI.updateAllGUIs(true)
		return
	end
	-- If this is a Max Textfield --
	if string.match(event.element.name, "D.S.R.Max") then
		local id = event.element.tags.ID
		local deepStorage = storage.deepStorageTable[id]
		if deepStorage == nil then return end
		if event.element.text ~= nil and event.element.text ~= "" and event.element.text ~= "0" then
			deepStorage.max = tonumber(event.element.text)
		else
			deepStorage.max = nil
		end
		GUI.updateAllGUIs(true)
		return
	end
end