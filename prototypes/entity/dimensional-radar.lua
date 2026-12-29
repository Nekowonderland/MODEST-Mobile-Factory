---------------------------------- DIMENSIONAL RADAR ----------------------------------
-- Stands in the Control Room and reveals the map around the Mobile Factory, wherever it stands --
-- (scripts/objects/dimensional-radar.lua, numbers: utils/radar-config.lua). The entity is a real --
-- radar for its power use and the turning dish, its own scan covers only the Control Room --
local tint = {r = 0.78, g = 0.55, b = 1}

local rdE = table.deepcopy(data.raw.radar["radar"])
rdE.name = "MFDimensionalRadar"
rdE.localised_name = nil
rdE.localised_description = nil
rdE.icon = nil
rdE.icons = {{icon = "__base__/graphics/icons/radar.png", tint = tint}}
rdE.minable = {mining_time = 0.3, result = "MFDimensionalRadar"}
rdE.fast_replaceable_group = nil
rdE.next_upgrade = nil
rdE.max_health = 400
rdE.energy_usage = _mfRadar.energyUsage
rdE.energy_per_sector = "100MJ"
rdE.energy_per_nearby_scan = "10MJ"
rdE.max_distance_of_sector_revealed = 1
rdE.max_distance_of_nearby_sector_revealed = 1
rdE.connects_to_other_radars = false
rdE.energy_source = {type = "electric", usage_priority = "secondary-input"}
rdE.surface_conditions = nil
if rdE.pictures ~= nil then
	for _, layer in pairs(rdE.pictures.layers or {rdE.pictures}) do
		if layer.draw_as_shadow ~= true then layer.tint = tint end
	end
end
data:extend{rdE}

data:extend{
	{
		type = "item",
		name = "MFDimensionalRadar",
		icons = {{icon = "__base__/graphics/icons/radar.png", tint = tint}},
		place_result = "MFDimensionalRadar",
		subgroup = "MFStructure",
		order = "r",
		stack_size = 5
	},
	{
		type = "recipe",
		name = "MFDimensionalRadar",
		energy_required = 10,
		enabled = false,
		ingredients = {
			{type="item", name="radar", amount=2},
			{type="item", name="MachineFrame2", amount=5},
			{type="item", name="DimensionalCircuit", amount=30},
		},
		results = {{type="item", name="MFDimensionalRadar", amount=1}}
	},
	-- Deep Scan: tool to choose an area, taken from the shortcut bar or the window of the radar --
	{
		type = "selection-tool",
		name = "MFRadarScanner",
		icons = {{icon = "__base__/graphics/icons/artillery-targeting-remote.png", tint = tint}},
		flags = {"only-in-cursor", "not-stackable", "spawnable"},
		hidden = true,
		stack_size = 1,
		select = {border_color = {0.7, 0.4, 1}, mode = {"nothing"}, cursor_box_type = "entity"},
		alt_select = {border_color = {0.7, 0.4, 1}, mode = {"nothing"}, cursor_box_type = "entity"},
	},
	{
		type = "shortcut",
		name = "MFRadarScanner",
		order = "m[mobile-factory]-r[radar]",
		action = "spawn-item",
		item_to_spawn = "MFRadarScanner",
		technology_to_unlock = "MFRadarDeepScan",
		unavailable_until_unlocked = true,
		icons = {{icon = "__base__/graphics/icons/artillery-targeting-remote.png", icon_size = 64, tint = tint}},
		small_icons = {{icon = "__base__/graphics/icons/artillery-targeting-remote.png", icon_size = 64, tint = tint}},
	},
}

---------------------------------- TECHNOLOGIES ----------------------------------
local techIcons = {{icon = "__base__/graphics/technology/radar.png", icon_size = 256, tint = tint}}
local function technology(name, count, sample, crystal, prerequisites, effects, upgrade)
	data:extend{{
		type = "technology",
		name = name,
		icons = techIcons,
		upgrade = upgrade,
		unit = {count=count, time=30, ingredients={{"DimensionalSample", sample}, {"DimensionalCrystal", crystal}}},
		prerequisites = prerequisites,
		effects = effects,
	}}
end

local first = {"ControlCenter", "DimensionalCrystal"}
if data.raw.technology["radar"] ~= nil then table.insert(first, "radar") end
technology("MFDimensionalRadar", 30, 200, 1, first, {{type="unlock-recipe", recipe="MFDimensionalRadar"}})

local costs = {{30, 300, 1}, {50, 400, 2}, {80, 600, 3}}
for level, c in ipairs(costs) do
	technology("MFRadarRange-" .. level, c[1], c[2], c[3], {level == 1 and "MFDimensionalRadar" or "MFRadarRange-" .. (level - 1)},
		{{type="nothing", effect_description={"description.MFRadarRange", tostring(_mfRadar.range[level + 1]), tostring(_mfRadar.speed[level + 1]), tostring(_mfRadar.liveRadius[level + 1])}}}, level > 1)
end
technology("MFRadarDeepScan", 50, 400, 2, {"MFDimensionalRadar"}, {{type="nothing", effect_description={"description.MFRadarDeepScan", tostring(_mfRadar.deepRange)}}})
technology("MFRadarResourceScan", 50, 400, 2, {"MFDimensionalRadar"}, {{type="nothing", effect_description={"description.MFRadarResourceScan"}}})
