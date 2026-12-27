---------------------------------------------------------- MF TERMINAL ----------------------------------------------------------
-- Central terminal of a Mobile Factory level (design document §21). One per level (factory floor,
-- Control Room, Gun Deck, Energy Deck). It is an electric pole: player poles in reach connect to it,
-- and the script wires all terminals of a Mobile Factory together across the surfaces (copper, red,
-- green), so the whole Mobile Factory is one electric and one circuit network.
-- Graphics: console 4x2 tiles from two renders (switched off / on), built by
-- Debug/graphics/convert_terminal_layers.py: the entity shows the dark console, its lights (screen,
-- keys, antenna tips, core) are an animation drawn by script (TRM:updateLights) and go out while
-- the level is at rest. Sizes, offsets and antenna tips come generated from terminal-layout.lua.

require("utils/network-config.lua")
local cfg = _mfNetworkConfig.terminal
local path = "__Mobile_Factory__/graphics/network/"
local layout = require("prototypes.entity.terminal-layout")
local W, H = layout.width, layout.height
-- The sprite's bottom edge sits on the bottom of the 4x2 box (y = +1) --
local shift = {layout.shiftX, 1 - (H / 64) / 2}
-- Wire points on the two antennas (sprite pixels → tiles) --
local function point(px, py, dx, dy)
	return {shift[1] + (px - W / 2) / 64 + (dx or 0), shift[2] - H / 128 + py / 64 + (dy or 0)}
end
local left, right = layout.antennas[1], layout.antennas[2]

-- Entity --
local tE = table.deepcopy(data.raw["electric-pole"]["DimensionalSubstation"])
tE.name = "MFTerminal"
tE.icons = {{icon=path .. "terminal-icon.png", icon_size=64}}
tE.icon = nil
tE.minable = {mining_time = 1, result = "MFTerminal"}
tE.max_health = 1000
tE.collision_box = {{-1.9, -0.9}, {1.9, 0.9}}
tE.selection_box = {{-2, -1}, {2, 1}}
tE.drawing_box_vertical_extension = 2
tE.maximum_wire_distance = cfg.wireDistance
tE.supply_area_distance = cfg.supplyDistance
tE.fast_replaceable_group = nil
tE.next_upgrade = nil
tE.pictures = {
	layers = {
		{filename=path .. "terminal.png", priority="high", width=W, height=H, direction_count=1, shift=shift, scale=0.5},
		{filename=path .. "terminal-shadow.png", priority="high", width=layout.shadowWidth, height=H, direction_count=1, shift={shift[1] + (layout.shadowWidth - W) / 128, shift[2]}, scale=0.5, draw_as_shadow=true},
	}
}
tE.connection_points = {{
	wire = {copper=point(left[1], left[2]), red=point(right[1], right[2], -0.08), green=point(right[1], right[2], 0.08)},
	shadow = {copper=point(left[1], left[2], 2.2, 1.6), red=point(right[1], right[2], 2.12, 1.6), green=point(right[1], right[2], 2.28, 1.6)},
}}
data:extend{tE}

-- Lights of the console (screen with scan line, blinking antenna tips, pulsing core) --
data:extend{{
	type = "animation",
	name = "MFTerminalLights",
	filename = path .. "terminal-lights.png",
	width = layout.lights.width, height = layout.lights.height,
	frame_count = layout.lights.frames, line_length = layout.lights.columns,
	shift = shift, scale = 0.5, draw_as_glow = true, blend_mode = "additive",
	animation_speed = 0.2,
}}

-- Item --
data:extend{{
	type = "item",
	name = "MFTerminal",
	place_result = "MFTerminal",
	icons = tE.icons,
	subgroup = "DataSerialization",
	order = "a0",
	stack_size = 4,
}}

-- Recipe: available from the start, so a lost terminal can always be replaced --
data:extend{{
	type = "recipe",
	name = "MFTerminal",
	energy_required = 5,
	enabled = true,
	ingredients = {
		{type="item", name="DimensionalPlate", amount=10},
		{type="item", name="copper-cable", amount=20},
		{type="item", name="electronic-circuit", amount=10},
	},
	results = {{type="item", name="MFTerminal", amount=1}},
}}
