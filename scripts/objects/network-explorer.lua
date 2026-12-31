-- NETWORK EXPLORER OBJECT --

-- Create the Network Explorer base object --
NE = {
	ent = nil,
	player = "",
	MF = nil,
	entID = 0,
	stateSprite = 0,
	active = false,
	consumption = _mfNEQuatronDrainPerUpdate,
	updateTick = 60,
	lastUpdate = 0,
	dataNetwork = nil,
	networkAccessPoint = nil
}

-- Constructor --
function NE:new(object)
	if object == nil then return end
	local t = {}
	local mt = {}
	setmetatable(t, mt)
	mt.__index = NE
	t.ent = object
	if object.last_user == nil then return end
	t.player = object.last_user.name
	t.MF = getMF(t.player)
	t.entID = object.unit_number
	t.dataNetwork = t.MF.dataNetwork
	-- Draw the state Sprite --
	t.stateSprite = rendering.draw_sprite{sprite="NetworkExplorerSprite1", target=object, surface=object.surface, render_layer=131}
	UpSys.addObj(t)
	return t
end

-- Reconstructor --
function NE:rebuild(object)
	if object == nil then return end
	local mt = {}
	mt.__index = NE
	setmetatable(object, mt)
end

-- Destructor --
function NE:remove()
	-- Destroy the Sprites --
	rendering_destroy(self.stateSprite)
	-- Remove from the Update System --
	UpSys.removeObj(self)
	-- Remove from the Network Access Point --
	if self.networkAccessPoint ~= nil and self.ent ~= nil and self.ent.valid == true then
		self.networkAccessPoint.objTable[self.ent.unit_number] = nil
	end
end

-- Is valid --
function NE:valid()
	if self.ent ~= nil and self.ent.valid then return true end
	return false
end

-- Update --
function NE:update()
	-- Set the lastUpdate variable --
	self.lastUpdate = game.tick
	
	-- Check the Validity --
	if valid(self) == false then
		self:remove()
		return
	end

    -- Try to find a Network Access Point if needed (the Network Explorer browses the pool) --
	CN.updateAccessPoint(self, true)

	-- Set Active or Not --
	if CN.isPowered(self.networkAccessPoint) then
		self:setActive(true)
	else
		self:setActive(false)
    end

    -- Stop if not active --
    if self.active == false then return end

end

