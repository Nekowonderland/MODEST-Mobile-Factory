local function merge(list)
	local ret = {}
	for _, array in pairs(list) do
		for _, value in pairs(array) do
			table.insert(ret, value)
		end
	end
	return ret
end

-- Update System --
_mfBaseUpdatePerTick = 100
_mfScanTicks = 100
_mfScanTicks = 100

-- Mobile Factory Surfaces name --
_mfSurfaceName = "mfSurface"
_mfControlSurfaceName = "ControlRoom"
_mfGunDeckSurfaceName = "GunDeck"
_mfEnergyDeckSurfaceName = "EnergyDeck"

-- Energy Deck (design document §21.7): free building area of ±_mfEnergyDeckSize tiles, --
-- entrance on the factory floor left of the Control Room entrance, exit on the Energy Deck --
_mfEnergyDeckSize = 32
-- Old portal areas (until 17.10.2026), only used to remove their tiles from existing saves --
_mfEnergyDeckEntranceArea = {{-8,-34},{-4,-32}}
_mfEnergyDeckExitArea = {{-3,5},{3,8}}
-- Internal Energy Cube position on the Energy Deck (inside the terminal's supply area) --
_mfEnergyDeckIECPosition = {-1, -10}

-- Planet floors (design document §13.5, Planetenfaltung): an extra factory floor folded out of a --
-- planet keeps that planet's surface properties. Surface name: _mfSurfaceName .. player .. "@" .. planet, --
-- so every factory floor rule (placement, tiles, VoidTile chunks) applies to it as well --
_mfPlanetFloorSeparator = "@"
-- MF field of a planet floor surface: _mfPlanetFloorKeyPrefix .. planet --
_mfPlanetFloorKeyPrefix = "pf_"
-- Half width of the starting build area of a planet floor (20x20) --
_mfPlanetFloorSize = 10
-- Terminal position on a planet floor --
_mfPlanetFloorTerminalPosition = {0, -6}
-- Folding costs, taken from the Data Network pool first, then from the player's inventory --
_mfPocketFoldCosts = {
	vulcanus = {{"calcite", 200}, {"coal", 200}, {"DimensionalCrystal", 50}},
	fulgora  = {{"scrap", 400}, {"DimensionalCrystal", 50}},
	gleba    = {{"stone", 200}, {"wood", 100}, {"DimensionalCrystal", 50}},
	aquilo   = {{"ice", 200}, {"DimensionalCrystal", 50}},
}
-- Planets without an entry above --
_mfPocketFoldDefaultCost = {{"DimensionalCrystal", 100}}

-- Dimensional Anchor (design document §22, placeholder balance). Upkeep in anchor units per second: --
-- every level costs a base value plus its floor area (counted tiles, see ANC.levelArea); --
-- Quatron of level L is worth _mfAnchorQuatronEfficiency(L) units, a Dimensional Crystal a fixed value --
_mfAnchor = {
	position = {-1, 6},           -- default spot in the Control Room, x -4..2 (nearest free spot if taken)
	levelBase = 2,                -- units/s per level
	perTile = 0.001,              -- units/s per floor tile
	restFactor = 0.1,             -- a level folded to rest costs this share
	bufferSeconds = 300,          -- the internal buffer holds this many seconds of the full upkeep
	minBuffer = 1000,             -- ... but at least this many units
	crystalValue = 1000,          -- units per Dimensional Crystal (emergency input, efficiency 1)
	crystalBelow = 0.25,          -- crystals are only burnt while the buffer is below this share
	warnSeconds = 60,             -- warn the owner when the buffer lasts less than this
	-- Escalation while the buffer stays empty (design document §22.4): stage 1 at once, stage 2 and 3 --
	-- after this many seconds without any charge --
	contractAfter = 60,
	restAfter = 120,
	unstableBandwidth = 0.5,      -- stage 1+: bandwidth factor of every Access Point of the Mobile Factory
	-- Stage 1+: machines on the levels run every other second only (half speed) --
	throttleTypes = {"assembling-machine", "furnace", "lab", "mining-drill"},
	throttleRefresh = 30,         -- seconds between two scans for new machines
	-- Stage 2: everything outside the core square (half size) of a level folds together; levels --
	-- without an entry (Control Room = pool, Energy Deck = fixed size) don't contract --
	core = {fS = 50, gdS = 10},
	planetCore = _mfPlanetFloorSize,
	contractRefresh = 10,         -- seconds between two scans for new entities in contracted areas
	freezeInterval = 10,          -- seconds between two levels folding to rest when the buffer is empty
	unfoldAbove = 0.5,            -- levels folded by the anchor unfold again above this buffer share
	unfoldSeconds = 30,           -- unfolding a level takes this long
	areaRefresh = 600,            -- seconds between two area counts (tile changes recount earlier)
	-- Levels that never fold (entrance and the anchor itself) --
	fixed = {fS = true, ccS = true},
	-- Default rest order when the buffer is empty: first entry folds first (planet floors before) --
	priority = {"gdS", "edS"},
	-- Entities that keep running on a level at rest (MF infrastructure) --
	keepRunning = {MFTerminal = true, InternalEnergyCube = true, InternalQuatronCube = true},
}
-- Anchor units per Quatron of a purity level: 3 at level 1, 10 at level 20 --
function _mfAnchorQuatronEfficiency(level)
	level = math.max(1, math.min(20, level or 1))
	return 3 + 7 * (level - 1) / 19
end

-- Old Gun Deck Belt/Pole marker on the factory floor (removed 29.10.2026, TRM.removeGunDeckLinks) --
_mfGunDeckLinkFactoryArea = {{4,-34},{8,-32}}

-- Mobile Factory Energy --
_mfInternalEnergy = 1500000000
_mfInternalEnergyMax = 3000000000

-- Mobile Factory Shield --
_mfShieldChargeRate = 10
_mfShieldComsuption = 25000

-- Mobile Factory Lasers settings --
_mfBaseLaserRadius = 10
_mfBaseLaserNumber = 1

-- Mobile Factory Quatron Drain settings --
_mfQuatronDrain = 1000

-- Mobile Factory Energy Drain settings --
_mfEnergyDrain = 10000000

-- Mobile Factory Fluid Drain settings --
_mfFluidDrain = 10000
_mfFluidConsomption = 10

-- Mobile Factory Item Drain settings --
_mfItemsDrain = 100
_mfBaseItemEnergyConsumption = 1000

-- Mobile Factory Construction Lasers settings (scripts/objects/construction-laser.lua) --
_mfConstructionRadiusFactor = 2 -- x Laser radius
_mfConstructionPerLaser = 5 -- operations per second, x number of Lasers x Laser efficiency
_mfConstructionMaxSpeed = 120 -- upper limit of operations per second, keeps the update time low
_mfConstructionEnergy = 50000 -- J per operation

-- Mobile Factory Jump Drive settings --
_mfMaxJumpCharge = 500
_chargeAddedPerJumpCharger = 150
_chargeRateAddedPerJumpCharger = 1
_mfJumpEnergyDrain = 300000

-- Mobile Factory Fuel Burner settings --
_mfMaxFuelValue = 4000000
_mfFuelMultiplicator = 1

-- Mobile Factory Sync Area settings --
-- _mfSyncAreaPosition = {x=0, y=0}
-- _mfSyncAreaRadius = 10
-- _mfSyncAreaAllowedTypes =
-- {
-- 	resource=true,
-- 	container=true,
-- 	["logistic-container"]=true,
-- 	["storage-tank"]=true,
-- 	accumulator=true
-- }

-- Mobile Factory Sync Area extra entity information needed --
-- _mfSyncAreaExtraDetails = {
-- 	["item-entity"] = {["stack"] = "stack"},
-- 	["entity-ghost"] = {["inner_name"] = "ghost_name"},
-- 	["tile-ghost"] = {["inner_name"] = "ghost_name"},
-- }

-- Mobile Factory Sync Area, ignored for collision, entity types --
-- _mfSyncAreaIgnoredTypes = {
-- 	beam = true,
-- 	["flying-text"] = true,
-- 	["fire"] = true,
-- 	["particle"] = true,
--     ["projectile"] = true,
-- 	["highlight-box"] = true,
-- 	["speech-bubble"] = true,
-- 	["item-request-proxy"] = true,
-- 	["sticker"] = true,
-- }

-- Mobile Factory Internal Distrubution --
_mfBaseEnergyAccSend = 1000000

-- Power Drain Pole settings --
_pdpEnergyRadius = 10
_pdpEnergyDrain = 1000000
_pdpEnergyLaser = 1

-- Deep Tank settings --
_dtMaxFluid = 10000000

-- Matter Serialization settings --
_mfBaseMaxItems = 10000
_mfDataStorageCapacity = 1000
_mfNAPQuatronCapacity = 5000
_mfNAPAreaSize = 50
_mfNAPQuatronDrainPerUpdate = 15
_mfDASlotCount = settings.startup["MF-da-slot-count"] and settings.startup["MF-da-slot-count"].value or 6
-- Legacy wireless network (old NAP radius) instead of the cable network, see scripts/network/cable-network.lua --
_mfLegacyWireless = settings.startup["MF-network-legacy-wireless"] ~= nil and settings.startup["MF-network-legacy-wireless"].value == true
_mfMIQuatronDrainPerUpdate = 8
_mfFIQuatronDrainPerUpdate = 8
_mfNEQuatronDrainPerUpdate = 3
_mfDAQuatronDrainPerUpdate = 1
_mfQuatronScalePower = 1.3
_mfQuatronReactorMaxEnergyCapacity = 25000
_mfQuatronMaxFluidBurntPerOperation = 1000

-- Resources Collector settings --
_mfRCLUpdateTick = 20
_mfRCLMaxCharge = 1000
-- The Resources Collector borrows Quatron from its Access Point for this many seconds of work, --
-- but never more than this share of the Access Point's Quatron (so the network isn't drained) --
_mfRCLBorrowSeconds = 10
_mfRCLBorrowShare = 0.25
_mfRCLRadius = 50
_mfRCLFilterSlots = 5 -- Resources Collector priority filter: these Resources are collected first --
_mfRCLTankSize = 10000
_mfRCLModuleSlots = 4 -- Resources Collector module slots, see scripts/objects/collector-modules.lua --
_mfOreCleanerResourcesPerExtraction = 19
_mfOreCleanerExtractionTicks = 20
_mfOreCleanerMaxDistance = 100

