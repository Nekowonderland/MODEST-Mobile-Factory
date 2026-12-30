-- MATTER INTERACTOR OBJECT --

-- Create the Matter Interactor base object --
MI = {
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
	selectedFilter = nil,
	circuitControlled = false, -- true while selectedFilter is being driven by a circuit signal
	selectedMode = "input", -- input or output
	lastSelectedPlayer = "",
	selectedPlayer = "",
	selectedInv = 0,
}

-- Constructor --
function MI:new(object)
	if object == nil then return end
	local t = {}
	local mt = {}
	setmetatable(t, mt)
	mt.__index = MI
	t.ent = object
	if object.last_user == nil then return end
	t.player = object.last_user.name
	t.selectedPlayer = t.player
	t.MF = getMF(t.player)
	t.entID = object.unit_number
	t.dataNetwork = t.MF.dataNetwork
	-- Draw the state Sprite --
	t.stateSprite = rendering.draw_sprite{sprite="MatterInteractorSprite1", target=object, surface=object.surface, render_layer=131}
	UpSys.addObj(t)
	return t
end

-- Reconstructor --
function MI:rebuild(object)
	if object == nil then return end
	local mt = {}
	mt.__index = MI
	setmetatable(object, mt)
end

-- Destructor --
function MI:remove()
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
function MI:valid()
	if self.ent ~= nil and self.ent.valid then return true end
	return false
end

-- Copy Settings --
function MI:copySettings(obj)
    if obj.selectedFilter ~= nil then
        self.selectedFilter = obj.selectedFilter
    end
    if obj.selectedInv ~= nil then
		self.selectedInv = obj.selectedInv
    end
    if obj.selectedMode ~= nil then
		self.selectedMode = obj.selectedMode
    end
end

-- Read the strongest item signal from the connected circuit network (red+green combined),
-- mirroring vanilla filter-inserter behaviour. Returns nil if unwired or no item signal is
-- present, in which case the manually/GUI-selected filter is left untouched.
function MI:readCircuitFilter()
	if self.ent == nil or self.ent.valid == false then return nil end

	local best, bestCount = nil, 0
	for _, wireID in pairs({defines.wire_connector_id.circuit_red, defines.wire_connector_id.circuit_green}) do
		local network = self.ent.get_circuit_network(wireID)
		if network ~= nil and network.signals ~= nil then
			for _, entry in pairs(network.signals) do
				-- SignalID omits "type" for items (it defaults to "item" there)
				local signalType = entry.signal.type or "item"
				if signalType == "item" and entry.count > bestCount then
					best, bestCount = entry.signal.name, entry.count
				end
			end
		end
	end

	return best
end

-- Update --
function MI:update()
	-- Set the lastUpdate variable --
	self.lastUpdate = game.tick

	-- Check the Validity --
	if valid(self) == false then
		self:remove()
		return
    end

	-- Circuit network override: if wired and an item signal is present, use it as the filter --
	local circuitFilter = self:readCircuitFilter()
	if circuitFilter ~= nil then
		self.selectedFilter = circuitFilter
		self.circuitControlled = true
	else
		self.circuitControlled = false
	end

    -- Try to find a Network Access Point if needed --
	local _, changed = CN.updateAccessPoint(self)
	if changed == true and CN.legacy() then
		self.selectedInv = nil
	end

	-- Set Active or Not --
	if CN.isPowered(self.networkAccessPoint) then
		self:setActive(true)
	else
		self:setActive(false)
    end

	-- Stop if not active --
    if self.active == false then return end

	-- Update the Inventory --
    self:updateInventory()

end

-- (Window: scripts/objects/interactor-gui.lua) --

-- Change the Mode --
function MI:changeMode(mode)
    if mode == "left" then
        self.selectedMode = "input"
    elseif mode == "right" then
        self.selectedMode = "output"
    end
end

-- Change the Target Player --
function MI:changePlayer(playerName)
    if type(playerName) ~= "string" then return end
	lastSelectedPlayer = self.selectedPlayer

	if game.players[playerName] then
		self.selectedPlayer = playerName
	else
		self.selectedPlayer = self.player
	end
