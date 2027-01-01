-- Called when something is placed --
function Event.somethingWasPlaced(event)

	-- If Tiles was placed --
	-- F2: on_built_entity uses event.entity instead of event.created_entity
	-- if event.tile ~= nil or event.created_entity ~= nil and event.created_entity.name == "tile-ghost" then
	local _builtEnt = event.created_entity or event.entity
	if event.tile ~= nil or (_builtEnt ~= nil and _builtEnt.name == "tile-ghost") then
		tilesWasPlaced(event)
		return
	end

	-- Get Values --
	local entity = event.created_entity or event.entity or event.destination
	if entity == nil then return end

	-- Find Mobile Factory Floor and MFPlayerName from Surface --
	local entitySurface = entity.surface
	local entitySurfaceName = entitySurface.name
	local MFFloor, surfacePlayer = getMFFloor(entitySurfaceName)

	-- Handle Gun Deck surface placements before any last_user/MFPlayer checks,
	-- because turrets don't always have last_user set and the deck MF is
	-- identified via the surface name alone.
	if MFFloor == _mfGunDeckSurfaceName then
		local deckMF = getMF(surfacePlayer)
		if deckMF == nil then return end
		local actualType = entity.type == "entity-ghost" and entity.ghost_type or entity.type
		local actualName = entity.type == "entity-ghost" and entity.ghost_name or entity.name
		local isTurret = string.find(actualType, "turret", 1, true)
		-- Cables, Access Points and Matter Interactors: AP → cable → MI → inserter → turret --
		local isNetwork = CN.cableInfos(actualName) ~= nil or CN.nodeKind(actualName) == "ap" or actualName == "MatterInteractor" or actualName == "MFAutoSorter" or actualName == "MFReturnBridge" or actualName == "MFSupplyBridge" or actualName == "MFCapsuleDepot" or actualName == "MFNetworkStorage" or actualName == "MFTerminal"
		-- Energy Cubes, Lasers and the Dispenser (plus vanilla accumulators) power the deck without cables --
		local isEnergy = _mfEnergyStructures[actualName] ~= nil or actualName == "EnergyDispenser"
		local isAllowed = isTurret
		                  or isNetwork
		                  or isEnergy
		                  or actualType == "accumulator"
		                  or actualType == "container"
		                  or actualType == "logistic-container"
		                  or actualType == "inserter"
		                  or actualType == "transport-belt"
		                  or actualType == "underground-belt"
		                  or actualType == "splitter"
		                  or actualType == "electric-pole"
		                  or actualType == "loader-1x1"
		                  or actualType == "loader"
		if isAllowed then
			if entity.type ~= "entity-ghost" and isTurret then
				GD.registerTurret(deckMF, entity)
			end
			-- Network and energy entities go through the normal object creation below --
			if isNetwork ~= true and isEnergy ~= true then return end
		else
			local playerIdx = event.player_index or (entity.last_user and entity.last_user.index)
			local MFPlayer = getMFPlayer(playerIdx)
			if MFPlayer then MFPlayer.ent.print({"gui-description.GunDeckTurretsOnly"}) end
			-- Save item name before destroying; event.stack may be nil (robots/blueprints)
			local itemToReturn = nil
			if event.stack ~= nil and event.stack.valid_for_read then
				itemToReturn = event.stack.name
			elseif entity.prototype.items_to_place_this ~= nil and #entity.prototype.items_to_place_this > 0 then
				itemToReturn = entity.prototype.items_to_place_this[1].name
			end
			entity.destroy()
			if itemToReturn ~= nil then
				local player = getPlayer(playerIdx)
				if player ~= nil then player.insert{name=itemToReturn, count=1} end
			end
			return
		end
	end

	if entity.last_user == nil then return end
	local MFPlayer = getMFPlayer(event.player_index or entity.last_user.index)
	local playerMF = getCurrentMF(event.player_index or entity.last_user.index)

	-- Check the Values --
	if MFPlayer == nil or playerMF == nil then return end

	-- Adjust Entity to Expected Place --
	event.created_entity = event.created_entity or event.entity or event.destination

	-- If a Mobile Factory was placed --
	if string.match(entity.name, "MobileFactory") then
		placedMobileFactory(event, entity, MFPlayer, playerMF)
		return
	end

	-- If a Deploy Entity is placed --
	if entity.name == "MFDeploy" then
		placedDeploy(entity, MFPlayer, playerMF)
		return
	end

	-- Check if the Entity is inside the objTable --
	local type = entity.type
	local entName = type == "entity-ghost" and entity.ghost_name or entity.name
	local locName = type == "entity-ghost" and entity.ghost_localised_name or entity.localised_name
	local objInfo = storage.objTable[entName]
	local destroyEntity = false

	-- Check if the Entity is allowed to be placed --
	if objInfo ~= nil then
		-- Prevent to place Outside --
		if objInfo.noOutside == true and MFFloor == nil then
			MFPlayer.ent.print({"", locName, " ", {"gui-description.PlaceableInsideTheFactory"}})
			destroyEntity = true
		-- Prevent to place Inside --
		elseif objInfo.noInside == true and MFFloor == _mfSurfaceName then
			MFPlayer.ent.print({"", locName, " ", {"gui-description.PlaceableOutsideTheFactory"}})
			destroyEntity = true
		-- Prevent to place inside the Control Center --
		elseif objInfo.canInCC ~= true and objInfo.canInCCAnywhere ~= true and objInfo.alsoInCC ~= true and MFFloor == _mfControlSurfaceName then
			MFPlayer.ent.print({"", locName, " ", {"gui-description.CCNotPlaceable"}})
			destroyEntity = true
		-- Allowed inside the Control Center, but only on the Constructible Area --
		elseif objInfo.alsoInCC == true and MFFloor == _mfControlSurfaceName and checkCCTile(entity) == false then
			MFPlayer.ent.print({"", locName, " ", {"gui-description.PlaceableInsideTheCCCArea"}})
			destroyEntity = true
		-- Allow to place inside the Constructible Area --
		elseif objInfo.canInCC == true and objInfo.canInCCAnywhere ~= true and checkCCTile(entity) == false then
			MFPlayer.ent.print({"", locName, " ", {"gui-description.PlaceableInsideTheCCCArea"}})
			destroyEntity = true
		-- Only in the Control Room --
		elseif objInfo.onlyInCC == true and MFFloor ~= _mfControlSurfaceName then
			MFPlayer.ent.print({"", locName, " ", {"gui-description.PlaceableOnlyInCC"}})
			destroyEntity = true
		-- Only one radar per Mobile Factory --
		elseif entName == "MFDimensionalRadar" and type ~= "entity-ghost" and RDR.get(getMFBySurface(entity.surface)) ~= nil then
			MFPlayer.ent.print({"", locName, " ", {"gui-description.RadarOnlyOne"}})
			destroyEntity = true
		-- Interplanetary Uplink: outside, not on a platform, one per planet and Mobile Factory --
		elseif entName == "MFInterplanetaryUplink" and getMFBySurface(entity.surface) ~= nil then
			MFPlayer.ent.print({"", locName, " ", {"gui-description.PlaceableOutsideTheFactory"}})
			destroyEntity = true
		elseif entName == "MFInterplanetaryUplink" and type ~= "entity-ghost" and IPU.placeRefusal(entity.last_user ~= nil and getMF(entity.last_user.name) or playerMF, entity.surface) ~= nil then
			MFPlayer.ent.print({"", locName, " ", {"gui-description." .. IPU.placeRefusal(entity.last_user ~= nil and getMF(entity.last_user.name) or playerMF, entity.surface)}})
			destroyEntity = true
		-- Only one terminal per Mobile Factory level --
		elseif entName == "MFTerminal" and type ~= "entity-ghost" and TRM.canPlace(entity) == false then
			MFPlayer.ent.print({"", locName, " ", {"gui-description.MFTerminalOnePerLevel"}})
			destroyEntity = true
		end
	else
		-- Prevent to place inside the Control Center --
		if MFFloor == _mfControlSurfaceName then
			MFPlayer.ent.print({"", locName, " ", {"gui-description.CCNotPlaceable"}})
			destroyEntity = true
		end
	end

	-- Save the Internal Energy Cube --
	if type ~= "entity-ghost" and entity.name == "InternalEnergyCube" then
		local surfaceMF = getMF(surfacePlayer)
		local MF = surfaceMF or playerMF
		if MF.internalEnergyObj.ent ~= nil and MF.internalEnergyObj.ent.valid == true then
			if event.stack ~= nil and event.stack.valid_for_read == true then
				MFPlayer.ent.print({"", {"gui-description.MaxPlaced"}, " ", {"item-name." .. event.stack.name }})
			end
			destroyEntity = true
		elseif destroyEntity == false then
			MF.internalEnergyObj:setEnt(entity)
			local tags = nil
			if event.stack ~= nil and event.stack.valid_for_read == true then
				tags = event.stack.get_tag("Infos")
			elseif event.tags ~= nil then
				tags = event.tags["Infos"]
			end
			if tags ~= nil then
				MF.internalEnergyObj:itemTagsToContent(tags)
			end
			return
		end
	end

	-- Save the Internal Quatron Cube --
	if type ~= "entity-ghost" and entity.name == "InternalQuatronCube" then
		local surfaceMF = getMF(surfacePlayer)
		local MF = surfaceMF or playerMF

		if MF.internalQuatronObj.ent ~= nil and MF.internalQuatronObj.ent.valid == true then
			if event.stack ~= nil and event.stack.valid_for_read == true then
				MFPlayer.ent.print({"", {"gui-description.MaxPlaced"}, " ", {"item-name." .. event.stack.name }})
			end
			destroyEntity = true
		elseif destroyEntity == false then
			MF.internalQuatronObj:setEnt(entity)
			local tags = nil
			if event.stack ~= nil and event.stack.valid_for_read == true then
				tags = event.stack.get_tag("Infos")
			elseif event.tags ~= nil then
				tags = event.tags["Infos"]
			end
			if tags ~= nil then
				MF.internalQuatronObj:itemTagsToContent(tags)
			end
			return
		end
	end

	-- Return the Item to the Player if the Entity was destroyed and stop --
	if destroyEntity == true then
		-- event.stack is only valid_for_read while the source stack still holds at least
		-- one item - placing the LAST item of a stack empties it out from under us, so
		-- event.stack goes invalid by the time we get here and the refund below used to
		-- silently do nothing, destroying the entity and eating the player's only copy of
		-- the item. Fall back to the entity's own placeable item name (same pattern as the
		-- Gun Deck rejection above) whenever the stack itself can't tell us anymore.
		local itemToReturn = nil
		if event.stack ~= nil and event.stack.valid_for_read == true then
			itemToReturn = event.stack.name
		elseif entity.prototype.items_to_place_this ~= nil and #entity.prototype.items_to_place_this > 0 then
			itemToReturn = entity.prototype.items_to_place_this[1].name
		end
		entity.destroy()
		if itemToReturn ~= nil then
			MFPlayer.ent.get_main_inventory().insert{name=itemToReturn, count=1}
		end
		return
	end

	-- Stop if this is a Ghost --
	if type == "entity-ghost" then return end

	-- No Metatables placing system --
	if _mfTagsTable[entity.name] ~= nil then
		local objTable = _G[_mfTagsTable[entity.name]]
		local obj = objTable.new(entity)
		-- Check if there are Blueprint Tags --
		if event.tags ~= nil and objTable.blueprintTagsToSettings ~= nil then
			objTable.blueprintTagsToSettings(obj, event.tags)
		end
		-- Check if there are Item Tags --
		local tags = nil
		if event.stack ~= nil and event.stack.valid_for_read == true then
			tags = event.stack.get_tag("Infos")
		elseif event.tags ~= nil then
			tags = event.tags["Infos"]
		end
		if tags ~= nil and objTable.itemTagsToContent ~= nil then
			objTable.itemTagsToContent(obj, tags)
		end
		-- Validate properties taken from Blueprint or Item Tags
		if objTable.validate ~= nil then
			objTable.validate(obj)
		end
	end

	-- Create the Object --
	if objInfo ~= nil and objInfo.noPlaced ~= true and objInfo.tag ~= nil then
		local obj = _G[objInfo.tag]:new(entity)
		if objInfo.tableName ~= nil then
			storage[objInfo.tableName][entity.unit_number] = obj
		end
		-- Check if there are Blueprint Tags --
		if event.tags and obj.blueprintTagsToSettings then
			obj:blueprintTagsToSettings(event.tags)
		end
		-- Check if there are Item Tags --
		local tags = nil
		if event.stack ~= nil and event.stack.valid_for_read == true then
			tags = event.stack.get_tag("Infos")
		elseif event.tags ~= nil then
			tags = event.tags["Infos"]
		end
		if tags ~= nil then
			obj:itemTagsToContent(tags)
		end
		-- Validate properties taken from Blueprint or Item Tags
		if obj.validate then
			obj:validate()
		end
	end
	
