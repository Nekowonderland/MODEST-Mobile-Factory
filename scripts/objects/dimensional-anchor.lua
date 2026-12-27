-- DIMENSIONAL ANCHOR OBJECT --
-- Design document §22: the crystal in the Control Room keeps every level of a Mobile Factory folded.
-- After the research MFDimensionalAnchor (map setting MF-anchor-enabled) the levels cost upkeep:
--   * upkeep per second = Σ (base per level + floor tiles × cost per tile), a level at rest pays a share
--   * paid from an internal buffer, refilled with Quatron from the Internal Quatron Cube (purity = efficiency)
--     and, in an emergency, with Dimensional Crystals from the anchor's own inventory
--   * buffer empty, escalation (design document §22.4, severity 1-3):
--       1 instability: bandwidth of every AP of the Mobile Factory reduced, machines on the levels (and in
--         the Data Assemblers) run every other second only; jumping blocked
--       2 contraction (after _mfAnchor.contractAfter s): everything outside the core square of a level is
--         frozen, players are pushed back into the core, the frozen area costs nothing
--       3 phase shift (after _mfAnchor.restAfter s): the foldable levels go to rest one after another
--         (priority list), players on them are moved to the Control Room
--     buffer recovered (_mfAnchor.unfoldAbove): back in reverse order, each step _mfAnchor.unfoldSeconds
--   * players can also fold a level to rest by hand (costs only _mfAnchor.restFactor of its upkeep)
-- A level at rest is frozen: its entities are disabled by script (storage.mfFrozenEntities), its MF
-- objects get no updates (UpSys.update) and the terminal doesn't let anyone in. The factory floor and the
-- Control Room never rest (_mfAnchor.fixed). Constants: _mfAnchor in utils/settings.lua.

-- Create the Dimensional Anchor base Object --
ANC = {
	ent = nil,
	player = "",
	MF = nil,
	entID = 0,
	updateTick = 60,
	lastUpdate = 0,
	charge = 0,          -- anchor units in the buffer
	maxCharge = 0,
	demand = 0,          -- current upkeep, units per second
	fullDemand = 0,      -- upkeep with every level unfolded (sizes the buffer)
	stage = "off",       -- "off", "stable", "low", "unstable", "contraction", "collapse"
	severity = 0,        -- escalation while the buffer is empty: 0 none, 1 instability, 2 contraction, 3 phase shift
	emptySeconds = 0,    -- seconds in a row with an empty buffer
	throttled = nil,     -- unit_number → machine running at half speed (stage 1)
	throttleScan = 0,
	contractScan = 0,
	borders = nil,       -- key → render object of the core border of a contracted level
	levels = nil,        -- key → {state = "active"|"rest"|"unfolding", auto = bool, readyAt = tick}
	priority = nil,      -- foldable level keys, first one goes to rest first
	areas = nil,         -- key → counted floor tiles
	areaTicks = nil,     -- key → tick of the last count
	lastFreeze = 0,
	warned = false,
	quatronPerSecond = 0,
	crystalsBurnt = 0,
}

-------------------------------------------------- Helpers --------------------------------------------------

-- Return the anchor object of a Mobile Factory, or nil --
function ANC.get(MF)
	if MF == nil then return nil end
	local obj = MF.anchorObj
	if obj ~= nil and obj.ent ~= nil and obj.ent.valid == true then return obj end
	return nil
end

-- Is the upkeep active for this Mobile Factory (setting on and anchor researched)? --
function ANC.enabled(MF)
	if settings.global["MF-anchor-enabled"].value ~= true then return false end
	return Util.technologyUnlocked("MFDimensionalAnchor", getForce(MF.player)) == true
end

-- Is this surface a level at rest (frozen)? --
function ANC.isFrozen(surface)
	return surface ~= nil and storage.mfFrozenSurfaces ~= nil and storage.mfFrozenSurfaces[surface.index] ~= nil
end

-- Does the anchor of this Mobile Factory forbid jumping (from stage 1, design document §22.7)? --
function ANC.blocksJump(MF)
	local obj = ANC.get(MF)
	return obj ~= nil and (obj.severity or 0) >= 1
end

-- Bandwidth factor of the Access Points of a Mobile Factory (stage 1+, CN.apFactor) --
function ANC.bandwidthFactor(MF)
	local obj = MF ~= nil and MF.anchorObj or nil
	if obj ~= nil and (obj.severity or 0) >= 1 then return _mfAnchor.unstableBandwidth end
	return 1
end

-- Off phase of the half-speed machines (stage 1+): every other second --
function ANC.throttleOff(MF)
	local obj = MF ~= nil and MF.anchorObj or nil
	return obj ~= nil and (obj.severity or 0) >= 1 and math.floor(game.tick / 60) % 2 == 1
