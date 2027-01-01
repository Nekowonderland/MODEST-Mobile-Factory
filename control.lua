pcall(require,'__debugadapter__/debugadapter.lua')

GUI = GUI or {}
UpSys = UpSys or {}
Event = Event or {}

require("utils/profiler.lua")
require("utils/settings.lua")
require("utils/network-config.lua")
require("utils/radar-config.lua")
require("utils/fluid-box.lua")
require("scripts/Util.lua")
require("scripts/network/item-store.lua")
require("scripts/network/cable-network.lua")
require("scripts/GUI-API.lua")
require("scripts/Energy-Interface.lua")
require("utils/surface.lua")
require("utils/cc-extension.lua")
require("utils/remote.lua")
require("scripts/GUI/gui.lua")
require("scripts/game-update.lua")
require("scripts/events.lua")
require("scripts/objects/mobile-factory.lua")
require("scripts/objects/resources-collector.lua")
require("scripts/objects/collector-modules.lua")
require("scripts/objects/data-network.lua")
require("scripts/objects/network-controller.lua")
require("scripts/objects/network-access-point.lua")
require("scripts/objects/access-point-gui.lua")
require("scripts/objects/network-storage.lua")
require("scripts/objects/data-storage.lua")
require("scripts/objects/matter-interactor.lua")
require("scripts/objects/fluid-interactor.lua")
require("scripts/objects/auto-sorter.lua")
require("scripts/objects/supply-bridge.lua")
require("scripts/matter-link.lua")
require("scripts/objects/interactor-gui.lua")
require("scripts/GUI/status-blocks.lua")
require("scripts/objects/data-assembler.lua")
require("scripts/objects/assembler-gui.lua")
require("scripts/objects/process-line.lua")
require("scripts/objects/slot-plan.lua")
require("scripts/objects/machine-swap.lua")
require("scripts/objects/slot-quality.lua")
require("scripts/objects/slot-freshness.lua")
require("scripts/objects/network-explorer.lua")
require("scripts/objects/explorer-list.lua")
require("scripts/objects/internal-inventory.lua")
require("scripts/objects/internal-energy.lua")
require("scripts/objects/internal-quatron.lua")
require("scripts/objects/jump-drive.lua")
require("scripts/objects/jump-charger.lua")
require("scripts/objects/energy-cube.lua")
require("scripts/objects/energy-laser.lua")
require("scripts/objects/quatron-cube.lua")
require("scripts/objects/tesseract-energy-cube.lua")
require("scripts/objects/tesseract-quatron-cube.lua")
require("scripts/objects/quatron-laser.lua")
require("scripts/objects/quatron-reactor.lua")
require("scripts/objects/deep-storage.lua")
require("scripts/objects/deep-tank.lua")
require("scripts/objects/storage-gui.lua")
require("scripts/objects/MFPlayer.lua")
require("scripts/objects/resource-catcher.lua")
require("scripts/objects/area-catcher.lua")
require("scripts/objects/extractor.lua")
require("scripts/objects/extractor-gui.lua")
require("scripts/objects/capsule-depot.lua")
require("scripts/objects/energy-dispenser.lua")
require("scripts/objects/gun-deck.lua")
require("scripts/objects/gun-deck-twins.lua")
require("scripts/objects/gun-deck-range.lua")
require("scripts/objects/terminal.lua")
require("scripts/objects/dimensional-anchor.lua")
require("scripts/objects/anchor-gui.lua")
require("scripts/objects/dimensional-radar.lua")
require("scripts/objects/interplanetary-uplink.lua")
require("scripts/objects/construction-laser.lua")