end

-- When something is cloned --
function Event.somethingWasCloned(event)
	-- If a Mobile Factory was cloned --
	if event.source  ~= nil and event.source.valid == true and event.destination ~= nil and event.destination.valid == true and string.match(event.source.name, "MobileFactory") then
		-- Find the Mobile Factory --
		for _, mf in pairs(storage.MFTable) do
			if mf.ent ~= nil and mf.ent.valid == true and mf.ent == event.source then
				-- Teleport the Mobile Factory --
				mf.ent.teleport(event.destination.position, event.destination.surface)
				-- Destory the Clone --
				event.destination.destroy()
				-- Show the Message --
				game.print({"gui-description.DPGUIClone"})
				return
			end
		end
	end
	-- Else call the normal Event --
	Event.somethingWasPlaced(event)
end

-- When something is removed or destroyed --
function Event.somethingWasRemoved(event)

	-- Get and Check the Entity --
	local removedEnt = event.entity
	if removedEnt == nil or removedEnt.valid == false then return end

	-- Handle Gun Deck entity removal --
	local removedFloor, removedSurfacePlayer = getMFFloor(removedEnt.surface.name)
	if removedFloor == _mfGunDeckSurfaceName then
		local deckMF = getMF(removedSurfacePlayer)
		if deckMF ~= nil then
			GD.unregisterTurret(deckMF, removedEnt.unit_number, event.buffer)
		end
		-- MF objects on the Gun Deck (the generic entsTable-based removal path below never runs --
		-- for Gun Deck placements, this branch always returns before reaching it) --
		local obj = storage.entsTable[removedEnt.unit_number]
		local objInfo = storage.objTable[removedEnt.name]
		if obj == nil and objInfo ~= nil and objInfo.tableName ~= nil then
			obj = storage[objInfo.tableName][removedEnt.unit_number]
		end
		if obj ~= nil and obj.remove ~= nil then
			-- Keep the content of a Network Storage when it is mined --
			if obj.contentToItemTags ~= nil and event.buffer ~= nil and event.buffer[1] ~= nil then
				obj:contentToItemTags(event.buffer[1])
			end
			obj:remove()
		end
		if objInfo ~= nil and objInfo.tableName ~= nil then
			storage[objInfo.tableName][removedEnt.unit_number] = nil
		end
		return
	end

	-- Get and Check the Values --
	local obj = storage.entsTable[removedEnt.unit_number] or storage.objectsTable[removedEnt.unit_number]
	if obj == nil then return end
	local MF = obj.MF
	if MF == nil then return end

	-- If the Mobile Factory was removed --
	if string.match(removedEnt.name, "MobileFactory") then
		MF:remove()
		return
	end

	-- If the Internal Energy Cube was removed --
	if string.match(removedEnt.name, "InternalEnergyCube") then
		if event.buffer ~= nil and event.buffer[1] ~= nil then
			MF.internalEnergyObj:contentToItemTags(event.buffer[1])
		end
		MF.internalEnergyObj:remove()
		return
	end

	-- If the Internal Quatron Cube was removed --
	if string.match(removedEnt.name, "InternalQuatronCube") then
		if event.buffer ~= nil and event.buffer[1] ~= nil then
			MF.internalQuatronObj:contentToItemTags(event.buffer[1])
		end
		MF.internalQuatronObj:remove()
		return
	end

	-- If a Resoure Catcher was removed --
	local filledItem = obj.filledItem ~= nil and obj:filledItem() or nil
	if filledItem ~= nil then
		-- Destroyed: a part of the content is lost (big catchers) --
		if event.name == defines.events.on_entity_died and obj.died ~= nil then obj:died() end
		if event.buffer ~= nil and event.buffer[1] ~= nil then
			event.buffer.clear()
			event.buffer.insert({name = filledItem, count = 1, quality = removedEnt.quality})
			obj:contentToItemTags(event.buffer[1])
		end
		obj:remove()
		return
	end

	-- No Metatables removing system --
	if _mfTagsTable[removedEnt.name] ~= nil then
		local objTable = _G[_mfTagsTable[removedEnt.name]]
		-- Save the Settings --
		if objTable.contentToItemTags ~= nil and event.buffer ~= nil and event.buffer[1] ~= nil then
			objTable.contentToItemTags(obj, event.buffer[1])
		end
		-- Remove the Object --
		objTable.remove(obj)
		return
	end

	-- Save the Settings --
	if obj.contentToItemTags ~= nil and event.buffer ~= nil and event.buffer[1] ~= nil then
		obj:contentToItemTags(event.buffer[1])
	end

	-- Remove the Object --
	obj:remove()
	
	-- Remove the Object from its Table --
	local objInfo = storage.objTable[removedEnt.name]
	if objInfo == nil then return end
	if objInfo.tableName == nil then return end
	storage[objInfo.tableName][removedEnt.unit_number] = nil

