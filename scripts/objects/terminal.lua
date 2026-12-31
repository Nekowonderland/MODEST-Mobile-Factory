-- TERMINAL OBJECT --
-- Central terminal of a Mobile Factory level (design document §21). Every level (factory floor,
-- Control Room, Gun Deck, Energy Deck) has at most one. The terminal is an electric pole:
--   * player poles in reach connect to it like to any pole
--   * the script wires all terminals of a Mobile Factory together across the surfaces (copper,
--     red, green; invisible script wires), in a star around the hub terminal (Energy Deck first),
--     so the whole Mobile Factory is one electric and one circuit network
--   * the outer Dimensional Poles of a deployed Mobile Factory are wired to the hub as well
-- Terminals are created once per level by script (TRM.setupMF), can be mined and placed again
-- (one per level, only on a level of a Mobile Factory).
-- Cable network (design document §21.2): the terminal is an Access Point that always reaches the
-- pool. Devices may connect directly (accessPoints.MFTerminal channels), hubs reach it over the
-- backbone. It draws Quatron from the Internal Quatron Cube and recharges the hubs linked to it.
-- The class inherits everything else (consumption, signals, GUI) from NAP.

-- Create the Terminal base Object --
TRM = {
	ent = nil,
	player = "",
	MF = nil,
	entID = 0,
	key = nil, -- MF surface field of the level: "fS", "ccS", "gdS", "edS" or "pf_<planet>" (planet floor)
	updateTick = 60,
	lastUpdate = 0,
	-- Access Point part (see NAP) --
	dataNetwork = nil,
	networkAccessPoint = nil,
	objTable = nil,
	links = nil,
	consumption = 0,
	totalConsumption = 0,
	energyCharge = 0,
	energyLevel = 1,
	energyBuffer = 5000,
	starved = false,
}
-- Everything not defined here comes from the Access Point class --
setmetatable(TRM, {__index = function(_, key) return NAP[key] end})

-- Surface fields of the Mobile Factory levels, in hub order (the Energy Deck feeds everything); --
-- planet floors follow, see mfLevelKeys (utils/surface.lua) --
TRM.hubOrder = {"edS", "fS", "ccS", "gdS"}

-- Default terminal position of a level --
function TRM.defaultPosition(key)
	if planetOfKey(key) ~= nil then return _mfPlanetFloorTerminalPosition end
	return _mfNetworkConfig.terminal.positions[key] or {0, 0}
end

-- Wire connectors joined between terminals --
local function wireIDs()
	return {defines.wire_connector_id.pole_copper, defines.wire_connector_id.circuit_red, defines.wire_connector_id.circuit_green}
end

-- Return the surface field of a Mobile Factory level, or nil --
function TRM.keyOf(MF, surface)
	if MF == nil or surface == nil then return nil end
	for _, key in pairs(mfLevelKeys(MF)) do
		if MF[key] ~= nil and MF[key].valid == true and MF[key] == surface then return key end
	end
	return nil
end

-- Return the terminal entity of a level, or nil --
function TRM.get(MF, key)
	if MF == nil or MF.terminals == nil then return nil end
	local ent = MF.terminals[key]
	if ent ~= nil and ent.valid == true then return ent end
	return nil
end

-- Return the terminal of the Mobile Factory level a surface belongs to, or nil --
function TRM.forSurface(surface)
	local MF = getMFBySurface(surface)
	return TRM.get(MF, TRM.keyOf(MF, surface))
end

-- Return the hub terminal of a Mobile Factory: the Energy Deck one, otherwise the next level --
function TRM.hub(MF)
	for _, key in pairs(mfLevelKeys(MF)) do
		local ent = TRM.get(MF, key)
		if ent ~= nil then return ent end
	end
	return nil
end

-- Return true if a terminal entity may stay where it was placed: on a Mobile Factory level --
-- that has no other terminal --
function TRM.canPlace(entity)
	local MF = getMFBySurface(entity.surface)
	local key = TRM.keyOf(MF, entity.surface)
	if key == nil then return false end
	local existing = TRM.get(MF, key)
	return existing == nil or existing == entity
end

