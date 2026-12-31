-- WINDOW OF ACCESS POINTS, PORTS, HUBS AND THE TERMINAL --
-- Extends NAP (scripts/objects/network-access-point.lua). The terminal is the central one of its
-- level: it also shows the Quatron reserve and the electric network of the Mobile Factory and the
-- hubs of the level, plus its own column on the right (TRM:getTooltipInfos).
--
--   summary line:  Network · Quatron · Channels (port: slots)
--   left:          network and Quatron in detail
--   right:         connected devices with what they make and use (port: couplings)

local config = _mfNetworkConfig

-------------------------------------------------- Status data --------------------------------------------------

-- level, reason, bandwidth + now (items/s to the Data Network), usage (%), used/max channels --
function NAP:networkStatus()
	local info = {level="good", reason={"gui-description.DAStatusOnline"}, now=0, bandwidth=0, usage=0, used=0, max=0}
	if CN.legacy() then return info end
	local infos = self:networkInfos()
	info.used, info.max = infos.used or 0, infos.max or 0
	info.port = CN.isPort(self)
	info.starved = self.starved == true or EI.energy(self) <= 0
	info.bonus = CN.apFactor(self) - 1
	if info.port then
		info.used, info.max = self:usedPortSlots(), self:apType().portSlots or 0
		info.reason = {"gui-description.NAPStatusPort"}
		if info.starved then info.level, info.reason = "bad", {"gui-description.MFNetStarved"} end
		return info
	end
	info.coupled = CN.isCoupled(self)
	if info.coupled then
		info.bandwidth, info.usage = CN.uplinkBandwidth(self), self:uplinkUsage()
		info.now = info.bandwidth * info.usage / 100
		info.remote = CN.remoteLink(self)
		if info.remote ~= nil then info.reason, info.tooltip = {"gui-description.IPUOnline"}, {"gui-description.IPUOnlineTT"} end
	end
	if infos.active ~= true then
		-- A backup is no fault --
		info.level, info.reason, info.tooltip = "off", {"gui-description.MFNetAPStandby"}, {"gui-description.MFNetAPStandbyTT"}
	elseif info.starved then
		info.level, info.reason = "bad", {"gui-description.MFNetStarved"}
	elseif info.coupled == false then
		info.level = "warn"
		if CN.isHub(self) or CN.isTerminal(self) then
			info.reason, info.tooltip = {"gui-description.MFNetBackboneMissing"}, {"gui-description.MFNetBackboneMissingTT"}
		elseif self.uplinkPort ~= nil and CN.isOutside(self) then
			info.reason, info.tooltip = {"gui-description.MFNetCoupledOtherPlanet"}, {"gui-description.MFNetCoupledOtherPlanetTT"}
			local port = CN.getAP(self.uplinkPort)
			local link = port ~= nil and IPU.get(port.MF, self.ent.surface.index) or nil
			if link ~= nil and link.state ~= "same" then info.reason = {"", {"entity-name.MFInterplanetaryUplink"}, ": ", {"gui-description.IPUState-" .. link.state}} end
		else
			info.reason, info.tooltip = {"gui-description.MFNetNotCoupled"}, {"gui-description.MFNetNotCoupledTT"}
		end
	elseif info.remote ~= nil and info.remote:usage() >= 95 then
		info.level, info.reason = "warn", {"gui-description.IPUFull"}
	elseif info.usage >= 95 then
		info.level, info.reason = "warn", {"gui-description.DAStatusUplinkFull"}
	elseif info.max > 0 and info.used >= info.max then
		info.level, info.reason = "warn", {"gui-description.NAPStatusChannelsFull"}
	end
	return info
end

