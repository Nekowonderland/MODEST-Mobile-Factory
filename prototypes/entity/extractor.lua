---------------------------------- BIG RESOURCE CATCHERS + EXTRACTOR ----------------------------------
-- Big Resource Catchers: pull in all ore of one kind in an area (scripts/objects/area-catcher.lua).
-- Extractor: mines a caught resource with real mining machines (scripts/objects/extractor.lua).
-- Numbers: _mfNetworkConfig.catcher / .extractor. Graphics: Debug/graphics/make_catcher_graphics.py
-- and convert_extractor_layers.py.

local path = "__MODEST_Factory__/graphics/network/"

local function light(name, file, width, height, shift)
	data:extend{{
		type = "animation",
		name = name,
		filename = path .. file,
		width = width, height = height,
		frame_count = 16, line_length = 4,
		shift = shift, scale = 0.5, draw_as_glow = true, blend_mode = "additive",
		animation_speed = 0.25,
	}}
end

-- Picture with its shadow. The picture ends at the lower edge of the footprint --
local function layers(file, width, height, shadowWidth, tiles)
	local y = tiles / 2 - height / 128
	return {layers = {
		{filename=path .. file .. ".png", priority="high", width=width, height=height, scale=0.5, shift={0, y}},
		{filename=path .. file .. "-shadow.png", priority="high", width=shadowWidth, height=height, scale=0.5, shift={(shadowWidth - width) / 128, y}, draw_as_shadow=true},
	}}, {0, y}
end

local function technology(name, icons, count, sample, crystal, prerequisites, effects, upgrade)
	data:extend{{
		type = "technology",
		name = name,
		icons = icons,
		upgrade = upgrade,
		unit = {count=count, time=60, ingredients={{"DimensionalSample", sample}, {"DimensionalCrystal", crystal}}},
		prerequisites = prerequisites,
		effects = effects,
	}}
end

-------------------------------------------------- Catchers --------------------------------------------------

local catchers = {
	{
		name="MFResourceCatcher5", file="catcher5", tiles=3, width=192, height=185, shadow=230, health=1000,
		ingredients={{type="item", name="ResourceCatcher", amount=4}, {type="item", name="DimensionalCircuit", amount=20}, {type="item", name="MachineFrame2", amount=5}},
		tech={30, 250, 1, {"ResourceCatcher", "DimensionalCrystal"}},
	},
	{
		name="MFResourceCatcher9", file="catcher9", tiles=5, width=320, height=310, shadow=384, health=2500,
		ingredients={{type="item", name="MFResourceCatcher5", amount=3}, {type="item", name="CrystalizedCircuit", amount=20}, {type="item", name="MachineFrame3", amount=5}},
		tech={50, 400, 3, {"MFResourceCatcher5", "MatterSerialization"}},
	},
}

for i, c in ipairs(catchers) do
	local def = _mfNetworkConfig.catcher.types[c.name]
	local half = c.tiles / 2
	local picture, shift = layers(c.file, c.width, c.height, c.shadow, c.tiles)
	-- The number tells the two icons apart --
	local icons = {
		{icon=path .. c.file .. "-icon.png", icon_size=64},
		{icon="__base__/graphics/icons/signal/signal_" .. def.size .. ".png", icon_size=64, scale=0.25, shift={9, 9}},
	}
	light(c.name .. "Light", c.file .. "-light.png", c.width, c.height, shift)
	data:extend{
		{
			type = "simple-entity-with-force",
			name = c.name,
			icons = icons,
			flags = {"placeable-neutral", "player-creation"},
			-- Taking it away before it is done needs a moment --
			minable = {mining_time=3, result=c.name},
			max_health = c.health,
			is_military_target = true,
			collision_mask = {layers={item=true, object=true, train=true, player=true, water_tile=true}},
			corpse = "medium-remnants",
			dying_explosion = "medium-explosion",
			collision_box = {{-half + 0.2, -half + 0.2}, {half - 0.2, half - 0.2}},
			selection_box = {{-half, -half}, {half, half}},
			radius_visualisation_specification = {sprite={filename=path .. "catcher-area.png", size=128}, distance=def.size / 2},
			picture = picture,
		},
		{
			type = "item",
			name = c.name,
			icons = icons,
			place_result = c.name,
			subgroup = "DimensionalStuff",
			order = "A3-" .. i,
			stack_size = 10,
		},
		{
			type = "item-with-tags",
			name = def.filled,
			icons = icons,
			place_result = c.name,
			subgroup = "DimensionalStuff",
			order = "A4-" .. i,
			stack_size = 1,
		},
		{
			type = "recipe",
			name = c.name,
			energy_required = 10 * i,
			enabled = false,
			ingredients = c.ingredients,
			results = {{type="item", name=c.name, amount=1}},
		},
	}
	technology(c.name, icons, c.tech[1], c.tech[2], c.tech[3], c.tech[4], {{type="unlock-recipe", recipe=c.name}})
