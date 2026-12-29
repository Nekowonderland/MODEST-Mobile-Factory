GD = GD or {}

-- Map the turret's own prototype type → internal turret type. Deliberately NOT based on
-- attack_parameters.type ("projectile"/"beam"/"stream"): that describes the attack's delivery
-- mechanism, not what it consumes. Some electric-turrets (e.g. modded shock turrets) fire an
-- actual projectile entity but still have no ammo item/inventory - they draw power from
-- attack_parameters.ammo_type directly, same as a beam-based laser-turret. entity.type
-- ("ammo-turret" vs "electric-turret") is what actually tells them apart.
local function getTurretType(entity, ap)
    if not ap then return nil end
    if entity.type == "ammo-turret" then return "bullet" end
    if entity.type == "electric-turret" then return "laser" end
    return nil
end

-- Every entity type that counts as a Gun Deck turret (registration, resync and count check).
GD.turretTypes = {"ammo-turret", "electric-turret", "fluid-turret", "artillery-turret", "turret"}

-- Ammo type of an ammo item as a turret sees it. LuaItemPrototype has no ammo_type field at
-- runtime (indexing it throws), only get_ammo_type(source).
local function getAmmoType(ammoProto)
    local ok, at = pcall(function() return ammoProto.get_ammo_type("turret") or ammoProto.get_ammo_type() end)
    return ok and at or nil
end

-- Base damage per shot from the ammo's instant action chain (sum of all damage effects, e.g.
-- physical + explosion). Returns nil for projectile ammo (damage lives in the projectile entity).
local function readAmmoDamageFromChain(ammoProto)
    local at = getAmmoType(ammoProto)
    if at == nil or at.action == nil then return nil end
    local total = 0
    for _, a in pairs(at.action) do
        for _, d in pairs(a.action_delivery or {}) do
            for _, eff in pairs(d.target_effects or {}) do
                if eff.type == "damage" and eff.damage then
                    total = total + (eff.damage.amount or 0) * (a.repeat_count or 1)
                end
            end
        end
    end
    return total > 0 and total or nil
end

-- Ammo category used for the force bonuses: the loaded stack's category, else the turret's first one.
local function ammoCategoryOf(stack, td)
    if stack and stack.valid_for_read then
        local proto = prototypes.item[stack.name]
        local at = proto and getAmmoType(proto)
        if at and at.category then return at.category end
    end
    return td.ammoCategory
end

-- Turret-attack research bonus ("turret-attack" effects are keyed by entity name). Range variants
-- of other mods (turret-range-research, LR_Turret_2: "<name>-ranged-N") often miss these effects,
-- so the entity behind the item that places the turret counts as well; the larger value wins.
function GD.turretAttackBonus(force, entity)
    local function get(name)
        local ok, v = pcall(function() return force.get_turret_attack_modifier(name) end)
        return ok and v or 0
    end
    local bonus = get(entity.name)
    local items = entity.prototype.items_to_place_this
    local item = items and items[1] and prototypes.item[items[1].name]
    local base = item and item.place_result
    if base and base.name ~= entity.name then bonus = math.max(bonus, get(base.name)) end
    return bonus
end

-- Resolve base damage for one bullet from the loaded ammo stack.
-- Priority: prototype action chain → _mfGunDeckAmmoDamage lookup → default 5
local function getBulletBaseDamage(stack)
    if not stack.valid_for_read then return 5 end
    local proto = prototypes.item[stack.name]
    if not proto then return 5 end
    local dmg = readAmmoDamageFromChain(proto)
    if dmg then return dmg end
    if _mfGunDeckAmmoDamage and _mfGunDeckAmmoDamage[stack.name] then
        return _mfGunDeckAmmoDamage[stack.name]
    end
    return 5
end

