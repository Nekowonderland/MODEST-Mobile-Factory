-- AUTO SORTER OBJECT --
-- Chest with several slots: everything inside is sorted into the Data Network once per second.
--   auto:     matching Deep Storages first, the rest into the Internal Inventory
--   deep:     only Deep Storages with a matching filter
--   internal: only the Internal Inventory
-- Also the Return Bridge (MFReturnBridge): the same in a storage chest that logistic robots fill.
-- An item without a target stays inside and never holds up the others. Quatron: transfer like every
-- device plus sortPerItem (_mfNetworkConfig.pocket.devices.MFAutoSorter), billed to the Access Point.

local config = _mfNetworkConfig.sorter
local modes = {"auto", "deep", "internal"}

SRT = {
	ent = nil,
	player = "",
	MF = nil,
	entID = 0,
	stateSprite = 0,
	active = false,
	consumption = _mfMIQuatronDrainPerUpdate,
	updateTick = 60,
	lastUpdate = 0,
	dataNetwork = nil,
	networkAccessPoint = nil,
	mode = "auto",
	turn = 0,
	blocked = nil -- list of {name, quality, count, reason}
}

function SRT:new(object)
	if object == nil or object.last_user == nil then return end
	local t = setmetatable({}, {__index = SRT})
	t.ent = object
	t.player = object.last_user.name
	t.MF = getMF(t.player)
	t.entID = object.unit_number
	t.dataNetwork = t.MF.dataNetwork
	t.blocked = {}
	t:drawState()
	UpSys.addObj(t)
	return t
end

function SRT:rebuild(object)
	if object == nil then return end
	setmetatable(object, {__index = SRT})
end

function SRT:remove()
	rendering_destroy(self.stateSprite)
	UpSys.removeObj(self)
	if self.networkAccessPoint ~= nil and self.ent ~= nil and self.ent.valid == true then
		self.networkAccessPoint.objTable[self.ent.unit_number] = nil
	end
end

function SRT:valid()
	return self.ent ~= nil and self.ent.valid
end

function SRT:setMode(mode)
	for _, name in ipairs(modes) do if name == mode then self.mode = mode end end
end

function SRT:copySettings(obj) self:setMode(obj.mode) end
function SRT:settingsToBlueprintTags() return {mode=self.mode} end
function SRT:blueprintTagsToSettings(tags) self:setMode(tags["mode"]) end

function SRT:validate()
	-- Filled again with the next update, may name items of a removed mod --
	self.blocked = {}
end

function SRT:drawState()
	rendering_destroy(self.stateSprite)
	if self.ent.name ~= "MFAutoSorter" then return end
	self.stateSprite = rendering.draw_sprite{sprite=self.active and "MatterInteractorSprite2" or "MatterInteractorSprite1", target=self.ent, surface=self.ent.surface, render_layer=131}
end

function SRT:setActive(set)
	if self.active == set and (rendering_is_valid(self.stateSprite) or self.ent.name ~= "MFAutoSorter") then return end
	self.active = set
	self:drawState()
end

function SRT:update()
	self.lastUpdate = game.tick
	if valid(self) == false then
		self:remove()
		return
	end
	-- The storages are only reachable through the pool --
	CN.updateAccessPoint(self, true)
	self:setActive(CN.isPowered(self.networkAccessPoint) == true)
	if self.active then self:sortInventory() end
end

-------------------------------------------------- Sorting --------------------------------------------------

-- The Data Network behind the connection and the items that may go there now, nil = not connected --
function SRT:pool()
	local net = CN.view(self)
	if net == nil then return nil end
	if CN.legacy() then return net, net, math.huge end
	if net.coupled ~= true then return nil end
	return net.dn, net, math.max(0, math.min(net:itemBudget(), net:uplinkBudget()))
end

