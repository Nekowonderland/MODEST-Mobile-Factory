-- CAPSULE DEPOT --
-- Chest for filled Resource Catchers ("capsules"). They have content of their own, so the
-- Data Network can't count them like other items. The Extractors of the same Data Network fetch what
-- they need out of the depots (XTR:pullCapsules), no matter on which level they stand.
-- Everything else that gets inside is sent into the Data Network. Numbers: _mfNetworkConfig.depot.

local config = _mfNetworkConfig.depot
local emptyItems = _mfNetworkConfig.catcher.empty

CPD = {
	ent = nil,
	player = "",
	MF = nil,
	entID = 0,
	active = false,
	consumption = _mfMIQuatronDrainPerUpdate,
	updateTick = 60,
	lastUpdate = 0,
	dataNetwork = nil,
	networkAccessPoint = nil,
	list = nil,    -- content, see CPD:content
	foreign = nil, -- stacks that don't belong here and found no place in the Data Network
}

function CPD:new(object)
	if object == nil or object.last_user == nil then return end
	local t = setmetatable({}, {__index = CPD})
	t.ent = object
	t.player = object.last_user.name
	t.MF = getMF(t.player)
	t.entID = object.unit_number
	t.dataNetwork = t.MF.dataNetwork
	UpSys.addObj(t)
	return t
end

function CPD:rebuild(object)
	if object == nil then return end
	setmetatable(object, {__index = CPD})
end

function CPD:remove()
	UpSys.removeObj(self)
	if self.networkAccessPoint ~= nil and self.networkAccessPoint.objTable ~= nil then self.networkAccessPoint.objTable[self.entID] = nil end
end

function CPD:valid()
	return self.ent ~= nil and self.ent.valid
end

-- Depots without an object, see migrations/0.12.1-capsule-depot.lua --
function CPD.registerLost()
	local owner = nil
	for id, depot in pairs(storage.capsuleDepotTable or {}) do
		if valid(depot) == false then
			owner = depot.player
			depot:remove()
			storage.capsuleDepotTable[id] = nil
		end
	end
	for _, surface in pairs(game.surfaces) do
		for _, ent in pairs(surface.find_entities_filtered{name="MFCapsuleDepot"}) do
			if storage.capsuleDepotTable[ent.unit_number] == nil then
				local MF = getMFBySurface(surface)
				if ent.last_user == nil then ent.last_user = getPlayer(MF ~= nil and MF.player or owner) end
				if ent.last_user ~= nil then storage.capsuleDepotTable[ent.unit_number] = CPD:new(ent) end
			end
		end
	end
end

function CPD:update()
	self.lastUpdate = game.tick
	if valid(self) == false then
		self:remove()
		return
	end
	CN.updateAccessPoint(self, true)
	self.active = CN.isPowered(self.networkAccessPoint) == true
	self:sendForeign()
	self:content()
end

-- Items that are no capsules --
function CPD:sendForeign()
	self.foreign = 0
	local pool, net, budget = nil, nil, 0
	if self.active then pool, net, budget = SRT.pool(self) end
	local inv = self.ent.get_inventory(defines.inventory.chest)
	for i = 1, #inv do
		local stack = inv[i]
		if stack.valid_for_read and emptyItems[stack.name] == nil then
			local count = pool ~= nil and IS.isPlainStack(stack) and math.min(stack.count, budget) or 0
			if count > 0 then
				local quality, spoil = IS.stackInfos(stack)
				local added = pool:addItems(stack.name, count, quality, spoil)
				if added > 0 then
					if CN.legacy() == false then net:spendItems(added) end
					CN.addTransfer(self, added)
					budget = budget - added
					stack.count = stack.count - added
				end
			end
			if stack.valid_for_read then self.foreign = self.foreign + 1 end
		end
	end
end

-- Read the chest: {index, name, amount} per capsule. Water and empty data are listed as useless --
function CPD:content()
	local inv = self.ent.get_inventory(defines.inventory.chest)
	self.list, self.useless = {}, 0
	for i = 1, #inv do
		local stack = inv[i]
		if stack.valid_for_read and emptyItems[stack.name] ~= nil then
			local capsule = XTR.readStack(stack)
			if capsule ~= nil then
				table.insert(self.list, {index=i, name=capsule.name, amount=capsule.amount})
			else
				self.useless = self.useless + 1
			end
		end
	end
	return self.list
end

-------------------------------------------------- For the Extractors --------------------------------------------------

-- Depots that are connected to a Data Network now --
function CPD.depots(dataNetwork)
	local list = {}
	for _, depot in pairs(storage.capsuleDepotTable or {}) do
		if valid(depot) and depot.active and ANC.isFrozen(depot.ent.surface) ~= true then
			local pool = SRT.pool(depot)
			if pool ~= nil and pool == dataNetwork then table.insert(list, depot) end
		end
	end
	return list
end

-- Number and total amount of the capsules with a resource --
function CPD.stock(dataNetwork, name)
	local count, sum = 0, 0
	for _, depot in ipairs(CPD.depots(dataNetwork)) do
		for _, entry in ipairs(depot.list or {}) do
			if entry.name == name then count, sum = count + 1, sum + entry.amount end
		end
	end
	return count, sum
end

