-- SAND OF OTHER MODS --
-- Every recipe that needs mfSand (Liquid Quatron 3, Silicon) gets one variant per sand Item of another
-- mod: same amounts, unlocked by the same technologies. Runs in data-final-fixes: all Items exist there.
-- Existing saves: enableSandRecipes() (utils/functions.lua) enables the variants of researched recipes.

local sands = {"angels-solid-sand", "sand", "kr-sand"} -- Angel's Refining, Crushing Industry/Bob, Krastorio 2

-- Icon layers of a prototype (recipes without own icon don't occur here) --
local function iconLayers(proto)
	if proto.icons ~= nil then return table.deepcopy(proto.icons) end
	return {{icon=proto.icon, icon_size=proto.icon_size or 64}}
end

-- Recipes first, they are changed while the variants are added --
local recipes = {}
for name, recipe in pairs(data.raw.recipe) do
	if recipe.categories ~= nil and recipe.categories[1] == "Elements" then
		for _, ingredient in pairs(recipe.ingredients or {}) do
			if ingredient.name == "mfSand" then recipes[name] = recipe end
		end
	end
end

for _, sandName in ipairs(sands) do
	local sand = data.raw.item[sandName]
	if sand ~= nil and sand.hidden ~= true then
		for name, recipe in pairs(recipes) do
			local variant = table.deepcopy(recipe)
			variant.name = name .. "-" .. sandName
			variant.localised_name = {"", {"?", {"recipe-name." .. name}, {"fluid-name." .. name}, {"item-name." .. name}}, " [item=" .. sandName .. "]"}
			for _, ingredient in pairs(variant.ingredients) do
				if ingredient.name == "mfSand" then ingredient.name = sandName end
			end
			-- Small sand picture in the corner --
			variant.icons = iconLayers(recipe)
			variant.icon, variant.icon_size = nil, nil
			for _, layer in pairs(iconLayers(sand)) do
				layer.scale = 16 / (layer.icon_size or 64)
				layer.shift = {8, 8}
				table.insert(variant.icons, layer)
			end
			-- Recycling and "how is it made" stay with the original recipe --
			variant.auto_recycle = false
			data:extend{variant}
			for _, technology in pairs(data.raw.technology) do
				for _, effect in pairs(table.deepcopy(technology.effects or {})) do
					if effect.type == "unlock-recipe" and effect.recipe == name then
						table.insert(technology.effects, {type="unlock-recipe", recipe=variant.name})
					end
				end
			end
		end
	end
end