end

-- Planet floors (design document §13.5) are extended with the tile of their planet only, --
-- DimensionalTile-<planet> fits nowhere else and the DimensionalTile not on planet floors. --
-- Returns the locale key of the reason if tileName may not be placed on the surface --
local function planetTileRefusal(tileName, surface, MFFloor)
	local tilePlanet = string.match(tileName, "^DimensionalTile%-(.+)$")
	local floorPlanet = MFFloor == _mfSurfaceName and string.match(surface.name, _mfPlanetFloorSeparator .. "(.+)$") or nil
	if tilePlanet ~= nil and tilePlanet ~= floorPlanet then return "gui-description.PlanetTileWrongFloor" end
	if tileName == "DimensionalTile" and floorPlanet ~= nil then return "gui-description.DimensionalTileWrongFloor" end
	return nil
end

-- Undo placed tiles: old tiles back, placed items back, mined old tiles out of the inventory again --
local function undoPlacedTiles(event, surface)
	-- event.inventory of a robot is only a copy that is thrown away: back into its cargo, it carries it home --
	local inv = event.inventory
	if event.player_index ~= nil then
		inv = game.get_player(event.player_index).get_main_inventory() or inv
	elseif event.robot ~= nil and event.robot.valid then
		inv = event.robot.get_inventory(defines.inventory.robot_cargo) or inv
	end
	if inv ~= nil and inv.valid == false then inv = nil end
	local itemName = event.item and event.item.name
	local placed, minedBack = 0, {}
	for _, tile in pairs(event.tiles) do
		Util.createTilesAtPosition(tile.position, 1, surface, tile.old_tile.name, true)
		placed = placed + 1
		local mined = tile.old_tile.mineable_properties
		if mined and mined.minable == true then
			for _, product in pairs(mined.products or {}) do
				if product.type == "item" then minedBack[product.name] = (minedBack[product.name] or 0) + (product.amount or 1) end
			end
		end
	end
	if inv == nil then return end
	for name, count in pairs(minedBack) do inv.remove{name=name, count=count} end
	if itemName ~= nil and placed > 0 then
		local inserted = inv.insert{name=itemName, count=placed, quality=event.quality and event.quality.name}
		if inserted < placed then surface.spill_item_stack{position=event.tiles[1].position, stack={name=itemName, count=placed - inserted, quality=event.quality and event.quality.name}} end
	end
