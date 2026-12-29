---------------------- CRYSTALLISER ----------------------

-- Entity --
local cE = {}
cE.type = "assembling-machine"
cE.name = "Crystallizer"
cE.icon = "__Mobile_Factory__/graphics/items/Crystallizer.png"
cE.icon_size = 32
cE.flags = {"placeable-neutral", "placeable-player", "player-creation"}
cE.minable = {mining_time = 0.2, result = "Crystallizer"}
cE.max_health = 350
cE.dying_explosion = "medium-explosion"
cE.corpse = "medium-remnants"
cE.alert_icon_shift = util.by_pixel(-3, -12)
cE.resistances =
    {
      {
        type = "fire",
        percent = 70
      }
    }
cE.fluid_boxes =
    {
      {
        production_type = "input",
        volume = 100,
        pipe_connections = {{ flow_direction="input", direction=defines.direction.north, position = {0, -1} }},
        secondary_draw_orders = { north = -1 }
      },
      {
        production_type = "output",
        volume = 100,
        pipe_connections = {{ flow_direction="output", direction=defines.direction.south, position = {0, 1} }},
        secondary_draw_orders = { north = -1 }
      },
    }
cE.fluid_boxes_off_when_no_fluid_recipe = true
cE.collision_box = {{-1.2, -1.2}, {1.2, 1.2}}
cE.selection_box = {{-1.5, -1.5}, {1.5, 1.5}}
cE.graphics_set =
    {
      animation =
      {
        layers =
        {
          {
              filename = "__Mobile_Factory__/graphics/entities/Crystallizer.png",
              priority = "high",
              width = 214,
              height = 218,
              frame_count = 32,
              line_length = 8,
              shift = util.by_pixel(0, 4),
              scale = 0.5
          },
          -- Factorio 2.1: new assembler graphics, the shadow is one frame with its size in a sidecar file --
          util.sprite_load("__base__/graphics/entity/assembling-machine-2/assembling-machine-2-shadow",
          {
              priority = "high",
              repeat_count = 32,
              draw_as_shadow = true,
              scale = 0.5
          })
        }
      }
    }
cE.open_sound = { filename = "__base__/sound/machine-open.ogg", volume = 0.85 }
cE.close_sound = { filename = "__base__/sound/machine-close.ogg", volume = 0.75 }
cE.vehicle_impact_sound =  { filename = "__base__/sound/car-metal-impact.ogg", volume = 0.65 }
cE.working_sound =
    {
      sound =
      {
        {
          filename = "__base__/sound/assembling-machine-t2-1.ogg",
          volume = 0.8
        },
        {
          filename = "__base__/sound/assembling-machine-t2-2.ogg",
          volume = 0.8
        }
      },
      idle_sound = { filename = "__base__/sound/idle1.ogg", volume = 0.6 },
      apparent_volume = 1.5
    }
cE.crafting_categories = {"DimensionalCrystallizaton"}

cE.crafting_speed = 1
cE.energy_source =
    {
      type = "electric",
      usage_priority = "secondary-input",
      emissions_per_minute = {pollution=3}
    }
cE.energy_usage = "800kW"
cE.module_slots = 2
cE.allowed_effects = {"consumption", "speed", "productivity", "pollution"}
-- MK1 → MK2 → MK3 by placing on top or with the upgrade planner --
cE.fast_replaceable_group = "Crystallizer"
cE.next_upgrade = "CrystallizerMK2"
data:extend{cE}

-- Item --
local cI = {}
cI.type = "item"
cI.name = "Crystallizer"
cI.icon = "__Mobile_Factory__/graphics/items/Crystallizer.png"
cI.icon_size = 32
cI.place_result = "Crystallizer"
cI.subgroup = "MFStructure"
cI.order = "c"
cI.stack_size = 5
data:extend{cI}

-- Recipe --
local cR = {}
cR.type = "recipe"
cR.name = "Crystallizer"
cR.energy_required = 5
cR.enabled = false
cR.ingredients =
    {
      {type="item", name="MachineFrame2", amount=8},
      {type="item", name="DimensionalCircuit", amount=35}
    }
cR.results = {{type="item", name="Crystallizer", amount=1}}
data:extend{cR}

---------------------- MK2 / MK3 ----------------------
-- Factorio can't add module slots to a placed machine by research, so more slots are own machines --
local function crystallizerMK(def)
	local icons = {{icon=cE.icon, icon_size=cE.icon_size, tint=def.tint}}

	local ent = table.deepcopy(cE)
	ent.name = def.name
	ent.icon, ent.icon_size = nil, nil
	ent.icons = icons
	ent.minable.result = def.name
	ent.max_health = def.health
	ent.crafting_speed = def.speed
	ent.energy_usage = def.energy
	ent.energy_source.emissions_per_minute = {pollution=def.pollution}
	ent.module_slots = def.modules
	ent.next_upgrade = def.next
	ent.graphics_set.animation.layers[1].tint = def.tint

	local item = table.deepcopy(cI)
	item.name = def.name
	item.icon, item.icon_size = nil, nil
	item.icons = icons
	item.place_result = def.name
	item.order = def.order

	local recipe = table.deepcopy(cR)
	recipe.name = def.name
	recipe.ingredients = def.ingredients
	recipe.results = {{type="item", name=def.name, amount=1}}

	data:extend{ent, item, recipe, {
		type = "technology",
		name = def.name,
		icons = icons,
		unit = {count=def.count, time=60, ingredients={{"DimensionalSample", def.sample}, {"DimensionalCrystal", def.crystal}}},
		prerequisites = {def.prerequisite},
		effects = {{type="unlock-recipe", recipe=def.name}}
	}}
end

crystallizerMK{name="CrystallizerMK2", next="CrystallizerMK3", order="c-2", tint={r=0.6, g=0.8, b=1},
	speed=1.5, modules=3, energy="1300kW", pollution=4, health=400,
	ingredients={{type="item", name="Crystallizer", amount=1}, {type="item", name="CrystalizedCircuit", amount=10}, {type="item", name="MachineFrame3", amount=4}},
	count=20, sample=200, crystal=1, prerequisite="DimensionalCrystal"}

crystallizerMK{name="CrystallizerMK3", order="c-3", tint={r=1, g=0.72, b=0.38},
	speed=2, modules=4, energy="2MW", pollution=5, health=450,
	ingredients={{type="item", name="CrystallizerMK2", amount=1}, {type="item", name="CrystalizedCircuit", amount=25}, {type="item", name="MachineFrame3", amount=8}},
	count=40, sample=400, crystal=3, prerequisite="CrystallizerMK2"}
