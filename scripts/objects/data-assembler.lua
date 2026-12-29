-- DATA ASSEMBLER OBJECT --
-- Each DA manages N hidden assembling-machine entities on a private sub-surface.
-- The DA handles DataNetwork I/O (items + fluids) and powers the assemblers
-- via a hidden accumulator topped up from NAP.electricCharge.

DA = {
    ent = nil,
    player = "",
    MF = nil,
    entID = 0,
    stateSprite = 0,
    productIcon = nil,
    productSprite = nil,
    active = false,
    consumption = _mfDAQuatronDrainPerUpdate,
    updateTick = 5,
    completeUpdateTick = 60,
    lastUpdate = 0,
    lastCompleteUpdate = 0,
    lastPollutionUpdate = 0,
    dataNetwork = nil,
    networkAccessPoint = nil,
    hiddenSurface = nil,
    powerSource = nil, -- legacy mode only: hidden accumulator filled from the Internal Energy Cube
    hiddenPole = nil, -- pole of the sub-surface, supplies all installed machines
    powerPole = nil, -- cable mode: the electric pole the hidden pole is wired to (design document §21.6)
    slots = nil,
}

-------------------------------------------------- Machine kinds --------------------------------------------------
-- A slot holds a crafting machine (assembling machine, furnace, rocket silo) or a lab. Labs are pure
-- consumers: no recipe, no output, science packs of the force's current research go in. Their module
-- inventory has the same index as crafter_output, so every access goes through these helpers.
function DA.isLab(ent) return ent ~= nil and ent.type == "lab" end
-- Recipe and quality of a crafting machine, nil for a lab (get_recipe() throws there) --
function DA.getRecipe(ent)
    if ent.type == "lab" then return nil end
    return ent.get_recipe()
end
function DA.inputInv(ent)
    return ent.get_inventory(ent.type == "lab" and defines.inventory.lab_input or defines.inventory.crafter_input)
end
function DA.outputInv(ent)
    if ent.type == "lab" then return nil end
    return ent.get_inventory(defines.inventory.crafter_output)
end
function DA.moduleInv(ent)
    return ent.get_inventory(ent.type == "lab" and defines.inventory.lab_modules or defines.inventory.crafter_modules)
end
_mfDALabBuffer = 4 -- science packs per kind kept in a lab (small: packs stay behind when the research changes)
-- Science packs a lab still wants: {name = missing count} for the force's current research --
function DA.labNeeds(ent)
    local needs = {}
    local research = ent.force.current_research
    if research == nil then return needs end
    local accepted = {}
    for _, name in pairs(ent.prototype.lab_inputs or {}) do accepted[name] = true end
    local inv = DA.inputInv(ent)
    if inv == nil then return needs end
    for _, ingredient in pairs(research.research_unit_ingredients or {}) do
        if (ingredient.type == nil or ingredient.type == "item") and accepted[ingredient.name] then
            local missing = _mfDALabBuffer - inv.get_item_count(ingredient.name)
            if missing > 0 then needs[ingredient.name] = missing end
        end
    end
    return needs
end

-- An empty machine slot --
function DA.newSlot(i)
    return {index=i, assemblerEnt=nil, assemblerItemName=nil, position={(i * 6), 0}, producedCounts={}, limit=nil, fuelFilter=nil, resourceFilter=nil}
end

-- Constructor --
function DA:new(object)
    if object == nil then return end
    local t = {}
    local mt = {}
    setmetatable(t, mt)
    mt.__index = DA
    t.ent = object
    if object.last_user == nil then return end
    t.player = object.last_user.name
    t.MF = getMF(t.player)
    t.entID = object.unit_number
    t.dataNetwork = t.MF.dataNetwork
    t.slots = {}
    -- Process Line (scripts/objects/process-line.lua): same class, scalable stages and a buffer --
    if object.name == "MFProcessLine" then t:initLine() end
    t:createHiddenSurface()
    t.stateSprite = rendering.draw_sprite{sprite="DataAssemblerSprite1", target=object, surface=object.surface, render_layer=131}
    UpSys.addObj(t)
    -- Registered here (not just in storage.dataAssemblerTable) so MF:update() can call
    -- DA:fillPower() on every DA once per tick without an every-tick global table scan.
    if t.MF.dataAssemblers == nil then t.MF.dataAssemblers = {} end
    t.MF.dataAssemblers[t.entID] = t
    return t
end

