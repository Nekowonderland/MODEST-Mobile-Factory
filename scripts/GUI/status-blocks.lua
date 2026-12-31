-- STATUS BLOCKS --
-- Parts shared by the windows of the network buildings (Data Assembler, Process Line, Access
-- Points, hubs, terminal): a summary line on top and blocks "title + status, name | value | bar".
-- Create the elements once, then only write into them (GUITable.vars), so nothing jumps.
-- Locale keys: DABlock<name>, DARow<row>, DARow<row>TT

SB = {}

SB.grey = {170, 170, 170}

-- Status levels: picture + text color --
SB.levels = {
	good = {img="utility/status_working", color=_mfGreen},
	warn = {img="utility/status_yellow", color=_mfYellow},
	bad = {img="utility/status_not_working", color=_mfRed},
	off = {img="utility/status_inactive", color=SB.grey}
}

function SB.dot(level) return "[img=" .. SB.levels[level].img .. "] " end

-- 38 M + W = 38 MW, 500 + W = 500 W --
function SB.unit(number, name)
	local text = Util.toRNumber(number)
	return text .. (number < 1000 and " " or "") .. name
end

function SB.percent(value) return math.floor(value * 100 + 0.5) .. " %" end

function SB.duration(seconds)
	if seconds < 90 then return {"gui-description.DATimeSeconds", math.floor(seconds)} end
	if seconds < 5400 then return {"gui-description.DATimeMinutes", math.floor(seconds / 60 + 0.5)} end
	return {"gui-description.DATimeHours", math.floor(seconds / 3600 + 0.5)}
end

function SB.setLabel(GUITable, name, caption, color, tooltip)
	local label = GUITable.vars[name]
	if label == nil or label.valid == false then return end
	label.caption = caption
	if color ~= nil then label.style.font_color = color end
	if tooltip ~= nil then label.tooltip = tooltip end
end

-- Line on top of the window, one entry per name (filled by SB.setState) --
function SB.addSummary(GUITable, parent, names)
	local summary = GAPI.addFrame(GUITable, "", parent, "horizontal")
	summary.style = "MFFrame1"
	summary.style.horizontally_stretchable = true
	summary.style.padding = 4
	summary.style.left_padding = 10
	for _, name in ipairs(names) do
		local label = GAPI.addLabel(GUITable, "DA.Sum" .. name, summary, "", _mfWhite, nil, true)
		label.style.minimal_width = 230
		label.style.maximal_width = 330
	end
end

-- Write info.level + info.reason into the title of a block and text into the summary line --
function SB.setState(GUITable, name, info, text)
	local color = SB.levels[info.level].color
	SB.setLabel(GUITable, "DA.State" .. name, {"", SB.dot(info.level), info.reason}, color, info.reason)
	SB.setLabel(GUITable, "DA.Sum" .. name, {"", SB.dot(info.level), text}, info.level == "good" and _mfWhite or color, info.reason)
end

-- The entry with the worst level, the first one wins a tie --
function SB.worst(...)
	local rank, worst = {off=0, good=0, warn=1, bad=2}, nil
	for _, info in ipairs({...}) do
		if worst == nil or rank[info.level] > rank[worst.level] then worst = info end
	end
	return worst
end

-- Block: title with the status on the right, below it a table "name | value" --
-- rows: {name, bar} in fixed order, the values are filled by SB.setRow --
function SB.addBlock(GUITable, parent, name, rows)
	local header = GAPI.addFrame(GUITable, "", parent, "horizontal")
	header.style.top_margin = 4
	header.style.left_padding = 6
	header.style.right_padding = 6
	header.style.vertical_align = "center"
	GAPI.addLabel(GUITable, "", header, {"gui-description.DABlock" .. name}, nil, nil, false, nil, _mfLabelType.yellowTitle).style.right_margin = 12
	local state = GAPI.addLabel(GUITable, "DA.State" .. name, header, "", _mfWhite, nil, true)
	state.style.maximal_width = 300
	local content = GAPI.addTable(GUITable, "", parent, 2)
	content.style.left_margin = 6
	content.style.horizontal_spacing = 12
	content.style.vertical_spacing = 2
	for _, row in ipairs(rows) do
		local key = "DA.Row" .. row[1]
		local title = GAPI.addLabel(GUITable, key .. "Title", content, {"gui-description.DARow" .. row[1]}, SB.grey, {"gui-description.DARow" .. row[1] .. "TT"}, true)
		title.style.minimal_width = 115
		local value = GAPI.addFlow(GUITable, key .. "Flow", content, "horizontal", true)
		value.style.vertical_align = "center"
		value.style.horizontal_spacing = 8
		if row[2] then GAPI.addProgressBar(GUITable, key .. "Bar", value, "", "", true, _mfGreen, 0, 110) end
		local label = GAPI.addLabel(GUITable, key, value, "", _mfWhite, nil, true)
		label.style.single_line = false
		label.style.maximal_width = row[2] and 180 or 300
	end
	return content
