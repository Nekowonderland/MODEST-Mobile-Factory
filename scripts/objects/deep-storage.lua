-- DEEP STORAGE OBJECT --
-- Holds one Item (the filter). Without Quality Cards it holds one quality of it; every inserted
-- Quality Card (MFQualityCard, via the GUI) lets it hold one more quality, up to all qualities
-- the game has (IS.qualityCount(), quality mods may add or remove some). The Items are counted
-- per quality in self.contents; inventoryCount is the total of all qualities.
-- A Stasis Card (MFStasisCard) slows the spoiling down and costs Quatron, both map settings.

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
	contents = nil, -- [quality name] = entry, see scripts/network/item-store.lua
	cards = 0, -- inserted Quality Cards
	stasis = nil, -- true: a Stasis Card is inserted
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
	self.stasis = tags.stasis
	if self.inventoryItem ~= nil then
		if tags.contents ~= nil then
			for _, entry in pairs(tags.contents) do
				self.contents[entry.quality] = IS.entryAdd(self.contents[entry.quality], self.inventoryItem, entry.quality, entry.count, entry.spoilPercent)
			end
		elseif (tags.inventoryCount or 0) > 0 then
			-- Old item tags: one quality --
			local quality = tags.inventoryQuality or IS.defaultQuality
			self.contents[quality] = IS.entryAdd(nil, self.inventoryItem, quality, tags.inventoryCount, tags.spoilPercent)
		end
	end
	self:recount()
	self:validate()
end

-- Content to Item Tags --
function DSR:contentToItemTags(tags)
	self:migrate()
	if self.inventoryItem ~= nil or self.filter ~= nil or (self.cards or 0) > 0 or self.stasis then
		local list = {}
		for quality, entry in pairs(self.contents) do
			for _, group in ipairs(IS.entryList(entry, self.inventoryItem, quality)) do
				table.insert(list, {quality=quality, count=group.count, spoilPercent=group.spoilPercent})
			end
		end
		tags.set_tag("Infos", {inventoryItem=self.inventoryItem, contents=list, cards=self.cards, stasis=self.stasis, filter=self.filter})
		tags.custom_description = {"", tags.prototype.localised_description, {"item-description.DeepStorageC", self.inventoryItem or self.filter or "-", self.inventoryCount or 0}}
	end
end

-- Update --
function DSR:update()
	-- Set the lastUpdate variable --
	self.lastUpdate = game.tick
	SB.updateFlow(self)
	
	-- Check the Validity --
	if valid(self) == false then
		self:remove()
		return
	end

	self:migrate()
	self:updateStasis()

	-- Display the Item Icon --
	if self.inventoryItem == nil and self.filter == nil then return true end
	local sprite = "item/" .. (self.inventoryItem or self.filter)
	rendering.draw_sprite{sprite=sprite, target=self.ent, surface=self.ent.surface, time_to_live=self.updateTick + 1, target_offset={0,-0.35}, render_layer=131}
end

-- Value of a map setting --
local function setting(name, default)
	local entry = settings.global[name]
	return entry ~= nil and entry.value or default
end

-- How many times slower Items spoil with a Stasis Card (1 = the card is switched off) --
function DSR.stasisFactor() return math.max(1, setting("MF-stasis-factor", 10)) end

-- Quatron per second, like every other cost cheaper with a higher purity --
function DSR:stasisCost()
	local cube = self.MF.internalQuatronObj
	return setting("MF-stasis-quatron", 5) / math.max(1, cube ~= nil and EI.energyLevel(cube) or 1) ^ _mfNetworkConfig.quatronCostPower
end

