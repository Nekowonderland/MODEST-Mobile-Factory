------------------------------------------- MATTER LINK AND BRIDGES -------------------------------------------
-- Matter Link + Quatron Cell: armor equipment, fills and empties the inventory from the Data Network without
-- robots (scripts/matter-link.lua, numbers: _mfNetworkConfig.link).
-- Supply Bridge / Return Bridge: chests between the Data Network and logistic robots
-- (scripts/objects/supply-bridge.lua, scripts/objects/auto-sorter.lua).

require("utils/network-config.lua")
local config = _mfNetworkConfig.link

-- Tint a sprite with all its layers --
local function tinted(sprite, tint)
	sprite = table.deepcopy(sprite)
	for _, layer in pairs(sprite.layers or {sprite}) do
		if layer.draw_as_shadow ~= true then layer.tint = tint end
	end
	return sprite
end

local function tintedIcons(proto, tint)
	if proto.icons ~= nil then
		local icons = table.deepcopy(proto.icons)
		for _, icon in pairs(icons) do icon.tint = tint end
		return icons
	end
	return {{icon=proto.icon, icon_size=proto.icon_size, tint=tint}}
end

-------------------------------------------- EQUIPMENT --------------------------------------------

local battery = data.raw["battery-equipment"]["battery-equipment"]
local roboport = data.raw["roboport-equipment"]["personal-roboport-equipment"]

-- No flow in or out: only the script moves the Quatron, other equipment can't use it --
local function equipment(name, source, sourceItem, tint, capacity, order, ingredients)
	data:extend{
		{
			type = "battery-equipment",
			name = name,
			localised_description = {"equipment-description." .. name},
			sprite = tinted(source.sprite, tint),
			shape = table.deepcopy(source.shape),
			categories = table.deepcopy(battery.categories),
			energy_source = {type="electric", usage_priority="tertiary", buffer_capacity=capacity .. "J", input_flow_limit="0W", output_flow_limit="0W"},
		},
		{
			type = "item",
			name = name,
			localised_name = {"equipment-name." .. name},
			localised_description = {"equipment-description." .. name},
			icons = tintedIcons(data.raw.item[sourceItem], tint),
			place_as_equipment_result = name,
			subgroup = "DataSerialization",
			order = "z-link-" .. order,
			stack_size = 20,
		},
		{
			type = "recipe",
			name = name,
			localised_name = {"equipment-name." .. name},
			energy_required = 10,
			enabled = false,
			ingredients = ingredients,
			results = {{type="item", name=name, amount=1}},
		},
	}
end

equipment("MFMatterLink", roboport, "personal-roboport-equipment", {r=0.45, g=0.7, b=1}, 1, "a", {
	{type="item", name="MatterInteractor", amount=1},
	{type="item", name="DimensionalCircuit", amount=10},
	{type="item", name="DimensionalPlate", amount=10},
})
equipment("MFMatterLink2", roboport, "personal-roboport-equipment", {r=1, g=0.65, b=0.3}, 1, "b", {
	{type="item", name="MFMatterLink", amount=1},
	{type="item", name="CrystalizedCircuit", amount=20},
	{type="item", name="MachineFrame3", amount=5},
	{type="item", name="DimensionalCrystal", amount=3},
})
equipment("MFQuatronBattery", battery, "battery-equipment", {r=0.85, g=0.45, b=1}, config.cellCapacity * config.joule, "c", {
	{type="item", name="battery", amount=5},
	{type="item", name="DimensionalCircuit", amount=3},
	{type="item", name="DimensionalPlate", amount=5},
})

-------------------------------------------- BRIDGES --------------------------------------------

local function bridge(name, sourceName, tint, order)
	local source = data.raw["logistic-container"][sourceName]
	local entity = table.deepcopy(source)
	entity.name = name
	entity.icons = tintedIcons(source, tint)
	entity.icon = nil
	entity.minable = {mining_time = 0.2, result = name}
	entity.inventory_size = _mfNetworkConfig.bridge.slots
	entity.fast_replaceable_group = nil
	entity.next_upgrade = nil
	if entity.animation ~= nil then entity.animation = tinted(entity.animation, tint) end
	if entity.picture ~= nil then entity.picture = tinted(entity.picture, tint) end
	data:extend{
		entity,
		{
			type = "item",
			name = name,
			icons = tintedIcons(data.raw.item[sourceName] or source, tint),
			place_result = name,
			subgroup = "DataSerialization",
			order = "e3-" .. order,
			stack_size = 30,
		},
		{
			type = "recipe",
			name = name,
			energy_required = 6,
			enabled = false,
			ingredients = {
				{type="item", name="MFAutoSorter", amount=1},
				{type="item", name=sourceName, amount=1},
				{type="item", name="CrystalizedCircuit", amount=4},
			},
			results = {{type="item", name=name, amount=1}},
		},
	}
end

bridge("MFSupplyBridge", "passive-provider-chest", {r=1, g=0.7, b=0.7}, "a")
bridge("MFReturnBridge", "storage-chest", {r=1, g=0.85, b=0.5}, "b")

-------------------------------------------- TECHNOLOGIES --------------------------------------------

local function technology(name, icon, tint, count, sample, crystal, prerequisites, effects)
	for i = #prerequisites, 1, -1 do
		if data.raw.technology[prerequisites[i]] == nil then table.remove(prerequisites, i) end
	end
	data:extend{{
		type = "technology",
		name = name,
		icons = {{icon=icon, icon_size=64, tint=tint}},
		unit = {count=count, time=60, ingredients={{"DimensionalSample", sample}, {"DimensionalCrystal", crystal}}},
		prerequisites = prerequisites,
		effects = effects,
	}}
end

local icon = "__MODEST_Factory__/graphics/matter-serialization/MatterSerializationI.png"
-- The logistic window of the character without robots --
technology("MFMatterLink", icon, {r=0.45, g=0.7, b=1}, 20, 150, 1, {"MatterSerialization", "modular-armor"}, {
	{type="unlock-recipe", recipe="MFMatterLink"},
	{type="unlock-recipe", recipe="MFQuatronBattery"},
	{type="character-logistic-requests", modifier=true},
	{type="character-logistic-trash-slots", modifier=10},
})
technology("MFMatterLink2", icon, {r=1, g=0.65, b=0.3}, 50, 400, 3, {"MFMatterLink", "MFNetworkAdvanced"}, {
	{type="unlock-recipe", recipe="MFMatterLink2"},
})
technology("MFLogisticBridge", icon, {r=1, g=0.8, b=0.4}, 30, 200, 2, {"MatterSerialization", "logistic-robotics"}, {
	{type="unlock-recipe", recipe="MFSupplyBridge"},
	{type="unlock-recipe", recipe="MFReturnBridge"},
})
