-- DATA STORAGE OBJECT --
-- Adds capacity to the Internal Inventory. Capacity Cards (MFCapacityCard, inserted in the window,
-- scripts/objects/storage-gui.lua) add more as long as the Internal Quatron Cube pays for them.
-- Without Quatron only the additional room is gone: the inventory keeps everything, but takes
-- nothing new while it is above its capacity. Numbers: map settings MF-capacity-*

-- Create the Data Storage base object --
DS = {
	ent = nil,
	player = "",
	MF = nil,
	entID = 0,
	animID = 0,
	updateTick = 150,
	lastUpdate = 0,
	dataNetwork = nil,
	cards = 0, -- inserted Capacity Cards
	cardState = nil, -- "on", "off" (map setting), "quatron" (none left), nil: no card
	cardTick = nil -- last time the cards were paid
}

-- Constructor --
function DS:new(object)
	if object == nil then return end
	local t = {}
	local mt = {}
	setmetatable(t, mt)
	mt.__index = DS
	t.ent = object
	if object.last_user == nil then return end
	t.player = object.last_user.name
	t.MF = getMFBySurface(object.surface)
	t.entID = object.unit_number
	t.dataNetwork = t.MF.dataNetwork
	t.dataNetwork.dataStorageTable[object.unit_number] = t
	t.animID = rendering.draw_animation{animation="DataStorageA", target={object.position.x, object.position.y-1.2}, surface=object.surface, render_layer=131}
	UpSys.addObj(t)
	return t
end

-- Reconstructor --
function DS:rebuild(object)
	if object == nil then return end
	local mt = {}
	mt.__index = DS
	setmetatable(object, mt)
end

-- Destructor --
function DS:remove()
	-- Destroy the Animation --
	rendering_destroy(self.animID)
	-- Remove from the Update System --
	UpSys.removeObj(self)
	-- Remove from the Data Network --
	self.dataNetwork.dataStorageTable[self.ent.unit_number] = nil
end

-- Is valid --
function DS:valid()
	if self.ent ~= nil and self.ent.valid then return true end
	return false
end

-- Update --
function DS:update()

	-- Set the lastUpdate variable --
	self.lastUpdate = game.tick
	
	-- Check the Validity --
	if valid(self) == false then
		self:remove()
		return
	end

	-- Check the Animation --
	if rendering_is_valid(self.animID) == false then
		self.animID = rendering.draw_animation{animation="DataStorageA", target={self.ent.position.x,self.ent.position.y-1.2}, surface=self.ent.surface, render_layer=131}
	end

	self:updateCards()

end

-- Highest number of Capacity Cards --
function DS.maxCards() return settings.global["MF-capacity-cards"].value end

-- Cards that count: the map setting can be lower than what is already inserted --
function DS:activeCards() return math.min(self.cards, DS.maxCards()) end

-- Quatron per second of all cards, like every other cost cheaper with a higher purity --
function DS:cardCost()
	local cube = self.MF.internalQuatronObj
	return self:activeCards() * settings.global["MF-capacity-quatron"].value / math.max(1, cube ~= nil and EI.energyLevel(cube) or 1) ^ _mfNetworkConfig.quatronCostPower
end

-- Pay the cards for the time since the last update --
function DS:updateCards()
	local elapsed = math.min(game.tick - (self.cardTick or game.tick), 600)
	self.cardTick = game.tick
	if self.cards <= 0 then self.cardState = nil return end
	if self:activeCards() <= 0 then self.cardState = "off" return end
	local cube, cost = self.MF.internalQuatronObj, self:cardCost()
	if cost > 0 then
		-- An empty cube must not count as paid when no time has passed (card just inserted) --
		if cube == nil or cube.ent == nil or cube.ent.valid == false or EI.energy(cube) < math.max(cost, cost * elapsed / 60) then self.cardState = "quatron" return end
		EI.removeEnergy(cube, cost * elapsed / 60)
	end
	self.cardState = "on"
end

-- Items this Data Storage makes room for. On a level at rest nothing is paid, so the cards rest too --
function DS:capacity()
	local paid = self.cardState == "on" and game.tick - (self.cardTick or 0) <= 600
	return _mfDataStorageCapacity + (paid and self:activeCards() * settings.global["MF-capacity-items"].value or 0)
end

-- Item Tags to Content --
function DS:itemTagsToContent(tags)
	self.cards = tags.cards or 0
	self:updateCards()
end

-- Content to Item Tags (without cards the item stays stackable) --
function DS:contentToItemTags(tags)
	if self.cards <= 0 then return end
	tags.set_tag("Infos", {cards=self.cards})
	tags.custom_description = {"", tags.prototype.localised_description, {"item-description.DataStorageC", self.cards}}
end

-- Insert / take out Capacity Cards, with Shift as many as possible --
function DS.interaction(event, player)
	local obj = storage.dataStorageTable[event.element.tags.ID]
	local inv = player ~= nil and player.get_main_inventory() or nil
	if valid(obj) == false or inv == nil then return end
	local wanted = event.shift and 1000 or 1
	if event.element.name == "DSC.Add" then
		wanted = math.min(wanted, DS.maxCards() - obj.cards)
		if wanted <= 0 then return end
		local count = inv.remove{name="MFCapacityCard", count=wanted}
		if count <= 0 then player.print({"gui-description.DSCNoCard"}) end
		obj.cards = obj.cards + count
	elseif obj.cards > 0 then
		obj.cards = obj.cards - inv.insert{name="MFCapacityCard", count=math.min(wanted, obj.cards)}
	end
	obj:updateCards()
	obj.MF.II:rescan()
end

-- (Window: scripts/objects/storage-gui.lua) --