end

-- Is this entity in a contracted area (stage 2)? --
function ANC.isContracted(ent)
	if storage.mfContracted == nil or ent == nil or ent.valid == false or ent.unit_number == nil then return false end
	local list = storage.mfContracted[ent.surface.index]
	return list ~= nil and list[ent.unit_number] ~= nil
end

-- Half size of the core square of a level, nil if the level doesn't contract --
function ANC.coreSize(key)
	if planetOfKey(key) ~= nil then return _mfAnchor.planetCore end
	return _mfAnchor.core[key]
end

local function outsideCore(pos, half)
	return pos.x < -half or pos.x > half or pos.y < -half or pos.y > half
end

-- Disable an entity by script if it isn't already; returns true if this call disabled it --
local function disable(ent)
	local ok, disabled = pcall(function() return ent.disabled_by_script end)
	return ok and disabled == false and pcall(function() ent.disabled_by_script = true end)
end

-- Tile names that count as floor: everything players can place, plus the floor tiles of the levels --
local floorTiles = nil
local function floorTileNames()
	if floorTiles ~= nil then return floorTiles end
	floorTiles = {}
	for name, tile in pairs(prototypes.tile) do
		if name ~= "VoidTile" and tile.items_to_place_this ~= nil and #tile.items_to_place_this > 0 then
			table.insert(floorTiles, name)
		end
	end
	for _, name in pairs({"tutorial-grid", "BuildTile", "lab-dark-1", "lab-dark-2", "lab-white"}) do
		if prototypes.tile[name] ~= nil then table.insert(floorTiles, name) end
	end
	return floorTiles
end

-- Levels the anchor holds (every existing level of the Mobile Factory) --
function ANC:levelKeys()
	local keys = {}
	for _, key in pairs(mfLevelKeys(self.MF)) do
		if self.MF[key] ~= nil and self.MF[key].valid == true then table.insert(keys, key) end
	end
	return keys
end

-- State table of a level (created on first use) --
function ANC:level(key)
	self.levels = self.levels or {}
	if self.levels[key] == nil then self.levels[key] = {state = "active"} end
	return self.levels[key]
end

-- Keep the priority list in sync with the levels: new planet floors go in front (they rest first) --
function ANC:syncPriority()
	local keys = self:levelKeys()
	local exists = {}
	for _, key in pairs(keys) do exists[key] = true end
	local list = {}
	for _, key in pairs(self.priority or {}) do
		if exists[key] == true and _mfAnchor.fixed[key] == nil then table.insert(list, key) end
	end
	local known = {}
	for _, key in pairs(list) do known[key] = true end
	local new = {}
	for _, key in pairs(keys) do
		if known[key] == nil and _mfAnchor.fixed[key] == nil and planetOfKey(key) ~= nil then table.insert(new, key) end
	end
	for _, key in pairs(_mfAnchor.priority) do
		if known[key] == nil and exists[key] == true then table.insert(list, key) end
	end
	for i = #new, 1, -1 do table.insert(list, 1, new[i]) end
	self.priority = list
end

-- Counted floor tiles of a level --
function ANC:levelArea(key)
	return (self.areas or {})[key] or 0
end

-- Count the floor of one level whose count is outdated (at most one level per update) --
function ANC:refreshAreas()
	self.areas = self.areas or {}
	self.areaTicks = self.areaTicks or {}
	for _, key in pairs(self:levelKeys()) do
		local last = self.areaTicks[key]
		if last == nil or game.tick - last >= _mfAnchor.areaRefresh * 60 then
			local half = ANC.coreSize(key)
			if self:level(key).contracted == true and half ~= nil then
				self.areas[key] = self.MF[key].count_tiles_filtered{area = {{-half, -half}, {half, half}}, name = floorTileNames()}
			else
				self.areas[key] = self.MF[key].count_tiles_filtered{name = floorTileNames()}
			end
			self.areaTicks[key] = game.tick
			return
		end
	end
end

-- Recount a level soon (tiles were placed or removed there) --
function ANC.areaChanged(surface)
	local MF = getMFBySurface(surface)
	local obj = ANC.get(MF)
	if obj == nil or obj.areaTicks == nil then return end
	local key = TRM.keyOf(MF, surface)
	if key ~= nil then obj.areaTicks[key] = nil end
end

-- Upkeep of one level in units per second (without the rest factor) --
function ANC:levelUpkeep(key)
	local multiplier = settings.global["MF-anchor-upkeep-multiplier"].value
	return (_mfAnchor.levelBase + self:levelArea(key) * _mfAnchor.perTile) * multiplier