-- Tooltip Infos --
function NE:getTooltipInfos(GUITable, mainFrame, justCreated)

	-- Get the MFPlayer --
	local MFPlayer = GUITable.MFPlayer

	-- Create the Data Network Frame --
	DN.addDataNetworkFrame(GUITable, mainFrame, self, justCreated)

	if justCreated == true then

		-- Set the GUI Title --
		GUITable.vars.GUITitle.caption = {"gui-description.NetworkExplorer"}

		-- Set the Main Frame Height --
		mainFrame.style.height = 450

		-- Get all Locals --
		self:getLocals(GUITable, MFPlayer)

		-- Create the Network Inventory Frame --
		local inventoryFrame = GAPI.addFrame(GUITable, "InventoryFrame", mainFrame, "vertical", true)
		inventoryFrame.style = "MFFrame1"
		inventoryFrame.style.vertically_stretchable = true
		inventoryFrame.style.left_padding = 3
		inventoryFrame.style.right_padding = 3
		inventoryFrame.style.left_margin = 3
		inventoryFrame.style.right_margin = 3

		-- Add the Title --
		GAPI.addSubtitle(GUITable, "", inventoryFrame, {"gui-description.NetworkInventory"})

		-- Create the Network Inventory Scroll Pane --
		local inventoryScrollPane = GAPI.addScrollPane(GUITable, "InventoryScrollPane", inventoryFrame, 500, true)
		inventoryScrollPane.style = "MF_Inventory_scroll_pan"
		inventoryScrollPane.style.minimal_width = 308
		inventoryScrollPane.style.vertically_stretchable = true
		inventoryScrollPane.style.bottom_margin = 3

		-- Create the Player Inventory Frame --
		local playerInventoryFrame = GAPI.addFrame(GUITable, "PlayerInventoryFrame", mainFrame, "vertical", true)
		playerInventoryFrame.style = "MFFrame1"
		playerInventoryFrame.style.vertically_stretchable = true
		playerInventoryFrame.style.left_padding = 3
		playerInventoryFrame.style.right_padding = 3
		playerInventoryFrame.style.right_margin = 3

		-- Add the Title --
		GAPI.addSubtitle(GUITable, "", playerInventoryFrame, {"gui-description.PlayerInventory"})

		-- Create the Player Inventory Scroll Pane --
		local playerInventoryScrollPane = GAPI.addScrollPane(GUITable, "PlayerInventoryScrollPane", playerInventoryFrame, 500, true)
		playerInventoryScrollPane.style = "MF_Inventory_scroll_pan"
		playerInventoryScrollPane.style.minimal_width = 308
		playerInventoryScrollPane.style.vertically_stretchable = true
		playerInventoryScrollPane.style.bottom_margin = 3

		-- Create the Information Frame --
		local informationFrame = GAPI.addFrame(GUITable, "InformationFrame", mainFrame, "vertical", true)
		informationFrame.style = "MFFrame1"
		informationFrame.style.vertically_stretchable = true
		informationFrame.style.left_padding = 3
		informationFrame.style.right_padding = 3
		informationFrame.style.right_margin = 3
		informationFrame.style.minimal_width = 200

		-- Add the Title --
		GAPI.addSubtitle(GUITable, "", informationFrame, {"gui-description.Information"})

		-- Create the Search Flow --
		local searchFlow = GAPI.addFlow(GUITable, "", informationFrame, "horizontal")
		searchFlow.style.vertical_align = "center"
		
		-- Create the Search Label --
		GAPI.addLabel(GUITable, "Label", searchFlow, {"", {"gui-description.NEItemSearchText"}, ": "}, nil, {"gui-description.NEItemSearchTextTT"}, false, nil, _mfLabelType.yellowTitle)
		
		-- Create the Search TextField
		local textField = GAPI.addTextField(GUITable, "N.E.SearchTextField", searchFlow, "", "", true, false, false, false, false)
		textField.style.maximal_width = 130

		-- Add the Line --
		GAPI.addLine(GUITable, "", informationFrame, "horizontal")

		-- Create the Inventory Labels --
		GAPI.addLabel(GUITable, "DNCapacityLabel", informationFrame, {"gui-description.Unknown"}, _mfOrange, "", true)

		-- Add the Line --
		GAPI.addLine(GUITable, "", informationFrame, "horizontal")

		-- Create the Help Table --
		local helpTable = GAPI.addTable(GUITable, "", informationFrame, 1)

		-- Create the Information Labels --
		GAPI.addLabel(GUITable, "", helpTable, {"gui-description.NEHelpText1"}, _mfWhite)
		GAPI.addLabel(GUITable, "", helpTable, {"gui-description.NEHelpText2"}, _mfWhite)
		GAPI.addLabel(GUITable, "", helpTable, {"gui-description.NEHelpText3"}, _mfWhite)
		GAPI.addLabel(GUITable, "", helpTable, {"gui-description.NEHelpText4"}, _mfWhite)
		GAPI.addLabel(GUITable, "", helpTable, {"gui-description.NEHelpText5"}, _mfWhite)
		GAPI.addLabel(GUITable, "", helpTable, {"gui-description.NEHelpText6"}, _mfWhite)

	end

	-- Get the Scroll Pane and the Text Field --
	local inventoryScrollPane = GUITable.vars.InventoryScrollPane
	local playerInventoryScrollPane = GUITable.vars.PlayerInventoryScrollPane
	local textField = GUITable.vars["N.E.SearchTextField"]

	-- Clear the Scroll Panes --
	inventoryScrollPane.clear()
	playerInventoryScrollPane.clear()

	-- Check the Data Network --
	if self.active == false then return end

	-- Create the Data Network Inventory --
	self:createDNInventory(GUITable, inventoryScrollPane, textField.text)

	-- Create the Player Inventory --
	self:createPlayerInventory(GUITable, MFPlayer, playerInventoryScrollPane, textField.text)

	-- Update the Network Capacity Label --
	local inv = self.dataNetwork.invObj
	GUITable.vars.DNCapacityLabel.caption = {"" , {"gui-description.NENetworkCapacity"}, " [color=yellow]", Util.toRNumber(inv.usedCapacity), "/", Util.toRNumber(inv.maxCapacity), "[/color]"}
	GUITable.vars.DNCapacityLabel.tooltip = "[color=yellow]" .. inv.usedCapacity .. "/" .. inv.maxCapacity .. "[/color]"

