-- SUPPLY BRIDGE OBJECT --
-- Provider chest for logistic robots, kept full from the Data Network: the player picks kinds and amounts
-- (wishes). Robots only see what really lies in a chest. What is not (or no longer) wanted goes back.
-- The way back from the robots is the Return Bridge (Auto Sorter in a storage chest, auto-sorter.lua).

local config = _mfNetworkConfig.bridge

SBR = {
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
	turn = 0,
	wishes = nil -- [row] = {name, quality, count, reason}
}

function SBR:new(object)
	if object == nil or object.last_user == nil then return end
	local t = setmetatable({}, {__index = SBR})
	t.ent = object
	t.player = object.last_user.name
	t.MF = getMF(t.player)
	t.entID = object.unit_number
	t.dataNetwork = t.MF.dataNetwork
	t.wishes = {}
	UpSys.addObj(t)
	return t
end

function SBR:rebuild(object)
	if object == nil then return end
	setmetatable(object, {__index = SBR})
end

function SBR:remove()
	UpSys.removeObj(self)
	if self.networkAccessPoint ~= nil and self.ent ~= nil and self.ent.valid == true then
		self.networkAccessPoint.objTable[self.ent.unit_number] = nil
	end
end

function SBR:valid()
	return self.ent ~= nil and self.ent.valid
end

-- Items or qualities of a removed mod --
function SBR:validate()
	for row, wish in pairs(self.wishes) do
		if prototypes.item[wish.name] == nil then self.wishes[row] = nil else wish.quality = IS.knownQuality(wish.quality) end
	end
end

function SBR:copySettings(obj)
	self.wishes = {}
	for row, wish in pairs(obj.wishes or {}) do self.wishes[row] = {name=wish.name, quality=wish.quality, count=wish.count} end
end

function SBR:settingsToBlueprintTags()
	local list = {}
	for row, wish in pairs(self.wishes) do table.insert(list, {row=row, name=wish.name, quality=wish.quality, count=wish.count}) end
	return {wishes=list}
end

function SBR:blueprintTagsToSettings(tags)
	self.wishes = {}
	for _, wish in pairs(tags["wishes"] or {}) do
		if prototypes.item[wish.name] ~= nil and wish.row <= config.wishes then
			self.wishes[wish.row] = {name=wish.name, quality=IS.knownQuality(wish.quality), count=wish.count}
		end
	end
end

function SBR:update()
	self.lastUpdate = game.tick
	if valid(self) == false then
		self:remove()
		return
	end
	CN.updateAccessPoint(self, true)
	self.active = CN.isPowered(self.networkAccessPoint) == true
	if self.active then self:exchange() end
end

-------------------------------------------------- Exchange --------------------------------------------------

function SBR:exchange()
	local pool, net, budget = SRT.pool(self)
	if pool == nil then return end
	local inv = self.ent.get_inventory(defines.inventory.chest)
	local function moved(count)
		net:spendItems(count)
		CN.addTransfer(self, count)
		budget = budget - count
	end

	-- Back into the network: everything above the wishes --
	local wanted = {}
	for _, wish in pairs(self.wishes) do
		local key = wish.name .. "|" .. wish.quality
		wanted[key] = (wanted[key] or 0) + wish.count
	end
	for _, entry in ipairs(IS.inventoryEntries(inv)) do
		local count = math.min(entry.count - (wanted[entry.name .. "|" .. entry.quality] or 0), budget)
		if count > 0 and pool:canAcceptItem(entry.name, count, entry.quality) then
			local removed, spoil = IS.takeFromInventory(inv, entry.name, entry.quality, count)
			local added = removed > 0 and pool:addItems(entry.name, removed, entry.quality, spoil) or 0
			if added < removed then inv.insert(IS.stackDef(entry.name, removed - added, entry.quality, spoil)) end
			moved(added)
		end
	end

	-- Another row starts every time: one wish can't take the whole bandwidth forever --
	self.turn = (self.turn or 0) + 1
	for i = 1, config.wishes do
		local wish = self.wishes[(self.turn + i) % config.wishes + 1]
		if wish ~= nil then
			wish.reason = nil
			local missing = wish.count - inv.get_item_count({name=wish.name, quality=wish.quality})
			if missing > 0 then
				local stock = pool:hasItem(wish.name, wish.quality)
				if wish.quality == IS.defaultQuality then stock = math.min(stock, pool:hasItem(wish.name) - pool:reserve(wish.name)) end
				local room = inv.get_insertable_count({name=wish.name, quality=wish.quality})
				if stock <= 0 then wish.reason = "SBRMissing" elseif room <= 0 then wish.reason = "SBRNoRoom" end
				local count = math.min(missing, stock, room, budget)
				if count > 0 then
					local removed, spoil = pool:getItem(wish.name, count, wish.quality)
					local inserted = removed > 0 and inv.insert(IS.stackDef(wish.name, removed, wish.quality, spoil)) or 0
					if inserted < removed then pool:returnItems(wish.name, removed - inserted, wish.quality, spoil) end
					moved(inserted)
				end
			end
		end
	end