end

-- Current upkeep and upkeep with everything unfolded --
function ANC:computeDemand()
	local demand, full = 0, 0
	for _, key in pairs(self:levelKeys()) do
		local cost = self:levelUpkeep(key)
		full = full + cost
		if self:level(key).state == "active" then
			demand = demand + cost
		else
			demand = demand + cost * _mfAnchor.restFactor
		end
	end
	self.demand = demand
	self.fullDemand = full
	self.maxCharge = math.max(_mfAnchor.minBuffer, full * _mfAnchor.bufferSeconds)
end

-------------------------------------------------- Rest --------------------------------------------------

-- Fold a level to rest: players out, entities and MF objects frozen --
function ANC:freeze(key, auto)
	local surface = self.MF[key]
	local state = self:level(key)
	if surface == nil or surface.valid == false or _mfAnchor.fixed[key] ~= nil then return end
	state.state = "rest"
	state.auto = auto == true
	state.readyAt = nil
	if ANC.isFrozen(surface) then return end
	-- Half-speed machines run again first (the freeze must see their real state) --
	self:unthrottle()
	-- Players on the level go to the Control Room --
	for _, player in pairs(game.players) do
		if player.valid and player.surface == surface then
			teleportPlayerToLevel(player, self.MF, "ccS")
			player.print({"gui-description.AnchorMovedOut", TRM.levelCaption(key)})
		end
	end
	-- Disable everything that isn't disabled already (remember it to enable exactly that again) --
	local frozen = {}
	for _, ent in pairs(surface.find_entities_filtered{}) do
		if ent.valid and ent.unit_number ~= nil and _mfAnchor.keepRunning[ent.name] == nil and ent.type ~= "character" and disable(ent) then
			frozen[ent.unit_number] = ent
		end
	end
	-- Machines of the Data Assemblers on this level stand on their hidden sub-surfaces --
	for _, da in pairs(storage.dataAssemblerTable or {}) do
		if da.ent ~= nil and da.ent.valid and da.ent.surface == surface then
			for _, slot in pairs(da.slots or {}) do
				local machine = slot.assemblerEnt
				if machine ~= nil and machine.valid and machine.disabled_by_script == false then
					machine.disabled_by_script = true
					frozen[machine.unit_number] = machine
				end
			end
		end
	end
	storage.mfFrozenSurfaces = storage.mfFrozenSurfaces or {}
	storage.mfFrozenEntities = storage.mfFrozenEntities or {}
	storage.mfFrozenSurfaces[surface.index] = true
	storage.mfFrozenEntities[surface.index] = frozen
	surface.freeze_daytime = true
	CN.markDirty(surface.index)
	TRM.refreshLights(self.MF, key)
end

-- Unfold a level at once --
function ANC:thaw(key)
	local surface = self.MF[key]
	local state = self:level(key)
	state.state = "active"
	state.auto = nil
	state.readyAt = nil
	if surface == nil or surface.valid == false then return end
	for _, ent in pairs((storage.mfFrozenEntities or {})[surface.index] or {}) do
		if ent.valid then ent.disabled_by_script = false end
	end
	if storage.mfFrozenSurfaces ~= nil then storage.mfFrozenSurfaces[surface.index] = nil end
	if storage.mfFrozenEntities ~= nil then storage.mfFrozenEntities[surface.index] = nil end
	surface.freeze_daytime = false
	CN.markDirty(surface.index)
	TRM.refreshLights(self.MF, key)
end

-- Start unfolding a level (it stays frozen until readyAt) --
function ANC:startUnfold(key)
	local state = self:level(key)
	if state.state ~= "rest" then return end
	state.state = "unfolding"
	state.readyAt = game.tick + _mfAnchor.unfoldSeconds * 60
end

-- Unfold every level at once and end every stage (upkeep switched off, anchor gone) --
function ANC:thawAll()
	for key, state in pairs(self.levels or {}) do
		if state.state ~= "active" then self:thaw(key) end
		if state.contracted == true then self:expand(key) end
	end
	self:unthrottle()
	self.severity = 0
	self.emptySeconds = 0
end

-------------------------------------------------- Stage 1: instability --------------------------------------------------

