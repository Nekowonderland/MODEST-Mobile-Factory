-- FLUID INTERACTOR OBJECT --

-- Create the Fluid Interactor base object --
FI = {
	ent = nil,
	player = "",
	MF = nil,
	entID = 0,
	stateSprite = 0,
	levelSprite = 0,
	active = false,
	consumption = _mfFIQuatronDrainPerUpdate,
	updateTick = 60,
	lastUpdate = 0,
	dataNetwork = nil,
	networkAccessPoint = nil,
	selectedInv = 0,
	auto = false, -- to the network: every fluid into its own Deep Tank, selectedInv is not used
	selectedMode = "input" -- input or output
}

-- Constructor --
function FI:new(object)
	if object == nil then return end
	local t = {}
	local mt = {}
	setmetatable(t, mt)
	mt.__index = FI
	t.ent = object
	if object.last_user == nil then return end
	t.player = object.last_user.name
	t.MF = getMF(t.player)
	t.entID = object.unit_number
	t.dataNetwork = t.MF.dataNetwork
	-- Draw the state Sprite --
	t.stateSprite = rendering.draw_sprite{sprite="FluidInteractorSprite1", target=object, surface=object.surface, render_layer=131}
	UpSys.addObj(t)
	return t
end

-- Reconstructor --
function FI:rebuild(object)
	if object == nil then return end
	local mt = {}
	mt.__index = FI
	setmetatable(object, mt)
end

-- Destructor --
function FI:remove()
	-- Destroy the Sprites --
	rendering_destroy(self.stateSprite)
	rendering_destroy(self.levelSprite)
	-- Remove from the Update System --
	UpSys.removeObj(self)
	-- Remove from the Network Access Point --
	if self.networkAccessPoint ~= nil and self.ent ~= nil and self.ent.valid == true then
		self.networkAccessPoint.objTable[self.ent.unit_number] = nil
	end
end

-- Is valid --
function FI:valid()
	if self.ent ~= nil and self.ent.valid then return true end
	return false
end

-- Copy Settings --
function FI:copySettings(obj)
	self.auto = obj.auto == true
	if obj.selectedInv ~= nil then
		self.selectedInv = obj.selectedInv
	end
	if obj.selectedMode ~= nil then
		self.selectedMode = obj.selectedMode
	end
end

-- Update --
function FI:update()

	-- Set the lastUpdate variable --
	self.lastUpdate = game.tick
	
	-- Check the Validity --
	if valid(self) == false then
		self:remove()
		return
    end
    
    -- Update the level Sprite --
    local amount = nil
    local capacity = FB.capacity(self.ent, 1)
    for _, i in pairs(self.ent.get_fluid_contents()) do
        amount = math.floor(i)
    end
    rendering_destroy(self.levelSprite)
    if amount ~= nil then
        local spriteNumber = math.floor(amount/capacity*10)
        if spriteNumber == 0 then
            rendering_destroy(self.levelSprite)
        else
            self.levelSprite = rendering.draw_sprite{sprite="FluidInteractorSprite3" .. spriteNumber, target=self.ent, surface=self.ent.surface, render_layer=131}
        end
	end
	
	-- Try to find a Network Access Point if needed (Deep Tanks are only reachable through the pool) --
	local _, changed = CN.updateAccessPoint(self, true)
	if changed == true and CN.legacy() then
		self.selectedInv = nil
	end

	-- Set Active or Not --
	if CN.isPowered(self.networkAccessPoint) then
		self:setActive(true)
	else
		self:setActive(false)
    end

    if self.active == false then return end

    -- Update Inventory --
	self:updateInventory()
	
end

-- (Window: scripts/objects/interactor-gui.lua) --

-- Change the Mode --
function FI:changeMode(mode)
    if mode == "left" then
        self.selectedMode = "input"
    elseif mode == "right" then
        self.selectedMode = "output"
    end
end

-- Change the Targeted Inventory --
function FI:changeInventory(ID)
	self.auto = ID == "auto"
	if self.auto then ID = nil end
	-- Check the ID --
    if ID == nil then
        self.selectedInv = nil
        return
    end
	-- Select the Inventory --
	self.selectedInv = nil
	for k, deepTank in pairs(self.dataNetwork.DTKTable) do
		if valid(deepTank) then
			if ID == deepTank.ID then
				self.selectedInv = deepTank
			end
		end
	end
end

-- Set Active --
function FI:setActive(set)
    self.active = set
    if set == true then
        -- Create the Active Sprite --
        rendering_destroy(self.stateSprite)
        self.stateSprite = rendering.draw_sprite{sprite="FluidInteractorSprite2", target=self.ent, surface=self.ent.surface, render_layer=131}
    else
        -- Create the Inactive Sprite --
        rendering_destroy(self.stateSprite)
        self.stateSprite = rendering.draw_sprite{sprite="FluidInteractorSprite1", target=self.ent, surface=self.ent.surface, render_layer=131}
    end
end