end

-- Called when Tiles are placed --
function tilesWasPlaced(event)
	-- Get the Values --
	local MFPlayer = getMFPlayer(event.player_index)
	-- F2: event.created_entity renamed to event.entity for on_built_entity
	-- local surface = game.get_surface(event.surface_index or event.created_entity.surface.index)
	local surface = game.get_surface(event.surface_index or (event.entity or event.created_entity).surface.index)
	local MFFloor = getMFFloor(surface.name)
	-- The Dimensional Anchor counts the floor of this level again --
	if MFFloor ~= nil then ANC.areaChanged(surface) end

	-- Prevent to place Tiles inside the Control Center and on the Gun Deck (its size comes from research) --
	local noTiles = MFFloor == _mfControlSurfaceName or MFFloor == _mfGunDeckSurfaceName
	local noTilesMsg = MFFloor == _mfGunDeckSurfaceName and "gui-description.GunDeckNoTiles" or "gui-description.CCNotPlaceable"
	if event.tiles ~= nil and noTiles then
		-- Remove the Tiles, the items go back --
		undoPlacedTiles(event, surface)
		-- Try to send a message to the Player --
		if MFPlayer ~= nil and event.item ~= nil then
			MFPlayer.ent.print({"", event.item.localised_name, " ", {noTilesMsg}})
		end
		return
	end
	-- Planet tiles only on their own planet floor --
	if event.tiles ~= nil and event.tile ~= nil then
		local refusal = planetTileRefusal(event.tile.name, surface, MFFloor)
		if refusal ~= nil then
			undoPlacedTiles(event, surface)
			if MFPlayer ~= nil and event.item ~= nil then
				MFPlayer.ent.print({"", event.item.localised_name, " ", {refusal}})
			end
			return
		end
	end
	-- Prevent to place a Ghost --
	-- F2: event.created_entity renamed to event.entity
	-- if event.created_entity ~= nil and MFFloor == _mfControlSurfaceName then
	local _ghostEnt = event.entity or event.created_entity
	if _ghostEnt ~= nil and _ghostEnt.valid and _ghostEnt.name == "tile-ghost" and planetTileRefusal(_ghostEnt.ghost_name, surface, MFFloor) ~= nil then
		_ghostEnt.destroy()
		return
	end
	if _ghostEnt ~= nil and noTiles then
		-- Destroy the Ghost --
		_ghostEnt.destroy()
		-- Try to send a message to the Player --
		if MFPlayer ~= nil and event.stack ~= nil and event.stack.valid_for_read == true then
			MFPlayer.ent.print({"", {"item-name." .. event.stack.name }, " ", {noTilesMsg}})
		end
		return
	end