-- Wire two poles together (copper + both circuit colors), invisible and not editable by players --
function TRM.link(a, b)
	if a == nil or b == nil or a.valid == false or b.valid == false or a == b then return end
	for _, id in pairs(wireIDs()) do
		local ca = a.get_wire_connector(id, true)
		local cb = b.get_wire_connector(id, true)
		if ca ~= nil and cb ~= nil and ca.is_connected_to(cb, defines.wire_origin.script) == false then
			ca.connect_to(cb, false, defines.wire_origin.script)
		end
	end
end

-- Move the wires of an entity that goes away to another pole: everything that was wired to --
-- `old` (except the entities in `skip`) gets wired to `new` --
function TRM.takeOverWires(old, new, skip)
	if old == nil or new == nil or old.valid == false or new.valid == false then return end
	skip = skip or {}
	for _, id in pairs(wireIDs()) do
		local connector = old.get_wire_connector(id, false)
		local target = new.get_wire_connector(id, true)
		if connector ~= nil and target ~= nil then
			for _, connection in pairs(connector.connections) do
				local other = connection.target
				local owner = other ~= nil and other.valid and other.owner or nil
				if owner ~= nil and owner ~= new and skip[owner.unit_number or 0] ~= true and owner.surface == new.surface
					and other.is_connected_to(target) == false then
					other.connect_to(target, false, connection.origin)
				end
			end
		end
	end
end

-- Wire every terminal and every deployed outer pole of a Mobile Factory to its hub terminal --
function TRM.connectAll(MF)
	local hub = TRM.hub(MF)
	if hub == nil then return end
	for _, key in pairs(mfLevelKeys(MF)) do
		TRM.link(hub, TRM.get(MF, key))
	end
	for _, dEnt in pairs(MF.deployedEnts or {}) do
		if dEnt.outEntity ~= nil and dEnt.outEntity.valid == true and dEnt.outEntity.type == "electric-pole" then
			TRM.link(hub, dEnt.outEntity)
		end
	end
end

-- Areas a terminal must never block ({x1, y1, x2, y2}, per level): the factory floor center holds --
-- the deploy slots and the exit to the outside world, the Gun Deck link areas take the belts --
TRM.protectedAreas = {
	fS = {{-4, -5, 4, 5}, {3, -35, 9, -31}},
	gdS = {{-5, 6, 5, 10}},
}

-- Half size of the terminal (4x2 tiles) --
local halfW, halfH = 2, 1

-- Return true if a terminal at pos overlaps a protected area of the level --
local function blocksPortal(key, pos)
	for _, area in pairs(TRM.protectedAreas[key] or {}) do
		if pos.x + halfW > area[1] and pos.x - halfW < area[3] and pos.y + halfH > area[2] and pos.y - halfH < area[4] then return true end
	end
	return false
end

-- Return the free spot closest to pos (rings of growing radius), never on a portal --
local function findFreeSpot(surface, key, pos)
	for radius = 0, 40 do
		local best, bestDist = nil, math.huge
		for dx = -radius, radius do
			for dy = -radius, radius do
				if math.max(math.abs(dx), math.abs(dy)) == radius then
					-- Even size: the position is a tile corner --
					local p = {x=pos[1] + dx, y=pos[2] + dy}
					local dist = dx * dx + dy * dy
					if dist < bestDist and blocksPortal(key, p) == false and surface.can_place_entity{name="MFTerminal", position=p} then
						best, bestDist = p, dist
					end
				end
			end
		end
		if best ~= nil then return best end
	end
	return nil
end

-- Create the terminal of a level at its default position (nearest free spot if occupied) --
function TRM.create(MF, key)
	local surface = MF[key]
	if surface == nil or surface.valid == false then return nil end
	local pos = TRM.defaultPosition(key)
	local free = findFreeSpot(surface, key, pos)
	if free == nil then return nil end
	local ent = surface.create_entity{name="MFTerminal", position=free, force=getForce(MF.player), create_build_effect_smoke=false}
	if ent == nil then return nil end
	ent.last_user = MF.player
	local obj = TRM:new(ent)
	if obj ~= nil then storage.terminalTable[ent.unit_number] = obj end
	-- Tell the player when the default spot was taken (existing saves) --
	if math.abs(free.x - pos[1]) > 0.1 or math.abs(free.y - pos[2]) > 0.1 then
		local force = getForce(MF.player)
		if force ~= nil then
			force.print({"gui-description.MFTerminalMoved", "[gps=" .. free.x .. "," .. free.y .. "," .. surface.name .. "]"})
		end
	end
	return ent
