-- GUN DECK TWINS (extends GD) --
-- Every turret on the Gun Deck has an invisible twin on the Mobile Factory (prototypes:
-- prototypes/entity/gun-deck-twins.lua). The game itself lets the twin aim and shoot, this script only
-- brings ammo, energy and settings to the twin and the kills back to the turret.
-- td.twin = LuaEntity, td.twinKills/td.twinDamage = already credited to the turret on the Gun Deck
--
-- Options per Mobile Factory: MF.gunDeckOptions = {mode="twins"|"classic", outside={[turret name]=true}}

local supplyTicks = 60     -- ammo for this many ticks of continuous fire is kept in the twin
local followTicks = 3      -- while driving the twins are moved every n ticks
local hullMargin = 1       -- distance between the hull and the twins on the outside

local infos = nil
local function twinInfos()
	if infos == nil then
		local modData = prototypes.mod_data["MFGunDeck"]
		infos = modData ~= nil and modData.data or {twins={}, outer={}, dangerousAmmo={}, dangerousTurrets={}}
	end
	return infos
end

-------------------------------------------------- Options --------------------------------------------------

function GD.options(MF)
	MF.gunDeckOptions = MF.gunDeckOptions or {mode="twins", outside={}}
	return MF.gunDeckOptions
end

-- Return true if the turret type always stands on the outside: limited firing arc --
function GD.hasFiringArc(name)
	local proto = prototypes.entity[name]
	local attack = proto and proto.attack_parameters
	return attack ~= nil and (attack.turn_range or 1) < 1 and (attack.turn_range or 1) > 0
end

function GD.setMode(MF, mode)
	GD.options(MF).mode = mode
	if mode ~= "twins" then GD.removeTwins(MF) end
end

-------------------------------------------------- Ammo --------------------------------------------------

local function ammoInventory(entity)
	return entity.type == "ammo-turret" and entity.get_inventory(defines.inventory.turret_ammo) or nil
end

-- Move up to count magazines from a stack into an inventory. A partly used magazine (always the top one) --
-- moves last and stays exact: changing the count of a stack would fill it up again --
local function moveAmmo(stack, target, count)
	count = math.min(count, stack.count)
	local ammo = stack.ammo
	local full = math.min(count, stack.count - 1)
	local moved = full > 0 and target.insert{name=stack.name, count=full, quality=stack.quality} or 0
	if moved == full and count > full then
		if target.insert{name=stack.name, count=1, quality=stack.quality, ammo=ammo} == 1 then
			stack.clear()
			return moved + 1
		end
	end
	if moved > 0 then
		stack.count = stack.count - moved
		stack.ammo = ammo
	end
	return moved
end

-- Give everything the twin holds back: to the item buffer of the miner, the turret or the Data Network --
local function emptyTwin(MF, td, buffer, turret)
	local twin = td.twin
	local inv = ammoInventory(twin)
	if inv ~= nil then
		local target = turret ~= nil and turret.valid and ammoInventory(turret) or nil
		for i = 1, #inv do
			local stack = inv[i]
			if stack.valid_for_read and buffer ~= nil and buffer.valid then moveAmmo(stack, buffer, stack.count) end
			if stack.valid_for_read and target ~= nil then moveAmmo(stack, target, stack.count) end
			if stack.valid_for_read then
				MF.dataNetwork:addItems(stack.name, stack.count, stack.quality.name)
				stack.clear()
			end
		end
	end
	if twin.electric_buffer_size ~= nil and twin.energy > 0 then
		EI.addEnergy(MF.internalEnergyObj, twin.energy)
		twin.energy = 0
	end
	if twin.type == "fluid-turret" then
		for name, amount in pairs(twin.get_fluid_contents()) do MF.dataNetwork:addFluid(name, amount) end
		twin.clear_fluid_inside()
	end
end

-- Remove the twin of a turret, turret = where its ammo goes (nil: Data Network) --
function GD.removeTwin(MF, td, buffer, turret)
	if td.twin ~= nil and td.twin.valid then
		if td.entity ~= nil and td.entity.valid then GD.creditTwin(td, false) end
		emptyTwin(MF, td, buffer, turret)
		td.twin.destroy()
	end
	td.twin = nil
	td.twinKills = nil
	td.twinDamage = nil
end

function GD.removeTwins(MF)
	if MF.gunDeck == nil then return end
	for _, td in pairs(MF.gunDeck.turrets) do
		if td.twin ~= nil then GD.removeTwin(MF, td, nil, td.entity) end
	end
end