-- Machines on the levels run every other second: off = true disables them for this second. The list --
-- is rescanned every _mfAnchor.throttleRefresh s (only machines not disabled for another reason) --
function ANC:throttle(off)
	if self.throttled == nil or game.tick - (self.throttleScan or 0) >= _mfAnchor.throttleRefresh * 60 then
		self:unthrottle()
		local list = {}
		for _, key in pairs(self:levelKeys()) do
			local surface = self.MF[key]
			if ANC.isFrozen(surface) == false then
				for _, ent in pairs(surface.find_entities_filtered{type = _mfAnchor.throttleTypes}) do
					if ent.unit_number ~= nil and ent.disabled_by_script == false and ANC.isContracted(ent) == false then
						list[ent.unit_number] = ent
					end
				end
			end
		end
		self.throttled = list
		self.throttleScan = game.tick
	end
	for unit, ent in pairs(self.throttled) do
		if ent.valid then ent.disabled_by_script = off else self.throttled[unit] = nil end
	end
end

-- All half-speed machines run normally again --
function ANC:unthrottle()
	for _, ent in pairs(self.throttled or {}) do
		if ent.valid then ent.disabled_by_script = false end
	end
	self.throttled = nil
end

-------------------------------------------------- Stage 2: contraction --------------------------------------------------

-- Fold everything outside the core square of a level together. Safe to call again: picks up --
-- entities built there since (storage.mfContracted[surface] = unit_number → {ent, disabled}) --
function ANC:contract(key)
	local surface = self.MF[key]
	local half = ANC.coreSize(key)
	if surface == nil or surface.valid == false or half == nil or ANC.isFrozen(surface) then return end
	storage.mfContracted = storage.mfContracted or {}
	local list = storage.mfContracted[surface.index]
	if list == nil then
		self:unthrottle()
		list = {}
		storage.mfContracted[surface.index] = list
		local state = self:level(key)
		state.contracted = true
		state.expandAt = nil
		if self.areaTicks ~= nil then self.areaTicks[key] = nil end
		self.borders = self.borders or {}
		rendering_destroy(self.borders[key])
		self.borders[key] = rendering.draw_rectangle{color = {r = 0.6, g = 0.25, b = 1, a = 0.9}, width = 6, filled = false, left_top = {-half, -half}, right_bottom = {half, half}, surface = surface}
	end
	for _, ent in pairs(surface.find_entities_filtered{}) do
		if ent.valid and ent.unit_number ~= nil and list[ent.unit_number] == nil and ent.type ~= "character"
			and _mfAnchor.keepRunning[ent.name] == nil and outsideCore(ent.position, half) then
			list[ent.unit_number] = {ent = ent, disabled = disable(ent)}
		end
	end
	-- Machines of the Data Assemblers in the contracted area --
	for _, da in pairs(storage.dataAssemblerTable or {}) do
		if da.ent ~= nil and da.ent.valid and da.ent.surface == surface and outsideCore(da.ent.position, half) then
			for _, slot in pairs(da.slots or {}) do
				local machine = slot.assemblerEnt
				if machine ~= nil and machine.valid and list[machine.unit_number] == nil then
					list[machine.unit_number] = {ent = machine, disabled = disable(machine)}
				end
			end
		end
	end
end

-- Unfold the contracted area of a level again --
function ANC:expand(key)
	local surface = self.MF[key]
	local state = self:level(key)
	state.contracted = nil
	state.expandAt = nil
	if self.areaTicks ~= nil then self.areaTicks[key] = nil end
	if self.borders ~= nil then
		rendering_destroy(self.borders[key])
		self.borders[key] = nil
	end
	if surface == nil or surface.valid == false or storage.mfContracted == nil then return end
	for _, entry in pairs(storage.mfContracted[surface.index] or {}) do
		if entry.disabled == true and entry.ent.valid then entry.ent.disabled_by_script = false end
	end
	storage.mfContracted[surface.index] = nil
	self.throttled = nil
end

-- Push players out of the contracted areas back into the core --
function ANC:pushPlayers()
	for _, player in pairs(game.players) do
		local key = player.valid and TRM.keyOf(self.MF, player.surface) or nil
		local half = key ~= nil and ANC.coreSize(key) or nil
		if half ~= nil and self:level(key).contracted == true and outsideCore(player.position, half - 1) then
			local target = {x = math.max(-half + 2, math.min(half - 2, player.position.x)), y = math.max(-half + 2, math.min(half - 2, player.position.y))}
			target = player.surface.find_non_colliding_position("character", target, 10, 0.5) or target
			if player.driving and player.vehicle ~= nil then player.driving = false end
			player.teleport(target)
			player.create_local_flying_text{text = {"gui-description.AnchorContracted"}, position = target}
		end
	end
end

-- Next level to rest (priority order) and next one to unfold (reverse order), only auto-rested ones --
function ANC:nextToFreeze()
	for _, key in pairs(self.priority or {}) do
		if self:level(key).state == "active" then return key end
	end
	return nil
