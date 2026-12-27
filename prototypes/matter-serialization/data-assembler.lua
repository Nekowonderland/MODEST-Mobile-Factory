---------------------------------- NETWORK EXPLORER ---------------------------

-- Entity --
local daE = {}
daE.type = "container"
daE.name = "DataAssembler"
daE.icon = "__Mobile_Factory__/graphics/matter-serialization/DataAssemblerI.png"
daE.icon_size = 64
daE.flags = {"placeable-neutral", "player-creation"}
daE.minable = {mining_time = 0.2, result = "DataAssembler"}
daE.max_health = 100
daE.corpse = "small-remnants"
daE.render_not_in_network_icon = false
daE.collision_box = {{-1.4, -1.2}, {1.4, 1.3}}
daE.selection_box = daE.collision_box
daE.inventory_size = 0
daE.open_sound = { filename = "__base__/sound/wooden-chest-open.ogg" }
daE.close_sound = { filename = "__base__/sound/wooden-chest-close.ogg" }
daE.vehicle_impact_sound =  { filename = "__base__/sound/car-wood-impact.ogg", volume = 1.0 }
daE.picture =
    {
      layers =
      {
        {
            filename = "__Mobile_Factory__/graphics/matter-serialization/DataAssemblerE.png",
            priority = "extra-high",
            width = 600,
            height = 600,
            shift = {0,-0.1},
            scale = 1/6
        },
        {
            filename = "__Mobile_Factory__/graphics/matter-serialization/DataAssemblerS.png",
            priority = "high",
            width = 600,
            height = 600,
            shift = {0,-0.1},
            draw_as_shadow = true,
            scale = 1/6
        }
      }
    }
    daE.circuit_wire_connection_point =
{
	wire = {red={0,-1.2}, green={0,-1.2}},
	shadow = {red={-0.05,-1.2}, green={-0.05,-1.2}}
}
daE.circuit_connector_sprites = nil
daE.circuit_wire_max_distance = 20
data:extend{daE}

-- Item --
local daI = {}
daI.type = "item"
daI.name = "DataAssembler"
daI.icon = "__Mobile_Factory__/graphics/matter-serialization/DataAssemblerI.png"
daI.icon_size = 128
daI.place_result = "DataAssembler"
daI.subgroup = "DataSerialization"
daI.order = "h"
daI.stack_size = 5
data:extend{daI}


-- Recipe --
local daR = {}
daR.type = "recipe"
daR.name = "DataAssembler"
daR.energy_required = 4
daR.enabled = false
daR.ingredients =
    {
      {type="item", name="CrystalizedCircuit", amount=10},
      {type="item", name="MachineFrame3", amount=5}
    }
    daR.results = {{type="item", name="DataAssembler", amount=1}}
data:extend{daR}

-- Technologie --
local daT = {}
daT.name = "DataAssembler"
daT.type = "technology"
daT.icon = "__Mobile_Factory__/graphics/matter-serialization/DataAssemblerI.png"
daT.icon_size = 128
daT.unit = {
	count=16,
	time=60,
	ingredients={
		{"DimensionalSample", 100},
		{"DimensionalCrystal", 1}
	}
}
daT.prerequisites = {"MatterSerialization"}
daT.effects = {{type="unlock-recipe", recipe="DataAssembler"}}
data:extend{daT}

-- Create all Sprites --
local daS1 = {}
daS1.type = "sprite"
daS1.name = "DataAssemblerSprite1"
daS1.filename = "__Mobile_Factory__/graphics/matter-serialization/DataAssemblerSprite1.png"
daS1.size = 600
daS1.shift = {0,-0.1}
daS1.scale = 1/6
data:extend{daS1}

local daS2 = {}
daS2.type = "sprite"
daS2.name = "DataAssemblerSprite2"
daS2.filename = "__Mobile_Factory__/graphics/matter-serialization/DataAssemblerSprite2.png"
daS2.size = 600
daS2.shift = {0,-0.1}
daS2.scale = 1/6
data:extend{daS2}

-- Hidden accumulator: acts as the power source on each DA sub-surface.
-- The DA script tops up its energy each tick from NAP.electricCharge.
-- Assemblers on the sub-surface draw from it via the DA-hidden-pole network.
local function makeDaHiddenAcc()
    return {
        type = "accumulator",
        name = "DA-hidden-power-source",
        icon = "__Mobile_Factory__/graphics/matter-serialization/DataAssemblerI.png",
        icon_size = 64,
        flags = {"not-blueprintable", "not-deconstructable"},
        max_health = 1,
        collision_box = {{0, 0}, {0, 0}},
        selection_box = {{0, 0}, {0, 0}},
        collision_mask = {layers = {}},
        selectable_in_game = false,
        circuit_wire_max_distance = 0,
        energy_source = {
            type = "electric",
            buffer_capacity = "50MJ",
            usage_priority = "tertiary",
            input_flow_limit = "100GW",
            output_flow_limit = "100GW",
            render_no_power_icon = false,
            render_no_network_icon = false
        },
        charge_cooldown = 0,
        discharge_cooldown = 0,
        working_sound = nil,
        charge_animation = nil,
        discharge_animation = nil,
        charge_light = nil,
        discharge_light = nil,
        vehicle_impact_sound = nil,
        chargable_graphics = {picture = {layers = {{
            filename = "__Mobile_Factory__/graphics/Alpha.png",
            priority = "high",
            width = 132,
            height = 132,
        }}}}
    }
end
data:extend{makeDaHiddenAcc()}

-- Hidden electric pole: supply_area = 1000 tiles covers the entire DA sub-surface.
-- maximum_wire_distance = 0 so it never tries to connect to other poles.
local daHiddenPole = table.deepcopy(data.raw["electric-pole"]["small-electric-pole"])
daHiddenPole.name = "DA-hidden-pole"
daHiddenPole.flags = {"not-blueprintable", "not-deconstructable"}
daHiddenPole.max_health = 1
daHiddenPole.supply_area_distance = 64
daHiddenPole.maximum_wire_distance = 0
daHiddenPole.collision_box = {{0, 0}, {0, 0}}
daHiddenPole.selection_box = {{0, 0}, {0, 0}}
daHiddenPole.collision_mask = {layers = {}}
daHiddenPole.selectable_in_game = false
daHiddenPole.minable = nil
daHiddenPole.pictures = {
    filename = "__Mobile_Factory__/graphics/Alpha.png",
    priority = "high",
    width = 50,
    height = 50,
    direction_count = 4,
}
data:extend{daHiddenPole}