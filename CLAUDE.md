# CLAUDE.md

Guidance for Claude Code (claude.ai/code) in this repository: **MODEST - Mobile Factory**, a mod for Factorio 2.1 and a continuation of Mobile Factory by Mugiwaxar. All paths are relative to the root of the mod.

## Developing & Testing

There is no build step. Link or copy this folder into the mod directory of Factorio as `MODEST_Factory` (or `MODEST_Factory_<version>`).

**To test a change:**
1. Edit the file.
2. `control.lua`, `scripts/` and `utils/` (when only used by the control stage): load the save again. `data*.lua`, `settings.lua`, `prototypes/`, `locale/`, `migrations/` and `utils/network-config.lua`: restart the game.
3. Check `factorio-current.log` for errors and `log()`/`print()` output.

- Syntax check: `lua -e "assert(loadfile('scripts/...'))"`
- Offline test of the cable network, Data Network and storages: `lua Tests/test_network.lua`

Player-facing changes go into `changelog.txt` (strict format of Factorio). Files that players don't need (documentation, tests, `.github/`) are kept out of the zip with `export-ignore` in `.gitattributes`. `README.md` has a section "Use of AI", keep it true when graphics or texts are added.

---

## Mod Structure

| Path | Content |
|------|---------|
| `data.lua`, `data-final-fixes.lua`, `prototypes/` | data stage |
| `settings.lua` | startup and map settings (`MF-*`) |
| `control.lua` | event registration, init and migration of old saves |
| `scripts/objects/` | one file per building class, plus `*-gui.lua` for the windows |
| `scripts/network/` | cable network and item storage |
| `scripts/GUI/`, `scripts/GUI-API.lua` | windows and GUI library |
| `utils/` | constants, shared functions, placing and removing, surfaces |
| `Tests/` | offline test |
| `documentation/` | English documentation for players; `buildings.md`, `08-settings.md` and `images/` are generated, never edit them by hand. Update the other pages when something changes for players |
| `.github/` | issue templates (bug report, idea) |

**Name:** the internal name is `MODEST_Factory` (paths `__MODEST_Factory__/...`). Factorio stores `storage` under this name, so changing it makes existing saves lose all data of the mod. The original `Mobile_Factory` is incompatible because both define the same prototypes.

The mod must also work without Space Age and the quality mod, and with the other mods in `info.json` missing.

---

## Architecture

### Object System

Every scripted entity follows a class pattern defined in `scripts/objects/`:

```lua
OBJ = { ent=nil, updateTick=N, lastUpdate=0, ... }
function OBJ:new(entity) ... end      -- constructor, calls UpSys.addObj(t)
function OBJ:rebuild(object) ... end  -- on_load reconstructor (restores metatables)
function OBJ:remove() ... end         -- destructor
function OBJ:valid() ... end          -- returns true if entity still exists
function OBJ:update() ... end         -- called every updateTick ticks by UpSys
```

Objects are stored in `storage.<tableName>` (e.g. `storage.dataAssemblerTable`). The registry of all object types lives in `utils/functions.lua:createTableList()`.

**Object tag → class → file index** (all files under `scripts/objects/`). When a bug report names a tag (e.g. "DA", "DTK") or the in-game entity, jump straight to the file below instead of searching — grep is only needed for call sites, not for locating the class itself.

