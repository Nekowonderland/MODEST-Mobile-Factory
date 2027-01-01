-- WINDOW OF THE EXTRACTOR --
-- Left: magazine, supply out of the depots, machines, modules, stop button. Right: source, network, Quatron, energy
-- (blocks of scripts/GUI/status-blocks.lua). The slots are only built again when they change.

local resource = function(name)
	local proto = name ~= nil and prototypes.entity[name] or nil
	return proto ~= nil and proto.type == "resource" and proto or nil
end

XTR.energyStatus = DA.energyStatus

function XTR:createWindow(GUITable, mainFrame)
	mainFrame.clear()
	GUITable.vars.GUITitle.caption = {"entity-name.MFExtractor"}
	GUITable.vars["XTR.Key"] = nil
	local root = GAPI.addFlow(GUITable, "", mainFrame, "vertical")
	SB.addSummary(GUITable, root, {"Source", "Network", "Quatron", "Energy"})
	local columns = GAPI.addFlow(GUITable, "", root, "horizontal")

	local left = GAPI.addFrame(GUITable, "", columns, "vertical")
	left.style = "MFFrame1"
	left.style.vertically_stretchable = true
	left.style.minimal_width = 300
	left.style.left_padding = 6
	left.style.right_padding = 6
	left.style.right_margin = 3
	GAPI.addSubtitle(GUITable, "", left, {"gui-description.XTRTitle"})
	-- Capsules out of the depots --
	GAPI.addLabel(GUITable, "", left, {"gui-description.XTRPull"}, nil, {"gui-description.XTRPullTT"}, false, nil, _mfLabelType.yellowTitle)
	GUITable.vars["XTR.PullKey"] = nil
	GAPI.addFlow(GUITable, "XTR.PullFlow", left, "horizontal", true).style.bottom_margin = 4
	GAPI.addFlow(GUITable, "XTR.Slots", left, "vertical", true)
	DN.addNetworkSelectors(GUITable, left, self)

	local right = GAPI.addFrame(GUITable, "", columns, "vertical")
	right.style = "MFFrame1"
	right.style.vertically_stretchable = true
	right.style.minimal_width = 440
	right.style.left_padding = 3
	right.style.right_padding = 3
	right.style.bottom_padding = 6
	SB.addBlock(GUITable, right, "Source", {{"SourceName"}, {"SourceAmount", true}, {"SourceMagazine"}, {"SourceDepot"}, {"SourceOut"}, {"SourceTime"}, {"SourceMachines"}, {"SourceFluid"}})
	SB.addBlock(GUITable, right, "Network", {{"Uplink", true}})
	SB.addBlock(GUITable, right, "Quatron", {{"Charge", true}, {"Purity"}, {"OwnQuatron"}, {"APQuatron"}, {"Reserve"}})
	local legacy = CN.legacy()
	SB.addBlock(GUITable, right, "Energy", legacy and {{"OwnEnergy"}, {"Accumulators", true}} or {{"Supply", true}, {"OwnEnergy"}, {"NetEnergy"}, {"Accumulators", true}})
end

-- What may be fetched out of the depots: nothing, the last resource, or one of these --
function XTR:pullChoices()
	local names, found = {}, {}
	local function add(name)
		if name ~= nil and found[name] == nil and resource(name) ~= nil then
			found[name] = true
			table.insert(names, name)
		end
	end
	add(self.pullName)
	for _, capsule in ipairs(self.capsules) do add(capsule.name) end
	for _, depot in ipairs(CPD.depots(self.dataNetwork)) do
		for _, entry in ipairs(depot:content()) do add(entry.name) end
	end
	table.sort(names)
	return names
end