-- Quatron per second: total, devices (pockets) and the rest = the Access Point with its channels --
function NAP:quatronStatus()
	local info = {level="good", reason={"gui-description.DAStatusOK"}, charge=EI.energy(self), capacity=EI.maxEnergy(self) or 0, purity=EI.energyLevel(self) or 1}
	info.total = self.totalConsumption or 0
	info.devices = 0
	for _, obj in pairs(self.objTable) do
		if valid(obj) == true then info.devices = info.devices + self:deviceQuatron(obj) end
	end
	info.own = math.max(0, info.total - info.devices)
	if info.total > 0 then info.reserve = info.charge / info.total end
	if info.charge <= 0 then
		info.level, info.reason = "bad", {"gui-description.DAStatusEmpty"}
	elseif info.capacity > 0 and info.charge < info.capacity * 0.2 then
		info.level, info.reason = "warn", {"gui-description.DAStatusLow"}
	end
	return info
end

-- What a connected device takes from this Access Point per second, see NAP:updateTotalConsumption --
function NAP:deviceQuatron(obj)
	local level = EI.energyLevel(self) or 1
	if CN.legacy() then return (obj.consumption or 0) / level ^ _mfQuatronScalePower end
	local cost = obj.consumption or 0
	if config.pocket.devices[obj.ent.name] ~= nil then
		cost = obj.pocketUse ~= nil and obj.pocketUse.upkeep + obj.pocketUse.transfer or 0
	end
	return cost / level ^ config.quatronCostPower
end

-------------------------------------------------- Window --------------------------------------------------

function NAP:createWindow(GUITable, mainFrame)
	mainFrame.clear()
	GUITable.vars.GUITitle.caption = {"", Util.getLocEntityName(self.ent.name)}
	local port = CN.legacy() == false and CN.isPort(self)
	local root = GAPI.addFlow(GUITable, "", mainFrame, "vertical")
	local terminal = CN.isTerminal(self)
	local summary = {"Network", "Quatron"}
	if terminal then table.insert(summary, "Energy") end
	if CN.legacy() == false then table.insert(summary, "Channels") end
	SB.addSummary(GUITable, root, summary)
	local columns = GAPI.addFlow(GUITable, "", root, "horizontal")

	local function column(title, width)
		local frame = GAPI.addFrame(GUITable, "", columns, "vertical")
		frame.style = "MFFrame1"
		frame.style.vertically_stretchable = true
		frame.style.minimal_width = width
		frame.style.right_margin = 3
		frame.style.left_padding = 3
		frame.style.right_padding = 3
		GAPI.addSubtitle(GUITable, "", frame, title)
		return frame
	end

	-- Status --
	local status = column({"gui-description.PLTabNetwork"}, 440)
	local rows = {{"Throughput", true}, {"Bonus"}, {"ChannelUse", true}}
	if CN.legacy() then rows = {} elseif port then rows = {{"PortSlots", true}} end
	SB.addBlock(GUITable, status, "Network", rows)
	DN.addNetworkSelectors(GUITable, status, self)
	-- Show Area (old wireless mode) --
	if CN.legacy() then
		GAPI.addLabel(GUITable, "", status, {"gui-description.ShowNAPArea"}, nil, nil, false, nil, _mfLabelType.yellowTitle)
		GAPI.addSwitch(GUITable, "N.A.P.AreaSwitch,", status, {"gui-description.Off"}, {"gui-description.On"}, "", "", self.showArea == true and "right", false, {ID=self.ent.unit_number})
	end
	if terminal then
		SB.addBlock(GUITable, status, "Quatron", {{"MFQuatron", true}, {"Purity"}, {"MFConsumption"}, {"MFReserve"}, {"Stored", true}, {"Consumption"}})
		SB.addBlock(GUITable, status, "Energy", {{"Supply", true}, {"NetEnergy"}, {"Accumulators", true}})
	else
		SB.addBlock(GUITable, status, "Quatron", {{"Stored", true}, {"Purity"}, {"Consumption"}, {"ForDevices"}, {"ForNetwork"}, {"Reserve"}})
	end

	-- Connected devices / couplings --
	local list = column(port and {"gui-description.MFNetPortLinks"} or {"gui-description.NAPConnectedStructures"}, 430)
	if port == false then GAPI.addLabel(GUITable, "DA.DeviceCount", list, "", _mfWhite, nil, true).style.left_margin = 6 end
	local height = math.min(terminal and 430 or 400, DA.contentHeight(GUITable.MFPlayer))
	local pane = GAPI.addScrollPane(GUITable, "", list, height, false, nil, "auto")
	pane.style.minimal_height = height
	pane.style.bottom_margin = 3
	GAPI.addTable(GUITable, "ConnectedStructuresTable", pane, 1, true)