end

-- Give the Item of a refused Entity back to the Player and destroy the Entity --
-- F2: on_built_entity has no event.stack anymore, the used Items are in event.consumed_items (empty if --
-- the Entity was free, e.g. cheat mode). Robots still have event.stack, scripts have neither --
local function refuseEntity(event, entity, player)
	local surface, position = entity.surface, entity.position
	-- An Entity with an equipment grid (Mobile Factory) is mined, so the item keeps the equipment --
	if entity.grid ~= nil and entity.grid.count() > 0 then
		local inv = game.create_inventory(20)
		if entity.mine{inventory=inv, force=true, raise_destroyed=false, ignore_minable=true} == true then
			for i = 1, #inv do
				if inv[i].valid_for_read == true and player.insert(inv[i]) == 0 then
					surface.spill_item_stack{position=position, stack=inv[i], enable_looted=true, allow_belts=false}
				end
			end
			inv.destroy()
			return
		end
		inv.destroy()
	end
	local items = {}
	if event.consumed_items ~= nil and event.consumed_items.valid == true then
		for i = 1, #event.consumed_items do
			if event.consumed_items[i].valid_for_read == true then table.insert(items, event.consumed_items[i]) end
		end
	else
		local placeItems = entity.prototype.items_to_place_this
		if placeItems ~= nil and placeItems[1] ~= nil then
			table.insert(items, {name=placeItems[1].name, count=1, quality=entity.quality.name})
		end
	end
	entity.destroy()
	for _, item in pairs(items) do
		local count = item.count
		local inserted = player.insert(item)
		-- Inventory full: put the rest on the ground --
		if inserted < count then
			surface.spill_item_stack{position=position, stack={name=item.name, count=count - inserted, quality=IS.quality(item.quality)}, enable_looted=true, allow_belts=false}
		end
	end
