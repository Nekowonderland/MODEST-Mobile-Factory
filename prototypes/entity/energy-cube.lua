---------------------------------- Energy Cube MK1 ----------------------------------

-- Entity --
local ec1E = {}
ec1E.type = "accumulator"
ec1E.name = "EnergyCubeMK1"
ec1E.icon = "__Mobile_Factory__/graphics/energy/EnergyCubeMK1I.png"
ec1E.icon_size = 128
ec1E.flags = {"placeable-neutral", "player-creation"}
ec1E.minable = {mining_time = 0.5, result = "EnergyCubeMK1"}
ec1E.max_health = 150
ec1E.corpse = "accumulator-remnants"
ec1E.collision_box = {{-0.9, -0.9}, {0.9, 0.9}}
ec1E.selection_box = {{-1, -1}, {1, 1}}
ec1E.circuit_wire_connection_point =
{
    wire = {red={0,-1.2}, green={0,-1.2}},
    shadow = {red={-0.05,-1.2}, green={-0.05,-1.2}}
}
ec1E.circuit_connector_sprites = nil
ec1E.circuit_wire_max_distance = 20
ec1E.default_output_signal = {type = "virtual", name = "signal-A"}
ec1E.energy_source =
{
  type = "electric",
  buffer_capacity = "2MJ",
  usage_priority = "tertiary",
  input_flow_limit = "200kW",
  output_flow_limit = "200kW",
  render_no_power_icon = false,
  render_no_network_icon = false
}
ec1E.vehicle_impact_sound = { filename = "__base__/sound/car-metal-impact.ogg", volume = 0.65 }
ec1E.working_sound = nil
ec1E.chargable_graphics = {
  picture = {
    layers =
    {
        {
          filename = "__Mobile_Factory__/graphics/energy/EnergyCubeMK1G.png",
          priority = "high",
          width = 600,
          height = 600,
          shift = {0,-0.3},
          draw_as_glow = true,
          scale = 1/7
      },
      {
          filename = "__Mobile_Factory__/graphics/energy/EnergyCubeMK1E.png",
          priority = "high",
          width = 600,
          height = 600,
          shift = {0,-0.3},
		      scale = 1/7
      },
      {
          filename = "__Mobile_Factory__/graphics/energy/EnergyCubeS.png",
          priority = "high",
          width = 600,
          height = 600,
          shift = {0,-0.3},
          draw_as_shadow = true,
          scale = 1/7
      }
    }
  }
}
data:extend{ec1E}

-- Item --
local ec1I = {}
ec1I.type = "item-with-tags"
ec1I.name = "EnergyCubeMK1"
ec1I.place_result = "EnergyCubeMK1"
ec1I.icon = "__Mobile_Factory__/graphics/energy/EnergyCubeMK1I.png"
ec1I.icon_size = 128
ec1I.subgroup = "Energy"
ec1I.order = "b1"
ec1I.stack_size = 10
data:extend{ec1I}

-- Recipe --
local ec1R = {}
ec1R.type = "recipe"
ec1R.name = "EnergyCubeMK1"
ec1R.energy_required = 5
ec1R.enabled = false
ec1R.ingredients =
{
    {type="item", name="DimensionalCircuit", amount=25},
    {type="item", name="MachineFrame2", amount=4}
}
ec1R.results = {{type="item", name="EnergyCubeMK1", amount=1}}
data:extend{ec1R}