-- Reconstructor --
function DA:rebuild(object)
    if object == nil then return end
    local mt = {}
    mt.__index = DA
    setmetatable(object, mt)
    -- LuaEntity/LuaSurface references (hiddenSurface, powerSource, slot.assemblerEnt)
    -- are restored automatically by Factorio from storage — no game.* calls needed here.
    -- Rendering objects do NOT survive save/load at all. stateSprite self-heals on the next
    -- update() via setActive(), and productSprite is handled the same way (see DA:update) -
    -- rebuild() itself must NOT write anything to `object` (it lives in storage, and on_load
    -- is not allowed to mutate the storage table at all, not even to nil out a stale field -
    -- Factorio's CRC check flags that as "not save/load stable" and refuses to load).
    -- object.productSprite already holds a dead LuaRenderObject reference at this point;
    -- rendering_is_valid() on it in update() correctly reports false without us touching it.
end

-- Destructor --
function DA:remove()
    rendering_destroy(self.stateSprite)
    rendering_destroy(self.productSprite)
    -- Flush any pollution accumulated since the last periodic update before the surface is gone
    self:updatePollution()
    -- Return machines + modules to the player; everything inside them goes to the Data Network
    if self.hiddenSurface and self.hiddenSurface.valid then
        for _, slot in pairs(self.slots or {}) do
            self:takeOutMachines(slot, getPlayer(self.player))
        end
        if self.isLine then self:returnBuffer() end
        game.delete_surface(self.hiddenSurface)
        self.hiddenSurface = nil
    end
    UpSys.removeObj(self)
    if self.networkAccessPoint ~= nil and self.ent ~= nil and self.ent.valid then
        self.networkAccessPoint.objTable[self.ent.unit_number] = nil
    end
    if self.MF ~= nil and self.MF.dataAssemblers ~= nil then
        self.MF.dataAssemblers[self.entID] = nil
    end
end

-- Is valid --
function DA:valid()
    if self.ent ~= nil and self.ent.valid then return true end
    return false
end

-- Number of machine slots: startup setting + Pocket Expansion research (max 20, the hidden --
-- surface and its pole are laid out for 20 slots) --
function DA:slotCount()
    local extra = 0
    if self.ent ~= nil and self.ent.valid then extra = CN.extraSlots(self.ent.force) end
    if self.isLine then return math.min(20, _mfNetworkConfig.line.stages + extra) end
    return math.min(20, _mfDASlotCount + extra)
end

-- Create (or re-attach) the hidden sub-surface with power infrastructure --
function DA:createHiddenSurface()
    local surfaceName = "DASurface_" .. self.entID
    local surface = game.get_surface(surfaceName)

    if surface == nil then
        surface = game.create_surface(surfaceName, {
            default_enable_all_autoplace_controls = false,
            autoplace_settings = {tile = {treat_missing_as_default = false, settings = {VoidTile = {frequency="normal", size="normal", richness="normal"}}}},
            always_day = true,
            peaceful_mode = true,
            wind_speed = 0,
            starting_area = "none",
        })
        -- Radius 5 covers up to 160 tiles (supports 20 slots × 6 tiles + margin)
        surface.request_to_generate_chunks({0, 0}, 5)
        surface.force_generate_chunk_requests()
        -- Hidden pole at {63,0}: supply_area=64 covers slots 1-20 at positions {6,0}..{120,0}
        self.hiddenPole = surface.create_entity{name="DA-hidden-pole", position={63, 0}, force=self.ent.force, create_build_effect_smoke=false}
        -- Hidden accumulator at {60,0}: DA tops it up from MF.internalEnergyObj each tick,
        -- but only while self.active (i.e. a NAP is actually in range). Starts empty - it
        -- must not look powered before it has actually earned that via the real active check.
        self.powerSource = surface.create_entity{name="DA-hidden-power-source", position={60, 0}, force=self.ent.force, create_build_effect_smoke=false}
        if self.powerSource then
            self.powerSource.energy = 0
        end
    else
        -- Re-attach to existing surface (e.g. after on_configuration_changed)
        local accs = surface.find_entities_filtered{name="DA-hidden-power-source"}
        if accs[1] then self.powerSource = accs[1] end
        -- Legacy mode needs the accumulator (cable mode removes it, DA:updatePowerLink) --
        if accs[1] == nil and CN.legacy() then
            self.powerSource = surface.create_entity{name="DA-hidden-power-source", position={60, 0}, force=self.ent.force, create_build_effect_smoke=false}
            if self.powerSource then self.powerSource.energy = 0 end
        end
    end

    self.hiddenSurface = surface
    self:syncSurfaceProperties()
    self:hideFromSurfaceList()

    -- Ensure all slot table entries exist
    for i = 1, self:slotCount() do
        if self.slots[i] == nil then
            self.slots[i] = DA.newSlot(i)
        end
    end
end

-- Keep the hidden sub-surface out of the surface list of the map (saved per force) --
function DA:hideFromSurfaceList()
    if self.hiddenSurface == nil or not self.hiddenSurface.valid then return end
    for _, force in pairs(game.forces) do
        if not force.get_surface_hidden(self.hiddenSurface) then force.set_surface_hidden(self.hiddenSurface, true) end
    end
end

-- The machines on the hidden sub-surface craft under the conditions of the surface the DA
-- stands on (pressure, gravity, ...): a DA on a planet floor folded out of Vulcanus can
-- make Vulcanus recipes, one on the Nauvis factory floor can't (design document §13.5) --
function DA:syncSurfaceProperties()
    if self.hiddenSurface == nil or not self.hiddenSurface.valid then return end
    if self.ent == nil or not self.ent.valid then return end
    local source = self.ent.surface
    for name, _ in pairs(prototypes.surface_property) do
        local value = source.get_property(name)
        if self.hiddenSurface.get_property(name) ~= value then
            self.hiddenSurface.set_property(name, value)
        end
    end
end

-- First surface condition of a recipe (or of the machine itself) the hidden sub-surface
-- doesn't meet, nil if it can be crafted. Factorio only checks recipe surface conditions in
-- its own recipe picker, a recipe set by script runs anywhere - so the DA checks them itself --
function DA:unmetSurfaceCondition(recipe, machine)
    local surface = self.hiddenSurface
    if surface == nil or not surface.valid then return nil end
    -- get_recipe() returns a LuaRecipe, the conditions live on its prototype --
    if recipe ~= nil and recipe.object_name == "LuaRecipe" then recipe = recipe.prototype end
    local lists = {recipe and recipe.surface_conditions, machine and machine.surface_conditions}
    for _, conditions in pairs(lists) do
        for _, condition in pairs(conditions) do
            local value = surface.get_property(condition.property)
            if value < (condition.min or -math.huge) or value > (condition.max or math.huge) then
                return condition, value
            end
        end
    end
    return nil
end

-- Localised text of an unmet surface condition, e.g. "Pressure: 4000 - 4000 (here 1000)" --
function DA.surfaceConditionText(condition, value)
    local property = prototypes.surface_property[condition.property]
    local name = property and property.localised_name or condition.property
    return {"gui-description.DASurfaceCondition", name, condition.min or "-", condition.max or "-", value}
end

-- Pause a slot whose recipe can't be crafted under the current surface conditions --
-- (and let it run again once it can). Returns true if the slot may craft --
function DA:checkSlotConditions(slot)
    local ent = slot.assemblerEnt
    local recipe = DA.getRecipe(ent)
    if recipe == nil and ent.type == "furnace" then
        recipe = DA.furnaceRecipeForResource(ent, slot.resourceFilter)
    end
    local blocked = self:unmetSurfaceCondition(recipe, ent.prototype) ~= nil
    -- Unstable Dimensional Anchor: the machines run every other second (design document §22.4) --
    local off = blocked or ANC.throttleOff(self.MF)
    if ent.disabled_by_script ~= off then ent.disabled_by_script = off end
    slot.wrongSurface = blocked or nil
    return not blocked
end

-- Send the hidden sub-surface's pollution one level up, onto whichever surface the DA
-- entity itself sits on. Mirrors MF:updatePollution() (mobile-factory.lua) so that pollution
-- keeps propagating correctly regardless of what the DA is placed inside of (factory floor,
-- or e.g. another mod's factory-building interior surface that forwards it further itself).
function DA:updatePollution()
    if self.hiddenSurface == nil or not self.hiddenSurface.valid then return end
    if self.ent == nil or not self.ent.valid or self.ent.surface == nil then return end
    local totalPollution = self.hiddenSurface.get_total_pollution()
    if totalPollution ~= nil and totalPollution > 0 then
        self.ent.surface.pollute(self.ent.position, totalPollution)
        self.hiddenSurface.clear_pollution()
    end
end

-- Update --
function DA:update()
    -- A Process Line changes its updateTick: never run twice if it is scheduled twice --
    if self.isLine and self.lastUpdate > 1 and game.tick - self.lastUpdate < self.updateTick then return end
    self.lastUpdate = game.tick

    if valid(self) == false then
        self:remove()
        return
    end

    -- Rendering objects don't survive save/load, so productSprite is a dead reference right
    -- after a reload (rendering_is_valid catches that). rebuild() (on_load) can't redraw it
    -- itself - the rendering API isn't available there and calling it crashes mod load
    -- entirely - so this normal-tick update() call is where it's safe to do it instead.
    if self.productIcon ~= nil and not rendering_is_valid(self.productSprite) then
        self:setProductIcon(self.productIcon)
    end

    -- Complete update: find NAP, set active state
    if game.tick - self.lastCompleteUpdate >= self.completeUpdateTick then
        self.lastCompleteUpdate = game.tick
        CN.updateAccessPoint(self)
        if CN.isPowered(self.networkAccessPoint) then
            self:setActive(true)
        else
            self:setActive(false)
        end
        self:updatePowerLink()
        self:syncSurfaceProperties()
        self:hideFromSurfaceList()
        if self.isLine then self:lineCompleteUpdate() end
        -- Machines and modules of a blueprint that were missing (scripts/objects/slot-plan.lua) --
        self:repairSlotKeys()
        local planNet = self.active and CN.view(self) or nil
        if planNet ~= nil then self:fillPlans(DA.networkSource(planNet)) end
    end

    -- Pollution: send it one level up, same rhythm/pattern as MF:updatePollution()
    if game.tick - self.lastPollutionUpdate >= _eventTick1200 then
        self.lastPollutionUpdate = game.tick
        self:updatePollution()
    end

    -- Surface conditions: also while inactive, a machine could still craft its buffer --
    for _, slot in pairs(self.slots or {}) do
        if slot.assemblerEnt and slot.assemblerEnt.valid then self:checkSlotConditions(slot) end
    end

    if self.active == false then return end

    -- Power is no longer pulled here - see DA:fillPower(), called once per tick from
    -- MF:update() instead of once per DA:update() (every 5 ticks). Doing it here made each
    -- transfer 5x bigger and only 12x/sec, which reads as a hard load spike on iec.ent (a
    -- real, network-connected accumulator) and shows up as sawtooth noise on Factorio's own
    -- power statistics graph - see MF:update() for the details.

    -- Process all slots. net is the Data Network as this DA sees it: the plain Data Network
    -- in legacy wireless mode, or a bandwidth-limited view of local storage + pool through
    -- the cable network (see scripts/network/cable-network.lua, CN.view)
    local net = CN.view(self)
    if net == nil then return end
    -- Process Line: products go through its buffer, the stages take from it first --
    if self.isLine then
        self:updateLine(net)
        return
    end
    -- Route products between the machines of this DA first: a production line inside one
    -- DA doesn't send its intermediates through the network (no bandwidth, no pool needed)
    self:routeInternal(net)
    -- Output first, so the machines never block (design document §9.1).
    -- Every product goes where its slot says (DA:productMode) --
    for _, slot in pairs(self.slots or {}) do
        if slot.assemblerEnt and slot.assemblerEnt.valid then
            self:processSlotOutput(slot, net)
        end
    end
    for _, slot in pairs(self.slots or {}) do
        if slot.assemblerEnt and slot.assemblerEnt.valid and slot.wrongSurface == nil then
            self:processSlotInput(slot, net)
            self:processSlotFluids(slot, net)
            self:processSlotFuel(slot, net)
        elseif slot.assemblerEnt and slot.assemblerEnt.valid then
            self:drainSlotFluids(slot, net)
        end
    end
end

-- Top up the hidden power-source accumulator from MF's internal electricity, a little at a
-- time. Called once per tick for every registered DA from MF:update() (via MF.dataAssemblers,
-- see DA:new()/DA:remove()) - deliberately NOT part of DA:update() itself, which only runs
-- every 5 ticks. iec.ent is a real, network-connected accumulator; earlier this transferred
-- up to 25% of the deficit in one atomic step every 5 ticks (12x/sec), which is a large
-- instant jump from the real electric network's point of view and showed up as sawtooth
-- noise on Factorio's own power statistics graph (e.g. jumping between ~18MW and ~27MW with
-- several DAs active). Doing the same relative catch-up in much smaller per-tick steps
-- keeps the same catch-up speed (~90% within roughly the same real time as before - the
-- factor below is chosen so that 5 per-tick steps compound to about the same 25% as before:
-- 1 - (1 - 0.056)^5 ≈ 0.25) while spreading it over ~60x more, correspondingly smaller writes.
function DA:fillPower()
    -- Cable mode: the machines draw from the real electric network (DA:updatePowerLink) --
    if CN.legacy() == false then return end
    if self.active == false then return end
    if not (self.powerSource and self.powerSource.valid and self.MF) then return end
    local iec = self.MF.internalEnergyObj
    if not (iec and iec.ent and iec.ent.valid) then return end
    local needed = self.powerSource.electric_buffer_size - self.powerSource.energy
    if needed <= 0 then return end
    local available = iec.ent.energy
    local toTransfer = math.min(needed * 0.056, available)
    if toTransfer > 0 then
        self.powerSource.energy = self.powerSource.energy + toTransfer
        iec.ent.energy = available - toTransfer
    end
end

-- Return true if an electric pole supplies an entity (its supply area overlaps the entity) --
local function poleCovers(pole, ent)
    if pole == nil or pole.valid == false or ent == nil or ent.valid == false then return false end
    local d = pole.prototype.get_supply_area_distance(pole.quality)
    if d == nil or d <= 0 then return false end
    local box = ent.bounding_box
    local p = pole.position
    return p.x + d > box.left_top.x and p.x - d < box.right_bottom.x and p.y + d > box.left_top.y and p.y - d < box.right_bottom.y
end

-- Return the closest electric pole of the DA's force that supplies the DA, or nil --
local function findSupplyingPole(ent)
    local box = ent.bounding_box
    local reach = 64
    local best, bestDist = nil, math.huge
    for _, pole in pairs(ent.surface.find_entities_filtered{type="electric-pole", force=ent.force, area={{box.left_top.x - reach, box.left_top.y - reach}, {box.right_bottom.x + reach, box.right_bottom.y + reach}}}) do
        if poleCovers(pole, ent) then
            local dx, dy = pole.position.x - ent.position.x, pole.position.y - ent.position.y
            local dist = dx * dx + dy * dy
            if dist < bestDist then best, bestDist = pole, dist end
        end
    end
    return best
end

-- Cable mode (design document §21.6): wire the hidden pole of the sub-surface to the electric --
-- pole that supplies the Data Assembler, like any machine with a pole in reach. Without such a --
-- pole a DA on a Mobile Factory level uses the terminal of that level (old factories keep --
-- running without poles). The installed machines are then normal consumers of that network --
-- (correct power statistics, no script transfer). The legacy accumulator is removed. --
-- Called on every complete update; the pole search runs at most every 10 s. --
function DA:updatePowerLink()
    if CN.legacy() then return end
    if self.hiddenSurface == nil or self.hiddenSurface.valid == false then return end
    if self.hiddenPole == nil or self.hiddenPole.valid == false then
        self.hiddenPole = self.hiddenSurface.find_entities_filtered{name="DA-hidden-pole", limit=1}[1]
        if self.hiddenPole == nil then return end
    end
    if self.powerSource ~= nil and self.powerSource.valid then self.powerSource.destroy() end
    self.powerSource = nil
    for _, acc in pairs(self.hiddenSurface.find_entities_filtered{name="DA-hidden-power-source"}) do acc.destroy() end
    local hidden = self.hiddenPole.get_wire_connector(defines.wire_connector_id.pole_copper, true)
    local current = self.powerPole
    local connected = current ~= nil and current.valid and hidden.is_connected_to(current.get_wire_connector(defines.wire_connector_id.pole_copper, true), defines.wire_origin.script)
    -- Keep the current link while that pole still supplies the DA --
    if connected and poleCovers(current, self.ent) then return end
    -- On the terminal fallback: look for a pole in reach only every 10 s --
    if connected and game.tick - (self.powerSearchTick or 0) < 600 then return end
    self.powerSearchTick = game.tick
    local wanted = findSupplyingPole(self.ent) or TRM.forSurface(self.ent.surface)
    if connected and wanted == current then return end
    hidden.disconnect_all(defines.wire_origin.script)
    self.powerPole = wanted
    if self.powerPole ~= nil then
        hidden.connect_to(self.powerPole.get_wire_connector(defines.wire_connector_id.pole_copper, true), false, defines.wire_origin.script)
    end
end

-------------------------------------------------- Product destinations --------------------------------------------------
-- Every product of a slot has its own destination, so a by-product (slag, stone) can't stop a
-- production line:
--   auto     = the other machines of this DA first, the rest into the network (default)
--   internal = stays in the DA, the machine waits if nobody needs it
--   network  = always into the network, never to the other machines
--   overflow = like auto, but what exceeds the Max of the product in the network is destroyed
--   void     = destroyed (costs Quatron, _mfNetworkConfig.pocket.voidFactor)
-- Max (DA.productLimit) = stock of the product in the network: auto and network stop the machine
-- there, overflow keeps it running. Products that never reach the network have none.
DA.productModes = {"auto", "internal", "network", "overflow", "void"}
DA.modesWithLimit = {auto=true, network=true, overflow=true}

-- outputMode is the old "Internal only" switch of the whole slot (old saves and blueprints) --
function DA.productMode(slot, name)
    local mode = slot.productModes and slot.productModes[name]
    if mode ~= nil then return mode end
    return slot.outputMode == "internal" and "internal" or "auto"
end

-- The recipe a slot works on; a furnace only reports one while it holds an item --
function DA.slotRecipePrototype(slot)
    local ent = slot.assemblerEnt
    if ent == nil or ent.valid == false or ent.type == "lab" then return nil end
    local recipe = DA.getRecipe(ent)
    if recipe == nil and ent.type == "furnace" then recipe = DA.furnaceRecipeForResource(ent, slot.resourceFilter) end
    return recipe
end

function DA:setProductMode(slot, name, mode)
    slot.productModes = slot.productModes or {}
    -- Turn the old switch into one entry per product first --
    if slot.outputMode == "internal" then
        local recipe = DA.slotRecipePrototype(slot)
        for _, product in pairs(recipe and recipe.products or {}) do
            if product.name ~= nil and slot.productModes[product.name] == nil then slot.productModes[product.name] = "internal" end
        end
        slot.outputMode = nil
    end
    slot.productModes[name] = mode ~= "auto" and mode or nil
end

-- slot.limit is the old Max of the whole slot (old saves and blueprints): it counted the first --
-- item product, or the first fluid of a recipe without items --
local function oldLimitProduct(recipe)
    local fluid = nil
    for _, product in pairs(recipe and recipe.products or {}) do
        if product.type == "item" then return product.name end
        if product.type == "fluid" and fluid == nil then fluid = product.name end
    end
    return fluid
end

-- Max of a product, nil = no limit --
function DA.productLimit(slot, name, recipe)
    local limit = slot.limits and slot.limits[name]
    if limit == nil and slot.limit ~= nil and oldLimitProduct(recipe) == name then limit = slot.limit end
    return limit ~= nil and limit > 0 and limit or nil
end

function DA:setProductLimit(slot, name, value)
    slot.limits = slot.limits or {}
    -- Move the old Max to its product first --
    local oldName = slot.limit ~= nil and oldLimitProduct(DA.slotRecipePrototype(slot)) or nil
    if oldName ~= nil then
        slot.limits[oldName] = slot.limits[oldName] or slot.limit
        slot.limit = nil
    end
    slot.limits[name] = value ~= nil and value > 0 and math.floor(value) or nil
end

function DA.countProduced(slot, name, amount)
    slot.producedCounts = slot.producedCounts or {}
    slot.producedCounts[name] = (slot.producedCounts[name] or 0) + amount
end

-- Quatron for destroyed products, billed like a transfer through the pocket wall --
function DA:payVoid(units)
    CN.addTransfer(self, units * _mfNetworkConfig.pocket.voidFactor)
end

-- How many crafts of ingredients a machine keeps in stock --
function DA:bufferCrafts(slot, recipe)
    if self.isLine then return self:lineBufferCrafts(slot, recipe) end
    return 4
end

-------------------------------------------------- Giving things back --------------------------------------------------

-- Give items to the player; what doesn't fit goes to the Data Network, the rest on the ground --
function DA:giveBack(player, name, count, quality)
    quality = IS.quality(quality)
    if count <= 0 then return end
    if player ~= nil and player.valid then count = count - player.insert{name=name, count=count, quality=quality} end
    if count > 0 then self:storeItems(name, count, quality) end
end

-- Items into the Data Network, on the ground if it is full: nothing gets lost --
function DA:storeItems(name, count, quality, spoil)
    if self.dataNetwork ~= nil then count = count - self.dataNetwork:addItems(name, count, quality, spoil) end
    if count > 0 and self.ent ~= nil and self.ent.valid then
        self.ent.surface.spill_item_stack{position=self.ent.position, stack=IS.stackDef(name, count, quality, spoil), enable_looted=true}
    end
end

-- Empty an inventory into the Data Network --
function DA:storeInventory(inv)
    if inv == nil or inv.valid == false then return end
    for i = 1, #inv do
        local stack = inv[i]
        if stack.valid_for_read then
            local quality, spoil = IS.stackInfos(stack)
            self:storeItems(stack.name, stack.count, quality, spoil)
            stack.clear()
        end
    end
end

-- Everything a machine holds (not its modules) into the Data Network --
function DA:storeMachineContent(ent)
    self:storeInventory(DA.inputInv(ent))
    self:storeInventory(DA.outputInv(ent))
    if ent.burner ~= nil then
        self:storeInventory(ent.burner.inventory)
        self:storeInventory(ent.burner.burnt_result_inventory)
    end
    for i = 1, FB.count(ent) do
        local fluid = FB.get(ent, i)
        if fluid ~= nil and fluid.amount > 0 and self.dataNetwork ~= nil then
            self.dataNetwork:addFluid(fluid.name, fluid.amount, fluid.temperature)
            FB.set(ent, i, nil)
        end
    end
end

-- Take the machine(s) with their modules out of a slot and empty it --
function DA:takeOutMachines(slot, player)
    local ent = slot.assemblerEnt
    if ent == nil or ent.valid == false then return end
    local count = slot.count or 1
    self:storeMachineContent(ent)
    for _, entry in pairs(IS.inventoryEntries(DA.moduleInv(ent))) do
        self:giveBack(player, entry.name, entry.count * count, entry.quality)
    end
    if slot.assemblerItemName ~= nil then self:giveBack(player, slot.assemblerItemName, count, ent.quality) end
    ent.destroy()
    slot.assemblerEnt = nil
    slot.assemblerItemName = nil
    slot.count = nil
    slot.scale = nil
    slot.producedCounts = {}
    slot.fuelFilter = nil
    slot.resourceFilter = nil
    -- Taken out by hand: a plan would only bring it back --
    slot.plan = nil
end

-- Change the recipe. The ingredients of the old one go to the Data Network, modules the new --
-- recipe doesn't allow to the player --
function DA:setSlotRecipe(slot, recipeName, player)
    local ent = slot.assemblerEnt
    self:storeMachineContent(ent)
    local modInv = DA.moduleInv(ent)
    local before = IS.inventoryEntries(modInv)
    local ejected = {}
    -- The return value also holds the ingredients of the running craft --
    for _, item in pairs(ent.set_recipe(recipeName) or {}) do
        ejected[item.name .. "/" .. IS.quality(item.quality)] = item
    end
    for _, entry in pairs(before) do
        local removed = entry.count - modInv.get_item_count{name=entry.name, quality=entry.quality}
        self:giveBack(player, entry.name, removed * (slot.count or 1), entry.quality)
        local item = ejected[entry.name .. "/" .. entry.quality]
        if item ~= nil then item.count = item.count - removed end
    end
    for _, item in pairs(ejected) do
        if item.count > 0 then self:storeItems(item.name, item.count, item.quality) end
    end
    slot.producedCounts = {}
end

-------------------------------------------------- Internal routing --------------------------------------------------

-- Return the recipe of a slot and its quality name --
local function slotRecipe(slot)
    local recipe, quality = DA.getRecipe(slot.assemblerEnt)
    return recipe, (quality and quality.name) or IS.defaultQuality
end

-- How many of this item a slot's machine still wants (recipe ingredient, furnace resource or fuel) --
-- Return the amount and the inventory to insert into --
function DA:internalItemNeed(slot, name, quality, net)
    local ent = slot.assemblerEnt
    -- Fuel --
    if slot.fuelFilter == name and ent.burner ~= nil and quality == IS.defaultQuality then
        local proto = prototypes.item[name]
        local target = proto and proto.stack_size or 50
        local fuelInv = ent.burner.inventory
        return target - fuelInv.get_item_count(name), fuelInv
    end
    local inputInv = DA.inputInv(ent)
    if inputInv == nil then return 0 end
    -- Lab: science packs of the current research --
    if ent.type == "lab" then
        if quality ~= IS.defaultQuality then return 0 end
        return DA.labNeeds(ent)[name] or 0, inputInv
    end
    -- Furnace: only the selected resource --
    if ent.type == "furnace" then
        if slot.resourceFilter ~= name or quality ~= IS.defaultQuality then return 0 end
        local recipe = DA.getRecipe(ent) or DA.furnaceRecipeForResource(ent, name)
        if self:slotLimitReached(slot, recipe, net) then return 0 end
        local target = 50
        if recipe then
            for _, ingredient in pairs(recipe.ingredients) do
                if ingredient.type == "item" and ingredient.name == name then target = ingredient.amount * 4 break end
            end
        end
        return target - inputInv.get_item_count(name), inputInv
    end
    -- Assembler: recipe ingredient of the same quality --
    local recipe, recipeQuality = slotRecipe(slot)
    if recipe == nil or recipeQuality ~= quality then return 0 end
    if self:slotLimitReached(slot, recipe, net) then return 0 end
    for _, ingredient in pairs(recipe.ingredients) do
        if ingredient.type == "item" and ingredient.name == name then
            return ingredient.amount * 4 - inputInv.get_item_count({name=name, quality=quality}), inputInv
        end
    end
    return 0
end

-- Move products directly from one machine of this DA to the others that need them --
function DA:routeInternal(net)
    local slots = {}
    for _, slot in pairs(self.slots or {}) do
        if slot.assemblerEnt and slot.assemblerEnt.valid then table.insert(slots, slot) end
    end
    if #slots < 2 then return end

    for _, producer in pairs(slots) do
        -- Items --
        local outInv = DA.outputInv(producer.assemblerEnt)
        if outInv ~= nil then
            for i = 1, #outInv do
                local stack = outInv[i]
                local mode = stack.valid_for_read and DA.productMode(producer, stack.name) or nil
                for _, consumer in pairs(mode ~= "network" and mode ~= "void" and slots or {}) do
                    if stack.valid_for_read == false then break end
                    if consumer ~= producer then
                        local quality, spoil = IS.stackInfos(stack)
                        local need, inv = self:internalItemNeed(consumer, stack.name, quality, net)
                        if need > 0 and inv ~= nil then
                            local name = stack.name
                            local inserted = inv.insert(IS.stackDef(name, math.min(need, stack.count), quality, spoil))
                            if inserted > 0 then
                                DA.countProduced(producer, name, inserted)
                                if inserted >= stack.count then stack.clear() else stack.count = stack.count - inserted end
                            end
                        end
                    end
                end
            end
        end
        -- Fluids --
        self:routeInternalFluids(producer, slots, net)
    end
end

-- Move product fluids of one machine into the fluid inputs of the other machines --
function DA:routeInternalFluids(producer, slots, net)
    local recipe = DA.getRecipe(producer.assemblerEnt)
    if recipe == nil then return end
    local products = {}
    for _, product in pairs(recipe.products) do
        if product.type == "fluid" then
            local mode = DA.productMode(producer, product.name)
            if mode ~= "network" and mode ~= "void" then products[product.name] = true end
        end
    end
    if next(products) == nil then return end
    local ent = producer.assemblerEnt
    for i = 1, FB.count(ent) do
        local fluid = FB.get(ent, i)
        if fluid ~= nil and fluid.amount > 0 and products[fluid.name] == true then
            for _, consumer in pairs(slots) do
                if fluid.amount <= 0 then break end
                -- Respect the consumer's Limit like the item routing does (internalItemNeed) --
                if consumer ~= producer and not self:slotLimitReached(consumer, DA.getRecipe(consumer.assemblerEnt), net) then
                    local moved = DA.fillFluidInput(consumer, fluid)
                    if moved > 0 then
                        DA.countProduced(producer, fluid.name, moved)
                        fluid.amount = fluid.amount - moved
                    end
                end
            end
            if fluid.amount > 0.0001 then FB.set(ent, i, fluid) else FB.set(ent, i, nil) end
        end
    end
end

-- Put a fluid into the matching input box of a machine (same buffer target as from the network) --
-- Return the amount moved --
function DA.fillFluidInput(slot, fluid)
    local recipe = DA.getRecipe(slot.assemblerEnt)
    if recipe == nil then return 0 end
    local ingredient = nil
    for _, ing in pairs(recipe.ingredients) do
        if ing.type == "fluid" and ing.name == fluid.name then ingredient = ing break end
    end
    if ingredient == nil then return 0 end
    local ent = slot.assemblerEnt
    for i = 1, FB.count(ent) do
        local fbProto = FB.prototype(ent, i)
        local prodType = fbProto and fbProto.production_type
        if prodType == "input" or prodType == "input-output" then
            local runtimeFilter = FB.filter(ent, i)
            local current = FB.get(ent, i)
            local boxFluid = (fbProto.filter and fbProto.filter.name) or (runtimeFilter and runtimeFilter.name) or (current and current.name)
            if boxFluid == fluid.name then
                local capacity = FB.capacity(ent, i) or 100
                local target = math.min(ingredient.amount * 4, capacity - 1)
                local amount = current and current.amount or 0
                local toAdd = math.min(target - amount, fluid.amount)
                if toAdd <= 0 then return 0 end
                if current then
                    -- Blend the temperature like a real fluid box would --
                    current.temperature = ((current.temperature or 15) * amount + (fluid.temperature or 15) * toAdd) / (amount + toAdd)
                    current.amount = amount + toAdd
                    FB.set(ent, i, current)
                else
                    FB.set(ent, i, {name=fluid.name, amount=toAdd, temperature=fluid.temperature or 15})
                end
                return toAdd
            end
        end
    end
    return 0
end

-- Move items from assembler output inventory into DataNetwork --
function DA:processSlotOutput(slot, net)
    local outInv = DA.outputInv(slot.assemblerEnt)
    if outInv == nil then return end
    local recipe = slot.limit ~= nil and DA.slotRecipePrototype(slot) or nil
    for i = 1, #outInv do
        local stack = outInv[i]
        if stack.valid_for_read then
            local quality, spoil = IS.stackInfos(stack)
            local mode = DA.productMode(slot, stack.name)
            local limit = mode == "overflow" and DA.productLimit(slot, stack.name, recipe) or nil
            local excess = limit ~= nil and stack.count - math.max(0, limit - net:hasItem(stack.name, quality)) or 0
            if excess > 0 and excess < stack.count then
                DA.countProduced(slot, stack.name, excess)
                self:payVoid(excess)
                stack.count = stack.count - excess
                excess = 0
            end
            if mode == "void" or excess > 0 then
                DA.countProduced(slot, stack.name, stack.count)
                self:payVoid(stack.count)
                stack.clear()
            -- A Process Line can't use products of another quality itself: never keep them inside --
            elseif (mode ~= "internal" or (self.isLine and quality ~= IS.defaultQuality)) and net:canAcceptItem(stack.name, stack.count, quality) then
                -- addItems() may only take part of the stack if storage is nearly full (or
                -- the cable bandwidth is used up); only clear/report what actually got
                -- transferred, keep the rest queued.
                local inserted = net:addItems(stack.name, stack.count, quality, spoil)
                if inserted > 0 then
                    self.ent.force.get_item_production_statistics(self.ent.surface).on_flow(stack.name, inserted)
                    DA.countProduced(slot, stack.name, inserted)
                    if inserted >= stack.count then
                        stack.clear()
                    else
                        stack.count = stack.count - inserted
                    end
                end
            end
        end
    end
end

-- Pull item ingredients from DataNetwork into assembler input inventory --
-- Check whether the Max of a product has been reached in the network. One product at its Max is
-- enough to stop the machine; "overflow" products never stop it (the rest is destroyed).
function DA:slotLimitReached(slot, recipe, net)
    if recipe == nil or (slot.limit == nil and slot.limits == nil) then return false end
    -- The buffer of a Process Line is no stock: the limit counts what the network holds --
    net = net ~= nil and net.limitNet or net or self.dataNetwork
    for _, product in pairs(recipe.products) do
        local limit = product.name ~= nil and DA.productLimit(slot, product.name, recipe) or nil
        if limit ~= nil then
            local mode = DA.productMode(slot, product.name)
            if mode == "auto" or mode == "network" then
                local stock = product.type == "fluid" and net:hasFluid(product.name) or net:hasItem(product.name)
                if stock >= limit then return true end
            end
        end
    end
    return false
end

-- Take count Items from the network and insert them into inv, keeping their spoil state. --
-- Anything the inventory refuses goes straight back into the network. Return the amount inserted --
function DA.pullItems(net, inv, name, count)
    -- Never take more than fits: a buffer target (ingredient.amount * 4) can be larger than the
    -- machine's input slot (e.g. 4 x 460 plates > 1024). Without this cap the DA pulled, failed to
    -- insert and returned the items every update, burning the whole bandwidth budget for nothing
    -- and starving the slots below (furnaces stayed empty with 12k ore in the network) --
    local ok, fits = pcall(inv.get_insertable_count, name)
    if ok and fits ~= nil then count = math.min(count, fits) end
    if count <= 0 then return 0 end
    local removed, spoil = net:getItem(name, count)
    if removed <= 0 then return 0 end
    local inserted = inv.insert(IS.stackDef(name, removed, nil, spoil))
    if inserted < removed then
        net:returnItems(name, removed - inserted, nil, spoil)
    end
    return inserted
end

function DA:processSlotInput(slot, net)
    if slot.assemblerEnt.type == "lab" then
        self:processLabInput(slot, net)
        return
    end
    if slot.assemblerEnt.type == "furnace" then
        self:processFurnaceResource(slot, net)
        return
    end
    local recipe = DA.getRecipe(slot.assemblerEnt)
    if recipe == nil then return end
    -- Limit: stop feeding ingredients if DN already has enough of the primary output
    if self:slotLimitReached(slot, recipe, net) then return end
    local inputInv = DA.inputInv(slot.assemblerEnt)
    if inputInv == nil then return end

    -- Collect what is missing first, so a limited bandwidth budget can be shared between
    -- the ingredients in proportion to what the recipe needs (design document §9.1)
    local crafts = self:bufferCrafts(slot, recipe)
    local needs = {}
    local totalNeed = 0
    for _, ingredient in pairs(recipe.ingredients) do
        if ingredient.type == "item" then
            local inInput = inputInv.get_item_count(ingredient.name)
            local target = ingredient.amount * crafts
            local needed = math.min(target - inInput, net:hasItem(ingredient.name), inputInv.get_insertable_count(ingredient.name))
            if needed > 0 then
                table.insert(needs, {name=ingredient.name, needed=needed, weight=ingredient.amount})
                totalNeed = totalNeed + ingredient.amount
            end
        end
    end
    if totalNeed <= 0 then return end
    local budget = net:itemBudget()
    for _, need in pairs(needs) do
        local toInsert = need.needed
        if budget < math.huge then
            toInsert = math.min(toInsert, math.max(1, math.floor(budget * need.weight / totalNeed)))
        end
        local inserted = DA.pullItems(net, inputInv, need.name, toInsert)
        if inserted > 0 and net.isBuffer ~= true then
            self.ent.force.get_item_production_statistics(self.ent.surface).on_flow(need.name, -inserted)
        end
    end
end

-- Feed a lab the science packs of the force's current research (shares the bandwidth like recipes) --
function DA:processLabInput(slot, net)
    local inputInv = DA.inputInv(slot.assemblerEnt)
    if inputInv == nil then return end
    local needs, totalNeed = {}, 0
    for name, missing in pairs(DA.labNeeds(slot.assemblerEnt)) do
        local needed = math.min(missing, net:hasItem(name))
        if needed > 0 then
            table.insert(needs, {name=name, needed=needed})
            totalNeed = totalNeed + 1
        end
    end
    if totalNeed <= 0 then return end
    local budget = net:itemBudget()
    for _, need in pairs(needs) do
        local toInsert = need.needed
        if budget < math.huge then toInsert = math.min(toInsert, math.max(1, math.floor(budget / totalNeed))) end
        local inserted = DA.pullItems(net, inputInv, need.name, toInsert)
        if inserted > 0 then
            self.ent.force.get_item_production_statistics(self.ent.surface).on_flow(need.name, -inserted)
            slot.producedCounts = slot.producedCounts or {}
            slot.producedCounts[need.name] = (slot.producedCounts[need.name] or 0) + inserted
        end
    end
end

-- Pull the manually-selected raw resource (ore) into a furnace's input inventory --
-- Furnaces auto-detect their own recipe from whatever item is present (no set_recipe
-- needed/possible the way assembling machines work), so instead of reading
-- recipe.ingredients we just push the chosen resource item directly.
function DA:processFurnaceResource(slot, net)
    if slot.resourceFilter == nil then return end
    -- Resolve the recipe this resource produces even before Factorio has actually
    -- auto-detected it. get_recipe() only returns non-nil while the furnace is holding/
    -- crafting a matching item - it goes back to nil the moment the furnace idles empty,
    -- which is exactly what happens once the Limit below successfully throttles feeding.
    -- Without this fallback, an emptied furnace loses its recipe, the Limit check below
    -- gets skipped entirely (recipe == nil), and the next call refeeds it - an endless
    -- bypass loop where the Limit never actually holds.
    local recipe = DA.getRecipe(slot.assemblerEnt) or DA.furnaceRecipeForResource(slot.assemblerEnt, slot.resourceFilter)
    -- Limit: stop feeding once DN already has enough of the primary output
    if self:slotLimitReached(slot, recipe, net) then return end
    local inputInv = DA.inputInv(slot.assemblerEnt)
    if inputInv == nil then return end

    local current = inputInv.get_item_count(slot.resourceFilter)
    local proto = prototypes.item[slot.resourceFilter]
    -- Buffer size: once a recipe is detected, only keep a few craft cycles' worth (same
    -- pattern as assemblers' ingredient.amount * 4) instead of a full item stack - a full
    -- stack buffer (e.g. 1000x ore) let production massively overshoot a configured Limit,
    -- since the furnace keeps consuming its existing backlog long after feeding stops.
    local target = 50
    if recipe then
        for _, ingredient in pairs(recipe.ingredients) do
            if ingredient.type == "item" and ingredient.name == slot.resourceFilter then
                target = ingredient.amount * self:bufferCrafts(slot, recipe)
                break
            end
        end
    elseif proto then
        target = math.min(50, proto.stack_size)
    end
    local needed = target - current
    if needed <= 0 then return end

    local toInsert = math.min(needed, net:hasItem(slot.resourceFilter), net:itemBudget())
    if toInsert <= 0 then return end

    local inserted = DA.pullItems(net, inputInv, slot.resourceFilter, toInsert)
    if inserted > 0 and net.isBuffer ~= true then
        self.ent.force.get_item_production_statistics(self.ent.surface).on_flow(slot.resourceFilter, -inserted)
    end
end

-- Sync fluid ingredients (fill) and products (drain) with DataNetwork --
function DA:processSlotFluids(slot, net)
    self:fillSlotFluids(slot, net)
    self:drainSlotFluids(slot, net)
end

function DA:fillSlotFluids(slot, net)
    local recipe = DA.getRecipe(slot.assemblerEnt)
    if recipe == nil then return end
    -- Limit: stop feeding fluid ingredients once DN already has enough of the primary
    -- output (item or fluid) - only gates the fill loop below, not the drain loop, so
    -- fluid already inside the box still flows out normally instead of backing up.
    local limitReached = self:slotLimitReached(slot, recipe, net)

    local ent = slot.assemblerEnt

    -- Factorio 2.1: fluid storages are indexed 1..fluids_count; a storage can merge several --
    -- fluidbox prototypes, so the prototype is looked up per storage, not by prototype index --
    for i = 1, FB.count(ent) do
        local fbProto = FB.prototype(ent, i)
        if fbProto == nil then goto continue end
        local prodType = fbProto.production_type
        local currentFluid = FB.get(ent, i)

        if (prodType == "input" or prodType == "input-output") and not limitReached then
            -- fbProto.filter only exists for hardware-locked single-fluid boxes (rare).
            -- For generic crafting machines, the box has no filter until fluid is present -
            -- FB.filter(ent, i) reflects the fluid the *currently set recipe* expects even
            -- while the box is still empty, so query it or the input stays forever empty.
            local runtimeFilter = FB.filter(ent, i)
            local fbFilterName = fbProto.filter and fbProto.filter.name
            local fluidName = fbFilterName or (runtimeFilter and runtimeFilter.name) or (currentFluid and currentFluid.name)
            if fluidName then
                for _, ingredient in pairs(recipe.ingredients) do
                    if ingredient.type == "fluid" and ingredient.name == fluidName then
                        local current = currentFluid and currentFluid.amount or 0
                        -- The box's actual writable capacity depends on the currently set recipe
                        -- and is often smaller than the prototype volume. Writing beyond the real
                        -- capacity gets silently clamped by the engine - but we had already pulled
                        -- the full amount out of the DataNetwork before writing, so the surplus
                        -- just vanished every tick.
                        local capacity = FB.capacity(ent, i) or 100
                        local target = math.min(ingredient.amount * self:bufferCrafts(slot, recipe), capacity - (self.isLine and 0 or 1))
                        local needed = target - current
                        if needed > 1 then
                            local available = net:hasFluid(ingredient.name)
                            local toAdd = math.min(needed, available, net:fluidBudget())
                            if toAdd > 0 then
                                local temperature = nil
                                toAdd, temperature = net:getFluid(ingredient.name, toAdd)
                                -- Write back the read fluid (keeps its temperature); only build a new
                                -- table when the box was genuinely empty (currentFluid == nil).
                                if currentFluid then
                                    currentFluid.amount = current + toAdd
                                    FB.set(ent, i, currentFluid)
                                else
                                    local fluidProto = prototypes.fluid[ingredient.name]
                                    FB.set(ent, i, {name=ingredient.name, amount=toAdd, temperature=temperature or (fluidProto and fluidProto.default_temperature) or 15})
                                end
                                if net.isBuffer ~= true then self.ent.force.get_fluid_production_statistics(self.ent.surface).on_flow(ingredient.name, -toAdd) end
                            end
                        end
                        break
                    end
                end
            end
        end

        ::continue::
    end
end

-- Move fluid products out of the machine --
function DA:drainSlotFluids(slot, net)
    local recipe = DA.getRecipe(slot.assemblerEnt)
    if recipe == nil then return end
    local products = {}
    for _, product in pairs(recipe.products) do
        if product.type == "fluid" then products[product.name] = true end
    end
    if next(products) == nil then return end
    local ent = slot.assemblerEnt
    -- Drain based on actual box CONTENT matching a recipe product, not the static
    -- prototype production_type. Some multi-fluidbox machines (e.g. Angel's Chemical
    -- Factory) dynamically route a product into a box the static prototype labels
    -- "input" when the recipe doesn't use that box as an ingredient slot - gating on
    -- prodType alone left that box's product never drained, silently filling it up
    -- until the machine reports full_output forever.
    for i = 1, FB.count(ent) do
        local fluid = FB.get(ent, i)
        if fluid ~= nil and fluid.amount > 0 and products[fluid.name] == true then
            local mode = DA.productMode(slot, fluid.name)
            local limit = mode == "overflow" and DA.productLimit(slot, fluid.name, recipe) or nil
            local excess = limit ~= nil and fluid.amount - math.max(0, limit - net:hasFluid(fluid.name)) or 0
            if excess > 0 and excess < fluid.amount then
                DA.countProduced(slot, fluid.name, excess)
                self:payVoid(excess / _mfNetworkConfig.fluidPerUnit)
                fluid.amount = fluid.amount - excess
                FB.set(ent, i, fluid)
                excess = 0
            end
            if mode == "void" or excess > 0 then
                DA.countProduced(slot, fluid.name, fluid.amount)
                self:payVoid(fluid.amount / _mfNetworkConfig.fluidPerUnit)
                FB.set(ent, i, nil)
            elseif mode ~= "internal" and net:canAcceptFluid(fluid.name, fluid.amount) then
                -- addFluid() may only take part of it if storage is nearly full;
                -- only clear/report what actually got transferred, keep the rest in the box.
                local added = net:addFluid(fluid.name, fluid.amount, fluid.temperature or 15)
                if added > 0 then
                    self.ent.force.get_fluid_production_statistics(self.ent.surface).on_flow(fluid.name, added)
                    DA.countProduced(slot, fluid.name, added)
                    fluid.amount = fluid.amount - added
                    FB.set(ent, i, fluid.amount > 0 and fluid or nil)
                end
            end
        end
    end
end

-- Pull the manually-selected fuel item from DataNetwork into the assembler's burner inventory --
function DA:processSlotFuel(slot, net)
    local burner = slot.assemblerEnt.burner
    if burner == nil or slot.fuelFilter == nil then return end

    local fuelInv = burner.inventory
    local current = fuelInv.get_item_count(slot.fuelFilter)
    local proto = prototypes.item[slot.fuelFilter]
    local target = proto and proto.stack_size or 50
    local needed = target - current
    if needed <= 0 then return end

    local toInsert = math.min(needed, net:hasItem(slot.fuelFilter), net:itemBudget())
    if toInsert <= 0 then return end

    local inserted = DA.pullItems(net, fuelInv, slot.fuelFilter, toInsert)
    if inserted > 0 and net.isBuffer ~= true then
        self.ent.force.get_item_production_statistics(self.ent.surface).on_flow(slot.fuelFilter, -inserted)
    end
end

-- Install an assembler from player cursor into a slot, or remove the existing one --
function DA:installAssembler(slotIndex, player)
    local slot = self.slots and self.slots[slotIndex]
    if slot == nil then return end

    if slot.assemblerEnt and slot.assemblerEnt.valid then
        self:takeOutMachines(slot, player)
        -- Fewer machines need fewer channels --
        CN.markDirty(self.ent.surface.index)
        return
    end

    -- Install: take assembler from player cursor
    local cursor = player.cursor_stack
    if cursor == nil or not cursor.valid_for_read then
        -- An empty hand on a planned slot cancels the plan --
        slot.plan = nil
        return
    end
    -- A planned slot: this machine brings its recipe and settings along --
    if slot.plan ~= nil and slot.plan.item == cursor.name and slot.plan.quality == cursor.quality.name then
        if self:createPlannedMachine(slot) then
            cursor.count = cursor.count - 1
            return
        end
    end
    if not DA.isAssemblerItem(cursor.name) then
        player.print({"gui-description.DAWrongAssembler"})
        return
    end

    local itemProto = prototypes.item[cursor.name]
    local entityName = itemProto and itemProto.place_result and itemProto.place_result.name
    if entityName == nil then return end

    if self.hiddenSurface == nil or not self.hiddenSurface.valid then
        self:createHiddenSurface()
    end

    local newEnt = self.hiddenSurface.create_entity{
        name = entityName,
        position = slot.position,
        force = self.ent.force,
        quality = cursor.quality,
        create_build_effect_smoke = false,
    }
    if newEnt then
        slot.plan = nil
        slot.assemblerItemName = cursor.name
        slot.assemblerEnt = newEnt
        cursor.count = cursor.count - 1
        -- More machines need more channels --
        CN.markDirty(self.ent.surface.index)
    end
end

-- Install or remove a module in a specific module slot of an assembler --
function DA:installModule(slotIndex, moduleSlotIndex, player)
    local slot = self.slots and self.slots[slotIndex]
    if slot == nil or slot.assemblerEnt == nil or not slot.assemblerEnt.valid then return end
    local modInv = DA.moduleInv(slot.assemblerEnt)
    if modInv == nil or moduleSlotIndex > #modInv then return end

    local existingStack = modInv[moduleSlotIndex]
    if existingStack and existingStack.valid_for_read then
        self:giveBack(player, existingStack.name, existingStack.count, existingStack.quality)
        existingStack.clear()
    end

    local cursor = player.cursor_stack
    if cursor and cursor.valid_for_read then
        local proto = prototypes.item[cursor.name]
        if proto and proto.type == "module" then
            local inserted = modInv.insert{name=cursor.name, count=1, quality=cursor.quality}
            if inserted > 0 then cursor.count = cursor.count - 1 end
        end
    else
        slot.plan = nil
    end
end

-- Returns true if the item places a machine a DA slot can run (crafting machine or lab) --
-- Move a slot to another position in the list (GUI arrows). The slot tables move as a whole,
-- machine, settings and sub-surface position included, so nothing is rebuilt; only the index
-- changes. Slots are processed in this order, so upper slots are served first.
function DA:moveSlot(from, to)
    local count = self:slotCount()
    if self.slots == nil or self.slots[from] == nil then return false end
    to = math.max(1, math.min(count, to))
    if to == from then return false end
    for i = 1, count do
        if self.slots[i] == nil then return false end
    end
    local slot = table.remove(self.slots, from)
    table.insert(self.slots, to, slot)
    for i = 1, count do self.slots[i].index = i end
    return true
end

function DA.isAssemblerItem(itemName)
    if itemName == nil then return false end
    local proto = prototypes.item[itemName]
    if proto == nil or proto.place_result == nil then return false end
    return proto.place_result.type == "assembling-machine"
        or proto.place_result.type == "furnace"
        or proto.place_result.type == "rocket-silo"
        or proto.place_result.type == "lab"
end

-- Is the given item a valid raw resource for this furnace (i.e. an ingredient of some
-- recipe in one of the furnace's crafting_categories)? The resource picker (D.A.ResourceFilter_)
-- has no elem_filters restriction (no built-in filter type covers "ingredient of category X"),
-- so without this check a player could pick an unsmeltable item (e.g. an already-smelted plate)
-- and the furnace would sit forever with "No Recipe" since Factorio never auto-detects a recipe
-- for it.
function DA.furnaceAcceptsResource(furnaceEnt, itemName)
    if itemName == nil then return false end
    local categories = furnaceEnt.prototype.crafting_categories
    if categories == nil then return false end
    for _, recipe in pairs(prototypes.recipe) do
        if Util.recipeInCategories(recipe, categories) then
            for _, ingredient in pairs(recipe.ingredients) do
                if ingredient.type == "item" and ingredient.name == itemName then
                    return true
                end
            end
        end
    end
    return false
end

-- Returns the first recipe (in one of the furnace's crafting_categories) that uses
-- itemName as an ingredient - used as a get_recipe() fallback, since Factorio only
-- reports a furnace's auto-detected recipe while it's actively holding/crafting that
-- item, not while it's idling empty.
function DA.furnaceRecipeForResource(furnaceEnt, itemName)
    if itemName == nil then return nil end
    local categories = furnaceEnt.prototype.crafting_categories
    if categories == nil then return nil end
    for _, recipe in pairs(prototypes.recipe) do
        if Util.recipeInCategories(recipe, categories) then
            for _, ingredient in pairs(recipe.ingredients) do
                if ingredient.type == "item" and ingredient.name == itemName then
                    return recipe
                end
            end
        end
    end
    return nil
end

-- Set Active --
function DA:setActive(set)
    self.active = set
    rendering_destroy(self.stateSprite)
    if set == true then
        self.stateSprite = rendering.draw_sprite{sprite="DataAssemblerSprite2", target=self.ent, surface=self.ent.surface, render_layer=131}
    else
        self.stateSprite = rendering.draw_sprite{sprite="DataAssemblerSprite1", target=self.ent, surface=self.ent.surface, render_layer=131}
    end
end

-- Old saves/blueprints stored the product icon as a plain item-name string. Normalize to
-- the {type=, name=} SignalID shape used by the "signal" choose-elem-button / elem_value.
-- Factorio's SignalID omits "type" for items (it defaults to "item" there), so fill it in.
function DA._normalizeProductIcon(icon)
    if type(icon) == "string" then return {type="item", name=icon} end
    if icon ~= nil and icon.type == nil then return {type="item", name=icon.name} end
    return icon
end

-- Set (or clear) the player-chosen icon shown on the DA entity in alt-mode --
-- The DA container itself has no recipe Factorio could show automatically (its crafting
-- happens on a hidden sub-surface), so this lets the player pick a representative item or
-- fluid icon (signal elem_type, filtered to item/fluid - see the D.A.ProductIcon button).
function DA:setProductIcon(signal)
    signal = DA._normalizeProductIcon(signal)
    self.productIcon = signal
    rendering_destroy(self.productSprite)
    self.productSprite = nil
    if signal == nil or signal.name == nil or self.ent == nil or not self.ent.valid then return end
    self.productSprite = rendering.draw_sprite{
        sprite = signal.type .. "/" .. signal.name,
        target = self.ent,
        surface = self.ent.surface,
        render_layer = 131,
        only_in_alt_mode = true,
    }
end

-- Validate on load: migrate old data, ensure slots exist --
function DA:validate()
    self.recipeTable = nil  -- sauberer Break: alte recipeTable verwerfen
    if self.slots == nil then self.slots = {} end
    for i = 1, self:slotCount() do
        if self.slots[i] == nil then
            self.slots[i] = DA.newSlot(i)
        end
    end
    for _, slot in pairs(self.slots) do
        if slot.assemblerEnt ~= nil and not slot.assemblerEnt.valid then
            slot.assemblerEnt = nil
            slot.assemblerItemName = nil
        end
        -- Migrate from the old single-scalar producedCount to a per-item/fluid breakdown
        if slot.producedCounts == nil then slot.producedCounts = {} end
        -- Products of removed mods --
        for _, list in pairs({slot.productModes or {}, slot.limits or {}}) do
            for name, _ in pairs(list) do
                if prototypes.item[name] == nil and prototypes.fluid[name] == nil then list[name] = nil end
            end
        end
    end
    if self.isLine then self:validateLine() end
end

-- Calculate units per minute for a slot --
function DA:getSlotUPM(slot)
    if slot.assemblerEnt == nil or not slot.assemblerEnt.valid then return 0 end
    local recipe = DA.getRecipe(slot.assemblerEnt)
    if recipe == nil or recipe.energy <= 0 then return 0 end
    local craftsPerMin = (slot.assemblerEnt.crafting_speed / recipe.energy) * 60
    local outputAmount = 1
    for _, product in pairs(recipe.products) do
        if product.type == "item" then
            outputAmount = product.amount or ((product.amount_min + product.amount_max) / 2)
            break
        end
    end
    return math.floor(craftsPerMin * outputAmount * 10) / 10
end

-- Productivity of a machine for a recipe: modules + recipe research, capped by the recipe --
local function productivity(ent, recipe)
    local forceRecipe = ent.force.recipes[recipe.name]
    local proto = prototypes.recipe[recipe.name]
    local bonus = ent.productivity_bonus + (forceRecipe ~= nil and forceRecipe.productivity_bonus or 0)
    return math.max(0, math.min(bonus, proto and proto.maximum_productivity or bonus))
end

-- Average amount of a product per craft: probability, random amount and productivity included --
local function averageAmount(product, bonus)
    local amount = product.amount or (((product.amount_min or 0) + (product.amount_max or 0)) / 2)
    local ignored = math.min(amount, product.ignored_by_productivity or 0)
    amount = amount + (product.extra_count_fraction or 0)
    local shared = product.shared_probability
    local chance = (product.independent_probability or 1) * (shared ~= nil and (shared.max or 1) - (shared.min or 0) or 1)
    return chance * (amount + bonus * (amount - ignored))
end

-- Compute the Input/Output breakdown for a slot: one entry per ingredient/product with a
-- theoretical rate per minute (same crafting_speed/recipe.energy methodology as getSlotUPM -
-- actual throughput can be lower if starved of ingredients/power/limit) plus, for inputs, the
-- amount currently sitting in the assembler's own input buffer (read live, nothing to persist),
-- and for outputs, the cumulative amount produced since the recipe/resource was last (re)set.
function DA:getSlotIOInfo(slot)
    local inputs, outputs = {}, {}
    if slot.assemblerEnt == nil or not slot.assemblerEnt.valid then return inputs, outputs end

    -- Lab: the packs of the current research with what sits in the lab, "produced" = packs fed --
    if slot.assemblerEnt.type == "lab" then
        local research = slot.assemblerEnt.force.current_research
        local inv = DA.inputInv(slot.assemblerEnt)
        -- research ingredients have no type field: they are always items --
        for _, ingredient in pairs(research and research.research_unit_ingredients or {}) do
            if ingredient.type == nil or ingredient.type == "item" then
                table.insert(inputs, {type="item", name=ingredient.name, rate=0, amount=inv and inv.get_item_count(ingredient.name) or 0})
            end
        end
        return inputs, outputs
    end
    local isFurnace = slot.assemblerEnt.type == "furnace"
    local recipe = DA.getRecipe(slot.assemblerEnt)
    if recipe == nil and isFurnace then
        -- Furnaces only report a recipe while actively holding/crafting a matching item -
        -- fall back to resolving it from the chosen raw resource (see DA.furnaceRecipeForResource).
        recipe = DA.furnaceRecipeForResource(slot.assemblerEnt, slot.resourceFilter)
    end

    local craftsPerMin = 0
    if recipe ~= nil and recipe.energy > 0 then
        craftsPerMin = (slot.assemblerEnt.crafting_speed / recipe.energy) * 60
    end

    -- Inputs --
    if isFurnace then
        if slot.resourceFilter ~= nil then
            local inputInv = DA.inputInv(slot.assemblerEnt)
            local buffer = inputInv and inputInv.get_item_count(slot.resourceFilter) or 0
            local rate, exact = 0, 0
            if recipe ~= nil then
                for _, ingredient in pairs(recipe.ingredients) do
                    if ingredient.type == "item" and ingredient.name == slot.resourceFilter then
                        exact = craftsPerMin * ingredient.amount
                        rate = math.floor(exact * 10) / 10
                        break
                    end
                end
            end
            table.insert(inputs, {type="item", name=slot.resourceFilter, rate=rate, exact=exact, amount=buffer})
        end
    elseif recipe ~= nil then
        local inputInv = DA.inputInv(slot.assemblerEnt)
        for _, ingredient in pairs(recipe.ingredients) do
            local exact = craftsPerMin * ingredient.amount
            local rate = math.floor(exact * 10) / 10
            if ingredient.type == "item" then
                local buffer = inputInv and inputInv.get_item_count(ingredient.name) or 0
                table.insert(inputs, {type="item", name=ingredient.name, rate=rate, exact=exact, amount=buffer})
            elseif ingredient.type == "fluid" then
                local buffer = slot.assemblerEnt.get_fluid_count(ingredient.name)
                table.insert(inputs, {type="fluid", name=ingredient.name, rate=rate, exact=exact, amount=buffer})
            end
        end
    end

    -- Outputs --
    if recipe ~= nil then
        local bonus = productivity(slot.assemblerEnt, recipe)
        for _, product in pairs(recipe.products) do
            local exact = craftsPerMin * averageAmount(product, bonus)
            local rate = math.floor(exact * 10) / 10
            local total = (slot.producedCounts and slot.producedCounts[product.name]) or 0
            table.insert(outputs, {type=product.type, name=product.name, rate=rate, exact=exact, amount=total})
        end
    end

    return inputs, outputs
end

-- Theoretical network traffic of the whole DA at full speed (items/s, fluids: fluidPerUnit = 1 item).
-- Products that other machines of this DA consume are routed internally and need no bandwidth;
-- the excess of an "internal only" slot never leaves the DA.
-- Return needIn, needOut, internal
function DA:networkDemand()
    local fluidPerUnit = _mfNetworkConfig.fluidPerUnit
    -- produced: may feed the other machines, direct: straight into the network --
    local produced, consumed, keepInside, direct = {}, {}, {}, 0
    for _, slot in pairs(self.slots or {}) do
        local inputs, outputs = self:getSlotIOInfo(slot)
        for _, info in pairs(inputs) do
            local key = info.type .. "/" .. info.name
            consumed[key] = (consumed[key] or 0) + info.rate / 60 / (info.type == "fluid" and fluidPerUnit or 1)
        end
        for _, info in pairs(outputs) do
            local key = info.type .. "/" .. info.name
            local rate = info.rate / 60 / (info.type == "fluid" and fluidPerUnit or 1)
            local mode = DA.productMode(slot, info.name)
            if mode == "network" then
                direct = direct + rate
            elseif mode ~= "void" then
                produced[key] = (produced[key] or 0) + rate
                if mode == "internal" then keepInside[key] = true end
            end
        end
    end
    local needIn, needOut, internal = 0, direct, 0
    for key, amount in pairs(consumed) do
        local inside = math.min(amount, produced[key] or 0)
        internal = internal + inside
        needIn = needIn + amount - inside
    end
    for key, amount in pairs(produced) do
        local excess = amount - math.min(amount, consumed[key] or 0)
        if keepInside[key] ~= true then needOut = needOut + excess end
    end
    return needIn, needOut, internal
end

-- Return the first cable tier (progression order) whose bandwidth covers the demand, and that bandwidth --
-- channels = channels the DA wants; a thin cable only carries one of them --
function DA.cableForDemand(demand, channels)
    for _, tier in ipairs(_mfNetworkConfig.cableTiers) do
        local bandwidth = tier.bandwidth * math.min(channels, tier.thin == true and 1 or tier.channels)
        if bandwidth >= demand then return tier, bandwidth end
    end
    return nil
end

-- Update the network I/O labels of the info frame --
function DA:updateNetworkIOLabels(GUITable)
    local labels = {"DA.IOTotal", "DA.IOInternal", "DA.IOChannels", "DA.IOCurrent", "DA.IOCable"}
    for _, name in pairs(labels) do
        if GUITable.vars[name] == nil or GUITable.vars[name].valid == false then return end
    end
    local needIn, needOut, internal = self:networkDemand()
    local demand = needIn + needOut
    local machines = CN.machineCount(self)
    local perChannel = _mfNetworkConfig.devices[self.ent.name].machinesPerChannel
    local channels = math.max(1, math.ceil(machines / perChannel))
    GUITable.vars["DA.IOTotal"].caption = {"gui-description.DANetIOTotal", Util.toRNumber(demand), Util.toRNumber(needIn), Util.toRNumber(needOut)}
    GUITable.vars["DA.IOInternal"].caption = {"gui-description.DANetIOInternal", Util.toRNumber(internal)}
    GUITable.vars["DA.IOChannels"].caption = {self.isLine and "gui-description.PLNetIOChannels" or "gui-description.DANetIOChannels", channels, machines, perChannel}
    -- Bandwidth of the current connection, with the Quatron level / research bonus of the AP --
    local state = CN.state(self)
    local current = 0
    if state ~= nil and state.online == true then
        current = (state.bandwidth or 0) * CN.apFactor(CN.getAP(state.ap))
    end
    local currentLabel = GUITable.vars["DA.IOCurrent"]
    currentLabel.caption = {"gui-description.DANetIOCurrent", Util.toRNumber(current)}
    currentLabel.style.font_color = current >= demand and _mfGreen or _mfRed
    local tier, bandwidth = DA.cableForDemand(demand, channels)
    if tier ~= nil then
        GUITable.vars["DA.IOCable"].caption = {"gui-description.DANetIOCable", Util.getLocEntityName(_mfNetworkConfig.cableName(tier.name, "neutral")), Util.toRNumber(bandwidth)}
    else
        GUITable.vars["DA.IOCable"].caption = {"gui-description.DANetIONoCable"}
    end
end

-- (Re)build the Input/Output column contents for a slot card - cheap enough to redo in full
-- every refresh since it's just a handful of labels, and the ingredient/product list itself
-- can change whenever the recipe or resource filter changes.
function DA:updateSlotIOColumns(GUITable, slot, slotIndex)
    local inputColumn = GUITable.vars["D.A.InputColumn_" .. slotIndex]
    local outputColumn = GUITable.vars["D.A.OutputColumn_" .. slotIndex]
    if inputColumn == nil or not inputColumn.valid or outputColumn == nil or not outputColumn.valid then return end

    inputColumn.clear()
    outputColumn.clear()

    local inputs, outputs = self:getSlotIOInfo(slot)

    if #inputs == 0 then
        GAPI.addLabel(GUITable, "", inputColumn, {"gui-description.Empty"}, _mfWhite)
    end
    for _, info in pairs(inputs) do
        local icon = "[" .. info.type .. "=" .. info.name .. "] "
        local label = GAPI.addLabel(GUITable, "", inputColumn, {"", icon, info.name, "\n", info.rate, "/min | Puffer: ", Util.toRNumber(info.amount)}, _mfWhite)
        label.style.single_line = false
    end

    if #outputs == 0 then
        GAPI.addLabel(GUITable, "", outputColumn, {"gui-description.Empty"}, _mfWhite)
    end
    for _, info in pairs(outputs) do
        local icon = "[" .. info.type .. "=" .. info.name .. "] "
        local label = GAPI.addLabel(GUITable, "", outputColumn, {"", icon, info.name, "\n", info.rate, "/min | Gesamt: ", Util.toRNumber(info.amount)}, _mfWhite)
        label.style.single_line = false
    end
end

-- Maps the real Factorio entity_status of a slot's hidden machine to a readable label/color.
-- This is what actually explains a stuck slot (full output tank, missing ingredient, etc.)
-- instead of just showing "Running" for anything that has a recipe and DA power.
local _mfSlotStatusMap = {
    [defines.entity_status.no_power] = {"No Power", _mfRed},
    [defines.entity_status.low_power] = {"Low Power", _mfYellow},
    [defines.entity_status.no_ingredients] = {"No Ingredients", _mfRed},
    [defines.entity_status.no_fuel] = {"No Fuel", _mfRed},
    [defines.entity_status.item_ingredient_shortage] = {"Missing Items", _mfYellow},
    [defines.entity_status.fluid_ingredient_shortage] = {"Missing Fluids", _mfYellow},
    [defines.entity_status.full_output] = {"Output Full", _mfRed},
    [defines.entity_status.full_burnt_result_output] = {"Ash Full", _mfRed},
    [defines.entity_status.no_input_fluid] = {"No Input Fluid", _mfRed},
    [defines.entity_status.low_input_fluid] = {"Low Input Fluid", _mfYellow},
    [defines.entity_status.missing_required_fluid] = {"Missing Fluid", _mfYellow},
    [defines.entity_status.disabled] = {"Disabled", _mfRed},
    [defines.entity_status.disabled_by_control_behavior] = {"Disabled", _mfRed},
    [defines.entity_status.disabled_by_script] = {"Disabled", _mfRed},
    [defines.entity_status.normal] = {"Idle", _mfWhite},
}

-- Get slot status text and color --
function DA:getSlotStatus(slot)
    if slot.assemblerEnt == nil or not slot.assemblerEnt.valid then
        if slot.plan ~= nil then return {"gui-description.DAPlanned"}, _mfYellow, {"gui-description.DAPlannedTT"} end
        return "No Assembler", _mfRed
    end
    if slot.assemblerEnt.type == "lab" then
        local research = slot.assemblerEnt.force.current_research
        if research == nil then return {"gui-description.DALabNoResearch"}, _mfYellow end
        local condition, value = self:unmetSurfaceCondition(nil, slot.assemblerEnt.prototype)
        if condition ~= nil then return {"gui-description.DAWrongSurface"}, _mfRed, DA.surfaceConditionText(condition, value) end
        if not self.active then return {"gui-description.Stopped"}, _mfRed end
        local mapped = _mfSlotStatusMap[slot.assemblerEnt.status]
        if mapped then return mapped[1], mapped[2] end
        return {"gui-description.DALabResearching", research.localised_name}, _mfGreen
    end
    local recipe = DA.getRecipe(slot.assemblerEnt)
    if recipe == nil and slot.assemblerEnt.type == "furnace" then
        recipe = DA.furnaceRecipeForResource(slot.assemblerEnt, slot.resourceFilter)
    end
    if recipe == nil then
        return "No Recipe", _mfYellow
    end
    local condition, value = self:unmetSurfaceCondition(recipe, slot.assemblerEnt.prototype)
    if condition ~= nil then
        return {"gui-description.DAWrongSurface"}, _mfRed, DA.surfaceConditionText(condition, value)
    end
    if not self.active then
        return {"gui-description.Stopped"}, _mfRed
    end
    -- Limit reached: DA is deliberately withholding new ingredients, not actually blocked
    if self:slotLimitReached(slot, recipe) then
        return "Limit Reached", _mfYellow
    end
    -- Process Line: the recipe forbids speed effects, the extra machines don't help --
    if slot.scale ~= nil and slot.scale < slot.count * 0.99 then
        return {"gui-description.PLNotScaled"}, _mfYellow, {"gui-description.PLNotScaledTT", string.format("%.1f", slot.scale), slot.count}
    end
    local mapped = _mfSlotStatusMap[slot.assemblerEnt.status]
    if mapped then
        return mapped[1], mapped[2]
    end
    return {"gui-description.Running"}, _mfGreen
end

-- Height of the scrolling columns: the centered window must leave the quickbar free on every --
-- resolution and interface scale (the player needs it to grab machines) --
function DA.contentHeight(MFPlayer)
    local player = MFPlayer ~= nil and MFPlayer.ent or nil
    if player == nil or player.valid == false then return 460 end
    return math.max(220, math.min(460, math.floor(player.display_resolution.height / player.display_scale) - 370))
end

-- Tooltip GUI --
function DA:getTooltipInfos(GUITable, mainFrame, justCreated)

    DN.addDataNetworkFrame(GUITable, mainFrame, self, justCreated)

    if justCreated == true then

        GUITable.vars.GUITitle.caption = {self.isLine and "entity-name.MFProcessLine" or "gui-description.DataAssembler"}
        GUITable.vars.DA = self

        local height = DA.contentHeight(GUITable.MFPlayer)

        -- Slots frame
        local slotsFrame = GAPI.addFrame(GUITable, "DASlotsFrame", mainFrame, "vertical", true)
        slotsFrame.style = "MFFrame1"
        slotsFrame.style.vertically_stretchable = true
        slotsFrame.style.left_padding = 3
        slotsFrame.style.right_padding = 3
        slotsFrame.style.left_margin = 3
        slotsFrame.style.right_margin = 3

        GAPI.addSubtitle(GUITable, "", slotsFrame, {self.isLine and "gui-description.PLStages" or "gui-description.Assembler"})

        local slotsScrollPane = GAPI.addScrollPane(GUITable, "", slotsFrame)
        slotsScrollPane.style.minimal_height = math.min(400, height)
        slotsScrollPane.style.maximal_height = height
        slotsScrollPane.style.minimal_width = 480
        slotsScrollPane.style.vertically_stretchable = true
        slotsScrollPane.style.bottom_margin = 3

        GAPI.addTable(GUITable, "DASlotsTable", slotsScrollPane, 1, true)

        -- Help frame
        local infoFrame = GAPI.addFrame(GUITable, "DAInfoFrame", mainFrame, "vertical", true)
        infoFrame.style = "MFFrame1"
        infoFrame.style.vertically_stretchable = true
        infoFrame.style.left_padding = 3
        infoFrame.style.right_padding = 3
        infoFrame.style.minimal_width = 200

        -- Tabs instead of one long column --
        local networkParent, infoParent = self:createTabs(GUITable, infoFrame, height)

        -- Display icon: player-chosen alt-mode icon shown above the DA entity
        GAPI.addSubtitle(GUITable, "", infoParent, {"gui-description.DisplayIcon"})
        local iconRow = GAPI.addFlow(GUITable, "", infoParent, "horizontal", false)
        GAPI.addLabel(GUITable, "", iconRow, "Icon: ", _mfWhite)
        local productIconFilter = GAPI.addFilter(GUITable, "D.A.ProductIcon", iconRow, "Icon shown above the DA in alt-mode", false, "signal", 32, {ID=self.entID})
        productIconFilter.elem_filters = {{filter="type", type="item"}, {filter="type", type="fluid", mode="or"}}
        if self.productIcon then productIconFilter.elem_value = DA._normalizeProductIcon(self.productIcon) end

        -- Network I/O: what the machines need at full speed and which cable carries it (cable mode) --
        if CN.legacy() == false then
            GAPI.addSubtitle(GUITable, "", networkParent, {"gui-description.DANetIO"})
            for _, name in pairs({"DA.IOTotal", "DA.IOInternal", "DA.IOChannels", "DA.IOCurrent", "DA.IOCable"}) do
                GAPI.addLabel(GUITable, name, networkParent, "", _mfOrange, {"gui-description.DANetIOTT"}, true).style.single_line = false
            end
        end

        -- Electricity section (saved for update path)
        GAPI.addSubtitle(GUITable, "", networkParent, {"gui-description.Energy"})
        GAPI.addLabel(GUITable, "DA.ElecLabel", networkParent, "", _mfOrange, nil, true)
        GAPI.addProgressBar(GUITable, "DA.ElecBar", networkParent, "", "", true, _mfGreen, 0, 180)
        GAPI.addLabel(GUITable, "DA.AccLabel", networkParent, "", _mfOrange, nil, true)
        GAPI.addProgressBar(GUITable, "DA.AccBar", networkParent, "", "", true, _mfGreen, 0, 180)

    end

    local slotsTable = GUITable.vars.DASlotsTable
    -- planRevision: machines of a blueprint plan arrived --
    local fullRebuild = justCreated or GUITable.vars.DADirty or GUITable.vars["DA.PlanRevision"] ~= self.planRevision
    GUITable.vars["DA.PlanRevision"] = self.planRevision
    GUITable.vars.DADirty = nil

    self:updateNetworkIOLabels(GUITable)
    self:updateBalance(GUITable)
    if self.isLine then self:updateBufferInfos(GUITable) end

    -- Always update electricity display (MF internal energy)
    local iec = self.MF and self.MF.internalEnergyObj
    local iecEnt = iec and iec.ent and iec.ent.valid and iec.ent
    local elecCharge = iecEnt and iecEnt.energy or 0
    local elecCap = iecEnt and iecEnt.electric_buffer_size or 1
    if GUITable.vars["DA.ElecLabel"] and GUITable.vars["DA.ElecLabel"].valid then
        GUITable.vars["DA.ElecLabel"].caption = "MF Internal: " .. Util.toRNumber(elecCharge) .. " J / " .. Util.toRNumber(elecCap) .. " J"
    end
    if GUITable.vars["DA.ElecBar"] and GUITable.vars["DA.ElecBar"].valid then
        GUITable.vars["DA.ElecBar"].value = elecCap > 0 and (elecCharge / elecCap) or 0
    end

    -- Always update the DA's own hidden accumulator display (powers the installed slots) --
    -- Cable mode: the machines hang on the electric pole that supplies the DA --
    local ps = self.powerSource
    local accCharge = ps and ps.valid and ps.energy or 0
    local accCap = ps and ps.valid and ps.electric_buffer_size or 1
    local linked = self.powerPole ~= nil and self.powerPole.valid
    if GUITable.vars["DA.AccLabel"] and GUITable.vars["DA.AccLabel"].valid then
        if CN.legacy() then
            GUITable.vars["DA.AccLabel"].caption = "DA Accumulator: " .. Util.toRNumber(accCharge) .. " J / " .. Util.toRNumber(accCap) .. " J"
        else
            GUITable.vars["DA.AccLabel"].caption = linked and {"gui-description.DAPowerLinked"} or {"gui-description.DAPowerNoPole"}
        end
    end
    if GUITable.vars["DA.AccBar"] and GUITable.vars["DA.AccBar"].valid then
        if CN.legacy() then
            GUITable.vars["DA.AccBar"].value = accCap > 0 and (accCharge / accCap) or 0
        else
            GUITable.vars["DA.AccBar"].value = linked and 1 or 0
        end
    end

    if fullRebuild then
        -- Full build: create all slot cards with buttons
        slotsTable.clear()
        for i = 1, self:slotCount() do
            -- Slots unlocked by the Pocket Expansion research --
            if self.slots ~= nil and self.slots[i] == nil then
                self.slots[i] = DA.newSlot(i)
            end
            local slot = self.slots and self.slots[i]
            if slot then self:createSlotCard(GUITable, slotsTable, slot, i) end
        end
    else
        -- Lightweight update: only refresh status labels and progress bars
        for i = 1, self:slotCount() do
            local slot = self.slots and self.slots[i]
            if slot then
                local labelKey = "D.A.StatusLabel_" .. i
                if GUITable.vars[labelKey] and GUITable.vars[labelKey].valid then
                    local status, color, tooltip = self:getSlotStatus(slot)
                    GUITable.vars[labelKey].caption = status
                    GUITable.vars[labelKey].style.font_color = color
                    GUITable.vars[labelKey].tooltip = tooltip or ""
                end
                self:updatePlanLabel(GUITable, slot, i)
                local barKey = "D.A.ProgressBar_" .. i
                if GUITable.vars[barKey] and GUITable.vars[barKey].valid then
                    local ent = slot.assemblerEnt
                    local progress = 0
                    if ent and ent.valid then
                        progress = (ent.type == "lab" and ent.force.research_progress or ent.crafting_progress) or 0
                    end
                    GUITable.vars[barKey].value = progress
                end
                self:updateSlotIOColumns(GUITable, slot, i)
            end
        end

    end

end

-- Create one slot card (assembler button + recipe filter + status + modules) --
function DA:createSlotCard(GUITable, parent, slot, slotIndex)

    local cardFrame = GAPI.addFrame(GUITable, "", parent, "horizontal")
    cardFrame.style.top_margin = 3
    cardFrame.style.bottom_margin = 3
    cardFrame.style.left_padding = 2
    cardFrame.style.right_padding = 2

    -- Order arrows: click = one step, shift-click = to the top / bottom --
    local moveFlow = GAPI.addFlow(GUITable, "", cardFrame, "vertical", false)
    moveFlow.style.vertical_spacing = 2
    GAPI.addButton(GUITable, "D.A.MoveUp_" .. slotIndex, moveFlow, "utility/hint_arrow_up", "utility/hint_arrow_up", {"gui-description.DAMoveUpTT"}, 24, false, slotIndex > 1, nil, nil, {ID=self.entID, slotIndex=slotIndex, dir=-1})
    GAPI.addButton(GUITable, "D.A.MoveDown_" .. slotIndex, moveFlow, "utility/hint_arrow_down", "utility/hint_arrow_down", {"gui-description.DAMoveDownTT"}, 24, false, slotIndex < self:slotCount(), nil, nil, {ID=self.entID, slotIndex=slotIndex, dir=1})

    -- Assembler button (click = install from cursor / remove existing)
    local hasAssembler = slot.assemblerEnt ~= nil and slot.assemblerEnt.valid
    local assemblerSprite = hasAssembler and ("item/" .. slot.assemblerItemName) or slot.plan and prototypes.item[slot.plan.item] and ("item/" .. slot.plan.item) or "utility/empty_module_slot"
    local assemblerTT = self.isLine and self:lineMachineTooltip(slot) or hasAssembler and {"", "[item=" .. slot.assemblerItemName .. "] ", slot.assemblerItemName, "\n(Click to remove)"} or slot.plan and {"gui-description.DAPlannedTT"} or "Click with assembler in hand to install"
    local assemblerBtn = GAPI.addButton(GUITable, "D.A.AssemblerSlotBtn_" .. slotIndex, cardFrame, assemblerSprite, assemblerSprite, assemblerTT, 50, false, true, self.isLine and slot.count or nil, hasAssembler and "MF_Fake_Button_Green" or "MF_Fake_Button_Red", {ID=self.entID, slotIndex=slotIndex})

    -- Info column
    local infoFlow = GAPI.addFlow(GUITable, "", cardFrame, "vertical", false)

    -- Recipe choose-elem-button (assembling-machine / rocket-silo), OR
    -- Resource choose-elem-button (furnace: no recipe picker needed, Factorio auto-detects
    -- the recipe from whatever raw resource item is fed in, same as vanilla furnace UX)
    local recipeRow = GAPI.addFlow(GUITable, "", infoFlow, "horizontal", false)
    recipeRow.style.vertical_align = "center"
    recipeRow.style.horizontally_stretchable = true
    local isFurnace = hasAssembler and slot.assemblerEnt.type == "furnace"
    local isLab = hasAssembler and slot.assemblerEnt.type == "lab"
    if isLab then
        -- Labs research whatever the force researches, no recipe to pick --
        local research = slot.assemblerEnt.force.current_research
        local caption = research and {"", "[technology=" .. research.name .. "] ", research.localised_name} or {"gui-description.DALabNoResearch"}
        GAPI.addLabel(GUITable, "", recipeRow, caption, research and _mfGreen or _mfYellow, {"gui-description.DALabTT"})
    elseif isFurnace then
        local resourceFilterName = "D.A.ResourceFilter_" .. slotIndex
        local resourceFilter = GAPI.addFilter(GUITable, resourceFilterName, recipeRow, "Select resource", false, "item", 32, {ID=self.entID, slotIndex=slotIndex})
        if slot.resourceFilter then resourceFilter.elem_value = slot.resourceFilter end
    else
        local recipe = hasAssembler and DA.getRecipe(slot.assemblerEnt)
        local recipeFilterName = "D.A.RecipeFilter_" .. slotIndex
        local recipeFilter = GAPI.addFilter(GUITable, recipeFilterName, recipeRow, "Select recipe", false, "recipe", 32, {ID=self.entID, slotIndex=slotIndex})
        recipeFilter.locked = not hasAssembler
        if recipe then recipeFilter.elem_value = recipe.name end
        if not hasAssembler and slot.plan and slot.plan.recipe and prototypes.recipe[slot.plan.recipe] then recipeFilter.elem_value = slot.plan.recipe end
        -- Only show recipes the player's force has unlocked, in categories this assembler can craft
        if hasAssembler then
            local cats = {}
            for cat, _ in pairs(slot.assemblerEnt.prototype.crafting_categories) do
                cats[#cats+1] = {filter="category", category=cat}
            end
            if #cats > 0 then
                -- NOTE: a single trailing "enabled" filter only ANDs with the last category
                -- (Factorio's "and" outranks "or" in elem_filters), so with >1 category some
                -- unresearched recipes from earlier categories can still show up. Attaching
                -- "enabled" to every category individually is the "correct" fix on paper, but
                -- in practice it makes the picker render broken numbered fallback tabs instead
                -- of real recipe groups — reverted 2026-07-11, do not reapply without confirming
                -- in-game first.
                cats[#cats+1] = {filter="enabled", enabled=true, mode="and"}
                recipeFilter.elem_filters = cats
            else
                recipeFilter.elem_filters = {{filter="enabled", enabled=true}}
            end
        end
    end

    -- Fuel choose-elem-button (only for burner-fueled assemblers, e.g. blast furnaces)
    local burnerProto = hasAssembler and slot.assemblerEnt.prototype.burner_prototype
    if burnerProto then
        local fuelFilterName = "D.A.FuelFilter_" .. slotIndex
        local fuelFilter = GAPI.addFilter(GUITable, fuelFilterName, recipeRow, "Select fuel", false, "item", 32, {ID=self.entID, slotIndex=slotIndex})
        if slot.fuelFilter then fuelFilter.elem_value = slot.fuelFilter end
        local fuelCats = {}
        for cat, _ in pairs(burnerProto.fuel_categories) do
            fuelCats[#fuelCats+1] = {filter="fuel-category", ["fuel-category"]=cat}
        end
        if #fuelCats > 0 then
            fuelCats[#fuelCats+1] = {filter="fuel", mode="and"}
            fuelFilter.elem_filters = fuelCats
        else
            fuelFilter.elem_filters = {{filter="fuel"}}
        end
    end

    -- Progress bar next to the recipe (saved for lightweight updates)
    if hasAssembler then
        local progress = isLab and (slot.assemblerEnt.force.research_progress or 0) or (slot.assemblerEnt.crafting_progress or 0)
        local barColor = self.active and _mfGreen or _mfRed
        local bar = GAPI.addProgressBar(GUITable, "D.A.ProgressBar_" .. slotIndex, recipeRow, "", "", true, barColor, progress)
        bar.style.horizontally_stretchable = true
        bar.style.minimal_width = 150
    end

    -- Status label (saved for lightweight updates)
    local status, color, tooltip = self:getSlotStatus(slot)
    GAPI.addLabel(GUITable, "D.A.StatusLabel_" .. slotIndex, infoFlow, status, color, tooltip, true)
    local planLabel = GAPI.addLabel(GUITable, "D.A.PlanLabel_" .. slotIndex, infoFlow, "", _mfYellow, {"gui-description.DAMissingTT"}, true)
    planLabel.style.single_line = false
    planLabel.style.maximal_width = 380
    self:updatePlanLabel(GUITable, slot, slotIndex)

    -- Input/Output breakdown, two columns (rebuilt on every refresh, see updateSlotIOColumns -
    -- the ingredient/product list itself can change whenever the recipe/resource changes)
    local ioRow = GAPI.addFlow(GUITable, "", infoFlow, "horizontal", false)
    local inputColumn = GAPI.addFlow(GUITable, "D.A.InputColumn_" .. slotIndex, ioRow, "vertical", true)
    inputColumn.style.minimal_width = 150
    local outputColumn = GAPI.addFlow(GUITable, "D.A.OutputColumn_" .. slotIndex, ioRow, "vertical", true)
    outputColumn.style.minimal_width = 150
    self:updateSlotIOColumns(GUITable, slot, slotIndex)

    -- Destination of every product --
    local recipe = DA.slotRecipePrototype(slot)
    for k, product in pairs(recipe and recipe.products or {}) do
        if product.type == "item" or product.type == "fluid" then
            local row = GAPI.addFlow(GUITable, "", infoFlow, "horizontal", false)
            row.style.vertical_align = "center"
            GAPI.addLabel(GUITable, "", row, {"", "[" .. product.type .. "=" .. product.name .. "] →"}, _mfWhite, {"gui-description.DAModeTT"})
            local items, selected = {}, 1
            local current = DA.productMode(slot, product.name)
            for index, mode in ipairs(DA.productModes) do
                items[index] = {"gui-description.DAMode-" .. mode}
                if current == mode then selected = index end
            end
            local tags = {ID=self.entID, slotIndex=slotIndex, product=product.name}
            local dropDown = GAPI.addDropDown(GUITable, "D.A.ProductMode_" .. slotIndex .. "_" .. k, row, items, selected, false, {"gui-description.DAModeTT"}, tags)
            dropDown.style.maximal_width = 240
            dropDown.style.width = 240
            -- Max, only for products that go into the network (see D.A.ProductMode_ in DA.interaction) --
            local maxFlow = GAPI.addFlow(GUITable, "MaxFlow", row, "horizontal", false)
            maxFlow.style.vertical_align = "center"
            maxFlow.visible = DA.modesWithLimit[current] == true
            GAPI.addLabel(GUITable, "", maxFlow, "Max: ", _mfWhite, {"gui-description.DAMaxTT"})
            local limit = DA.productLimit(slot, product.name, recipe)
            local limitField = GAPI.addTextField(GUITable, "D.A.LimitField_" .. slotIndex .. "_" .. k, maxFlow, limit and tostring(limit) or "", {"gui-description.DAMaxTT"}, false, true, false, false, false, tags)
            limitField.style.width = 70
        end
    end

    -- Module slots
    if hasAssembler then
        local modRow = GAPI.addFlow(GUITable, "", infoFlow, "horizontal", false)
        local modInv = DA.moduleInv(slot.assemblerEnt)
        if modInv then
            for mi = 1, #modInv do
                local stack = modInv[mi]
                local hasModule = stack.valid_for_read
                local modSprite = hasModule and ("item/" .. stack.name) or "utility/empty_module_slot"
                local modTT = self.isLine and {"gui-description.PLModuleTT", slot.count or 1, hasModule and stack.prototype.localised_name or "-"} or hasModule and {"", stack.name, "\n(Click to swap)"} or "Click with module in hand to install"
                GAPI.addButton(GUITable, "D.A.ModuleSlotBtn_" .. slotIndex .. "_" .. mi, modRow, modSprite, modSprite, modTT, 24, false, true, self.isLine and slot.count or nil, hasModule and "MF_Fake_Button_Green" or "MF_Fake_Button_Red", {ID=self.entID, slotIndex=slotIndex, moduleSlot=mi})
            end
        end
    end

end

-- Dummy: progress bars are rebuilt each tick by getTooltipInfos refresh --
function DA:updatePBars(GUIObj)
end

-- GUI Interaction --
function DA.interaction(event, MFPlayer)

    local function markDirtyAndUpdate()
        local tooltipGUI = MFPlayer.GUI[_mfGUIName.TooltipGUI]
        if tooltipGUI and tooltipGUI.vars then tooltipGUI.vars.DADirty = true end
        GUI.updateAllGUIs(true)
    end

    -- Assembler slot button: install or remove assembler
    if string.find(event.element.name, "D.A.AssemblerSlotBtn_", 1, true) then
        local objID = event.element.tags.ID
        local slotIndex = event.element.tags.slotIndex
        local obj = storage.dataAssemblerTable[objID]
        if valid(obj) == false then return end
        if obj.isLine then
            obj:lineMachineClicked(slotIndex, getPlayer(MFPlayer.name), event.shift == true)
        else
            obj:installAssembler(slotIndex, getPlayer(MFPlayer.name))
        end
        markDirtyAndUpdate()
        return
    end

    -- Order arrows: move the slot one step, with shift to the top / bottom --
    if string.find(event.element.name, "D.A.MoveUp_", 1, true) or string.find(event.element.name, "D.A.MoveDown_", 1, true) then
        local obj = storage.dataAssemblerTable[event.element.tags.ID]
        if valid(obj) == false then return end
        local from, dir = event.element.tags.slotIndex, event.element.tags.dir
        local to = event.shift and (dir < 0 and 1 or obj:slotCount()) or from + dir
        if obj:moveSlot(from, to) then markDirtyAndUpdate() end
        return
    end

    -- Module slot button: install or swap module
    if string.find(event.element.name, "D.A.ModuleSlotBtn_", 1, true) then
        local objID = event.element.tags.ID
        local slotIndex = event.element.tags.slotIndex
        local moduleSlot = event.element.tags.moduleSlot
        local obj = storage.dataAssemblerTable[objID]
        if valid(obj) == false then return end
        if obj.isLine then
            obj:lineModuleClicked(slotIndex, moduleSlot, getPlayer(MFPlayer.name))
        else
            obj:installModule(slotIndex, moduleSlot, getPlayer(MFPlayer.name))
        end
        markDirtyAndUpdate()
        return
    end

    -- Destination of a product (drop-down; a click on it also arrives here and changes nothing)
    if string.find(event.element.name, "D.A.ProductMode_", 1, true) then
        local obj = storage.dataAssemblerTable[event.element.tags.ID]
        if valid(obj) == false then return end
        local slot = obj.slots and obj.slots[event.element.tags.slotIndex]
        local mode = DA.productModes[event.element.selected_index]
        if slot == nil or mode == nil or DA.productMode(slot, event.element.tags.product) == mode then return end
        obj:setProductMode(slot, event.element.tags.product, mode)
        local maxFlow = event.element.parent["MaxFlow"]
        if maxFlow ~= nil then maxFlow.visible = DA.modesWithLimit[mode] == true end
        return
    end

    -- Process Line: buffer size per product
    if string.find(event.element.name, "D.A.BufferLimit", 1, true) then
        local obj = storage.dataAssemblerTable[event.element.tags.ID]
        if valid(obj) == false or obj.isLine ~= true then return end
        obj:setBufferLimit(tonumber(event.element.text))
        return
    end

    -- Limit textfield: Max of a product, immediately (no GUI rebuild while typing)
    if string.find(event.element.name, "D.A.LimitField_", 1, true) then
        local objID = event.element.tags.ID
        local slotIndex = event.element.tags.slotIndex
        local obj = storage.dataAssemblerTable[objID]
        if valid(obj) == false then return end
        local slot = obj.slots and obj.slots[slotIndex]
        if slot == nil then return end
        obj:setProductLimit(slot, event.element.tags.product, tonumber(event.element.text))
        return
    end

    -- Recipe filter (choose-elem-button): set recipe on hidden assembler
    if string.find(event.element.name, "D.A.RecipeFilter_", 1, true) then
        local objID = event.element.tags.ID
        local slotIndex = event.element.tags.slotIndex
        local obj = storage.dataAssemblerTable[objID]
        if valid(obj) == false then return end
        local slot = obj.slots and obj.slots[slotIndex]
        if slot == nil or slot.assemblerEnt == nil or not slot.assemblerEnt.valid then return end
        local recipeName = event.element.elem_value
        local condition, value = recipeName and obj:unmetSurfaceCondition(prototypes.recipe[recipeName])
        if condition ~= nil then
            -- Factorio's own picker would grey it out, the choose-elem-button can't filter it --
            local current = DA.getRecipe(slot.assemblerEnt)
            event.element.elem_value = current and current.name
            local player = event.player_index and game.get_player(event.player_index)
            if player then
                player.print({"gui-description.DARecipeWrongSurface", prototypes.recipe[recipeName].localised_name, DA.surfaceConditionText(condition, value)})
            end
            return
        end
        obj:setSlotRecipe(slot, recipeName, getPlayer(MFPlayer.name))
        if obj.isLine then obj:applyScale(slot) end
        markDirtyAndUpdate()
        return
    end

    -- Resource filter (choose-elem-button): set the raw resource a furnace slot should pull in
    if string.find(event.element.name, "D.A.ResourceFilter_", 1, true) then
        local objID = event.element.tags.ID
        local slotIndex = event.element.tags.slotIndex
        local obj = storage.dataAssemblerTable[objID]
        if valid(obj) == false then return end
        local slot = obj.slots and obj.slots[slotIndex]
        if slot == nil or slot.assemblerEnt == nil or not slot.assemblerEnt.valid then return end
        local chosen = event.element.elem_value
        if chosen ~= nil and not DA.furnaceAcceptsResource(slot.assemblerEnt, chosen) then
            -- Not a valid smelting ingredient for this furnace (e.g. player picked the
            -- finished plate instead of the raw ore) - reject it, the furnace would otherwise
            -- sit forever on "No Recipe" since Factorio never auto-detects a recipe for it.
            event.element.elem_value = slot.resourceFilter
            local player = event.player_index and game.get_player(event.player_index)
            if player then
                player.print({"", "[color=red]", chosen, " ist kein gültiges Schmelz-Material für diesen Ofen.[/color]"})
            end
            return
        end
        if slot.resourceFilter ~= chosen then obj:storeInventory(DA.inputInv(slot.assemblerEnt)) end
        slot.resourceFilter = chosen
        slot.producedCounts = {}
        markDirtyAndUpdate()
        return
    end

    -- Fuel filter (choose-elem-button): set the fuel item to pull from the DataNetwork
    if string.find(event.element.name, "D.A.FuelFilter_", 1, true) then
        local objID = event.element.tags.ID
        local slotIndex = event.element.tags.slotIndex
        local obj = storage.dataAssemblerTable[objID]
        if valid(obj) == false then return end
        local slot = obj.slots and obj.slots[slotIndex]
        if slot == nil or slot.assemblerEnt == nil or not slot.assemblerEnt.valid then return end
        slot.fuelFilter = event.element.elem_value
        return
    end

    -- Product icon filter (choose-elem-button): set the alt-mode icon shown above the DA
    if string.find(event.element.name, "D.A.ProductIcon", 1, true) then
        local objID = event.element.tags.ID
        local obj = storage.dataAssemblerTable[objID]
        if valid(obj) == false then return end
        obj:setProductIcon(event.element.elem_value)
        return
    end

end

-- Blueprint support --
function DA:settingsToBlueprintTags()
    local tags = {}
    local slotData = {}
    for i, slot in pairs(self.slots or {}) do
        if slot.assemblerItemName then
            -- A furnace finds its recipe itself (resourceFilter), set_recipe fails on it --
            local recipe = slot.assemblerEnt and slot.assemblerEnt.valid and slot.assemblerEnt.type ~= "furnace" and DA.getRecipe(slot.assemblerEnt)
            local modules, moduleQualities = {}, {}
            if slot.assemblerEnt and slot.assemblerEnt.valid then
                local modInv = DA.moduleInv(slot.assemblerEnt)
                if modInv then
                    for mi = 1, #modInv do
                        local stack = modInv[mi]
                        if stack.valid_for_read then
                            modules[mi] = stack.name
                            moduleQualities[mi] = stack.quality.name
                        end
                    end
                end
            end
            slotData[i] = {
                assemblerItemName = slot.assemblerItemName,
                recipe = recipe and recipe.name or nil,
                modules = modules,
                limit = slot.limit,
                limits = slot.limits,
                outputMode = slot.outputMode,
                productModes = slot.productModes,
                count = slot.count,
                quality = slot.assemblerEnt and slot.assemblerEnt.valid and slot.assemblerEnt.quality.name or nil,
                moduleQualities = moduleQualities,
                fuelFilter = slot.fuelFilter,
                resourceFilter = slot.resourceFilter,
            }
            -- Machines and modules that are still on their way belong to the blueprint too --
            if slot.plan ~= nil then
                if self.isLine then slotData[i].count = math.max(slot.count or 1, slot.plan.count) end
                for mi, module in pairs(slot.plan.modules) do
                    if modules[mi] == nil then modules[mi], moduleQualities[mi] = module.name, module.quality end
                end
            end
        elseif slot.plan ~= nil then
            slotData[i] = DA.planToTags(slot.plan)
        end
    end
    tags["daSlots"] = slotData
    tags["daProductIcon"] = self.productIcon
    tags["daBufferLimit"] = self.bufferLimit
    return tags
end

-- Product destinations and limits out of the blueprint data of a slot --
function DA.readProductModes(slot, slotData)
    if slotData.outputMode == "internal" then slot.outputMode = "internal" end
    for name, mode in pairs(slotData.productModes or {}) do
        if prototypes.item[name] ~= nil or prototypes.fluid[name] ~= nil then
            slot.productModes = slot.productModes or {}
            slot.productModes[name] = mode
        end
    end
    for name, limit in pairs(slotData.limits or {}) do
        if prototypes.item[name] ~= nil or prototypes.fluid[name] ~= nil then
            slot.limits = slot.limits or {}
            slot.limits[name] = limit
        end
    end
end

function DA:blueprintTagsToSettings(tags)
    local icon = DA._normalizeProductIcon(tags["daProductIcon"])
    if icon and icon.name and ((icon.type == "item" and prototypes.item[icon.name]) or (icon.type == "fluid" and prototypes.fluid[icon.name])) then
        self:setProductIcon(icon)
    end
    if tags["daSlots"] == nil then return end
    if self.hiddenSurface == nil or not self.hiddenSurface.valid then
        self:createHiddenSurface()
    end
    local player = self.player and game.players[self.player]
    self:slotsFromBlueprint(tags, player)
end
