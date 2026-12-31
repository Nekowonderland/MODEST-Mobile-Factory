------------------------------------------- CAPACITY CARD -------------------------------------------
-- Inserted into a Data Storage (through its GUI): more room in the Internal Inventory, for Quatron.
-- Number of cards, items and Quatron per card are map settings (MF-capacity-*).

local icons = {{icon="__Mobile_Factory__/graphics/matter-serialization/DataStorageI.png", icon_size=64, tint={0.55, 1, 0.55}}}

data:extend{
	{
		type = "item",
		name = "MFCapacityCard",
		icons = icons,
		subgroup = "DataSerialization",
		order = "b2",
		stack_size = 50,
	},
	{
		type = "recipe",
		name = "MFCapacityCard",
		energy_required = 5,
		enabled = false,
		ingredients = {
			{type="item", name="CrystalizedCircuit", amount=5},
			{type="item", name="DimensionalCrystal", amount=2},
		},
		results = {{type="item", name="MFCapacityCard", amount=1}},
	},
	{
		type = "technology",
		name = "MFCapacityStorage",
		icons = icons,
		unit = {
			count = 25,
			time = 60,
			ingredients = {
				{"DimensionalSample", 200},
				{"DimensionalCrystal", 1}
			}
		},
		prerequisites = {"MatterSerialization"},
		effects = {{type="unlock-recipe", recipe="MFCapacityCard"}},
	},
}