end

-------------------------------------------------- Window --------------------------------------------------

local function withQuality() return script.feature_flags.quality == true end

function SBR:transferStatus(network)
	if network.level == "bad" then return {level="bad", reason=network.reason} end
	if CN.legacy() == false and network.coupled ~= true then return {level="bad", reason={"gui-description.MIFIOffline"}} end
	if next(self.wishes) == nil then return {level="off", reason={"gui-description.SBRNoWishes"}} end
	for row = 1, config.wishes do
		local wish = self.wishes[row]
		if wish ~= nil and wish.reason ~= nil then
			return {level="warn", reason={"gui-description." .. wish.reason, prototypes.item[wish.name].localised_name}}
		end
	end
	return {level="good", reason={"gui-description.SBRReady"}}
end

function SBR:createWindow(GUITable, mainFrame)
	mainFrame.clear()
	GUITable.vars.GUITitle.caption = {"entity-name.MFSupplyBridge"}
	local root = GAPI.addFlow(GUITable, "", mainFrame, "vertical")
	SB.addSummary(GUITable, root, {"Transfer", "Network", "Quatron"})
	local columns = GAPI.addFlow(GUITable, "", root, "horizontal")

	local settings = GAPI.addFrame(GUITable, "", columns, "vertical")
	settings.style = "MFFrame1"
	settings.style.vertically_stretchable = true
	settings.style.minimal_width = 290
	settings.style.left_padding = 6
	settings.style.right_padding = 6
	settings.style.right_margin = 3
	GAPI.addSubtitle(GUITable, "", settings, {"gui-description.SBRWishes"})
	local rows = GAPI.addTable(GUITable, "", settings, 3)
	rows.style.horizontal_spacing = 8
	for row = 1, config.wishes do
		local tags = {ID=self.ent.unit_number, row=row}
		GAPI.addFilter(GUITable, "SBR.Item" .. row, rows, {"gui-description.SBRItemTT"}, true, withQuality() and "item-with-quality" or "item", 32, tags)
		local field = GAPI.addTextField(GUITable, "SBR.Count" .. row, rows, "", {"gui-description.SBRCountTT"}, true, true, false, false, false, tags)
		field.style.width = 70
		GAPI.addLabel(GUITable, "SBR.Stock" .. row, rows, "", _mfWhite, nil, true)
	end
	GAPI.addSimpleButton(GUITable, "SBR.OpenInv", settings, {"gui-description.OpenInventory"}, "", false, {ID=self.ent.unit_number}).style.top_margin = 6
	DN.addNetworkSelectors(GUITable, settings, self)

	local status = GAPI.addFrame(GUITable, "", columns, "vertical")
	status.style = "MFFrame1"
	status.style.vertically_stretchable = true
	status.style.minimal_width = 440
	status.style.left_padding = 3
	status.style.right_padding = 3
	status.style.bottom_padding = 6
	GAPI.addSubtitle(GUITable, "", status, {"gui-description.PLTabNetwork"})
	SB.addBlock(GUITable, status, "Transfer", {{"Slots", true}, {"Moved", true}})
	SB.addBlock(GUITable, status, "Network", {{"Uplink", true}})
	SB.addBlock(GUITable, status, "Quatron", {{"Charge", true}, {"Purity"}, {"OwnQuatron"}, {"APQuatron"}, {"Reserve"}})
	self:showWishes(GUITable)