---------------------------------- Energy Cube MK2 ----------------------------------
local ec2E = table.deepcopy(ec1E)
ec2E.name = "EnergyCubeMK2"
ec2E.icon = "__Mobile_Factory__/graphics/energy/EnergyCubeMK2I.png"
ec2E.minable = {mining_time = 0.5, result = "EnergyCubeMK2"}
ec2E.energy_source =
{
  type = "electric",
  buffer_capacity = "15MJ",
  usage_priority = "tertiary",
  input_flow_limit = "1500kW",
  output_flow_limit = "1500kW",
  render_no_power_icon = false,
  render_no_network_icon = false
}
ec2E.chargable_graphics = { picture = {
  layers =
  {
      {
        filename = "__Mobile_Factory__/graphics/energy/EnergyCubeMK2G.png",
        priority = "high",
        width = 600,
        height = 600,
        shift = {0,-0.3},
        draw_as_glow = true,
        scale = 1/7
    },
    {
        filename = "__Mobile_Factory__/graphics/energy/EnergyCubeMK2E.png",
        priority = "high",
        width = 600,
        height = 600,
        shift = {0,-0.3},
        scale = 1/7
    },
    {
        filename = "__Mobile_Factory__/graphics/energy/EnergyCubeS.png",
        priority = "high",
        width = 600,
        height = 600,
        shift = {0,-0.3},
        draw_as_shadow = true,
        scale = 1/7
    }
  }
} }
data:extend{ec2E}

-- Item --
local ec2I = {}
ec2I.type = "item-with-tags"
ec2I.name = "EnergyCubeMK2"
ec2I.place_result = "EnergyCubeMK2"
ec2I.icon = "__Mobile_Factory__/graphics/energy/EnergyCubeMK2I.png"
ec2I.icon_size = 128
ec2I.subgroup = "Energy"
ec2I.order = "b2"
ec2I.stack_size = 10
data:extend{ec2I}

-- Recipe --
local ec2R = {}
ec2R.type = "recipe"
ec2R.name = "EnergyCubeMK2"
ec2R.energy_required = 10
ec2R.enabled = false
ec2R.ingredients =
{
    {type="item", name="CrystalizedCircuit", amount=4},
    {type="item", name="MachineFrame3", amount=4}
}
ec2R.results = {{type="item", name="EnergyCubeMK2", amount=1}}
data:extend{ec2R}

---------------------------------- Energy Cube MK3 ----------------------------------
local ec3E = table.deepcopy(ec2E)
ec3E.name = "EnergyCubeMK3"
ec3E.icon = "__Mobile_Factory__/graphics/energy/EnergyCubeMK3I.png"
ec3E.minable = {mining_time = 0.5, result = "EnergyCubeMK3"}
ec3E.energy_source =
{
  type = "electric",
  buffer_capacity = "50MJ",
  usage_priority = "tertiary",
  input_flow_limit = "5MW",
  output_flow_limit = "5MW",
  render_no_power_icon = false,
  render_no_network_icon = false
}
ec3E.chargable_graphics = { picture = {
  layers =
  {
      {
        filename = "__Mobile_Factory__/graphics/energy/EnergyCubeMK3G.png",
        priority = "high",
        width = 600,
        height = 600,
        shift = {0,-0.3},
        draw_as_glow = true,
        scale = 1/7
    },
    {
        filename = "__Mobile_Factory__/graphics/energy/EnergyCubeMK3E.png",
        priority = "high",
        width = 600,
        height = 600,
        shift = {0,-0.3},
        scale = 1/7
    },
    {
        filename = "__Mobile_Factory__/graphics/energy/EnergyCubeS.png",
        priority = "high",
        width = 600,
        height = 600,
        shift = {0,-0.3},
        draw_as_shadow = true,
        scale = 1/7
    }
  }
} }
data:extend{ec3E}

-- Item --
local ec3I = {}
ec3I.type = "item-with-tags"
ec3I.name = "EnergyCubeMK3"
ec3I.place_result = "EnergyCubeMK3"
ec3I.icon = "__Mobile_Factory__/graphics/energy/EnergyCubeMK3I.png"
ec3I.icon_size = 128
ec3I.subgroup = "Energy"
ec3I.order = "b3"
ec3I.stack_size = 10
data:extend{ec3I}

-- Recipe --
local ec3R = {}
ec3R.type = "recipe"
ec3R.name = "EnergyCubeMK3"
ec3R.energy_required = 10
ec3R.enabled = false
ec3R.ingredients =
{
    {type="item", name="EnergyCore", amount=1},
    {type="item", name="MachineFrame3", amount=4}
}
ec3R.results = {{type="item", name="EnergyCubeMK3", amount=1}}
data:extend{ec3R}