-- Slow the spoiling down for the time since the last update. Only paid while something can spoil --
-- self.stasisState: "on", "idle" (nothing to preserve), "off" (map setting) or "quatron" (none left) --
function DSR:updateStasis()
	local elapsed = math.min(game.tick - (self.stasisTick or game.tick), 600)
	self.stasisTick = game.tick
	if self.stasis ~= true then self.stasisState = nil return end
	local factor = DSR.stasisFactor()
	if factor <= 1 then self.stasisState = "off" return end
	if self.inventoryItem == nil or self.inventoryCount <= 0 or IS.spoilTicks(self.inventoryItem) <= 0 then self.stasisState = "idle" return end
	local cube, cost = self.MF.internalQuatronObj, self:stasisCost() * elapsed / 60
	if cost > 0 then
		if cube == nil or cube.ent == nil or cube.ent.valid == false or EI.energy(cube) < cost then self.stasisState = "quatron" return end
		EI.removeEnergy(cube, cost)
	end
	self.stasisState = "on"
	for quality, entry in pairs(self.contents) do IS.entryExtend(entry, self.inventoryItem, quality, elapsed * (1 - 1 / factor)) end
end

-- (Window: scripts/objects/storage-gui.lua) --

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
	self.contents[quality] = IS.entryAdd(self.contents[quality], name, quality, inserted, spoilPercent)
	if self.inventoryItem == nil then
		self.inventoryItem = name
		self:markIndexDirty()
	end
	self.inventoryCount = self.inventoryCount + inserted
	self.movedIn = (self.movedIn or 0) + inserted
	return inserted
end

-- Expiry of the Items that would be taken first --
function DSR:edge(name, quality, fresh)
	if self.inventoryItem ~= name then return nil end
	self:migrate()
	return IS.entryEdge(self.contents[IS.quality(quality)], name, IS.quality(quality), fresh)
end

-- Items spoiled at most by this share --
function DSR:freshItem(name, quality, share)
	if self.inventoryItem ~= name then return 0 end
	self:migrate()
	return IS.entryFresh(self.contents[IS.quality(quality)], name, IS.quality(quality), share)
end

-- Remove Items (oldest first, or fresh = true: freshest first), return the amount removed and its spoil percent --
function DSR:getItem(name, count, quality, fresh)
	if self.inventoryItem == nil or self.inventoryItem ~= name then return 0, 0 end
	self:migrate()
	quality = IS.quality(quality)
	local entry = self.contents[quality]
	if entry == nil or entry.count <= 0 then return 0, 0 end
	local removed, spoilPercent = IS.entryTake(entry, name, quality, count, fresh)
	self.movedOut = (self.movedOut or 0) + removed
	self:recount()
	return removed, spoilPercent
end

-- Take every fully spoiled age group out and return what it turned into: list of {name, quality, count} --
-- The spoil result usually doesn't match this storage's filter, so the Data Network re-adds it --
function DSR:takeSpoiled()
	if self.inventoryItem == nil then return nil end
	self:migrate()
	local result = IS.spoilResult(self.inventoryItem)
	local list = nil
	for quality, entry in pairs(self.contents) do
		local count = IS.entrySpoiled(entry, self.inventoryItem, quality)
		if count > 0 and result ~= nil then
			list = list or {}
			table.insert(list, {name=result, quality=quality, count=count})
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
			self.contents[IS.defaultQuality] = IS.entryAdd(self.contents[IS.defaultQuality], self.inventoryItem, IS.defaultQuality, entry.count, 0)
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
	-- Insert / take out the Stasis Card --
	if event.element.name == "D.S.R.CardStasis" then
		local deepStorage = storage.deepStorageTable[event.element.tags.ID]
		local player = getPlayer(event.player_index)
		local inv = player ~= nil and player.get_main_inventory() or nil
		if deepStorage == nil or inv == nil or prototypes.item["MFStasisCard"] == nil then return end
		if deepStorage.stasis then
			if inv.insert({name="MFStasisCard", count=1}) > 0 then deepStorage.stasis = nil end
		elseif inv.remove({name="MFStasisCard", count=1}) > 0 then
			deepStorage.stasis = true
		else
			player.print({"gui-description.DSRNoStasisCard"})
		end
		deepStorage:updateStasis()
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