end

-- Request Items/Fluids Locals --
function NE:getLocals(GUITable, MFPlayer)
	-- Create the Localised name List --
	GUITable.vars.tmpLocal = {}
	-- F2: request_translation API changed - wrap in pcall to prevent crash
	local function tryTranslate(locName)
		if locName == nil then return end
		pcall(function() MFPlayer.ent.request_translation(locName) end)
	end
	-- Get Items Local --
	for _, entry in pairs(self.dataNetwork.invObj:contents()) do
		tryTranslate(Util.getLocItemName(entry.name))
	end
	-- Get Fluid Local --
	for name, _ in pairs(MFPlayer.ent.get_main_inventory().get_contents()) do
		tryTranslate(Util.getLocItemName(name))
	end
	-- Get Deep Storages Items Local --
	for _, deepStorage in pairs(self.dataNetwork.DSRTable) do
		if deepStorage.inventoryItem ~= nil or deepStorage.filter ~= nil then
			tryTranslate(Util.getLocItemName(deepStorage.inventoryItem or deepStorage.filter))
		end
	end
	-- Get Deep Tank Fluids Local --
	for _, deepTank in pairs(self.dataNetwork.DTKTable) do
		if deepTank.inventoryFluid ~= nil or deepTank.filter ~= nil then
			tryTranslate(Util.getLocFluidName(deepTank.inventoryFluid or deepTank.filter))
		end
	end
end

