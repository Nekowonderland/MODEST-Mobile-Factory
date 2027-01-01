-- EXTRACTOR --
-- Mines the resources out of filled Resource Catchers ("capsules") with real mining machines on a
-- hidden sub-surface (same as the one of a Data Assembler). So mining time, needed fluids, depletion,
-- modules, quality and productivity research are the ones of the game, machines of other mods work
-- without a list.
--   ore:              one capsule after the other, ONE machine scaled with LuaEntity.local_effect to
--                     slot.count machines like a stage of the Process Line
--   fluids, infinite: all capsules of the same resource at once, a real machine for each
-- self.capsules is the magazine, self.capsule the one that works in self.slots[1] (the installed
-- machines, count and modules). The slots 2, 3, ... (station=true) only exist for more sources: copies
-- of the machine in slot 1, paid with its count. XTR:sync decides which capsule works where.
-- An empty catcher goes into the Data Network, new capsules come out of the Capsule Depots
-- (scripts/objects/capsule-depot.lua, self.pull). Products go into the Data Network, a needed fluid
-- (acid, water) is fetched from it.

local config = _mfNetworkConfig.extractor
local emptyItems = _mfNetworkConfig.catcher.empty
local colors = {good={0.24, 1, 0.31}, warn={1, 0.6, 0.12}, bad={1, 0.12, 0.16}}
local status = defines.entity_status

XTR = {
	ent = nil,
	player = "",
	MF = nil,
	entID = 0,
	updateTick = 20,
	lastUpdate = 0,
	lastCompleteUpdate = 0,
	lastPollutionUpdate = 0,
	dataNetwork = nil,
	networkAccessPoint = nil,
	hiddenSurface = nil,
	slots = nil,
	capsules = nil,      -- {item, quality, name, amount, spot, resource}: spot = slot it works in, resource = entity there
	capsule = nil,       -- the one in slot 1; amount is only up to date after readCapsule
	target = nil,        -- resource that was mined last
	usedUp = nil,        -- the last capsule is empty and there is no other one
	pull = "same",       -- capsules out of the depots: off, same (as the last one), fixed (self.pullName)
	pullName = nil,
	hold = nil,          -- taken out by hand: no new ones until the player inserts one
	blocked = nil,       -- why products or fluids don't move: full, noTank, bandwidth, offline, needsFluid
	light = nil,
	icons = nil,         -- alt mode: resource of self.capsule, drawn for self.iconName
	iconName = nil,
}

-- Shared with the Data Assembler (data-assembler.lua) and the Process Line (process-line.lua) --
for _, name in pairs({"createHiddenSurface", "hideFromSurfaceList", "syncSurfaceProperties", "updatePollution", "updatePowerLink", "fillPower",
	"unmetSurfaceCondition", "giveBack", "storeItems", "storeInventory", "storeMachineContent", "takeOutMachines", "addStageMachines"}) do
	XTR[name] = DA[name]
end

