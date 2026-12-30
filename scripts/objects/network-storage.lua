-- NETWORK STORAGE OBJECT --
-- Simple 1x1 storage for the cable network (early game, design document §7.2): a few Item
-- types, a fixed total amount, local to the cable network it is connected to. It takes one
-- channel like a device. Devices use it before the pool (local first, then pool).

local config = _mfNetworkConfig

-- Create the Network Storage base object --
NS = {
	ent = nil,
	player = "",
	MF = nil,
	entID = 0,
	updateTick = 120,
	lastUpdate = 0,
	usedCapacity = 0,
	items = nil -- [name][quality] = entry, see scripts/network/item-store.lua
}

-- Constructor --
function NS:new(object)
	if object == nil then return end
	local t = {}
	local mt = {}
	setmetatable(t, mt)
	mt.__index = NS
	t.ent = object
	if object.last_user == nil then return end
	t.player = object.last_user.name
	t.MF = getMF(t.player)
	t.entID = object.unit_number
	t.items = {}
	UpSys.addObj(t)
	return t
end

-- Reconstructor --
function NS:rebuild(object)
	if object == nil then return end
	local mt = {}
	mt.__index = NS
	setmetatable(object, mt)
end

-- Destructor --
function NS:remove()
	UpSys.removeObj(self)
end

-- Is valid --
function NS:valid()
	if self.ent ~= nil and self.ent.valid then return true end
	return false
end

-- Update --
function NS:update()
	self.lastUpdate = game.tick
	if valid(self) == false then
		self:remove()
		return
	end
	self:updateSpoilage()
end

-- Return the number of different entries (name + quality) --
function NS:typesCount()
	local count = 0
	for _, qualities in pairs(self.items) do
		count = count + table_size(qualities)
	end
	return count
end

-- Return the number of stored Items --
function NS:hasItem(item, quality)
	local qualities = self.items[item]
	if qualities == nil then return 0 end
	local entry = qualities[IS.quality(quality)]
	return entry and entry.count or 0
end

-- Return a list of all entries: {name=, quality=, count=} --
function NS:contents()
	local list = {}
	for name, qualities in pairs(self.items) do
		for quality, entry in pairs(qualities) do
			table.insert(list, {name=name, quality=quality, count=entry.count})
		end
	end
	return list
end

-- Return true if the Item can be stored (free space and a free type slot, or already stored) --
function NS:canAccept(item, quality)
	if self.usedCapacity >= config.storageCapacity then return false end
	if self:hasItem(item, quality) > 0 then return true end
	return self:typesCount() < config.storageTypes
end

-- Add Items, return the amount added --
function NS:addItem(item, amount, quality, spoilPercent)
	if amount <= 0 or self:canAccept(item, quality) == false then return 0 end
	quality = IS.quality(quality)
	local added = math.min(amount, config.storageCapacity - self.usedCapacity)
	if added <= 0 then return 0 end
	self.items[item] = self.items[item] or {}
	self.items[item][quality] = IS.entryAdd(self.items[item][quality], item, quality, added, spoilPercent)
	self.usedCapacity = self.usedCapacity + added
	return added
end

-- Items spoiled at most by this share --
function NS:freshItem(item, quality, share)
	quality = IS.quality(quality)
	local qualities = self.items[item]
	return IS.entryFresh(qualities and qualities[quality], item, quality, share)
end

-- Remove Items (oldest first, or fresh = true: freshest first), return the amount removed and its spoil percent --
function NS:getItem(item, amount, quality, fresh)
	quality = IS.quality(quality)
	local qualities = self.items[item]
	local entry = qualities and qualities[quality]
	if entry == nil or amount <= 0 then return 0, 0 end
	local removed, spoilPercent = IS.entryTake(entry, item, quality, amount, fresh)
	if entry.count <= 0 then
		qualities[quality] = nil
		if next(qualities) == nil then self.items[item] = nil end
	end
	self.usedCapacity = self.usedCapacity - removed
	return removed, spoilPercent
end