-- Create the Data Network Inventory --
function NE:createDNInventory(GUITable, inventoryScrollPane, searchText)

	-- Get the Mobile Factory --
	local MF = self.MF

	-- Create the Table --
	local tableList = GAPI.addTable(GUITable, "", inventoryScrollPane, 8)

	-- Look for all Deep Tanks --
	for _, DT in pairs(MF.dataNetwork.DTKTable) do

		-- Check the Deep Tank. Fall back to the filter when the fluid was fully
		-- drained (inventoryFluid is cleared at 0 by DTK:getFluid) so a Deep Tank
		-- with a filter stays visible at 0 instead of popping in/out of the list.
		local fluidName = (DT.ent ~= nil and DT.ent.valid) and (DT.inventoryFluid or DT.filter) or nil
		if fluidName == nil then goto continue end
		local count = DT.inventoryCount or 0

		-- Check the Search Text --
		if GUITable.vars.tmpLocal ~= nil and Util.getLocFluidName(fluidName)[1] ~= nil then
			local locName = GUITable.vars.tmpLocal[Util.getLocFluidName(fluidName)[1]]
			if searchText ~= nil and searchText ~= "" and locName ~= nil and string.match(string.lower(locName), string.lower(searchText)) == nil then goto continue end
		end

		-- Create the Button --
		local buttonText = {"", "[color=purple]", Util.getLocFluidName(fluidName), "[/color]\n[color=yellow]", Util.toRNumber(count), "[/color]"}
		local button = GAPI.addButton(GUITable, "N.E.DTK," .. DT.ent.unit_number, tableList, "fluid/" .. fluidName, "fluid/" .. fluidName, buttonText, 37, false, true, count, "MF_Button_Purple")

		::continue::

	end

	-- Look for all Deep Storages --
	for _, DSR in pairs(MF.dataNetwork.DSRTable) do
		-- Check the Deep Storage. Fall back to the filter when the item was fully
		-- drained (inventoryItem is cleared at 0 by DSR:getItem) so a Deep Storage
		-- with a filter stays visible at 0 instead of popping in/out of the list.
		local itemName = (DSR.ent ~= nil and DSR.ent.valid) and (DSR.inventoryItem or DSR.filter) or nil
		if itemName == nil then goto continue end
		local count = DSR.inventoryCount or 0

		-- Check the Search Text --
		if GUITable.vars.tmpLocal ~= nil and Util.getLocItemName(itemName)[1] ~= nil then
			local locName = GUITable.vars.tmpLocal[Util.getLocItemName(itemName)[1]]
			if searchText ~= nil and searchText ~= "" and locName ~= nil and string.match(string.lower(locName), string.lower(searchText)) == nil then goto continue end
		end

		-- Create one Button per stored quality (an empty filtered storage shows one button at 0) --
		local entries = DSR:contentList()
		if #entries == 0 then entries = {{quality=IS.defaultQuality, count=0}} end
		for _, entry in pairs(entries) do
			local buttonText = {"", IS.richText(itemName, entry.quality), " [color=green]", Util.getLocItemName(itemName), "[/color]\n[color=yellow]", Util.toRNumber(entry.count), "[/color]"}
			GAPI.addButton(GUITable, "N.E.DSR" .. DSR.ent.unit_number .. "_" .. entry.quality, tableList, "item/" .. itemName, "item/" .. itemName, buttonText, 37, false, true, entry.count, "shortcut_bar_button_green", {ID=DSR.ent.unit_number, quality=entry.quality})
		end

		::continue::
	end

	-- Look for all Data Network Inventory Items --
	for _, entry in pairs(MF.II:contents()) do
		local name, quality, count = entry.name, entry.quality, entry.count

		-- Check the Item --
		if count == nil or count == 0 then goto continue end

		-- Check the Search Text --
		if GUITable.vars.tmpLocal ~= nil and Util.getLocItemName(name)[1] ~= nil then
			local locName = GUITable.vars.tmpLocal[Util.getLocItemName(name)[1]]
			if searchText ~= nil and searchText ~= "" and locName ~= nil and string.match(string.lower(locName), string.lower(searchText)) == nil then goto continue end
		end

		-- Create the Button --
		local buttonText = {"", IS.richText(name, quality), " [color=blue]", Util.getLocItemName(name), "[/color]\n[color=yellow]", Util.toRNumber(count), "[/color]"}
		local button = GAPI.addButton(GUITable, "N.E.Inv" .. name .. "|" .. quality, tableList, "item/" .. name, "item/" .. name, buttonText, 37, false, true, count, "shortcut_bar_button_blue", {ID=self.entID, name=name, quality=quality})
		
		::continue::

	end

end

