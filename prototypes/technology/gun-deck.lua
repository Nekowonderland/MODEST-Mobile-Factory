---------------------- Gun Deck Technology ---------------------

local gdT = {}
gdT.name         = "GunDeck"
gdT.type         = "technology"
gdT.icon         = "__base__/graphics/icons/gun-turret.png"
gdT.icon_size    = 64
gdT.unit = {
    count = 500,
    time  = 30,
    ingredients = {
        {"DimensionalSample",  200},
        {"DimensionalCrystal", 1}
    }
}
gdT.prerequisites = {"ControlCenter"}
gdT.effects = {
    {type = "nothing", effect_description = {"description.GunDeck"}},
}
data:extend{gdT}

-- Gun Deck extensions: each one grows the build area by one ring (20x20 → 30x30 → 40x40 → 50x50, --
-- _mfGunDeckSizes). Tiles can't be placed on the Gun Deck, so its size is a combat stat --
local gdeCounts = {500, 750, 1000}
local gdeMilitary = {"military-2", "military-3", "military-4"}
for i = 1, 3 do
    local gdeT = {}
    gdeT.name         = "GunDeckExtension" .. i
    gdeT.type         = "technology"
    gdeT.icon         = "__base__/graphics/technology/gun-turret.png"
    gdeT.icon_size    = 256
    gdeT.upgrade      = true
    gdeT.unit = {
        count = gdeCounts[i],
        time  = 30,
        ingredients = {
            {"DimensionalSample",  200},
            {"DimensionalCrystal", 1}
        }
    }
    gdeT.prerequisites = {i == 1 and "GunDeck" or "GunDeckExtension" .. (i - 1), gdeMilitary[i]}
    gdeT.localised_name = {"technology-name.GunDeckExtension", tostring(i)}
    gdeT.localised_description = {"technology-description.GunDeckExtension"}
    gdeT.effects = {{type = "nothing", effect_description = {"description.GunDeckExtension", tostring(10 + 10 * i)}}}
    data:extend{gdeT}
end