| Tag | Class | Entity | File |
|-----|-------|--------|------|
| MF | `MF` | Mobile Factory itself | `mobile-factory.lua` |
| MFP | `MFPlayer` | per-player GUI/state | `MFPlayer.lua` |
| DN | `DN` | Data Network (not a placed entity, one per MF) | `data-network.lua` |
| INV | `INV` | Internal Inventory (DN's generic item fallback storage) | `internal-inventory.lua` |
| NC | `NC` | Network Controller | `network-controller.lua` |
| DA | `DataAssembler` | Data Assembler (slots: crafting machines and labs; always use `DA.getRecipe`/`DA.inputInv`/`DA.outputInv`/`DA.moduleInv`, labs have no recipe and their module inventory index equals `crafter_output`; slot order = processing priority, reorder only via `DA:moveSlot`) | `data-assembler.lua` |
| NE | `NetworkExplorer` | Network Explorer | `network-explorer.lua` |
| DS | `DataStorage` | Data Storage (capacity booster for INV, no own content; Capacity Cards `ds.cards`, paid in `DS:updateCards`, room = `DS:capacity()`, map settings `MF-capacity-*`) | `data-storage.lua` |
| DSR | `DeepStorage` | Deep Storage (filtered item tank) | `deep-storage.lua` |
| DTK | `DeepTank` | Deep Tank (filtered fluid tank) | `deep-tank.lua` |
| NAP | `NetworkAccessPoint` | Network Access Point (big, 4x4), Mini Access Point (`MFMiniAccessPoint`, 1x1, `isMini`) **and** Hubs (`MFMiniHub` 1x1, `MFHub` 2x2, `isHub`) | `network-access-point.lua` |
| TRM | `TRM` (inherits `NAP`) | Mobile Factory Terminal (`MFTerminal`, one per MF level, electric pole wired across all levels; window switches between network view and Network Explorer inventory, `TRM:explorerView`) | `terminal.lua` |
| NS | `NS` | Network Storage (`MFNetworkStorage`, small local storage of a cable network) | `network-storage.lua` |
| MI | `MatterInteractor` | Matter Interactor | `matter-interactor.lua` |
| FI | `FluidInteractor` | Fluid Interactor | `fluid-interactor.lua` |
| SRT | `SRT` | Auto Sorter (`MFAutoSorter`, chest that sorts into DSR/INV; `mode` = `auto`/`deep`/`internal`, `blocked` = what stays and why; also the Return Bridge `MFReturnBridge` = the same in a storage chest; numbers `_mfNetworkConfig.sorter`) | `auto-sorter.lua` |
| SBR | `SBR` | Supply Bridge (`MFSupplyBridge`, provider chest kept full from the network, `wishes[row]`) | `supply-bridge.lua` |
| JC | `JumpCharger` | Jump Charger | `jump-charger.lua` |
| JD | `JD` | Jump Drive | `jump-drive.lua` |
| RC | `ResourceCatcher` | Resource Catcher | `resource-catcher.lua` |
| ACT | `ACT` | Large/Huge Resource Catcher (`MFResourceCatcher5`/`9`, pull in an ore area field by field while enemies attack; numbers `_mfNetworkConfig.catcher`, map settings `MF-catcher-*`; filled items use the tags of RC) | `area-catcher.lua` |
| XTR | `XTR` | Extractor (`MFExtractor`, magazine `self.capsules`, the working one is `self.capsule`. Ore: one hidden, scaled mining machine in `self.slots[1]`; fluids/infinite: one real machine per capsule, slots 2-9 with `station=true` are copies of slot 1. After changing capsules, machines or counts call `XTR:sync`. Borrows methods of `DA`, but lives in `storage.extractorTable`) | `extractor.lua`, `extractor-gui.lua` |
| CPD | `CPD` | Capsule Depot (`MFCapsuleDepot`, normal chest for filled catchers, Extractors take from it with `CPD.take`; numbers `_mfNetworkConfig.depot`) | `capsule-depot.lua` |
| RCL | `RCL` | Resources Collector (no metatable, call `RCL.func(obj)`; 4 module slots in `obj.modules`, summed up with research and own quality by `RCL.effects(obj)`, set `obj.effects = nil` after changing modules) | `resources-collector.lua`, `collector-modules.lua` |
| EC | `EnergyCubeMK1/2/3` | Energy Cubes | `energy-cube.lua` |
| EL | `EnergyLaser1/2/3` | Energy Lasers | `energy-laser.lua` |
| ED | `EnergyDispenser` | Energy Dispenser | `energy-dispenser.lua` |
| QC | `QuatronCubeMK1/2/3` | Quatron Cubes | `quatron-cube.lua` |
| QL | `QuatronLaser1/2/3` | Quatron Lasers | `quatron-laser.lua` |
| QR | `QuatronReactor` | Quatron Reactor | `quatron-reactor.lua` |
| TEC | `TesseractEnergyCube` | Tesseract Energy Cube | `tesseract-energy-cube.lua` |
| TQC | `TesseractQuatronCube` | Tesseract Quatron Cube | `tesseract-quatron-cube.lua` |
| — | (internal, no tag) | Internal Energy/Quatron cubes | `internal-energy.lua`, `internal-quatron.lua` |
| ANC | `ANC` | Dimensional Anchor (`MFDimensionalAnchor`, one per MF in the Control Room, level upkeep + rest state) | `dimensional-anchor.lua` |
| RDR | `RDR` | Dimensional Radar (`MFDimensionalRadar`, one per MF, Control Room only via `onlyInCC`; numbers `utils/radar-config.lua`; settings and found resources on `MF.radarOptions`/`MF.radarSurvey`) | `dimensional-radar.lua` |
| IPU | `IPU` | Interplanetary Uplink (`MFInterplanetaryUplink`, outside, one per planet and MF, `MF.uplinks[surface.index]`): keeps outside APs coupled while the MF is on another planet. `CN.remoteLink(ap)` = uplink in use or nil; transfers that bypass `CN.view` must respect its `budget()`/`spend()` | `interplanetary-uplink.lua` |
| GD | (module `GD`, no OBJ class) | Gun Deck turrets. Default: invisible twins `MFGD-<turret>` on the Mobile Factory do the shooting (`gun-deck-twins.lua`, prototypes `prototypes/entity/gun-deck-twins.lua`, new turret mods must be added to the hidden dependencies in `info.json`); fallback and option "classic": script combat. Range circles per turret type: `gun-deck-range.lua` (options per player `varTable.gunDeckRange`). `GD.checkSync` re-scans the deck because other mods swap turrets without events | `gun-deck.lua`, `gun-deck-twins.lua`, `gun-deck-range.lua` |

**Construction Lasers** (`scripts/objects/construction-laser.lua`, extends `MF`): Build Laser (`buildLaserActivated`: ghosts, upgrades, item requests) and Deconstruction Laser (`deconstructLaserActivated`), research `TechConstructionLaser`, everything paid from/sent to `MF.dataNetwork`. `LuaEntity.mine` has no event buffer, so content of MF objects is saved via `contentToItemTags` there.

**Process Line** (`MFProcessLine`, `scripts/objects/process-line.lua`, extends `DA`, flag `isLine`, same table/tag as the Data Assembler): slots are stages of `slot.count` identical machines, but only ONE hidden machine runs, scaled with `LuaEntity.local_effect` (`DA:applyScale`, call it after changing count, modules or recipe). Products go through `self.buffer` (`BufferView`, same API as `CN.view`). Destination per product for DA and line: `DA.productMode(slot, name)` = `auto`/`internal`/`network`/`overflow`/`void`, Max per product: `DA.productLimit(slot, name, recipe)`; never read `slot.outputMode`/`slot.limit` directly (old saves). Use `DA:setSlotRecipe`, `DA:takeOutMachines`, `DA:storeItems` instead of raw `set_recipe`/`destroy`, they return the content. Numbers: `_mfNetworkConfig.line`.

**Window of Data Assembler and Process Line** (`scripts/objects/assembler-gui.lua`, extends `DA`): summary line, foldable cards (`slot.guiOpen`), status blocks from `DA:networkStatus/quatronStatus/energyStatus`. `DA:getSlotStatus` returns text, level, kind. Refreshes only write into saved labels; a card is rebuilt only when `DA:cardKey` changes (no jumping, text fields keep the focus).

**Shared status blocks** (`scripts/GUI/status-blocks.lua`, `SB`): summary line and blocks used by the window above and by `scripts/objects/access-point-gui.lua` (extends `NAP`: Access Points, ports, hubs, terminal) and `scripts/objects/interactor-gui.lua` (extends `MI` and `FI`) and `scripts/objects/anchor-gui.lua` (extends `ANC`; `ANC.priority` starts with the first level to rest, the window shows it backwards) and `scripts/objects/storage-gui.lua` (extends `DSR`, `DTK` and `DS`; in/out per second from `obj.flowIn`/`flowOut`, `SB.updateFlow`). `SB.readDevice(info, obj)` / `SB.deviceQuatron(obj)` work for every device on the cable network. New rows need the locale keys `DARow<row>` and `DARow<row>TT`.

**Matter Link** (`scripts/matter-link.lua`, module `ML`, prototypes `prototypes/network/matter-link.lua`): armor equipment that works on the logistic requests and trash slots of the player once per second, paid by `MFQuatronBattery` cells in the same grid (energy in J, `_mfNetworkConfig.link.joule` per unit). State per player: `MFPlayer.link`.

**Network inventory list** (`scripts/objects/explorer-list.lua`, extends `NE`, also shown by the terminal through `TRM:explorerView`): grouped by item group or by storage (`MFPlayer.explorerMode`, `MFPlayer.explorerFold`). Buttons are rebuilt only when the kinds of items change, otherwise only the numbers. Search uses `GUITable.vars.translated` (key = JSON of the localised string).

**Stop / fill** (Data Assembler and Process Line): the player stops a slot (`slot.paused`) or the building (`self.paused`); code that puts material into a machine must ask `DA:takesInput(slot)`. `DA:fillClicked` fetches the intermediates of a Process Line from the network into its buffer (`self.filling`, `DA:fillFromStorage`).

**Machine swap** (`scripts/objects/machine-swap.lua`, extends `DA`): `DA:swapMachines(slot, item, quality, source, receiver)` exchanges a whole stage or returns the reason why not; `DA:nextMachine(slot)` is the target of the upgrade buttons. Own buildings copied from vanilla machines must clear `next_upgrade`, other mods set it on the original.

**Slot plan** (`scripts/objects/slot-plan.lua`, extends `DA`, for Data Assembler and Process Line): a blueprint only sets `slot.plan` (`DA:slotsFromBlueprint`), `DA:fillPlan` installs machines and modules from the player at placement and once per second from the network. Blueprint tags with gaps come back with text keys, always read them through `numberKeys`. Code that takes a machine or module out on request of the player must clear `slot.plan`, else it is refilled.

**Quality of the slots** (`scripts/objects/slot-quality.lua`, extends `DA`): quality is a mod of its own, everything must also work with only "normal" and when a quality disappears (`DA:validateQuality`, `DA:validateLine`). Recipe quality lives in the machine (`DA.slotQuality(slot)`), furnaces take up to `slot.resourceQuality`, `slot.goodFrom[product]` (nil = better than the recipe, `"never"`) decides what is "good" and never destroyed or stuck. For items use `DA.itemMode(slot, name, quality)` instead of `DA.productMode`. Settings are only shown if `DA:usesQuality()`. Buffer of the Process Line: `buffer.items[bufferKey]` with `name|quality` for everything but normal. `LuaInventory.get_item_count("name")` counts only normal items, always pass the quality.

**Items that spoil** (`scripts/objects/slot-freshness.lua`, extends `DA`, and "Age groups" in `item-store.lua`): every storage entry is `{count, batches={{count, expiry}, ...}}`, oldest first (`batches` only for Items that spoil, old `{count, expiry}` is converted on access). Never write an entry directly, use `IS.entryAdd/entryTake/entrySpoiled/entryList/entryInfo`. `getItem(name, count, quality, fresh)`: oldest first, `fresh = true` freshest first. Machines take through `DA:available(slot, net, name, quality)` (stock minus the breeding reserve `DN:reserve(name)`) and keep small stocks (`DA.freshCrafts`, `DA.fuelTarget`). Stasis Card of a Deep Storage: `DSR:updateStasis`, `self.stasis`, map settings `MF-stasis-factor` (1 = off) and `MF-stasis-quatron`, paid by the Internal Quatron Cube.

### Cable Network (`scripts/network/`)

The Data Network is reached through **network cables** instead of the radius of the Network Access Point (NAP). The startup setting `MF-network-legacy-wireless` (`_mfLegacyWireless`, `CN.legacy()`) switches back to the old wireless behaviour.

- `utils/network-config.lua` – all tunable numbers (`_mfNetworkConfig`), shared by data and control stage.
- `scripts/network/cable-network.lua` – `CN`: cables/nodes registered by tile in `storage.mfNet`, surfaces flagged dirty on build/remove and recomputed in `CN.tick()` (BFS, channel allocation, backup AP). Devices call `CN.updateAccessPoint(obj)` instead of `getCloserNAP`, `CN.isPowered(ap)` instead of `EI.energy(ap) > 0`, and transfer through `CN.view(obj)` (same API as DN, bandwidth-limited; returns the plain DN in legacy mode).
- `scripts/network/item-store.lua` – `IS`: quality-aware keys and the spoil model with age groups used by INV, DSR, NS and the Process Line buffer. DN/INV/DSR item functions take optional trailing `quality, spoilPercent` arguments; `getItem` returns `removed, spoilPercent`.
- APs inside the Control Room are **ports** (`CN.isPort`) that couple APs of other surfaces to the pool (`ap.uplinkPort`, `port.links`).
- **Terminal / backbone / hubs**: every MF level has one `MFTerminal` (`MF.terminals[key]`, key = `fS`/`ccS`/`gdS`/`edS`). All terminals are wired together (copper + circuit, invisible script wires) → one electric and one circuit network for the whole MF; deployed Dimensional Poles are wired to the hub terminal. Backbone cables (`MFCable-backbone-neutral`) connect only terminals and hubs; a hub reaches the pool via `d.hubLink[hub] = terminal` instead of a port coupling. Data Assemblers wire their hidden sub-surface pole to the pole that supplies them (fallback: terminal of the level), see `DA:updatePowerLink`.
- Offline test with a mock Factorio API: `lua Tests/test_network.lua` (from the root of the mod).

### Graphics

Sprites in `graphics/network/` and the files `prototypes/entity/dimensional-anchor-layout.lua` and `prototypes/entity/terminal-layout.lua` are generated by scripts that are not part of this repository (comments name them `Debug/graphics/...`): never edit them by hand. Dimensional Anchor, terminal and Extractor consist of an entity picture plus an animation drawn by the script (`ANC:updateCrystal`, `TRM:updateLights`, `XTR:updateLight`).

### Update System (`scripts/update-system.lua`)

`UpSys` is a custom tick-scheduler. When `UpSys.addObj(t)` is called, the object is scheduled to have its `update()` method called every `obj.updateTick` ticks. Updates are spread across ticks to prevent lag spikes (load-balanced into `storage.upsysTickTable`). The system re-scans all registered objects every ~1000 ticks to remove stale entries.

`storage.entsTable` maps `entity.unit_number → object` for fast O(1) entity lookup.

### Energy: Quatron vs. Electricity

**Quatron** is the mod's custom energy type — unrelated to Factorio's electric network. It is stored directly on objects via `energyCharge` and `energyLevel` fields (purity). All Quatron operations go through `EI` (`scripts/Energy-Interface.lua`): `EI.energy(obj)`, `EI.removeEnergy(obj, amount)`, `EI.mixQuatron(obj, amount, level)`, etc.

Regular Factorio electricity is handled natively. The two systems never mix directly.

### Data Network

Each Mobile Factory has one `DataNetwork` (DN) — a virtual item/fluid inventory backed by `DataStorage` entities. Entities connect to the network via `NetworkAccessPoint` (NAP) entities. The NAP has a radius (`_mfNAPAreaSize = 50`) and all connected objects pull Quatron from it.

Key calls: `self.dataNetwork:hasItem(name)`, `:getItem(name, amount)`, `:addItems(name, amount)`, `:hasFluid`, `:getFluid`, `:addFluid`.

### Surfaces (Rooms within Rooms)

Each player's Mobile Factory creates these named surfaces (`MF.fS`, `MF.ccS`, `MF.gdS` after the Gun Deck research, `MF.edS`):

| Surface | Name pattern | Purpose |
|---------|-------------|---------|
| Factory floor | `mfSurface<playerName>` | Main interior where the player builds |
| Control Room | `ControlRoom<playerName>` | Control center area |
| Gun Deck | `GunDeck<playerName>` | Turret placement dimension |
| Energy Deck | `EnergyDeck<playerName>` | Free building area for power (Internal Energy Cube stands here) |
| Planet floors | `mfSurface<playerName>@<planet>` | Extra factory floors folded out of a planet (research `MFPocketFold-<planet>`, terminal GUI), keep that planet's surface properties and are extended with `DimensionalTile-<planet>` only (`tilesWasPlaced`); `MF.planetFloors[planet]`, field `MF["pf_<planet>"]`. Iterate all levels with `mfLevelKeys(MF)` (`utils/surface.lua`), never a fixed list. Factorio checks recipe `surface_conditions` only in its own GUI picker – script-set recipes run anywhere, so the DA copies its surface's properties to its sub-surface and pauses slots itself (`DA:checkSlotConditions`) |

Helper: `getMFBySurface(surface)` returns the MF object from any of its surfaces.

Levels can be **at rest** (Dimensional Anchor, `ANC.isFrozen(surface)`): entities disabled by script, MF objects skipped in `UpSys.update`, entering blocked. New per-level logic must respect that.

New chunks on these surfaces come out as grass (VoidTile has no autoplace) and are filled with VoidTile in `Event.chunkGenerated` (`scripts/events.lua`) — a new MF surface must be added to its name filter there; `repairVoidTiles(surface)` (`utils/surface.lua`) fixes existing grass.

Players switch levels in the terminal GUI (`TRM:getTooltipInfos` → `teleportPlayerToLevel`); the only portal left is factory floor center → outside world.

### GUI System

All GUI is built with `GAPI` from `scripts/GUI-API.lua`. The tooltip GUI (opened by clicking an entity) is the primary interaction surface and lives in `scripts/GUI/`. GUI state is stored per-player in `storage.playersTable[name].GUI[guiName]`.

The GUI update cycle runs on `_eventTick55` (every 55 ticks). Progress bars update on `_eventTick7`.

### Event Flow

`control.lua` registers all Factorio events and routes them through `mfCall()`, which wraps handlers in `pcall` for error isolation. All event handlers live in `scripts/events.lua` and `scripts/GUI/gui.lua`.

---

## Key Global State

| Variable | Contents |
|----------|----------|
| `storage.MFTable[playerName]` | All MF instances |
| `storage.playersTable[playerName]` | MFPlayer GUI/state objects |
| `storage.entsTable[unit_number]` | Fast entity → object lookup |
| `storage.objTable[objName]` | Object type registry |
| `storage.dataAssemblerTable[unit_number]` | All DA instances |
| `storage.networkAccessPointTable[unit_number]` | All NAP instances |

Helper shortcuts: `getMF(player)`, `getMFPlayer(player)`, `getCurrentMF(player)`, `getPlayer(index)`.

---

## Constants

All tunable values are defined in `utils/settings.lua` as globals (e.g. `_mfNAPAreaSize`, `_mfNAPQuatronCapacity`, `_mfQuatronScalePower`). Tick intervals for the event loop are also defined there as `_eventTickN` constants.

---

## F2 Migration Notes

The mod targets Factorio 2.1 (2.1 refuses mods with `factorio_version` 2.0). API documentation: https://lua-api.factorio.com/latest/. Fluid storages are accessed through `FB.*` (`utils/fluid-box.lua`). Key differences from Factorio 1.x:
- `rendering.draw_sprite()` returns a `LuaRenderObject` — use `obj:destroy()` and `obj.valid`, not the old id-based API. Use the wrappers `rendering_destroy(obj)` and `rendering_is_valid(obj)` from `utils/functions.lua`.
- Circuit network filter API changed: use `behavior.get_section(1).filters = {}` instead of `behavior.parameters = nil`.
- `LuaLogisticSection` replaces old logistic filter access.
- Dropdown/listbox GUI elements require dense arrays (no sparse index gaps).
