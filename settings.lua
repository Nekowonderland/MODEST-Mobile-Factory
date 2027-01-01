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
  },
  {
	-- Stasis Card of a Deep Storage: how many times slower Items spoil (1 = switched off) --
	type = "double-setting",
	name = "MF-stasis-factor",
	setting_type = "runtime-global",
	default_value = 10,
	minimum_value = 1,
	maximum_value = 1000,
	order = "ahe"
  },
  {
	-- Stasis Card: Quatron per second and Deep Storage at purity 1 (0 = free) --
	type = "double-setting",
	name = "MF-stasis-quatron",
	setting_type = "runtime-global",
	default_value = 5,
	minimum_value = 0,
	maximum_value = 10000,
	order = "ahf"
  },
  {
	-- Interplanetary Uplink: items per second and uplink without research (0 = switched off) --
	type = "double-setting",
	name = "MF-interplanetary-bandwidth",
	setting_type = "runtime-global",
	default_value = 10,
	minimum_value = 0,
	maximum_value = 10000,
	order = "ahg"
  },
  {
	-- Interplanetary Uplink: Quatron per item at purity 1 (0 = free) --
	type = "double-setting",
	name = "MF-interplanetary-quatron",
	setting_type = "runtime-global",
	default_value = 5,
	minimum_value = 0,
	maximum_value = 10000,
	order = "ahh"
  },
  {
	-- Matter Link (armor): items per second of the MK1 (0 = switched off) --
	type = "double-setting",
	name = "MF-link-speed",
	setting_type = "runtime-global",
	default_value = 10,
	minimum_value = 0,
	maximum_value = 10000,
	order = "ahi"
  },
  {
	-- Matter Link (armor): Quatron per item at purity 1 (0 = free) --
	type = "double-setting",
	name = "MF-link-quatron",
	setting_type = "runtime-global",
	default_value = 1,
	minimum_value = 0,
	maximum_value = 1000,
	order = "ahj"
  },
  {
	-- Capacity Card of a Data Storage: items per card --
	type = "int-setting",
	name = "MF-capacity-items",
	setting_type = "runtime-global",
	default_value = 2000,
	minimum_value = 0,
	maximum_value = 1000000,
	order = "ahk"
  },
  {
	-- Capacity Card: Quatron per second and card at purity 1 (0 = free) --
	type = "double-setting",
	name = "MF-capacity-quatron",
	setting_type = "runtime-global",
	default_value = 0.5,
	minimum_value = 0,
	maximum_value = 1000,
	order = "ahl"
  },
  {
	-- Capacity Card: cards per Data Storage (0 = switched off) --
	type = "int-setting",
	name = "MF-capacity-cards",
	setting_type = "runtime-global",
	default_value = 5,
	minimum_value = 0,
	maximum_value = 100,
	order = "ahm"
  },
  {
	-- Big Resource Catchers: enemies attack while the ore is pulled in --
	type = "bool-setting",
	name = "MF-catcher-attack",
	setting_type = "runtime-global",
	default_value = true,
	order = "ahn"
  },
  {
	-- The same on surfaces in peaceful mode --
	type = "bool-setting",
	name = "MF-catcher-peaceful",
	setting_type = "runtime-global",
	default_value = false,
	order = "aho"
  },
  {
	-- Enemies in this radius attack the 5x5 catcher, twice as far for the 9x9 one --
	type = "int-setting",
	name = "MF-catcher-radius",
	setting_type = "runtime-global",
	default_value = 100,
	minimum_value = 0,
	maximum_value = 500,
	order = "ahp"
  },
  {
	-- Enemies per wave for the 5x5 catcher, three times as many for the 9x9 one --
	type = "int-setting",
	name = "MF-catcher-wave",
	setting_type = "runtime-global",
	default_value = 50,
	minimum_value = 0,
	maximum_value = 500,
	order = "ahq"
  },
  {
	-- Pollution per ore field --
	type = "double-setting",
	name = "MF-catcher-pollution",
	setting_type = "runtime-global",
	default_value = 10,
	minimum_value = 0,
	maximum_value = 1000,
	order = "ahr"
  },
  {
	-- Share of the caught ore that is lost with a destroyed catcher, in percent --
	type = "int-setting",
	name = "MF-catcher-loss",
	setting_type = "runtime-global",
	default_value = 100,
	minimum_value = 0,
	maximum_value = 100,
	order = "ahs"
  }
})