end

-- Make sure every level of a Mobile Factory got its terminal once, migrate the old power --
-- bridges and wire everything together. Safe to call again (on construct, research, mod update) --
function TRM.setupMF(MF)
	if MF == nil or MF.fS == nil or MF.fS.valid == false then return end
	if storage.terminalTable == nil then storage.terminalTable = {} end
	MF.terminals = MF.terminals or {}
	MF.terminalsCreated = MF.terminalsCreated or {}
	for _, key in pairs(mfLevelKeys(MF)) do
		-- Created only once per level: a terminal the player mined stays mined --
		if MF.terminalsCreated[key] ~= true and MF[key] ~= nil and MF[key].valid == true then
			if TRM.get(MF, key) ~= nil or TRM.create(MF, key) ~= nil then
				MF.terminalsCreated[key] = true
			end
		end
	end
	TRM.migrateFloorTerminal(MF)
	removeLevelPortalTiles(MF)
	removeGunDeckExitTiles(MF)
	TRM.migrateIEC(MF)
	TRM.migrateIECSpot(MF)
	TRM.migrateDeployPoles(MF)
	TRM.removeGunDeckLinks(MF)
	TRM.connectAll(MF)
end

-------------------------------------------------- Migration --------------------------------------------------

-- Move a factory floor terminal still standing on the old default spot (0, -7) further north, --
-- out of the way of belts around the center (once; a terminal the player moved stays) --
function TRM.migrateFloorTerminal(MF)
	if MF.floorTerminalMoved == true then return end
	MF.floorTerminalMoved = true
	local ent = TRM.get(MF, "fS")
	if ent == nil or math.abs(ent.position.x) > 0.1 or math.abs(ent.position.y + 7) > 0.1 then return end
	local free = findFreeSpot(ent.surface, "fS", _mfNetworkConfig.terminal.positions.fS)
	if free ~= nil then ent.teleport(free) end
end

-- Move the Internal Energy Cube from the Control Room to the Energy Deck (once) --
function TRM.migrateIEC(MF)
	if MF.iecOnEnergyDeck == true then return end
	if MF.edS == nil or MF.edS.valid == false then return end
	local iec = MF.internalEnergyObj ~= nil and MF.internalEnergyObj.ent or nil
	if iec == nil or iec.valid == false then
		-- No cube placed (carried by the player): nothing to move --
		MF.iecOnEnergyDeck = true
		return
	end
	if iec.surface == MF.edS then MF.iecOnEnergyDeck = true return end
	local pos = MF.edS.find_non_colliding_position("InternalEnergyCube", _mfEnergyDeckIECPosition, 32, 1)
	if pos == nil then return end
	local new = MF.edS.create_entity{name="InternalEnergyCube", position=pos, force=iec.force, create_build_effect_smoke=false}
	if new == nil then return end
	new.last_user = MF.player
	new.energy = iec.energy
	storage.entsTable[iec.unit_number] = nil
	iec.destroy()
	MF.internalEnergyObj:setEnt(new)
	storage.entsTable[new.unit_number] = MF.internalEnergyObj
	MF.iecOnEnergyDeck = true
end

-- Move a cube still standing on the first Energy Deck spot (0, -7), right behind the terminal, to --
-- the current spot (once; a cube the player moved stays) --
function TRM.migrateIECSpot(MF)
	if MF.iecSpotMoved == true or MF.iecOnEnergyDeck ~= true then return end
	MF.iecSpotMoved = true
	local iec = MF.internalEnergyObj ~= nil and MF.internalEnergyObj.ent or nil
	if iec == nil or iec.valid == false or iec.surface ~= MF.edS then return end
	-- (the first spot snapped to a tile corner next to (0, -7)) --
	if math.abs(iec.position.x) > 1.5 or math.abs(iec.position.y + 7) > 1.5 then return end
	-- Out of the way first, so the cube does not collide with itself at the new spot --
	local old = iec.position
	iec.teleport({old.x + 50, old.y})
	local pos = MF.edS.find_non_colliding_position("InternalEnergyCube", _mfEnergyDeckIECPosition, 32, 1)
	iec.teleport(pos or old)
