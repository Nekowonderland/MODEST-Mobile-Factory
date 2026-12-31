------------------------------------------- INTERPLANETARY UPLINK -------------------------------------------
-- Keeps the Access Points of a planet coupled while the Mobile Factory is on another one
-- (scripts/objects/interplanetary-uplink.lua, numbers: _mfNetworkConfig.interplanetary).
-- Loaded in data-final-fixes: with a single planet (no Space Age) it exists but is hidden.

local config = _mfNetworkConfig.interplanetary
local planets = 0
for _, planet in pairs(data.raw["planet"] or {}) do
	if planet.map_gen_settings ~= nil and planet.hidden ~= true then planets = planets + 1 end
end
local hidden = planets < 2
local tint = {r = 0.45, g = 0.9, b = 1}
local icons = {{icon = "__base__/graphics/icons/radar.png", tint = tint}}

-- A radar only for its looks: the uplink itself runs on Quatron --
local entity = table.deepcopy(data.raw.radar["MFDimensionalRadar"])
entity.name = "MFInterplanetaryUplink"
entity.icons = icons
entity.minable = {mining_time = 0.3, result = "MFInterplanetaryUplink"}
entity.energy_usage = "1kW"
entity.energy_source = {type = "void"}
entity.heating_energy = nil
entity.hidden = hidden
if entity.pictures ~= nil then
	for _, layer in pairs(entity.pictures.layers or {entity.pictures}) do
		if layer.draw_as_shadow ~= true then layer.tint = tint end
	end
end

data:extend{
	entity,
	{
		type = "item",
		name = "MFInterplanetaryUplink",
		icons = icons,
		place_result = "MFInterplanetaryUplink",
		subgroup = data.raw.item["NetworkAccessPoint"].subgroup,
		order = "z-uplink",
		stack_size = 5,
		hidden = hidden,
	},
	{
		type = "recipe",
		name = "MFInterplanetaryUplink",
		energy_required = 20,
		enabled = false,
		hidden = hidden,
		ingredients = {
			{type="item", name="NetworkAccessPoint", amount=1},
			{type="item", name="radar", amount=2},
			{type="item", name="MachineFrame3", amount=5},
			{type="item", name="CrystalizedCircuit", amount=20},
			{type="item", name="DimensionalCrystal", amount=5},
		},
		results = {{type="item", name="MFInterplanetaryUplink", amount=1}},
	},
}

local function technology(name, count, sample, crystal, prerequisites, effects, upgrade)
	data:extend{{
		type = "technology",
		name = name,
		icons = {{icon = "__base__/graphics/technology/radar.png", icon_size = 256, tint = tint}},
		upgrade = upgrade,
		hidden = hidden,
		unit = {count=count, time=60, ingredients={{"DimensionalSample", sample}, {"DimensionalCrystal", crystal}}},
		prerequisites = prerequisites,
		effects = effects,
	}}
end

local first = {"MFNetworkAdvanced"}
if data.raw.technology["JumpDrive"] ~= nil then table.insert(first, "JumpDrive") end
technology("MFInterplanetaryUplink", 80, 600, 4, first, {{type="unlock-recipe", recipe="MFInterplanetaryUplink"}})
local costs = {{60, 600, 4}, {80, 700, 5}, {100, 800, 6}}
for level, factor in ipairs(config.factor) do
	local c = costs[math.min(level, #costs)]
	technology(config.prefix .. "-" .. level, c[1], c[2], c[3], {level == 1 and "MFInterplanetaryUplink" or config.prefix .. "-" .. (level - 1)},
		{{type="nothing", effect_description={"description.MFInterplanetaryBandwidth", tostring(factor)}}}, level > 1)
end
