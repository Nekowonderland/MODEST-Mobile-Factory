-- CABLE NETWORK --
-- Replaces the wireless Network Access Point radius with real cables (design document:
-- Dokumentation/Mobile Factory/Mobile factory netzwerk design.MD). Everything about the topology lives here:
--   * cables and network nodes (Access Points, devices, Network Storages) are registered by
--     tile position, so neighbours are found by table lookup and never by find_entities
--   * a surface whose topology changed is only flagged dirty; it is recomputed once on a
--     later tick (BFS + channel allocation), so a blueprint with 200 cables costs one pass
--   * devices only read the cached result (online, Access Point, bandwidth)
--   * transfers go through CN.view(), a bandwidth-limited view of local storage + pool
-- In legacy wireless mode (startup setting) none of this is used: CN.view() returns the plain
-- Data Network and CN.updateAccessPoint() falls back to the old closest-NAP search.

CN = CN or {}

local config = _mfNetworkConfig

-- Recompute a dirty surface at most every N ticks (bots placing cables one by one) --
local recomputeDelay = 10

-- Names of all cable entities → tier and color data (filled once by CN.buildNameTables) --
local cableInfos = nil
-- Priority values of devices --
CN.priority = {low=1, normal=2, high=3}

-------------------------------------------------- Basics --------------------------------------------------

-- Return true if the old wireless network is used --
function CN.legacy()
	return _mfLegacyWireless == true
end

-- Build the cable name lookup table --
function CN.buildNameTables()
	if cableInfos ~= nil then return end
	cableInfos = {}
	for _, tier in pairs(config.cableTiers) do
		for _, color in pairs(config.cableColors) do
			cableInfos[config.cableName(tier.name, color.name)] = {tier=tier.name, color=color.name, channels=tier.channels, bandwidth=tier.bandwidth, thin=tier.thin}
			cableInfos[config.undergroundName(tier.name, color.name)] = {tier=tier.name, color=color.name, channels=tier.channels, bandwidth=tier.bandwidth, thin=tier.thin, underground=tier.underground}
		end
	end
	-- Backbone (design document §21.3): no limits, its own "color" connects only to itself --
	local bb = config.backbone
	cableInfos[config.cableName(bb.name, "neutral")] = {tier=bb.name, color="backbone", channels=math.huge, bandwidth=math.huge, thin=false, backbone=true}
	cableInfos[config.undergroundName(bb.name, "neutral")] = {tier=bb.name, color="backbone", channels=math.huge, bandwidth=math.huge, thin=false, backbone=true, underground=bb.underground}
end

-- Return the tier/color infos of a cable entity name, or nil --
function CN.cableInfos(name)
	CN.buildNameTables()
	return cableInfos[name]
end

-- Return the node kind of an entity name: "ap", "device", "storage" or nil --
function CN.nodeKind(name)
	if config.accessPoints[name] ~= nil then return "ap" end
	local device = config.devices[name]
	if device == nil then return nil end
	if device.storage == true then return "storage" end
	return "device"
end

-- Return true if the entity name belongs to the cable network --
function CN.isNetworkEntity(name)
	return CN.cableInfos(name) ~= nil or CN.nodeKind(name) ~= nil
end

-- Return the cable network storage table --
function CN.data()
	if storage.mfNet == nil then CN.init() end
	return storage.mfNet
end

-- Create the storage tables --
function CN.init()
	storage.mfNet = storage.mfNet or {}
	local d = storage.mfNet
	d.cables = d.cables or {}           -- [unit] = cable record
	d.cells = d.cells or {}             -- [surface][x][y] = cable unit
	d.surfaceCables = d.surfaceCables or {} -- [surface][unit] = true
	d.nodes = d.nodes or {}             -- [unit] = node record (AP, device, storage)
	d.surfaceNodes = d.surfaceNodes or {} -- [surface][unit] = true
	d.nodeCells = d.nodeCells or {}     -- [surface][x][y] = node unit
	d.dirty = d.dirty or {}             -- [surface] = true
	d.lastCompute = d.lastCompute or {} -- [surface] = tick
	d.devState = d.devState or {}       -- [unit] = {online, ap, bandwidth, reason, net, dist}
	d.apState = d.apState or {}         -- [unit] = {active, used, max, devices, storages, nets}
	d.priority = d.priority or {}       -- [unit] = CN.priority value
	d.budget = d.budget or {}           -- [unit] = {value, tick} device bandwidth bucket
	d.uplink = d.uplink or {}           -- [ap unit] = {value, tick} coupling bandwidth bucket
	d.uplinkFlow = d.uplinkFlow or {}   -- [ap unit] = {moved, start, usage} measured coupling traffic
	d.hubLink = d.hubLink or {}         -- [hub unit] = terminal unit reached over the backbone
	d.viewMode = d.viewMode or {}       -- [player index] = true while the network view is on
	d.overlays = d.overlays or {}       -- [player index] = {LuaRenderObject}
	d.version = d.version or 0          -- incremented on every recompute
end

-- Return the tile key of a position --
local function tileOf(position)
	return math.floor(position.x), math.floor(position.y)
end

-- Get or create a 2D grid entry --
local function gridGet(grid, s, x, y)
	local g = grid[s]
	if g == nil then return nil end
	local col = g[x]
	if col == nil then return nil end
	return col[y]
end

local function gridSet(grid, s, x, y, value)
	grid[s] = grid[s] or {}
	grid[s][x] = grid[s][x] or {}
	grid[s][x][y] = value
	if value == nil and next(grid[s][x]) == nil then grid[s][x] = nil end
end

-- Return the tiles covered by an entity: x1, y1, x2, y2 (inclusive) --
local function footprint(ent)
	local box = ent.bounding_box
	local x1 = math.floor(box.left_top.x + 0.01)
	local y1 = math.floor(box.left_top.y + 0.01)
	local x2 = math.ceil(box.right_bottom.x - 0.01) - 1
	local y2 = math.ceil(box.right_bottom.y - 0.01) - 1
	if x2 < x1 then x2 = x1 end
	if y2 < y1 then y2 = y1 end
	return x1, y1, x2, y2
end

-- Return the list of tiles directly around a footprint (not the corners) --
local function ringTiles(x1, y1, x2, y2)
	local list = {}
	for x = x1, x2 do
		table.insert(list, {x, y1 - 1})
		table.insert(list, {x, y2 + 1})
	end
	for y = y1, y2 do
		table.insert(list, {x1 - 1, y})
		table.insert(list, {x2 + 1, y})
	end
	return list
end

-- Return the quality level of an entity (0 = normal) --
local function qualityLevel(ent)
	local ok, level = pcall(function() return ent.quality and ent.quality.level end)
	if ok and type(level) == "number" then return level end
	return 0
end
CN.qualityLevel = qualityLevel

-- Bandwidth factor of the quality of an entity --
function CN.qualityBandwidth(ent) return 1 + config.qualityBandwidthBonus * qualityLevel(ent) end

-- Return the channel limit of an Access Point entity, including the quality bonus --
function CN.apChannels(ent)
	local apType = config.accessPoints[ent.name]
	if apType == nil then return 0 end
	return math.floor(apType.channels * (1 + config.qualityChannelBonus * qualityLevel(ent)))
end