-- Fluid Extractor settings --
_mfFEFluidPerExtraction = 15
_mfFEMaxCharge = 1000
_mfFluidExtractorMaxDistance = 100

-- Unlocked Technology Functions --
_MFResearches = {}
_MFResearches["ControlCenter"] = "updateFactoryFloorForCC"
_MFResearches["DeepStorage"] = "createDeepStorageArea"
_MFResearches["DeepTank"] = "createDeepTankArea"
_MFResearches["ConstructibleArea1"] = "createConstructibleArea1"
_MFResearches["ConstructibleArea2"] = "createConstructibleArea2"
_MFResearches["MatterSerialization"] = "createNetworkControllerArea"
_MFResearches["JumpDrive"] = "createJumpDriveArea"
_MFResearches["GunDeck"] = "createGunDeckArea"
_MFResearches["GunDeckExtension1"] = "applyGunDeckSize"
_MFResearches["GunDeckExtension2"] = "applyGunDeckSize"
_MFResearches["GunDeckExtension3"] = "applyGunDeckSize"
_MFResearches["MFDimensionalAnchor"] = "createDimensionalAnchor"

-- Gun Deck build area: half width of the square per extension research (index 1 = no extension, 20x20) --
_mfGunDeckSizes = {10, 15, 20, 25}