-- When the mod init --
function onInit()

	-- Check if mod being initialized for the very first time
	-- This *need* to be at the very begginng of on_init callback
	storage.allowMigration = ( next(storage) ~= nil )

	-- Update System --
	storage.entsTable = storage.entsTable or {}
	storage.upsysTickTable = storage.upsysTickTable or {}
	storage.entsUpPerTick = storage.entsUpPerTick or _mfBaseUpdatePerTick
	storage.upSysLastScan = storage.upSysLastScan or 0
	-- Resource Collector --
	storage.ResourceCollectorTable = storage.ResourceCollectorTable or {}
	storage.RCLUpdateIndex = 1
	-- Performance
	storage.useVanillaChooseElem = storage.useVanillaChooseElem or false
	-- Data Network --
	storage.dataNetworkID = storage.dataNetworkID or 0
	storage.dataAssemblerBlacklist = storage.dataAssemblerBlacklist or {}
	-- Floor Is Lava --
	storage.floorIsLavaActivated = storage.floorIsLavaActivated or false
	-- Table of all Objects --
	storage.objectsTable = storage.objectsTable or {}
	-- Research --
	for _, force in pairs(game.forces) do
		if settings.startup["MF-initial-research-complete"] and settings.startup["MF-initial-research-complete"].value == true then
			force.technologies["DimensionalOre"].researched = true
		end
		if settings.startup["MF-gun-deck-pre-researched"] and settings.startup["MF-gun-deck-pre-researched"].value == true then
			force.technologies["GunDeck"].researched = true
		end
	end

	-- Create the Objects Table --
	createTableList()
	-- Migrate all Objects --
	for _, obj in pairs(storage.objTable) do
		if obj.tableName and obj.tag then
			if _G[obj.tag].refresh then
				for _, entry in pairs(storage[obj.tableName]) do
					entry:refresh()
				end
			end
			if _G[obj.tag].validate then
				for _, entry in pairs(storage[obj.tableName]) do
					entry:validate()
				end
			end
		end
	end

	-- storage.syncTile = storage.syncTile or "dirt-7"
	-- Validate the Tile Used for the Sync Area --
	-- validateSyncAreaTile()
	-- Ensure All Needed Tiles are Present --
	checkNeededTiles()
	enableSandRecipes()
	createProductsList()
	-- Dimensional Ore/Fluid on existing planet surfaces (new chunks only) --
	addDimensionalResourcesToPlanets()

	-- One-time patch: add hazard border tiles to existing GunDeck surfaces
	if not storage.gunDeckBorderPatched then
		for _, mf in pairs(storage.MFTable or {}) do
			if mf.gdS ~= nil and mf.gdS.valid then
				createTilesSurface(mf.gdS, -11, -11, 11, 11, "refined-hazard-concrete-right")
				createTilesSurface(mf.gdS, -10, -10, 10, 10, "tutorial-grid")
				createTilesSurface(mf.gdS, -3, 7, 3, 9, "refined-hazard-concrete-right")
			end
		end
		storage.gunDeckBorderPatched = true
	end

	-- Energy Deck + terminals on every level, old power bridges migrated (design document §21) --
	for _, mf in pairs(storage.MFTable or {}) do
		if mf.fS ~= nil and mf.fS.valid == true then
			-- Levels created before the planet floors were folded out of Nauvis (default properties) --
			if mf.originPlanet == nil then mf.originPlanet = "nauvis" end
			validatePlanetFloors(mf)
			if mf.edS == nil or mf.edS.valid == false then mf.edS = nil createEnergyDeckSurface(mf) end
			TRM.setupMF(mf)
			-- Dimensional Anchor researched before it existed / lost --
			if Util.technologyUnlocked("MFDimensionalAnchor", getForce(mf.player)) then createDimensionalAnchor(mf) end
		end
	end

	-- Remove Existing Render Objects --
	rendering.clear("MODEST_Factory")

	-- Cable Network: register every cable and node again (render objects were just cleared) --
	CN.init()
	CPD.registerLost()
	CN.rebuildAll()
	storage.mfNet.overlays = {}

	-- Create all MFPlayers if needed --
	if storage.playersTable == nil then storage.playersTable = {} end
	for _, player in pairs(game.players) do
		Event.initPlayer({player_index = player.index})
	end

	-- Recreate GUIs --
	for _, MFPlayer in pairs(storage.playersTable or {}) do
		if MFPlayer.ent ~= nil and MFPlayer.ent.valid == true then
			GUI.createMFMainGUI(MFPlayer.ent)
		else
			--destroy the gui object properly
		end
	end

	-- Validate MF Fuel --
	storage.MFFuel = nil
	local expectedFuels = _MFVehicleFuelsByName
	local baseMF = prototypes.entity["MobileFactory"]
	for fuelName in pairs(expectedFuels) do
		local fuel = prototypes.item[fuelName]
		if fuel ~= nil
			and fuel.fuel_value and fuel.fuel_value > 0
			and baseMF ~= nil and baseMF.burner_prototype ~= nil
			and Util.fuelFits(fuel, baseMF.burner_prototype)
		then
			storage.MFFuel = fuel
			_MFVehicleFuelPrototype = fuel
		end
	end

	-- Check the Objects Table --
	for k, obj in pairs(storage.objectsTable) do
		if obj.meta ~= nil and _G[obj.meta] ~= nil and _G[obj.meta].valid ~= nil then
			if _G[obj.meta].valid(obj) == false then
				storage.objectsTable[k] = nil
			end
		else
			storage.objectsTable[k] = nil
		end
	end