end

-- value (0..1) and level only for rows with a bar --
function SB.setRow(GUITable, name, caption, value, level, tooltip)
	SB.setLabel(GUITable, "DA.Row" .. name, caption, nil, tooltip)
	local bar = GUITable.vars["DA.Row" .. name .. "Bar"]
	if bar ~= nil and bar.valid then
		bar.value = math.max(0, math.min(1, value or 0))
		bar.style.color = SB.levels[level or "good"].color
	end
end

function SB.showRow(GUITable, name, visible)
	for _, part in pairs({"Title", "Flow"}) do
		local element = GUITable.vars["DA.Row" .. name .. part]
		if element ~= nil and element.valid then element.visible = visible end
	end
end

-------------------------------------------------- Devices on the cable network --------------------------------------------------

-- Connection of a device: online, level, reason, now + bandwidth (items/s), channels and the --
-- connection of its Access Point (uplink, uplinkUsage in %) --
function SB.readDevice(info, obj)
	info.level, info.reason = "good", {"gui-description.DAStatusOnline"}
	info.now, info.bandwidth, info.channels = 0, 0, 0
	if CN.legacy() then
		if valid(obj.networkAccessPoint) == false then info.level, info.reason = "bad", {"gui-description.NotLinked"} end
		return info
	end
	local state = CN.state(obj)
	if state == nil or state.online ~= true then
		info.level, info.reason = "bad", CN.deviceText(obj.ent.unit_number)
		return info
	end
	local ap = CN.getAP(state.ap)
	info.online = true
	info.now = obj.pocketUse ~= nil and obj.pocketUse.units or 0
	info.channels = state.channels or 1
	info.bandwidth = (state.bandwidth or 0) * CN.apFactor(ap)
	if ap == nil then return info end
	info.coupled = CN.isCoupled(ap)
	-- Shared with all other devices of this Access Point --
	if info.coupled and CN.isPort(ap) == false and CN.isTerminal(ap) == false then
		info.uplink, info.uplinkUsage = CN.uplinkBandwidth(ap), ap:uplinkUsage()
		info.remote = CN.remoteLink(ap)
	end
	if info.coupled == false then
		info.level, info.reason = "warn", {"gui-description.MFNetLocalOnly"}
	elseif ap.starved == true or EI.energy(ap) <= 0 then
		info.level, info.reason = "warn", {"gui-description.MFNetStarved"}
	elseif info.remote ~= nil and info.remote:usage() >= 95 then
		info.level, info.reason, info.uplinkFull = "warn", {"gui-description.IPUFull"}, true
	elseif info.uplinkUsage ~= nil and info.uplinkUsage >= 95 then
		info.level, info.reason, info.uplinkFull = "warn", {"gui-description.DAStatusUplinkFull"}, true
	end
	return info
end

-- Quatron of the Access Point and what the device takes from it (per second) --
function SB.deviceQuatron(obj)
	local info = {level="bad", reason={"gui-description.NotLinked"}, charge=0, capacity=0, purity=1, upkeep=0, transfer=0, total=0}
	local ap = obj.networkAccessPoint
	if valid(ap) == false then return info end
	info.charge, info.capacity, info.purity = EI.energy(ap), EI.maxEnergy(ap) or 0, EI.energyLevel(ap) or 1
	info.total = ap.totalConsumption or 0
	if CN.legacy() then
		info.upkeep = obj.consumption or 0
	elseif obj.pocketUse ~= nil then
		-- A higher purity makes everything cheaper, see NAP:updateTotalConsumption --
		local divisor = info.purity ^ _mfNetworkConfig.quatronCostPower
		info.upkeep, info.transfer = obj.pocketUse.upkeep / divisor, obj.pocketUse.transfer / divisor
	end
	if info.total > 0 then info.reserve = info.charge / info.total end
	if info.charge <= 0 then
		info.reason = {"gui-description.DAStatusEmpty"}
	elseif info.capacity > 0 and info.charge < info.capacity * 0.2 then
		info.level, info.reason = "warn", {"gui-description.DAStatusLow"}
	else
		info.level, info.reason = "good", {"gui-description.DAStatusOK"}
	end
	return info
end