-- Gun Deck debug: draws range circles and turret state text in-game (toggled per-player via Options GUI)
_mfGunDeckDebug = false

-- Gun Deck: damage per shot for known bullet ammo types.
-- Used as fallback if the prototype action chain is not accessible at runtime.
-- Range, cooldown, fire rate and energy cost are read directly from entity/ammo prototypes.
_mfGunDeckAmmoDamage = {
    ["firearm-magazine"]         = 5,
    ["piercing-rounds-magazine"] = 8,
    ["uranium-rounds-magazine"]  = 24,
}

-- Gun Deck: per-turret overrides for values that cannot be read from prototypes.
-- All "electric-turret" type turrets (laser-turret and any modded equivalent, e.g. shock
-- turrets) need a damagePerShot value here - damage comes from a beam/projectile entity
-- chain that is not directly accessible at runtime. damageType is optional and defaults
-- to "laser" if omitted.
-- Range, cooldown and energy cost are always read from entity.prototype.attack_parameters.
_mfGunDeckTurretConfigs = {
    ["laser-turret"] = {
        damagePerShot = 30,
    },
    ["adikings-shock-turret"] = {
        -- Mod: ShockTurret3 (a.k.a. "Shock turret") - base damage from its own
        -- startup setting default (adikings-shock-turret-damage = 13).
        damagePerShot = 13,
        damageType = "electric",
    },
}


