-- Offline test of the cable network with a minimal mock of the Factorio API --
-- Run from the mod root: lua <this file>
package.path = "./?.lua;" .. package.path

local failures = 0
local function check(cond, msg)
	if cond then print("  ok   " .. msg) else print("  FAIL " .. msg) failures = failures + 1 end
end

---------------------------------------------------------------- mocks
storage = {}
settings = {startup = {}}
defines = {events = {on_entity_died = 99, on_player_mined_entity = 1}, direction = {north=0, east=4, south=8, west=12}}
local tick = 0
local surfaces = {}
game = {
	tick = 0,
	surfaces = surfaces,
	get_player = function() return nil end,
	print = function(...) end,
}
local function setTick(t) tick = t game.tick = t end

prototypes = {
	item = {
		["iron-plate"] = {name="iron-plate", stack_size=100, get_spoil_ticks=function() return 0 end},
		["fish"] = {name="fish", stack_size=100, get_spoil_ticks=function() return 1000 end, spoil_result={name="spoilage"}},
		["spoilage"] = {name="spoilage", stack_size=100, get_spoil_ticks=function() return 0 end},
	},
	quality = {normal={}, rare={}},
	entity = {},
}
function getDataNetworkID() return 1 end
function getEntID() return 1 end
function table_size(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
rendering = setmetatable({}, {__index=function() return function() return {valid=true, destroy=function() end} end end})
-- Dimensional Anchor stub (terminal lights ask whether a level is at rest) --
ANC = ANC or {isFrozen=function() return false end, throttleOff=function() return false end, bandwidthFactor=function() return 1 end}
function rendering_destroy(o) end
function rendering_is_valid(o) return false end
_mfBaseMaxItems = 10000
_mfDataStorageCapacity = 1000
_mfNAPQuatronDrainPerUpdate = 15
_mfNAPQuatronCapacity = 5000
_mfQuatronScalePower = 1.3
_mfNAPAreaSize = 50
UpSys = {addObj=function() end, removeObj=function() end}
EI = {}
function EI.energy(o) return o.energyCharge or 0 end
function EI.energyLevel(o) return o.energyLevel or 1 end
function EI.maxEnergy(o) return o.energyBuffer or 5000 end
function EI.missingEnergy(o) return EI.maxEnergy(o) - EI.energy(o) end
function EI.addEnergy(o, amount, level)
	local added = math.min(amount, EI.missingEnergy(o))
	if added <= 0 then return 0 end
	o.energyCharge = EI.energy(o) + added
	o.energyLevel = level or o.energyLevel
	return added
end
function EI.removeEnergy(o, amount)
	local removed = math.min(amount, EI.energy(o))
	o.energyCharge = EI.energy(o) - removed
	if o.energyCharge <= 0 then o.energyLevel = 1 end
	return removed
end
Util = {toRNumber=function(n) return tostring(n) end}
GUI = {}

-- valid() as in utils/functions.lua --
function valid(obj)
	if obj == nil or type(obj) ~= "table" then return false end
	if getmetatable(obj) == nil then return false end
	if obj.valid == nil then return false end
	return obj:valid()
end

local nextUnit = 100
local function surface(index, name)
	local s = {index=index, name=name, valid=true}
	surfaces[index] = s
	return s
end
local forcePrints = {}
local force = {print=function(msg) table.insert(forcePrints, msg) end}
local function entity(name, s, x, y, w, h, etype)
	nextUnit = nextUnit + 1
	w, h = w or 1, h or 1
	-- x, y = top left tile --
	local cx, cy = x + w / 2, y + h / 2
	return {name=name, type=etype or "simple-entity-with-owner", valid=true, unit_number=nextUnit, surface=s, force=force,
		position={x=cx, y=cy},
		bounding_box={left_top={x=cx - w/2 + 0.15, y=cy - h/2 + 0.15}, right_bottom={x=cx + w/2 - 0.15, y=cy + h/2 - 0.15}},
		graphics_variation=1}
end

---------------------------------------------------------------- load the mod files
require("utils/network-config")
require("scripts/network/item-store")
require("scripts/network/cable-network")
require("scripts/objects/internal-inventory")
require("scripts/objects/deep-storage")
require("scripts/objects/data-network")
require("scripts/objects/network-storage")
require("scripts/objects/network-access-point")
require("scripts/objects/terminal")
require("scripts/objects/interplanetary-uplink")
-- No real wires in the mock --
TRM.connectAll = function() end
for name, _ in pairs(_mfNetworkConfig.accessPoints) do prototypes.entity[name] = {} end

-- A Mobile Factory with its surfaces and Data Network --
local floor = surface(1, "mfSurfacePlayer")
local cc = surface(2, "ControlRoomPlayer")
local outside = surface(3, "nauvis")
local MF = {fS=floor, ccS=cc, gdS=nil, ent={valid=true, surface=outside}}
storage.MFTable = {Player=MF}
storage.networkAccessPointTable = {}
storage.networkStorageTable = {}
storage.entsTable = {}
function getMFBySurface(s)
	if s == floor or s == cc then return MF end
	return nil
end
function getMF() return MF end
-- Level helpers of utils/surface.lua (no planet floors in the mock) --
function mfLevelKeys() return {"edS", "fS", "ccS", "gdS"} end
function planetOfKey() return nil end
local dn = DN:new(MF)
dn.MF = MF
MF.dataNetwork = dn
local inv = INV:new("Internal Inventory")
inv.dataNetwork = dn
dn.invObj = inv

local function makeAP(name, s, x, y, size)
	local ent = entity(name, s, x, y, size, size, "constant-combinator")
	ent.last_user = {name="Player"}
	local ap = NAP:new(ent)
	ap.energyCharge = 1000 -- charged by a Quatron Laser
	storage.networkAccessPointTable[ent.unit_number] = ap
	storage.entsTable[ent.unit_number] = ap
	CN.onBuilt({entity=ent})
	return ap
end
local function makeCable(tier, color, s, x, y)
	local ent = entity(_mfNetworkConfig.cableName(tier, color), s, x, y)
	CN.onBuilt({entity=ent})
	return ent
end
local Device = {}
Device.__index = Device
function Device:valid() return self.ent.valid end
local function makeDevice(name, s, x, y, size)
	local ent = entity(name, s, x, y, size, size, "container")
	local obj = setmetatable({ent=ent, dataNetwork=dn, consumption=1}, Device)
	storage.entsTable[ent.unit_number] = obj
	CN.onBuilt({entity=ent})
	return obj
end
local function makeStorage(s, x, y)
	local ent = entity("MFNetworkStorage", s, x, y, 1, 1, "container")
	ent.last_user = {name="Player"}
	local ns = NS:new(ent)
	storage.networkStorageTable[ent.unit_number] = ns
	storage.entsTable[ent.unit_number] = ns
	CN.onBuilt({entity=ent})
	return ns
end
local function recompute()
	setTick(tick + 20)
	CN.tick()
end

---------------------------------------------------------------- tests
print("Item store / spoilage")
setTick(1000)
check(IS.spoilTicks("fish") == 1000, "spoil ticks read from prototype")
inv:addItem("fish", 10, nil, 0)
inv:addItem("fish", 10, nil, 0.5)
local entry = inv.items["fish"]["normal"]
check(entry.count == 20 and #entry.batches == 2, "fresh and half spoiled Items stay in two age groups")
local got, spoil = inv:getItem("fish", 5)
check(got == 5 and math.abs(spoil - 0.5) < 0.001, "the oldest Items are taken first")
got, spoil = inv:getItem("fish", 2, nil, true)
check(got == 2 and spoil < 0.001, "freshest first on request")
got, spoil = inv:getItem("fish", 7)
check(got == 7 and math.abs(spoil - 2.5 / 7) < 0.001, "amount over two groups carries the weighted spoil percent")
inv:addItem("fish", 4, nil, 0)
check(#entry.batches == 1 and entry.count == 10, "Items of the same age share a group")
inv:addItem("fish", 5, nil, 0.9)
inv:addItem("iron-plate", 50, "rare")
check(inv:hasItem("iron-plate") == 0 and inv:hasItem("iron-plate", "rare") == 50, "quality kept apart")
setTick(1800)
inv:updateSpoilage()
check(inv:hasItem("fish") == 10 and inv:hasItem("spoilage") == 5, "only the oldest group spoils, 1:1")
setTick(2100)
inv:updateSpoilage()
check(inv:hasItem("fish") == 0 and inv:hasItem("spoilage") == 15, "the rest spoils at its own time")
check(inv.usedCapacity == 65, "capacity still right after spoiling")
-- Steady flow, less taken than added: the stock never dies out --
do
	local flow, low, most = INV:new("flow"), math.huge, 0
	flow.maxCapacity, flow.usedCapacity = 1e9, 0
	for tick = 3000, 23000, 20 do
		setTick(tick)
		flow:updateSpoilage()
		flow:addItem("fish", 20)
		flow:getItem("fish", 15)
		if tick > 5000 then low = math.min(low, flow:hasItem("fish")) end
		if flow.items.fish then most = math.max(most, #flow.items.fish.normal.batches) end
	end
	check(low > 200, "steady flow: stock stays (lowest " .. low .. ")")
	check(most <= 21, "few age groups (" .. most .. ")")
end
-- Entry of an old save --
do
	local save = INV:new("save")
	save.maxCapacity, save.usedCapacity = 1000, 8
	save.items = {fish={normal={count=8, expiry=game.tick + 250}}}
	local taken, percent = save:getItem("fish", 3)
	check(taken == 3 and math.abs(percent - 0.75) < 0.001 and save:hasItem("fish") == 5, "old {count, expiry} entry is converted")
end
setTick(1800)
-- old flat inventory migrates --
local old = INV:new("old")
old.items = nil
old.inventory = {["iron-plate"] = 7}
old.dataNetwork = dn
check(old:hasItem("iron-plate") == 7 and old.inventory == nil, "old flat inventory migrated")

print("Data Network + Deep Storage")
local dsrEnt = {valid=true, unit_number=5000, last_user={name="Player"}, surface=cc}
local dsr = DSR:new(dsrEnt)
storage.deepStorageTable = {[5000]=dsr}
dsr.filter = "fish"
dsr:markIndexDirty()
check(dn:addItems("fish", 20, nil, 0) == 20 and dsr.inventoryCount == 20, "items go into the filtered Deep Storage")
check(dn:addItems("fish", 5, "rare", 0) == 5 and dsr.inventoryCount == 20 and inv:hasItem("fish", "rare") == 5, "other quality falls back to the Internal Inventory")
local removed = dn:getItem("fish", 25)
check(removed == 20, "getItem takes from Deep Storage")
check(dsr.inventoryItem == nil, "empty Deep Storage forgets its item")
-- Quality Cards: one more quality per card --
inv:getItem("fish", 5, "rare")
check(dsr:maxCards() == 1, "two qualities in the game = at most one card")
dsr.cards = 1
check(dn:addItems("fish", 10, nil, 0) == 10 and dn:addItems("fish", 4, "rare", 0) == 4, "with a card both qualities go in")
check(dsr:hasItem("fish") == 10 and dsr:hasItem("fish", "rare") == 4 and dsr.inventoryCount == 14, "counted per quality, total kept")
local list = dsr:contentList()
check(#list == 2 and list[1].quality == "normal", "content list: normal first")
dsr.cards = 0
check(dsr:canAccept("fish", 1, nil) == false and dsr:canAccept("fish", 1, "rare") == false, "card taken out with 2 qualities stored: nothing new")
check(dn:getItem("fish", 4, "rare") == 4 and dsr:canAccept("fish", 1, nil) == true, "below the limit again: accepts its remaining quality")
-- Item tags round trip --
local tagStore = {prototype={localised_description=""}}
function tagStore.set_tag(k, v) tagStore[k] = v end
dsr.cards = 1
dsr:addItem("fish", 3, "rare", 0)
dsr:contentToItemTags(tagStore)
local dsr2 = DSR:new({valid=true, unit_number=5001, last_user={name="Player"}, surface=cc})
dsr2:itemTagsToContent(tagStore.Infos)
check(dsr2:hasItem("fish") == 10 and dsr2:hasItem("fish", "rare") == 3 and dsr2.cards == 1, "contents and cards survive mining")
-- Old single quality format and old item tags --
local dsr3 = DSR:new({valid=true, unit_number=5002, last_user={name="Player"}, surface=cc})
dsr3.contents, dsr3.inventoryItem, dsr3.inventoryCount, dsr3.inventoryQuality = nil, "fish", 6, "rare"
check(dsr3:hasItem("fish", "rare") == 6 and dsr3.inventoryQuality == nil, "old Deep Storage format migrated")
dsr3:itemTagsToContent({inventoryItem="fish", inventoryCount=8, inventoryQuality=nil, filter="fish"})
check(dsr3:hasItem("fish") == 8, "old item tags read")
-- A quality that doesn't exist anymore becomes normal --
dsr3.contents["legendary"] = {count=2}
dsr3:validate()
check(dsr3:hasItem("fish") == 10 and dsr3.contents["legendary"] == nil, "removed quality merged into normal")
dn.DSRTable[5001], dn.DSRTable[5002] = nil, nil
dsr:getItem("fish", 10) dsr:getItem("fish", 3, "rare")
dsr.cards = 0
dn.DSRIndexDirty = true

print("Cable topology")
setTick(5000)
-- AP 1 (mini) at (0,0), copper cables to the east, device at the end --
local ap1 = makeAP("MFMiniAccessPoint", floor, 0, 0, 1)
for x = 1, 5 do makeCable("copper", "neutral", floor, x, 0) end
local dev1 = makeDevice("MatterInteractor", floor, 6, 0, 1)
recompute()
local st = CN.state(dev1)
check(st ~= nil and st.online == true, "device at the end of a copper line is online")
check(st and st.bandwidth == 10, "bandwidth = copper (10/s)")
check(st and st.ap == ap1.ent.unit_number, "served by the Mini AP")
-- Second device on the same thin cable path → only 1 channel per copper cable --
local dev2 = makeDevice("MatterInteractor", floor, 3, 1, 1)
recompute()
local s1, s2 = CN.state(dev1), CN.state(dev2)
check(s2.online == true and s1.online == false, "closer device takes the single channel")
check(s1.reason == "noChannel", "far device offline: no channel")
-- Priority: the far device gets high priority --
CN.data().priority[dev1.ent.unit_number] = CN.priority.high
CN.markDirty(floor.index)
recompute()
s1, s2 = CN.state(dev1), CN.state(dev2)
check(s1.online == true and s2.online == false, "high priority wins the channel")

print("Colors")
local redA = makeCable("copper", "red", floor, 0, 3)
local greenB = makeCable("copper", "green", floor, 1, 3)
local apC = makeAP("MFMiniAccessPoint", floor, 0, 4, 1)
local devC = makeDevice("MatterInteractor", floor, 2, 3, 1)
recompute()
check(CN.state(devC).online == false, "green cable doesn't connect to red cable")
local neutralFix = makeCable("copper", "neutral", floor, 1, 4)
recompute()
-- devC touches green(1,3)? No: devC at (2,3), neighbours (1,3)=green, (2,4) none; green connects to neutral (1,4) which touches apC (0,4)
check(CN.state(devC).online == true, "neutral cable bridges green to the AP")

print("Thick cables")
local apT = makeAP("MFMiniAccessPoint", floor, 20, 0, 1)
for x = 21, 23 do makeCable("copper-bundle", "neutral", floor, x, 0) end
local devT1 = makeDevice("MatterInteractor", floor, 24, 0, 1)
recompute()
check(CN.state(devT1).online == false and CN.state(devT1).reason == "noCable", "device can't connect to a bundle directly")
makeCable("copper", "neutral", floor, 23, 1)
local devT2 = makeDevice("MatterInteractor", floor, 23, 2, 1)
local devT3 = makeDevice("MatterInteractor", floor, 22, 1, 1)
makeCable("copper", "neutral", floor, 22, 2)
recompute()
check(CN.state(devT2).online == true, "device on a thin branch of a bundle is online")

print("Multi-channel Data Assembler")
storage.dataAssemblerTable = {}
local function makeDA(s, x, y, machines)
	local da = makeDevice("DataAssembler", s, x, y, 3)
	local slots = {}
	for i = 1, 6 do slots[i] = {assemblerEnt = i <= machines and {valid=true} or nil} end
	da.slots = slots
	storage.dataAssemblerTable[da.ent.unit_number] = da
	CN.markDirty(s.index)
	return da
end
local apM = makeAP("MFMiniAccessPoint", floor, 60, 0, 1)
for x = 61, 63 do makeCable("copper-bundle", "neutral", floor, x, 0) end
local daBig = makeDA(floor, 64, 0, 6)
recompute()
local stDA = CN.state(daBig)
check(stDA.online == true and stDA.channels == 3 and stDA.channelsWanted == 3, "6 machines want 3 channels and get them on a bundle")
check(stDA.bandwidth == 30, "bandwidth = 3 channels × 10/s")
local daSmall = makeDA(floor, 61, 1, 6)
recompute()
local stSmall = CN.state(daSmall)
check(stSmall.online == true and stSmall.channels + CN.state(daBig).channels <= 4, "two DAs share the 4 bundle channels")
check(stSmall.channels == 3 and CN.state(daBig).channels == 1, "closer DA first, far DA gets the remaining channel")
daSmall.slots[4].assemblerEnt, daSmall.slots[5].assemblerEnt, daSmall.slots[6].assemblerEnt = nil, nil, nil
CN.markDirty(floor.index)
recompute()
check(CN.state(daSmall).channels == 2 and CN.state(daBig).channels == 2, "removing machines frees channels")
local apK = makeAP("MFMiniAccessPoint", floor, 80, 0, 1)
makeCable("crystal-thin", "neutral", floor, 81, 0)
local devK = makeDevice("MatterInteractor", floor, 82, 0, 1)
recompute()
check(CN.state(devK).online == true and CN.state(devK).bandwidth == 120, "thin crystal cable connects devices at 120/s")

print("Backup Access Point")
local apA = makeAP("MFMiniAccessPoint", floor, 40, 0, 1)
for x = 41, 43 do makeCable("copper", "neutral", floor, x, 0) end
local apB = makeAP("MFMiniAccessPoint", floor, 44, 0, 1)
local devAB = makeDevice("MatterInteractor", floor, 42, 1, 1)
recompute()
local lowAP = math.min(apA.ent.unit_number, apB.ent.unit_number)
check(CN.state(devAB).ap == lowAP, "lowest unit_number AP is active")
check(CN.data().apState[apB.ent.unit_number].active == false, "second AP is standby")
apA.starved = true
CN.markDirty(floor.index)
recompute()
check(CN.state(devAB).ap == apB.ent.unit_number, "starved AP hands over to the backup")
apA.ent.valid = false
CN.onRemoved({entity={valid=true, unit_number=apA.ent.unit_number, name=apA.ent.name, position=apA.ent.position, surface=floor, force=force}, name=defines.events.on_entity_died})
check(#forcePrints > 0, "destroyed AP prints a warning")

print("Coupling / view / budget")
local port = makeAP("NetworkAccessPoint", cc, 0, 0, 4)
check(CN.isPort(port) == true, "AP in the Control Room is a port")
check(CN.isCoupled(ap1) == false, "floor AP not coupled yet")
check(port:canCouple(ap1) == true, "big port can take a Mini AP")
port:couple(ap1)
check(CN.isCoupled(ap1) == true, "coupled after couple()")
CN.updateAccessPoint(dev1)
check(dev1.networkAccessPoint == ap1, "device knows its AP")
inv:addItem("iron-plate", 500)
CN.view(dev1) -- first access creates the (empty) budget bucket
setTick(tick + 600)
local view = CN.view(dev1)
check(view ~= nil, "view of an online device")
check(view:itemBudget() == 20, "budget capped at 2 s of 10/s")
local taken = view:getItem("iron-plate", 100)
check(taken == 20, "getItem limited by the budget")
check(view:getItem("iron-plate", 100) == 0, "budget used up")
setTick(tick + 30)
view = CN.view(dev1)
check(view:itemBudget() == 5, "budget refills over time (0.5 s × 10/s)")
-- local storage first --
local ns = makeStorage(floor, 0, 1)
recompute()
-- ns at (0,1) touches AP1 (0,0)? Storage needs a thin cable: (1,1) none... check offline --
check(CN.state(ns).online == false, "storage next to an AP but without cable is offline")
makeCable("copper", "neutral", floor, 1, 1)
recompute()
-- (1,1) cable is neutral and connects to (1,0) cable --
check(CN.state(ns).online == true or CN.state(ns).reason == "noChannel", "storage connected via thin cable")
-- Outside AP + planet rule --
local apOut = makeAP("MFMiniAccessPoint", outside, 0, 0, 1)
port:couple(apOut)
check(CN.isCoupled(apOut) == true, "outside AP coupled while MF is on the same surface")
MF.ent.surface = floor
check(CN.isCoupled(apOut) == false, "outside AP loses the pool when the MF leaves")
-- Interplanetary Uplink --
do
	MF.internalQuatronObj = {ent={valid=true}, energyCharge=1000, energyLevel=1, energyBuffer=100000}
	local uplink = IPU:new({valid=true, unit_number=9001, name="MFInterplanetaryUplink", last_user={name="Player"}, surface=outside, position={x=0, y=0}, force=apOut.ent.force or {index=1, technologies={}, print=function() end}})
	uplink:updateState()
	check(uplink.state == "on" and CN.isCoupled(apOut) == true, "Interplanetary Uplink keeps the coupling")
	check(CN.uplinkBandwidth(apOut) == _mfNetworkConfig.interplanetary.bandwidth, "bandwidth limited to the uplink")
	setTick(tick + 600)
	check(uplink:budget() == 20, "uplink budget capped at 2 s of 10/s")
	uplink:spend(12)
	check(uplink:budget() == 8, "uplink budget is spent")
	uplink:update()
	check(MF.internalQuatronObj.energyCharge == 1000 - 12 * 5, "Internal Quatron Cube pays per item")
	MF.internalQuatronObj.energyCharge = 10
	uplink:update()
	check(uplink.state == "quatron" and CN.isCoupled(apOut) == false, "no Quatron, no connection")
	MF.internalQuatronObj.energyCharge = 1000
	uplink:update()
	MF.ent.surface = outside
	check(CN.isCoupled(apOut) == true and CN.remoteLink(apOut) == nil, "not used while the MF is on the planet")
	MF.ent.surface = floor
	uplink:remove()
	check(CN.isCoupled(apOut) == false, "uplink removed, coupling interrupted")
	MF.internalQuatronObj = nil
end
MF.ent.surface = outside
-- port slots: big port 4 slots, minis cost 1 each, already 2 used --
check(port:usedPortSlots() == 2, "two Mini APs use two slots")
local bigOut = makeAP("NetworkAccessPoint", outside, 10, 10, 4)
check(port:canCouple(bigOut) == false, "a big AP doesn't fit into the remaining slots")
ap1:decoupleUplink()
check(CN.isCoupled(ap1) == false and port:usedPortSlots() == 1, "decouple frees the slot")

print("Quatron")
check(ap1.energyBuffer == _mfNetworkConfig.accessPoints.MFMiniAccessPoint.quatronBuffer, "Mini AP has its own Quatron buffer")
-- port charges the coupled AP with its own Quatron and level --
port:couple(ap1)
port.energyCharge, port.energyLevel = 3000, 5
ap1.energyCharge, ap1.energyLevel = 0, 1
port:chargeLinks()
check(EI.energy(ap1) > 0 and ap1.energyLevel == 5, "port recharges the coupled AP with its level")
check(EI.energy(port) < 3000, "port pays the recharge")
-- level bonus --
ap1.energyLevel = 11
check(math.abs(CN.apFactor(ap1) - (1 + 10 * _mfNetworkConfig.quatronLevelBandwidthBonus)) < 1e-9, "level 11 raises the bandwidth")
-- cost: base + channels, divided by level ^ scale power --
ap1.objTable = {}
ap1:updateTotalConsumption()
local used = ap1:networkInfos().used or 0
local expected = (_mfNetworkConfig.accessPoints.MFMiniAccessPoint.quatronBase + _mfNetworkConfig.quatronPerChannel * used) / (11 ^ _mfNetworkConfig.quatronCostPower)
check(math.abs(ap1.totalConsumption - expected) < 1e-9, "Quatron cost gets cheaper with the level (level ^ 0.7)")
-- starvation --
port.energyCharge = 0
port:updateStarved()
check(port.starved == true, "port without Quatron is starved")
check(CN.apFactor(port) == _mfNetworkConfig.starvedFactor, "starved factor applied")
check(CN.isPowered(port) == true, "starved AP still works (reduced bandwidth) in cable mode")

print("Pocket costs")
local function approx(a, b) return math.abs(a - b) < 1e-9 end
local pc = _mfNetworkConfig.pocket
local mi = devK -- a Matter Interactor
mi.pocketTransfer = 0
CN.addTransfer(mi, 40)
CN.addTransfer(mi, -10)
check(mi.pocketTransfer == 30, "transfers are counted, returned items are refunded")
check(approx(CN.pocketCost(mi), pc.devices.MatterInteractor.upkeep + 30 * pc.transferPerItem), "MI pays upkeep + Quatron per item")
check(mi.pocketTransfer == 0, "transfer counter is reset after billing")
local sorterDef = pc.devices.MFAutoSorter
local sorter = {ent={valid=true, name="MFAutoSorter", force=mi.ent.force}, pocketTransfer=20}
check(approx(CN.pocketCost(sorter), sorterDef.upkeep + 20 * (pc.transferPerItem + sorterDef.sortPerItem)), "Auto Sorter pays transfer + sorting per item")
settings.global = {["MF-pocket-upkeep-multiplier"]={value=0}, ["MF-pocket-transfer-multiplier"]={value=2}}
mi.pocketTransfer = 10
check(approx(CN.pocketCost(mi), 10 * pc.transferPerItem * 2), "map settings: 0 = free upkeep, 2 = double transfer cost")
settings.global = {}
force.index, force.valid = 1, true
force.technologies = {["MFPocketStabilization-1"]={researched=true}, ["MFPocketStabilization-2"]={researched=true}}
setTick(tick + 1000)
check(approx(CN.pocketCostFactor(force), 0.7), "Pocket Stabilization 2 = -30%")
mi.pocketTransfer = 0
check(approx(CN.pocketCost(mi), pc.devices.MatterInteractor.upkeep * 0.7), "research lowers the pocket cost")
force.technologies["MFPocketThroughput-1"] = {researched=true}
setTick(tick + 1000)
ap1.energyCharge, ap1.energyLevel, ap1.starved = 1000, 1, false
check(approx(CN.apFactor(ap1), 1.25), "Pocket Throughput 1 = +25% bandwidth")
ap1.energyLevel = 20
check(approx(CN.apFactor(ap1), 1.95 * 1.25), "level 20 × Throughput 1")
force.technologies["MFPocketThroughput-2"] = {researched=true}
force.technologies["MFPocketThroughput-3"] = {researched=true}
setTick(tick + 1000)
check(CN.apFactor(ap1) == _mfNetworkConfig.maxBandwidthFactor, "level 20 × Throughput 3 is capped at maxBandwidthFactor")
ap1.energyLevel = 1
ap1.objTable = {[mi.ent.unit_number]=mi}
mi.pocketTransfer = 20
ap1:updateTotalConsumption()
local apBase = _mfNetworkConfig.accessPoints.MFMiniAccessPoint.quatronBase + _mfNetworkConfig.quatronPerChannel * (ap1:networkInfos().used or 0)
check(approx(ap1.totalConsumption, apBase + (pc.devices.MatterInteractor.upkeep + 20 * pc.transferPerItem) * 0.7), "AP bills the pocket cost instead of the fixed consumption")
force.technologies = nil

print("Underground cables")
-- AP at (100,0), cable (101,0), underground entrance (102,0) open to the west, exit (106,0) open to --
-- the east, cable (107,0), device (108,0). A red cable crosses at (104,-1)..(104,1) above the gap --
local function makeUG(tier, color, s, x, y, direction)
	local ent = entity(_mfNetworkConfig.undergroundName(tier, color), s, x, y)
	ent.direction = direction
	CN.onBuilt({entity=ent})
	return ent
end
local apU = makeAP("MFMiniAccessPoint", floor, 100, 0, 1)
makeCable("copper", "neutral", floor, 101, 0)
local ugIn = makeUG("copper", "neutral", floor, 102, 0, defines.direction.west)
local ugOut = makeUG("copper", "neutral", floor, 106, 0, defines.direction.east)
makeCable("copper", "neutral", floor, 107, 0)
local devU = makeDevice("MatterInteractor", floor, 108, 0, 1)
for y = -1, 1 do makeCable("copper", "red", floor, 104, y) end
recompute()
check(CN.data().cables[ugIn.unit_number].partner == ugOut.unit_number, "underground entrance and exit are paired")
check(CN.state(devU).online == true and CN.state(devU).ap == apU.ent.unit_number, "device behind the underground is online")
check(CN.data().cables[CN.data().cells[floor.index][104][0]].dist == nil, "the crossing red cable is not part of the network")
-- The back side of an underground doesn't connect to a cable lying there --
local backCable = makeCable("copper", "neutral", floor, 103, 0)
recompute()
check(CN.data().cables[backCable.unit_number].dist == nil, "a cable behind the entrance is not connected")
-- Out of range: exit moved to 109 (7 tiles, copper = 6) --
CN.onRemoved({entity=ugOut, name=defines.events.on_player_mined_entity})
local ugFar = makeUG("copper", "neutral", floor, 109, 0, defines.direction.east)
recompute()
check(CN.data().cables[ugIn.unit_number].partner == nil, "no pair beyond the tier range")
-- Rotating the exit so it faces the wrong way breaks the pair --
CN.onRemoved({entity=ugFar, name=defines.events.on_player_mined_entity})
local ugRot = makeUG("copper", "neutral", floor, 106, 0, defines.direction.east)
recompute()
check(CN.data().cables[ugIn.unit_number].partner == ugRot.unit_number, "paired again")
ugRot.direction = defines.direction.west
CN.onRotated({entity=ugRot})
recompute()
check(CN.data().cables[ugIn.unit_number].partner == nil and CN.state(devU).online == false, "rotated the wrong way: pair and device gone")
-- Colors: a red underground doesn't pair with a green one --
local ugR = makeUG("copper", "red", floor, 120, 0, defines.direction.west)
local ugG = makeUG("copper", "green", floor, 123, 0, defines.direction.east)
recompute()
check(CN.data().cables[ugR.unit_number].partner == nil, "red and green undergrounds don't pair")

print("Terminal, backbone and hubs")
-- Terminal (4x2) at (200,0); a device directly on a cable at the terminal; backbone (200,2)..(200,4) --
-- to a Mini Hub at (200,5); the hub serves a device over a copper cable --
storage.terminalTable = {}
local tEnt = entity("MFTerminal", floor, 200, 0, 4, 2, "electric-pole")
local term = TRM:new(tEnt)
storage.terminalTable[tEnt.unit_number] = term
term.energyCharge = 1000
term.energyLevel = 4
makeCable("copper", "neutral", floor, 204, 1)
local devT = makeDevice("MatterInteractor", floor, 205, 1, 1)
local bb1 = makeCable("backbone", "neutral", floor, 200, 2)
makeCable("backbone", "neutral", floor, 200, 3)
local bb2 = makeCable("backbone", "neutral", floor, 200, 4)
local hub = makeAP("MFMiniHub", floor, 200, 5, 1)
makeCable("copper", "neutral", floor, 201, 5)
local devH = makeDevice("MatterInteractor", floor, 202, 5, 1)
-- A device next to the backbone only --
local devB = makeDevice("MatterInteractor", floor, 201, 3, 1)
recompute()
check(CN.state(devT).online == true and CN.state(devT).ap == tEnt.unit_number, "device directly at the terminal is online")
check(CN.isCoupled(term) == true and CN.isPort(term) == false, "terminal reaches the pool and is no port")
check(CN.data().hubLink[hub.ent.unit_number] == tEnt.unit_number, "hub reaches the terminal over the backbone")
check(CN.isCoupled(hub) == true and CN.isPort(hub) == false, "hub has pool access without a coupling")
check(CN.state(devH).online == true and CN.state(devH).ap == hub.ent.unit_number, "device behind the hub is online at the hub")
check(CN.state(devB).online == false, "a device can't be spliced onto the backbone")
check(CN.data().cables[bb1.unit_number].dist == nil, "the backbone is no root of the terminal's channels")
check(NAP.canCouple ~= nil and (term:canCouple(hub) == false), "hubs can't be coupled to a port")
-- Quatron: the terminal recharges the hub with its level --
hub.energyCharge = 0
term:chargeHubs()
check(EI.energy(hub) > 0 and hub.portLevel == 4, "terminal recharges the hub with its Quatron level")
-- A second hub only connected over normal cables is no chain: standby, no pool access --
makeCable("copper", "neutral", floor, 202, 6)
local hub2 = makeAP("MFMiniHub", floor, 203, 6, 1)
recompute()
check(CN.isCoupled(hub2) == false, "hub behind a hub (no backbone) has no pool access")
-- Backbone cut: the hub loses its pool access --
CN.onRemoved({entity=bb2, name=defines.events.on_player_mined_entity})
recompute()
check(CN.data().hubLink[hub.ent.unit_number] == nil and CN.isCoupled(hub) == false, "backbone cut: hub has no pool access")
check(CN.state(devT).online == true, "the terminal's own device stays online")

print("Cable graphics")
local d = CN.data()
local midCable = d.cells[floor.index][3][0]
check(d.cables[midCable].ent.graphics_variation == 1 + 2 + 8 + 4, "straight line with a branch down: E+W+S")

print("")
print(failures == 0 and "ALL TESTS PASSED" or (failures .. " TEST(S) FAILED"))
os.exit(failures == 0 and 0 or 1)