---------------------------------- Quatron Cube MK1 ----------------------------------

-- Entity --
local qc1E = {}
qc1E.type = "accumulator"
qc1E.name = "QuatronCubeMK1"
qc1E.icon = "__Mobile_Factory__/graphics/energy/QuatronCubeMK1I.png"
qc1E.icon_size = 128
qc1E.flags = {"placeable-neutral", "player-creation"}
qc1E.minable = {mining_time = 0.5, result = "QuatronCubeMK1"}
qc1E.max_health = 150
qc1E.corpse = "accumulator-remnants"
qc1E.collision_box = {{-0.9, -0.9}, {0.9, 0.9}}
qc1E.selection_box = {{-1, -1}, {1, 1}}
qc1E.circuit_wire_connection_point =
{
    wire = {red={0,-1.2}, green={0,-1.2}},
    shadow = {red={-0.05,-1.2}, green={-0.05,-1.2}}
}
qc1E.circuit_connector_sprites = nil
qc1E.circuit_wire_max_distance = 20
qc1E.default_output_signal = {type = "virtual", name = "signal-Q"}
qc1E.energy_source =
{
  type = "electric",
  buffer_capacity = "2kJ",
  usage_priority = "tertiary",
  input_flow_limit = "0J",
  output_flow_limit = "0J",
  render_no_power_icon = false,
  render_no_network_icon = false
}
qc1E.vehicle_impact_sound = { filename = "__base__/sound/car-metal-impact.ogg", volume = 0.65 }
qc1E.working_sound = nil
qc1E.chargable_graphics = { picture = {
    layers =
    {
        {
          filename = "__Mobile_Factory__/graphics/energy/QuatronCubeMK1G.png",
          priority = "high",
          width = 600,
          height = 600,
          shift = {0,-0.3},
          draw_as_glow = true,
          scale = 1/7
      },
      {
          filename = "__Mobile_Factory__/graphics/energy/QuatronCubeMK1E.png",
          priority = "high",
          width = 600,
          height = 600,
          repeat_count = repeat_count,
          shift = {0,-0.3},
		      scale = 1/7
      },
      {
          filename = "__Mobile_Factory__/graphics/energy/EnergyCubeS.png",
          priority = "high",
          width = 600,
          height = 600,
          repeat_count = repeat_count,
          shift = {0,-0.3},
          draw_as_shadow = true,
          scale = 1/7
      }
    }
  }
}
data:extend{qc1E}

-- Item --
local qc1I = {}
qc1I.type = "item-with-tags"
qc1I.name = "QuatronCubeMK1"
qc1I.place_result = "QuatronCubeMK1"
qc1I.icon = "__Mobile_Factory__/graphics/energy/QuatronCubeMK1I.png"
qc1I.icon_size = 128
qc1I.subgroup = "QuatronLogistic"
qc1I.order = "b1"
qc1I.stack_size = 10
data:extend{qc1I}

-- Recipe --
local qc1R = {}
qc1R.type = "recipe"
qc1R.name = "QuatronCubeMK1"
qc1R.energy_required = 5
qc1R.enabled = false
qc1R.ingredients =
{
    {type="item", name="DimensionalCircuit", amount=25},
    {type="item", name="MachineFrame2", amount=4}
}
qc1R.results = {{type="item", name="QuatronCubeMK1", amount=1}}
data:extend{qc1R}


---------------------------------- Quatron Cube MK2 ----------------------------------