-- Keep enough ammo in the twin. The stock stays small, everything else stays visible on the Gun Deck --
local function supplyAmmo(td, twin)
	local from, to = ammoInventory(td.entity), ammoInventory(twin)
	if from == nil or to == nil then return end
	for i = 1, #from do
		local stack = from[i]
		if stack.valid_for_read then
			local category = stack.prototype.ammo_category
			local speed = category ~= nil and twin.force.get_gun_speed_modifier(category.name) or 0
			local shots = supplyTicks * (1 + speed) / math.max(1, td.baseCooldown)
			local need = math.ceil(shots / math.max(1, stack.prototype.magazine_size or 1)) + 1
			local have = 0
			for j = 1, #to do if to[j].valid_for_read then have = have + to[j].count end end
			if have < need then moveAmmo(stack, to, need - have) end
			return
		end
	end
end

local function supplyEnergy(MF, twin)
	local missing = twin.electric_buffer_size - twin.energy
	if missing <= 0 then return end
	local amount = math.min(missing, EI.energy(MF.internalEnergyObj))
	if amount <= 0 then return end
	EI.removeEnergy(MF.internalEnergyObj, amount)
	twin.energy = twin.energy + amount
end

-- Flamethrowers: there are no pipes on the Gun Deck, the fluid with the most damage comes from the Data Network --
local function supplyFluid(MF, twin)
	local fluids = twin.prototype.attack_parameters.fluids
	if fluids == nil then return end
	local current, stored = next(twin.get_fluid_contents())
	local missing = 50 - (stored or 0)
	if missing < 5 then return end
	local best, bestDamage = nil, nil
	for _, fluid in pairs(fluids) do
		local name = type(fluid.type) == "string" and fluid.type or fluid.type.name
		local damage = fluid.damage_modifier or 1
		if (current == nil or current == name) and (best == nil or damage > bestDamage) and MF.dataNetwork:hasFluid(name) > 0 then
			best, bestDamage = name, damage
		end
	end
	if best == nil then return end
	local got = MF.dataNetwork:getFluid(best, missing)
	if got <= 0 then return end
	local inserted = twin.insert_fluid{name=best, amount=got}
	if inserted < got then MF.dataNetwork:addFluid(best, got - inserted) end
end

-------------------------------------------------- Settings and kills --------------------------------------------------

-- Priority list and "ignore unprioritised targets" as set in the window of the turret --
local function syncTargets(turret, twin)
	if twin.ignore_unprioritised_targets ~= turret.ignore_unprioritised_targets then
		twin.ignore_unprioritised_targets = turret.ignore_unprioritised_targets
	end
	local wanted, current = turret.priority_targets, twin.priority_targets
	local same = #wanted == #current
	for i = 1, #wanted do if same and wanted[i].name ~= current[i].name then same = false end end
	if same then return end
	for i = #current, 1, -1 do twin.set_priority_target(i, nil) end
	for i, target in ipairs(wanted) do twin.set_priority_target(i, target.name) end
end

-- Turret research works per turret name, copy the bonus of the original --
local function syncResearch(turret, twin)
	local bonus = GD.turretAttackBonus(turret.force, turret)
	if math.abs(turret.force.get_turret_attack_modifier(twin.name) - bonus) > 0.0001 then
		turret.force.set_turret_attack_modifier(twin.name, bonus)
	end
end

-- Add the kills and damage of the twin to the turret on the Gun Deck --
-- promote: let other mods replace the turret by a better one --
function GD.creditTwin(td, promote)
	local turret, twin = td.entity, td.twin
	local kills = twin.kills - (td.twinKills or 0)
	local damage = twin.damage_dealt - (td.twinDamage or 0)
	td.twinKills, td.twinDamage = twin.kills, twin.damage_dealt
	if damage > 0 then turret.damage_dealt = turret.damage_dealt + damage end
	if kills <= 0 then return end
	turret.kills = turret.kills + kills
	-- HeroTurretRedux promotes a turret when an entity dies by it, the twin is unknown to it --
	if promote == true and script.active_mods["HeroTurretRedux"] ~= nil then
		local total = turret.kills
		local dummy = turret.surface.create_entity{name="MFGunDeckKill", position=turret.position, force="enemy"}
		if dummy ~= nil then
			dummy.die(turret.force, turret)
			if dummy.valid then dummy.destroy() end
		end
		-- The dummy itself does not count --
		if turret.valid then turret.kills = total end
	end
end

-------------------------------------------------- Position --------------------------------------------------

-- Which twin prototype does this turret need and where does it stand? --
-- Returns name, outside, dangerous (its projectiles hit the Mobile Factory if it is in their way) --
local function twinKind(MF, td)
	local data = twinInfos()
	local name = td.entity.name
	local dangerous = data.dangerousTurrets[name] == true
	for _, entity in pairs({td.entity, td.twin}) do
		local inv = entity.valid and ammoInventory(entity) or nil
		for i = 1, inv ~= nil and #inv or 0 do
			if inv[i].valid_for_read and data.dangerousAmmo[inv[i].name] == true then dangerous = true end
		end
	end
	-- Limited firing arc: always outside, on the side it shoots at --
	if (td.turnRange or 1) <= 0.5 then return data.twins[name], true, dangerous end
	if dangerous and data.outer[name] ~= nil then return data.outer[name], true, true end
	return data.twins[name], (td.turnRange or 1) < 1 or GD.options(MF).outside[name] == true, dangerous