end

-- Called when a Mobile Factory is placed --
function placedMobileFactory(event, entity, MFPlayer, MF)
	local MFFloor = getMFFloor(entity.surface.name)
	-- If the Mobile Factory already exist for this Player --
	if MF ~= nil and MF.ent ~= nil and MF.ent.valid == true then
		MFPlayer.ent.print({"", {"gui-description.MaxPlaced"}, " ", entity.localised_name})
		refuseEntity(event, entity, MFPlayer.ent)
	-- If the Mobile Factory is placed inside the Mobile Factory --
	elseif MFFloor then
		MFPlayer.ent.print({"", {"gui-description.MFPlacedInsideFactory"}})
		refuseEntity(event, entity, MFPlayer.ent)
	-- If the Mobile Factory is placed inside a Factorissimo Building --
	elseif string.match(entity.surface.name, "Factory") then
		MFPlayer.ent.print({"", {"gui-description.MFPlacedInsideFactorissimo"}})
		refuseEntity(event, entity, MFPlayer.ent)
	-- If everything is OK --
	else
		newMobileFactory(entity)
	end
end

-- Called when a Deploy Entity is placed --
function placedDeploy(ent, MFPlayer, mf)
	-- Check if the Mobile Factory is here --
	local ents = ent.surface.find_entities_filtered{type="car", position=ent.position, radius=7}
	if ents[1] ~= nil and ents[1].valid == true and ents[1].last_user ~= nil and string.match(ents[1].name, "MobileFactory") and getMF(ents[1].last_user.name) ~= nil and getMF(ents[1].last_user.name) == mf then
		-- Check if the Mobile Factory is not Moving --
		if ents[1].speed ~= 0 then
			MFPlayer.ent.create_local_flying_text{text={"gui-description.DPGUIMFMoving"}, position=ent.position}
			MFPlayer.ent.cursor_stack.set_stack({name="MFDeploy", count=1})
		else
			-- Move the Mobile Factory --
			mf.ent.teleport({ent.position.x, ent.position.y + 0.5})
			mf.ent.orientation = 0
			-- Check if the Mobile Factory have to be Repacked first --
			if mf.deployed == true then
				mf:repack()
			end
			-- Deploy the Mobile Factory --
			mf:deploy()
		end
	else
		-- None or wrong Mobile Factory --
		MFPlayer.ent.create_local_flying_text{text={"gui-description.DPGUINoMF", MF.name}, position=ent.position}
		MFPlayer.ent.cursor_stack.set_stack({name="MFDeploy", count=1})
	end
	-- Destroy the Entity --
	ent.destroy()
end

-- Called to know if the Entity is above a Constructible Area --
function checkCCTile(entity)
	local tile = entity.surface.find_tiles_filtered{position=entity.position, radius=1, limit=1}
	if tile[1] ~= nil and tile[1].valid == true and tile[1].name == "BuildTile" then return true end
	return false
end