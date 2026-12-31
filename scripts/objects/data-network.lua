-- DATA NETWORK OBJECT --

-- Create the Data Network base object --
DN = {
	ID = 0,
	MF = nil,
	invObj = nil,
	networkController = nil,
	dataStorageTable = nil,
	DTKTable = nil,
	DSRTable = nil,
	networkAccessPointTable = nil,
	DSRIndex = nil, -- [itemName] = {[unit_number] = DSR}, Deep Storages filtering/holding that Item
	DSRIndexDirty = true,
	playerIndex = 0,
	updateTick = 220,
	lastUpdate = 0
}

-- Constructor --
function DN:new(MF)
	local t = {}
	local mt = {}
	setmetatable(t, mt)
	mt.__index = DN
	t.dataStorageTable = {}
	t.DTKTable = {}
	t.DSRTable = {}
	t.networkAccessPointTable = {}
	t.playerIndex = MF.playerIndex
	t.ID = getDataNetworkID()
	UpSys.addObj(t)
	return t
end

-- Reconstructor --
function DN:rebuild(object)
	if object == nil then return end
	local mt = {}
	mt.__index = DN
	setmetatable(object, mt)
end

-- Destructor --
function DN:remove()
end

-- Is valid --
function DN:valid()
	return true
end

-- Update --
function DN:update()
	-- Set the lastUpdate variable --
	self.lastUpdate = game.tick

	-- Check if all Data Storages are valid --
	for k, ds in pairs(self.dataStorageTable) do
		if valid(ds) == false then
			self.dataStorageTable[k] = nil
		end
	end

	-- Check if all Network Access Points are valid --
	for k, nap in pairs(self.networkAccessPointTable) do
		if valid(nap) == false then
			self.networkAccessPointTable[k] = nil
		end
	end

	-- Rebuild the Deep Storage Index from time to time, in case something was missed --
	self.DSRIndexDirty = true

	-- Let spoilable Items spoil --
	self:updateSpoilage()

end

-- Return all Deep Storages that filter or hold the given Item (rebuilt lazily) --
function DN:getDSRs(item)
	if self.DSRIndexDirty ~= false or self.DSRIndex == nil then
		self.DSRIndex = {}
		for unit, dsr in pairs(self.DSRTable) do
			for _, name in pairs({dsr.filter, dsr.inventoryItem}) do
				self.DSRIndex[name] = self.DSRIndex[name] or {}
				self.DSRIndex[name][unit] = dsr
			end
		end
		self.DSRIndexDirty = false
	end
	return self.DSRIndex[item] or {}
end

-- Turn fully spoiled Items into their spoil result --
function DN:updateSpoilage()
	if self.invObj ~= nil then
		self.invObj:updateSpoilage()
	end
	for _, dsr in pairs(self.DSRTable) do
		local spoiledList = dsr:takeSpoiled()
		if spoiledList ~= nil then
			self.DSRIndexDirty = true
			for _, spoiled in pairs(spoiledList) do
				self:addItems(spoiled.name, spoiled.count, spoiled.quality, 0)
			end
		end
	end
end