-- Create the Player Inventory --
function NE:createPlayerInventory(GUITable, MFPlayer, inventoryScrollPane, searchText)

	-- Create the Table --
	local tableList = GAPI.addTable(GUITable, "", inventoryScrollPane, 8)

	-- Look for all Player Inventory Items --
	for _, entry in pairs(IS.inventoryEntries(MFPlayer.ent.get_main_inventory())) do
		local name, quality, count = entry.name, entry.quality, entry.count

		-- Check the Item --
		if count == nil or count == 0 then goto continue end

		-- Stop if this is an Item with Tags--
		-- F2: prototype type "item-with-tags" no longer exists; check always false, guard removed
		-- if prototypes.item[name].type == "item-with-tags" then goto continue end

		-- Check the Search Text --
		if GUITable.vars.tmpLocal ~= nil and Util.getLocItemName(name)[1] ~= nil then
			local locName = GUITable.vars.tmpLocal[Util.getLocItemName(name)[1]]
			if searchText ~= nil and searchText ~= "" and locName ~= nil and string.match(string.lower(locName), string.lower(searchText)) == nil then goto continue end
		end

		-- Create the Button --
		local buttonText = {"", IS.richText(name, quality), " [color=blue]", Util.getLocItemName(name), "[/color]\n[color=yellow]", Util.toRNumber(count), "[/color]"}
		GAPI.addButton(GUITable, "N.E.PInv" .. name .. "|" .. quality, tableList, "item/" .. name, "item/" .. name, buttonText, 37, false, true, count, "shortcut_bar_button_blue", {ID=self.entID, name=name, quality=quality})
		
		::continue::

	end

end

-- Set Active --
function NE:setActive(set)
    self.active = set
    if set == true then
        -- Create the Active Sprite --
        rendering_destroy(self.stateSprite)
        self.stateSprite = rendering.draw_sprite{sprite="NetworkExplorerSprite2", target=self.ent, surface=self.ent.surface, render_layer=131}
    else
        -- Create the Inactive Sprite --
        rendering_destroy(self.stateSprite)
        self.stateSprite = rendering.draw_sprite{sprite="NetworkExplorerSprite1", target=self.ent, surface=self.ent.surface, render_layer=131}
    end
end

-- Transfer Items from Deep Storage --
-- (remote: Interplanetary Uplink of the Network Explorer or nil, it limits the amount) --
function NE.transferItemsFromDS(DS, inv, count, quality, remote)
	
	-- Check all values --
	if DS == nil or inv == nil then return end
	local item = DS.inventoryItem
	if item == nil then return end
	quality = IS.quality(quality)
	local half = (count or 1) < 1 and true or false
	if count == nil or count <= 0 then count = prototypes.item[item].stack_size end

	-- Try to transfer Items --
	local amount = math.min(DS:hasItem(item, quality), count)
	if half == true and amount >= 2 then amount = math.floor(amount/2) end
	amount = math.min(amount, inv.get_insertable_count({name=item, quality=quality}))

	-- Send the Items to the Player Inventory --
	if amount <= 0 then return end
	if remote ~= nil then amount = math.min(amount, remote:budget()) end
	local removed, spoil = DS:getItem(item, amount, quality)
	if removed <= 0 then return end
	local inserted = inv.insert(IS.stackDef(item, removed, quality, spoil))
	if remote ~= nil then remote:spend(inserted) end

	-- Give back what didn't fit --
	if inserted < removed then
		DS:addItem(item, removed - inserted, quality, spoil)
	end

end

-- Transfer Items from Data Network Inventory --
function NE.transferItemsFromDNInv(NE, inv, item, count, quality)

	-- Check all values --
	if NE == nil or inv == nil then return end
	local DNInv = NE.dataNetwork.invObj
	if item == nil then return end
	quality = IS.quality(quality)
	local half = (count or 1) < 1 and true or false
	if count == nil or count <= 0 then count = prototypes.item[item].stack_size end

	-- Try to transfer Items --
	local amount = math.min(DNInv:hasItem(item, quality), count)
	if half == true and amount >= 2 then amount = math.floor(amount/2) end
	amount = math.min(amount, inv.get_insertable_count({name=item, quality=quality}))

	-- Send the Items to the Player Inventory --
	if amount <= 0 then return end
	local remote = CN.remoteLink(NE.networkAccessPoint)
	if remote ~= nil then amount = math.min(amount, remote:budget()) end
	local removed, spoil = DNInv:getItem(item, amount, quality)
	if removed <= 0 then return end
	local inserted = inv.insert(IS.stackDef(item, removed, quality, spoil))
	if remote ~= nil then remote:spend(inserted) end

	-- Give back what didn't fit --
	if inserted < removed then
		DNInv:addItem(item, removed - inserted, quality, spoil)
	end