function XTR:updatePull(GUITable)
	local names = self:pullChoices()
	local key = self.pull .. "/" .. table.concat(names, "/") .. "/" .. tostring(self.pullName)
	if GUITable.vars["XTR.PullKey"] == key then return end
	GUITable.vars["XTR.PullKey"] = key
	local items, selected = {{"gui-description.XTRPull_off"}, {"gui-description.XTRPull_same"}}, self.pull == "off" and 1 or 2
	for i, name in ipairs(names) do
		items[i + 2] = {"gui-description.XTRPull_fixed", "[entity=" .. name .. "]", resource(name).localised_name}
		if self.pull == "fixed" and name == self.pullName then selected = i + 2 end
	end
	GAPI.addDropDown(GUITable, "XTR.PullDD", GUITable.vars["XTR.PullFlow"], items, selected, false, {"gui-description.XTRPullTT"}, {ID=self.entID, names=names}).style.width = 260
end

-- A place of the magazine: number and tooltip change all the time --
function XTR:updateMagazine(GUITable)
	for i = 1, _mfNetworkConfig.extractor.magazine do
		local button, capsule = GUITable.vars["XTR.Capsule" .. i], self.capsules[i]
		if button ~= nil and button.valid and capsule ~= nil then
			local proto = resource(capsule.name)
			local text = tostring(capsule.amount)
			if proto ~= nil and proto.infinite_resource == true then
				local yield = capsule.amount / proto.normal_resource_amount
				button.number, text = math.floor(yield * 100 + 0.5), SB.percent(yield)
			else
				button.number = capsule.amount
			end
			button.tooltip = {"", proto ~= nil and proto.localised_name or capsule.name, ": ", text, "\n",
				{"gui-description.XTRCapsule" .. (capsule.amount <= 0 and "Empty" or capsule.spot ~= nil and "Working" or "Waiting")}, "\n", {"gui-description.XTRCapsuleTT"}}
		end
	end
end

-- Capsules, machines, modules --
function XTR:updateSlots(GUITable)
	local slot, machine = self.slots[1], self:machine()
	local modules = machine ~= nil and DA.moduleInv(machine) or nil
	local key = {tostring(self.paused),
		machine ~= nil and slot.assemblerItemName .. "/" .. machine.quality.name .. "/" .. slot.count or "-", self:lineMaxCount()}
	for i = 1, modules ~= nil and #modules or 0 do table.insert(key, modules[i].valid_for_read and modules[i].name .. "/" .. modules[i].quality.name or "-") end
	for _, entry in ipairs(self.capsules) do table.insert(key, entry.name .. "/" .. tostring(entry.spot ~= nil) .. "/" .. tostring(entry.amount <= 0)) end
	key = table.concat(key, ";")
	if GUITable.vars["XTR.Key"] == key then return end
	GUITable.vars["XTR.Key"] = key

	local flow, tags = GUITable.vars["XTR.Slots"], {ID=self.entID}
	flow.clear()
	local function row(title, tooltip)
		GAPI.addLabel(GUITable, "", flow, title, nil, tooltip, false, nil, _mfLabelType.yellowTitle)
		local line = GAPI.addFlow(GUITable, "", flow, "horizontal")
		line.style.vertical_align = "center"
		line.style.horizontal_spacing = 6
		line.style.bottom_margin = 4
		return line
	end
	local function text(parent, caption, color)
		local label = GAPI.addLabel(GUITable, "", parent, caption, color or _mfWhite)
		label.style.single_line = false
		label.style.maximal_width = 225
	end

	-- Magazine: green = works, blue = waits or free, red = used up --
	local places = _mfNetworkConfig.extractor.magazine
	local line = row({"gui-description.XTRCapsule"}, {"gui-description.XTRCapsuleTT"})
	local grid = GAPI.addTable(GUITable, "", line, math.ceil(places / 2))
	for i = 1, places do
		local capsule = self.capsules[i]
		local sprite = capsule ~= nil and (resource(capsule.name) ~= nil and "entity/" .. capsule.name or "item/" .. capsule.item) or "utility/empty_module_slot"
		local style = capsule == nil and "MF_Fake_Button_Blue" or capsule.amount <= 0 and "MF_Fake_Button_Red" or capsule.spot ~= nil and "MF_Fake_Button_Green" or "MF_Fake_Button_Blue"
		GAPI.addButton(GUITable, "XTR.Capsule" .. i, grid, sprite, sprite, {"gui-description.XTRCapsuleTT"}, 46, true, true, nil, style, {ID=self.entID, capsule=i})
	end

	-- Machines --
	line = row({"gui-description.XTRMachines"}, {"gui-description.XTRMachinesTT", self:lineMaxCount()})
	sprite = machine ~= nil and "item/" .. slot.assemblerItemName or "utility/empty_module_slot"
	GAPI.addButton(GUITable, "XTR.Machine", line, sprite, sprite, {"gui-description.XTRMachinesTT", self:lineMaxCount()}, 46, false, true, machine ~= nil and slot.count or nil, machine ~= nil and "MF_Fake_Button_Green" or "MF_Fake_Button_Red", tags)
	text(line, machine ~= nil and {"", machine.localised_name, "\n", {"gui-description.XTRCount", slot.count, self:lineMaxCount()}} or {"gui-description.XTRNoMachine"}, machine == nil and SB.grey or nil)
	local pause = self.paused and "utility/play" or "utility/stop"
	GAPI.addButton(GUITable, "XTR.Pause", line, pause, pause, {"gui-description.DAPauseAll" .. (self.paused and "PlayTT" or "StopTT")}, 24, false, true, nil, nil, tags)

	-- Modules: one of every slot for each machine --
	if modules ~= nil and #modules > 0 then
		line = row({"gui-description.XTRModules"}, {"gui-description.XTRModulesTT", slot.count})
		for i = 1, #modules do
			local stack = modules[i]
			local filled = stack.valid_for_read
			sprite = filled and "item/" .. stack.name or "utility/empty_module_slot"
			local tooltip = filled and {"", IS.richText(stack.name, stack.quality), " ", {"gui-description.DAModuleTT", stack.prototype.localised_name}} or {"gui-description.XTRModulesTT", slot.count}
			GAPI.addButton(GUITable, "XTR.Module" .. i, line, sprite, sprite, tooltip, 28, false, true, filled and slot.count > 1 and slot.count or nil, filled and "MF_Fake_Button_Green" or "MF_Fake_Button_Red", {ID=self.entID, module=i})
		end
	end
