------------------------------------------- QUALITY CARD -------------------------------------------
-- Inserted into a Deep Storage (through its GUI), every card lets it hold one more quality of
-- its Item. Loaded in data-final-fixes, after quality mods had the chance to add qualities.
-- Without a quality mod (only "normal") the card, its recipe and technology exist but are hidden,
-- so saves keep working when a quality mod is added or removed later.

local qualities = 0
for _, quality in pairs(data.raw.quality or {}) do
	if quality.hidden ~= true then qualities = qualities + 1 end
end
local noQuality = qualities <= 1
local icons = {{icon="__Mobile_Factory__/graphics/icons/DeepStorageI.png", icon_size=256, tint={1, 0.85, 0.35}}}

data:extend{
	{
		type = "item",
		name = "MFQualityCard",
		icons = icons,
		subgroup = "DataSerialization",
		order = "c2",
		stack_size = 50,
		hidden = noQuality,
	},
	{
		type = "recipe",
		name = "MFQualityCard",
		energy_required = 5,
		enabled = false,
		hidden = noQuality,
		ingredients = {
			{type="item", name="CrystalizedCircuit", amount=2},
			{type="item", name="DimensionalCrystal", amount=1},
		},
		results = {{type="item", name="MFQualityCard", amount=1}},
	},
	{
		type = "technology",
		name = "MFQualityStorage",
		icons = icons,
		hidden = noQuality,
		unit = {
			count = 25,
			time = 60,
			ingredients = {
				{"DimensionalSample", 200},
				{"DimensionalCrystal", 1}
			}
		},
		prerequisites = {"DeepStorage"},
		effects = {
			{type="unlock-recipe", recipe="MFQualityCard"},
			{type="nothing", effect_description={"mf-network.quality-card-effect", tostring(math.max(0, qualities - 1))}},
		},
	},
}