end
function ANC:nextToUnfold()
	local list = self.priority or {}
	for i = #list, 1, -1 do
		local state = self:level(list[i])
		if state.state == "unfolding" then return nil end
	end
	for i = #list, 1, -1 do
		local state = self:level(list[i])
		if state.state == "rest" and state.auto == true then return list[i] end
	end
	return nil
end

-------------------------------------------------- Object --------------------------------------------------

-- Constructor --
function ANC:new(object, MF)
	if object == nil or MF == nil then return end
	local t = {}
	local mt = {}
	setmetatable(t, mt)
	mt.__index = ANC
	t.ent = object
	t.MF = MF
	t.player = MF.player
	t.entID = object.unit_number
	t.levels = {}
	t.areas = {}
	t.areaTicks = {}
	MF.anchorObj = t
	-- Only Dimensional Crystals go in (emergency input) --
	local inv = object.get_inventory(defines.inventory.chest)
	for i = 1, #inv do inv.set_filter(i, "DimensionalCrystal") end
	t:syncPriority()
	UpSys.addObj(t)
	return t
end

-- Reconstructor --
function ANC:rebuild(object)
	if object == nil then return end
	local mt = {}
	mt.__index = ANC
	setmetatable(object, mt)
end

-- Destructor --
function ANC:remove()
	UpSys.removeObj(self)
	self:thawAll()
	rendering_destroy(self.crystal)
	if storage.anchorTable ~= nil then storage.anchorTable[self.entID] = nil end
	if self.MF ~= nil and self.MF.anchorObj == self then self.MF.anchorObj = nil end
end

-- Is valid --
function ANC:valid()
	return self.ent ~= nil and self.ent.valid == true
end

-- The anchor grew from 4x4 to 6x6 and got a new default spot (29.10.2026): an older one moves --
-- there once if nothing else stands there --
function ANC.moveToDefaultSpot(obj)
	local MF = obj.MF
	if MF.anchorSpot == 2 or obj.ent == nil or obj.ent.valid == false then return end
	MF.anchorSpot = 2
	MF.anchorResized = nil
	local ent, pos = obj.ent, _mfAnchor.position
	if ent.position.x == pos[1] and ent.position.y == pos[2] then return end
	local area = {{pos[1] - 3, pos[2] - 3}, {pos[1] + 3, pos[2] + 3}}
	for _, other in pairs(ent.surface.find_entities_filtered{area=area}) do
		if other ~= ent and string.sub(other.name, 1, 7) ~= "MFCable" then return end
	end
	ent.teleport(pos)
end

-- Create the anchor of a Mobile Factory in its Control Room (research MFDimensionalAnchor) --
function createDimensionalAnchor(MF)
	if MF.ccS == nil or MF.ccS.valid == false then return end
	if ANC.get(MF) ~= nil then ANC.moveToDefaultSpot(ANC.get(MF)) return end
	if storage.anchorTable == nil then storage.anchorTable = {} end
	local surface = MF.ccS
	-- The default spot first: find_non_colliding_position returns tile centers, a 6x6 entity snaps off them --
	local pos = _mfAnchor.position
	if surface.can_place_entity{name="MFDimensionalAnchor", position=pos} == false then
		pos = surface.find_non_colliding_position("MFDimensionalAnchor", pos, 9, 1) or pos
	end
	local ent = surface.create_entity{name="MFDimensionalAnchor", position=pos, force=getForce(MF.player), create_build_effect_smoke=false}
	if ent == nil then return end
	ent.last_user = MF.player
	ent.destructible = false
	ent.minable_flag = false
	local obj = ANC:new(ent, MF)
	if obj ~= nil then storage.anchorTable[ent.unit_number] = obj end
end

-- The crystal floats above the base as animation (the entity itself only shows the base): it --
-- spins faster and turns red the worse the anchor stands; recreated after rendering.clear --
local crystalSpeed = {off = 0.15, stable = 0.25, low = 0.35, unstable = 0.6, contraction = 0.9, collapse = 1.2}
local crystalTint = {contraction = {1, 0.85, 0.85}, collapse = {1, 0.65, 0.65}}
function ANC:updateCrystal()
	if rendering_is_valid(self.crystal) == false then
		self.crystal = rendering.draw_animation{animation = "MFDimensionalAnchorCrystal", target = self.ent, surface = self.ent.surface, render_layer = "higher-object-under"}
	end
	local stage = self.stage or "stable"
	self.crystal.animation_speed = crystalSpeed[stage] or crystalSpeed.stable
	self.crystal.color = crystalTint[stage] or {1, 1, 1}
end

