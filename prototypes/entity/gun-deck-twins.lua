-- GUN DECK TWINS --
-- Every turret on the Gun Deck gets an invisible twin that stands on the Mobile Factory and does the
-- real shooting (scripts/objects/gun-deck-twins.lua). The twins are copies of all placeable turrets of
-- all mods, so this file must run last (hidden dependencies in info.json). A turret without a twin
-- falls back to the script combat (scripts/objects/gun-deck.lua).

local prefix = "MFGD-"        -- twin with the firing arc of the original
local outerPrefix = "MFGDO-"  -- all-round turret with an arc of 180°, for ammo that could hit the Mobile Factory

local empty = {filename="__core__/graphics/empty.png", priority="low", width=1, height=1, direction_count=1, frame_count=1, line_length=1}

---------------------------------------- Ammo that hits everything in its way ----------------------------------------

-- Projectiles that collide with entities of their own force on the way --
local function isDangerousProjectile(name)
	local projectile = data.raw.projectile[name]
	if projectile == nil then return false end
	if projectile.force_condition ~= nil and projectile.force_condition ~= "all" and projectile.force_condition ~= "same" and projectile.force_condition ~= "friend" then return false end
	local box = projectile.collision_box
	if box == nil then return false end
	local x1, x2 = box[1] or box.left_top, box[2] or box.right_bottom
	return (x2[1] or x2.x) > (x1[1] or x1.x) and (x2[2] or x2.y) > (x1[2] or x1.y)
end

-- Look for such projectiles and piercing lines (railgun) inside an ammo type or trigger --
local function isDangerous(trigger)
	if type(trigger) ~= "table" then return false end
	if trigger.type == "projectile" and trigger.projectile ~= nil and isDangerousProjectile(trigger.projectile) then return true end
	if trigger.type == "line" then return true end
	for key, value in pairs(trigger) do
		-- What happens at the target (final explosions, clouds) is not on the way, but shotgun shells --
		-- create their pellets in the target effects of an instant delivery --
		if type(value) == "table" and key ~= "source_effects" and isDangerous(value) then return true end
	end
	return false
end

local dangerousAmmo, dangerousCategories = {}, {}
for name, ammo in pairs(data.raw.ammo) do
	if isDangerous(ammo.ammo_type) then
		dangerousAmmo[name] = true
		if ammo.ammo_category ~= nil then dangerousCategories[ammo.ammo_category] = true end
	end
end

---------------------------------------- Twins ----------------------------------------

-- Turrets the player can build --
local placeable = {}
for _, itemType in pairs({"item", "item-with-entity-data"}) do
	for _, item in pairs(data.raw[itemType] or {}) do
		if item.place_result ~= nil then placeable[item.place_result] = true end
	end
end

local function makeTwin(turret, name)
	local twin = table.deepcopy(turret)
	twin.name = name
	twin.localised_name = turret.localised_name or {"entity-name." .. turret.name}
	twin.localised_description = nil
	twin.hidden = true
	twin.hidden_in_factoriopedia = true
	-- Nothing collides with it, nobody can select, mine or build it --
	twin.flags = {"placeable-off-grid", "not-on-map", "not-blueprintable", "not-deconstructable", "not-upgradable", "not-rotatable", "no-automated-item-insertion", "no-automated-item-removal", "not-in-made-in", "hide-alt-info", "not-repairable"}
	twin.collision_mask = {layers={}}
	twin.selection_box = nil
	twin.selectable_in_game = false
	twin.minable = nil
	twin.placeable_by = nil
	twin.fast_replaceable_group = nil
	twin.next_upgrade = nil
	twin.corpse = nil
	twin.dying_explosion = nil
	twin.radius_visualisation_specification = nil
	-- Enemies attack the Mobile Factory, not the twin --
	twin.is_military_target = false
	twin.call_for_help_radius = 0
	twin.alert_when_attacking = false
	-- Invisible, only the shot itself is seen and heard --
	twin.integration = nil
	twin.water_reflection = nil
	for key, _ in pairs(turret) do
		if string.find(key, "_animation$") or string.find(key, "^circuit_") or key == "special_effect" then twin[key] = nil end
	end
	twin.folded_animation = empty
	twin.graphics_set = {}
	-- No animation to wait for, but a normal turn: with an instant one projectiles start on the wrong side --
	twin.preparing_speed = 1
	twin.folding_speed = 1
	twin.starting_attack_speed = 1
	twin.ending_attack_speed = 1
	twin.rotation_speed = math.max(0.1, turret.rotation_speed or 0)
	if turret.type == "fluid-turret" then
		-- Filled by script, the pipe connections would need the original size --
		if twin.fluid_box ~= nil then twin.fluid_box.pipe_connections = {} end
	else
		twin.collision_box = {{-0.1, -0.1}, {0.1, 0.1}}
		twin.tile_width = 1
		twin.tile_height = 1
	end
	-- Electricity comes from the Internal Energy Cube by script: a buffer for one second at three times the normal fire rate, no network --
	if twin.energy_source ~= nil and twin.energy_source.type == "electric" then
		local ammoType = twin.attack_parameters.ammo_type
		local perShot = twin.energy_per_shot or (ammoType ~= nil and ammoType.energy_consumption) or "1MJ"
		local shots = math.ceil(180 / math.max(1, twin.attack_parameters.cooldown or 60)) + 1
		twin.energy_source = {
			type = "electric",
			usage_priority = "primary-input",
			buffer_capacity = util.parse_energy(perShot) * shots .. "J",
			input_flow_limit = "0W",
			drain = "0W",
			render_no_power_icon = false,
			render_no_network_icon = false
		}
	end
	return twin
end

local infos = {twins={}, outer={}, dangerousAmmo=dangerousAmmo, dangerousTurrets={}}
for _, turretType in pairs({"ammo-turret", "electric-turret", "fluid-turret"}) do
	local newTwins = {}
	for name, turret in pairs(data.raw[turretType] or {}) do
		local attack = turret.attack_parameters
		if attack ~= nil and (placeable[name] == true or turret.placeable_by ~= nil or turret.minable ~= nil) then
			table.insert(newTwins, makeTwin(turret, prefix .. name))
			infos.twins[name] = prefix .. name
			local dangerous = isDangerous(attack.ammo_type)
			if dangerous then infos.dangerousTurrets[name] = true end
			-- All-round turrets that may load dangerous ammo need a second twin that only shoots outwards --
			for _, category in pairs(attack.ammo_categories or {attack.ammo_category}) do
				if dangerousCategories[category] then dangerous = true end
			end
			if dangerous and (attack.turn_range or 1) > 0.5 then
				local outer = makeTwin(turret, outerPrefix .. name)
				outer.attack_parameters.turn_range = 0.5
				outer.turret_base_has_direction = true
				table.insert(newTwins, outer)
				infos.outer[name] = outerPrefix .. name
			end
		end
	end
	if #newTwins > 0 then data:extend(newTwins) end
end
data:extend{{type="mod-data", name="MFGunDeck", data_type="Mobile_Factory.gun-deck", data=infos}}

-- Dies in place of a real enemy, so mods that reward kills (HeroTurretRedux) see the turret on the Gun Deck --
data:extend{{
	type = "simple-entity-with-force",
	name = "MFGunDeckKill",
	hidden = true,
	hidden_in_factoriopedia = true,
	flags = {"placeable-off-grid", "not-on-map", "not-blueprintable", "not-deconstructable"},
	collision_mask = {layers={}},
	selectable_in_game = false,
	max_health = 1,
	picture = empty
}}