end

-- Write the wishes into the fields --
function SBR:showWishes(GUITable)
	for row = 1, config.wishes do
		local wish = self.wishes[row]
		local button, field = GUITable.vars["SBR.Item" .. row], GUITable.vars["SBR.Count" .. row]
		if button ~= nil and button.valid then
			button.elem_value = wish ~= nil and (withQuality() and {name=wish.name, quality=wish.quality} or wish.name) or nil
		end
		if field ~= nil and field.valid then
			field.text = wish ~= nil and tostring(wish.count) or ""
			field.enabled = wish ~= nil
		end
	end
end

function SBR:getTooltipInfos(GUITable, mainFrame, justCreated)
	if justCreated == true then self:createWindow(GUITable, mainFrame) end
	local network, quatron = SB.readDevice({}, self), SB.deviceQuatron(self)
	local transfer = self:transferStatus(network)
	SB.setState(GUITable, "Transfer", transfer, transfer.reason)
	SB.setNetworkState(GUITable, network)
	SB.setState(GUITable, "Quatron", quatron, {"gui-description.DASumQuatron", Util.toRNumber(quatron.charge)})
	local inv = self.ent.get_inventory(defines.inventory.chest)
	local used = #inv - inv.count_empty_stacks(true)
	SB.setRow(GUITable, "Slots", used .. " / " .. #inv, used / #inv, used >= #inv and "warn" or "good")
	SB.showRow(GUITable, "Moved", CN.legacy() == false)
	SB.setRow(GUITable, "Moved", {"gui-description.MIFIValMoved", Util.toRNumber(network.now), Util.toRNumber(network.bandwidth)}, network.bandwidth > 0 and network.now / network.bandwidth or 0)
	SB.setUplinkRow(GUITable, network)
	SB.setQuatronRows(GUITable, quatron)
	for row = 1, config.wishes do
		local wish = self.wishes[row]
		if wish == nil then
			SB.setLabel(GUITable, "SBR.Stock" .. row, "", nil, "")
		else
			local name = prototypes.item[wish.name].localised_name
			local count = inv.get_item_count({name=wish.name, quality=wish.quality})
			SB.setLabel(GUITable, "SBR.Stock" .. row, {"gui-description.SBRStock", Util.toRNumber(count), Util.toRNumber(self.dataNetwork:hasItem(wish.name, wish.quality))},
				wish.reason ~= nil and _mfYellow or _mfWhite, wish.reason ~= nil and {"gui-description." .. wish.reason, name} or name)
		end
	end
end

function SBR.interaction(event, player, MFPlayer)
	local element = event.element
	local obj = storage.supplyBridgeTable[element.tags.ID]
	if valid(obj) == false then return end
	if element.name == "SBR.OpenInv" then
		player.opened = obj.ent
		return
	end
	local row = element.tags.row
	if row == nil then return end
	-- A click also arrives here, only a changed value counts --
	if event.name == defines.events.on_gui_click then return end
	if string.sub(element.name, 1, 8) == "SBR.Item" then
		local value = element.elem_value
		local name = type(value) == "table" and value.name or value
		if name == nil then
			obj.wishes[row] = nil
		else
			local old = obj.wishes[row]
			local count = old ~= nil and old.name == name and old.count or prototypes.item[name].stack_size
			obj.wishes[row] = {name=name, quality=IS.quality(type(value) == "table" and value.quality or nil), count=count}
		end
		local window = MFPlayer.GUI[_mfGUIName.TooltipGUI]
		if window ~= nil and window.vars ~= nil then obj:showWishes(window) end
	elseif obj.wishes[row] ~= nil then
		obj.wishes[row].count = math.min(tonumber(element.text) or 0, config.maxCount)
	end
end