end

function XTR:getTooltipInfos(GUITable, mainFrame, justCreated)
	self:prepare()
	if justCreated == true then self:createWindow(GUITable, mainFrame) end
	-- The other views read it too --
	local amount = self:readAmount()
	self:updatePull(GUITable)
	self:updateSlots(GUITable)
	self:updateMagazine(GUITable)
	local rate = Util.toRNumber
	local network, quatron, energy, work = SB.readDevice({}, self), SB.deviceQuatron(self), self:energyStatus(), self:workState()
	SB.setState(GUITable, "Source", work, work.reason)
	SB.setNetworkState(GUITable, network)
	SB.setState(GUITable, "Quatron", quatron, {"gui-description.DASumQuatron", rate(quatron.charge)})
	SB.setState(GUITable, "Energy", energy, {"gui-description.DASumEnergy", SB.percent(energy.satisfaction)})
	SB.setUplinkRow(GUITable, network)
	SB.setQuatronRows(GUITable, quatron)
	SB.setRow(GUITable, "OwnEnergy", {"gui-description.DAValOwnEnergy", SB.unit(energy.now, "W"), SB.unit(energy.full, "W")})
	SB.setPowerRows(GUITable, energy)

	-- Source --
	local capsule, slot = self.capsule, self.slots[1]
	local proto = capsule ~= nil and resource(capsule.name) or nil
	local drain = self.flowIn or 0
	SB.setRow(GUITable, "SourceName", proto ~= nil and {"", "[entity=" .. proto.name .. "] ", proto.localised_name} or "-")
	-- Working and waiting capsules --
	local working, waiting, reserve, full = 0, 0, 0, 0
	for _, entry in ipairs(self.capsules) do
		if entry.spot ~= nil then
			working = working + 1
			entry.full = math.max(entry.full or 0, entry.amount)
			full = full + entry.full
		elseif entry.amount > 0 then
			waiting = waiting + 1
			if proto ~= nil and entry.name == capsule.name then reserve = reserve + entry.amount end
		end
	end
	local infinite = proto ~= nil and proto.infinite_resource == true
	SB.setRow(GUITable, "SourceMagazine", waiting == 0 and {"gui-description.XTRValMagazine", #self.capsules, _mfNetworkConfig.extractor.magazine}
		or {"gui-description.XTRValWaiting", #self.capsules, _mfNetworkConfig.extractor.magazine, waiting, infinite and SB.percent(reserve / proto.normal_resource_amount) or rate(reserve)})
	local wanted = self.pull == "fixed" and self.pullName or self.target
	local depot = resource(wanted)
	SB.showRow(GUITable, "SourceDepot", self.pull ~= "off" and depot ~= nil)
	if self.pull ~= "off" and depot ~= nil then
		local count, sum = CPD.stock(self.dataNetwork, wanted)
		local stock = {"gui-description.XTRValDepot", "[entity=" .. wanted .. "]", count, depot.infinite_resource == true and SB.percent(sum / depot.normal_resource_amount) or rate(sum)}
		SB.setRow(GUITable, "SourceDepot", self.hold and {"", stock, "\n", {"gui-description.XTRValHold"}} or stock)
	end
	SB.setRow(GUITable, "SourceOut", {"gui-description.XTRValPerSecond", rate(self.flowOut or 0)})
	SB.setRow(GUITable, "SourceMachines", {"gui-description.XTRCount", slot.count or 0, self:lineMaxCount()})
	local needed = proto ~= nil and proto.mineable_properties.required_fluid or nil
	SB.showRow(GUITable, "SourceFluid", needed ~= nil)
	if needed ~= nil then SB.setRow(GUITable, "SourceFluid", {"gui-description.XTRValFluid", "[fluid=" .. needed .. "]", prototypes.fluid[needed].localised_name, rate(self.dataNetwork:hasFluid(needed))}) end

	local time = "-"
	if proto == nil then
		SB.setRow(GUITable, "SourceAmount", "-", 0)
	elseif infinite then
		-- Infinite: the yield sinks down to a minimum and stays there --
		local normal, minimum = proto.normal_resource_amount, proto.minimum_resource_amount
		minimum = minimum * working
		SB.setRow(GUITable, "SourceAmount", {"gui-description.XTRValYield", working, SB.percent(amount / normal), SB.percent(minimum / normal)}, amount / normal / math.max(1, working), "good", tostring(amount))
		if amount <= minimum then time = {"gui-description.XTRValMinimum"} elseif drain > 0 then time = {"gui-description.XTRValToMinimum", SB.duration((amount - minimum) / drain)} end
	else
		local share = full > 0 and amount / full or 0
		SB.setRow(GUITable, "SourceAmount", rate(amount), share, share < 0.1 and "warn" or "good", tostring(amount))
		if amount > 0 and drain > 0 then time = {"gui-description.XTRValEmptyIn", SB.duration(amount / drain)} end
	end
	SB.setRow(GUITable, "SourceTime", time)
end

function XTR.interaction(event, player)
	local element = event.element
	local obj = storage.extractorTable[element.tags.ID]
	if valid(obj) == false then return end
	if element.name == "XTR.PullDD" then
		-- The click that opens the list comes here too --
		if event.name ~= defines.events.on_gui_selection_state_changed then return end
		local index = element.selected_index
		obj:setPull(index == 1 and "off" or index == 2 and "same" or "fixed", element.tags.names[index - 2])
	elseif element.tags.capsule ~= nil then
		obj:capsuleClicked(player, element.tags.capsule, event.shift == true)
	elseif element.name == "XTR.Machine" then
		obj:machineClicked(player, event.shift == true)
	elseif element.name == "XTR.Pause" then
		obj.paused = obj.paused ~= true or nil
	elseif element.tags.module ~= nil then
		obj:lineModuleClicked(1, element.tags.module, player)
	end
end