-- Take one capsule out: the fullest one (richest source) or the one that is nearly used up --
function CPD.take(dataNetwork, name, fullest)
	local best, from = nil, nil
	for _, depot in ipairs(CPD.depots(dataNetwork)) do
		local _, _, budget = SRT.pool(depot)
		if budget >= 1 then
			for _, entry in ipairs(depot.list or {}) do
				if entry.name == name and (best == nil or (fullest and entry.amount > best.amount) or (not fullest and entry.amount < best.amount)) then best, from = entry, depot end
			end
		end
	end
	if best == nil then return nil end
	-- The list is up to a second old --
	local stack = from.ent.get_inventory(defines.inventory.chest)[best.index]
	local capsule = XTR.readStack(stack)
	if capsule == nil or capsule.name ~= name then
		from:content()
		return nil
	end
	stack.clear()
	from:content()
	if CN.legacy() == false then CN.view(from):spendItems(1) end
	CN.addTransfer(from, 1)
	return capsule
end

-------------------------------------------------- Window --------------------------------------------------

local lines = 12

function CPD:createWindow(GUITable, mainFrame)
	mainFrame.clear()
	GUITable.vars.GUITitle.caption = {"entity-name.MFCapsuleDepot"}
	local root = GAPI.addFlow(GUITable, "", mainFrame, "vertical")
	SB.addSummary(GUITable, root, {"Depot", "Network", "Quatron"})
	local columns = GAPI.addFlow(GUITable, "", root, "horizontal")

	local left = GAPI.addFrame(GUITable, "", columns, "vertical")
	left.style = "MFFrame1"
	left.style.vertically_stretchable = true
	left.style.minimal_width = 300
	left.style.left_padding = 6
	left.style.right_padding = 6
	left.style.right_margin = 3
	GAPI.addSubtitle(GUITable, "", left, {"gui-description.CPDTitle"})
	-- One line per resource, fixed lines so the window doesn't jump --
	for i = 1, lines + 1 do
		local label = GAPI.addLabel(GUITable, "CPD.Line" .. i, left, "", _mfWhite, nil, true)
		label.visible = false
	end
	GAPI.addSimpleButton(GUITable, "CPD.OpenInv", left, {"gui-description.OpenInventory"}, "", false, {ID=self.entID}).style.top_margin = 6
	DN.addNetworkSelectors(GUITable, left, self)

	local right = GAPI.addFrame(GUITable, "", columns, "vertical")
	right.style = "MFFrame1"
	right.style.vertically_stretchable = true
	right.style.minimal_width = 440
	right.style.left_padding = 3
	right.style.right_padding = 3
	right.style.bottom_padding = 6
	SB.addBlock(GUITable, right, "Depot", {{"DepotSlots", true}})
	SB.addBlock(GUITable, right, "Network", {{"Uplink", true}})
	SB.addBlock(GUITable, right, "Quatron", {{"Charge", true}, {"Purity"}, {"OwnQuatron"}, {"APQuatron"}, {"Reserve"}})
end

function CPD:depotStatus(network, count)
	if network.level == "bad" then return {level="bad", reason=network.reason} end
	if CN.legacy() == false and network.coupled ~= true then return {level="bad", reason={"gui-description.MIFIOffline"}} end
	if (self.foreign or 0) > 0 then return {level="warn", reason={"gui-description.CPDForeign", self.foreign}} end
	if self.useless > 0 then return {level="warn", reason={"gui-description.CPDUseless", self.useless}} end
	if count == 0 then return {level="off", reason={"gui-description.CPDEmpty"}} end
	return {level="good", reason={"gui-description.CPDReady"}}
end

function CPD:getTooltipInfos(GUITable, mainFrame, justCreated)
	if justCreated == true then self:createWindow(GUITable, mainFrame) end
	local list = self:content()
	local network, quatron = SB.readDevice({}, self), SB.deviceQuatron(self)
	local state = self:depotStatus(network, #list)
	SB.setState(GUITable, "Depot", state, {"gui-description.CPDCount", #list})
	SB.setNetworkState(GUITable, network)
	SB.setState(GUITable, "Quatron", quatron, {"gui-description.DASumQuatron", Util.toRNumber(quatron.charge)})
	SB.setUplinkRow(GUITable, network)
	SB.setQuatronRows(GUITable, quatron)
	local inv = self.ent.get_inventory(defines.inventory.chest)
	local used = #inv - inv.count_empty_stacks(true)
	SB.setRow(GUITable, "DepotSlots", used .. " / " .. #inv, used / #inv, used >= #inv and "warn" or "good")

	local groups, index = {}, {}
	for _, entry in ipairs(list) do
		local group = index[entry.name]
		if group == nil then
			group = {name=entry.name, count=0, amount=0}
			index[entry.name] = group
			table.insert(groups, group)
		end
		group.count, group.amount = group.count + 1, group.amount + entry.amount
	end
	table.sort(groups, function(a, b)
		if a.count ~= b.count then return a.count > b.count end
		return a.name < b.name
	end)
	for i = 1, lines + 1 do
		local label, group = GUITable.vars["CPD.Line" .. i], groups[i]
		if label ~= nil and label.valid then
			label.visible = group ~= nil or (i == 1 and #groups == 0)
			if group ~= nil and i <= lines then
				local proto = prototypes.entity[group.name]
				local amount = proto.infinite_resource == true and SB.percent(group.amount / proto.normal_resource_amount) or Util.toRNumber(group.amount)
				label.caption = {"gui-description.CPDLine", "[entity=" .. group.name .. "]", proto.localised_name, group.count, amount}
				label.style.font_color = _mfWhite
			elseif group ~= nil then
				label.caption = {"gui-description.SRTBlockedMore", #groups - lines}
			elseif i == 1 then
				label.caption = {"gui-description.CPDEmpty"}
				label.style.font_color = SB.grey
			end
		end
	end
end

function CPD.interaction(event, player)
	local obj = storage.capsuleDepotTable[event.element.tags.ID]
	if valid(obj) and event.element.name == "CPD.OpenInv" then player.opened = obj.ent end
end
