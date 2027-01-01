---------------------------------- DIMENSIONAL ANCHOR ----------------------------------
-- Design document §22: the crystal in the Control Room that keeps all levels of a Mobile Factory --
-- folded. Created by script (research MFDimensionalAnchor), can't be mined or destroyed. Its small --
-- inventory is the emergency input for Dimensional Crystals (inserters or the button in its GUI). --
-- Graphics: Debug/graphics/convert_anchor_layers.py (renders anchor_platform/_crystal/_full.jpeg). --
-- The entity shows the base, the crystal with its ring floats above as animation drawn by script --
-- (ANC:updateCrystal), sizes and offsets come generated from dimensional-anchor-layout.lua --

-- Base W x H at scale 0.5, the 6x6 footprint (as big as the core cubes) is the lower 384x384 part, --
-- the shadow is wider to the right --
local layout = require("prototypes.entity.dimensional-anchor-layout")
local W, H, SW = layout.base.width, layout.base.height, layout.base.shadowWidth
local shiftY = (H / 2 - (H - 192)) / 64

local ancE = {}
ancE.type = "container"
ancE.name = "MFDimensionalAnchor"
ancE.icon = "__MODEST_Factory__/graphics/network/anchor-icon.png"
ancE.icon_size = 64
ancE.flags = {"placeable-neutral", "player-creation", "not-blueprintable", "not-deconstructable", "not-rotatable"}
ancE.max_health = 5000
ancE.collision_box = {{-2.9, -2.9}, {2.9, 2.9}}
ancE.selection_box = {{-3, -3}, {3, 3}}
ancE.inventory_size = 8
ancE.inventory_type = "with_filters_and_bar"
ancE.render_not_in_network_icon = false
ancE.open_sound = {filename = "__base__/sound/machine-open.ogg", volume = 0.5}
ancE.close_sound = {filename = "__base__/sound/machine-close.ogg", volume = 0.5}
ancE.picture = {
	layers = {
		{filename = "__MODEST_Factory__/graphics/network/anchor.png", priority = "high", width = W, height = H, shift = {0, shiftY}, scale = 0.5},
		{filename = "__MODEST_Factory__/graphics/network/anchor-glow.png", priority = "high", width = W, height = H, shift = {0, shiftY}, scale = 0.5, draw_as_glow = true, blend_mode = "additive"},
		{filename = "__MODEST_Factory__/graphics/network/anchor-shadow.png", priority = "high", width = SW, height = H, shift = {(SW - W) / 2 / 64, shiftY}, scale = 0.5, draw_as_shadow = true},
	}
}
data:extend{ancE}

-- Crystal and ring floating above the base (frames: float up and down, cracks pulse) --
local cry = layout.crystal
local function crystalLayer(file, glow)
	return {
		filename = "__MODEST_Factory__/graphics/network/" .. file,
		width = cry.width, height = cry.height, frame_count = cry.frames, line_length = cry.columns,
		shift = cry.shift, scale = 0.5, draw_as_glow = glow or nil, blend_mode = glow and "additive" or nil,
	}
end
data:extend{{
	type = "animation",
	name = "MFDimensionalAnchorCrystal",
	layers = {crystalLayer("anchor-crystal.png"), crystalLayer("anchor-crystal-glow.png", true)},
	animation_speed = 0.25,
}}