end

-- Add electric energy to the Internal Energy Cube (charge of removed buffer accumulators) --
local function refundEnergy(MF, amount)
	local iec = MF.internalEnergyObj ~= nil and MF.internalEnergyObj.ent or nil
	if iec == nil or iec.valid == false or amount == nil or amount <= 0 then return end
	iec.energy = math.min(iec.electric_buffer_size, iec.energy + amount)
end

-- Inner Dimensional Poles of the deploy slots are replaced by the terminal: their wires go to --
-- the factory floor terminal, the hidden buffer accumulators are removed (charge → cube) --
function TRM.migrateDeployPoles(MF)
	local terminal = TRM.get(MF, "fS")
	if terminal == nil then return end
	for k, inEnt in pairs(MF.innerEnts or {}) do
		if inEnt ~= nil and inEnt.valid == true and string.match(inEnt.name, "Pole") then
			local skip = {}
			local dEnt = MF.deployedEnts ~= nil and MF.deployedEnts[k] or nil
			if dEnt ~= nil and dEnt.outEntity ~= nil and dEnt.outEntity.valid then skip[dEnt.outEntity.unit_number] = true end
			TRM.takeOverWires(inEnt, terminal, skip)
			inEnt.destroy()
			MF.innerEnts[k] = nil
			if dEnt ~= nil then dEnt.inEntity = nil end
		end
	end
	for k, acc in pairs(MF.innerAccs or {}) do
		if acc ~= nil and acc.valid == true then
			refundEnergy(MF, acc.energy)
			acc.destroy()
		end
		MF.innerAccs[k] = nil
	end
	for _, dEnt in pairs(MF.deployedEnts or {}) do
		if dEnt.innerAcc ~= nil and dEnt.innerAcc.valid == true then
			refundEnergy(MF, dEnt.innerAcc.energy)
			dEnt.innerAcc.destroy()
		end
		if dEnt.outerAcc ~= nil and dEnt.outerAcc.valid == true then dEnt.outerAcc.destroy() end
		dEnt.innerAcc = nil
		dEnt.outerAcc = nil
	end
end

-- Gun Deck Poles and Belts were removed on 29.10.2026 (power runs over the terminals, items over --
-- the Data Network). Their prototypes are gone, so Factorio already deleted the entities on load; --
-- what is left are the old storage entries: every one is refunded with its recipe ingredients and --
-- the hazard-striped marker on the factory floor becomes normal floor (once) --
local gunDeckLinkRefund = {{name="DimensionalWire", count=5}, {name="DimensionalCircuit", count=5}}
function TRM.removeGunDeckLinks(MF)
	local count = 0
	for _, tableName in pairs({"gunDeckPoleTable", "gunDeckBeltTable"}) do
		for unit, link in pairs(storage[tableName] or {}) do
			if link.MF == MF then
				for _, e in pairs({link.ent, link.mirrorEnt, link.innerAcc, link.outerAcc}) do
					if e ~= nil and e.valid == true then e.destroy() end
				end
				storage[tableName][unit] = nil
				count = count + 1
			end
		end
		if storage[tableName] ~= nil and next(storage[tableName]) == nil then storage[tableName] = nil end
	end
	if count > 0 then
		local player = getPlayer(MF.player)
		local floorTerminal = TRM.get(MF, "fS")
		for _, stack in pairs(gunDeckLinkRefund) do
			local rest = stack.count * count
			if player ~= nil and player.valid == true then rest = rest - player.insert{name=stack.name, count=rest} end
			if rest > 0 and floorTerminal ~= nil then
				floorTerminal.surface.spill_item_stack{position=floorTerminal.position, stack={name=stack.name, count=rest}}
			end
		end
	end
	removeGunDeckLinkMarker(MF)
end

-------------------------------------------------- Object --------------------------------------------------