end

-- Change the Targeted Inventory --
function MI:changeInventory(ID)
	-- Check the ID --
    if ID == nil then
        self.selectedInv = nil
        return
    end

    if ID == 0 then
        self.selectedInv = self.dataNetwork.invObj
        return
    end

	-- Select the Inventory --
	self.selectedInv = nil
	for _, deepStorage in pairs(self.dataNetwork.DSRTable) do
		if valid(deepStorage) then
			if ID == deepStorage.ID then
				self.selectedInv = deepStorage
				if self.selectedInv.filter then
					self.selectedFilter = self.selectedInv.filter
				end
			end
		end
	end
end

-- Set Active --
function MI:setActive(set)
    self.active = set
    if set == true then
        -- Create the Active Sprite --
        rendering_destroy(self.stateSprite)
        self.stateSprite = rendering.draw_sprite{sprite="MatterInteractorSprite2", target=self.ent, surface=self.ent.surface, render_layer=131}
    else
        -- Create the Inactive Sprite --
        rendering_destroy(self.stateSprite)
        self.stateSprite = rendering.draw_sprite{sprite="MatterInteractorSprite1", target=self.ent, surface=self.ent.surface, render_layer=131}
    end
end

-- Return how many Items of one name/quality a targeted storage (DSR or INV) can take --
local function storageAcceptable(target, name, quality, count)
	if target.availableSpace ~= nil then
		-- Deep Storage --
		local space = target:availableSpace()
		if space <= 0 or target:canAccept(name, math.min(count, space), quality) == false then return 0 end
		return math.min(count, space)
	end
	-- Internal Inventory --
	return math.max(0, math.min(count, target:remCap()))
end

-- Update the Inventory --
function MI:updateInventory()
	-- Get the Internal Inventory
	local inv = self.ent.get_inventory(defines.inventory.chest)
	-- Get the Network as seen by this Matter Interactor --
	local net = CN.view(self)
	if net == nil then return end
	-- Get the targeted Inventory --
	local dataInv = self.selectedInv
	if valid(dataInv) == false then dataInv = nil end
	if CN.legacy() then
		-- Legacy wireless: a target Inventory is required, as before --
		if dataInv == nil then return end
	elseif dataInv ~= nil and CN.isCoupled(self.networkAccessPoint) == false then
		-- Cable network: a specific pool Inventory is only reachable through a coupled
		-- Access Point; otherwise fall back to the local network storage --
		dataInv = nil
	end

	-- Input mode --
	if self.selectedMode == "input" then
		-- Itinerate the Inventory --
		for _, entry in pairs(IS.inventoryEntries(inv)) do
			local count = math.min(entry.count, net:itemBudget())
			if count <= 0 then break end
			-- Check how much can be stored before touching the chest --
			if dataInv ~= nil then
				count = storageAcceptable(dataInv, entry.name, entry.quality, count)
			elseif net:canAcceptItem(entry.name, count, entry.quality) == false then
				count = 0
			end
			if count > 0 then
				local removed, spoil = IS.takeFromInventory(inv, entry.name, entry.quality, count)
				local added = 0
				if removed > 0 then
					if dataInv ~= nil then
						added = dataInv:addItem(entry.name, removed, entry.quality, spoil)
						net:spendItems(added)
						CN.addTransfer(self, added)
					else
						added = net:addItems(entry.name, removed, entry.quality, spoil)
					end
				end
				-- Give back what didn't fit --
				if removed > added then
					inv.insert(IS.stackDef(entry.name, removed - added, entry.quality, spoil))
				end
			end
		end

	-- Output mode --
	elseif self.selectedMode == "output" then
		-- Return if the Filter is nil --
		if self.selectedFilter == nil then return end
		local source = dataInv or net
		-- Only take what the chest can actually hold and the bandwidth allows --
		-- (the reserve for breeding stays in the network) --
		local count = math.min(source:hasItem(self.selectedFilter) - self.dataNetwork:reserve(self.selectedFilter), inv.get_insertable_count({name=self.selectedFilter, quality=IS.defaultQuality}), net:itemBudget(), 1000000)
		if count <= 0 then return end
		local removed, spoil = source:getItem(self.selectedFilter, count)
		if removed <= 0 then return end
		if dataInv ~= nil then
			net:spendItems(removed)
			CN.addTransfer(self, removed)
		end
		-- Insert requested Item inside the local Inventory --
		local inserted = inv.insert(IS.stackDef(self.selectedFilter, removed, nil, spoil))
		-- Give back what didn't fit --
		if inserted < removed then
			if dataInv ~= nil then
				dataInv:addItem(self.selectedFilter, removed - inserted, nil, spoil)
				CN.addTransfer(self, -(removed - inserted))
			else
				net:returnItems(self.selectedFilter, removed - inserted, nil, spoil)
			end
		end
	end