-- Read and cache combat stats from the entity's attack_parameters prototype.
-- turnRange is attack_parameters.turn_range as-is (0..1 fraction of a full circle spanning
-- the whole arc, e.g. 0.333 = 120°; default/missing = 1 = unrestricted, checked directly
-- against 1 in updateCombat, NOT clamped here - clamping it early would make the default
-- "no restriction" case indistinguishable from an actual 180° turret).
local function buildTurretStats(entity)
    local ap = entity.prototype.attack_parameters
    local turnRange = (ap and ap.turn_range) or 1
    if turnRange <= 0 then turnRange = 1 end
    return {
        range          = (ap and ap.range) or 18,
        baseCooldown   = (ap and ap.cooldown) or 20,
        turretType     = getTurretType(entity, ap),
        -- 2.x: attack_parameters.ammo_categories (list); ammo_category no longer exists --
        ammoCategory   = (ap and (ap.ammo_categories and ap.ammo_categories[1] or ap.ammo_category)) or nil,
        damageModifier = (ap and ap.damage_modifier) or 1,
        turnRange      = turnRange,
        gdDirection    = entity.direction or 0,
    }
end

-- atan2 via single-argument math.atan (portable across Lua versions - Factorio's embedded
-- Lua does not reliably expose math.atan2 as a separate global).
local function atan2(y, x)
    if x > 0 then return math.atan(y / x) end
    if x < 0 then
        if y >= 0 then return math.atan(y / x) + math.pi end
        return math.atan(y / x) - math.pi
    end
    if y > 0 then return math.pi / 2 end
    if y < 0 then return -math.pi / 2 end
    return 0
end

-- Absolute world orientation (Factorio convention: 0 = north, 0.25 = east, clockwise, 0..1)
-- from one position to another.
local function bearingTo(fromPos, toPos)
    local dx, dy = toPos.x - fromPos.x, toPos.y - fromPos.y
    if dx == 0 and dy == 0 then return 0 end
    return (atan2(dx, -dy) / (2 * math.pi)) % 1
end