end

function onLoad(event)
	-- Rebuild all Objects --
	for _, obj in pairs(storage.objTable) do
		if obj.tableName ~= nil and obj.tag ~= nil and _G[obj.tag] ~= nil then
			for _, entry in pairs(storage[obj.tableName] or {}) do
				_G[obj.tag]:rebuild(entry)
			end
		end
	end
	_MFVehicleFuelPrototype = storage.MFFuel
end

-- Filters --
-- Used for on_entity_died and on_post_entity_died: exclude purely ambient/enemy entities
_mfEntityFilter = {
	{filter = "type", type = "unit", invert = true},
	{filter = "type", type = "tree", mode = "and", invert = true},
	{filter = "type", type = "simple-entity", mode = "and", invert = true},
	{filter = "type", type = "unit-spawner", mode = "and", invert = true},
	{filter = "type", type = "turret", mode = "and", invert = true},
	{filter = "type", type = "fish", mode = "and", invert = true}
}

-- Used for on_entity_damaged: identical scope to _mfEntityFilter
-- F2: was a copy of _mfEntityFilter (likely leftover from a planned extension)
_mfEntityFilterWithCBJ = _mfEntityFilter

-- F2 (6.2): filter for build/place/mine events – exclude entity types MF never handles
_mfBuildRemoveFilter = {
	{filter = "type", type = "unit", invert = true},
	{filter = "type", type = "tree", mode = "and", invert = true},
	{filter = "type", type = "unit-spawner", mode = "and", invert = true},
	{filter = "type", type = "fish", mode = "and", invert = true},
	{filter = "type", type = "projectile", mode = "and", invert = true},
	{filter = "type", type = "particle", mode = "and", invert = true}
}

-- When a player join the game --
function initAPlayer(event)
	if mfCall(Event.initPlayer, event) == true then
		if event.player_index ~= nil and game.players[event.player_index] ~= nil and game.players[event.player_index].name ~= nil then
			game.print({"gui-description.initAPlayer_PlayerInitFailed", game.players[event.player_index].name})
		else
			game.print({"gui-description.initAPlayer_PlayerInitFailed", {"gui-description.Unknown"}})
		end
	end
end

-- If player entered or living a vehicle --
function onPlayerDriveStatChange(event)
	mfCall(Event.playerDriveStatChange, event)
end

-- On every Tick --
function onTick(event)
	mfCall(Event.tick, event)
end

-- Watch damages --
function onEntityDamaged(event)
	mfCall(Event.entityDamaged, event)
end

-- Called when something is placed --
function whenSomethingWasPlaced(event)
	if mfCall(Event.somethingWasPlaced, event) == true then
		game.print({"gui-description.whenSomethingWasPlaced_Failed"})
		local entity = event.created_entity or event.entity or event.destination
		if entity ~= nil and entity.valid == true then
			entity.destroy()
		end
	end
	-- Register cables and network nodes (only if the entity survived the placement rules) --
	mfCall(CN.onBuilt, event)
end

