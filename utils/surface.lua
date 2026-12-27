-------------- SURFACES UTILITIES -------------------

-- Create the Mobile Factory internal surface --
function createMFSurface(MF)
	-- Test if the surface is not already created --
	local testSurface = game.get_surface(_mfSurfaceName .. MF.player)
	if testSurface ~= nil then MF.fS = testSurface return end
	-- Create settings --
	local mfSurfaceSettings = {
		default_enable_all_autoplace_controls = false,
		property_expression_names = {cliffiness = 0},
		peaceful_mode = true,
		autoplace_settings = {tile = {settings = { ["VoidTile"] = {frequency="normal", size="normal", richness="normal"} }}},
		starting_area = "none",
	}
	-- Set surface setting --
	local newSurface = game.create_surface(_mfSurfaceName .. MF.player, mfSurfaceSettings)
	-- The pocket carries the surface properties of the world it was folded out of --
	applyPlanetProperties(newSurface, originPlanet(MF))
	newSurface.always_day = false
	newSurface.daytime = game.get_surface("nauvis").daytime
	newSurface.wind_speed = 0
	-- Generate surface --
	newSurface.request_to_generate_chunks({0,0},4)
	newSurface.force_generate_chunk_requests()
	-- F2: VoidTile has no autoplace expression so terrain generates as grass; fill manually
	createTilesSurface(newSurface, -150, -150, 150, 150, "VoidTile")
	-- Set tiles --
	createTilesSurface(newSurface, -50, -50, 50, 50, "tutorial-grid")
	createTilesSurface(newSurface, -3, -4, 3, 4, "concrete")
	createTilesSurface(newSurface, -1, -1, 1, 1, "refined-hazard-concrete-right")
	-- Save variable --
	MF.fS = newSurface
	-- Create CC and apply researches if needed --
	--these functions should be rewritten so create control room->apply researches
	_G[_MFResearches["ControlCenter"]](MF)
end

-- Create the Mobile Factory Control room -
function createControlRoom(MF)
	-- Test if the surface is not already created --
	local testSurface = game.get_surface(_mfControlSurfaceName .. MF.player)
	if testSurface ~= nil then
		MF.ccS = testSurface
		return
	else
		-- Create settings --
		local mfSurfaceSettings = {
			default_enable_all_autoplace_controls = false,
			property_expression_names = {cliffiness = 0},
			peaceful_mode = true,
			autoplace_settings = {tile = {settings = { ["VoidTile"] = {frequency="normal", size="normal", richness="normal"} }}},
			starting_area = "none",
		}
		-- Set surface setting --
		local newSurface = game.create_surface(_mfControlSurfaceName .. MF.player, mfSurfaceSettings)
		-- The pocket carries the surface properties of the world it was folded out of --
		applyPlanetProperties(newSurface, originPlanet(MF))
		newSurface.always_day = false
		newSurface.daytime = game.get_surface("nauvis").daytime
		newSurface.wind_speed = 0
		-- Regenerate surface --
		-- Radius 3 = ±96 tiles, covering all passages/build areas (max extent ±90, -58)
		newSurface.request_to_generate_chunks({0,0},3)
		newSurface.force_generate_chunk_requests()
		-- F2: VoidTile has no autoplace expression so terrain generates as grass; fill manually
		createTilesSurface(newSurface, -96, -96, 96, 96, "VoidTile")
		-- Set tiles --
		createTilesSurface(newSurface, -10, -10, 10, 10, "tutorial-grid")
		-- Create Internal Power Cubes --
		local iec = createEntity(newSurface, 7, 6, "InternalEnergyCube", getMFPlayer(MF.playerIndex).ent.force)
		iec.last_user = MF.player
		if valid(MF.internalEnergyObj) == false then MF.internalEnergyObj = IEC:new(MF) end
		MF.internalEnergyObj:setEnt(iec)
		EI.addEnergy(MF.internalEnergyObj, 0.5 * _mfInternalEnergyMax)
		-- Create Internal Quatron Cubes --
		local iqc = createEntity(newSurface, -7, 6, "InternalQuatronCube", getMFPlayer(MF.playerIndex).ent.force)
		iqc.last_user = MF.player
		if valid(MF.internalQuatronObj) == false then MF.internalQuatronObj = IQC:new(MF) end
		MF.internalQuatronObj:setEnt(iqc)
		-- Save variable --
		MF.ccS = newSurface
	end

	-- Apply Technologies if Needed --
	local force = getForce(MF.player)
	for research, func in pairs(_MFResearches) do
		if research ~= "ControlCenter" and Util.technologyUnlocked(research, force) then
			_G[func](MF)
		end
	end