-- Entity --
local qc2E = table.deepcopy(qc1E)
qc2E.name = "QuatronCubeMK2"
qc2E.icon = "__Mobile_Factory__/graphics/energy/QuatronCubeMK2I.png"
qc2E.minable = {mining_time = 0.5, result = "QuatronCubeMK2"}
qc2E.energy_source =
{
  type = "electric",
  buffer_capacity = "15kJ",
  usage_priority = "tertiary",
  input_flow_limit = "0J",
  output_flow_limit = "0J",
  render_no_power_icon = false,
  render_no_network_icon = false
}
qc2E.chargable_graphics = { picture = {
    layers =
    {
        {
          filename = "__Mobile_Factory__/graphics/energy/QuatronCubeMK2G.png",
          priority = "high",
          width = 600,
          height = 600,
          shift = {0,-0.3},
          draw_as_glow = true,
          scale = 1/7
      },
      {
          filename = "__Mobile_Factory__/graphics/energy/QuatronCubeMK2E.png",
          priority = "high",
          width = 600,
          height = 600,
          shift = {0,-0.3},
		      scale = 1/7
      },
      {
          filename = "__Mobile_Factory__/graphics/energy/EnergyCubeS.png",
          priority = "high",
          width = 600,
          height = 600,
          shift = {0,-0.3},
          draw_as_shadow = true,
          scale = 1/7
      }
    }
  }
}
data:extend{qc2E}

-- Item --
local qc2I = {}
qc2I.type = "item-with-tags"
qc2I.name = "QuatronCubeMK2"
qc2I.place_result = "QuatronCubeMK2"
qc2I.icon = "__Mobile_Factory__/graphics/energy/QuatronCubeMK2I.png"
qc2I.icon_size = 128
qc2I.subgroup = "QuatronLogistic"
qc2I.order = "b2"
qc2I.stack_size = 10
data:extend{qc2I}

-- Recipe --
local qc2R = {}
qc2R.type = "recipe"
qc2R.name = "QuatronCubeMK2"
qc2R.energy_required = 5
qc2R.enabled = false
qc2R.ingredients =
{
  {type="item", name="CrystalizedCircuit", amount=4},
  {type="item", name="MachineFrame3", amount=4}
}
qc2R.results = {{type="item", name="QuatronCubeMK2", amount=1}}
data:extend{qc2R}


---------------------------------- Quatron Cube MK3 ----------------------------------

-- Entity --
local qc3E = table.deepcopy(qc2E)
qc3E.name = "QuatronCubeMK3"
qc3E.icon = "__Mobile_Factory__/graphics/energy/QuatronCubeMK3I.png"
qc3E.minable = {mining_time = 0.5, result = "QuatronCubeMK3"}
qc3E.energy_source =
{
  type = "electric",
  buffer_capacity = "50kJ",
  usage_priority = "tertiary",
  input_flow_limit = "0J",
  output_flow_limit = "0J",
  render_no_power_icon = false,
  render_no_network_icon = false
}
qc3E.chargable_graphics = { picture = {
    layers =
    {
        {
          filename = "__Mobile_Factory__/graphics/energy/QuatronCubeMK3G.png",
          priority = "high",
          width = 600,
          height = 600,
          shift = {0,-0.3},
          draw_as_glow = true,
          scale = 1/7
      },
      {
          filename = "__Mobile_Factory__/graphics/energy/QuatronCubeMK3E.png",
          priority = "high",
          width = 600,
          height = 600,
          shift = {0,-0.3},
		      scale = 1/7
      },
      {
          filename = "__Mobile_Factory__/graphics/energy/EnergyCubeS.png",
          priority = "high",
          width = 600,
          height = 600,
          shift = {0,-0.3},
          draw_as_shadow = true,
          scale = 1/7
      }
    }
  }
}
data:extend{qc3E}

-- Item --
local qc3I = {}
qc3I.type = "item-with-tags"
qc3I.name = "QuatronCubeMK3"
qc3I.place_result = "QuatronCubeMK3"
qc3I.icon = "__Mobile_Factory__/graphics/energy/QuatronCubeMK3I.png"
qc3I.icon_size = 128
qc3I.subgroup = "QuatronLogistic"
qc3I.order = "b3"
qc3I.stack_size = 10
data:extend{qc3I}

-- Recipe --
local qc3R = {}
qc3R.type = "recipe"
qc3R.name = "QuatronCubeMK3"
qc3R.energy_required = 5
qc3R.enabled = false
qc3R.ingredients =
{
  {type="item", name="EnergyCore", amount=1},
  {type="item", name="MachineFrame3", amount=4}
}
qc3R.results = {{type="item", name="QuatronCubeMK3", amount=1}}
data:extend{qc3R}


