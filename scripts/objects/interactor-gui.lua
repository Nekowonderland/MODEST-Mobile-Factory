-- WINDOW OF THE MATTER AND THE FLUID INTERACTOR --
-- Extends MI and FI, both share the layout:
--   summary line:  Transfer · Network · Quatron
--   left:          settings (direction, item, target)
--   right:         what is moved and why not, network, Quatron

local fluidPerUnit = _mfNetworkConfig.fluidPerUnit

local function itemIcon(name) return "[item=" .. name .. "] " end
local function fluidIcon(name) return "[fluid=" .. name .. "] " end
local function itemName(name) return prototypes.item[name] ~= nil and prototypes.item[name].localised_name or name end
local function fluidName(name) return prototypes.fluid[name] ~= nil and prototypes.fluid[name].localised_name or name end

-------------------------------------------------- Targets --------------------------------------------------

-- The fixed target, nil = none / automatic (selectedInv is 0 on new interactors) --
local function targetOf(obj)
	local target = obj.selectedInv
	return type(target) == "table" and valid(target) == true and target or nil
end

-- Captions and IDs for the target drop-down, storages sorted by ID --
local function targetList(obj, storages, first, content, icon, name)
	local items, ids, selected = {}, {}, 1
	local target = targetOf(obj)
	for _, entry in ipairs(first) do
		table.insert(items, entry.caption)
		table.insert(ids, entry.id)
		if entry.target ~= nil and entry.target == target or entry.selected then selected = #items end
	end
	local sorted = {}
	for _, storage in pairs(storages) do
		if valid(storage) == true then table.insert(sorted, storage) end
	end
	table.sort(sorted, function(a, b)
		if a.ID ~= b.ID then return (a.ID or 0) < (b.ID or 0) end
		return a.entID < b.entID
	end)
	for _, storage in ipairs(sorted) do
		local inside = content(storage)
		table.insert(items, {"", inside ~= nil and icon(inside) or "", inside ~= nil and name(inside) or {"gui-description.Empty"}, " - ", storage.ID})
		table.insert(ids, storage.ID)
		if target ~= nil and target.entID ~= nil and target.entID == storage.entID then selected = #items end
	end
	return items, ids, selected
end

-------------------------------------------------- What is going on --------------------------------------------------

-- level, reason, content (text), fill (0..1 of the own tank), target (text), targetFill --
function FI:transferStatus()
	local info = {level="good", content={"gui-description.Empty"}, fill=0, target={"gui-description.None"}}
	local output = self.selectedMode == "output"
	local capacity = FB.capacity(self.ent, 1) or 0
	local fluid = nil
	for i = 1, FB.count(self.ent) do fluid = fluid or FB.get(self.ent, i) end
	local amount = fluid ~= nil and fluid.amount or 0
	if fluid ~= nil then
		info.content = {"gui-description.MIFIValContent", fluidIcon(fluid.name), fluidName(fluid.name), Util.toRNumber(math.floor(amount)), Util.toRNumber(capacity)}
		info.fill = capacity > 0 and amount / capacity or 0
	end
	local tank = targetOf(self)
	if self.auto == true then
		info.target = {"gui-description.FIAuto"}
		if output then
			info.level, info.reason = "warn", {"gui-description.FIAutoOutput"}
			return info
		elseif fluid == nil then
			info.level, info.reason = "off", {"gui-description.MIFINothing"}
			return info
		end
		local full
		tank, full = self:autoTank(fluid)
		if tank == nil then
			info.level, info.reason = "warn", {full and "gui-description.FIAutoFull" or "gui-description.FIAutoNone", fluidName(fluid.name)}
			return info
		end
	elseif tank == nil then
		info.level, info.reason = "warn", {"gui-description.MIFINoTank"}
		return info
	end
	local max = tank.max or _dtMaxFluid
	local inside = tank.inventoryFluid or tank.filter
	info.target = {"gui-description.MIFIValContent", inside ~= nil and fluidIcon(inside) or "", inside ~= nil and fluidName(inside) or {"gui-description.Empty"}, Util.toRNumber(math.floor(tank.inventoryCount)), Util.toRNumber(max)}
	info.targetFill = max > 0 and tank.inventoryCount / max or 0
	if output then
		if tank.inventoryFluid == nil or tank.inventoryCount <= 0 then
			info.level, info.reason = "warn", {"gui-description.MIFITargetEmpty"}
		elseif fluid ~= nil and fluid.name ~= tank.inventoryFluid then
			info.level, info.reason = "bad", {"gui-description.MIFIOtherFluid", fluidName(fluid.name)}
		elseif amount >= capacity * 0.999 then
			info.level, info.reason = "off", {"gui-description.MIFIFull"}
		else
			info.reason = {"gui-description.MIFIFilling"}
		end
	elseif fluid == nil then
		info.level, info.reason = "off", {"gui-description.MIFINothing"}
	elseif inside ~= nil and inside ~= fluid.name then
		info.level, info.reason = "bad", {"gui-description.MIFITargetOther", fluidName(inside)}
	elseif tank.inventoryCount >= max then
		info.level, info.reason = "warn", {"gui-description.MIFITargetFull"}
	else
		info.reason = {"gui-description.MIFISending"}
	end
	return info