end

-- Create the Gun Deck surface --
function createGunDeckSurface(MF)
	local testSurface = game.get_surface(_mfGunDeckSurfaceName .. MF.player)
	if testSurface ~= nil then MF.gdS = testSurface return end
	local mfSurfaceSettings = {
		default_enable_all_autoplace_controls = false,
		property_expression_names = {cliffiness = 0},
		peaceful_mode = true,
		autoplace_settings = {tile = {settings = {["VoidTile"] = {frequency="normal", size="normal", richness="normal"}}}},
		starting_area = "none",
	}
	local newSurface = game.create_surface(_mfGunDeckSurfaceName .. MF.player, mfSurfaceSettings)
	-- The pocket carries the surface properties of the world it was folded out of --
	applyPlanetProperties(newSurface, originPlanet(MF))
	newSurface.always_day = true
	newSurface.wind_speed = 0
	newSurface.request_to_generate_chunks({0,0}, 2)
	newSurface.force_generate_chunk_requests()
	-- Radius 2 = ±64 tiles; fill ±70 to cover all generated chunks
	createTilesSurface(newSurface, -70, -70, 70, 70, "VoidTile")
	-- 1-tile hazard border so the player can see the buildable area boundary
	createTilesSurface(newSurface, -11, -11, 11, 11, "refined-hazard-concrete-right")
	createTilesSurface(newSurface, -10, -10, 10, 10, "tutorial-grid")
	MF.gdS = newSurface
	MF.gunDeckSize = _mfGunDeckSizes[1]
	MF.gunDeckExitRemoved = true
end

-- Create the Energy Deck surface (design document §21.7): free building area, no placement --
-- restrictions; the Internal Energy Cube stands here next to the terminal --
function createEnergyDeckSurface(MF)
	local testSurface = game.get_surface(_mfEnergyDeckSurfaceName .. MF.player)
	if testSurface ~= nil then MF.edS = testSurface return end
	local mfSurfaceSettings = {
		default_enable_all_autoplace_controls = false,
		property_expression_names = {cliffiness = 0},
		peaceful_mode = true,
		autoplace_settings = {tile = {settings = {["VoidTile"] = {frequency="normal", size="normal", richness="normal"}}}},
		starting_area = "none",
	}
	local newSurface = game.create_surface(_mfEnergyDeckSurfaceName .. MF.player, mfSurfaceSettings)
	-- The pocket carries the surface properties of the world it was folded out of --
	applyPlanetProperties(newSurface, originPlanet(MF))
	newSurface.always_day = true
	newSurface.wind_speed = 0
	local size = _mfEnergyDeckSize
	newSurface.request_to_generate_chunks({0,0}, math.ceil(size / 32) + 1)
	newSurface.force_generate_chunk_requests()
	createTilesSurface(newSurface, -size - 32, -size - 32, size + 32, size + 32, "VoidTile")
	createTilesSurface(newSurface, -size - 1, -size - 1, size + 1, size + 1, "refined-hazard-concrete-right")
	createTilesSurface(newSurface, -size, -size, size, size, "tutorial-grid")
	MF.edS = newSurface
end

-- Replace natural terrain (grass, dirt, sand, water …) that the map generator put on a Mobile --
-- Factory surface with VoidTile. VoidTile has no autoplace, so chunks generated later come out as --
-- grass unless Event.chunkGenerated fills them (the Energy Deck was missing there until 18.10.2026) --
function repairVoidTiles(surface)
	if surface == nil or surface.valid == false then return 0 end
	local natural = {}
	for name, proto in pairs(prototypes.tile) do
		if proto.autoplace_specification ~= nil then table.insert(natural, name) end
	end
	local tiles = {}
	for chunk in surface.get_chunks() do
		-- Partly generated chunks are filled by Event.chunkGenerated once they are done --
		if surface.is_chunk_generated(chunk) then
			for _, tile in pairs(surface.find_tiles_filtered{area=chunk.area, name=natural}) do
				table.insert(tiles, {name="VoidTile", position=tile.position})
			end
		end
	end
	if #tiles > 0 then surface.set_tiles(tiles) end
	return #tiles
end

