----------------------------------- AUTO SORTER -----------------------------------
-- Chest that sorts everything into the Data Network (scripts/objects/auto-sorter.lua) --

require("utils/network-config.lua")

local path = "__Mobile_Factory__/graphics/matter-serialization/"

local entity = table.deepcopy(data.raw.container["MatterInteractor"])
entity.name = "MFAutoSorter"
entity.icon = path .. "AutoSorterI.png"
entity.icon_size = 128
entity.icons = nil
entity.minable = {mining_time = 0.2, result = "MFAutoSorter"}
entity.inventory_size = _mfNetworkConfig.sorter.slots
-- Filters: the script keeps the last slots free for items that have a target --
entity.inventory_type = "with_filters_and_bar"
entity.picture.layers[1].filename = path .. "AutoSorterE.png"

data:extend{
	entity,
	{
		type = "item",
		name = "MFAutoSorter",
		icon = path .. "AutoSorterI.png",
		icon_size = 128,
		place_result = "MFAutoSorter",
		subgroup = "DataSerialization",
		order = "e2",
		stack_size = 30,
	},
	{
		type = "recipe",
		name = "MFAutoSorter",
		energy_required = 6,
		enabled = false,
		ingredients = {
			{type="item", name="MatterInteractor", amount=1},
			{type="item", name="CrystalizedCircuit", amount=8},
			{type="item", name="MachineFrame3", amount=2},
		},
		results = {{type="item", name="MFAutoSorter", amount=1}},
	},
}