-- Constructor --
function TRM:new(object)
	if object == nil then return end
	local MF = getMFBySurface(object.surface)
	local key = TRM.keyOf(MF, object.surface)
	if key == nil then return end
	local t = {}
	local mt = {}
	setmetatable(t, mt)
	mt.__index = TRM
	t.ent = object
	t.MF = MF
	t.player = MF.player
	t.entID = object.unit_number
	t.key = key
	t.dataNetwork = MF.dataNetwork
	t.networkAccessPoint = t
	t.objTable = {}
	t.links = {}
	t.energyBuffer = t:apType().quatronBuffer
	MF.terminals = MF.terminals or {}
	MF.terminals[key] = object
	TRM.connectAll(MF)
	-- Script-created terminals raise no build event: register them in the cable network here --
	CN.addNode(object)
	UpSys.addObj(t)
	t:updateLights()
	return t
end

-- Reconstructor --
function TRM:rebuild(object)
	if object == nil then return end
	local mt = {}
	mt.__index = TRM
	setmetatable(object, mt)
end

-- Destructor: the other terminals are wired to a new hub if this one was the hub --
function TRM:remove()
	UpSys.removeObj(self)
	rendering_destroy(self.lights)
	if storage.terminalTable ~= nil then storage.terminalTable[self.entID] = nil end
	local MF = self.MF
	if MF ~= nil and MF.terminals ~= nil and (MF.terminals[self.key] == nil or MF.terminals[self.key].valid == false or MF.terminals[self.key] == self.ent) then
		-- The entity is still valid during the removal event: forget it before rewiring --
		MF.terminals[self.key] = nil
		TRM.connectAll(MF)
	end
end

-- Is valid --
function TRM:valid()
	return self.ent ~= nil and self.ent.valid == true
end

-- Update --
function TRM:update()
	self.lastUpdate = game.tick
	if valid(self) == false then
		self:remove()
		return
	end
	self.energyBuffer = self:apType().quatronBuffer
	self:updateLights()
	if CN.legacy() then return end
	self:pullQuatron()
	self:chargeHubs()
	self:updateTotalConsumption()
	self:removeConsumption()
	self:updateStarved()
	self:createDNSignals()
end

-- The console lights are an animation over the dark console: off while the level is at rest --
-- (the Dimensional Anchor calls TRM.refreshLights, UpSys skips objects on resting levels) --
function TRM:updateLights()
	if self.ent == nil or self.ent.valid == false then return end
	if rendering_is_valid(self.lights) == false then
		self.lights = rendering.draw_animation{animation = "MFTerminalLights", target = self.ent, surface = self.ent.surface, render_layer = "higher-object-under"}
	end
	self.lights.visible = ANC.isFrozen(self.ent.surface) ~= true
end

-- Lights of the terminal of one level --
function TRM.refreshLights(MF, key)
	local ent = TRM.get(MF, key)
	local obj = ent ~= nil and storage.terminalTable ~= nil and storage.terminalTable[ent.unit_number] or nil
	if obj ~= nil and obj.updateLights ~= nil then obj:updateLights() end
end

-- Take Quatron from the Internal Quatron Cube of the Mobile Factory (with its level) --
function TRM:pullQuatron()
	local iqc = self.MF ~= nil and self.MF.internalQuatronObj or nil
	if iqc == nil or iqc.ent == nil or iqc.ent.valid == false then return end
	local amount = math.min(EI.missingEnergy(self), EI.energy(iqc))
	if amount <= 0 then return end
	local added = EI.addEnergy(self, amount, EI.energyLevel(iqc) or 1)
	if added ~= nil and added > 0 then EI.removeEnergy(iqc, added) end
end

-- Access Points this terminal supplies with Quatron: the hubs on its backbone and, in the --
-- Control Room, the ports (they stand on no cable and have no other source there) --
function TRM:supplied()
	local list = self:hubs()
	if self.MF ~= nil and self.ent.surface == self.MF.ccS then
		for _, ap in pairs(storage.networkAccessPointTable or {}) do
			if valid(ap) == true and ap.MF == self.MF and CN.isPort(ap) then table.insert(list, ap) end
		end
	end
	return list
end

-- Recharge the hubs and ports (like a port its coupled APs) --
function TRM:chargeHubs()
	for _, hub in ipairs(self:supplied()) do
		if EI.energy(self) <= 0 then return end
		-- Read the level first: emptying the terminal resets it to 1 --
		local level = EI.energyLevel(self)
		local amount = math.min(EI.missingEnergy(hub), EI.energy(self))
		if amount > 0 then
			local added = EI.addEnergy(hub, amount, level)
			if added ~= nil and added > 0 then EI.removeEnergy(self, added) end
		end
		hub.portLevel = level
	end