-- Replace the tiles of an area that still are `from` (the player may have built floor there) --
local function replaceTilesIf(surface, x1, y1, x2, y2, from, to)
	if surface == nil or surface.valid == false then return end
	local tiles = {}
	for x = x1, x2 - 1 do
		for y = y1, y2 - 1 do
			if surface.get_tile(x, y).name == from then table.insert(tiles, {name=to, position={x, y}}) end
		end
	end
	if #tiles > 0 then surface.set_tiles(tiles) end
end

-- Remove the old portal tiles between the levels (once): the levels are switched in the --
-- Terminal GUI since 17.10.2026. The exit to the outside world (factory floor center) and the --
-- Gun Deck link areas (belts) stay --
function removeLevelPortalTiles(MF)
	if MF.levelPortalsRemoved == true then return end
	MF.levelPortalsRemoved = true
	replaceTilesIf(MF.fS, -3, -34, 3, -32, "refined-hazard-concrete-left", "tutorial-grid")
	local entrance = _mfEnergyDeckEntranceArea
	replaceTilesIf(MF.fS, entrance[1][1], entrance[1][2], entrance[2][1], entrance[2][2], "refined-hazard-concrete-left", "tutorial-grid")
	replaceTilesIf(MF.ccS, -3, 5, 3, 7, "refined-hazard-concrete-right", "tutorial-grid")
	local exit = _mfEnergyDeckExitArea
	replaceTilesIf(MF.edS, exit[1][1], exit[1][2], exit[2][1], exit[2][2] - 1, "refined-hazard-concrete-right", "tutorial-grid")
end

-- Remove the old exit marker below the Gun Deck terminal (once): the levels are switched in the --
-- Terminal GUI, the Gun Deck Belts find their spot without the marker --
function removeGunDeckExitTiles(MF)
	if MF.gunDeckExitRemoved == true or MF.gdS == nil or MF.gdS.valid == false then return end
	MF.gunDeckExitRemoved = true
	replaceTilesIf(MF.gdS, -3, 7, 3, 9, "refined-hazard-concrete-right", "tutorial-grid")
end

-- Remove the hazard-striped Gun Deck Belt/Pole marker from the factory floor (once): both --
-- buildings were removed on 29.10.2026, see TRM.removeGunDeckLinks --
function removeGunDeckLinkMarker(MF)
	if MF.gunDeckLinkMarkerRemoved == true or MF.fS == nil or MF.fS.valid == false then return end
	MF.gunDeckLinkMarkerRemoved = true
	local area = _mfGunDeckLinkFactoryArea
	replaceTilesIf(MF.fS, area[1][1], area[1][2], area[2][1], area[2][2], "refined-hazard-concrete-left", "tutorial-grid")
end

-- Highest Gun Deck extension research of the force (0 = none) --
function gunDeckLevel(force)
	local level = 0
	for i = 1, #_mfGunDeckSizes - 1 do
		if Util.technologyUnlocked("GunDeckExtension" .. i, force) == true then level = i end
	end
	return level
end