-- Drop-downs of a device: Data Network (Access Points, old wireless mode) or channel priority --
function DN.addNetworkSelectors(GUITable, parent, obj)
	-- Add the Select Data Network Dropdown --
	local networks = {}
	local selected = 1
	local total = 0
	for _, MF in pairs(storage.MFTable) do
		if canUse(GUITable.MFPlayer, MF) then
			table.insert(networks, MF.player)
			total = total + 1
			if obj.dataNetwork.ID == MF.dataNetwork.ID then selected = total end
		end
	end

	-- Create the Select Network Drop Down --
	-- (cable mode: the network of a device is decided by its cable and Access Point) --
	if table_size(networks) > 0 and (CN.legacy() or CN.nodeKind(obj.ent.name) == "ap") then
		GAPI.addLabel(GUITable, "", parent, {"", {"gui-description.DNSelectDataNetwork"}, ":"}, nil, {"gui-description.DNSelectDataNetworkLabelTT"}, false, nil, _mfLabelType.yellowTitle)
		GAPI.addDropDown(GUITable, "D.N.Select", parent, networks, selected, true, "", {ID=obj.ent.unit_number})
	end

	-- Create the Channel Priority Drop Down (cable mode, devices only) --
	if CN.legacy() == false and CN.nodeKind(obj.ent.name) ~= nil and CN.nodeKind(obj.ent.name) ~= "ap" then
		GAPI.addLabel(GUITable, "", parent, {"", {"gui-description.MFNetPriority"}, ":"}, nil, {"gui-description.MFNetPriorityTT"}, false, nil, _mfLabelType.yellowTitle)
		local priority = CN.data().priority[obj.ent.unit_number] or CN.priority.normal
		GAPI.addDropDown(GUITable, "D.N.Priority", parent, {{"gui-description.MFNetPriorityLow"}, {"gui-description.MFNetPriorityNormal"}, {"gui-description.MFNetPriorityHigh"}}, priority, false, "", {ID=obj.ent.unit_number})
	end
end

-- Create a Data Network Frame --
function DN.addDataNetworkFrame(GUITable, mainFrame, obj, justCreated)

	if justCreated == true then

		-- Clear the Main Frame --
		mainFrame.clear()

		-- Create the Frame --
		local frame = GAPI.addFrame(GUITable, "", mainFrame, "vertical")
		frame.style = "MFFrame1"
		frame.style.vertically_stretchable = true
		frame.style.left_padding = 3
		frame.style.right_padding = 3
		frame.style.minimal_width = 250

		-- Add the Title --
		GAPI.addSubtitle(GUITable, "", frame, {"gui-description.DNTitle"})

		DN.addNetworkSelectors(GUITable, frame, obj)

		-- Create the Information Flow --
		GAPI.addTable(GUITable, "DNInfoTable", frame, 1, true)

	end

	-- Get the Information Table --
	local infoTable = GUITable.vars.DNInfoTable

	-- Clear the Table --
	infoTable.clear()

	-- Add the cable network status of a device --
	if CN.legacy() == false and CN.nodeKind(obj.ent.name) ~= nil and CN.nodeKind(obj.ent.name) ~= "ap" then
		local state = CN.state(obj)
		local color = (state ~= nil and state.online == true) and _mfGreen or _mfRed
		GAPI.addLabel(GUITable, "", infoTable, CN.deviceText(obj.ent.unit_number), color)
		if valid(obj.networkAccessPoint) == true and CN.isCoupled(obj.networkAccessPoint) == false then
			GAPI.addLabel(GUITable, "", infoTable, {"gui-description.MFNetLocalOnly"}, _mfYellow, {"gui-description.MFNetNotCoupledTT"})
		end
	end

	-- Add the Connected Statue --
	if valid(obj.networkAccessPoint) == false then
		GAPI.addLabel(GUITable, "", infoTable, {"gui-description.NotLinked"}, _mfRed)
	else
		obj.dataNetwork:getTooltipInfos(obj, infoTable, obj)
    end

end