end

-- Transfer Items from the Player Inventory --
function NE.transferItemsFromPInv(PInv, NE, item, count, quality)

	-- Check all values --
	if PInv == nil or NE == nil then return end
	if item == nil then return end
	quality = IS.quality(quality)
	local half = (count or 1) < 1 and true or false
	if count == nil or count <= 0 then count = prototypes.item[item].stack_size end

	-- Try to transfer Items --
	local amount = math.min(PInv.get_item_count({name=item, quality=quality}), count)
	if half == true then amount = math.floor(amount/2) end
	if amount <= 0 then amount = 1 end
	local remote = CN.remoteLink(NE.networkAccessPoint)
	if remote ~= nil then amount = math.min(amount, remote:budget()) end
	if amount <= 0 then return end

	-- Check how much the Data Network can take --
	if NE.dataNetwork:canAcceptItem(item, amount, quality) == false then return end

	-- Take the Items from the Player Inventory and send them to the Data Network --
	local removed, spoil = IS.takeFromInventory(PInv, item, quality, amount)
	if removed <= 0 then return end
	local added = NE.dataNetwork:addItems(item, removed, quality, spoil)
	if remote ~= nil then remote:spend(added) end

	-- Give back what didn't fit --
	if added < removed then
		PInv.insert(IS.stackDef(item, removed - added, quality, spoil))
	end

end

-- Called if the Player interacted with the GUI --
function NE.interaction(event, playerIndex)
	-- If this is the Search Text Field (Used to Update all GUIs)  --
	if string.match(event.element.name, "N.E.SearchTextField") then
		return
	end
	-- If a Item Button is clicked --
	local count = 1
	if event.alt == true then count = 10 end
	if event.control == true then count = 100 end
	if event.shift == true then count = nil end
	if event.button == defines.mouse_button_type.right then count = -1 end
	if event.button == defines.mouse_button_type.right and event.shift == true then count = 99999999 end
	-- If it's a Deep Tank, do nothing --
	if string.match(event.element.name, "N.E.DTK") then
		return
	end
	-- If it's a Deep Storage --
	if string.match(event.element.name, "N.E.DSR") then
		local objId = event.element.tags.ID
		local obj = storage.deepStorageTable[objId]
		-- The tags only know the Deep Storage, the Network Explorer is the one of the open window --
		local window = getMFPlayer(playerIndex).GUI[_mfGUIName.TooltipGUI]
		local explorer = window ~= nil and window.vars ~= nil and window.vars.currentObject or nil
		local remote = explorer ~= nil and CN.remoteLink(explorer.networkAccessPoint) or nil
		NE.transferItemsFromDS(obj, getMFPlayer(playerIndex).ent.get_main_inventory(), count, event.element.tags.quality, remote)
		return
	end
	-- If it's a Data Network Inventory --
	if string.match(event.element.name, "N.E.Inv") then
		local objId = event.element.tags.ID
		local obj = storage.networkExplorerTable[objId] or storage.terminalTable[objId] -- the terminal has the NE function too
		NE.transferItemsFromDNInv(obj, getMFPlayer(playerIndex).ent.get_main_inventory(), event.element.tags.name, count, event.element.tags.quality)
		return
	end
	-- If it's a player Inventory --
	if string.match(event.element.name, "N.E.PInv") then
		local objId = event.element.tags.ID
		local obj = storage.networkExplorerTable[objId] or storage.terminalTable[objId] -- the terminal has the NE function too
		NE.transferItemsFromPInv(getMFPlayer(playerIndex).ent.get_main_inventory(), obj, event.element.tags.name, count, event.element.tags.quality)
		return
	end
end