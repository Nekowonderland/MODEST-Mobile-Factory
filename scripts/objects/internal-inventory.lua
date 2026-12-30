-- INVENTORY OBJECT --

-- Create the Inventory base object --
INV = {
	name = "",
	MF = nil,
	dataNetwork = nil,
	networkController = nil,
	usedCapacity = 0,
	maxCapacity = _mfBaseMaxItems,
	items = nil -- [name][quality] = {count=n, expiry=tick or nil}, see scripts/network/item-store.lua
}

-- Constructor --
function INV:new(name)
	if name == nil then return end
	local t = {}
	local mt = {}
	setmetatable(t, mt)
	mt.__index = INV
	t.name = name
	t.items = {}
	return t
end

-- Reconstructor --
function INV:rebuild(object)
	if object == nil then return end
	local mt = {}
	mt.__index = INV
	setmetatable(object, mt)
end

-- Is valid --
function INV:valid()
	return true
end

-- Convert the old flat [name] = count table (before quality/spoil support) --
-- Called lazily from every accessor instead of from rebuild(): on_load must not write to storage --
function INV:migrate()
	if self.items == nil then self.items = {} end
	if self.inventory == nil then return end
	for name, count in pairs(self.inventory) do
		if count > 0 then
			self.items[name] = self.items[name] or {}
			local entry = self.items[name][IS.defaultQuality]
			if entry == nil then
				self.items[name][IS.defaultQuality] = {count=count}
			else
				entry.count = entry.count + count
			end
		end
	end
	self.inventory = nil
end

-- Rescan Inventory --
function INV:rescan()
	self:migrate()
	-- Get the max Capacity --
	self.maxCapacity = _mfBaseMaxItems + (_mfDataStorageCapacity*self.dataNetwork:dataStoragesCount())
	-- Get the used Capacity --
	self.usedCapacity = 0
	for _, qualities in pairs(self.items) do
		for _, entry in pairs(qualities) do
			self.usedCapacity = self.usedCapacity + entry.count
		end
	end
end

-- Return remaining capacity --
function INV:remCap()
	return self.maxCapacity - self.usedCapacity
end

-- Return the number of requested Item --
function INV:hasItem(item, quality)
	self:migrate()
	local qualities = self.items[item]
	if qualities == nil then return 0 end
	local entry = qualities[IS.quality(quality)]
	return entry and entry.count or 0
end

-- Return a flat list of all stored entries: {name=, quality=, count=} --
function INV:contents()
	self:migrate()
	local list = {}
	for name, qualities in pairs(self.items) do
		for quality, entry in pairs(qualities) do
			if entry.count > 0 then
				table.insert(list, {name=name, quality=quality, count=entry.count})
			end
		end
	end
	return list
end

-- Return if the Item can be accepted --
function INV:canAccept(number)
	if number ~= nil then
		if self:remCap() >= number then return true end
	end
	if self:remCap() > 0 then return true end
	return false
end

-- Request to add an Item and return the amount added --
function INV:addItem(item, amount, quality, spoilPercent)
	self:migrate()

	-- Check if the Item can be accepted --
	if self:canAccept() == false then return 0 end

	-- Calcule the amount of items that can be inserted --
	local capableAmount = math.min(amount, self:remCap())

	-- Check if the amount is > 0 --
	if capableAmount > 0 then
		quality = IS.quality(quality)
		self.items[item] = self.items[item] or {}
		self.items[item][quality] = IS.entryAdd(self.items[item][quality], item, quality, capableAmount, spoilPercent)
		-- Set the new Capacity --
		self.usedCapacity = self.usedCapacity + capableAmount
	end

	-- Return the amount inserted --
	return capableAmount

end

-- Expiry of the Items that would be taken first --
function INV:edge(item, quality, fresh)
	local qualities = self.items[item]
	return IS.entryEdge(qualities and qualities[IS.quality(quality)], item, IS.quality(quality), fresh)
end

-- Items spoiled at most by this share --
function INV:freshItem(item, quality, share)
	quality = IS.quality(quality)
	local qualities = self.items[item]
	return IS.entryFresh(qualities and qualities[quality], item, quality, share)
end

-- Request to remove an Item (oldest first, or fresh = true: freshest first) and return the amount removed and its spoil percent --
function INV:getItem(item, amount, quality, fresh)
	self:migrate()
	quality = IS.quality(quality)

	-- Check if the Item is inside the Inventory --
	local qualities = self.items[item]
	local entry = qualities and qualities[quality]
	if entry == nil then return 0, 0 end

	-- Calcule the amount removed --
	local itemAmount, spoilPercent = IS.entryTake(entry, item, quality, amount, fresh)

	-- Remove the Item if it doesn't exist anymore inside the Inventory --
	if entry.count <= 0 then
		qualities[quality] = nil
		if next(qualities) == nil then self.items[item] = nil end
	end

	-- Set the new Capacity --
	self.usedCapacity = self.usedCapacity - itemAmount

	-- Return the amount removed --
	return itemAmount, spoilPercent

end

-- Turn every fully spoiled age group into its spoil result (1:1, so the capacity stays the same) --
function INV:updateSpoilage()
	self:migrate()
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
			self:addItem(result, s.count, s.quality, 0)
		end
	end
end

-- Remove all Items whose prototype doesn't exist anymore --
function INV:validate()
	self:migrate()
	for name, qualities in pairs(self.items) do
		if prototypes.item[name] == nil then
			self.items[name] = nil
		else
			for quality, _ in pairs(qualities) do
				if prototypes.quality[quality] == nil then
					qualities[quality] = nil
				end
			end
			if next(qualities) == nil then self.items[name] = nil end
		end
	end
end

-- Get the Tooltip --
function INV:getTooltipInfos(GUIObj, gui)
	-- Create the Title --
	local frame = GUIObj:addTitledFrame("", gui, "vertical", {"gui-description.Inventory"}, _mfOrange)

	-- Create the total Items Label --
	GUIObj:addDualLabel(frame, {"", {"gui-description.INVTotalItems"}, ":"}, Util.toRNumber(self.usedCapacity) .. "/" .. Util.toRNumber(self.maxCapacity), _mfOrange, _mfGreen, nil, nil, self.usedCapacity .. "/" .. self.maxCapacity)

	-- Create the Number of Data Storage Label --
	GUIObj:addDualLabel(frame, {"", {"gui-description.INVTotalDataStorages"}, ":"}, self.dataNetwork:dataStoragesCount(), _mfOrange, _mfGreen)

	-- Create the Item List Flow --
	local listFlow = GUIObj:addFlow("", frame, "vertical")

	-- Create the Items Table --
	local table = GUIObj:addTable("", frame, 5)

	-- Look for all Items --
	for _, entry in pairs(self:contents()) do
		-- Create the Button --
		Util.itemToFrame(entry.name, entry.count, GUIObj, table)
	end

end

-- Return the Inventory Frame --
function INV:getFrame(guiElement)

	-- Create the Inventory List Flow --
	local invList = guiElement.add{type="flow", direction="vertical"}
	-- Create the list --
	for _, entry in pairs(self:contents()) do
		Util.itemToFrame(entry.name, entry.count, invList)
	end

end