end

-------------------------------------------------- GUI --------------------------------------------------

-- Levels a player can switch to: the factory floor and every other level that exists --
function TRM.levels(MF)
	local levels = {}
	local keys = {"fS", "ccS", "gdS", "edS"}
	for i, key in pairs(mfLevelKeys(MF)) do
		if i > #TRM.hubOrder then table.insert(keys, key) end
	end
	for _, key in pairs(keys) do
		local surface = MF[key]
		local unlocked = key ~= "ccS" or Util.technologyUnlocked("ControlCenter", getForce(MF.player)) ~= false
		if surface ~= nil and surface.valid == true and unlocked == true then table.insert(levels, key) end
	end
	return levels
end

-- Caption of a level button --
function TRM.levelCaption(key)
	local planetName = planetOfKey(key)
	if planetName ~= nil then
		local planet = prototypes.space_location[planetName]
		return {"gui-description.MFLevel-planet", planet ~= nil and planet.localised_name or planetName}
	end
	return {"gui-description.MFLevel-" .. key}
end

-- The network inventory view (Network Explorer function) needs the Network Explorer research --
function TRM:canShowInventory()
	local tech = self.ent.force.technologies["NetworkExplorer"]
	return tech == nil or tech.researched == true
end

-- Network Explorer view of this terminal: the NE functions work on this proxy (same data network);
-- the terminal is its own access point, everything else (apType, consumption, ...) comes from it --
function TRM:explorerView()
	local terminal = self
	return setmetatable({ent=self.ent, MF=self.MF, entID=self.entID, dataNetwork=self.dataNetwork, networkAccessPoint=self, active=CN.isPowered(self)},
		{__index=function(_, k) if NE[k] ~= nil then return NE[k] end return terminal[k] end})
end

-- Hubs of this level that reach the terminal over the backbone --
function TRM:hubs()
	local list = {}
	for hubUnit, terminalUnit in pairs(CN.data().hubLink) do
		local hub = terminalUnit == self.entID and CN.getAP(hubUnit) or nil
		if hub ~= nil then table.insert(list, hub) end
	end
	return list
end

-- Quatron per second the anchor, uplinks, all terminals, hubs, ports and coupled Access Points take out of the Internal Quatron Cube --
function TRM.quatronDemand(MF)
	local total = 0
	for _, terminal in pairs(storage.terminalTable or {}) do
		-- Levels at rest take nothing --
		if valid(terminal) == true and terminal.MF == MF and ANC.isFrozen(terminal.ent.surface) ~= true then
			total = total + (terminal.totalConsumption or 0)
			for _, hub in ipairs(terminal:supplied()) do
				total = total + (hub.totalConsumption or 0)
				-- A port passes Quatron on to its coupled Access Points --
				for unit, _ in pairs(CN.isPort(hub) and hub.links or {}) do
					local ap = CN.getAP(unit)
					if ap ~= nil and CN.isCoupled(ap) then total = total + (ap.totalConsumption or 0) end
				end
			end
		end
	end
	-- Interplanetary Uplinks: what their traffic costs right now --
	for _, uplink in pairs(MF ~= nil and MF.uplinks or {}) do total = total + (uplink.costRate or 0) end
	-- Dimensional Anchor: the lasting need, without refilling its buffer --
	local anchor = ANC.get(MF)
	local cube = MF ~= nil and MF.internalQuatronObj or nil
	if anchor ~= nil and anchor.stage ~= "off" and cube ~= nil then
		total = total + (anchor.demand or 0) / _mfAnchorQuatronEfficiency(EI.energyLevel(cube))
	end
	return total
end