-- Return true if the node is a hub or a terminal (they take the backbone) --
local function takesBackbone(node)
	local apType = node.kind == "ap" and config.accessPoints[node.name] or nil
	return apType ~= nil and (apType.hub == true or apType.terminal == true)
end
CN.takesBackbone = takesBackbone

-- Return true if a node can be connected to this cable --
-- Access Points take every cable, devices only thin ones, except devices marked anyCable --
-- The backbone only connects to hubs and terminals (as their link to the pool, never as a root) --
-- An underground cable only connects on its open side --
local function nodeAcceptsCable(node, cable)
	if cable.underground ~= nil then
		local tx, ty = cable.x + cable.dirX, cable.y + cable.dirY
		if tx < node.x1 or tx > node.x2 or ty < node.y1 or ty > node.y2 then return false end
	end
	if cable.backbone == true then return takesBackbone(node) end
	if node.kind == "ap" or cable.thin == true then return true end
	local device = config.devices[node.name]
	return device ~= nil and device.anyCable == true
end
CN.nodeAcceptsCable = nodeAcceptsCable

-- Return the number of machines installed in a Data Assembler --
function CN.machineCount(obj)
	local machines = 0
	for _, slot in pairs(obj.slots or {}) do
		if slot.assemblerEnt ~= nil and slot.assemblerEnt.valid then machines = machines + 1 end
	end
	return machines
end

-- Return how many channels a device wants (Data Assembler: one per machinesPerChannel machines) --
function CN.channelsNeeded(node)
	local device = config.devices[node.name]
	if device == nil or device.machinesPerChannel == nil then return 1 end
	local obj = storage.dataAssemblerTable and storage.dataAssemblerTable[node.unit]
	if obj == nil or obj.slots == nil then return 1 end
	return math.max(1, math.ceil(CN.machineCount(obj) / device.machinesPerChannel))
end

-------------------------------------------------- Pocket research / costs --------------------------------------------------

-- Highest researched level of a technology line (prefix-1 .. prefix-max), cached per force for 60 ticks --
-- The cache only holds values derived from the game state, so it is the same on every client --
local researchCache = {}
function CN.researchLevel(force, prefix, max)
	if force == nil or force.valid == false or force.technologies == nil then return 0 end
	local key = force.index .. prefix
	local cached = researchCache[key]
	if cached ~= nil and game.tick - cached.tick < 60 then return cached.level end
	local level = 0
	for i = 1, max do
		local tech = force.technologies[prefix .. "-" .. i]
		if tech ~= nil and tech.researched == true then level = i else break end
	end
	researchCache[key] = {level=level, tick=game.tick}
	return level
end