end

-- Tooltip Infos --
function NAP:getTooltipInfos(GUITable, mainFrame, justCreated)
	if justCreated == true then self:createWindow(GUITable, mainFrame) end
	self:updateStatus(GUITable)
	if CN.legacy() == false and CN.isPort(self) then
		local content = GUITable.vars.ConnectedStructuresTable
		content.clear()
		self:addPortList(GUITable, content)
	else
		self:updateDevices(GUITable)
	end
end

function NAP:updateStatus(GUITable)
	local network, quatron = self:networkStatus(), self:quatronStatus()
	local rate = Util.toRNumber
	local short = {"gui-description.DASumNetwork", rate(network.now), rate(network.bandwidth)}
	if network.coupled ~= true then short = {"", {"gui-description.DABlockNetwork"}, ": ", network.reason} end
	SB.setState(GUITable, "Network", network, short)
	if network.tooltip ~= nil then
		SB.setLabel(GUITable, "DA.StateNetwork", GUITable.vars["DA.StateNetwork"].caption, nil, network.tooltip)
		SB.setLabel(GUITable, "DA.SumNetwork", GUITable.vars["DA.SumNetwork"].caption, nil, network.tooltip)
	end
	if CN.isTerminal(self) then
		self:updateTerminalStatus(GUITable, quatron)
	else
		SB.setState(GUITable, "Quatron", quatron, {"gui-description.DASumQuatron", rate(quatron.charge)})
	end
	-- Full is no fault, but the next device finds no free channel (a port is meant to be full) --
	local full = network.max > 0 and network.used >= network.max
	local use = network.used .. " / " .. network.max
	SB.setState(GUITable, "Channels", {level=full and network.port ~= true and "warn" or "good", reason=""}, {network.port and "gui-description.NAPSumSlots" or "gui-description.NAPSumChannels", use})

	SB.setRow(GUITable, "Throughput", {"gui-description.NAPValThroughput", rate(network.now), rate(network.bandwidth), NAP.usageText(network.usage)}, network.usage / 100, network.usage >= 95 and "warn" or "good")
	SB.setRow(GUITable, "Bonus", {"gui-description.NAPValBonus", string.format("%+.0f", (network.bonus or 0) * 100)})
	SB.setRow(GUITable, "ChannelUse", use, network.max > 0 and network.used / network.max or 0, full and "warn" or "good")
	SB.setRow(GUITable, "PortSlots", use, network.max > 0 and network.used / network.max or 0, "good")

	SB.setRow(GUITable, "Stored", rate(quatron.charge) .. " / " .. rate(quatron.capacity), quatron.capacity > 0 and quatron.charge / quatron.capacity or 0, quatron.level)
	-- The purity follows the one of the port only slowly, old Quatron is mixed in --
	local purity = string.format("%.3f", quatron.purity)
	if (network.coupled or network.port) and self.portLevel ~= nil then
		SB.setRow(GUITable, "Purity", {"gui-description.NAPValPurity", purity, string.format("%.3f", self.portLevel)}, nil, nil, {"gui-description.MFNetPortLevelTT"})
	else
		SB.setRow(GUITable, "Purity", purity)
	end
	SB.setRow(GUITable, "Consumption", {"gui-description.DAValAPQuatron", rate(quatron.total)})
	local reduction = CN.legacy() and 0 or (1 - CN.pocketCostFactor(self.ent.force)) * 100
	if reduction > 0 then
		SB.setRow(GUITable, "ForDevices", {"gui-description.NAPValDevices", rate(quatron.devices), string.format("%.0f", reduction)})
	else
		SB.setRow(GUITable, "ForDevices", {"gui-description.DAValAPQuatron", rate(quatron.devices)})
	end
	SB.setRow(GUITable, "ForNetwork", {"gui-description.DAValAPQuatron", rate(quatron.own)})
	SB.setRow(GUITable, "Reserve", quatron.reserve ~= nil and {"gui-description.DAValReserve", SB.duration(quatron.reserve)} or "-")