end

-- Place the twins around the Mobile Factory --
local function placeTwin(MF, td, position, orientation, distance)
	local twin = td.twin
	if td.twinOutside ~= true then
		twin.teleport(position)
		return
	end
	-- Turrets only know four directions: the position follows the direction the twin really has --
	twin.direction = math.floor(((td.gdDirection or 0) / 16 + orientation) % 1 * 4 + 0.5) % 4 * 4
	local angle = twin.direction / 16 * 2 * math.pi
	twin.teleport({position.x + distance * math.sin(angle), position.y - distance * math.cos(angle)})
end

local function hullDistance(MF)
	local box = MF.ent.prototype.collision_box
	local x = math.max(math.abs(box.left_top.x), math.abs(box.right_bottom.x))
	local y = math.max(math.abs(box.left_top.y), math.abs(box.right_bottom.y))
	return math.sqrt(x * x + y * y) + hullMargin
end

-- Called every tick: keep the twins on the driving Mobile Factory --
function GD.followTwins(MF)
	local deck = MF.gunDeck
	if deck == nil or deck.hasTwins ~= true or game.tick % followTicks ~= 0 then return end
	local position, orientation = MF.ent.position, MF.ent.orientation
	local moving = MF.ent.speed ~= 0
	if moving == deck.moving and deck.x == position.x and deck.y == position.y and deck.orientation == orientation then return end
	deck.x, deck.y, deck.orientation, deck.moving = position.x, position.y, orientation, moving
	local distance = hullDistance(MF)
	local surface = MF.ent.surface
	for _, td in pairs(deck.turrets) do
		if td.twin ~= nil and td.twin.valid and td.twin.surface == surface then
			placeTwin(MF, td, position, orientation, distance)
			-- The Mobile Factory would drive into its own projectiles --
			td.twin.disabled_by_script = td.twinDangerous == true and moving
		end
	end
end

-------------------------------------------------- Update --------------------------------------------------

-- Create or replace the twin if needed, return it (nil: this turret has none and uses the script combat) --
local function ensureTwin(MF, td)
	local name, outside, dangerous = twinKind(MF, td)
	if name == nil then return nil end
	local surface = MF.ent.surface
	local twin = td.twin
	if twin ~= nil and (twin.valid == false or twin.name ~= name or twin.surface ~= surface or twin.force ~= td.entity.force or twin.quality ~= td.entity.quality) then
		GD.removeTwin(MF, td, nil, td.entity)
		twin = nil
	end
	if twin ~= nil and td.twinOutside == outside and td.twinDangerous == dangerous then return twin end
	if twin == nil then
		twin = surface.create_entity{name=name, position=MF.ent.position, force=td.entity.force, quality=td.entity.quality, create_build_effect_smoke=false}
		if twin == nil then return nil end
		twin.destructible = false
		td.twin, td.twinKills, td.twinDamage = twin, 0, 0
	end
	td.twinOutside, td.twinDangerous = outside, dangerous
	placeTwin(MF, td, MF.ent.position, MF.ent.orientation, hullDistance(MF))
	twin.disabled_by_script = dangerous and MF.ent.speed ~= 0
	return twin
end

-- Called from GD.updateCombat. Turrets that got a twin are skipped by the script combat --
function GD.updateTwins(MF)
	local any = false
	local snapshot = {}
	for _, td in pairs(MF.gunDeck.turrets) do snapshot[#snapshot + 1] = td end
	for _, td in ipairs(snapshot) do
		if td.entity ~= nil and td.entity.valid then
			local twin = ensureTwin(MF, td)
			if twin ~= nil then
				any = true
				syncTargets(td.entity, twin)
				syncResearch(td.entity, twin)
				supplyAmmo(td, twin)
				if twin.electric_buffer_size ~= nil then supplyEnergy(MF, twin) end
				if twin.type == "fluid-turret" then supplyFluid(MF, twin) end
				-- Last: a promotion replaces the turret --
				GD.creditTwin(td, true)
			end
		end
	end
	MF.gunDeck.hasTwins = any
end

-- The Mobile Factory takes no damage from its own Gun Deck --
function GD.ignoreOwnDamage(event)
	if event.cause == nil or event.cause.valid == false or string.find(event.cause.name, "^MFGDO?%-") == nil then return end
	if string.find(event.entity.name, "MobileFactory$") == nil or event.entity.force ~= event.cause.force then return end
	event.entity.health = event.entity.health + event.final_damage_amount
end