-- When something is cloned --
function whenSomethingWasCloned(event)
	mfCall(Event.somethingWasCloned, event)
	mfCall(CN.onBuilt, event)
end

-- When something is removed or destroyed --
function whenSomethingWasRemoved(event)
	-- Unregister cables and network nodes first, while the entity is still valid --
	mfCall(CN.onRemoved, event)
	mfCall(Event.somethingWasRemoved, event)
end

-- Called after an Entity die --
function onGhostPlacedByDie(event)
	if mfCall(Event.ghostPlacedByDie, event) == true then
		game.print({"gui-description.onGhostPlacedByDie_Failed"})
		if event.ghost ~= nil and event.ghost.valid == true then
			event.ghost.destroy()
		end
	end
end

-- Called when a GUI is Opened --
function onGuiOpened(event)
	mfCall(GUI.guiOpened, event)
end

-- A GUI was closed --
function onGuiClosed(event)
	mfCall(GUI.guiClosed, event)
end

-- When a GUI Button is clicked --
function onButtonClicked(event)
	-- Close the MF: Base Error window --
	if event.element.name == "MFErrorContinue" then
		local player = getPlayer(event.player_index)
		if player.gui.screen.MFBaseErrorWindows ~= nil and player.gui.screen.MFBaseErrorWindows.valid == true then
			player.gui.screen.MFBaseErrorWindows.destroy()
		end
		return
	end
	if mfCall(GUI.buttonClicked, event) == true then
		getPlayer(event.player_index).print({"gui-description.updatingGUI_Failed"})
		mfCall(Event.clearGUI, event)
	end
end

-- When a GUI Element changed --
function onGuiElemChanged(event)
	if mfCall(GUI.onGuiElemChanged, event) == true then
		getPlayer(event.player_index).print({"gui-description.updatingGUI_Failed"})
		mfCall(Event.clearGUI, event)
	end
end

-- When a technology is finished --
function onTechnologyFinished(event)
	mfCall(Event.technologyFinished, event)
end

-- Called when a Player select an Entity --
function onSelectedEntityChanged(event)
	mfCall(Event.selectedEntityChanged, event)
end

-- Called when a Setting is pasted --
function onSettingsPasted(event)
	mfCall(Event.settingsPasted, event)
end

-- Called when a new Force is created --
function onForceCreated(event)
	mfCall(Event.forceCreated, event)
end

-- Called when a Player changed his team --
function onPlayerChangedForce(event)
	mfCall(Event.playerChangedForce, event)
end

-- Called when a Player settup a Blueprint --
function onPlayerSetupBlueprint(event)
	mfCall(Event.playerSetupBlueprint, event)
end

-- An area was chosen with a selection tool (Deep Scan of the Dimensional Radar) --
function onPlayerSelectedArea(event)
	mfCall(RDR.areaSelected, event)
end

-- Called when a Localized Name is requested --
function onStringTranslated(event)
	mfCall(GUI.onStringTranslated, event)
end

-- Called when a Entity is rotated --
function onEntityRotated(event)
	mfCall(Event.entityRotated, event)
	mfCall(CN.onRotated, event)
end

-- Called when a Shortcut is pressed --
function onShortcutPressed(event)
	mfCall(Event.onShortcut, event)
end

-- Called when a new chunk is generated --
function onChunkGenerated(event)
	mfCall(Event.chunkGenerated, event)
end

-- Called when a Lua Shortcut is pressed --
function onLuaShortcut(event)
	if event.prototype_name == "MFNetworkView" then
		local player = getPlayer(event.player_index)
		if player ~= nil then mfCall(CN.toggleViewMode, player) end
	end
end

-- Called when the MFCleanGUI is sent --
function clearAllGUI(event)
	mfCall(Event.clearGUI, event)
end