-- Update (once per second) --
function ANC:update()
	self.lastUpdate = game.tick
	if valid(self) == false then
		self:remove()
		return
	end
	local MF = self.MF
	if MF == nil or MF.ccS == nil or MF.ccS.valid == false then return end
	self:updateCrystal()
	self:syncPriority()
	self:refreshAreas()

	-- Upkeep switched off: everything unfolds, nothing is paid --
	if ANC.enabled(MF) == false then
		self:thawAll()
		self.stage = "off"
		self.demand = 0
		self.quatronPerSecond = 0
		return
	end

	-- Levels whose unfolding is done --
	for key, state in pairs(self.levels or {}) do
		if state.state == "unfolding" and game.tick >= (state.readyAt or 0) then self:thaw(key) end
		if MF[key] == nil or MF[key].valid == false then self.levels[key] = nil end
	end

	-- Pay the upkeep of this second, then refill the buffer --
	self:computeDemand()
	self.charge = (self.charge or 0) - self.demand
	local iqc = MF.internalQuatronObj
	self.quatronPerSecond = 0
	if iqc ~= nil and iqc.ent ~= nil and iqc.ent.valid == true then
		local efficiency = _mfAnchorQuatronEfficiency(EI.energyLevel(iqc))
		local missing = self.maxCharge - self.charge
		local quatron = math.min(EI.energy(iqc), math.max(0, missing) / efficiency)
		if quatron > 0 then
			EI.removeEnergy(iqc, quatron)
			self.charge = self.charge + quatron * efficiency
			self.quatronPerSecond = quatron
		end
	end
	-- Emergency input: Dimensional Crystals while the buffer is low --
	local inv = self.ent.get_inventory(defines.inventory.chest)
	local burnt = 0
	while self.charge < self.maxCharge * _mfAnchor.crystalBelow and burnt < 10 and inv.get_item_count("DimensionalCrystal") > 0 do
		inv.remove{name="DimensionalCrystal", count=1}
		self.charge = self.charge + _mfAnchor.crystalValue
		self.crystalsBurnt = (self.crystalsBurnt or 0) + 1
		burnt = burnt + 1
	end
	self.charge = math.max(0, math.min(self.charge, self.maxCharge))

	-- Escalation while the buffer stays empty --
	local force = getForce(MF.player)
	local mfName = MF.name or MF.player
	self.severity = self.severity or 0
	local empty = self.charge <= 0 and self.demand > 0
	if empty then
		self.emptySeconds = (self.emptySeconds or 0) + 1
		local severity = 1
		if self.emptySeconds >= _mfAnchor.contractAfter then severity = 2 end
		if self.emptySeconds >= _mfAnchor.restAfter then severity = 3 end
		if severity > self.severity then
			self.severity = severity
			if force ~= nil then force.print({"gui-description.AnchorSeverity" .. severity, mfName}) end
		end
	else
		self.emptySeconds = 0
	end
	-- Stage 2: contract the levels (again every few seconds: new entities in the folded area) --
	if self.severity >= 2 and (empty or game.tick - (self.contractScan or 0) >= _mfAnchor.contractRefresh * 60) then
		local rescan = game.tick - (self.contractScan or 0) >= _mfAnchor.contractRefresh * 60
		for _, key in pairs(self:levelKeys()) do
			local state = self:level(key)
			if ANC.coreSize(key) ~= nil and state.expandAt == nil and ((empty and state.contracted ~= true) or (rescan and state.contracted == true)) then
				self:contract(key)
			end
		end
		if rescan then self.contractScan = game.tick end
	end
	-- Stage 3: one level after another goes to rest --
	if self.severity >= 3 and empty and game.tick - (self.lastFreeze or 0) >= _mfAnchor.freezeInterval * 60 then
		local key = self:nextToFreeze()
		if key ~= nil then
			self:freeze(key, true)
			self.lastFreeze = game.tick
			if force ~= nil then force.print({"gui-description.AnchorLevelRest", TRM.levelCaption(key)}) end
		end
	end
	-- Recovery in reverse order, one step at a time: rested levels, contracted areas, instability --
	for key, state in pairs(self.levels or {}) do
		if state.expandAt ~= nil and game.tick >= state.expandAt then self:expand(key) end
	end
	if self.charge >= self.maxCharge * _mfAnchor.unfoldAbove then
		self.warned = false
		local busy = false
		for _, state in pairs(self.levels or {}) do
			if state.state == "unfolding" or state.expandAt ~= nil then busy = true end
		end
		if busy == false then
			local key = self:nextToUnfold()
			local contracted = nil
			for _, k in pairs(self:levelKeys()) do
				if self:level(k).contracted == true and self:level(k).state == "active" then contracted = k end
			end
			if key ~= nil then
				self:startUnfold(key)
				if force ~= nil then force.print({"gui-description.AnchorLevelUnfold", TRM.levelCaption(key), _mfAnchor.unfoldSeconds}) end
			elseif contracted ~= nil then
				self:level(contracted).expandAt = game.tick + _mfAnchor.unfoldSeconds * 60
				if force ~= nil then force.print({"gui-description.AnchorLevelExpand", TRM.levelCaption(contracted), _mfAnchor.unfoldSeconds}) end
			elseif self.severity > 0 then
				self.severity = 0
				self:unthrottle()
				if force ~= nil then force.print({"gui-description.AnchorStable", mfName}) end
			end
		end
	end
	-- Stage 1: half-speed machines --
	if self.severity >= 1 then
		self:throttle(ANC.throttleOff(MF))
	elseif self.throttled ~= nil then
		self:unthrottle()
	end
	if self.severity >= 2 then self:pushPlayers() end

	-- Stage shown in the GUI --
	if self.severity > 0 then
		self.stage = ({"unstable", "contraction", "collapse"})[self.severity]
	elseif self.demand > 0 and self.charge < self.demand * _mfAnchor.warnSeconds then
		self.stage = "low"
		if self.warned ~= true and force ~= nil then
			force.print({"gui-description.AnchorLow", mfName, math.floor(self.charge / self.demand)})
			self.warned = true
		end
	else
		self.stage = "stable"
	end