-- Slot 1 = the installed machines, the others = copies for more sources --
function XTR:slotCount() return config.maxCounts[#config.maxCounts] end

-- Apart from each other, so big machines don't reach the next source, and in reach of the hidden pole --
local columns, rows = {30.5, 84.5, 112.5}, {0.5, -30.5, 31.5}
local function newStation(i)
	local slot = DA.newSlot(i)
	slot.position = {columns[(i - 1) % 3 + 1], rows[math.floor((i - 1) / 3) + 1]}
	slot.station = i > 1 or nil
	return slot
end

function XTR:prepare()
	self.slots = self.slots or {}
	for i = 1, self:slotCount() do self.slots[i] = self.slots[i] or newStation(i) end
	if self.capsules ~= nil then return end
	-- Extractors of the first version had one capsule --
	self.capsules = {}
	if self.capsule ~= nil then
		self.capsule.spot, self.capsule.resource, self.capsule.last = 1, self.resource, self.capsule.amount
		self.capsules[1], self.target = self.capsule, self.capsule.name
	end
	self.slots[1].chest = self.chest
	self.resource, self.chest, self.lastAmount = nil, nil, nil
end

function XTR:new(object)
	if object == nil or object.last_user == nil then return end
	local t = setmetatable({}, {__index = XTR})
	t.ent = object
	t.player = object.last_user.name
	t.MF = getMF(t.player)
	t.entID = object.unit_number
	t.dataNetwork = t.MF.dataNetwork
	t.active = false
	t:prepare()
	t:createHiddenSurface()
	UpSys.addObj(t)
	-- Old wireless mode: MF:fillDataAssemblersPower fills the hidden accumulator --
	t.MF.dataAssemblers = t.MF.dataAssemblers or {}
	t.MF.dataAssemblers[t.entID] = t
	return t
end

function XTR:rebuild(object)
	if object == nil then return end
	setmetatable(object, {__index = XTR})
end

function XTR:remove()
	rendering_destroy(self.light)
	self:clearIcon()
	if self.hiddenSurface ~= nil and self.hiddenSurface.valid then
		self:updatePollution()
		local player = getPlayer(self.player)
		self:prepare()
		self:removeMachines(player)
		while #self.capsules > 0 do self:giveCapsule(player, self.capsules[1]) end
		game.delete_surface(self.hiddenSurface)
		self.hiddenSurface = nil
	end
	UpSys.removeObj(self)
	if self.networkAccessPoint ~= nil and self.networkAccessPoint.objTable ~= nil then self.networkAccessPoint.objTable[self.entID] = nil end
	if self.MF ~= nil and self.MF.dataAssemblers ~= nil then self.MF.dataAssemblers[self.entID] = nil end
	storage.extractorTable[self.entID] = nil
end

function XTR:valid()
	return self.ent ~= nil and self.ent.valid
end

-- Settings for copy/paste and blueprints --
function XTR:setPull(pull, name)
	if pull ~= "off" and pull ~= "same" and pull ~= "fixed" then return end
	if pull == "fixed" and name == nil then return end
	self.pull, self.pullName, self.hold = pull, pull == "fixed" and name or nil, nil
end
function XTR:copySettings(obj) self:setPull(obj.pull, obj.pullName) end
function XTR:settingsToBlueprintTags() return {pull=self.pull, pullName=self.pullName} end
function XTR:blueprintTagsToSettings(tags) self:setPull(tags["pull"], tags["pullName"]) end

-- The machine of a removed mod --
function XTR:validate()
	self:prepare()
	for _, slot in pairs(self.slots) do
		if slot.assemblerEnt ~= nil and slot.assemblerEnt.valid == false then
			if slot.station then
				self:retire(slot)
			else
				slot.assemblerEnt, slot.assemblerItemName, slot.count, slot.scale = nil, nil, nil, nil
			end
		end
	end
	if self.pullName ~= nil and prototypes.entity[self.pullName] == nil then self:setPull("same") end
end

function XTR:machine()
	local ent = self.slots[1].assemblerEnt
	return ent ~= nil and ent.valid and ent or nil
end

-------------------------------------------------- Capsule --------------------------------------------------

local function resourceProto(name)
	local proto = name ~= nil and prototypes.entity[name] or nil
	return proto ~= nil and proto.type == "resource" and proto or nil
end

-- Resource that is left; an ore field that is used up disappears --
function XTR:readCapsule(capsule)
	if capsule.resource == nil then return capsule.amount end
	-- Resource of a removed mod: keep the last known amount --
	if resourceProto(capsule.name) == nil then
		capsule.resource = nil
		return capsule.amount
	end
	capsule.amount = capsule.resource.valid and capsule.resource.amount or 0
	-- What was mined since the last time (per second: self.flowIn) --
	if capsule.last ~= nil and capsule.last > capsule.amount then self.movedIn = (self.movedIn or 0) + capsule.last - capsule.amount end
	capsule.last = capsule.amount
	return capsule.amount
end

-- Everything that is being mined now --
function XTR:readAmount()
	local sum = 0
	for _, capsule in ipairs(self.capsules or {}) do
		if capsule.spot ~= nil then sum = sum + self:readCapsule(capsule) end
	end
	return sum
end

-- One machine per source for everything that never runs out and for fluids --
local function isSource(proto)
	if proto == nil then return false end
	if proto.infinite_resource == true then return true end
	for _, product in pairs(proto.mineable_properties.products or {}) do
		if product.type == "fluid" then return true end
	end
	return false
end
XTR.isSource = isSource

-- Can this machine (entity prototype) mine the resource? --
local function canMine(machine, resource)
	if machine.resource_categories == nil or machine.resource_categories[resource.resource_category] ~= true then return false end
	return resource.mineable_properties.required_fluid == nil or #(machine.fluidbox_prototypes or {}) > 0
end

-- Mining machines that work inside: electric and with an item --
local function isMachine(proto)
	return proto ~= nil and proto.type == "mining-drill" and proto.electric_energy_source_prototype ~= nil
end

-- "[item=pumpjack] [item=...]": the machines for a resource, for messages --
local function machineList(resource)
	local list = {}
	for name, proto in pairs(prototypes.get_entity_filtered{{filter="type", type="mining-drill"}}) do
		local item = proto.items_to_place_this ~= nil and proto.items_to_place_this[1] or nil
		if item ~= nil and proto.hidden ~= true and isMachine(proto) and canMine(proto, resource) then table.insert(list, "[item=" .. item.name .. "]") end
	end
	table.sort(list)
	if #list > 15 then list = {table.unpack(list, 1, 15)} end
	return #list > 0 and table.concat(list, " ") or "-"
end

-- A capsule starts to work in a slot --
function XTR:startCapsule(capsule, slot)
	capsule.spot, capsule.last = slot.index, capsule.amount
	capsule.resource = self.hiddenSurface.create_entity{name=capsule.name, position=slot.position, amount=capsule.amount}
end

-- ... and goes back into the magazine with what is left --
function XTR:stopCapsule(capsule)
	self:readCapsule(capsule)
	if capsule.resource ~= nil and capsule.resource.valid then capsule.resource.destroy() end
	capsule.spot, capsule.resource, capsule.last = nil, nil, nil
end

-- Capsule out of an item: {item, quality, name, amount}, or nil and the reason --
function XTR.readStack(stack)
	if stack == nil or stack.valid_for_read == false or emptyItems[stack.name] == nil then return nil, "XTRWrongCapsule" end
	local tags = stack.get_tag("Infos") or {}
	if resourceProto(tags.resourceName) == nil or (tags.resourceAmount or 0) <= 0 then return nil, "XTRNoResource" end
	return {item=stack.name, quality=stack.quality.name, name=tags.resourceName, amount=tags.resourceAmount}
end

-- The capsule with what is left goes to the player, empty as a normal catcher --
function XTR:giveCapsule(player, capsule)
	for i, other in ipairs(self.capsules) do
		if other == capsule then table.remove(self.capsules, i) break end
	end
	if capsule == self.capsule then self:setLead(nil) elseif capsule.spot ~= nil then self:retire(self.slots[capsule.spot]) end
	if capsule.amount <= 0 then
		self:giveBack(player, emptyItems[capsule.item], 1, capsule.quality)
		return
	end
	local inv = game.create_inventory(1)
	inv.insert{name=capsule.item, count=1, quality=IS.knownQuality(capsule.quality)}
	RC.contentToItemTags({resourceName=capsule.name, resourceAmount=capsule.amount}, inv[1])
	-- Resource of a removed mod: the tooltip can't name it, the content is kept anyway --
	if resourceProto(capsule.name) == nil then inv[1].set_tag("Infos", {resourceName=capsule.name, resourceAmount=capsule.amount}) end
	if player == nil or player.valid == false or player.insert(inv[1]) < 1 then
		self.ent.surface.spill_item_stack{position=self.ent.position, stack=inv[1], enable_looted=true, allow_belts=false}
	end
	inv.destroy()
end

-- Take the capsule out of an item stack into the magazine; returns nil or the message why not --
function XTR:insertStack(stack)
	local capsule, reason = XTR.readStack(stack)
	if capsule == nil then return {"gui-description." .. reason} end
	local proto, machine = resourceProto(capsule.name), self:machine()
	if machine ~= nil and canMine(machine.prototype, proto) == false then
		return {"gui-description.XTRNeedsMachine", proto.localised_name, machineList(proto)}
	end
	if #self.capsules >= config.magazine then return {"gui-description.XTRMagazineFull", config.magazine} end
	stack.clear()
	table.insert(self.capsules, capsule)
	return nil
end

-- Click on a place of the magazine. Capsule in the hand: insert it (all: also the others of this --
-- resource out of the inventory). Empty hand: take it out (all: everything), on a free place with --
-- all: insert what fits out of the inventory --
function XTR:capsuleClicked(player, index, all)
	self:prepare()
	local cursor, capsule = player.cursor_stack, self.capsules[index or 1]
	local name = nil
	if cursor ~= nil and cursor.valid_for_read then
		local new = XTR.readStack(cursor)
		local message = self:insertStack(cursor)
		if message ~= nil then
			player.print(message)
			return
		end
		name = new.name
	elseif capsule ~= nil then
		if all then
			while #self.capsules > 0 do self:giveCapsule(player, self.capsules[1]) end
		else
			self:giveCapsule(player, capsule)
		end
		self:sync()
		self.hold = true
		return
	elseif not all then
		return
	else
		name = self.capsule ~= nil and self.capsule.name or nil
	end
	local inv = all and player.get_main_inventory() or nil
	for i = 1, inv ~= nil and #inv or 0 do
		local new = XTR.readStack(inv[i])
		if new ~= nil and (name == nil or new.name == name) and self:insertStack(inv[i]) == nil then name = new.name end
	end
	if name == nil then return end
	self.hold = nil
	self:sync()
end

-------------------------------------------------- Magazine --------------------------------------------------

-- The better one first: rich sources, but ore that is nearly used up --
local function better(a, b)
	local proto = resourceProto(a.name)
	if proto ~= nil and proto.infinite_resource == true then return a.amount > b.amount end
	return a.amount < b.amount
end

-- Next capsule for slot 1: the wanted resource first, else the one that waits longest --
function XTR:chooseCapsule()
	local machine, best = self:machine(), nil
	local wanted = self.pull == "fixed" and self.pullName or self.target
	for _, capsule in ipairs(self.capsules) do
		local proto = resourceProto(capsule.name)
		if capsule.amount > 0 and proto ~= nil and (machine == nil or canMine(machine.prototype, proto)) then
			if best == nil or (best.name == capsule.name and better(capsule, best)) or (best.name ~= wanted and capsule.name == wanted) then best = capsule end
		end
	end
	return best
end

-- Which capsule works in slot 1 --
function XTR:setLead(capsule)
	if self.capsule == capsule then return end
	if self.capsule ~= nil then self:stopCapsule(self.capsule) end
	self.capsule = capsule
	if capsule == nil then return end
	if capsule.spot ~= nil then self:retire(self.slots[capsule.spot]) end
	self.target, self.usedUp = capsule.name, nil
	self:startCapsule(capsule, self.slots[1])
	self:renewMachine()
end

-- Machine for one more source, a copy of the one in slot 1 --
function XTR:openStation(slot, capsule)
	local main = self.slots[1]
	slot.capsule = capsule
	self:startCapsule(capsule, slot)
	if self:createMachine(slot, main.assemblerItemName, main.assemblerEnt.quality) == false then
		self:retire(slot)
		return
	end
	slot.count = 1
end

function XTR:retire(slot)
	local ent = slot.assemblerEnt
	if ent ~= nil and ent.valid then
		self:storeMachineContent(ent)
		ent.destroy()
	end
	self:removeChest(slot)
	if slot.capsule ~= nil then self:stopCapsule(slot.capsule) end
	slot.assemblerEnt, slot.assemblerItemName, slot.count, slot.scale, slot.capsule = nil, nil, nil, nil, nil
end

-- Decide which capsules work: after every change and once per second --
function XTR:sync()
	self:prepare()
	for _, capsule in ipairs(self.capsules) do self:readCapsule(capsule) end
	if self.capsule ~= nil and self.capsule.amount <= 0 then self:setLead(nil) end
	if self.capsule == nil then self:setLead(self:chooseCapsule()) end
	local main, lead = self.slots[1], self.capsule
	local proto = lead ~= nil and resourceProto(lead.name) or nil
	local places = 0
	if proto ~= nil and self:machine() ~= nil and isSource(proto) then places = math.min(main.count, self:lineMaxCount()) end

	-- Stop what is used up, another resource or too much --
	for i, slot in ipairs(self.slots) do
		if slot.capsule ~= nil and (i > places or slot.capsule.amount <= 0 or slot.capsule.name ~= lead.name) then self:retire(slot) end
	end
	if places > 0 then
		local waiting = {}
		for _, capsule in ipairs(self.capsules) do
			if capsule.spot == nil and capsule.amount > 0 and capsule.name == lead.name then table.insert(waiting, capsule) end
		end
		table.sort(waiting, better)
		for i = 2, places do
			if self.slots[i].capsule == nil and #waiting > 0 then self:openStation(self.slots[i], table.remove(waiting, 1)) end
		end
		-- More sources than machines: a clearly richer one takes the place of the weakest --
		if proto.infinite_resource == true and #waiting > 0 then
			local worst = lead
			for i = 2, places do
				local capsule = self.slots[i].capsule
				if capsule ~= nil and capsule.amount < worst.amount then worst = capsule end
			end
			if waiting[1].amount > worst.amount * config.swapFactor then
				if worst == lead then
					self:setLead(waiting[1])
				else
					local slot = self.slots[worst.spot]
					self:retire(slot)
					self:openStation(slot, waiting[1])
				end
			end
		end
	end
	self:copyModules()
	self:applyScale(main)
end

-- The modules of slot 1 also work in the machines of the other sources --
function XTR:copyModules()
	local machine = self:machine()
	local from = machine ~= nil and DA.moduleInv(machine) or nil
	if from == nil then return end
	for i = 2, #self.slots do
		local ent = self.slots[i].assemblerEnt
		local to = ent ~= nil and ent.valid and DA.moduleInv(ent) or nil
		for m = 1, to ~= nil and math.min(#to, #from) or 0 do
			local a, b = from[m], to[m]
			if a.valid_for_read == false then
				b.clear()
			elseif b.valid_for_read == false or a.name ~= b.name or a.quality.name ~= b.quality.name then
				b.set_stack{name=a.name, quality=a.quality.name, count=1}
			end
		end
	end
end

function XTR:lineModuleClicked(...)
	DA.lineModuleClicked(self, ...)
	self:copyModules()
end

-- Free places for capsules out of the depots: name and how many --
function XTR:wantedCapsules()
	local machine = self:machine()
	if self.pull == "off" or self.hold or machine == nil then return nil, 0 end
	local name = self.pull == "fixed" and self.pullName or self.target
	local proto = resourceProto(name)
	if proto == nil or canMine(machine.prototype, proto) == false then return nil, 0 end
	local count = isSource(proto) and math.min(self.slots[1].count, self:lineMaxCount()) or 1
	for _, capsule in ipairs(self.capsules) do
		if capsule.name == name and capsule.amount > 0 then count = count - 1 end
	end
	return name, math.max(0, math.min(count, config.magazine - #self.capsules))
end

function XTR:pullCapsules(net)
	local name, count = self:wantedCapsules()
	local proto, found = resourceProto(name), false
	for _ = 1, count do
		if CN.legacy() == false and net:itemBudget() < 1 then break end
		local capsule = CPD.take(net.dn or net, name, proto.infinite_resource == true)
		if capsule == nil then break end
		if CN.legacy() == false then net:spendItems(1) end
		CN.addTransfer(self, 1)
		table.insert(self.capsules, capsule)
		found = true
	end
	if found then self:sync() end
end

-- Empty catchers go into the Data Network to be used again --
function XTR:storeEmpty(net)
	for i = #self.capsules, 1, -1 do
		local capsule = self.capsules[i]
		if capsule.amount <= 0 and capsule.spot == nil and net:addItems(emptyItems[capsule.item], 1, capsule.quality) > 0 then table.remove(self.capsules, i) end
	end
end

-------------------------------------------------- Machines --------------------------------------------------

-- Machines that can be installed --
function XTR:lineMaxCount()
	local level = CN.researchLevel(self.ent.force, config.prefix, #config.maxCounts)
	return level > 0 and config.maxCounts[level] or config.baseCount
end

function XTR:minesSource()
	return self.capsule ~= nil and isSource(resourceProto(self.capsule.name))
end

-- Ore: one machine works like all of them. Sources: every one has a machine of its own --
function XTR:applyScale(slot)
	if slot.count == nil then return end
	local count = slot.count
	slot.count = self:minesSource() and 1 or math.min(count, self:lineMaxCount())
	DA.applyScale(self, slot)
	slot.count = count
end

function XTR:createMachine(slot, itemName, quality)
	if self.hiddenSurface == nil or self.hiddenSurface.valid == false then self:createHiddenSurface() end
	local ent = self.hiddenSurface.create_entity{name=prototypes.item[itemName].place_result.name, position=slot.position, force=self.ent.force, quality=quality, create_build_effect_smoke=false}
	if ent == nil then return false end
	slot.assemblerEnt, slot.assemblerItemName, slot.count = ent, itemName, 0
	slot.scalable = self:minesSource() or DA.isScalable(ent)
	slot.producedCounts = {}
	if slot.chest == nil or slot.chest.valid == false then
		slot.chest = self.hiddenSurface.create_entity{name="steel-chest", position=ent.drop_position, force=self.ent.force, create_build_effect_smoke=false}
	else
		slot.chest.teleport(ent.drop_position)
	end
	-- The next update switches it on --
	ent.disabled_by_script = self.paused == true or ANC.isFrozen(self.ent.surface) == true
	return true
end

function XTR:removeChest(slot)
	if slot.chest ~= nil and slot.chest.valid then
		self:storeInventory(slot.chest.get_inventory(defines.inventory.chest))
		slot.chest.destroy()
	end
	slot.chest = nil
end

-- A mining machine looks for resources and sets up its fluid boxes when it is built: after a change of --
-- the capsule the same machine is built again --
function XTR:renewMachine()
	local slot = self.slots[1]
	local old = self:machine()
	if old == nil then return end
	local modules, quality, item, count = {}, old.quality.name, slot.assemblerItemName, slot.count
	local inv = DA.moduleInv(old)
	for i = 1, inv ~= nil and #inv or 0 do
		if inv[i].valid_for_read then modules[i] = {name=inv[i].name, quality=inv[i].quality.name, count=1} end
	end
	self:storeMachineContent(old)
	old.destroy()
	slot.scale = nil
	self:createMachine(slot, item, quality)
	slot.count = count
	inv = DA.moduleInv(slot.assemblerEnt)
	for i, module in pairs(modules) do inv[i].set_stack(module) end
	self:applyScale(slot)
end

-- All machines with their modules to the player, their products into the Data Network --
function XTR:removeMachines(player)
	for _, slot in ipairs(self.slots) do
		if slot.station then self:retire(slot) end
	end
	self:takeOutMachines(self.slots[1], player)
	self:removeChest(self.slots[1])
end

-- Click on the machine: add the one in the hand (shift: as many as possible, another kind is --
-- swapped), empty hand: take one out (shift: all) --
function XTR:machineClicked(player, all)
	self:prepare()
	local slot, machine, cursor = self.slots[1], self:machine(), player.cursor_stack
	if cursor ~= nil and cursor.valid_for_read then
		local name, quality = cursor.name, cursor.quality.name
		local place = cursor.prototype.place_result
		if isMachine(place) == false then
			player.print({"gui-description.XTRWrongMachine"})
			return
		end
		-- It has to fit to one of the capsules, that one works then --
		local fits, proto = #self.capsules == 0, nil
		for _, capsule in ipairs(self.capsules) do
			local resource = resourceProto(capsule.name)
			if resource ~= nil then
				proto = proto or resource
				fits = fits or canMine(place, resource)
			end
		end
		if fits == false and proto ~= nil then
			player.print({"gui-description.XTRNeedsMachine", proto.localised_name, machineList(proto)})
			return
		end
		if machine ~= nil and (name ~= slot.assemblerItemName or quality ~= machine.quality.name) then
			self:removeMachines(player)
			machine = nil
		end
		if machine == nil then
			local lead = self.capsule ~= nil and resourceProto(self.capsule.name) or nil
			if lead ~= nil and canMine(place, lead) == false then self:setLead(nil) end
			if self:createMachine(slot, name, quality) == false then
				player.print({"gui-description.XTRWrongMachine"})
				return
			end
			if self.capsule == nil then self:setLead(self:chooseCapsule()) end
		end
		if slot.count >= self:lineMaxCount() then
			player.print({"gui-description.XTRMaxCount", slot.count})
			return
		end
		self:addStageMachines(slot, player, all and math.huge or 1)
		self:sync()
		return
	end
	if machine == nil then return end
	if all or slot.count <= 1 then
		self:removeMachines(player)
		return
	end
	self:giveBack(player, slot.assemblerItemName, 1, machine.quality)
	for _, entry in pairs(IS.inventoryEntries(DA.moduleInv(machine))) do self:giveBack(player, entry.name, entry.count, entry.quality) end
	slot.count = slot.count - 1
	self:sync()
end

-------------------------------------------------- Update --------------------------------------------------

function XTR:update()
	self.lastUpdate = game.tick
	if valid(self) == false then
		self:remove()
		return
	end
	self:prepare()
	if game.tick - self.lastCompleteUpdate >= 120 then
		self.lastCompleteUpdate = game.tick
		CN.updateAccessPoint(self, true)
		self.active = CN.isPowered(self.networkAccessPoint) == true
		self:updatePowerLink()
		self:syncSurfaceProperties()
		self:hideFromSurfaceList()
	end
	if game.tick - self.lastPollutionUpdate >= _eventTick1200 then
		self.lastPollutionUpdate = game.tick
		self:updatePollution()
	end

	local machine = self:machine()
	local net = self.active and CN.view(self) or nil
	if net ~= nil and CN.legacy() == false and net.coupled ~= true then net = nil end
	self.blocked = nil
	if machine ~= nil then
		self.wrongSurface = self:unmetSurfaceCondition(nil, machine.prototype) ~= nil or nil
		local off = self.paused == true or self.wrongSurface == true or ANC.throttleOff(self.MF)
		if net == nil then self.blocked = "offline" end
		for _, slot in ipairs(self.slots) do
			local ent = slot.assemblerEnt
			if ent ~= nil and ent.valid then
				if ent.disabled_by_script ~= off then ent.disabled_by_script = off end
				if net ~= nil then
					self:moveItems(net, slot)
					self:moveFluids(net, slot)
				end
			end
		end
	end

	-- Used up: the next capsule, out of the magazine or a depot. Research may allow more machines, --
	-- qualities and modules are read again --
	local wasMining = self.capsule ~= nil
	self:readAmount()
	local empty = self.capsule ~= nil and self.capsule.amount <= 0
	if empty or game.tick - (self.lastSync or 0) >= 60 then
		self.lastSync = game.tick
		self:sync()
		if net ~= nil then
			self:storeEmpty(net)
			self:pullCapsules(net)
		end
		if wasMining and self.capsule == nil then
			self.usedUp, self.hold = true, nil
			self:sourceEmpty()
		end
	end
	SB.updateFlow(self)
	self:updateLight()
end

function XTR:sourceEmpty()
	for _, player in pairs(self.ent.force.connected_players) do
		player.add_custom_alert(self.ent, {type="item", name="MFExtractor"}, {"gui-description.XTREmpty"}, true)
	end
end

function XTR:moveItems(net, slot)
	if slot.chest == nil or slot.chest.valid == false then return end
	local inv = slot.chest.get_inventory(defines.inventory.chest)
	for _, entry in ipairs(IS.inventoryEntries(inv)) do
		local added = net:addItems(entry.name, entry.count, entry.quality)
		if added > 0 then
			inv.remove{name=entry.name, quality=entry.quality, count=added}
			self.movedOut = (self.movedOut or 0) + added
		end
		if added < entry.count then self.blocked = net:itemBudget() < 1 and "bandwidth" or "full" end
	end
end

function XTR:moveFluids(net, slot)
	local machine = slot.assemblerEnt
	local proto = self.capsule ~= nil and resourceProto(self.capsule.name) or nil
	if proto == nil then return end
	local needed = proto.mineable_properties.required_fluid
	for i = 1, FB.count(machine) do
		local fluid = FB.get(machine, i)
		if fluid ~= nil and fluid.name ~= needed and fluid.amount > 0 then
			local added = net:addFluid(fluid.name, fluid.amount, fluid.temperature)
			if added > 0 then
				self.movedOut = (self.movedOut or 0) + added
				local left = fluid.amount - added
				FB.set(machine, i, left > 0.0001 and {name=fluid.name, amount=left, temperature=fluid.temperature} or nil)
			end
			if fluid.amount - added >= 1 then self.blocked = net:fluidBudget() < 1 and "bandwidth" or (#self:tanks(fluid.name) == 0 and "noTank" or "full") end
		end
	end
	if needed ~= nil then
		local missing = FB.capacity(machine, 1) - machine.get_fluid_count(needed)
		if missing >= 1 and self.paused ~= true then
			local amount, temperature = net:getFluid(needed, missing)
			if amount > 0 then
				local inserted = machine.insert_fluid{name=needed, amount=amount, temperature=temperature}
				if inserted < amount then self.dataNetwork:addFluid(needed, amount - inserted, temperature) end
			end
		end
		if machine.get_fluid_count(needed) < 1 then self.blocked = "needsFluid" end
	end
end

-- Deep Tanks for a fluid --
function XTR:tanks(name)
	local list = {}
	for _, tank in pairs(self.dataNetwork.DTKTable or {}) do
		if valid(tank) and (tank.filter == name or tank.inventoryFluid == name) then table.insert(list, tank) end
	end
	return list
end

-------------------------------------------------- State --------------------------------------------------

-- {level, reason} for the window and the light --
function XTR:workState()
	local function state(level, key, ...) return {level=level, reason={"gui-description.XTR" .. key, ...}} end
	local machine, capsule = self:machine(), self.capsule
	if capsule == nil then
		if self.usedUp then return state("bad", "Empty") end
		for _, other in ipairs(self.capsules or {}) do
			if resourceProto(other.name) == nil then return state("bad", "UnknownResource") end
		end
		return state("off", "InsertCapsule")
	end
	local proto = resourceProto(capsule.name)
	if proto == nil then return state("bad", "UnknownResource") end
	if machine == nil then return state("bad", "InsertMachine", machineList(proto)) end
	if self.paused == true then return state("off", "Paused") end
	if self.wrongSurface == true then return state("bad", "WrongSurface") end
	if self.blocked == "offline" then return state("bad", "Offline") end
	if machine.status == status.no_power then return {level="bad", reason={"gui-description.DAStatusNoPower"}} end
	if self.blocked == "needsFluid" then
		local needed = proto.mineable_properties.required_fluid
		return state("warn", "NeedsFluid", "[fluid=" .. needed .. "]", prototypes.fluid[needed].localised_name)
	end
	if self.blocked == "noTank" then return state("warn", "NoTank") end
	if self.blocked == "full" then return state("warn", "Full") end
	if self.blocked == "bandwidth" then return state("warn", "Bandwidth") end
	if machine.status == status.low_power then return state("warn", "LowPower") end
	return state("good", "Working")
end

function XTR:clearIcon()
	for _, icon in pairs(self.icons or {}) do rendering_destroy(icon) end
	self.icons, self.iconName = nil, nil
end

-- Alt mode: the resource that is being mined, like the recipe of an assembling machine --
function XTR:updateIcon()
	local name = self.capsule ~= nil and resourceProto(self.capsule.name) ~= nil and self.capsule.name or nil
	if name == self.iconName and (name == nil or rendering_is_valid(self.icons[2])) then return end
	self:clearIcon()
	if name == nil then return end
	local function draw(sprite, layer, scale)
		return rendering.draw_sprite{sprite=sprite, target=self.ent, surface=self.ent.surface, render_layer=layer, x_scale=scale, y_scale=scale, only_in_alt_mode=true}
	end
	self.icons = {draw("utility/entity_info_dark_background", "entity-info-icon", 2), draw("entity/" .. name, "entity-info-icon-above", 1.6)}
	self.iconName = name
end

function XTR:updateLight()
	self:updateIcon()
	local color = colors[self:workState().level]
	if color == nil or ANC.isFrozen(self.ent.surface) then
		rendering_destroy(self.light)
		self.light = nil
		return
	end
	if rendering_is_valid(self.light) == false then
		self.light = rendering.draw_animation{animation="MFExtractorLight", target=self.ent, surface=self.ent.surface, render_layer="higher-object-under", tint=color}
	end
	self.light.color = color
end
