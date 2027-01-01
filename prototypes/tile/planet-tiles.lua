---------------------- PLANET TILES ---------------------
-- Design document §13.5 (Planetenfaltung): every folded planet floor is extended with its own tile, a --
-- slightly tinted copy of the DimensionalTile. Only placeable on the floor of its planet (tilesWasPlaced, --
-- utils/place-and-remove.lua), unlocked by the Pocket Fold research of the planet (pocket-fold.lua). --
-- Created in data-final-fixes so planets of every mod exist --

-- Extra ingredient per planet (startup setting MF-tile-planet-resources), tint of the tile --
local planetTiles = {
	vulcanus = {item="calcite", tint={1, 0.62, 0.42}},
	fulgora  = {item="scrap",   tint={0.82, 0.66, 1}},
	gleba    = {item="stone",   tint={0.72, 1, 0.6}},
	aquilo   = {item="ice",     tint={0.62, 0.86, 1}},
}
local defaultTint = {0.85, 0.85, 0.85}
local withResource = settings.startup["MF-tile-planet-resources"].value == true

for planetName, planet in pairs(data.raw["planet"] or {}) do
	if planetName ~= "nauvis" and planet.hidden ~= true and planet.map_gen_settings ~= nil then
		local info = planetTiles[planetName] or {}
		local tint = info.tint or defaultTint
		local name = "DimensionalTile-" .. planetName
		local planetLocName = planet.localised_name or {"space-location-name." .. planetName}

		-- Tile --
		local tE = table.deepcopy(data.raw.tile["DimensionalTile"])
		tE.name = name
		tE.minable = {mining_time = 0.1, result = name}
		tE.tint = tint
		local mc = tE.map_color or {r=0.5, g=0.5, b=0.5}
		tE.map_color = {r=(mc.r or mc[1]) * tint[1], g=(mc.g or mc[2]) * tint[2], b=(mc.b or mc[3]) * tint[3]}
		tE.localised_name = {"tile-name.DimensionalTilePlanet", planetLocName}
		data:extend{tE}

		-- Item --
		local tI = table.deepcopy(data.raw.item["DimensionalTile"])
		tI.name = name
		tI.icon = nil
		tI.icon_size = nil
		tI.icons = {{icon = "__MODEST_Factory__/graphics/icons/DimensionalTileI.png", icon_size = 128, tint = tint}}
		tI.order = "c-" .. planetName
		tI.place_as_tile = {result = name, condition_size = 1, condition = {layers = {water_tile = true}}}
		tI.localised_name = {"item-name.DimensionalTilePlanet", planetLocName}
		tI.localised_description = {"item-description.DimensionalTilePlanet", planetLocName}
		data:extend{tI}

		-- Recipe: 6 DimensionalOre + 2 of the planet's resource, 8 DimensionalOre on unknown planets --
		local ingredients = {{type="item", name="DimensionalOre", amount=8}}
		if withResource and info.item ~= nil and data.raw.item[info.item] ~= nil then
			ingredients = {{type="item", name="DimensionalOre", amount=6}, {type="item", name=info.item, amount=2}}
		end
		data:extend{{
			type = "recipe",
			name = name,
			enabled = false,
			energy_required = 1.3,
			ingredients = ingredients,
			results = {{type="item", name=name, amount=1}},
			localised_name = {"item-name.DimensionalTilePlanet", planetLocName},
		}}
	end
end
