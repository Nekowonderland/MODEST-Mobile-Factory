data:extend({
  {
	type = "string-setting",
	name = "MF-first-MF",
	setting_type = "startup",
	default_value = "player creation",
	allowed_values = {"player creation", "craft"},
	order = "aga" -- general, at the top
  },
  {
	type = "string-setting",
	name = "MF-lab-science-packs",
	setting_type = "startup",
	default_value = "all",
	allowed_values = {"all", "add vanilla", "dimensional only"},
	order = "agb"
  },
--   {
-- 	type = "bool-setting",
-- 	name = "MF-enable-erya",
-- 	setting_type = "startup",
-- 	default_value = true,
-- 	order = "agc"
--   },
  {
	type = "bool-setting",
	name = "MF-initial-research-complete",
	setting_type = "startup",
	default_value = true,
	order = "agd"
  },
  {
	type = "bool-setting",
	name = "MF-gun-deck-pre-researched",
	setting_type = "startup",
	default_value = false,
	order = "age"
  },
  {
	-- Floor tiles additionally cost a resource of their planet (Nauvis: iron ore) --
	type = "bool-setting",
	name = "MF-tile-planet-resources",
	setting_type = "startup",
	default_value = true,
	order = "agea"
  },
  {
	type = "int-setting",
	name = "MF-da-slot-count",
	setting_type = "startup",
	default_value = 6,
	minimum_value = 1,
	maximum_value = 20,
	order = "agf"
  },
  {
	-- Old wireless Network Access Point radius instead of the cable network (for existing saves) --
	type = "bool-setting",
	name = "MF-network-legacy-wireless",
	setting_type = "startup",
	default_value = false,
	order = "agg"
  },
  {
	-- Cable network balancing: multiplies the channels of all cables and Access Points --
	type = "int-setting",
	name = "MF-network-channel-multiplier",
	setting_type = "startup",
	default_value = 1,
	minimum_value = 1,
	maximum_value = 100,
	order = "agh"
  },
  {
	-- Cable network balancing: multiplies the bandwidth of all cables and Access Points --
	type = "int-setting",
	name = "MF-network-bandwidth-multiplier",
	setting_type = "startup",
	default_value = 1,
	minimum_value = 1,
	maximum_value = 100,
	order = "agi"
  },
  {
	-- Pocket costs: multiplies the Quatron upkeep of devices (0 = free) --
	type = "double-setting",
	name = "MF-pocket-upkeep-multiplier",
	setting_type = "runtime-global",
	default_value = 1,
	minimum_value = 0,
	maximum_value = 10,
	order = "aha"
  },
  {
	-- Pocket costs: multiplies the Quatron cost of items/fluids crossing the pocket wall (0 = free) --
	type = "double-setting",
	name = "MF-pocket-transfer-multiplier",
	setting_type = "runtime-global",
	default_value = 1,
	minimum_value = 0,
	maximum_value = 10,
	order = "ahb"
  },
  {
	-- Dimensional Anchor (design document §22): the levels cost upkeep once the anchor is researched --
	type = "bool-setting",
	name = "MF-anchor-enabled",
	setting_type = "runtime-global",
	default_value = true,
	order = "ahc"
  },
  {
	-- Dimensional Anchor: multiplies the upkeep of the levels (0 = free) --
	type = "double-setting",
	name = "MF-anchor-upkeep-multiplier",
	setting_type = "runtime-global",
	default_value = 1,
	minimum_value = 0,
	maximum_value = 10,
	order = "ahd"
  }
})