-- Automatic: Deep Tank for a fluid, by its filter or content. Empty tanks without a filter stay --
-- untouched. Second value: there is one, but it is full --
function FI:autoTank(fluid)
	local full = false
	for _, tank in pairs(self.dataNetwork.DTKTable) do
		if valid(tank) and (tank.filter == fluid.name or tank.filter == nil and tank.inventoryFluid == fluid.name) then
			if tank:canAccept(fluid) then return tank end
			full = true
		end
	end
	return nil, full
end

-- Update the Tank Inventory --
function FI:updateInventory()
    -- Check the selected Inventory --
    if self.auto ~= true and (self.selectedInv == 0 or valid(self.selectedInv) == false) then return end

    -- Get the bandwidth budget (unlimited in legacy wireless mode) --
    local net = CN.view(self)
    if net == nil then return end
    local budget = net:fluidBudget()
    if budget < 1 then return end

    -- Get both Tanks and their characteristics --
    local localTank = self.ent
    local distantTank = self.selectedInv
    local localFluid = nil

    -- Get the Fluid inside the local Tank --
    for i=1,FB.count(localTank) do
		if FB.get(localTank, i) then
			localFluid = FB.get(localTank, i)
			break
		end
	end

	-- Automatic: only to the network, the fluid decides --
	if self.auto == true then
		if localFluid == nil or self.selectedMode ~= "input" then return end
		distantTank = self:autoTank(localFluid)
		if distantTank == nil then return end
	end

    -- Input mode --
    if self.selectedMode == "input" then
		-- Do Nothing if no Fluid
		if localFluid == nil then return end
        -- Only offer what the bandwidth allows --
        local offer = {name=localFluid.name, amount=math.min(localFluid.amount, budget), temperature=localFluid.temperature}
        -- Check the local and distant Tank --
        if distantTank:canAccept(offer) == false then return end
        -- Send the Fluid --
        local amountAdded = distantTank:addFluid(offer)
        -- Remove the local Fluid --
		localTank.extract_fluid{name=localFluid.name, amount=amountAdded, minimum_temperature = -300, maximum_temperature = 1e7}
		net:spendFluid(amountAdded)
		CN.addTransfer(self, amountAdded / _mfNetworkConfig.fluidPerUnit)
	-- Output mode --
    elseif self.selectedMode == "output" then
        -- Check the local and distant Tank --
        if localFluid and localFluid.name ~= distantTank.inventoryFluid then return end
        if distantTank.inventoryFluid == nil or distantTank.inventoryCount == 0 then return end
        -- Get the Fluid --
        local amountAdded = localTank.insert_fluid({name=distantTank.inventoryFluid, amount=math.min(distantTank.inventoryCount, budget), temperature = distantTank.inventoryTemperature})
        -- Remove the distant Fluid --
        distantTank:getFluid({name = distantTank.inventoryFluid, amount = amountAdded})
        net:spendFluid(amountAdded)
        CN.addTransfer(self, amountAdded / _mfNetworkConfig.fluidPerUnit)
    end
end

-- Settings To Blueprint Tags --
function FI:settingsToBlueprintTags()
	local tags = {}
	local filter = nil
	local ID = nil

	-- Get Deep Tank and Filter --
	if self.selectedInv and valid(self.selectedInv) then
		ID = self.selectedInv.ID
		filter = self.selectedInv.filter
	end

	tags["auto"] = self.auto == true or nil
	tags["deepTankID"] = ID
	tags["deepTankFilter"] = filter
	tags["selectedMode"] = self.selectedMode
	return tags
end

-- Blueprint Tags To Settings --
function FI:blueprintTagsToSettings(tags)
	local ID = tags["deepTankID"]
	local filter = tags["deepTankFilter"]
	self.auto = tags["auto"] == true
	-- No target chosen: none here either --
	for k, deepTank in pairs(ID ~= nil and self.MF.dataNetwork.DTKTable or {}) do
		if valid(deepTank) then
			if deepTank.ID == ID and filter == deepTank.filter then
				self.selectedInv = deepTank
				break
			elseif filter == deepTank.filter then
				self.selectedInv = deepTank
			end
		end
	end
	-- be careful of a nil selectedMode
	if tags["selectedMode"] then self.selectedMode = tags["selectedMode"] end
end

-- Called if the Player interacted with the GUI --
function FI.interaction(event)

	-- Change the Mode --
	if string.match(event.element.name, "F.I.ModeSwitch") then
		local objId = event.element.tags.ID
		local obj = storage.fluidInteractorTable[objId]
		if obj == nil then return end
		obj:changeMode(event.element.switch_state)
	end

	-- Change the Target --
	if string.match(event.element.name, "F.I.TargetDD") then
		local objId = event.element.tags.ID
		local obj = storage.fluidInteractorTable[objId]
		if obj == nil then return end
		-- targets: storage ID per entry, "none" = no fixed target (interactor-gui.lua) --
		local target = event.element.tags.targets[event.element.selected_index]
		obj:changeInventory(target == "auto" and target or tonumber(target))
		return
	end

end