-- Get the Tooltip --
function DN:getTooltipInfos(GUITable, infoTable, obj)

	-- Create the Network Access Point Label --
	GAPI.addLabel(GUITable, "", infoTable, {"", {"gui-description.NetworkAccessPoint"}, ": "}, nil, nil, false, nil, _mfLabelType.yellowTitle)

	-- Create the Connected to Label --
	GAPI.addLabel(GUITable, "", infoTable, {"gui-description.DNConnectedTo", obj.dataNetwork.MF.name}, _mfOrange, {"gui-description.DNConnectedToDNTT"})

	-- Create the Total Quatron Label --
	GAPI.addLabel(GUITable, "", infoTable, {"gui-description.DNTotalQuatron", Util.toRNumber(EI.energy(obj.networkAccessPoint))}, _mfOrange, {"gui-description.DNTotalQuatronTT"})

	-- Create the Quatron Putiry Label --
	GAPI.addLabel(GUITable, "", infoTable, {"gui-description.DNQuatronPutiry", string.format("%.3f", EI.energyLevel(obj.networkAccessPoint))}, _mfOrange, {"gui-description.DNQuatronPutiryTT"})

	-- Create the Consumption Label --
	GAPI.addLabel(GUITable, "", infoTable, {"gui-description.DNTotalConsumption", Util.toRNumber(obj.networkAccessPoint.totalConsumption)}, _mfOrange, {"gui-description.DNTotalConsumptionTT"})

	-- Create the own Consumtion Label --
	if CN.legacy() == false and _mfNetworkConfig.pocket.devices[obj.ent.name] ~= nil then
		-- Cable mode: pocket upkeep + transfers instead of a fixed consumption --
		GAPI.addLabel(GUITable, "", infoTable, {"gui-description.DNPocketConsumption"}, _mfOrange, {"gui-description.MFNetPocketCostTT"})
	elseif CN.legacy() == false and obj.apType ~= nil then
		-- Cable mode: an Access Point pays its base cost (channels and couplings: see Information) --
		GAPI.addLabel(GUITable, "", infoTable, {"gui-description.DNSelfConsumption", obj:apType().quatronBase}, _mfOrange, {"gui-description.DNSelfConsumptionTT"})
	else
		GAPI.addLabel(GUITable, "", infoTable, {"gui-description.DNSelfConsumption", obj.consumption}, _mfOrange, {"gui-description.DNSelfConsumptionTT"})
	end

	-- Create the Out Of Power Label --
	if EI.energy(obj.networkAccessPoint) <= 0 then
		GAPI.addLabel(GUITable, "", infoTable, {"gui-description.OutOfQuatron"}, _mfRed)
	end

end

-- Return the number of Data Storage --
function DN:dataStoragesCount()
	return table_size(self.dataStorageTable)
end

-- Return the capacity all Data Storages add to the Internal Inventory --
function DN:dataStoragesCapacity()
	local capacity = 0
	for _, ds in pairs(self.dataStorageTable) do capacity = capacity + ds:capacity() end
	return capacity
end

-- Return the closer Network Access Point --
function DN:getCloserNAP(obj)
	-- Check the Object --
	if valid(obj) == false or obj.ent == nil or obj.ent.valid == false then return end
	-- Find the closer Network Access Point --
	local closerNAP = nil
	local closerNAPDistance = nil
	for _, nap in pairs(storage.networkAccessPointTable) do
		-- Check the Network Access Point --
		-- Mini Access Points only exist for the cable network, they have no wireless range --
		if nap.ent ~= nil and nap.ent.valid == true and nap.isMini ~= true and nap.isHub ~= true and obj.ent.surface == nap.ent.surface then
			-- Check the distance --
			local distance = Util.distanceByTiles(obj.ent.position, nap.ent.position)
			if closerNAP == nil or closerNAPDistance == nil or distance < closerNAPDistance then
				-- Check if this is the requested Data Network --
				if nap.dataNetwork == obj.dataNetwork then
					closerNAP = nap
					closerNAPDistance = distance
				end
			end
		end
	end
	-- Check the Network Access Point distance --
	if closerNAP ~= nil and closerNAPDistance ~= nil and closerNAPDistance <= _mfNAPAreaSize then
		return closerNAP
	end
end

-- Bandwidth interface shared with the cable network view (CN.view) --
-- The Data Network itself is never bandwidth limited: used directly in legacy wireless mode --
function DN:itemBudget() return math.huge end
function DN:fluidBudget() return math.huge end
function DN:spendItems(count) end
function DN:spendFluid(amount) end

-- Put Items back that were taken but couldn't be used (never bandwidth limited) --
function DN:returnItems(item, amount, quality, spoilPercent)
	return self:addItems(item, amount, quality, spoilPercent)
end

-- Return how many Items the Data Network has --
function DN:hasItem(item, quality)
	local amount = 0
	-- Check the Deep Storages --
	for _, deepStorage in pairs(self:getDSRs(item)) do
		amount = amount + deepStorage:hasItem(item, quality)
	end
	-- Check the Amount --
	amount = amount + self.invObj:hasItem(item, quality)
	-- Return the Amount --
	return amount