end

-------------------------------------------------- Connected devices --------------------------------------------------

-- First product of a slot (item or fluid) --
local function slotProduct(slot)
	local recipe = slot ~= nil and slot.assemblerEnt ~= nil and slot.assemblerEnt.valid and DA.slotRecipePrototype(slot) or nil
	local product = recipe ~= nil and recipe.products[1] or nil
	return product ~= nil and (product.type == "item" or product.type == "fluid") and product or nil
end

-- Products change rarely and collecting them is slow: read them again only every 5 s --
local function cachedIcons(GUITable, obj, collect)
	GUITable.vars["DA.Icons"] = GUITable.vars["DA.Icons"] or {}
	local cache = GUITable.vars["DA.Icons"]
	local unit = obj.ent.unit_number
	if cache[unit] == nil or game.tick - cache[unit].tick >= 300 then cache[unit] = {tick=game.tick, icons=collect(obj)} end
	return cache[unit].icons
end

-- What a device works on, as icons: products of a Data Assembler/Process Line (at most 8) --
local function deviceIcons(obj)
	local icons, seen, more = {}, {}, 0
	for i = 1, obj.slots ~= nil and obj.slotCount ~= nil and obj:slotCount() or 0 do
		local product = slotProduct(obj.slots[i])
		if product ~= nil and seen[product.name] == nil then
			seen[product.name] = true
			if #icons < 8 then table.insert(icons, "[" .. product.type .. "=" .. product.name .. "]") else more = more + 1 end
		end
	end
	return table.concat(icons, " ") .. (more > 0 and " +" .. more or "")
end

-- What the devices of a hub make, to tell the hubs apart (at most 8) --
local function hubIcons(hub)
	local icons, seen, more = {}, {}, 0
	for _, obj in pairs(hub.objTable) do
		for i = 1, valid(obj) == true and obj.slots ~= nil and obj:slotCount() or 0 do
			local product = slotProduct(obj.slots[i])
			if product ~= nil and seen[product.name] == nil then
				seen[product.name] = true
				table.insert(icons, "[" .. product.type .. "=" .. product.name .. "]")
			end
		end
	end
	-- objTable has no fixed order --
	table.sort(icons)
	while #icons > 8 do table.remove(icons) more = more + 1 end
	return table.concat(icons, " ") .. (more > 0 and " +" .. more or "")
end