-- Cost factor from the Pocket Stabilization research (1 = no reduction) --
function CN.pocketCostFactor(force)
	local stab = config.pocketStabilization
	local level = CN.researchLevel(force, stab.prefix, #stab.reduction)
	return 1 - (level > 0 and stab.reduction[level] or 0)
end

-- Bandwidth factor from the Pocket Throughput research --
function CN.throughputFactor(force)
	local tp = config.pocketThroughput
	return 1 + tp.bonus * CN.researchLevel(force, tp.prefix, tp.levels)
end

-- Extra Data Assembler slots from the Pocket Expansion research --
function CN.extraSlots(force)
	local ex = config.pocketExpansion
	return ex.slots * CN.researchLevel(force, ex.prefix, ex.levels)
end

-- Value of a runtime map setting multiplier (1 if the setting doesn't exist) --
local function globalMultiplier(name)
	local setting = settings.global ~= nil and settings.global[name] or nil
	if setting == nil or type(setting.value) ~= "number" then return 1 end
	return math.max(0, setting.value)
end

-- Count Items (or fluid units) crossing the pocket wall of a device --
function CN.addTransfer(obj, units)
	if obj == nil or units == nil or units == 0 or CN.legacy() then return end
	obj.pocketTransfer = math.max(0, (obj.pocketTransfer or 0) + units)
end

-- Return the pocket cost of a device for one AP update and reset its transfer counter --
-- Returns nil for devices without a pocket (they keep their fixed consumption) --
function CN.pocketCost(obj)
	if obj == nil or obj.ent == nil or obj.ent.valid == false then return nil end
	local def = config.pocket.devices[obj.ent.name]
	if def == nil then return nil end
	local upkeep = def.upkeep or 0
	if def.upkeepPower ~= nil then
		-- Process Line: every stage gets more expensive the more machines it holds --
		for _, slot in pairs(obj.slots or {}) do
			-- station: copy of the machines in slot 1 of an Extractor, already in its count --
			if slot.station ~= true and slot.assemblerEnt ~= nil and slot.assemblerEnt.valid then upkeep = upkeep + def.upkeepPerMachine * (slot.count or 1) ^ def.upkeepPower end
		end
	elseif def.upkeepPerMachine ~= nil then
		upkeep = def.upkeepPerMachine * CN.machineCount(obj)
	end
	local transfer = (obj.pocketTransfer or 0) * (config.pocket.transferPerItem + (def.sortPerItem or 0))
	local factor = CN.pocketCostFactor(obj.ent.force)
	upkeep = upkeep * globalMultiplier("MF-pocket-upkeep-multiplier") * factor
	transfer = transfer * globalMultiplier("MF-pocket-transfer-multiplier") * factor
	-- For the window of the device: per second (= AP update), averaged over a few seconds --
	local use = obj.pocketUse or {units=0, transfer=0}
	use.units = use.units + ((obj.pocketTransfer or 0) - use.units) * 0.25
	use.transfer = use.transfer + (transfer - use.transfer) * 0.25
	use.upkeep = upkeep
	obj.pocketUse = use
	obj.pocketTransfer = 0
	return upkeep + transfer
end

-- Two cable colors connect if they are equal or one of them is neutral --
local function colorsConnect(a, b)
	if a == "backbone" or b == "backbone" then return a == b end
	return a == b or a == "neutral" or b == "neutral"
end

-- Open side of an underground cable as a tile vector (entity direction, like pipe-to-ground) --
local function directionVector(direction)
	local dirs = defines.direction
	if direction == dirs.east then return 1, 0 end
	if direction == dirs.south then return 0, 1 end
	if direction == dirs.west then return -1, 0 end
	return 0, -1
end

-- Return true if a cable connects towards the tile (dx, dy) next to it: normal cables to all --
-- four sides, underground cables only on their open side --
local function opensTo(cable, dx, dy)
	if cable.underground == nil then return true end
	return cable.dirX == dx and cable.dirY == dy
end

-- Return true if two neighbouring cables connect: b lies at (dx, dy) from a --
local function cablesConnect(a, b, dx, dy)
	return colorsConnect(a.color, b.color) and opensTo(a, dx, dy) and opensTo(b, -dx, -dy)
end

-- Return the units of all cables a cable is connected to (4 neighbours + underground partner) --
local neighbourDirs = {{0, -1}, {1, 0}, {0, 1}, {-1, 0}}
local function connectedCables(d, s, cable)
	local list = {}
	for _, dir in pairs(neighbourDirs) do
		local other = gridGet(d.cells, s, cable.x + dir[1], cable.y + dir[2])
		if other ~= nil and d.cables[other] ~= nil and cablesConnect(cable, d.cables[other], dir[1], dir[2]) then
			table.insert(list, other)
		end
	end
	if cable.partner ~= nil and d.cables[cable.partner] ~= nil then table.insert(list, cable.partner) end
	return list
end

-- Pair the underground cables of a surface: the next underground of the same tier on the line --
-- behind the cable (opposite of its open side), within its range, facing back, same color. --
-- In the game the entity's own fluidbox pairing (same rules via connection categories) is used, --
-- so the network always matches what the player sees --
local function pairUndergrounds(d, s, cables)
	for unit, _ in pairs(cables) do
		local c = d.cables[unit]
		if c ~= nil and c.underground ~= nil then c.partner = nil end
	end
	for unit, _ in pairs(cables) do
		local c = d.cables[unit]
		if c ~= nil and c.underground ~= nil and c.partner == nil then
			-- Factorio 2.1: LuaEntity::neighbours became fluidbox_neighbours --
			local ok, neighbours = pcall(function() return c.ent.fluidbox_neighbours end)
			if ok and type(neighbours) == "table" then
				for _, group in pairs(neighbours) do
					for _, e in pairs(type(group) == "table" and group or {group}) do
						local o = e ~= nil and e.valid and e.unit_number or nil
						local oc = o and d.cables[o]
						if oc ~= nil and oc.underground ~= nil and o ~= unit and (math.abs(oc.x - c.x) + math.abs(oc.y - c.y)) > 1 then
							c.partner = o
						end
					end
				end
			else
				for k = 1, c.underground do
					local o = gridGet(d.cells, s, c.x - c.dirX * k, c.y - c.dirY * k)
					local oc = o and d.cables[o]
					if oc ~= nil and oc.underground ~= nil and oc.tier == c.tier then
						if oc.dirX == -c.dirX and oc.dirY == -c.dirY then
							if oc.partner == nil and oc.color == c.color then
								c.partner = o
								oc.partner = unit
							end
							break
						end
					end
				end
			end
		end
	end
end

-- Mark a surface for recomputation --
function CN.markDirty(surfaceIndex)
	if surfaceIndex == nil then return end
	CN.data().dirty[surfaceIndex] = true
end

-------------------------------------------------- Registration --------------------------------------------------

-- Choose the graphics variation of a cable from its connected neighbours --
-- Bit order: 1 = north, 2 = east, 4 = south, 8 = west (see prototypes/network/cables.lua) --
local function updateCableGraphics(cable)
	if cable == nil or cable.ent == nil or cable.ent.valid == false then return end
	-- Underground cables use the pipe-to-ground pictures of their direction --
	if cable.underground ~= nil then return end
	local d = CN.data()
	local mask = 0
	local dirs = {{0, -1, 1}, {1, 0, 2}, {0, 1, 4}, {-1, 0, 8}}
	for _, dir in pairs(dirs) do
		local nx, ny = cable.x + dir[1], cable.y + dir[2]
		local other = gridGet(d.cells, cable.s, nx, ny)
		if other ~= nil and d.cables[other] ~= nil and cablesConnect(cable, d.cables[other], dir[1], dir[2]) then
			mask = mask + dir[3]
		elseif gridGet(d.nodeCells, cable.s, nx, ny) ~= nil then
			-- Show a connection towards Access Points and devices as well --
			local node = d.nodes[gridGet(d.nodeCells, cable.s, nx, ny)]
			if node ~= nil and nodeAcceptsCable(node, cable) then
				mask = mask + dir[3]
			end
		end
	end
	cable.ent.graphics_variation = mask + 1
end

-- Update the graphics of a cable and its four neighbours --
local function updateGraphicsAround(s, x, y)
	local d = CN.data()
	for _, dir in pairs({{0, 0}, {0, -1}, {1, 0}, {0, 1}, {-1, 0}}) do
		local unit = gridGet(d.cells, s, x + dir[1], y + dir[2])
		if unit ~= nil then updateCableGraphics(d.cables[unit]) end
	end
end

-- Register a cable entity --
function CN.addCable(ent)
	local infos = CN.cableInfos(ent.name)
	if infos == nil or ent.unit_number == nil then return end
	local d = CN.data()
	local s = ent.surface.index
	local x, y = tileOf(ent.position)
	local bandwidth = infos.bandwidth * (1 + config.qualityBandwidthBonus * qualityLevel(ent))
	d.cables[ent.unit_number] = {ent=ent, unit=ent.unit_number, s=s, x=x, y=y, tier=infos.tier, color=infos.color, channels=infos.channels, bandwidth=bandwidth, thin=infos.thin, used=0}
	if infos.backbone == true then d.cables[ent.unit_number].backbone = true end
	if infos.underground ~= nil then
		local cable = d.cables[ent.unit_number]
		cable.underground = infos.underground
		cable.dirX, cable.dirY = directionVector(ent.direction)
	end
	gridSet(d.cells, s, x, y, ent.unit_number)
	d.surfaceCables[s] = d.surfaceCables[s] or {}
	d.surfaceCables[s][ent.unit_number] = true
	updateGraphicsAround(s, x, y)
	CN.markDirty(s)
end

-- Unregister a cable --
function CN.removeCable(unit)
	local d = CN.data()
	local cable = d.cables[unit]
	if cable == nil then return end
	if gridGet(d.cells, cable.s, cable.x, cable.y) == unit then
		gridSet(d.cells, cable.s, cable.x, cable.y, nil)
	end
	if d.surfaceCables[cable.s] ~= nil then d.surfaceCables[cable.s][unit] = nil end
	d.cables[unit] = nil
	updateGraphicsAround(cable.s, cable.x, cable.y)
	CN.markDirty(cable.s)
end

-- Register an Access Point, device or Network Storage entity --
function CN.addNode(ent)
	local kind = CN.nodeKind(ent.name)
	if kind == nil or ent.unit_number == nil then return end
	local d = CN.data()
	local s = ent.surface.index
	local x1, y1, x2, y2 = footprint(ent)
	d.nodes[ent.unit_number] = {ent=ent, unit=ent.unit_number, name=ent.name, kind=kind, s=s, x1=x1, y1=y1, x2=x2, y2=y2}
	for x = x1, x2 do
		for y = y1, y2 do
			gridSet(d.nodeCells, s, x, y, ent.unit_number)
		end
	end
	d.surfaceNodes[s] = d.surfaceNodes[s] or {}
	d.surfaceNodes[s][ent.unit_number] = true
	for _, tile in pairs(ringTiles(x1, y1, x2, y2)) do
		updateGraphicsAround(s, tile[1], tile[2])
	end
	CN.markDirty(s)
end

-- Unregister a node --
function CN.removeNode(unit)
	local d = CN.data()
	local node = d.nodes[unit]
	if node == nil then return end
	for x = node.x1, node.x2 do
		for y = node.y1, node.y2 do
			if gridGet(d.nodeCells, node.s, x, y) == unit then
				gridSet(d.nodeCells, node.s, x, y, nil)
			end
		end
	end
	if d.surfaceNodes[node.s] ~= nil then d.surfaceNodes[node.s][unit] = nil end
	d.nodes[unit] = nil
	d.devState[unit] = nil
	d.apState[unit] = nil
	d.budget[unit] = nil
	d.uplink[unit] = nil
	d.uplinkFlow[unit] = nil
	d.hubLink[unit] = nil
	for _, tile in pairs(ringTiles(node.x1, node.y1, node.x2, node.y2)) do
		updateGraphicsAround(node.s, tile[1], tile[2])
	end
	CN.markDirty(node.s)
end

-- Called after something was built (any build event, after the normal placement logic) --
function CN.onBuilt(event)
	local ent = event.created_entity or event.entity or event.destination
	if ent == nil or ent.valid == false or ent.type == "entity-ghost" then return end
	if CN.cableInfos(ent.name) ~= nil then
		CN.addCable(ent)
	elseif CN.nodeKind(ent.name) ~= nil then
		CN.addNode(ent)
	end
end

-- Called when an entity was rotated: an underground cable changes its open side --
function CN.onRotated(event)
	local ent = event.entity
	if ent == nil or ent.valid == false or ent.unit_number == nil then return end
	local cable = CN.data().cables[ent.unit_number]
	if cable == nil or cable.underground == nil then return end
	cable.dirX, cable.dirY = directionVector(ent.direction)
	updateGraphicsAround(cable.s, cable.x, cable.y)
	CN.markDirty(cable.s)
end

-- Called before something is removed (mined, destroyed, script destroyed) --
function CN.onRemoved(event)
	local ent = event.entity
	if ent == nil or ent.valid == false or ent.unit_number == nil then return end
	local d = CN.data()
	if d.cables[ent.unit_number] ~= nil then
		CN.removeCable(ent.unit_number)
	elseif d.nodes[ent.unit_number] ~= nil then
		-- Warn the force when an Access Point gets destroyed (design document §5.5) --
		if event.name == defines.events.on_entity_died and d.nodes[ent.unit_number].kind == "ap" and ent.force ~= nil then
			ent.force.print({"gui-description.MFNetAPDestroyed", "[gps=" .. ent.position.x .. "," .. ent.position.y .. "," .. ent.surface.name .. "]"})
		end
		CN.removeNode(ent.unit_number)
	end
end

-- Register every cable and node that exists (after a mod update or a configuration change) --
function CN.rebuildAll()
	CN.init()
	local d = CN.data()
	CN.buildNameTables()
	-- Forget everything and scan again: entities can be anywhere (MF surfaces and outside) --
	d.cables, d.cells, d.surfaceCables = {}, {}, {}
	d.nodes, d.surfaceNodes, d.nodeCells = {}, {}, {}
	d.devState, d.apState = {}, {}
	local names = {}
	for name, _ in pairs(cableInfos) do
		if prototypes.entity[name] ~= nil then table.insert(names, name) end
	end
	local nodeNames = {}
	for name, _ in pairs(config.accessPoints) do
		if prototypes.entity[name] ~= nil then table.insert(nodeNames, name) end
	end
	for name, _ in pairs(config.devices) do
		if prototypes.entity[name] ~= nil then table.insert(nodeNames, name) end
	end
	for _, surface in pairs(game.surfaces) do
		if string.sub(surface.name, 1, 10) ~= "DASurface_" then
			if #names > 0 then
				for _, ent in pairs(surface.find_entities_filtered{name=names}) do
					CN.addCable(ent)
				end
			end
			if #nodeNames > 0 then
				for _, ent in pairs(surface.find_entities_filtered{name=nodeNames}) do
					CN.addNode(ent)
				end
			end
		end
	end
	-- Remove budgets/priorities of entities that are gone --
	for unit, _ in pairs(d.priority) do
		if d.nodes[unit] == nil then d.priority[unit] = nil end
	end
	for _, s in pairs(game.surfaces) do
		d.dirty[s.index] = true
	end
end

-------------------------------------------------- Topology --------------------------------------------------

-- Return the Access Point object of an AP unit --
function CN.getAP(unit)
	if unit == nil then return nil end
	local ap = storage.networkAccessPointTable ~= nil and storage.networkAccessPointTable[unit] or nil
	if ap == nil and storage.terminalTable ~= nil then ap = storage.terminalTable[unit] end
	if ap == nil or ap.ent == nil or ap.ent.valid == false then return nil end
	return ap
end

-- Return the AP type flags of an AP object: hub / terminal --
function CN.isHub(ap)
	local apType = ap ~= nil and ap.ent ~= nil and ap.ent.valid and config.accessPoints[ap.ent.name] or nil
	return apType ~= nil and apType.hub == true
end
function CN.isTerminal(ap)
	local apType = ap ~= nil and ap.ent ~= nil and ap.ent.valid and config.accessPoints[ap.ent.name] or nil
	return apType ~= nil and apType.terminal == true
end

-- Return true if this Access Point is placed inside a Control Room (= a port to the pool) --
function CN.isPort(ap)
	if ap == nil or ap.ent == nil or ap.ent.valid == false or ap.MF == nil then return false end
	-- Hubs and terminals are wired, never ports --
	if CN.isHub(ap) or CN.isTerminal(ap) then return false end
	return ap.MF.ccS ~= nil and ap.MF.ccS.valid == true and ap.ent.surface == ap.MF.ccS
end

-- Return true if this Access Point stands outside of every Mobile Factory surface --
function CN.isOutside(ap)
	if ap == nil or ap.ent == nil or ap.ent.valid == false then return false end
	return getMFBySurface(ap.ent.surface) == nil
end

-- Return true if an AP can currently serve a network (used to pick between AP and backup) --
local function apAvailable(ap)
	if ap == nil then return false end
	if CN.isPort(ap) then return false end
	if ap.starved == true or EI.energy(ap) <= 0 then return false end
	return true
end

-- Recompute the cable networks of one surface --
function CN.recompute(s)
	local d = CN.data()
	d.dirty[s] = nil
	d.lastCompute[s] = game.tick
	d.version = d.version + 1

	local cables = d.surfaceCables[s] or {}
	local nodes = d.surfaceNodes[s] or {}

	-- Drop entities that are gone without an event (e.g. surface cleared) --
	for unit, _ in pairs(cables) do
		local cable = d.cables[unit]
		if cable == nil or cable.ent == nil or cable.ent.valid == false then
			cables[unit] = nil
			if cable ~= nil then
				if gridGet(d.cells, s, cable.x, cable.y) == unit then gridSet(d.cells, s, cable.x, cable.y, nil) end
				d.cables[unit] = nil
			end
		end
	end
	for unit, _ in pairs(nodes) do
		local node = d.nodes[unit]
		if node == nil or node.ent == nil or node.ent.valid == false then
			nodes[unit] = nil
			if node ~= nil then CN.removeNode(unit) end
		end
	end

	-- 0. Underground pairs --
	pairUndergrounds(d, s, cables)

	-- 1. Connected cable components (colors and underground open sides respected) --
	local comp = {}
	local comps = {}
	local nextId = 0
	for unit, _ in pairs(cables) do
		if comp[unit] == nil then
			nextId = nextId + 1
			local c = {id=nextId, cables={}, aps={}}
			comps[nextId] = c
			comp[unit] = nextId
			local queue = {unit}
			local head = 1
			while queue[head] ~= nil do
				local current = d.cables[queue[head]]
				head = head + 1
				current.used = 0
				current.dist = nil
				current.parent = nil
				table.insert(c.cables, current.unit)
				for _, other in pairs(connectedCables(d, s, current)) do
					if comp[other] == nil then
						comp[other] = nextId
						table.insert(queue, other)
					end
				end
			end
		end
	end

	-- 2. Find the cables around every node (backbone cables separately: they are no roots) --
	local apNodes = {}
	local endNodes = {}
	local hubNodes = {}
	for unit, _ in pairs(nodes) do
		local node = d.nodes[unit]
		node.adjacent = {}
		node.backbone = {}
		for _, tile in pairs(ringTiles(node.x1, node.y1, node.x2, node.y2)) do
			local cableUnit = gridGet(d.cells, s, tile[1], tile[2])
			local cable = cableUnit and d.cables[cableUnit]
			if cable ~= nil and nodeAcceptsCable(node, cable) then
				if cable.backbone == true then
					table.insert(node.backbone, cableUnit)
				else
					table.insert(node.adjacent, cableUnit)
				end
			end
		end
		-- Terminals mark the backbone components they touch, hubs look them up below --
		local apType = node.kind == "ap" and config.accessPoints[node.name] or nil
		if apType ~= nil and apType.terminal == true then
			for _, cableUnit in pairs(node.backbone) do
				local c = comps[comp[cableUnit]]
				if c ~= nil then c.terminal = c.terminal or unit end
			end
		elseif apType ~= nil and apType.hub == true then
			table.insert(hubNodes, node)
		end
		if node.kind == "ap" then
			table.insert(apNodes, node)
			for _, cableUnit in pairs(node.adjacent) do
				local c = comps[comp[cableUnit]]
				if c ~= nil then c.aps[unit] = true end
			end
		else
			table.insert(endNodes, node)
		end
	end
	table.sort(apNodes, function(a, b) return a.unit < b.unit end)

	-- 2b. Backbone cables remember whether they lead to a terminal (hover text, network view) --
	for _, c in pairs(comps) do
		for _, cableUnit in pairs(c.cables) do
			local cable = d.cables[cableUnit]
			if cable.backbone == true then cable.linked = c.terminal ~= nil end
		end
	end

	-- 2c. A hub reaches the pool if one of its backbone cables leads to a terminal --
	for _, node in pairs(hubNodes) do
		local terminal = nil
		for _, cableUnit in pairs(node.backbone) do
			local c = comps[comp[cableUnit]]
			if c ~= nil and c.terminal ~= nil and (terminal == nil or c.terminal < terminal) then terminal = c.terminal end
		end
		d.hubLink[node.unit] = terminal
	end

	-- 3. Pick the active AP of every component: the lowest unit_number that is available, --
	--    otherwise the lowest one at all (it then runs starved instead of going offline) --
	local domains = {} -- [ap unit] = {comps={}, roots={}}
	for id, c in pairs(comps) do
		local chosen, fallback = nil, nil
		for _, apNode in pairs(apNodes) do
			if c.aps[apNode.unit] == true then
				local ap = CN.getAP(apNode.unit)
				if ap ~= nil and CN.isPort(ap) == false then
					if fallback == nil then fallback = apNode.unit end
					if chosen == nil and apAvailable(ap) then chosen = apNode.unit end
				end
			end
		end
		c.activeAP = chosen or fallback
		if c.activeAP ~= nil then
			domains[c.activeAP] = domains[c.activeAP] or {comps={}}
			domains[c.activeAP].comps[id] = true
		end
	end

	-- 4. BFS from every active AP through its components: distance + parent per cable --
	for apUnit, domain in pairs(domains) do
		local apNode = d.nodes[apUnit]
		local queue = {}
		for _, cableUnit in pairs(apNode.adjacent) do
			local cable = d.cables[cableUnit]
			if domain.comps[comp[cableUnit]] == true and cable.dist == nil then
				cable.dist = 1
				cable.parent = nil
				table.insert(queue, cableUnit)
			end
		end
		local head = 1
		while queue[head] ~= nil do
			local current = d.cables[queue[head]]
			head = head + 1
			for _, other in pairs(connectedCables(d, s, current)) do
				local cable = d.cables[other]
				if cable.dist == nil and comp[other] == comp[current.unit] then
					cable.dist = current.dist + 1
					cable.parent = current.unit
					table.insert(queue, other)
				end
			end
		end
	end

	-- 5. Attach every device / storage to its closest reachable thin cable --
	local byAP = {}
	for _, node in pairs(endNodes) do
		local best = nil
		for _, cableUnit in pairs(node.adjacent) do
			local cable = d.cables[cableUnit]
			if cable.dist ~= nil and (best == nil or cable.dist < d.cables[best].dist or (cable.dist == d.cables[best].dist and cableUnit < best)) then
				best = cableUnit
			end
		end
		local state = {online=false, bandwidth=0, reason="noCable"}
		if best ~= nil and comps[comp[best]].activeAP ~= nil then
			local c = comps[comp[best]]
			state.ap = c.activeAP
			state.net = c.id
			state.cable = best
			state.dist = d.cables[best].dist + 1
			state.reason = "noChannel"
			byAP[c.activeAP] = byAP[c.activeAP] or {}
			table.insert(byAP[c.activeAP], {node=node, state=state})
		elseif #node.adjacent > 0 then
			state.reason = "noAP"
		end
		d.devState[node.unit] = state
	end

	-- 6. Channel allocation per AP: priority, then distance, then unit_number --
	for _, apNode in pairs(apNodes) do
		local apUnit = apNode.unit
		local apInfo = {active=domains[apUnit] ~= nil, used=0, max=CN.apChannels(apNode.ent), devices={}, storages={}, nets={}}
		if domains[apUnit] ~= nil then
			for id, _ in pairs(domains[apUnit].comps) do table.insert(apInfo.nets, id) end
		end
		local list = byAP[apUnit] or {}
		for _, entry in pairs(list) do
			entry.priority = d.priority[entry.node.unit] or CN.priority.normal
		end
		table.sort(list, function(a, b)
			if a.priority ~= b.priority then return a.priority > b.priority end
			if a.state.dist ~= b.state.dist then return a.state.dist < b.state.dist end
			return a.node.unit < b.node.unit
		end)
		for _, entry in pairs(list) do
			local state = entry.state
			-- A device may want several channels (Data Assembler); it gets as many as the
			-- whole path and the AP still have free, but at least one to be online --
			local wanted = CN.channelsNeeded(entry.node)
			local granted = math.min(wanted, apInfo.max - apInfo.used)
			local bandwidth = math.huge
			local cableUnit = state.cable
			while granted > 0 and cableUnit ~= nil do
				local cable = d.cables[cableUnit]
				granted = math.min(granted, cable.channels - cable.used)
				bandwidth = math.min(bandwidth, cable.bandwidth)
				cableUnit = cable.parent
			end
			state.channelsWanted = wanted
			state.channels = math.max(0, granted)
			if granted > 0 then
				cableUnit = state.cable
				while cableUnit ~= nil do
					local cable = d.cables[cableUnit]
					cable.used = cable.used + granted
					cableUnit = cable.parent
				end
				apInfo.used = apInfo.used + granted
				state.online = true
				state.bandwidth = bandwidth * granted
				state.reason = "ok"
				if entry.node.kind == "storage" then
					table.insert(apInfo.storages, entry.node.unit)
				else
					table.insert(apInfo.devices, entry.node.unit)
				end
			end
		end
		d.apState[apUnit] = apInfo
	end

	-- Refresh the network view of players looking at this surface --
	CN.refreshOverlays(s)
end

-- Called every tick: recompute dirty surfaces (throttled) --
function CN.tick()
	if CN.legacy() then return end
	local d = storage.mfNet
	if d == nil or next(d.dirty) == nil then return end
	for s, _ in pairs(d.dirty) do
		if game.tick - (d.lastCompute[s] or 0) >= recomputeDelay then
			if game.surfaces[s] == nil then
				d.dirty[s] = nil
			else
				CN.recompute(s)
			end
		end
	end
end

-------------------------------------------------- Device side --------------------------------------------------

-- Return the cached network state of an object's entity --
function CN.state(obj)
	if obj == nil or obj.ent == nil or obj.ent.valid == false then return nil end
	return CN.data().devState[obj.ent.unit_number]
end

-- Return true if the Access Point is coupled to a port in the Control Room (= pool access) --
function CN.isCoupled(ap)
	if ap == nil or ap.ent == nil or ap.ent.valid == false then return false end
	if CN.legacy() then return true end
	if CN.isPort(ap) then return true end
	-- The terminal belongs to the Mobile Factory, a hub reaches it over the backbone --
	if CN.isTerminal(ap) then return true end
	if CN.isHub(ap) then
		local terminal = CN.getAP(CN.data().hubLink[ap.ent.unit_number])
		return terminal ~= nil and terminal.dataNetwork == ap.dataNetwork
	end
	local port = CN.getAP(ap.uplinkPort)
	if port == nil or port.links == nil or port.links[ap.ent.unit_number] == nil then return false end
	if CN.isPort(port) == false or port.dataNetwork ~= ap.dataNetwork then return false end
	-- Planet rule: an AP outside the Mobile Factory only reaches the pool while the
	-- Mobile Factory is on the same surface, or through an Interplanetary Uplink --
	if CN.isOutside(ap) then
		local MF = port.MF
		if MF ~= nil and MF.ent ~= nil and MF.ent.valid == true and MF.ent.surface == ap.ent.surface then return true end
		return CN.remoteLink(ap) ~= nil
	end
	return true
end

-- Return the Interplanetary Uplink this Access Point needs to reach the pool right now, or nil. --
-- Everything that moves something past CN.view must respect its budget() and spend() --
function CN.remoteLink(ap)
	if ap == nil or ap.uplinkPort == nil or CN.legacy() then return nil end
	local port = CN.getAP(ap.uplinkPort)
	local MF = port ~= nil and port.MF or nil
	if MF == nil or MF.uplinks == nil or ap.ent == nil or ap.ent.valid == false then return nil end
	if MF.ent == nil or MF.ent.valid == false or MF.ent.surface == ap.ent.surface then return nil end
	local link = IPU.get(MF, ap.ent.surface.index)
	return link ~= nil and link:active() and link or nil
end

-- Return the Access Point serving this device, or nil if the device is offline --
-- needsPool: only return the AP if it is coupled to the pool --
function CN.getAccessPoint(obj, needsPool)
	local state = CN.state(obj)
	if state == nil or state.online ~= true then return nil end
	local ap = CN.getAP(state.ap)
	if ap == nil then return nil end
	if needsPool == true and CN.isCoupled(ap) == false then return nil end
	return ap
end

-- Find the Access Point of a device and keep the AP's object list up to date --
-- Return the AP (or nil) and whether it changed --
function CN.updateAccessPoint(obj, needsPool)
	if obj == nil or obj.ent == nil or obj.ent.valid == false then return nil, false end
	local old = obj.networkAccessPoint
	local new = nil
	if CN.legacy() then
		if valid(old) == true and obj.dataNetwork == old.dataNetwork then return old, false end
		new = obj.dataNetwork:getCloserNAP(obj)
	else
		if needsPool == nil then
			local device = config.devices[obj.ent.name]
			needsPool = device ~= nil and device.needsPool == true
		end
		new = CN.getAccessPoint(obj, needsPool)
	end
	if new == old then return new, false end
	if old ~= nil and old.objTable ~= nil then
		old.objTable[obj.ent.unit_number] = nil
	end
	obj.networkAccessPoint = new
	if new ~= nil and new.objTable ~= nil then
		new.objTable[obj.ent.unit_number] = obj
	end
	return new, true
end

-- Return true if devices of this Access Point may work --
-- Legacy mode: the AP needs Quatron. Cable mode: an AP without Quatron still works with --
-- strongly reduced bandwidth (CN.apFactor), so a network never stops completely --
function CN.isPowered(ap)
	if ap == nil or valid(ap) == false then return false end
	if CN.legacy() == false then return true end
	return EI.energy(ap) > 0
end

-- Refill a budget bucket: rate in units per second --
local function refill(bucket, rate)
	local elapsed = game.tick - bucket.tick
	if elapsed > 0 then
		bucket.value = math.min(rate * config.budgetSeconds, bucket.value + rate * elapsed / 60)
		bucket.tick = game.tick
	end
	return bucket
end
CN.refill = refill

-- Return the starvation factor of an AP: strongly reduced bandwidth without Quatron --
local function starvedFactor(ap)
	if ap ~= nil and (ap.starved == true or EI.energy(ap) <= 0) then return config.starvedFactor end
	return 1
end

-- Return the bandwidth factor of an AP: starvation, otherwise Quatron level bonus × Pocket --
-- Throughput research, capped at maxBandwidthFactor --
function CN.apFactor(ap)
	if ap == nil then return 1 end
	if starvedFactor(ap) < 1 then return config.starvedFactor end
	local levelFactor = 1 + config.quatronLevelBandwidthBonus * math.max(0, (EI.energyLevel(ap) or 1) - 1)
	local force = ap.ent ~= nil and ap.ent.valid and ap.ent.force or nil
	-- Unstable Dimensional Anchor (stage 1+, design document §22.4) --
	return math.min(config.maxBandwidthFactor, levelFactor * CN.throughputFactor(force)) * (ANC ~= nil and ANC.bandwidthFactor(ap.MF) or 1)
end

-- Return the uplink (coupling) bandwidth of an AP in units per second --
function CN.uplinkBandwidth(ap)
	local apType = config.accessPoints[ap.ent.name]
	local bandwidth = (apType and apType.bandwidth or 0) * (1 + config.qualityBandwidthBonus * qualityLevel(ap.ent))
	local port = CN.getAP(ap.uplinkPort)
	if port ~= nil then
		local portType = config.accessPoints[port.ent.name]
		local share = math.max(1, table_size(port.links or {}))
		local portBandwidth = (portType and portType.bandwidth or 0) * (1 + config.qualityBandwidthBonus * qualityLevel(port.ent))
		bandwidth = math.min(bandwidth, portBandwidth / share)
	end
	-- The level bonus of the AP counts, the port only limits when it is starved --
	bandwidth = bandwidth * CN.apFactor(ap) * starvedFactor(port)
	-- From another planet everything goes through the Interplanetary Uplink --
	local remote = CN.remoteLink(ap)
	return remote ~= nil and math.min(bandwidth, remote:bandwidth()) or bandwidth
end

-- Return the Network Storages that are online in the same AP domain as the device --
function CN.localStorages(ap)
	local list = {}
	if ap == nil or ap.ent == nil or ap.ent.valid == false then return list end
	local apInfo = CN.data().apState[ap.ent.unit_number]
	if apInfo == nil then return list end
	for _, unit in pairs(apInfo.storages) do
		local obj = storage.networkStorageTable and storage.networkStorageTable[unit]
		if obj ~= nil and valid(obj) == true then table.insert(list, obj) end
	end
	return list
end

-------------------------------------------------- Network View --------------------------------------------------
-- A view has the same item/fluid interface as the Data Network (DN), but every transfer is
-- limited by the device's channel bandwidth and, for the pool, by the AP's uplink bandwidth.
-- Local Network Storages are used first, the pool second (design document §7.3).

local View = {}
View.__index = View

-- Return the view of the network for a device, the Data Network in legacy mode, or nil --
function CN.view(obj)
	if CN.legacy() then return obj.dataNetwork end
	local state = CN.state(obj)
	if state == nil or state.online ~= true then return nil end
	local ap = obj.networkAccessPoint
	if ap == nil or valid(ap) == false or ap.ent.unit_number ~= state.ap then
		ap = CN.getAP(state.ap)
	end
	if CN.isPowered(ap) == false then return nil end
	local d = CN.data()
	local unit = obj.ent.unit_number
	d.budget[unit] = d.budget[unit] or {value=0, tick=game.tick}
	local v = setmetatable({}, View)
	v.obj = obj
	v.ap = ap
	-- The pool is the one of the Mobile Factory owning the Access Point --
	v.dn = ap.dataNetwork or obj.dataNetwork
	v.coupled = CN.isCoupled(ap)
	v.storages = CN.localStorages(ap)
	v.budget = refill(d.budget[unit], state.bandwidth * CN.apFactor(ap))
	if v.coupled and CN.isPort(ap) == false then
		d.uplink[ap.ent.unit_number] = d.uplink[ap.ent.unit_number] or {value=0, tick=game.tick}
		v.uplink = refill(d.uplink[ap.ent.unit_number], CN.uplinkBandwidth(ap))
		v.remote = CN.remoteLink(ap)
	end
	return v
end

-- Whole items the device may still move this moment (local storage only needs the channel) --
function View:itemBudget()
	local value = math.floor(self.budget.value)
	if #self.storages == 0 then
		value = math.min(value, self:uplinkBudget())
	end
	return math.max(0, value)
end

-- Whole items that may still go through the coupling --
function View:uplinkBudget()
	if self.coupled ~= true then return 0 end
	if self.uplink == nil then return math.huge end
	local value = math.max(0, math.floor(self.uplink.value))
	return self.remote ~= nil and math.min(value, self.remote:budget()) or value
end

-- Fluid amount that may still be moved (pool only) --
function View:fluidBudget()
	if self.coupled ~= true then return 0 end
	return math.max(0, math.min(self.budget.value, self:uplinkBudget()) * config.fluidPerUnit)
end

-- Spend device (and uplink) budget for Items moved to/from a pool storage directly --
function View:spendItems(count)
	self.budget.value = self.budget.value - count
	if self.uplink ~= nil then
		self.uplink.value = self.uplink.value - count
		CN.addUplinkFlow(self.ap.ent.unit_number, count)
		if self.remote ~= nil then self.remote:spend(count) end
	end
end

-- Count the units that went through the coupling of an AP (for the usage display) --
function CN.addUplinkFlow(unit, count)
	local d = CN.data()
	d.uplinkFlow = d.uplinkFlow or {}
	local flow = d.uplinkFlow[unit]
	if flow == nil then
		flow = {moved=0, start=game.tick, usage=0}
		d.uplinkFlow[unit] = flow
	end
	flow.moved = flow.moved + count
end

-- Return the measured usage of the coupling in percent, averaged over uplinkUsageWindow ticks --
-- (the bucket alone refills between two GUI updates and would almost always show 0 %) --
function CN.uplinkUsage(ap)
	local d = CN.data()
	d.uplinkFlow = d.uplinkFlow or {}
	local unit = ap.ent.unit_number
	local flow = d.uplinkFlow[unit]
	if flow == nil then
		flow = {moved=0, start=game.tick, usage=0}
		d.uplinkFlow[unit] = flow
	end
	local ticks = game.tick - flow.start
	if ticks >= config.uplinkUsageWindow then
		local rate = CN.uplinkBandwidth(ap)
		flow.usage = rate > 0 and math.min(100, flow.moved / (ticks / 60) / rate * 100) or 100
		flow.moved = 0
		flow.start = game.tick
	end
	return flow.usage
end

-- Spend budget for moved fluid --
function View:spendFluid(amount)
	self:spendItems(amount / config.fluidPerUnit)
end

-- Items available to this device --
function View:hasItem(item, quality)
	local amount = 0
	for _, ns in pairs(self.storages) do
		amount = amount + ns:hasItem(item, quality)
	end
	if self.coupled then amount = amount + self.dn:hasItem(item, quality) end
	return amount
end

-- Items spoiled at most by this share --
function View:freshItem(item, quality, share)
	local amount = 0
	for _, ns in pairs(self.storages) do amount = amount + ns:freshItem(item, quality, share) end
	if self.coupled then amount = amount + self.dn:freshItem(item, quality, share) end
	return amount
end

-- Take Items: local storage first, then the pool. Return amount and spoil percent --
function View:getItem(item, amount, quality, fresh)
	amount = math.min(amount, math.floor(self.budget.value))
	if amount <= 0 then return 0, 0 end
	local removed, spoilSum = 0, 0
	for _, ns in pairs(self.storages) do
		if removed >= amount then break end
		local got, spoil = ns:getItem(item, amount - removed, quality, fresh)
		removed = removed + got
		spoilSum = spoilSum + got * (spoil or 0)
	end
	self.budget.value = self.budget.value - removed
	if removed < amount and self.coupled then
		local fromPool = math.min(amount - removed, self:uplinkBudget())
		if fromPool > 0 then
			local got, spoil = self.dn:getItem(item, fromPool, quality, fresh)
			removed = removed + got
			spoilSum = spoilSum + got * (spoil or 0)
			self:spendItems(got)
		end
	end
	CN.addTransfer(self.obj, removed)
	return removed, removed > 0 and spoilSum / removed or 0
end

-- Check if Items can be stored --
function View:canAcceptItem(item, amount, quality)
	if self.budget.value < 1 then return false end
	for _, ns in pairs(self.storages) do
		if ns:canAccept(item, quality) then return true end
	end
	return self.coupled == true and self:uplinkBudget() >= 1 and self.dn:canAcceptItem(item, amount, quality)
end

-- Store Items: local storage first, then the pool. Return the amount stored --
function View:addItems(item, amount, quality, spoilPercent)
	amount = math.min(amount, math.floor(self.budget.value))
	if amount <= 0 then return 0 end
	local added = 0
	for _, ns in pairs(self.storages) do
		if added >= amount then break end
		added = added + ns:addItem(item, amount - added, quality, spoilPercent)
	end
	self.budget.value = self.budget.value - added
	if added < amount and self.coupled then
		local toPool = math.min(amount - added, self:uplinkBudget())
		if toPool > 0 then
			local stored = self.dn:addItems(item, toPool, quality, spoilPercent)
			added = added + stored
			self:spendItems(stored)
		end
	end
	CN.addTransfer(self.obj, added)
	return added
end

-- Put back Items that were taken but couldn't be used (never limited, never lost) --
function View:returnItems(item, amount, quality, spoilPercent)
	local added = 0
	for _, ns in pairs(self.storages) do
		if added >= amount then break end
		added = added + ns:addItem(item, amount - added, quality, spoilPercent)
	end
	if added < amount then
		added = added + self.dn:addItems(item, amount - added, quality, spoilPercent)
	end
	-- Returned Items never really left the network: no transfer cost, and the bandwidth spent
	-- by the getItem before is refunded (else a failed insert eats the budget of the device) --
	CN.addTransfer(self.obj, -added)
	if self.budget ~= nil then self.budget.value = self.budget.value + added end
	-- Uplink only when everything came from the pool (no local storage), never over-refund --
	if self.uplink ~= nil and #self.storages == 0 then
		self.uplink.value = self.uplink.value + added
		if self.remote ~= nil then self.remote:spend(-added) end
	end
	return added
end

-- Fluids only exist in the pool (Deep Tanks) --
function View:hasFluid(fluid)
	if self.coupled ~= true then return 0 end
	return self.dn:hasFluid(fluid)
end

function View:getFluid(fluid, amount)
	amount = math.min(amount, self:fluidBudget())
	if amount <= 0 then return 0 end
	local removed = self.dn:getFluid(fluid, amount)
	self:spendFluid(removed)
	CN.addTransfer(self.obj, removed / config.fluidPerUnit)
	return removed
end

function View:canAcceptFluid(fluid, amount)
	if self:fluidBudget() < 1 then return false end
	return self.dn:canAcceptFluid(fluid, amount)
end

function View:addFluid(fluid, amount, temperature)
	amount = math.min(amount, self:fluidBudget())
	if amount <= 0 then return 0 end
	local added = self.dn:addFluid(fluid, amount, temperature)
	self:spendFluid(added)
	CN.addTransfer(self.obj, added / config.fluidPerUnit)
	return added
end

-------------------------------------------------- Network View Mode (overlays) --------------------------------------------------

-- Color of a cable overlay by channel usage --
local function usageColor(cable)
	if cable.backbone == true then return cable.linked and {0.2, 0.9, 1, 0.6} or {0.5, 0.5, 0.5, 0.6} end
	if cable.dist == nil then return {0.5, 0.5, 0.5, 0.6} end
	if cable.used >= cable.channels then return {1, 0.1, 0.1, 0.7} end
	if cable.used > 0 then return {1, 0.8, 0.1, 0.6} end
	return {0.1, 1, 0.2, 0.5}
end

-- Destroy the overlay of a player --
function CN.clearOverlay(playerIndex)
	local d = CN.data()
	for _, obj in pairs(d.overlays[playerIndex] or {}) do
		rendering_destroy(obj)
	end
	d.overlays[playerIndex] = nil
end

-- Draw the overlay of a player around his position --
function CN.drawOverlay(player)
	local d = CN.data()
	CN.clearOverlay(player.index)
	if d.viewMode[player.index] ~= true then return end
	local s = player.surface.index
	local list = {}
	local px, py = player.position.x, player.position.y
	local count = 0
	for unit, _ in pairs(d.surfaceCables[s] or {}) do
		local cable = d.cables[unit]
		if cable ~= nil and math.abs(cable.x - px) < 48 and math.abs(cable.y - py) < 32 then
			count = count + 1
			if count > 2000 then break end
			table.insert(list, rendering.draw_rectangle{color=usageColor(cable), filled=true, left_top={cable.x + 0.3, cable.y + 0.3}, right_bottom={cable.x + 0.7, cable.y + 0.7}, surface=s, players={player}, render_layer="light-effect"})
		end
	end
	for unit, _ in pairs(d.surfaceNodes[s] or {}) do
		local node = d.nodes[unit]
		local state = d.devState[unit]
		if node ~= nil and node.kind ~= "ap" and state ~= nil and math.abs(node.x1 - px) < 48 and math.abs(node.y1 - py) < 32 then
			local color = state.online and {0.1, 1, 0.2, 0.9} or {1, 0.1, 0.1, 0.9}
			table.insert(list, rendering.draw_rectangle{color=color, width=2, filled=false, left_top={node.x1, node.y1}, right_bottom={node.x2 + 1, node.y2 + 1}, surface=s, players={player}})
		end
	end
	d.overlays[player.index] = list
end

-- Redraw the overlays of all players in view mode on this surface --
function CN.refreshOverlays(s)
	local d = CN.data()
	for index, on in pairs(d.viewMode) do
		local player = game.get_player(index)
		if on == true and player ~= nil and player.valid and player.surface.index == s then
			CN.drawOverlay(player)
		end
	end
end

-- Toggle the network view mode of a player --
function CN.toggleViewMode(player)
	local d = CN.data()
	if d.viewMode[player.index] == true then
		d.viewMode[player.index] = nil
		CN.clearOverlay(player.index)
		player.set_shortcut_toggled("MFNetworkView", false)
	else
		d.viewMode[player.index] = true
		CN.drawOverlay(player)
		player.set_shortcut_toggled("MFNetworkView", true)
	end
end

-- Keep the overlays following the players (called every 60 ticks) --
function CN.updateOverlays()
	local d = storage.mfNet
	if d == nil then return end
	for index, on in pairs(d.viewMode) do
		local player = game.get_player(index)
		if on == true and player ~= nil and player.valid then
			CN.drawOverlay(player)
		else
			d.viewMode[index] = nil
			CN.clearOverlay(index)
		end
	end
end

-------------------------------------------------- Hover infos --------------------------------------------------

-- Return a short status text of a cable --
function CN.cableText(cable)
	if cable.backbone == true then
		return cable.linked and {"gui-description.MFBackboneLinked"} or {"gui-description.MFBackboneNoTerminal"}
	end
	local text = {"", {"gui-description.MFCableChannels", cable.used or 0, cable.channels}, " · ", {"gui-description.MFCableBandwidth", cable.bandwidth}}
	if cable.dist == nil then
		table.insert(text, " · ")
		table.insert(text, {"gui-description.MFCableNoAP"})
	end
	return text
end

-- Return a short status text of a device/storage --
function CN.deviceText(unit)
	local state = CN.data().devState[unit]
	if state == nil then return {"gui-description.MFNetNoCable"} end
	if state.online == true then
		if (state.channelsWanted or 1) > 1 then
			return {"gui-description.MFNetOnlineChannels", Util.toRNumber(state.bandwidth), state.channels or 1, state.channelsWanted}
		end
		return {"gui-description.MFNetOnline", Util.toRNumber(state.bandwidth)}
	end
	if state.reason == "noChannel" then return {"gui-description.MFNetNoChannel"} end
	if state.reason == "noAP" then return {"gui-description.MFNetNoAP"} end
	return {"gui-description.MFNetNoCable"}
end

-- Show a small status text when a player hovers a cable or a network device --
function CN.onSelectedEntityChanged(event)
	if CN.legacy() then return end
	local player = game.get_player(event.player_index)
	if player == nil or player.valid == false then return end
	local ent = player.selected
	if ent == nil or ent.valid == false or ent.unit_number == nil then return end
	local d = CN.data()
	local text = nil
	local cable = d.cables[ent.unit_number]
	if cable ~= nil then
		text = CN.cableText(cable)
	elseif d.nodes[ent.unit_number] ~= nil and d.nodes[ent.unit_number].kind ~= "ap" then
		text = CN.deviceText(ent.unit_number)
	end
	if text ~= nil then
		rendering.draw_text{text=text, surface=ent.surface, target={entity=ent, offset={0, -0.9}}, color={1, 1, 1}, scale=1, alignment="center", players={player}, time_to_live=120, scale_with_zoom=true}
	end
end