end

function MI:transferStatus()
	local info = {level="good", content={"gui-description.Empty"}, target={"gui-description.MIFIAutomatic"}}
	local inv = self.ent.get_inventory(defines.inventory.chest)
	local entries = IS.inventoryEntries(inv)
	if #entries > 0 then
		info.content = {""}
		for i = 1, math.min(3, #entries) do
			table.insert(info.content, (i > 1 and "  " or "") .. itemIcon(entries[i].name))
			table.insert(info.content, {"", #entries == 1 and itemName(entries[i].name) or "", " ", Util.toRNumber(entries[i].count)})
		end
		if #entries > 3 then table.insert(info.content, " +" .. (#entries - 3)) end
	end

	-- The same choice as in MI:updateInventory --
	local target = targetOf(self)
	if target ~= nil and CN.legacy() == false and CN.isCoupled(self.networkAccessPoint) == false then target = nil end
	local filter = self.selectedFilter
	local net = CN.view(self)
	local source = target or net
	if target ~= nil then
		local isInternal = target.remCap ~= nil
		local used, max = isInternal and target.usedCapacity or target.inventoryCount, isInternal and target.maxCapacity or target.max
		local inside = isInternal == false and (target.inventoryItem or target.filter) or nil
		local name = isInternal and target.name or inside ~= nil and itemName(inside) or {"gui-description.Empty"}
		info.target = {"gui-description.MIFIValContent", inside ~= nil and itemIcon(inside) or "", name, Util.toRNumber(used), max ~= nil and Util.toRNumber(max) or "∞"}
		info.targetFill = max ~= nil and max > 0 and used / max or nil
	elseif CN.legacy() then
		info.target = {"gui-description.None"}
		info.level, info.reason = "warn", {"gui-description.MIFINoStorage"}
		return info
	end
	if source == nil then
		info.level, info.reason = "bad", {"gui-description.MIFIOffline"}
		return info
	end

	if self.selectedMode == "output" then
		if filter == nil then
			info.level, info.reason = "warn", {"gui-description.MIFIPickItem"}
		elseif source:hasItem(filter) <= 0 then
			info.level, info.reason = "warn", {"gui-description.MIFIMissing", itemName(filter)}
		elseif inv.get_insertable_count({name=filter, quality=IS.defaultQuality}) <= 0 then
			info.level, info.reason = "off", {"gui-description.MIFIFull"}
		else
			info.reason = {"gui-description.MIFIFilling"}
		end
		return info
	end
	if #entries == 0 then
		info.level, info.reason = "off", {"gui-description.MIFINothing"}
		return info
	end
	-- One item that fits is enough to call it sending --
	local refused = nil
	for _, entry in ipairs(entries) do
		local fits
		if target == nil then
			-- The budget of this second may be used up, that is no refusal --
			fits = net:itemBudget() < 1 or net:canAcceptItem(entry.name, 1, entry.quality)
		elseif target.remCap ~= nil then
			fits = target:remCap() > 0
		else
			fits = target:canAccept(entry.name, 1, entry.quality)
		end
		if fits then
			info.reason = {"gui-description.MIFISending"}
			return info
		end
		refused = refused or entry
	end
	info.level, info.reason = "warn", {"gui-description.MIFIRefused", itemName(refused.name)}
	return info
end

-------------------------------------------------- Window --------------------------------------------------

-- prefix: element names "M.I." / "F.I.", see MI.interaction / FI.interaction --
local function createWindow(obj, GUITable, mainFrame, prefix, title, fillSettings)
	mainFrame.clear()
	GUITable.vars.GUITitle.caption = title
	local root = GAPI.addFlow(GUITable, "", mainFrame, "vertical")
	SB.addSummary(GUITable, root, {"Transfer", "Network", "Quatron"})
	local columns = GAPI.addFlow(GUITable, "", root, "horizontal")

	local settings = GAPI.addFrame(GUITable, "", columns, "vertical")
	settings.style = "MFFrame1"
	settings.style.vertically_stretchable = true
	settings.style.minimal_width = 270
	settings.style.left_padding = 6
	settings.style.right_padding = 6
	settings.style.right_margin = 3
	GAPI.addSubtitle(GUITable, "", settings, {"gui-description.Settings"})
	local fluid = prefix == "F.I."

	-- Direction --
	local modeTT = {fluid and "gui-description.MIFIChangeModFITT" or "gui-description.MIFIChangeModMITT"}
	GAPI.addLabel(GUITable, "", settings, {"gui-description.MIFIDirection"}, nil, modeTT, false, nil, _mfLabelType.yellowTitle)
	GAPI.addSwitch(GUITable, prefix .. "ModeSwitch", settings, {"gui-description.MIFIToNetwork"}, {"gui-description.MIFIFromNetwork"}, modeTT, modeTT, obj.selectedMode == "output" and "right" or "left", false, {ID=obj.ent.unit_number})

	fillSettings(settings)

	-- Channel priority (or the network in the old wireless mode) --
	DN.addNetworkSelectors(GUITable, settings, obj)

	local status = GAPI.addFrame(GUITable, "", columns, "vertical")
	status.style = "MFFrame1"
	status.style.vertically_stretchable = true
	status.style.minimal_width = 440
	status.style.left_padding = 3
	status.style.right_padding = 3
	status.style.bottom_padding = 6
	GAPI.addSubtitle(GUITable, "", status, {"gui-description.PLTabNetwork"})
	SB.addBlock(GUITable, status, "Transfer", {{"Content", fluid}, {"Target", true}, {"Moved", true}})
	SB.addBlock(GUITable, status, "Network", {{"Uplink", true}})
	SB.addBlock(GUITable, status, "Quatron", {{"Charge", true}, {"Purity"}, {"OwnQuatron"}, {"APQuatron"}, {"Reserve"}})
end

local function addTarget(obj, GUITable, settings, prefix, tooltip, items, ids, selected)
	GAPI.addLabel(GUITable, "", settings, {"gui-description.MIFITargetedInv"}, nil, tooltip, false, nil, _mfLabelType.yellowTitle)
	local dropDown = GAPI.addDropDown(GUITable, prefix .. "TargetDD", settings, items, selected, false, tooltip, {ID=obj.ent.unit_number, targets=ids})
	dropDown.style.maximal_width = 255
	dropDown.style.width = 255
end

-- factor: shown units per bandwidth unit (100 fluid = 1 item) --
local function updateWindow(obj, GUITable, factor)
	local network, quatron = SB.readDevice({}, obj), SB.deviceQuatron(obj)
	local transfer = obj:transferStatus()
	-- Without a connection nothing else matters --
	if network.level == "bad" then transfer.level, transfer.reason = "bad", network.reason end
	SB.setState(GUITable, "Transfer", transfer, transfer.reason)
	SB.setNetworkState(GUITable, network)
	SB.setState(GUITable, "Quatron", quatron, {"gui-description.DASumQuatron", Util.toRNumber(quatron.charge)})

	SB.setRow(GUITable, "Content", transfer.content, transfer.fill)
	SB.setRow(GUITable, "Target", transfer.target, transfer.targetFill)
	local bar = GUITable.vars["DA.RowTargetBar"]
	if bar ~= nil and bar.valid then bar.visible = transfer.targetFill ~= nil end
	SB.showRow(GUITable, "Moved", CN.legacy() == false)
	SB.setRow(GUITable, "Moved", {"gui-description.MIFIValMoved", Util.toRNumber(network.now * factor), Util.toRNumber(network.bandwidth * factor)}, network.bandwidth > 0 and network.now / network.bandwidth or 0)
	SB.setUplinkRow(GUITable, network)
	SB.setQuatronRows(GUITable, quatron)
end

-- Tooltip Infos --
function FI:getTooltipInfos(GUITable, mainFrame, justCreated)
	if justCreated == true then
		createWindow(self, GUITable, mainFrame, "F.I.", {"gui-description.FluidInteractor"}, function(settings)
			local first = {{caption={"gui-description.None"}, id="none"}, {caption={"gui-description.FIAuto"}, id="auto", selected=self.auto == true}}
			local items, ids, selected = targetList(self, self.dataNetwork.DTKTable, first, function(tank) return tank.inventoryFluid or tank.filter end, fluidIcon, fluidName)
			addTarget(self, GUITable, settings, "F.I.", {"gui-description.MIFITargetedInvFITT"}, items, ids, selected)
		end)
	end
	updateWindow(self, GUITable, fluidPerUnit)
end

function MI:getTooltipInfos(GUITable, mainFrame, justCreated)
	if justCreated == true then
		createWindow(self, GUITable, mainFrame, "M.I.", {"gui-description.MatterInteractor"}, function(settings)
			GAPI.addLabel(GUITable, "", settings, {"gui-description.MIFIItem"}, nil, {"gui-description.MIFIChangeFilterItemTT"}, false, nil, _mfLabelType.yellowTitle)
			local row = GAPI.addFlow(GUITable, "", settings, "horizontal")
			row.style.vertical_align = "center"
			row.style.horizontal_spacing = 8
			GUITable.vars.filter = GAPI.addFilter(GUITable, "M.I.Filter", row, {"gui-description.MIFIChangeFilterItemTT"}, false, "item", 40, {ID=self.ent.unit_number})
			local note = GAPI.addLabel(GUITable, "MI.FilterNote", row, "", _mfWhite, nil, true)
			note.style.single_line = false
			note.style.maximal_width = 200

			-- Without a fixed target the network decides (old wireless mode: nothing happens) --
			local internal = self.dataNetwork.invObj
			local first = {
				{caption={CN.legacy() and "gui-description.None" or "gui-description.MIFIAutomatic"}, id="none"},
				{caption={"", "[img=entity/MobileFactory] ", internal.name}, id=0, target=internal}
			}
			local items, ids, selected = targetList(self, self.dataNetwork.DSRTable, first, function(storage) return storage.inventoryItem or storage.filter end, itemIcon, itemName)
			addTarget(self, GUITable, settings, "M.I.", {"gui-description.MIFITargetedInvMITT"}, items, ids, selected)
			GAPI.addSimpleButton(GUITable, "M.I.OpenInvButton", settings, {"gui-description.OpenInventory"}, "", false, {ID=self.ent.unit_number}).style.top_margin = 6
		end)
	end
	-- The filter also changes with the target or a circuit signal --
	local filter = GUITable.vars.filter
	if filter ~= nil and filter.valid and filter.elem_value ~= self.selectedFilter then filter.elem_value = self.selectedFilter end
	if self.circuitControlled == true then
		SB.setLabel(GUITable, "MI.FilterNote", {"gui-description.MIFICircuitControlled"}, _mfYellow, {"gui-description.MIFICircuitControlledTT"})
	elseif self.selectedMode == "output" then
		SB.setLabel(GUITable, "MI.FilterNote", self.selectedFilter ~= nil and itemName(self.selectedFilter) or {"gui-description.MIFIPickItem"}, _mfWhite, "")
	else
		SB.setLabel(GUITable, "MI.FilterNote", {"gui-description.MIFIAllItems"}, SB.grey, "")
	end
	updateWindow(self, GUITable, 1)
end
