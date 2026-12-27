---------------------- Dimensional Anchor Technology ---------------------
-- Design document §22: places the Dimensional Anchor in the Control Room. From then on the levels --
-- of the Mobile Factory cost upkeep (map setting MF-anchor-enabled) and can be folded to rest --

local ancT = {}
ancT.name         = "MFDimensionalAnchor"
ancT.type         = "technology"
ancT.icon         = "__Mobile_Factory__/graphics/network/anchor-icon.png"
ancT.icon_size    = 64
ancT.unit = {
    count = 150,
    time  = 30,
    ingredients = {
        {"DimensionalSample",  200},
        {"DimensionalCrystal", 1}
    }
}
ancT.prerequisites = {"ControlCenter"}
ancT.effects = {{type = "nothing", effect_description = {"description.MFDimensionalAnchor"}}}
data:extend{ancT}