end

-------------------------------------------------- Extractor --------------------------------------------------

local picture, shift = layers("extractor", 330, 301, 410, 5)
light("MFExtractorLight", "extractor-light.png", 330, 301, shift)
local icons = {{icon=path .. "extractor-icon.png", icon_size=64}}

-- Same kind of building as the Data Assembler: a container that only opens a window --
local xtE = table.deepcopy(data.raw.container["DataAssembler"])
xtE.name = "MFExtractor"
xtE.icon, xtE.icon_size = nil, nil
xtE.icons = icons
xtE.minable = {mining_time=0.5, result="MFExtractor"}
xtE.max_health = 400
xtE.corpse = "big-remnants"
xtE.collision_box = {{-2.3, -2.3}, {2.3, 2.3}}
xtE.selection_box = {{-2.5, -2.5}, {2.5, 2.5}}
xtE.picture = picture

data:extend{
	xtE,
	{
		type = "item",
		name = "MFExtractor",
		icons = icons,
		place_result = "MFExtractor",
		subgroup = "DataSerialization",
		order = "h-c",
		stack_size = 5,
	},
	{
		type = "recipe",
		name = "MFExtractor",
		energy_required = 15,
		enabled = false,
		ingredients = {
			{type="item", name="electric-mining-drill", amount=3},
			{type="item", name="DimensionalCircuit", amount=20},
			{type="item", name="CrystalizedCircuit", amount=20},
			{type="item", name="MachineFrame3", amount=5},
		},
		results = {{type="item", name="MFExtractor", amount=1}},
	},
}

local config = _mfNetworkConfig.extractor
technology("MFExtractor", icons, 40, 300, 2, {"ResourceCatcher", "MatterSerialization"}, {{type="unlock-recipe", recipe="MFExtractor"}})
local costs = {{40, 400, 3}, {60, 600, 5}}
for level, count in ipairs(config.maxCounts) do
	technology(config.prefix .. "-" .. level, icons, costs[level][1], costs[level][2], costs[level][3], {level == 1 and "MFExtractor" or config.prefix .. "-" .. (level - 1)},
		{{type="nothing", effect_description={"description.MFExtractorDrills", tostring(count)}}}, level > 1)
end

-------------------------------------------------- Capsule Depot --------------------------------------------------

-- Normal chest for filled catchers (scripts/objects/capsule-depot.lua) in a colour of its own --
local tint = {r=1, g=0.8, b=0.45}
local function tinted(sprite)
	for _, layer in pairs(sprite.layers or {sprite}) do
		if layer.draw_as_shadow ~= true then layer.tint = tint end
	end
end

local chest = table.deepcopy(data.raw.container["steel-chest"])
local chestIcons = chest.icons or {{icon=chest.icon, icon_size=chest.icon_size}}
for _, icon in pairs(chestIcons) do icon.tint = tint end
chest.name = "MFCapsuleDepot"
chest.icon, chest.icon_size = nil, nil
chest.icons = chestIcons
chest.minable = {mining_time=0.2, result="MFCapsuleDepot"}
chest.inventory_size = _mfNetworkConfig.depot.slots
chest.fast_replaceable_group = nil
chest.next_upgrade = nil
tinted(chest.picture)

data:extend{
	chest,
	{
		type = "item",
		name = "MFCapsuleDepot",
		icons = chestIcons,
		place_result = "MFCapsuleDepot",
		subgroup = "DataSerialization",
		order = "h-d",
		stack_size = 30,
	},
	{
		type = "recipe",
		name = "MFCapsuleDepot",
		energy_required = 6,
		enabled = false,
		ingredients = {
			{type="item", name="MFAutoSorter", amount=1},
			{type="item", name="steel-chest", amount=2},
			{type="item", name="CrystalizedCircuit", amount=4},
		},
		results = {{type="item", name="MFCapsuleDepot", amount=1}},
	},
}
technology("MFCapsuleDepot", chestIcons, 30, 300, 2, {"MFExtractor"}, {{type="unlock-recipe", recipe="MFCapsuleDepot"}})
