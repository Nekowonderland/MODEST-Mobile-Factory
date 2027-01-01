------------------------------------------- STASIS CARD -------------------------------------------
-- Inserted into a Deep Storage (through its GUI): its Items spoil slower, for Quatron. How much
-- slower and how much Quatron are map settings (MF-stasis-factor, MF-stasis-quatron).
-- Loaded in data-final-fixes: without Items that spoil (no Space Age) it exists but is hidden.

-- Other mods may set spoil_ticks although the game has spoiling switched off --
local spoils = false
for type, _ in pairs(feature_flags ~= nil and feature_flags.spoiling == false and {} or defines.prototypes.item) do
	for _, item in pairs(data.raw[type] or {}) do
		if (item.spoil_ticks or 0) > 0 and item.hidden ~= true then spoils = true end
	end
end
local icons = {{icon="__MODEST_Factory__/graphics/icons/DeepStorageI.png", icon_size=256, tint={0.45, 0.85, 1}}}

data:extend{
	{
		type = "item",
		name = "MFStasisCard",
		icons = icons,
		subgroup = "DataSerialization",
		order = "c3",
		stack_size = 50,
		hidden = not spoils,
	},
	{
		type = "recipe",
		name = "MFStasisCard",
		energy_required = 5,
		enabled = false,
		hidden = not spoils,
		ingredients = {
			{type="item", name="CrystalizedCircuit", amount=5},
			{type="item", name="DimensionalCrystal", amount=2},
		},
		results = {{type="item", name="MFStasisCard", amount=1}},
	},
	{
		type = "technology",
		name = "MFStasisStorage",
		icons = icons,
		hidden = not spoils,
		unit = {
			count = 50,
			time = 60,
			ingredients = {
				{"DimensionalSample", 200},
				{"DimensionalCrystal", 1}
			}
		},
		prerequisites = {"DeepStorage"},
		effects = {{type="unlock-recipe", recipe="MFStasisCard"}},
	},
}