end

-- Return the Fluid amount the Data Network has --
function DN:hasFluid(fluid)
	local amount = 0
	-- Check the Deep Tank --
	for _, deepTank in pairs(self.DTKTable) do
		amount = amount + deepTank:hasFluid(fluid)
	end
	-- Return the Amount --
	return amount
end

-- Get Items from the Data Network --
-- Return the amount removed and the (count-weighted) spoil percent of the removed Items --
-- Items that spoil: the oldest (or with fresh = true the freshest) of all storages first --
function DN:getItem(item, amount, quality, fresh)
	if IS.spoilTicks(item, quality) > 0 then return self:getSpoilingItem(item, amount, quality, fresh) end
	-- Set the Amount of Item to retrieve left --
	local amountLeft = amount
	local spoilSum = 0
	-- Check the Deep Storages --
	for _, deepStorage in pairs(self:getDSRs(item)) do
		local amountGot, spoil = deepStorage:getItem(item, amountLeft, quality)
		if amountGot > 0 then
			amountLeft = amountLeft - amountGot
			spoilSum = spoilSum + amountGot * (spoil or 0)
			self.DSRIndexDirty = self.DSRIndexDirty or deepStorage.inventoryItem == nil
		end
		if amountLeft <= 0 then break end
	end
	-- Check the Data Center --
	if amountLeft > 0 then
		local amountGot, spoil = self.invObj:getItem(item, amountLeft, quality)
		amountLeft = amountLeft - amountGot
		spoilSum = spoilSum + amountGot * (spoil or 0)
	end
	-- Return the amount removed --
	local removed = amount - amountLeft
	return removed, removed > 0 and spoilSum / removed or 0
end