---------------------------------- Internal Energy Cube ----------------------------------

-- Entity --
local iecE = table.deepcopy(ec1E)
iecE.name = "InternalEnergyCube"
iecE.icon = "__Mobile_Factory__/graphics/energy/InternalEnergyCubeI.png"
iecE.minable = {mining_time = 1.5, result = "InternalEnergyCube"}
iecE.default_output_signal = {type = "virtual", name = "signal-A"}
iecE.max_health = 1500
iecE.collision_box = {{-2.9, -2.1}, {2.9, 3.7}}
iecE.selection_box = {{-3, -2.2}, {3, 3.8}}
iecE.circuit_wire_connection_point =
{
    wire = {red={0,-2.2}, green={0,-2.2}},
    shadow = {red={-0.05,-2.2}, green={-0.05,-2.2}}
}
iecE.energy_source =
    {
      type = "electric",
      buffer_capacity = "3GJ",
      usage_priority = "tertiary",
      input_flow_limit = "500MW",
      output_flow_limit = "500MW",
      render_no_power_icon = false,
      render_no_network_icon = false
    }
iecE.chargable_graphics = { picture = {
    layers =
    {
        {
          filename = "__Mobile_Factory__/graphics/energy/InternalEnergyCubeG.png",
          priority = "high",
          width = 600,
          height = 600,
          draw_as_glow = true,
          scale = 1/2.25
      },
      {
          filename = "__Mobile_Factory__/graphics/energy/InternalEnergyCubeE.png",
          priority = "high",
          width = 600,
          height = 600,
          scale = 1/2.25
      },
      {
          filename = "__Mobile_Factory__/graphics/energy/EnergyCubeS.png",
          priority = "high",
          width = 600,
          height = 600,
          draw_as_shadow = true,
          scale = 1/2.25
      }
    }
  }
}
data:extend{iecE}

-- Item --
local iecI = table.deepcopy(ec1I)
iecI.name = "InternalEnergyCube"
iecI.place_result = "InternalEnergyCube"
iecI.icon = "__Mobile_Factory__/graphics/energy/InternalEnergyCubeI.png"
iecI.order = "c"
iecI.subgroup = "Energy"
iecI.stack_size = 1
data:extend{iecI}

-- Recipe --
local iecR = {}
iecR.type = "recipe"
iecR.name = "InternalEnergyCube"
iecR.energy_required = 15
iecR.enabled = false
iecR.ingredients =
{
    {type="item", name="EnergyCubeMK1", amount=4},
    {type="item", name="DimensionalCircuit", amount=15},
    {type="item", name="MachineFrame2", amount=10}
}
iecR.results = {{type="item", name="InternalEnergyCube", amount=1}}
data:extend{iecR}

---------------------------------- Internal Quatron Cube ----------------------------------

-- Entity --
local iqcE = table.deepcopy(iecE)
iqcE.name = "InternalQuatronCube"
iqcE.icon = "__Mobile_Factory__/graphics/energy/InternalQuatronCubeI.png"
iqcE.minable = {mining_time = 1.5, result = "InternalQuatronCube"}
iqcE.default_output_signal = {type = "virtual", name = "signal-Q"}
iqcE.energy_source =
    {
      type = "electric",
      buffer_capacity = "1MJ",
      usage_priority = "tertiary",
      input_flow_limit = "0J",
      output_flow_limit = "0J",
      render_no_power_icon = false,
      render_no_network_icon = false
    }
    iqcE.picture = {
    layers =
    {
        {
          filename = "__Mobile_Factory__/graphics/energy/InternalQuatronCubeG.png",
          priority = "high",
          width = 600,
          height = 600,
          draw_as_glow = true,
          scale = 1/2.25
      },
      {
          filename = "__Mobile_Factory__/graphics/energy/InternalQuatronCubeE.png",
          priority = "high",
          width = 600,
          height = 600,
          scale = 1/2.25
      },
      {
          filename = "__Mobile_Factory__/graphics/energy/EnergyCubeS.png",
          priority = "high",
          width = 600,
          height = 600,
          draw_as_shadow = true,
          scale = 1/2.25
      }
    }
  }