-- Events --
script.on_init(onInit)
script.on_configuration_changed(onInit)
script.on_load(onLoad)
script.on_event(defines.events.on_cutscene_cancelled, initAPlayer)
script.on_event(defines.events.on_player_created, initAPlayer)
script.on_event(defines.events.on_player_joined_game, initAPlayer)
--script.on_event(defines.events.on_player_removed, RemoveAPlayer)
script.on_event(defines.events.on_player_driving_changed_state, onPlayerDriveStatChange)
script.on_event(defines.events.on_tick, onTick)
script.on_event(defines.events.on_entity_damaged, onEntityDamaged, _mfEntityFilterWithCBJ)
-- F2 (6.2): _mfBuildRemoveFilter added to entity events to skip irrelevant types
script.on_event(defines.events.on_built_entity, whenSomethingWasPlaced, _mfBuildRemoveFilter)
script.on_event(defines.events.on_player_built_tile, whenSomethingWasPlaced)
script.on_event(defines.events.script_raised_built, whenSomethingWasPlaced, _mfBuildRemoveFilter)
script.on_event(defines.events.script_raised_revive, whenSomethingWasPlaced, _mfBuildRemoveFilter)
script.on_event(defines.events.on_robot_built_entity, whenSomethingWasPlaced, _mfBuildRemoveFilter)
script.on_event(defines.events.on_robot_built_tile, whenSomethingWasPlaced)
script.on_event(defines.events.on_entity_cloned, whenSomethingWasCloned, _mfBuildRemoveFilter)
script.on_event(defines.events.on_player_mined_entity, whenSomethingWasRemoved, _mfBuildRemoveFilter)
script.on_event(defines.events.on_player_mined_tile, whenSomethingWasRemoved)
script.on_event(defines.events.on_robot_mined_entity, whenSomethingWasRemoved, _mfBuildRemoveFilter)
script.on_event(defines.events.on_robot_mined_tile, whenSomethingWasRemoved)
script.on_event(defines.events.script_raised_destroy, whenSomethingWasRemoved, _mfBuildRemoveFilter)
script.on_event(defines.events.on_entity_died, whenSomethingWasRemoved, _mfEntityFilter)
script.on_event(defines.events.on_post_entity_died, onGhostPlacedByDie, _mfEntityFilter)
script.on_event(defines.events.on_player_removed_equipment, function(event) mfCall(ML.equipmentRemoved, event) end)
script.on_event(defines.events.on_gui_opened, onGuiOpened)
script.on_event(defines.events.on_gui_closed, onGuiClosed)
script.on_event(defines.events.on_gui_click, onButtonClicked)
script.on_event(defines.events.on_gui_elem_changed, onGuiElemChanged)
script.on_event(defines.events.on_gui_checked_state_changed, onGuiElemChanged)
script.on_event(defines.events.on_gui_selection_state_changed, onGuiElemChanged)
script.on_event(defines.events.on_gui_text_changed, onGuiElemChanged)
script.on_event(defines.events.on_gui_switch_state_changed, onGuiElemChanged)
script.on_event(defines.events.on_gui_selected_tab_changed, onGuiElemChanged)
script.on_event(defines.events.on_research_finished, onTechnologyFinished)
script.on_event(defines.events.on_selected_entity_changed, onSelectedEntityChanged)
script.on_event(defines.events.on_entity_settings_pasted, onSettingsPasted)
script.on_event(defines.events.on_force_created, onForceCreated)
script.on_event(defines.events.on_player_changed_force, onPlayerChangedForce)
script.on_event(defines.events.on_player_setup_blueprint, onPlayerSetupBlueprint)
script.on_event(defines.events.on_player_selected_area, onPlayerSelectedArea)
script.on_event(defines.events.on_string_translated, onStringTranslated)
script.on_event(defines.events.on_player_rotated_entity, onEntityRotated)
script.on_event("OpenTTGUI", onShortcutPressed)
script.on_event("CloseGUI", onShortcutPressed)
script.on_event(defines.events.on_chunk_generated, onChunkGenerated)
script.on_event(defines.events.on_lua_shortcut, onLuaShortcut)

-- Add the Clean GUI Command --
commands.add_command("MFClearGUI", "Clean all Mobile Factory GUIs", clearAllGUI)

-- Debug Commands --
local addDebugCommands = true
if addDebugCommands == true then

end -- end addDebugCommands check