end

-- Settings To Blueprint Tags --
function MI:settingsToBlueprintTags()
	local tags = {}
	tags["selfFilter"] = self.selectedFilter
	if self.selectedInv and valid(self.selectedInv) then
		tags["deepStorageID"] = self.selectedInv.ID
		tags["deepStorageFilter"] = self.selectedInv.filter
	end
	tags["selectedMode"] = self.selectedMode
	return tags
end

-- Blueprint Tags To Settings --
function MI:blueprintTagsToSettings(tags)
	self.selectedFilter = tags["selfFilter"]
	local ID = tags["deepStorageID"]
	local deepStorageFilter = tags["deepStorageFilter"]
	if ID then
		for _, deepStorage in pairs(self.MF.dataNetwork.DSRTable) do
			if valid(deepStorage) then
				if ID == deepStorage.ID and deepStorageFilter == deepStorage.filter then
					-- We Should Have the Exact Inventory --
					self.selectedInv = deepStorage
					break
				elseif deepStorageFilter ~= nil and deepStorageFilter == deepStorage.filter then
					-- We Have A Similar Inventory And Will Keep Checking --
					self.selectedInv = deepStorage
				end
			end
		end
	end
	-- be careful of a nil selectedMode
	if tags["selectedMode"] then self.selectedMode = tags["selectedMode"] end
end

-- Check stored data, and remove invalid record
function MI:validate()
	if prototypes.item[self.selectedFilter] == nil then
		self.selectedFilter = nil
	end
end

-- Called if the Player interacted with the GUI --
function MI.interaction(event, player)

	-- Open Inventory --
	if string.match(event.element.name, "M.I.OpenInvButton") then
		local objId = event.element.tags.ID
		local obj = storage.matterInteractorTable[objId]
		local ent = (obj and obj.ent) or nil
		if ent ~= nil and ent.valid == true then
			player.opened = ent
		end
		return
	end

	-- Change the Filter --
	if string.match(event.element.name, "M.I.Filter") then
		local objId = event.element.tags.ID
		if storage.matterInteractorTable[objId] == nil then return end
		if event.element.elem_value ~= nil then
			storage.matterInteractorTable[objId].selectedFilter = event.element.elem_value
		else
			storage.matterInteractorTable[objId].selectedFilter = nil
		end
		GUI.updateAllGUIs(true)
		return
	end

	-- Change the Mode --
	if string.match(event.element.name, "M.I.ModeSwitch") then
		local objId = event.element.tags.ID
		local obj = storage.matterInteractorTable[objId]
		if obj == nil then return end
		obj:changeMode(event.element.switch_state)
		return
	end

	-- Change the Target --
	if string.match(event.element.name, "M.I.TargetDD") then
		local objId = event.element.tags.ID
		local obj = storage.matterInteractorTable[objId]
		if obj == nil then return end
		-- targets: storage ID per entry, "none" = no fixed target (interactor-gui.lua) --
		obj:changeInventory(tonumber(event.element.tags.targets[event.element.selected_index]))
		return
	end

end