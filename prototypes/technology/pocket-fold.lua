---------------------- Pocket Fold Technologies ---------------------
-- Design document §13.5 (Planetenfaltung): one research per planet (mod planets included) that lets the --
-- Mobile Factory fold a new factory floor out of that planet (terminal GUI, utils/surface.lua). Created --
-- in data-final-fixes so planets of every mod exist. Nauvis gets none: the starting levels come from there --

for planetName, planet in pairs(data.raw["planet"] or {}) do
    if planetName ~= "nauvis" and planet.hidden ~= true and planet.map_gen_settings ~= nil then
        local prerequisites = {"ControlCenter"}
        if data.raw.technology["planet-discovery-" .. planetName] ~= nil then
            table.insert(prerequisites, "planet-discovery-" .. planetName)
        end
        local pfT = {}
        pfT.name         = "MFPocketFold-" .. planetName
        pfT.type         = "technology"
        if planet.icons ~= nil then
            pfT.icons = table.deepcopy(planet.icons)
        else
            pfT.icon      = planet.icon
            pfT.icon_size = planet.icon_size or 64
        end
        pfT.unit = {
            count = 300,
            time  = 30,
            ingredients = {
                {"DimensionalSample",  200},
                {"DimensionalCrystal", 1}
            }
        }
        pfT.prerequisites = prerequisites
        local planetLocName = planet.localised_name or {"space-location-name." .. planetName}
        pfT.localised_name = {"technology-name.MFPocketFold", planetLocName}
        pfT.localised_description = {"technology-description.MFPocketFold", planetLocName}
        pfT.effects = {{type = "nothing", effect_description = {"description.MFPocketFold", planetLocName}}}
        -- Floor tile of the planet (prototypes/tile/planet-tiles.lua) --
        if data.raw.recipe["DimensionalTile-" .. planetName] ~= nil then
            table.insert(pfT.effects, {type = "unlock-recipe", recipe = "DimensionalTile-" .. planetName})
        end
        data:extend{pfT}
    end
end
