-- POLLUTION EMITTER --
-- Invisible machine that follows the Mobile Factory outside and emits the pollution of all its levels.
-- Script pollution (surface.pollute) has no source entity, so attack groups never target the Mobile
-- Factory; pollution from a real entity makes the biters attack the Mobile Factory instead of the
-- next drill. One craft of "MFPollution" = _mfPollutionPerCraft pollution (see MF:updatePollution).

-- Category --
data:extend{{type="recipe-category", name="MFPollution"}}

-- Item: one unit of pollution, inserted by script --
data:extend{{
	type = "item",
	name = "MFPollutionUnit",
	icon = "__base__/graphics/icons/signal/signal-skull.png",
	icon_size = 64,
	hidden = true,
	stack_size = 1000,
}}

-- Recipe: burns one unit in 1 second --
data:extend{{
	type = "recipe",
	name = "MFPollution",
	categories = {"MFPollution"},
	icon = "__base__/graphics/icons/signal/signal-skull.png",
	icon_size = 64,
	hidden = true,
	enabled = true,
	energy_required = 1,
	ingredients = {{type="item", name="MFPollutionUnit", amount=1}},
	results = {},
}}

-- Entity --
data:extend{{
	type = "assembling-machine",
	name = "MFPollutionEmitter",
	localised_name = {"entity-name.MobileFactory"},
	icon = "__base__/graphics/icons/signal/signal-skull.png",
	icon_size = 64,
	hidden = true,
	flags = {"not-on-map", "placeable-off-grid", "not-blueprintable", "not-deconstructable", "not-upgradable", "hide-alt-info", "no-automated-item-removal", "no-automated-item-insertion", "not-selectable-in-game"},
	selectable_in_game = false,
	max_health = 1,
	collision_box = {{0, 0}, {0, 0}},
	collision_mask = {layers={}},
	crafting_categories = {"MFPollution"},
	fixed_recipe = "MFPollution",
	crafting_speed = 1,
	energy_usage = "1W",
	-- 60 crafts per minute at full speed: _mfPollutionPerCraft = emissions / 60 --
	energy_source = {type="void", emissions_per_minute={pollution=30000}},
	show_recipe_icon = false,
}}