function DN:getSpoilingItem(item, amount, quality, fresh)
	local sources = {}
	local function add(store)
		local edge = store:edge(item, quality, fresh)
		if edge ~= nil then table.insert(sources, {store=store, edge=edge, index=#sources}) end
	end
	for _, deepStorage in pairs(self:getDSRs(item)) do add(deepStorage) end
	add(self.invObj)
	table.sort(sources, function(x, y)
		if x.edge == y.edge then return x.index < y.index end
		if fresh then return x.edge > y.edge end
		return x.edge < y.edge
	end)
	local removed, spoilSum = 0, 0
	for _, source in ipairs(sources) do
		if removed >= amount then break end
		local got, spoil = source.store:getItem(item, amount - removed, quality, fresh)
		removed = removed + got
		spoilSum = spoilSum + got * spoil
		if source.store ~= self.invObj and source.store.inventoryItem == nil then self.DSRIndexDirty = true end
	end
	return removed, removed > 0 and spoilSum / removed or 0
end

-- Items spoiled at most by this share --
function DN:freshItem(item, quality, share)
	local amount = self.invObj:freshItem(item, quality, share)
	for _, deepStorage in pairs(self:getDSRs(item)) do amount = amount + deepStorage:freshItem(item, quality, share) end
	return amount
end

-- Reserve for breeding (bacteria, eggs): this many Items are only for machines that make the same --
-- Item again. Set in the window of the Data Assembler, valid for the whole network --
function DN:reserve(item)
	return self.reserves ~= nil and self.reserves[item] or 0
end

function DN:setReserve(item, amount)
	self.reserves = self.reserves or {}
	self.reserves[item] = amount ~= nil and amount > 0 and math.floor(amount) or nil
end

-- Get Fluid form the Data Network --
function DN:getFluid(fluid, amount)
	-- Set the Amount of Item to retrieve left --
	local amountLeft = amount
	-- Check the Deep Tanks --
	for _, deepTank in pairs(self.DTKTable) do
		local amountGot = deepTank:getFluid({name=fluid, amount=amountLeft})
		amountLeft = amountLeft - amountGot
		if amountLeft <= 0 then return amount end
	end
	-- Return the amount removed --
	return amount - amountLeft
end

-- Check if the Data Network can accept a Item --
function DN:canAcceptItem(item, amount, quality)
	-- Check the Deep Storages --
	for _, deepStorage in pairs(self:getDSRs(item)) do
		-- canAccept rejects outright if the full amount doesn't fit - check against
		-- availableSpace instead so a storage that's merely low on room (not full) still
		-- counts as acceptable; addItems() itself already caps to what actually fits.
		local availableSpace = deepStorage:availableSpace()
		if availableSpace > 0 and deepStorage:canAccept(item, math.min(amount, availableSpace), quality) then
			return true
		end
	end
	-- Check the Data Center --
	if self.invObj:canAccept(amount) then return true end
	return false
end

-- Check if the Data Network can accept a Fluid --
function DN:canAcceptFluid(fluid, amount)
	-- Check the Deep Tanks --
	for _, deepTank in pairs(self.DTKTable) do
		-- Same reasoning as canAcceptItem: don't reject just because the full batch
		-- doesn't fit, only because there's no room at all.
		local availableSpace = deepTank:availableSpace()
		local accepted = availableSpace > 0 and deepTank:canAccept({name=fluid, amount=math.min(amount, availableSpace)})
		if accepted then
			return true
		end
	end
	return false
end

-- Send Items to the Data Network --
function DN:addItems(item, amount, quality, spoilPercent)
	-- Set the Amount of Item to send left --
	local amountLeft = amount
	-- Try to send the Items to a Deep Storage --
	for _, deepStorage in pairs(self:getDSRs(item)) do
		local availableSpace = deepStorage:availableSpace()
		if availableSpace > 0 and deepStorage:canAccept(item, availableSpace, quality) then
			local inserted = deepStorage:addItem(item, math.min(availableSpace, amountLeft), quality, spoilPercent)
			amountLeft = amountLeft - inserted
			if amountLeft <= 0 then break end
		end
	end
	-- Check the Data Center --
	if amountLeft > 0 then
		amountLeft = amountLeft - self.invObj:addItem(item, amountLeft, quality, spoilPercent)
	end
	-- Return the amount added --
	return amount - amountLeft
end

-- Send Fluid to the Data Network --
function DN:addFluid(fluid, amount, temperature)
	-- Set the Amount of Item to retrieve left --
	local amountLeft = amount
	-- Check the Deep Tanks --
	for _, deepTank in pairs(self.DTKTable) do
		-- Clamp to availableSpace before handing off - DTK:addFluid()'s own canAccept()
		-- check is all-or-nothing on the amount it's given, so an unclamped full batch
		-- would get rejected outright even when the tank has some (but not enough) room.
		local availableSpace = deepTank:availableSpace()
		if availableSpace > 0 then
			local amountSend = deepTank:addFluid({name=fluid, amount=math.min(amountLeft, availableSpace), temperature=temperature})
			amountLeft = amountLeft - amountSend
			if amountLeft <= 0 then return amount end
		end
	end
	-- Return the amount added --
	return amount - amountLeft
end

-- Called if the Player interacted with the GUI --
function DN.interaction(event, MFPlayer)

	-- Select the Channel Priority --
	if string.match(event.element.name, "D.N.Priority") then
		local unit = event.element.tags.ID
		if unit == nil then return end
		local d = CN.data()
		d.priority[unit] = event.element.selected_index
		if d.nodes[unit] ~= nil then CN.markDirty(d.nodes[unit].s) end
		return
	end

	-- Select Network --
	if string.match(event.element.name, "D.N.Select") then
		-- Get the Object --
		local ID = event.element.tags.ID
		local obj = storage.entsTable[ID]
		if obj == nil then return end
		-- Get the Mobile Factory --
		local selectedMF = getMF(event.element.items[event.element.selected_index])
		if selectedMF == nil then return end
		-- Set the New Data Network --
		obj.dataNetwork = selectedMF.dataNetwork
		-- Update the Tooltip GUI --
		GUI.updateMFTooltipGUI(MFPlayer.GUI["MFTooltipGUI"], true)
		return
	end

end