data:extend{iqcE}

-- Item --
local iqcI = table.deepcopy(iecI)
iqcI.name = "InternalQuatronCube"
iqcI.place_result = "InternalQuatronCube"
iqcI.icon = "__Mobile_Factory__/graphics/energy/InternalQuatronCubeI.png"
iqcI.order = "c"
iqcI.subgroup = "QuatronLogistic"
iqcI.stack_size = 1
data:extend{iqcI}

-- Recipe --
local iqcR = {}
iqcR.type = "recipe"
iqcR.name = "InternalQuatronCube"
iqcR.energy_required = 15
iqcR.enabled = false
iqcR.ingredients =
{
    {type="item", name="QuatronCubeMK1", amount=4},
    {type="item", name="DimensionalCircuit", amount=15},
    {type="item", name="MachineFrame2", amount=10}
}
iqcR.results = {{type="item", name="InternalQuatronCube", amount=1}}
data:extend{iqcR}




---------------------------------- Tesseract Energy Cube ----------------------------------
-- All placed TesseractEnergyCubes share a single energy pool stored on the MF object.

local tecE = table.deepcopy(ec3E)
tecE.name = "TesseractEnergyCube"
tecE.icon = "__Mobile_Factory__/graphics/energy/EnergyCubeMK3I.png"
tecE.minable = {mining_time = 0.5, result = "TesseractEnergyCube"}
tecE.energy_source =
{
  type = "electric",
  buffer_capacity = "200MJ",
  usage_priority = "tertiary",
  input_flow_limit = "20MW",
  output_flow_limit = "20MW",
  render_no_power_icon = false,
  render_no_network_icon = false
}
tecE.chargable_graphics = { picture = {
  layers =
  {
      {
        filename = "__Mobile_Factory__/graphics/energy/EnergyCubeMK3G.png",
        priority = "high", width = 600, height = 600, shift = {0,-0.3}, draw_as_glow = true, scale = 1/7
      },
      {
        filename = "__Mobile_Factory__/graphics/energy/EnergyCubeMK3E.png",
        priority = "high", width = 600, height = 600, shift = {0,-0.3}, scale = 1/7
      },
      {
        filename = "__Mobile_Factory__/graphics/energy/EnergyCubeS.png",
        priority = "high", width = 600, height = 600, shift = {0,-0.3}, draw_as_shadow = true, scale = 1/7
      }
  }
} }
data:extend{tecE}

-- Item (plain item – energy lives in the shared MF pool, not the item)
local tecI = {}
tecI.type = "item"
tecI.name = "TesseractEnergyCube"
tecI.place_result = "TesseractEnergyCube"
tecI.icon = "__Mobile_Factory__/graphics/energy/EnergyCubeMK3I.png"
tecI.icon_size = 128
tecI.subgroup = "Energy"
tecI.order = "b4"
tecI.stack_size = 10
data:extend{tecI}

-- Recipe
local tecR = {}
tecR.type = "recipe"
tecR.name = "TesseractEnergyCube"
tecR.energy_required = 20
tecR.enabled = false
tecR.ingredients =
{
    {type="item", name="EnergyCubeMK3", amount=3},
    {type="item", name="EnergyCore", amount=2},
    {type="item", name="MachineFrame3", amount=4}
}
tecR.results = {{type="item", name="TesseractEnergyCube", amount=1}}
data:extend{tecR}


---------------------------------- Tesseract Energy Cube Mini ----------------------------------
-- Pure I/O tap into the shared Tesseract Energy pool: same wiring as the large cube (real
-- electric network, 20MW flow), just a tiny 10MJ buffer. Its own capacity is intentionally
-- NOT counted toward the pool's total (see tesseract-energy-cube.lua) - only large cubes do that.