-- One row per device, sorted by kind and age. Built again only when devices or products change --
-- A terminal lists the hubs (Control Room: ports) of its level first --
function NAP:updateDevices(GUITable)
	local devices = {}
	local hubs = CN.isTerminal(self) and self:supplied() or {}
	for _, hub in ipairs(hubs) do table.insert(devices, {hub=true, obj=hub, name=hub.ent.name, icons=cachedIcons(GUITable, hub, hubIcons)}) end
	for unit, obj in pairs(self.objTable) do
		if valid(obj) == true and obj.ent ~= nil then table.insert(devices, {unit=unit, obj=obj, name=obj.ent.name, icons=cachedIcons(GUITable, obj, deviceIcons)}) end
	end
	table.sort(devices, function(a, b)
		if a.hub ~= b.hub then return a.hub == true end
		if a.name ~= b.name then return a.name < b.name end
		return a.obj.ent.unit_number < b.obj.ent.unit_number
	end)
	SB.setLabel(GUITable, "DA.DeviceCount", CN.isTerminal(self) and {"gui-description.TRMDeviceCount", #hubs, #devices - #hubs} or #devices > 0 and {"gui-description.NAPDeviceCount", #devices} or {"gui-description.NAPNoDevices"})

	local content = GUITable.vars.ConnectedStructuresTable
	local key = ""
	for _, device in ipairs(devices) do key = key .. device.obj.ent.unit_number .. device.icons .. ";" end
	if GUITable.vars["DA.DeviceKey"] ~= key then
		GUITable.vars["DA.DeviceKey"] = key
		content.clear()
		for i, device in ipairs(devices) do
			local ent = device.obj.ent
			local position = {"gui-description.NAPDevicePosition", ent.localised_name, math.floor(ent.position.x), math.floor(ent.position.y), ent.surface.localised_name or ent.surface.name}
			local card = GAPI.addFrame(GUITable, "", content, "vertical")
			card.style.top_margin = 2
			card.style.bottom_margin = 2
			card.style.left_padding = 6
			card.style.right_padding = 6
			card.style.width = 410
			local top = GAPI.addFlow(GUITable, "", card, "horizontal")
			top.style.horizontal_spacing = 10
			GAPI.addLabel(GUITable, "DA.DeviceName_" .. i, top, "", _mfWhite, position, true, "LabelFont2").style.maximal_width = 200
			if device.icons ~= "" then GAPI.addLabel(GUITable, "", top, device.icons, _mfWhite, position) end
			GAPI.addLabel(GUITable, "DA.DeviceInfo_" .. i, card, "", SB.grey, {device.hub and "gui-description.TRMHubTT" or "gui-description.NAPDeviceTT"}, true)
		end
	end

	for i, device in ipairs(devices) do
		if device.hub then self:updateHubRow(GUITable, i, device.obj) else self:updateDeviceRow(GUITable, i, device.obj) end
	end
end

-- Status, channels, traffic and Quatron of a hub in the list of the terminal --
function NAP:updateHubRow(GUITable, i, hub)
	local network, quatron = hub:networkStatus(), hub:quatronStatus()
	local worst = SB.worst(network, quatron)
	SB.setLabel(GUITable, "DA.DeviceName_" .. i, {"", SB.dot(worst.level), hub.ent.localised_name})
	local text = {"", {"gui-description.TRMHubDevices", table_size(hub.objTable)}, " · ", {"gui-description.NAPDeviceChannels", network.used .. " / " .. network.max}, " · ",
		{"gui-description.DAValInternal", Util.toRNumber(network.now)}, " · ", {"gui-description.NAPDeviceQuatron", Util.toRNumber(quatron.total)}}
	if network.port then text = {"", {"gui-description.NAPSumSlots", network.used .. " / " .. network.max}, " · ", {"gui-description.NAPDeviceQuatron", Util.toRNumber(quatron.total)}} end
	if worst.level == "warn" or worst.level == "bad" or network.level == "off" then text = worst.reason end
	SB.setLabel(GUITable, "DA.DeviceInfo_" .. i, text, worst.level == "good" and SB.grey or SB.levels[worst.level].color)
end

function NAP:updateDeviceRow(GUITable, i, obj)
	local state = CN.legacy() == false and CN.state(obj) or nil
	local level = (CN.legacy() or state ~= nil and state.online == true) and "good" or "bad"
	SB.setLabel(GUITable, "DA.DeviceName_" .. i, {"", SB.dot(level), obj.ent.localised_name})
	local info = {"", {"gui-description.NAPDeviceQuatron", Util.toRNumber(self:deviceQuatron(obj))}}
	if state ~= nil then
		table.insert(info, " · ")
		table.insert(info, {"gui-description.NAPDeviceChannels", (state.channels or 1) .. " / " .. (state.channelsWanted or 1)})
	end
	if CN.legacy() == false and obj.pocketUse ~= nil then
		table.insert(info, " · ")
		table.insert(info, {"gui-description.DAValInternal", Util.toRNumber(obj.pocketUse.units)})
	end
	SB.setLabel(GUITable, "DA.DeviceInfo_" .. i, info)
end