function SB.setNetworkState(GUITable, network)
	local short = {"gui-description.DASumNetwork", Util.toRNumber(network.now), Util.toRNumber(network.bandwidth)}
	if CN.legacy() or network.online ~= true then short = {"", {"gui-description.DABlockNetwork"}, ": ", network.reason} end
	SB.setState(GUITable, "Network", network, short)
end

function SB.setUplinkRow(GUITable, network)
	SB.showRow(GUITable, "Uplink", network.uplink ~= nil)
	if network.uplink == nil then return end
	SB.setRow(GUITable, "Uplink", {"gui-description.DAValUplink", NAP.usageText(network.uplinkUsage), Util.toRNumber(network.uplink)}, network.uplinkUsage / 100, network.uplinkUsage >= 95 and "warn" or "good")
end

-- Rows Charge, Purity, OwnQuatron, APQuatron and Reserve --
function SB.setQuatronRows(GUITable, quatron)
	local rate = Util.toRNumber
	SB.setRow(GUITable, "Charge", rate(quatron.charge) .. " / " .. rate(quatron.capacity), quatron.capacity > 0 and quatron.charge / quatron.capacity or 0, quatron.level)
	SB.setRow(GUITable, "Purity", string.format("%.3f", quatron.purity))
	SB.setRow(GUITable, "OwnQuatron", {"gui-description.DAValOwnQuatron", rate(quatron.upkeep + quatron.transfer), rate(quatron.upkeep), rate(quatron.transfer)})
	SB.setRow(GUITable, "APQuatron", {"gui-description.DAValAPQuatron", rate(quatron.total)})
	SB.setRow(GUITable, "Reserve", quatron.reserve ~= nil and {"gui-description.DAValReserve", SB.duration(quatron.reserve)} or "-")
end

-------------------------------------------------- Electric network --------------------------------------------------

-- Fill info with the state of a LuaElectricNetwork, in W and J (flow_last_tick is per tick) --
function SB.readPower(info, network)
	local flow = network.flow_last_tick
	info.demand = (flow.primary_demand + flow.secondary_demand) * 60
	info.production = (flow.primary_output + flow.secondary_output + flow.solar_output) * 60
	info.accumulators, info.accumulatorCapacity = flow.accumulator_energy, flow.accumulator_capacity
	info.satisfaction = info.demand > 0 and math.min(1, flow.consumption_satisfaction) or 1
	-- The accumulators cover what the generators don't deliver --
	if info.accumulators > 0 and info.demand > info.production then info.reserve = info.accumulators / (info.demand - info.production) end
end

-- Level and reason out of satisfaction and reserve --
function SB.ratePower(info)
	if info.satisfaction <= 0.001 then
		info.level, info.reason = "bad", {"gui-description.DAStatusNoPower"}
	elseif info.satisfaction < 0.995 then
		info.level = info.satisfaction < 0.5 and "bad" or "warn"
		info.reason = {"gui-description.DAStatusLowPower", SB.percent(info.satisfaction)}
	elseif info.reserve ~= nil and info.reserve < 300 then
		info.level, info.reason = "warn", {"gui-description.DAStatusAccumulators", SB.duration(info.reserve)}
	end
end

-- Rows Supply, NetEnergy and Accumulators --
function SB.setPowerRows(GUITable, info)
	SB.setRow(GUITable, "Supply", SB.percent(info.satisfaction), info.satisfaction, info.level)
	SB.setRow(GUITable, "NetEnergy", info.linked and {"gui-description.DAValNetEnergy", SB.unit(info.demand, "W"), SB.unit(info.production, "W")} or "-")
	local stored = info.accumulatorCapacity or 0
	if stored <= 0 then
		SB.setRow(GUITable, "Accumulators", "-", 0)
	else
		local text = SB.unit(info.accumulators, "J") .. " / " .. SB.unit(stored, "J")
		SB.setRow(GUITable, "Accumulators", info.reserve ~= nil and {"gui-description.DAValEmptyIn", text, SB.duration(info.reserve)} or text, info.accumulators / stored)
	end
end

-------------------------------------------------- Flow of a storage --------------------------------------------------

-- Items or fluid per second in and out, smoothed over some updates. The storage only counts --
-- obj.movedIn / obj.movedOut, this is called once per update of the storage --
function SB.updateFlow(obj)
	local seconds = (game.tick - (obj.flowTick or game.tick)) / 60
	obj.flowTick = game.tick
	if seconds > 0 then
		local weight = math.min(1, seconds / 8)
		for flow, moved in pairs({flowIn="movedIn", flowOut="movedOut"}) do
			local value = (obj[flow] or 0) * (1 - weight) + (obj[moved] or 0) / seconds * weight
			obj[flow] = value >= 0.01 and value or 0
		end
	end
	obj.movedIn, obj.movedOut = 0, 0
end