-- Internal Quatron Cube: charge, capacity, demand (per second), reserve (seconds) and level + reason --
function TRM.quatronReserve(MF)
	local cube = MF ~= nil and MF.internalQuatronObj or nil
	local info = {level="bad", reason={"gui-description.DAStatusEmpty"}, charge=0, capacity=0, demand=TRM.quatronDemand(MF)}
	if cube ~= nil and cube.ent ~= nil and cube.ent.valid then info.charge, info.capacity = EI.energy(cube), EI.maxEnergy(cube) or 0 end
	if info.demand > 0 then info.reserve = info.charge / info.demand end
	if info.charge > 0 then
		info.level, info.reason = "good", {"gui-description.DAStatusOK"}
		if info.reserve ~= nil and info.reserve < 600 then info.level, info.reason = "warn", {"gui-description.TRMStatusQuatronLow", SB.duration(info.reserve)} end
	end
	return info
end

-- Quatron reserve and electric network of the whole Mobile Factory (window: access-point-gui.lua) --
-- quatron = NAP:quatronStatus of this terminal --
function TRM:updateTerminalStatus(GUITable, quatron)
	local rate = Util.toRNumber
	local info = TRM.quatronReserve(self.MF)
	SB.setState(GUITable, "Quatron", info, {"gui-description.DASumQuatron", rate(info.charge)})
	SB.setRow(GUITable, "MFQuatron", rate(info.charge) .. " / " .. rate(info.capacity), info.capacity > 0 and info.charge / info.capacity or 0, info.level)
	SB.setRow(GUITable, "MFConsumption", {"gui-description.DAValAPQuatron", rate(info.demand)})
	SB.setRow(GUITable, "MFReserve", info.reserve ~= nil and {"gui-description.DAValReserve", SB.duration(info.reserve)} or "-")

	local energy = {level="good", reason={"gui-description.DAStatusOK"}, satisfaction=0}
	local sub = self.ent.electric_network
	local network = sub ~= nil and sub.parent_network or nil
	if network ~= nil then
		energy.linked = true
		SB.readPower(energy, network)
	end
	SB.ratePower(energy)
	SB.setState(GUITable, "Energy", energy, {"gui-description.DASumEnergy", SB.percent(energy.satisfaction)})
	SB.setPowerRows(GUITable, energy)
end

-- Worst state of a level (terminal, hubs, Access Points, ports), so the level buttons show where something is wrong --
function TRM.levelStatus(MF, key)
	if ANC.isFrozen(MF[key]) then return {level="off", reason={"gui-description.AnchorLevelAtRest"}} end
	local ent = TRM.get(MF, key)
	local terminal = ent ~= nil and ent.valid and storage.terminalTable[ent.unit_number] or nil
	if terminal == nil or CN.legacy() then return nil end
	local states = {terminal:networkStatus()}
	-- Hubs, Access Points and ports standing on this level --
	for _, ap in pairs(storage.networkAccessPointTable or {}) do
		if valid(ap) == true and ap.ent.surface == MF[key] then
			table.insert(states, ap:networkStatus())
			table.insert(states, ap:quatronStatus())
		end
	end
	local worst = SB.worst(table.unpack(states))
	-- off = standby, here it would look like a level at rest --
	return worst.level == "off" and {level="good", reason=""} or worst
end

-- Level buttons: status, own level and levels at rest are locked --
function TRM:updateLevelButtons(GUITable, MF)
	for _, key in pairs(TRM.levels(MF)) do
		local button = GUITable.vars["TRM.Level" .. key]
		if button ~= nil and button.valid then
			local status = TRM.levelStatus(MF, key)
			local caption, tooltip = TRM.levelCaption(key), {"gui-description.MFLevelSwitchTT"}
			local here = MF[key] == self.ent.surface
			if here then tooltip = {"gui-description.MFLevelHere"} end
			if status ~= nil then
				caption = {"", SB.dot(status.level), caption}
				if status.level == "off" then tooltip = status.reason elseif status.level ~= "good" then tooltip = {"", tooltip, "\n", status.reason} end
			end
			button.caption = caption
			button.tooltip = tooltip
			button.enabled = here == false and ANC.isFrozen(MF[key]) ~= true
		end
	end
end