local tecmE = table.deepcopy(ec3E)
tecmE.name = "TesseractEnergyCubeMini"
tecmE.icon = "__Mobile_Factory__/graphics/energy/EnergyCubeMK3I.png"
tecmE.minable = {mining_time = 0.5, result = "TesseractEnergyCubeMini"}
tecmE.energy_source =
{
  type = "electric",
  buffer_capacity = "10MJ",
  usage_priority = "tertiary",
  input_flow_limit = "20MW",
  output_flow_limit = "20MW",
  render_no_power_icon = false,
  render_no_network_icon = false
}
tecmE.chargable_graphics = { picture = {
  layers =
  {
      {
        filename = "__Mobile_Factory__/graphics/energy/EnergyCubeMK3G.png",
        priority = "high", width = 600, height = 600, shift = {0,-0.3}, draw_as_glow = true, scale = 1/7
      },
      {
        filename = "__Mobile_Factory__/graphics/energy/EnergyCubeMK3E.png",
        priority = "high", width = 600, height = 600, shift = {0,-0.3}, scale = 1/7
      },
      {
        filename = "__Mobile_Factory__/graphics/energy/EnergyCubeS.png",
        priority = "high", width = 600, height = 600, shift = {0,-0.3}, draw_as_shadow = true, scale = 1/7
      }
  }
} }
data:extend{tecmE}

-- Item (plain item – energy lives in the shared MF pool, not the item)
local tecmI = {}
tecmI.type = "item"
tecmI.name = "TesseractEnergyCubeMini"
tecmI.place_result = "TesseractEnergyCubeMini"
tecmI.icon = "__Mobile_Factory__/graphics/energy/EnergyCubeMK3I.png"
tecmI.icon_size = 128
tecmI.subgroup = "Energy"
tecmI.order = "b5"
tecmI.stack_size = 10
data:extend{tecmI}

-- Recipe (cheaper than the large cube - a single I/O tap, not a bulk store)
local tecmR = {}
tecmR.type = "recipe"
tecmR.name = "TesseractEnergyCubeMini"
tecmR.energy_required = 10
tecmR.enabled = false
tecmR.ingredients =
{
    {type="item", name="EnergyCubeMK3", amount=1},
    {type="item", name="EnergyCore", amount=1},
    {type="item", name="MachineFrame3", amount=1}
}
tecmR.results = {{type="item", name="TesseractEnergyCubeMini", amount=1}}
data:extend{tecmR}


---------------------------------- Tesseract Quatron Cube ----------------------------------
-- All placed TesseractQuatronCubes share a single quatron pool stored on the MF object.

local tqcE = table.deepcopy(qc3E)
tqcE.name = "TesseractQuatronCube"
tqcE.icon = "__Mobile_Factory__/graphics/energy/QuatronCubeMK3I.png"
tqcE.minable = {mining_time = 0.5, result = "TesseractQuatronCube"}
tqcE.energy_source =
{
  type = "electric",
  buffer_capacity = "200kJ",
  usage_priority = "tertiary",
  input_flow_limit = "0J",
  output_flow_limit = "0J",
  render_no_power_icon = false,
  render_no_network_icon = false
}
tqcE.chargable_graphics = { picture = {
  layers =
  {
      {
        filename = "__Mobile_Factory__/graphics/energy/QuatronCubeMK3G.png",
        priority = "high", width = 600, height = 600, shift = {0,-0.3}, draw_as_glow = true, scale = 1/7
      },
      {
        filename = "__Mobile_Factory__/graphics/energy/QuatronCubeMK3E.png",
        priority = "high", width = 600, height = 600, shift = {0,-0.3}, scale = 1/7
      },
      {
        filename = "__Mobile_Factory__/graphics/energy/EnergyCubeS.png",
        priority = "high", width = 600, height = 600, shift = {0,-0.3}, draw_as_shadow = true, scale = 1/7
      }
  }
} }
data:extend{tqcE}

-- Item (plain item – quatron lives in the shared MF pool, not the item)
local tqcI = {}
tqcI.type = "item"
tqcI.name = "TesseractQuatronCube"
tqcI.place_result = "TesseractQuatronCube"
tqcI.icon = "__Mobile_Factory__/graphics/energy/QuatronCubeMK3I.png"
tqcI.icon_size = 128
tqcI.subgroup = "QuatronLogistic"
tqcI.order = "b4"
tqcI.stack_size = 10
data:extend{tqcI}