-- A turret's Gun Deck placement direction is relative to the tank's hull, not the map -
-- the Gun Deck surface itself never rotates, only the tank does. So a turret's absolute
-- real-world facing is its own placement direction offset by however the tank is
-- currently oriented ("Fahrtrichtung des Panzers" = the Gun Deck's own "north").
local function turretFacing(td, tankOrientation)
    return ((td.gdDirection or 0) / 16 + tankOrientation) % 1
end

-- Smallest angular distance between two absolute orientations, as a 0..0.5 fraction.
local function orientationDelta(a, b)
    return math.abs((a - b + 0.5) % 1 - 0.5)
end

-- Point at the given absolute orientation and distance from {0,0} (debug drawing only).
local function orientationToOffset(orientationFrac, distance)
    local rad = orientationFrac * 2 * math.pi
    return {x = distance * math.sin(rad), y = -distance * math.cos(rad)}
end

-- Register a turret placed on the Gun Deck surface
function GD.registerTurret(MF, entity)
    if MF.gunDeck == nil then MF.gunDeck = {turrets = {}} end
    local stats = buildTurretStats(entity)
    stats.entity     = entity
    stats.relX       = entity.position.x
    stats.relY       = entity.position.y
    stats.accumulator = 0
    stats.shotsFired  = 0
    MF.gunDeck.turrets[entity.unit_number] = stats
end

-- Called from MF:construct() to sync gunDeck with what's on gdS.
-- Preserves accumulator/shotsFired for known turrets; fresh entry for new ones.
function GD.reconstruct(MF)
    if MF.gdS == nil or not MF.gdS.valid then return end
    local old = (MF.gunDeck and MF.gunDeck.turrets) or {}
    MF.gunDeck = {turrets = {}, hasTwins = MF.gunDeck and MF.gunDeck.hasTwins}
    for _, entity in pairs(MF.gdS.find_entities_filtered{type = GD.turretTypes}) do
        do
            local prev = old[entity.unit_number]
            if prev then
                local stats = buildTurretStats(entity)
                prev.entity         = entity
                prev.range          = stats.range
                prev.baseCooldown   = stats.baseCooldown
                prev.turretType     = stats.turretType
                prev.ammoCategory   = stats.ammoCategory
                prev.damageModifier = stats.damageModifier
                prev.turnRange      = stats.turnRange
                prev.gdDirection    = stats.gdDirection
                MF.gunDeck.turrets[entity.unit_number] = prev
            else
                GD.registerTurret(MF, entity)
            end
        end
    end
    -- Turrets that are gone (replaced by other mods): the ammo of their twin goes to the new turret --
    for unitNumber, td in pairs(old) do
        if MF.gunDeck.turrets[unitNumber] == nil and td.twin ~= nil then
            local successor = nil
            for _, new in pairs(MF.gunDeck.turrets) do
                if new.relX == td.relX and new.relY == td.relY then successor = new.entity break end
            end
            GD.removeTwin(MF, td, nil, successor)
        end
    end
end

-- Resync when the deck no longer matches the table: turrets replaced by other mods without a
-- build event (LR_Turret_2 swaps to its range variants with raise_built=false, also right inside
-- its own on_built handler, before Mobile Factory sees the new turret) or invalid entries.
function GD.checkSync(MF)
    if MF.gdS == nil or not MF.gdS.valid then return end
    local known, stale = 0, false
    for _, td in pairs((MF.gunDeck and MF.gunDeck.turrets) or {}) do
        known = known + 1
        if td.entity == nil or not td.entity.valid then stale = true end
    end
    if stale or known ~= MF.gdS.count_entities_filtered{type = GD.turretTypes} then
        GD.reconstruct(MF)
    end
end

-- Unregister a turret removed from the Gun Deck surface
-- buffer: items the player or robot gets, takes the ammo of the twin (else it goes to the Data Network)
function GD.unregisterTurret(MF, unitNumber, buffer)
    if MF.gunDeck == nil then return end
    local td = MF.gunDeck.turrets[unitNumber]
    if td ~= nil and td.twin ~= nil then GD.removeTwin(MF, td, buffer) end
    MF.gunDeck.turrets[unitNumber] = nil
end

local function fireBullet(MF, surface, target, damage, dealer)
    if not target.valid then return false end
    local targetPos = target.position
    -- The game credits damage and kills to the dealer itself --
    target.damage(damage, getForce(MF.player), "physical", nil, dealer)
    surface.create_entity{name="explosion-hit", position=targetPos}
    return true
end

local function fireLaser(MF, surface, target, energyCost, damage, dealer, damageType)
    if not target.valid then return false end
    if EI.energy(MF.internalEnergyObj) < energyCost then return false end
    EI.removeEnergy(MF.internalEnergyObj, energyCost)
    local targetPos = target.position
    target.damage(damage, getForce(MF.player), damageType or "laser", nil, dealer)
    surface.create_entity{name="explosion-hit", position=targetPos}
    return true
end

-- Debug: enemyCount -1 = still accumulating, 0 = ready/no enemies, >0 = firing
-- lineIdx 0-based: each turret gets its own row above the tank
local function drawDebug(surface, tankPos, td, tankHalfSize, enemyCount, lineIdx, tankOrientation)
    local circleColor = enemyCount > 0  and {r=1,   g=0,   b=0,   a=0.8}
                     or enemyCount == 0 and {r=1,   g=0.6, b=0,   a=0.5}
                     or                    {r=0.5, g=0.5, b=0.5, a=0.4}
    local radius = td.range + tankHalfSize
    rendering.draw_circle{
        surface      = surface,
        target       = tankPos,
        radius       = radius,
        color        = circleColor,
        width        = 2,
        time_to_live = _eventTick30 + 5,
    }
    -- Turrets with a restricted firing arc: draw the two arc edges as lines so the range
    -- circle above doesn't falsely suggest 360° coverage.
    if td.turnRange < 1 then
        local facing  = turretFacing(td, tankOrientation)
        local halfArc = math.min(td.turnRange, 0.5) / 2
        for _, edge in ipairs({facing - halfArc, facing + halfArc}) do
            local off = orientationToOffset(edge % 1, radius)
            rendering.draw_line{
                surface      = surface,
                from         = tankPos,
                to           = {x = tankPos.x + off.x, y = tankPos.y + off.y},
                color        = circleColor,
                width        = 2,
                time_to_live = _eventTick30 + 5,
            }
        end
    end
    local inv = td.turretType == "bullet" and td.entity.get_inventory(defines.inventory.turret_ammo) or nil
    local ammoStr = inv and tostring(inv.get_item_count()) or "n/a"
    local statusStr
    if enemyCount == -1 then
        statusStr = "accu:" .. math.floor(td.accumulator or 0) .. "/" .. math.floor(td.baseCooldown)
    elseif enemyCount == 0 then
        statusStr = "READY"
    else
        statusStr = "FIRE×" .. enemyCount
    end
    local name = td.entity.name:gsub("hero%-turret%-%d+%-for%-", ""):sub(1, 16)
    rendering.draw_text{
        surface      = surface,
        target       = {x = tankPos.x, y = tankPos.y - 5 - lineIdx * 1.1},
        text         = "[GD:" .. name .. "] " .. statusStr .. "  ammo:" .. ammoStr .. "  sf:" .. (td.shotsFired or 0),
        color        = {r=1, g=1, b=0},
        scale        = 0.9,
        time_to_live = _eventTick30 + 5,
        alignment    = "center",
    }
end

-- Enemy types every turret shoots at. Other types (e.g. the demolishers of Vulcanus, "segmented-unit")
-- are only engaged by turrets that have them on their priority list.
GD.targetTypes = {"unit", "spider-unit", "turret", "unit-spawner"}
local defaultTargetType = {}
for _, targetType in pairs(GD.targetTypes) do defaultTargetType[targetType] = true end

-- Read the priority list and the "ignore unprioritised targets" option from the turret itself.
-- They are set in the normal turret window, so copy/paste and blueprints work as usual.
-- Returns ranks[enemy name] = position in the list, the ignore option and the target types.
local function targetSettings(entity)
    local ranks, types, known = {}, nil, nil
    for rank, proto in ipairs(entity.priority_targets) do
        ranks[proto.name] = ranks[proto.name] or rank
        if defaultTargetType[proto.type] ~= true and (known == nil or known[proto.type] ~= true) then
            if types == nil then
                types, known = {}, {}
                for _, targetType in ipairs(GD.targetTypes) do types[#types + 1] = targetType end
            end
            types[#types + 1] = proto.type
            known[proto.type] = true
        end
    end
    return ranks, entity.ignore_unprioritised_targets == true, types or GD.targetTypes
end

-- Enemies around the tank with name and distance, nearest first. cache lives for one combat update: turrets
-- with the same range and target types share one search.
local function findEnemies(cache, surface, tankPos, radius, types, enemyForces)
    local key = radius .. "|" .. table.concat(types, ",")
    if cache[key] ~= nil then return cache[key] end
    local list = {}
    for _, e in pairs(surface.find_entities_filtered{position = tankPos, radius = radius, type = types, force = enemyForces}) do
        local pos = e.position
        local dx, dy = pos.x - tankPos.x, pos.y - tankPos.y
        list[#list + 1] = {entity = e, name = e.name, type = e.type, position = pos, distance = dx * dx + dy * dy}
    end
    table.sort(list, function(a, b) return a.distance < b.distance end)
    cache[key] = list
    return list
end

-- Keep the enemies this turret may shoot at: prioritised ones, and the others unless the turret
-- ignores them. Types beyond GD.targetTypes only count when the enemy itself is on the list.
local function allowedTargets(enemies, ranks, ignoreOthers)
    -- No settings on this turret: everything found is allowed (only GD.targetTypes were searched) --
    if ignoreOthers == false and next(ranks) == nil then return enemies end
    local list = {}
    for _, enemy in ipairs(enemies) do
        if ranks[enemy.name] ~= nil or (ignoreOthers == false and defaultTargetType[enemy.type] == true) then
            list[#list + 1] = enemy
        end
    end
    return list
end

-- Best target: position in the priority list first, then distance (enemies are sorted by it).
-- nil if none is left.
local function bestTarget(enemies, ranks)
    local noRanks = next(ranks) == nil
    local best, bestRank = nil, nil
    for _, enemy in ipairs(enemies) do
        local rank = ranks[enemy.name] or math.huge
        if (best == nil or rank < bestRank) and enemy.entity.valid then
            best, bestRank = enemy.entity, rank
            if noRanks or rank == 1 then break end
        end
    end
    return best
end

-- Called every _eventTick30 ticks from MF:update, the script combat only fires when the tank is stationary
function GD.updateCombat(MF)
    if MF.ent == nil or not MF.ent.valid then return end
    GD.checkSync(MF)
    if MF.gunDeck == nil or not next(MF.gunDeck.turrets) then return end
    -- Invisible twins on the Mobile Factory do the shooting (gun-deck-twins.lua). The script combat
    -- below is only used in the classic mode and for turrets without a twin
    if GD.options(MF).mode == "twins" then GD.updateTwins(MF) end
    if MF.ent.speed ~= 0 then return end

    local surface = MF.ent.surface
    local tankPos = MF.ent.position
    local force   = getForce(MF.player)

    local enemyForces = {}
    for _, f in pairs(game.forces) do
        if force.is_enemy(f) then
            enemyForces[#enemyForces + 1] = f.name
        end
    end

    local mfp = getMFPlayer(MF.player)
    local debugEnabled = mfp and mfp.varTable and mfp.varTable.gunDeckDebug

    local pbox = MF.ent.prototype.selection_box
    local tankHalfSize = math.max(
        math.abs(pbox.left_top.x), math.abs(pbox.right_bottom.x),
        math.abs(pbox.left_top.y), math.abs(pbox.right_bottom.y)
    )

    -- Snapshot the turret list before iterating: firing can trigger mods like
    -- HeroTurretRedux to promote/replace a turret entity synchronously (inside
    -- target.damage()), which registers a new key in MF.gunDeck.turrets. Mutating
    -- that table while pairs() is still traversing it is undefined behavior in
    -- Lua and causes "invalid key to 'next'". Iterating a plain snapshot array
    -- instead decouples the traversal from concurrent register/unregister calls.
    local turretSnapshot = {}
    for unitNum, td in pairs(MF.gunDeck.turrets) do
        turretSnapshot[#turretSnapshot + 1] = {unitNum, td}
    end

    local debugLine = 0
    local enemyCache = {}
    for _, entry in ipairs(turretSnapshot) do
        local unitNum, td = entry[1], entry[2]
        if td.entity == nil or not td.entity.valid then
            GD.removeTwin(MF, td)
            MF.gunDeck.turrets[unitNum] = nil
        elseif td.twin ~= nil then
            if debugEnabled and td.twin.valid then
                drawDebug(surface, td.twin.position, td, 0, td.twin.shooting_target ~= nil and 1 or 0, debugLine, MF.ent.orientation)
                debugLine = debugLine + 1
            end
        elseif td.turretType ~= nil then
            td.accumulator = (td.accumulator or 0) + _eventTick30
            -- Turrets registered before turnRange/gdDirection existed (older save, not yet
            -- through GD.reconstruct) won't have these fields on td - default them here so
            -- they behave as unrestricted/north-facing until the next reconstruct syncs them.
            td.turnRange   = td.turnRange or 1
            td.gdDirection = td.gdDirection or 0

            -- Ammo category of the loaded ammo (bullet turrets) or of the turret itself --
            local firstStack = nil
            if td.turretType == "bullet" then
                local inv = td.entity.get_inventory(defines.inventory.turret_ammo)
                if inv then
                    for i = 1, #inv do
                        if inv[i].valid_for_read then firstStack = inv[i] break end
                    end
                end
            end
            local category = ammoCategoryOf(firstStack, td)

            -- Effective cooldown: base reduced by force gun-speed research bonus
            local speedBonus = category and force.get_gun_speed_modifier(category) or 0
            local effectiveCooldown = math.max(1, td.baseCooldown / (1 + speedBonus))

            -- Effective damage multiplier: turret modifier × ammo-damage research × turret-attack research
            local dmgBonus = category and force.get_ammo_damage_modifier(category) or 0
            local damageMod = td.damageModifier * (1 + dmgBonus) * (1 + GD.turretAttackBonus(force, td.entity))

            -- Only search for enemies once we have enough accumulated ticks to fire
            if td.accumulator < effectiveCooldown then
                if debugEnabled then drawDebug(surface, tankPos, td, tankHalfSize, -1, debugLine, MF.ent.orientation) end
            else
                local ranks, ignoreOthers, types = targetSettings(td.entity)
                local enemies = allowedTargets(
                    findEnemies(enemyCache, surface, tankPos, td.range + tankHalfSize, types, enemyForces),
                    ranks, ignoreOthers)

                -- Turrets with a restricted firing arc (turn_range < 1, e.g. the Heavy
                -- Shotgun Turret's 120° = 0.333) don't rotate to track targets on the Gun
                -- Deck - only enemies already within the arc, relative to the tank's
                -- current heading, are engageable. turn_range == 1 (default/unset) means
                -- no restriction at all, so it skips this filter entirely.
                if td.turnRange < 1 and #enemies > 0 then
                    -- Same clamp the game itself applies: arcs above 180° behave like 180°.
                    local halfArc = math.min(td.turnRange, 0.5) / 2
                    local facing = turretFacing(td, MF.ent.orientation)
                    local inArc = {}
                    for _, e in pairs(enemies) do
                        if orientationDelta(bearingTo(tankPos, e.position), facing) <= halfArc then
                            inArc[#inArc + 1] = e
                        end
                    end
                    enemies = inArc
                end

                if debugEnabled then drawDebug(surface, tankPos, td, tankHalfSize, #enemies, debugLine, MF.ent.orientation) end

                if #enemies > 0 then
                    -- Fire once per cooldown period until accumulator is drained or firing fails
                    local target = nil
                    while td.accumulator >= effectiveCooldown do
                        -- Keep the target until it is dead, then take the next one --
                        if target == nil or not target.valid then target = bestTarget(enemies, ranks) end
                        if target == nil then break end
                        if not td.entity.valid then break end  -- guard: turret was promoted mid-loop

                        local fired = false
                        local dealer = td.entity  -- credited for kills → HeroTurretRedux promotion

                        if td.turretType == "bullet" then
                            local inv = td.entity.get_inventory(defines.inventory.turret_ammo)
                            if not inv or inv.is_empty() then break end
                            for i = 1, #inv do
                                local stack = inv[i]
                                if stack.valid_for_read and stack.count > 0 then
                                    local dmg = getBulletBaseDamage(stack) * damageMod
                                    fired = fireBullet(MF, surface, target, dmg, dealer)
                                    -- promotion inside fireBullet destroys td.entity synchronously
                                    if not td.entity.valid then break end
                                    if fired then
                                        local proto = prototypes.item[stack.name]
                                        local magSize = (proto and proto.magazine_size) or 1
                                        td.shotsFired = (td.shotsFired or 0) + 1
                                        if td.shotsFired >= magSize then
                                            td.shotsFired = 0
                                            stack.count = stack.count - 1
                                        end
                                    end
                                    break
                                end
                            end

                        elseif td.turretType == "laser" then
                            local ap = td.entity.prototype.attack_parameters
                            local energyCost = (ap and ap.ammo_type and ap.ammo_type.energy_consumption) or 800000
                            local cfg = _mfGunDeckTurretConfigs and _mfGunDeckTurretConfigs[td.entity.name]
                            local dmg = ((cfg and cfg.damagePerShot) or 30) * damageMod
                            local damageType = cfg and cfg.damageType
                            fired = fireLaser(MF, surface, target, energyCost, dmg, dealer, damageType)
                        end

                        if fired then
                            td.accumulator = td.accumulator - effectiveCooldown
                        else
                            break
                        end
                    end
                else
                    -- No enemies: cap accumulator to avoid unlimited build-up while waiting
                    td.accumulator = math.min(td.accumulator, effectiveCooldown * 2)
                end
            end
            debugLine = debugLine + 1
        end
    end
end
