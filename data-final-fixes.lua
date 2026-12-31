require("prototypes/animation/RCLProjectile.lua")

table.insert(data.raw["technology"]["solar-energy"].effects, { type = "unlock-recipe", recipe = "BasicSolarPanel"})
-- Highlight Resources --
for _, ore in pairs(data.raw.resource) do
	ore.highlight = true
end

-- Make Dimensional Lab accept all materials --
if settings.startup["MF-lab-science-packs"].value == "all" then
	local inputsTable = {}
	local seen = {}
	for _, lab in pairs(data.raw.lab) do
		if lab.inputs then
			for _, name in pairs(lab.inputs) do
				if not seen[name] then
					seen[name] = true
					table.insert(inputsTable, name)
				end
			end
		end
	end
	data.raw.lab.DimensionalLab.inputs = inputsTable

elseif settings.startup["MF-lab-science-packs"].value == "add vanilla" then
	local inputsTable = {}
	local seen = {}
	local basicLab = data.raw.lab.lab
	local dimLab = data.raw.lab.DimensionalLab
	if basicLab and basicLab.inputs then
		for _, name in pairs(dimLab.inputs) do
			if not seen[name] then seen[name] = true; table.insert(inputsTable, name) end
		end
		for _, name in pairs(basicLab.inputs) do
			if not seen[name] then seen[name] = true; table.insert(inputsTable, name) end
		end
		dimLab.inputs = inputsTable
	else
		log("Basic lab is missing, couldn't add science packs to Dimensional Lab.")
	end

elseif settings.startup["MF-lab-science-packs"].value == "dimensional only" then
	-- Do Nothing --
end

-- Space Exploration compatibility: no longer needed in F2 (SE not compatible with F2)
-- F2: removed "layer-52" and "layer-15" (Space Exploration specific layers)
-- if mods["space-exploration"] then
-- 	log("Fixing Space Exploration Collition Mask")
-- 	data.raw["simple-entity-with-owner"].MFDeploy.collision_mask = {"player-layer", "train-layer", "consider-tile-transitions", "layer-52", "not-colliding-with-itself", "layer-15"}
-- end

-- Increate the Stack Size of all Resources --
for _, resource in pairs(data.raw.resource) do
	if resource.minable ~= nil then
		if resource.minable.result ~= nil then
			if data.raw.item[resource.minable.result] ~= nil and data.raw.item[resource.minable.result].stack_size ~= nil and data.raw.item[resource.minable.result].stack_size < 1000 then
				data.raw.item[resource.minable.result].stack_size = 1000
				log("Increased stack size of " .. resource.minable.result)
			end
		elseif resource.minable.results ~= nil then
			for _, result in pairs(resource.minable.results) do
				if data.raw.item[result.name] ~= nil and data.raw.item[result.name].stack_size ~= nil and data.raw.item[result.name].stack_size < 1000 then
					data.raw.item[result.name].stack_size = 1000
					log("Increased stack size of " .. result.name)
				end
			end
		end
	end
end

-- F2: MFDeploy keeps empty collision_mask {layers={}} so it can be placed on top of the
-- parked MobileFactory. The F1 trick (copying MF's mask + not-colliding-with-itself) no
-- longer works in F2 because that flag only prevents same-prototype collisions.

-- Merged from former MF_Base mod: add MF_Base resources to planet map generation settings --
-- Dimensional Ore/Fluid spawn on every planet (incl. mod planets), so the pocket can be
-- fuelled anywhere; outside Nauvis rarer and poorer (default slider values of the planet) --
local mf_resources = {"DimensionalOre", "DimensionalFluid"}
local mf_offPlanetControl = {frequency = 0.5, size = 0.75, richness = 0.5}

for planetName, planet in pairs(data.raw["planet"] or {}) do
  local map_gen = planet.map_gen_settings
  -- hidden planets are helper surfaces of other mods (e.g. Factorissimo travel surface) --
  if map_gen and planet.hidden ~= true then
    -- Register in autoplace_controls so the sliders appear in the map editor
    map_gen.autoplace_controls = map_gen.autoplace_controls or {}
    for _, name in pairs(mf_resources) do
      if not map_gen.autoplace_controls[name] then
        map_gen.autoplace_controls[name] = planetName == "nauvis" and {} or table.deepcopy(mf_offPlanetControl)
      end
    end

    -- Register in autoplace_settings.entity.settings so the resource spawns on the planet
    map_gen.autoplace_settings = map_gen.autoplace_settings or {}
    map_gen.autoplace_settings["entity"] = map_gen.autoplace_settings["entity"] or {settings = {}}
    local entity_settings = map_gen.autoplace_settings["entity"].settings
    if entity_settings == nil then
      entity_settings = {}
      map_gen.autoplace_settings["entity"].settings = entity_settings
    end
    for _, name in pairs(mf_resources) do
      if not entity_settings[name] then
        entity_settings[name] = {}
      end
    end
  end
end
require("prototypes/network/quality-card.lua")
require("prototypes/network/stasis-card.lua")
require("prototypes/network/interplanetary-uplink.lua")
-- One floor tile per planet, then one Pocket Fold research per planet that unlocks it --
-- (both need every planet of every mod) --
require("prototypes/tile/planet-tiles.lua")
require("prototypes/technology/pocket-fold.lua")
-- Sand of other mods as an alternative to mfSand --
require("prototypes/compat/sand.lua")
-- Invisible copies of every turret for the Gun Deck (needs the turrets of every mod) --
require("prototypes/entity/gun-deck-twins.lua")