-- Recipe
local tqcR = {}
tqcR.type = "recipe"
tqcR.name = "TesseractQuatronCube"
tqcR.energy_required = 20
tqcR.enabled = false
tqcR.ingredients =
{
    {type="item", name="QuatronCubeMK3", amount=3},
    {type="item", name="EnergyCore", amount=2},
    {type="item", name="MachineFrame3", amount=4}
}
tqcR.results = {{type="item", name="TesseractQuatronCube", amount=1}}
data:extend{tqcR}


---------------------------------- Tesseract Quatron Cube Mini ----------------------------------
-- Pure I/O tap into the shared Tesseract Quatron pool: same script-managed buffer as the large
-- cube (I/O flow limit 0J, quatron never touches the native electric network), just a tiny 10k
-- buffer. Its own capacity is intentionally NOT counted toward the pool's total (see
-- tesseract-quatron-cube.lua) - only large cubes do that.

local tqcmE = table.deepcopy(qc3E)
tqcmE.name = "TesseractQuatronCubeMini"
tqcmE.icon = "__Mobile_Factory__/graphics/energy/QuatronCubeMK3I.png"
tqcmE.minable = {mining_time = 0.5, result = "TesseractQuatronCubeMini"}
tqcmE.energy_source =
{
  type = "electric",
  buffer_capacity = "10kJ",
  usage_priority = "tertiary",
  input_flow_limit = "0J",
  output_flow_limit = "0J",
  render_no_power_icon = false,
  render_no_network_icon = false
}
tqcmE.chargable_graphics = { picture = {
  layers =
  {
      {
        filename = "__Mobile_Factory__/graphics/energy/QuatronCubeMK3G.png",
        priority = "high", width = 600, height = 600, shift = {0,-0.3}, draw_as_glow = true, scale = 1/7
      },
      {
        filename = "__Mobile_Factory__/graphics/energy/QuatronCubeMK3E.png",
        priority = "high", width = 600, height = 600, shift = {0,-0.3}, scale = 1/7
      },
      {
        filename = "__Mobile_Factory__/graphics/energy/EnergyCubeS.png",
        priority = "high", width = 600, height = 600, shift = {0,-0.3}, draw_as_shadow = true, scale = 1/7
      }
  }
} }
data:extend{tqcmE}

-- Item (plain item – quatron lives in the shared MF pool, not the item)
local tqcmI = {}
tqcmI.type = "item"
tqcmI.name = "TesseractQuatronCubeMini"
tqcmI.place_result = "TesseractQuatronCubeMini"
tqcmI.icon = "__Mobile_Factory__/graphics/energy/QuatronCubeMK3I.png"
tqcmI.icon_size = 128
tqcmI.subgroup = "QuatronLogistic"
tqcmI.order = "b5"
tqcmI.stack_size = 10
data:extend{tqcmI}

-- Recipe
local tqcmR = {}
tqcmR.type = "recipe"
tqcmR.name = "TesseractQuatronCubeMini"
tqcmR.energy_required = 10
tqcmR.enabled = false
tqcmR.ingredients =
{
    {type="item", name="QuatronCubeMK3", amount=1},
    {type="item", name="EnergyCore", amount=1},
    {type="item", name="MachineFrame3", amount=1}
}
tqcmR.results = {{type="item", name="TesseractQuatronCubeMini", amount=1}}
data:extend{tqcmR}


-- Create Cubes Charge Sprites --
local x = 0
local y = 0
for i = 0, 16 do
	local chargeS = {}
	chargeS.type = "sprite"
	chargeS.name = "CubeChargeSprite" .. i
	chargeS.filename = "__Mobile_Factory__/graphics/energy/ChargeLevel.png"
  chargeS.size = 600
  chargeS.draw_as_glow = true
  chargeS.x = x
  chargeS.y = y
    x = x + 600
    if i == 8 then
        x = 0
        y = 600
    end
	data:extend{chargeS}
end