-- Tooltip Infos: the Access Point view or the network inventory (Network Explorer function),
-- plus the level switch (design document §21.12) --
function TRM:getTooltipInfos(GUITable, mainFrame, justCreated)
	local MFPlayer = GUITable.MFPlayer
	local inventory = MFPlayer ~= nil and MFPlayer.terminalView == "inventory" and self:canShowInventory()
	if inventory then
		NE.getTooltipInfos(self:explorerView(), GUITable, mainFrame, justCreated)
		if justCreated == true then
			GUITable.vars.GUITitle.caption = {"", Util.getLocEntityName(self.ent.name), " - ", {"gui-description.NetworkInventory"}}
		end
	else
		NAP.getTooltipInfos(self, GUITable, mainFrame, justCreated)
	end
	local MF = getMFBySurface(self.ent.surface)
	if MF == nil then return end
	if justCreated ~= true then
		self:updateLevelButtons(GUITable, MF)
		return
	end
	local frame = GAPI.addFrame(GUITable, "", mainFrame, "vertical")
	frame.style = "MFFrame1"
	frame.style.vertically_stretchable = true
	frame.style.minimal_width = 170
	frame.style.left_padding = 3
	frame.style.right_padding = 3
	-- Switch between the network view and the network inventory --
	GAPI.addSubtitle(GUITable, "", frame, {"gui-description.TerminalView"})
	local viewButton = GAPI.addSimpleButton(GUITable, "T.R.M.View", frame, inventory and {"gui-description.TerminalShowNetwork"} or {"gui-description.TerminalShowInventory"}, self:canShowInventory() and {"gui-description.TerminalViewTT"} or {"gui-description.TerminalViewLockedTT"}, false, {ID=self.entID})
	viewButton.style.horizontally_stretchable = true
	viewButton.style.bottom_margin = 6
	viewButton.enabled = self:canShowInventory()
	GAPI.addSubtitle(GUITable, "", frame, {"gui-description.MFLevelSwitch"})
	for _, key in pairs(TRM.levels(MF)) do
		local button = GAPI.addSimpleButton(GUITable, "T.R.M.Level" .. key, frame, "", "", false, {ID=self.entID, key=key})
		button.style.horizontally_stretchable = true
		button.style.horizontal_align = "left"
		GUITable.vars["TRM.Level" .. key] = button
	end
	self:updateLevelButtons(GUITable, MF)
	-- Fold the planet the Mobile Factory stands on into a new planet floor (design document §13.5) --
	local planetName, reason = pocketFoldState(MF)
	if planetName ~= nil then
		local costs = {""}
		for _, entry in pairs(pocketFoldCost(planetName)) do
			table.insert(costs, "[item=" .. entry[1] .. "]" .. entry[2] .. " ")
		end
		local planet = prototypes.space_location[planetName]
		local tooltip = reason ~= nil and {reason} or {"gui-description.PocketFoldTT", planet.localised_name, costs}
		local button = GAPI.addSimpleButton(GUITable, "T.R.M.Fold", frame, {"gui-description.PocketFold", planet.localised_name}, tooltip, false, {ID=self.entID})
		button.style.horizontally_stretchable = true
		button.style.top_margin = 6
		button.enabled = reason == nil
	end
end

-- Called if the Player interacted with the GUI --
function TRM.interaction(event, player)
	-- Network view <-> network inventory: the window is built again --
	if event.element.name == "T.R.M.View" then
		local MFPlayer = player ~= nil and getMFPlayer(player.name) or nil
		if MFPlayer == nil then return false end
		MFPlayer.terminalView = MFPlayer.terminalView ~= "inventory" and "inventory" or "network"
		return "rebuild"
	end
	if event.element.name == "T.R.M.Fold" then
		local obj = storage.terminalTable[event.element.tags.ID]
		if valid(obj) == false or player == nil then return false end
		local MF = getMFBySurface(obj.ent.surface)
		if MF == nil then return false end
		if player.name ~= MF.player and MF.locked == true then return false end
		-- Success closes the window (the new level shows up when it is opened again) --
		return foldPlanetFloor(MF, player)
	end
	if string.match(event.element.name, "T.R.M.Level") then
		local obj = storage.terminalTable[event.element.tags.ID]
		if valid(obj) == false or player == nil then return false end
		local MF = getMFBySurface(obj.ent.surface)
		if MF == nil then return false end
		if player.name ~= MF.player and MF.locked == true then return false end
		local key = event.element.tags.key
		if MF[key] == nil or MF[key] == obj.ent.surface then return false end
		teleportPlayerToLevel(player, MF, key)
		return true
	end
	return false
end