-- How many of an item fit into the targets of the mode, or 0 and the reason --
function SRT:room(pool, name, quality)
	local room, deep, reason = 0, false, nil
	if self.mode ~= "internal" then
		for _, storage in pairs(pool:getDSRs(name)) do
			deep = true
			local space = storage:availableSpace()
			if space > 0 and storage:canAccept(name, 1, quality) then room = room + space end
		end
		reason = deep and "SRTDeepFull" or "SRTNoStorage"
	end
	if self.mode ~= "deep" then
		room = room + math.max(0, pool.invObj:remCap())
		reason = "SRTInternalFull"
	end
	return room, room <= 0 and reason or nil
end

function SRT:store(pool, name, count, quality, spoil)
	if self.mode == "auto" then return pool:addItems(name, count, quality, spoil) end
	if self.mode == "internal" then return pool.invObj:addItem(name, count, quality, spoil) end
	local left = count
	for _, storage in pairs(pool:getDSRs(name)) do
		local space = math.min(left, storage:availableSpace())
		if space > 0 and storage:canAccept(name, space, quality) then left = left - storage:addItem(name, space, quality, spoil) end
		if left <= 0 then break end
	end
	return count - left
end

function SRT:sortInventory()
	local pool, net, budget = self:pool()
	if pool == nil then return end
	local inv = self.ent.get_inventory(defines.inventory.chest)

	-- Stacks of the same item and quality together. With data of their own (blueprints, armor with a --
	-- grid, ...) they can't be stored --
	local groups, index = {}, {}
	for i = 1, #inv do
		local stack = inv[i]
		if stack.valid_for_read then
			local quality, plain = IS.quality(stack.quality), IS.isPlainStack(stack)
			local key = stack.name .. "|" .. quality .. "|" .. tostring(plain)
			if index[key] == nil then
				index[key] = {name=stack.name, quality=quality, count=0, stacks=0, plain=plain}
				table.insert(groups, index[key])
			end
			index[key].count = index[key].count + stack.count
			index[key].stacks = index[key].stacks + 1
		end
	end

	-- Another item starts every time: a single one can't take the whole bandwidth forever --
	self.turn = (self.turn or 0) + 1
	self.blocked = {}
	local blockedStacks = 0
	for i = 1, #groups do
		local group = groups[(self.turn + i) % #groups + 1]
		local room, reason = 0, "SRTOwnData"
		if group.plain then room, reason = self:room(pool, group.name, group.quality) end
		if reason ~= nil then
			table.insert(self.blocked, {name=group.name, quality=group.quality, count=group.count, reason=reason})
			blockedStacks = blockedStacks + group.stacks
		else
			local count = math.min(group.count, room, budget)
			if count > 0 then
				local removed, spoil = IS.takeFromInventory(inv, group.name, group.quality, count)
				local added = removed > 0 and self:store(pool, group.name, removed, group.quality, spoil) or 0
				if removed > added then inv.insert(IS.stackDef(group.name, removed - added, group.quality, spoil)) end
				net:spendItems(added)
				CN.addTransfer(self, added)
				budget = budget - added
			end
		end
	end
	table.sort(self.blocked, function(a, b)
		if a.count ~= b.count then return a.count > b.count end
		return a.name .. a.quality < b.name .. b.quality
	end)
	self:keepFree(inv, pool, blockedStacks)
end

-- Nearly full of items without a target: the last slots only take items that have one. A slot knows --
-- one item, so the choice changes every second --
function SRT:keepFree(inv, pool, blockedStacks)
	-- Storage chests have no slot filters --
	if inv.supports_filters() == false then return end
	local first = #inv - config.freeSlots + 1
	local wanted = {}
	if blockedStacks >= first - 1 then
		for _, storage in pairs(self.mode ~= "internal" and pool.DSRTable or {}) do
			if valid(storage) and storage.filter ~= nil and storage:availableSpace() > 0 and storage:canAccept(storage.filter, 1, nil) then table.insert(wanted, storage.filter) end
		end
		table.sort(wanted)
		for i = 1, first - 1 do
			if inv[i].valid_for_read == false then inv.sort_and_merge() break end
		end
	end
	for i = first, #inv do
		if #wanted == 0 then
			if inv.get_filter(i) ~= nil then inv.set_filter(i, nil) end
		elseif inv[i].valid_for_read == false then
			inv.set_filter(i, {name=wanted[(self.turn * config.freeSlots + i) % #wanted + 1]})
		end
	end
end

-------------------------------------------------- Window --------------------------------------------------

local blockedLines = 6

local function itemText(entry)
	local name = prototypes.item[entry.name] ~= nil and prototypes.item[entry.name].localised_name or entry.name
	return {"", IS.richText(entry.name, entry.quality), " ", name}
end

function SRT:transferStatus(network)
	if network.level == "bad" then return {level="bad", reason=network.reason} end
	if CN.legacy() == false and network.coupled ~= true then return {level="bad", reason={"gui-description.MIFIOffline"}} end
	local blocked = self.blocked or {}
	if #blocked > 0 then return {level="warn", reason={"gui-description.SRTBlocked", #blocked}} end
	if self.ent.get_inventory(defines.inventory.chest).is_empty() then return {level="off", reason={"gui-description.SRTEmpty"}} end
	return {level="good", reason={"gui-description.SRTSorting"}}
end

function SRT:createWindow(GUITable, mainFrame)
	mainFrame.clear()
	GUITable.vars.GUITitle.caption = {"entity-name." .. self.ent.name}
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
	GAPI.addLabel(GUITable, "", settings, {"gui-description.SRTMode"}, nil, {"gui-description.SRTModeTT"}, false, nil, _mfLabelType.yellowTitle)
	local items, selected = {}, 1
	for i, mode in ipairs(modes) do
		items[i] = {"gui-description.SRTMode_" .. mode}
		if mode == self.mode then selected = i end
	end
	local dropDown = GAPI.addDropDown(GUITable, "SRT.ModeDD", settings, items, selected, false, {"gui-description.SRTModeTT"}, {ID=self.ent.unit_number})
	dropDown.style.width = 255
	GAPI.addSimpleButton(GUITable, "SRT.OpenInv", settings, {"gui-description.OpenInventory"}, "", false, {ID=self.ent.unit_number}).style.top_margin = 6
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
	-- What stays inside and why: fixed lines, so the window doesn't jump --
	for i = 1, blockedLines + 1 do
		local label = GAPI.addLabel(GUITable, "SRT.Blocked" .. i, status, "", _mfYellow, nil, true)
		label.style.left_margin = 8
		label.style.maximal_width = 425
		label.visible = false
	end
	SB.addBlock(GUITable, status, "Network", {{"Uplink", true}})
	SB.addBlock(GUITable, status, "Quatron", {{"Charge", true}, {"Purity"}, {"OwnQuatron"}, {"APQuatron"}, {"Reserve"}})
end

function SRT:getTooltipInfos(GUITable, mainFrame, justCreated)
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

	local blocked = self.blocked or {}
	for i = 1, blockedLines + 1 do
		local label = GUITable.vars["SRT.Blocked" .. i]
		if label ~= nil and label.valid then
			local entry = blocked[i]
			label.visible = entry ~= nil
			if entry ~= nil and i <= blockedLines then
				label.caption = {"gui-description.SRTBlockedLine", itemText(entry), Util.toRNumber(entry.count), {"gui-description." .. entry.reason}}
				label.tooltip = label.caption
			elseif entry ~= nil then
				label.caption = {"gui-description.SRTBlockedMore", #blocked - blockedLines}
				label.tooltip = ""
			end
		end
	end
end

function SRT.interaction(event, player)
	local obj = storage.autoSorterTable[event.element.tags.ID]
	if valid(obj) == false then return end
	if event.element.name == "SRT.OpenInv" then
		player.opened = obj.ent
	elseif event.element.name == "SRT.ModeDD" then
		obj:setMode(modes[event.element.selected_index])
		-- Reasons of the old mode --
		obj.blocked = {}
	end
end
