-- CABLE NETWORK CONFIGURATION --
-- Shared by the data stage (prototypes/network/*.lua) and the control stage (CN).
-- All numbers are balancing placeholders, see Dokumentation/Mobile Factory/Mobile factory netzwerk design.MD §4.2/§5/§6.

_mfNetworkConfig = {}

-- Cable tiers: channels per cable, bandwidth per channel (items/s) --
-- glow = glowing line on top (graphics only) --
-- underground = max. tiles an underground cable of this tier spans (like pipe-to-ground) --
-- thin = connection cable: devices may connect, always exactly 1 channel (not affected by the channel multiplier) --
_mfNetworkConfig.cableTiers = {
	{name="copper", channels=1, bandwidth=10, thin=true, underground=6, tint={1, 0.62, 0.38}},
	{name="copper-bundle", channels=4, bandwidth=10, thin=false, underground=6, tint={0.85, 0.5, 0.3}},
	{name="dimensional", channels=1, bandwidth=40, thin=true, underground=8, tint={0.75, 0.4, 1}},
	{name="dimensional-bundle", channels=4, bandwidth=40, thin=false, underground=8, tint={0.6, 0.3, 0.9}},
	{name="crystal", channels=16, bandwidth=120, thin=false, glow=true, underground=10, tint={0.4, 0.95, 1}},
	-- Late game branch cable, so devices can be connected at the crystal bandwidth --
	{name="crystal-thin", channels=1, bandwidth=120, thin=true, glow=true, underground=10, tint={0.55, 1, 1}},
}

-- Backbone cable (design document §21.3): no channel or bandwidth limit, connects only to other --
-- backbone cables, terminals and hubs (never to devices or normal cables). One color only. --
_mfNetworkConfig.backbone = {name="backbone", underground=12, glow=true, tint={0.35, 0.95, 0.6}}

-- Cable colors: cables of different colors never connect, neutral connects to every color --
_mfNetworkConfig.cableColors = {
	{name="neutral", tint={1, 1, 1}},
	{name="red", tint={1, 0.35, 0.35}},
	{name="green", tint={0.4, 1, 0.4}},
	{name="blue", tint={0.45, 0.6, 1}},
	{name="yellow", tint={1, 0.95, 0.35}},
}

-- Access Point types: channels and uplink bandwidth (items/s) --
-- quatronBase: Quatron per update (60 ticks), quatronBuffer: Quatron capacity --
-- portSlots: how many coupling slots this AP offers when placed as a port in the Control Room --
-- slotCost: how many port slots this AP takes when it is coupled to a port --
-- hub: wired root on a Mobile Factory level, reaches the pool over the backbone to the terminal --
-- of its level (no coupling), Quatron comes from the terminal (design document §21.4) --
-- terminal: the central terminal of a level, always reaches the pool, Quatron from the Internal --
-- Quatron Cube; its channels are for devices connected directly (early game, no hub needed) --
_mfNetworkConfig.accessPoints = {
	MFMiniAccessPoint = {channels=8, bandwidth=60, quatronBase=5, quatronBuffer=2000, portSlots=1, slotCost=1, mini=true},
	NetworkAccessPoint = {channels=32, bandwidth=400, quatronBase=15, quatronBuffer=5000, portSlots=4, slotCost=4, mini=false},
	MFMiniHub = {channels=8, bandwidth=60, quatronBase=5, quatronBuffer=2000, mini=true, hub=true},
	MFHub = {channels=32, bandwidth=400, quatronBase=15, quatronBuffer=5000, mini=false, hub=true},
	MFTerminal = {channels=4, bandwidth=160, quatronBase=0, quatronBuffer=5000, terminal=true},
}

-- Central terminal of every Mobile Factory level (design document §21) --
-- supplyDistance/wireDistance: electric pole values (player poles in reach connect to it) --
-- positions: default spot per level, key = MF surface field --
-- (channels, bandwidth and Quatron of the terminal: accessPoints.MFTerminal) --
_mfNetworkConfig.terminal = {
	supplyDistance = 7,
	wireDistance = 20,
	positions = {fS={0, -14}, ccS={0, -3}, gdS={0, 0}, edS={0, 0}},
}

-- Quatron costs per AP update, on top of the base cost of the AP type and the consumption --
-- of the connected devices. The total is divided by level ^ _mfQuatronScalePower (higher purity = cheaper) --
_mfNetworkConfig.quatronPerChannel = 0.5
_mfNetworkConfig.quatronPerLink = 5
-- Cable mode: the whole AP cost is divided by level ^ quatronCostPower (level 10 = /5, level 20 = /8.1) --
-- (legacy mode keeps _mfQuatronScalePower) --
_mfNetworkConfig.quatronCostPower = 0.7
-- Bandwidth bonus per Quatron level above 1 (level 10 = +45%, level 20 = +95%) --
_mfNetworkConfig.quatronLevelBandwidthBonus = 0.05
-- Bandwidth multiplier while an AP has no Quatron --
_mfNetworkConfig.starvedFactor = 0.1
-- Level bonus × Pocket Throughput research never give more than this bandwidth factor --
_mfNetworkConfig.maxBandwidthFactor = 3

-- POCKET COSTS (design document §6.5) --
-- Every device holds a small pocket dimension: keeping it open costs upkeep, everything that --
-- crosses its wall (items in/out, 100 fluid = 1 item) costs transfer Quatron. Internal routing --
-- inside a Data Assembler stays in the pocket and is free. The cost is billed to the device's AP. --
-- Runtime map settings multiply upkeep and transfer (1 = default, 0 = free). --
_mfNetworkConfig.pocket = {
	transferPerItem = 0.05,
	-- Destroying a product ("Destroy") costs this many times the transfer of the item --
	voidFactor = 2,
	devices = {
		DataAssembler = {upkeepPerMachine=0.5},
		-- Per stage: upkeepPerMachine * machines ^ upkeepPower (10 machines = 10/s, 50 = 81/s) --
		MFProcessLine = {upkeepPerMachine=0.5, upkeepPower=1.3},
		-- Per mining machine, like a stage of a Process Line --
		MFExtractor = {upkeepPerMachine=0.5, upkeepPower=1.3},
		MatterInteractor = {upkeep=0.5},
		FluidInteractor = {upkeep=0.5},
		-- sortPerItem: on top of the transfer --
		MFAutoSorter = {upkeep=0.5, sortPerItem=0.05},
		MFReturnBridge = {upkeep=0.5, sortPerItem=0.05},
		MFSupplyBridge = {upkeep=0.5, sortPerItem=0.05},
		MFCapsuleDepot = {upkeep=0.5},
	},
}

-- Pocket research (technology name = prefix .. "-" .. level) --
-- Stabilization: cost reduction per level (total, not added up) --
_mfNetworkConfig.pocketStabilization = {prefix="MFPocketStabilization", reduction={0.15, 0.30, 0.45, 0.60}}
-- Throughput: device and uplink bandwidth bonus per level --
_mfNetworkConfig.pocketThroughput = {prefix="MFPocketThroughput", levels=3, bonus=0.25}
-- Expansion: more Data Assembler machine slots and Process Line stages per level (startup setting MF-da-slot-count + this, max 20) --
_mfNetworkConfig.pocketExpansion = {prefix="MFPocketExpansion", levels=5, slots=2}

-- PROCESS LINE (scripts/objects/process-line.lua) --
-- stages: recipe stages (+ Pocket Expansion), baseCount: machines per stage without research, --
-- maxCounts: per level of the research prefix-1, prefix-2, ... --
-- buffer: items per product the line keeps between its stages (fluids: x fluidFactor) --
_mfNetworkConfig.line = {
	stages = 4,
	baseCount = 5,
	prefix = "MFLineScaling",
	maxCounts = {10, 25, 50},
	bufferDefault = 500,
	bufferMax = 5000,
	fluidFactor = 10,
}

-- EXTRACTOR (scripts/objects/extractor.lua) --
-- baseCount: machines for an ore capsule without research, maxCounts: per level of prefix-1, prefix-2 --
-- baseCount, maxCounts: machines without and with research; magazine: places for capsules; --
-- swapFactor: a waiting source has to be this much richer to replace a working one --
_mfNetworkConfig.extractor = {baseCount = 3, prefix = "MFExtractorDrills", maxCounts = {6, 9}, magazine = 10, swapFactor = 1.5}

-- CAPSULE DEPOT (scripts/objects/capsule-depot.lua) --
-- slots of the chest --
_mfNetworkConfig.depot = {slots = 50}

-- RESOURCE CATCHERS (scripts/objects/area-catcher.lua) --
-- types: size of the area in tiles, filled item, factors on the map settings for the attack --
-- (MF-catcher-radius / -wave); fieldTicks: time per ore field, safeFactor: slower without enemies, --
-- waveTicks: time between two waves; empty: what is left of a filled item when its resource is used up --
_mfNetworkConfig.catcher = {
	types = {
		MFResourceCatcher5 = {size=5, filled="MFFilledResourceCatcher5", radius=1, wave=1},
		MFResourceCatcher9 = {size=9, filled="MFFilledResourceCatcher9", radius=2, wave=3},
	},
	fieldTicks = 72,
	safeFactor = 2,
	waveTicks = 900,
	empty = {
		FilledResourceCatcher = "ResourceCatcher",
		MFFilledResourceCatcher5 = "MFResourceCatcher5",
		MFFilledResourceCatcher9 = "MFResourceCatcher9",
	},
}

-- INTERPLANETARY UPLINK (scripts/objects/interplanetary-uplink.lua) --
-- bandwidth: items/s of one uplink, shared by all Access Points of its planet; quatron: per item --
-- (defaults of the map settings MF-interplanetary-*), factor: bandwidth per level of the research --
_mfNetworkConfig.interplanetary = {
	bandwidth = 10,
	quatron = 5,
	prefix = "MFInterplanetaryBandwidth",
	factor = {2.5, 5, 10},
}

-- Optional quality bonus (Space Age): per quality level, cables get more bandwidth, --
-- Access Points more channels and more uplink bandwidth --
_mfNetworkConfig.qualityBandwidthBonus = 0.3
_mfNetworkConfig.qualityChannelBonus = 0.25

-- AUTO SORTER (scripts/objects/auto-sorter.lua) --
-- slots of the chest, freeSlots: kept for items with a target when the rest is blocked --
_mfNetworkConfig.sorter = {slots = 20, freeSlots = 2}

-- SUPPLY BRIDGE and RETURN BRIDGE (scripts/objects/supply-bridge.lua, auto-sorter.lua) --
-- wishes: kinds of items the player can pick --
_mfNetworkConfig.bridge = {slots = 30, wishes = 10, maxCount = 100000}

-- MATTER LINK (scripts/matter-link.lua) --
-- speed: items/s, quatron: units per item (defaults of the map settings MF-link-*); tiers: speed factor and --
-- range in tiles (nil = whole planet); a cell holds cellCapacity units, 1 unit = joule J in its battery; --
-- chargeSpeed: units/s on the levels of the Mobile Factory --
_mfNetworkConfig.link = {
	speed = 10,
	quatron = 1,
	tiers = {MFMatterLink = {speed=1, range=50}, MFMatterLink2 = {speed=5}},
	cellCapacity = 1000,
	joule = 1000,
	chargeSpeed = 200,
}

-- Simple Network Storage (early game, local to one cable network) --
_mfNetworkConfig.storageTypes = 5
_mfNetworkConfig.storageCapacity = 2000

-- Fluids are converted into bandwidth units: this much fluid = 1 item --
_mfNetworkConfig.fluidPerUnit = 100

-- Budget buckets hold at most this many seconds of bandwidth --
_mfNetworkConfig.budgetSeconds = 2
-- The coupling usage (AP window, signal B) is averaged over this many ticks --
_mfNetworkConfig.uplinkUsageWindow = 300

-- Device entities that need a cable connection (and a channel) in cable mode --
-- needsPool: the device only works with a coupled Access Point (no local storage use) --
_mfNetworkConfig.devices = {
	MatterInteractor = {},
	FluidInteractor = {needsPool=true},
	MFAutoSorter = {needsPool=true},
	MFReturnBridge = {needsPool=true},
	MFSupplyBridge = {needsPool=true},
	MFCapsuleDepot = {needsPool=true},
	-- A Data Assembler needs one channel per machinesPerChannel installed machines (at least 1) --
	-- and may also connect to bundle cables (anyCable), its bandwidth = channels × cable bandwidth --
	DataAssembler = {machinesPerChannel=2, anyCable=true},
	-- Process Line: one channel per stage, no matter how many machines the stage holds --
	MFProcessLine = {machinesPerChannel=1, anyCable=true},
	MFExtractor = {needsPool=true, anyCable=true},
	NetworkExplorer = {needsPool=true},
	ResourcesCollector = {needsPool=true},
	MFNetworkStorage = {storage=true},
}

-- Startup settings multipliers (balancing without editing this file) --
-- Applied once here, so prototypes (descriptions) and the control stage use the same numbers --
local function startupInt(name)
	local setting = settings ~= nil and settings.startup ~= nil and settings.startup[name] or nil
	if setting == nil or type(setting.value) ~= "number" then return 1 end
	return math.max(1, math.floor(setting.value))
end
_mfNetworkConfig.channelMultiplier = startupInt("MF-network-channel-multiplier")
_mfNetworkConfig.bandwidthMultiplier = startupInt("MF-network-bandwidth-multiplier")
for _, tier in pairs(_mfNetworkConfig.cableTiers) do
	if tier.thin ~= true then
		tier.channels = tier.channels * _mfNetworkConfig.channelMultiplier
	end
	tier.bandwidth = tier.bandwidth * _mfNetworkConfig.bandwidthMultiplier
end
for _, apType in pairs(_mfNetworkConfig.accessPoints) do
	apType.channels = apType.channels * _mfNetworkConfig.channelMultiplier
	apType.bandwidth = apType.bandwidth * _mfNetworkConfig.bandwidthMultiplier
end

-- Entity name of a cable --
function _mfNetworkConfig.cableName(tier, color)
	return "MFCable-" .. tier .. "-" .. color
end

-- Entity name of an underground cable (pipe-to-ground like, one entrance + one exit) --
function _mfNetworkConfig.undergroundName(tier, color)
	return "MFCableUG-" .. tier .. "-" .. color
end