-- Energy Laser --
_mfEnergyLaserTargets =
{
	"EnergyCubeMK1",
	"EnergyCubeMK2",
	"EnergyCubeMK3"
}

-- Quatron Laser --
_mfQuatronLaserTargets =
{
	"QuatronCubeMK1",
	"QuatronCubeMK2",
	"QuatronCubeMK3",
	"NetworkAccessPoint",
	"MFMiniAccessPoint",
	"ResourcesCollector"
}

-- Entity name to TAG Table --
_mfTagsTable = {}
_mfTagsTable["ResourcesCollector"] = "RCL"
-- GUI Settings --
_GUIButtonsSize = 15
_mfGUIDragAreaSize = 25
_mfGUICloseButtonSize = 20
_mfDefaultGuiHeight = 10
_mfDefaultGuiWidth = 10
_mfMainGUIPosX = 300
_mfMainGUIPosY = 0
_mfInfoGUIButtonsSize = 25

-- GUI Name List --
_mfGUIName =
{
	MainGUI = "MFMainGUI",
	InfoGUI = "MFInfoGUI",
	OptionGUI = "MFOptionGUI",
	TooltipGUI = "MFTooltipGUI",
	SwitchMF = "MFSwitchMFGUI",
	TPGUI = "MFTPGUI",
	DeployGUI = "MFDeployGUI",
	SlotGUI = "MFSlotGUI",
	RecipeGUI = "MFRecipeGUI",
	RecipeInfoGUI = "MFRecipeInfoGUI",
	CameraGUI = "MFCameraGUI"
}

-- Tooltip GUIs that have to be oppened by the Shortcut --
_mfShortcutGUI =
{
	QuatronReactor = true
}

-- Event Tick --
_eventTick5=5 -- Teleportation --
_eventTick7=7 -- Data Assembler GUI Progress Bars --
_eventTick15=15 -- Mobile Factory Deployment --
_eventTick27=27 -- Mobile Factory Fuel --
_eventTick30=30 -- Mobile Factory Gun Deck combat
_eventTick49=49 -- Mobile Factory Lights --
_eventTick55=55 -- GUI --
_eventTick60=60 -- Mobile Factory Lasers/Jump Drive --
_eventTick80=80 -- Mobile Factory Internal Inventory --
_eventTick90=90 -- Mobile Factory Entities Scan --
_eventTick125=125 -- Mobile Factory Modules Scan --
_eventTick150=150 -- Floor Is Lava Update --
_eventTick1200=1200 -- Factory Pollution --

-- Pollution of the Mobile Factory: emitted outside by the invisible MFPollutionEmitter --
-- (emissions_per_minute 30000 / 60 crafts per minute); the backlog it may hold before the rest is polluted directly --
_mfPollutionPerCraft = 500
_mfPollutionMaxBacklog = 120

-- Colors --
_mfWhite = {255,255,255}
_mfBlue = {108, 114, 229}
_mfGreen = {92, 232, 54}
_mfPurple = {155, 0, 168}
_mfRed = {231, 5, 5}
_mfOrange = {255, 131, 0}
_mfYellow = {244, 208, 63}

-- Table of Label Style --
_mfLabelType =
{
	yellowTitle = "yellow_label"
}

-- Table of Recipes Unlocked by Initial Research --
_MFStartingRecipes = {"MobileFactory", "DimensionalTile", "mfStone"}

-- Fuel to use in MF
_MFVehicleFuelPrototype = nil
_MFVehicleFuelsByName = {
	["coal"] = true,
	["wood"] = true,
}