-- Grow the Gun Deck build area to the size of the highest researched extension (design: tiles --
-- can't be placed on the Gun Deck, its size is a combat stat). Only VoidTile becomes floor, the --
-- old hazard border becomes floor and the border moves outwards --
function applyGunDeckSize(MF)
	if MF.gdS == nil or MF.gdS.valid == false then return end
	local level = gunDeckLevel(getForce(MF.player))
	for i = 1, level do MF.varTable.tech["GunDeckExtension" .. i] = true end
	local old = MF.gunDeckSize or _mfGunDeckSizes[1]
	local half = _mfGunDeckSizes[level + 1]
	if half <= old then return end
	local surface = MF.gdS
	local tiles = {}
	for x = -half - 1, half do
		for y = -half - 1, half do
			local name = surface.get_tile(x, y).name
			local border = x == -half - 1 or y == -half - 1 or x == half or y == half
			local oldBorder = (x == -old - 1 or y == -old - 1 or x == old or y == old) and x >= -old - 1 and x <= old and y >= -old - 1 and y <= old
			if border and name == "VoidTile" then
				table.insert(tiles, {name="refined-hazard-concrete-right", position={x, y}})
			elseif border == false and (name == "VoidTile" or (oldBorder and name == "refined-hazard-concrete-right")) then
				table.insert(tiles, {name="tutorial-grid", position={x, y}})
			end
		end
	end
	if #tiles > 0 then surface.set_tiles(tiles) end
	MF.gunDeckSize = half
end

-- Create a new Entity --
function createEntity(surface, posX, posY, entityName, force, player)
	if surface == nil then game.print("createEntity: Surface nul") return end
	if force == nil then force = "player" end
	return surface.create_entity{name=entityName, position={posX,posY}, force=force, player=player}
end

-- Sync Area Surface functions removed (unused, Factorio 2 migration)

-- Add Dimensional Ore/Fluid to the map gen settings of existing planet surfaces --
-- (planet prototypes get them in data-final-fixes.lua, but surfaces created before keep --
-- their old settings; only chunks generated from now on are affected) --
function addDimensionalResourcesToPlanets()
	for _, surface in pairs(game.surfaces) do
		if surface.planet ~= nil and surface.planet.prototype.hidden ~= true then
			local mgs = surface.map_gen_settings
			local planetMgs = surface.planet.prototype.map_gen_settings
			local changed = false
			mgs.autoplace_controls = mgs.autoplace_controls or {}
			mgs.autoplace_settings = mgs.autoplace_settings or {}
			mgs.autoplace_settings.entity = mgs.autoplace_settings.entity or {settings = {}}
			mgs.autoplace_settings.entity.settings = mgs.autoplace_settings.entity.settings or {}
			for _, name in pairs({"DimensionalOre", "DimensionalFluid"}) do
				if mgs.autoplace_controls[name] == nil then
					local control = planetMgs and planetMgs.autoplace_controls and planetMgs.autoplace_controls[name]
					mgs.autoplace_controls[name] = control or {frequency = 1, size = 1, richness = 1}
					changed = true
				end
				if mgs.autoplace_settings.entity.settings[name] == nil then
					mgs.autoplace_settings.entity.settings[name] = {frequency = 1, size = 1, richness = 1}
					changed = true
				end
			end
			if changed == true then surface.map_gen_settings = mgs end
		end
	end
end


-------------------------------------------------- Planet floors --------------------------------------------------
-- Design document §13.5 (Planetenfaltung): the pocket is torn out of the world it is folded in and keeps --
-- its surface properties forever. The starting levels carry the properties of the planet the Mobile --
-- Factory was first placed on; every further planet needs its own research and fold (an extra factory --
-- floor). Planet floors are factory floors: surface name _mfSurfaceName .. player .. "@" .. planet, --
-- MF field _mfPlanetFloorKeyPrefix .. planet, and MF.planetFloors[planet] = surface --

-- Give a surface every surface property of a planet (properties the planet doesn't set get their default) --
function applyPlanetProperties(surface, planetName)
	if surface == nil or surface.valid == false or planetName == nil then return end
	local planet = prototypes.space_location[planetName]
	if planet == nil then return end
	local values = planet.surface_properties or {}
	for name, property in pairs(prototypes.surface_property) do
		surface.set_property(name, values[name] or property.default_value)
	end
end

-- Planet the starting levels were folded out of (remembered when the factory floor is created) --
function originPlanet(MF)
	if MF.originPlanet == nil and MF.ent ~= nil and MF.ent.valid == true and MF.ent.surface.planet ~= nil then
		MF.originPlanet = MF.ent.surface.planet.name
	end
	return MF.originPlanet
end

-- MF field of the planet floor of a planet --
function planetFloorKey(planetName)
	return _mfPlanetFloorKeyPrefix .. planetName
end

-- Planet of a level key, or nil if the key is no planet floor --
function planetOfKey(key)
	if type(key) ~= "string" or string.sub(key, 1, #_mfPlanetFloorKeyPrefix) ~= _mfPlanetFloorKeyPrefix then return nil end
	return string.sub(key, #_mfPlanetFloorKeyPrefix + 1)
end

-- Every level key of a Mobile Factory in hub order (Energy Deck first), planet floors last (sorted) --
function mfLevelKeys(MF)
	local keys = {"edS", "fS", "ccS", "gdS"}
	if MF ~= nil and MF.planetFloors ~= nil then
		local planets = {}
		for planetName in pairs(MF.planetFloors) do table.insert(planets, planetName) end
		table.sort(planets)
		for _, planetName in ipairs(planets) do table.insert(keys, planetFloorKey(planetName)) end
	end
	return keys
end

-- Forget planet floors whose surface was deleted --
function validatePlanetFloors(MF)
	for planetName, surface in pairs(MF.planetFloors or {}) do
		if surface == nil or surface.valid == false then
			MF.planetFloors[planetName] = nil
			MF[planetFloorKey(planetName)] = nil
		end
	end
end

-- Create (or reconnect) the planet floor of a planet --
function createPlanetFloor(MF, planetName)
	local name = _mfSurfaceName .. MF.player .. _mfPlanetFloorSeparator .. planetName
	local surface = game.get_surface(name)
	if surface == nil then
		local mfSurfaceSettings = {
			default_enable_all_autoplace_controls = false,
			property_expression_names = {cliffiness = 0},
			peaceful_mode = true,
			autoplace_settings = {tile = {settings = {["VoidTile"] = {frequency="normal", size="normal", richness="normal"}}}},
			starting_area = "none",
		}
		surface = game.create_surface(name, mfSurfaceSettings)
		surface.always_day = false
		surface.wind_speed = 0
		applyPlanetProperties(surface, planetName)
		surface.request_to_generate_chunks({0,0}, 2)
		surface.force_generate_chunk_requests()
		-- Radius 2 = ±64 tiles; fill ±70 to cover all generated chunks
		createTilesSurface(surface, -70, -70, 70, 70, "VoidTile")
		createTilesSurface(surface, -_mfPlanetFloorSize, -_mfPlanetFloorSize, _mfPlanetFloorSize, _mfPlanetFloorSize, "tutorial-grid")
	end
	MF.planetFloors = MF.planetFloors or {}
	MF.planetFloors[planetName] = surface
	MF[planetFloorKey(planetName)] = surface
	TRM.setupMF(MF)
	return surface
end

-- Research that unlocks folding a planet --
function pocketFoldTechnology(planetName)
	return "MFPocketFold-" .. planetName
end

-- Folding cost of a planet: list of {item, count} --
function pocketFoldCost(planetName)
	return _mfPocketFoldCosts[planetName] or _mfPocketFoldDefaultCost
end

-- Planet the Mobile Factory could fold now, or nil plus the reason (locale key) --
-- Returns planetName, nil when folding is possible --
function pocketFoldState(MF)
	if MF == nil or MF.ent == nil or MF.ent.valid == false then return nil, "gui-description.PocketFoldNoMF" end
	local planet = MF.ent.surface.planet
	if planet == nil then return nil, "gui-description.PocketFoldNoPlanet" end
	local planetName = planet.name
	if planetName == MF.originPlanet then return nil, nil end
	if MF.planetFloors ~= nil and MF.planetFloors[planetName] ~= nil then return nil, nil end
	if prototypes.technology[pocketFoldTechnology(planetName)] == nil then return nil, nil end
	if Util.technologyUnlocked(pocketFoldTechnology(planetName), getForce(MF.player)) ~= true then
		return planetName, "gui-description.PocketFoldNoResearch"
	end
	return planetName, nil
end

-- Count of an item in the pool plus the player's inventory --
local function foldItemCount(MF, player, item)
	local count = MF.dataNetwork ~= nil and MF.dataNetwork:hasItem(item) or 0
	local inv = player ~= nil and player.get_main_inventory() or nil
	if inv ~= nil then count = count + inv.get_item_count(item) end
	return count
end

-- Fold the planet the Mobile Factory stands on into a new planet floor (terminal GUI) --
function foldPlanetFloor(MF, player)
	local planetName, reason = pocketFoldState(MF)
	if planetName == nil or reason ~= nil then
		if reason ~= nil and player ~= nil then player.print({reason}) end
		return false
	end
	-- Check the costs --
	local cost = pocketFoldCost(planetName)
	for _, entry in pairs(cost) do
		local have = foldItemCount(MF, player, entry[1])
		if have < entry[2] then
			if player ~= nil then
				player.print({"gui-description.PocketFoldMissing", "[item=" .. entry[1] .. "]", entry[2] - have})
			end
			return false
		end
	end
	-- Pay: pool first, then the player's inventory --
	for _, entry in pairs(cost) do
		local left = entry[2]
		if MF.dataNetwork ~= nil then left = left - MF.dataNetwork:getItem(entry[1], left) end
		if left > 0 and player ~= nil then player.get_main_inventory().remove{name=entry[1], count=left} end
	end
	local surface = createPlanetFloor(MF, planetName)
	if player ~= nil then
		player.force.print({"gui-description.PocketFoldDone", prototypes.space_location[planetName].localised_name})
		player.play_sound{path="MFEnter"}
	end
	return surface ~= nil
end