-- Turn fully spoiled Items into their spoil result --
function NS:updateSpoilage()
	local spoiled = {}
	for name, qualities in pairs(self.items) do
		for quality, entry in pairs(qualities) do
			local count = IS.entrySpoiled(entry, name, quality)
			if count > 0 then table.insert(spoiled, {name=name, quality=quality, count=count}) end
			if entry.count <= 0 then qualities[quality] = nil end
		end
	end
	for _, s in pairs(spoiled) do
		if self.items[s.name] ~= nil and next(self.items[s.name]) == nil then self.items[s.name] = nil end
		self.usedCapacity = self.usedCapacity - s.count
		local result = IS.spoilResult(s.name)
		if result ~= nil then
			-- The spoil result may need a new type slot: whatever doesn't fit is lost, like
			-- spoil overflowing a full chest --
			self:addItem(result, s.count, s.quality, 0)
		end
	end
end

-- Item Tags to Content (the content survives mining) --
function NS:itemTagsToContent(tags)
	self.items = {}
	self.usedCapacity = 0
	for _, entry in pairs(tags.items or {}) do
		if prototypes.item[entry.name] ~= nil and prototypes.quality[entry.quality or "normal"] ~= nil then
			self:addItem(entry.name, entry.count, entry.quality, entry.spoilPercent)
		end
	end
end

-- Content to Item Tags --
function NS:contentToItemTags(tags)
	local list = {}
	for name, qualities in pairs(self.items) do
		for quality, entry in pairs(qualities) do
			for _, group in ipairs(IS.entryList(entry, name, quality)) do
				table.insert(list, {name=name, quality=quality, count=group.count, spoilPercent=group.spoilPercent})
			end
		end
	end
	if #list == 0 then return end
	tags.set_tag("Infos", {items=list})
	tags.custom_description = {"", tags.prototype.localised_description, {"item-description.MFNetworkStorageC", self.usedCapacity}}
end

-- Remove Items whose prototype doesn't exist anymore --
function NS:validate()
	for name, qualities in pairs(self.items or {}) do
		if prototypes.item[name] == nil then
			self.items[name] = nil
		end
	end
	self.usedCapacity = 0
	for _, entry in pairs(self:contents()) do
		self.usedCapacity = self.usedCapacity + entry.count
	end
end

-- Tooltip Infos --
function NS:getTooltipInfos(GUITable, mainFrame, justCreated)

	if justCreated == true then

		-- Set the GUI Title --
		GUITable.vars.GUITitle.caption = {"", Util.getLocEntityName(self.ent.name)}

		-- Create the Information Frame --
		local infoFrame = GAPI.addFrame(GUITable, "InformationFrame", mainFrame, "vertical", true)
		infoFrame.style = "MFFrame1"
		infoFrame.style.vertically_stretchable = true
		infoFrame.style.minimal_width = 250
		infoFrame.style.left_margin = 3
		infoFrame.style.left_padding = 3
		infoFrame.style.right_padding = 3

		-- Create the Title --
		GAPI.addSubtitle(GUITable, "", infoFrame, {"gui-description.Inventory"})

		-- Create the Content Table --
		GAPI.addTable(GUITable, "NSContentTable", infoFrame, 1, true)

	end

	local contentTable = GUITable.vars.NSContentTable
	contentTable.clear()

	-- Network status --
	if CN.legacy() == false then
		local state = CN.data().devState[self.entID]
		GAPI.addLabel(GUITable, "", contentTable, CN.deviceText(self.entID), (state ~= nil and state.online) and _mfGreen or _mfRed)
	end

	-- Capacity --
	GAPI.addLabel(GUITable, "", contentTable, {"gui-description.MFNetStorageCapacity", Util.toRNumber(self.usedCapacity), Util.toRNumber(config.storageCapacity), self:typesCount(), config.storageTypes}, _mfOrange)

	-- Content --
	for _, entry in pairs(self:contents()) do
		GAPI.addLabel(GUITable, "", contentTable, {"", IS.richText(entry.name, entry.quality), " ", Util.getLocItemName(entry.name), ": ", Util.toRNumber(entry.count)}, _mfOrange)
	end

end
