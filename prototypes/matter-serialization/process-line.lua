---------------------------------- PROCESS LINE ---------------------------
-- Data Assembler for mass production (scripts/objects/process-line.lua).
-- Uses the Data Assembler graphics with its own colour.

local config = _mfNetworkConfig.line
local tint = {r=1, g=0.72, b=0.38}
local icons = {{icon="__Mobile_Factory__/graphics/matter-serialization/DataAssemblerI.png", icon_size=128, tint=tint}}

-- Entity --
local plE = table.deepcopy(data.raw.container["DataAssembler"])
plE.name = "MFProcessLine"
plE.icon, plE.icon_size = nil, nil
plE.icons = icons
plE.minable = {mining_time = 0.5, result = "MFProcessLine"}
plE.max_health = 200
plE.picture.layers[1].tint = tint
data:extend{plE}

-- Item --
data:extend{{
	type = "item",
	name = "MFProcessLine",
	icons = icons,
	place_result = "MFProcessLine",
	subgroup = "DataSerialization",
	order = "h-b",
	stack_size = 5
}}

-- Recipe --
data:extend{{
	type = "recipe",
	name = "MFProcessLine",
	energy_required = 8,
	enabled = false,
	ingredients = {
		{type="item", name="DataAssembler", amount=2},
		{type="item", name="CrystalizedCircuit", amount=20},
		{type="item", name="MachineFrame3", amount=10}
	},
	results = {{type="item", name="MFProcessLine", amount=1}}
}}

-- Technologies --
local function technology(name, count, sample, crystal, prerequisites, effects, upgrade)
	data:extend{{
		type = "technology",
		name = name,
		icons = icons,
		upgrade = upgrade,
		unit = {count=count, time=60, ingredients={{"DimensionalSample", sample}, {"DimensionalCrystal", crystal}}},
		prerequisites = prerequisites,
		effects = effects
	}}
end

technology("MFProcessLine", 30, 250, 2, {"DataAssembler", "MFNetworkUplink"}, {{type="unlock-recipe", recipe="MFProcessLine"}})

-- More machines per stage --
local costs = {{25, 250, 2, "MFProcessLine"}, {40, 400, 3, "MFNetworkAdvanced"}, {60, 600, 5}}
for level, maxCount in ipairs(config.maxCounts) do
	local c = costs[math.min(level, #costs)]
	local prerequisites = {c[4]}
	if level > 1 then table.insert(prerequisites, config.prefix .. "-" .. (level - 1)) end
	technology(config.prefix .. "-" .. level, c[1], c[2], c[3], prerequisites,
		{{type="nothing", effect_description={"mf-network.line-scaling-effect", tostring(maxCount)}}}, level > 1)
end