end

-------------------------------------------------- GUI --------------------------------------------------

local stageColors = {off = _mfWhite, stable = _mfGreen, low = _mfYellow, unstable = _mfYellow, contraction = _mfOrange, collapse = _mfRed}

-- Seconds as m:ss --
local function clock(seconds)
	seconds = math.max(0, math.floor(seconds))
	return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

-- Tooltip Infos: buffer, upkeep and the levels with their rest buttons and priority --
function ANC:getTooltipInfos(GUITable, mainFrame, justCreated)
	if justCreated == true then
		GUITable.vars.GUITitle.caption = {"gui-description.AnchorTitle"}
	end
	-- Rebuilt on every update (few elements) --
	local frame = GAPI.addFrame(GUITable, "AnchorFrame", mainFrame, "vertical", true)
	frame.style = "MFFrame1"
	frame.style.vertically_stretchable = true
	frame.style.minimal_width = 420
	frame.style.left_padding = 3
	frame.style.right_padding = 3

	GAPI.addSubtitle(GUITable, "", frame, {"gui-description.Information"})
	GAPI.addLabel(GUITable, "", frame, {"gui-description.AnchorStage-" .. self.stage}, stageColors[self.stage] or _mfWhite, {"gui-description.AnchorStageTT"})
	if self.stage ~= "off" then
		local share = self.maxCharge > 0 and self.charge / self.maxCharge or 0
		GAPI.addLabel(GUITable, "", frame, {"gui-description.AnchorBuffer", Util.toRNumber(self.charge), Util.toRNumber(self.maxCharge)}, _mfOrange)
		GAPI.addProgressBar(GUITable, "", frame, "", nil, false, _mfPurple or _mfBlue, share, 400)
		GAPI.addLabel(GUITable, "", frame, {"gui-description.AnchorUpkeep", string.format("%.1f", self.demand), string.format("%.1f", self.fullDemand)}, _mfOrange, {"gui-description.AnchorUpkeepTT"})
		local iqc = self.MF.internalQuatronObj
		local level = (iqc ~= nil and iqc.ent ~= nil and iqc.ent.valid) and EI.energyLevel(iqc) or 1
		GAPI.addLabel(GUITable, "", frame, {"gui-description.AnchorQuatron", string.format("%.1f", self.quatronPerSecond or 0), string.format("%.1f", _mfAnchorQuatronEfficiency(level))}, _mfOrange)
		if self.demand > 0 then
			GAPI.addLabel(GUITable, "", frame, {"gui-description.AnchorLasts", clock(self.charge / self.demand)}, _mfOrange)
		end
	end
	local inv = self.ent.get_inventory(defines.inventory.chest)
	GAPI.addLabel(GUITable, "", frame, {"gui-description.AnchorCrystals", inv.get_item_count("DimensionalCrystal"), _mfAnchor.crystalValue}, _mfOrange, {"gui-description.AnchorCrystalsTT"})
	local button = GAPI.addSimpleButton(GUITable, "A.N.C.Crystals", frame, {"gui-description.AnchorInsertCrystals"}, {"gui-description.AnchorInsertCrystalsTT"}, false, {ID=self.entID})
	button.style.horizontally_stretchable = true

	-- Levels --
	GAPI.addSubtitle(GUITable, "", frame, {"gui-description.AnchorLevels"})
	local list = GAPI.addTable(GUITable, "", frame, 5)
	list.style.horizontal_spacing = 8
	for _, header in pairs({"AnchorColLevel", "AnchorColArea", "AnchorColUpkeep", "AnchorColState", "AnchorColActions"}) do
		GAPI.addLabel(GUITable, "", list, {"gui-description." .. header}, _mfYellow)
	end
	local rank = {}
	for i, key in pairs(self.priority or {}) do rank[key] = i end
	for _, key in pairs(self:levelKeys()) do
		local state = self:level(key)
		GAPI.addLabel(GUITable, "", list, TRM.levelCaption(key), _mfWhite)
		GAPI.addLabel(GUITable, "", list, tostring(self:levelArea(key)), _mfOrange)
		local cost = self:levelUpkeep(key)
		if state.state ~= "active" then cost = cost * _mfAnchor.restFactor end
		GAPI.addLabel(GUITable, "", list, string.format("%.1f/s", cost), _mfOrange)
		local stateText = {"gui-description.AnchorState-" .. state.state}
		if state.state == "unfolding" then stateText = {"gui-description.AnchorState-unfolding", clock(((state.readyAt or game.tick) - game.tick) / 60)} end
		if state.state == "rest" and state.auto == true then stateText = {"gui-description.AnchorState-restAuto"} end
		if state.state == "active" and state.contracted == true then
			stateText = state.expandAt ~= nil and {"gui-description.AnchorState-expanding", clock((state.expandAt - game.tick) / 60)} or {"gui-description.AnchorState-contracted", ANC.coreSize(key) * 2}
		end
		GAPI.addLabel(GUITable, "", list, stateText, state.state == "active" and _mfGreen or _mfYellow)
		local actions = GAPI.addFlow(GUITable, "", list, "horizontal")
		if _mfAnchor.fixed[key] ~= nil then
			GAPI.addLabel(GUITable, "", actions, {"gui-description.AnchorFixed"}, _mfWhite, {"gui-description.AnchorFixedTT"})
		else
			local tags = {ID=self.entID, key=key}
			local disabled = self.stage == "off"
			local b
			if state.state == "active" then
				b = GAPI.addSimpleButton(GUITable, "A.N.C.Rest" .. key, actions, {"gui-description.AnchorRest"}, {"gui-description.AnchorRestTT", math.floor(_mfAnchor.restFactor * 100)}, false, tags)
			elseif state.state == "rest" then
				b = GAPI.addSimpleButton(GUITable, "A.N.C.Unfold" .. key, actions, {"gui-description.AnchorUnfold"}, {"gui-description.AnchorUnfoldTT", _mfAnchor.unfoldSeconds}, false, tags)
			end
			if b ~= nil then b.enabled = not disabled end
			local up = GAPI.addSimpleButton(GUITable, "A.N.C.Up" .. key, actions, "▲", {"gui-description.AnchorPriorityUpTT"}, false, tags)
			up.style.width = 28
			up.enabled = (rank[key] or 1) > 1
			local down = GAPI.addSimpleButton(GUITable, "A.N.C.Down" .. key, actions, "▼", {"gui-description.AnchorPriorityDownTT"}, false, tags)
			down.style.width = 28
			down.enabled = (rank[key] or 0) < #(self.priority or {})
		end
	end
end

-- Called if the Player interacted with the GUI --
function ANC.interaction(event, player)
	local obj = storage.anchorTable ~= nil and storage.anchorTable[event.element.tags.ID] or nil
	if valid(obj) == false or player == nil then return end
	local MF = obj.MF
	if player.name ~= MF.player and MF.locked == true then return end
	local name = event.element.name
	local key = event.element.tags.key
	if name == "A.N.C.Crystals" then
		local count = player.get_item_count("DimensionalCrystal")
		if count > 0 then
			local inserted = obj.ent.insert{name="DimensionalCrystal", count=count}
			if inserted > 0 then player.remove_item{name="DimensionalCrystal", count=inserted} end
		end
	elseif string.match(name, "^A%.N%.C%.Rest") then
		if obj.stage ~= "off" then obj:freeze(key, false) end
	elseif string.match(name, "^A%.N%.C%.Unfold") then
		obj:startUnfold(key)
	elseif string.match(name, "^A%.N%.C%.Up") or string.match(name, "^A%.N%.C%.Down") then
		local list = obj.priority or {}
		for i, k in pairs(list) do
			if k == key then
				local j = string.match(name, "^A%.N%.C%.Up") and i - 1 or i + 1
				if list[j] ~= nil then list[i], list[j] = list[j], list[i] end
				break
			end
		end
	end
end
