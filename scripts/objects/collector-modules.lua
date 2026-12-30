-- MODULES OF THE RESOURCES COLLECTOR --
-- Extends RCL (resources-collector.lua). The Collector mines with a script, so its modules are only
-- saved in obj.modules = {[slot] = {name=, quality=}} and work like in a mining drill:
--   speed / consumption   more or less per update, Quatron per field
--   productivity          more products out of the same field, plus the Mining Productivity research
--   quality               a share of the products gets a better quality (quality mod)
-- The quality of the Collector itself saves the fields, like the one of a drill.

-- How long the summed up values are used before research and qualities are read again --
local refreshTicks = 300

-- {speed, consumption, productivity, quality, drain, chances = {{quality, chance}, ...}} --
function RCL.effects(obj)
	local effects = obj.effects
	if effects ~= nil and game.tick - effects.tick < refreshTicks then return effects end
	local sum = {speed=0, consumption=0, productivity=0, quality=0}
	for slot, module in pairs(obj.modules or {}) do
		local proto = prototypes.item[module.name]
		if proto == nil or proto.type ~= "module" then
			-- Its mod was removed --
			obj.modules[slot] = nil
		else
			module.quality = IS.knownQuality(module.quality)
			for name, value in pairs(proto.get_module_effects(module.quality) or {}) do
				if sum[name] ~= nil then sum[name] = sum[name] + value end
			end
		end
	end
	local force = obj.ent.force
	effects = {
		tick = game.tick,
		speed = math.max(0.2, 1 + sum.speed),
		consumption = math.max(0.2, 1 + sum.consumption),
		productivity = math.max(0, sum.productivity + force.mining_drill_productivity_bonus),
		quality = math.max(0, sum.quality),
		drain = obj.ent.quality.mining_drill_resource_drain_multiplier or 1,
		chances = {},
	}
	if effects.quality > 0 then
		local chances = prototypes.quality[IS.defaultQuality].get_roll_chances(effects.quality, force)
		for name, chance in pairs(chances) do
			if name ~= IS.defaultQuality and chance > 0 then table.insert(effects.chances, {quality=name, chance=chance}) end
		end
		table.sort(effects.chances, function(x, y) return IS.qualityLevel(x.quality) > IS.qualityLevel(y.quality) end)
	end
	obj.effects = effects
	return effects
end

-- Whole part of a number, the rest is saved and added next time --
function RCL.carry(obj, key, value)
	obj.carries = obj.carries or {}
	value = value + (obj.carries[key] or 0)
	local whole = math.floor(value + 1e-6)
	obj.carries[key] = value - whole
	return whole
end

-- Put mined Items into the chest, return how many fit --
function RCL.insertOre(obj, name, count)
	if count <= 0 then return 0 end
	local inserted, normal = 0, count
	for _, roll in ipairs(RCL.effects(obj).chances) do
		-- One roll for the whole batch: the average, the rest by chance --
		local wanted = count * roll.chance
		local better = math.floor(wanted)
		if math.random() < wanted - better then better = better + 1 end
		better = math.min(better, normal)
		if better > 0 then
			inserted = inserted + obj.chest.insert({name=name, count=better, quality=roll.quality})
			normal = normal - better
		end
	end
	if normal > 0 then inserted = inserted + obj.chest.insert({name=name, count=normal}) end
	return inserted
end

-------------------------------------------------- Window --------------------------------------------------

-- Module in the cursor: into the slot, the old one goes to the player. Empty cursor: take it out --
function RCL.moduleClicked(obj, slot, player)
	if player == nil or slot == nil or slot < 1 or slot > _mfRCLModuleSlots then return end
	obj.modules = obj.modules or {}
	local cursor = player.cursor_stack
	local new = nil
	if cursor ~= nil and cursor.valid_for_read then
		if cursor.type ~= "module" then return end
		new = {name=cursor.name, quality=cursor.quality.name}
	end
	local old = obj.modules[slot]
	-- No room for the old one: nothing changes --
	if old ~= nil and player.insert({name=old.name, count=1, quality=old.quality}) < 1 then return end
	if new ~= nil then cursor.count = cursor.count - 1 end
	obj.modules[slot] = new
	obj.effects = nil
end

function RCL.updateModules(obj, GUITable)
	local flow = GUITable.vars["R.C.L.Modules"]
	if flow == nil or flow.valid == false then return end
	local key = ""
	for slot = 1, _mfRCLModuleSlots do
		local module = obj.modules and obj.modules[slot]
		key = key .. (module ~= nil and module.name .. "/" .. module.quality or "-") .. ";"
	end
	if GUITable.vars["R.C.L.ModuleKey"] == key then return end
	GUITable.vars["R.C.L.ModuleKey"] = key
	flow.clear()
	for slot = 1, _mfRCLModuleSlots do
		local module = obj.modules and obj.modules[slot]
		local proto = module ~= nil and prototypes.item[module.name] or nil
		local sprite = proto ~= nil and "item/" .. module.name or "utility/empty_module_slot"
		local tooltip = proto ~= nil and {"", IS.richText(module.name, module.quality), " ", {"gui-description.DAModuleTT", proto.localised_name}} or {"gui-description.RCLEmptyModuleTT"}
		GAPI.addButton(GUITable, "R.C.L.ModuleSlot" .. slot, flow, sprite, sprite, tooltip, 32, false, true, nil, proto ~= nil and "MF_Fake_Button_Green" or "MF_Fake_Button_Red", {ID=obj.entID, slot=slot})
	end
end

-- One line per value that is not the default --
function RCL.addEffectLabels(obj, GUITable, parent)
	local effects = RCL.effects(obj)
	local function line(name, value)
		if math.abs(value) < 0.0005 then return end
		GAPI.addLabel(GUITable, "", parent, {"gui-description.RCLEffect" .. name, string.format("%+.4g", value * 100)}, _mfOrange, {"gui-description.RCLEffect" .. name .. "TT"})
	end
	line("Quatron", effects.consumption - 1)
	line("Products", effects.productivity)
	line("Drain", effects.drain - 1)
	local better = 0
	for _, roll in ipairs(effects.chances) do better = better + roll.chance end
	line("Quality", better)
end

-------------------------------------------------- Item tags --------------------------------------------------

function RCL.modulesToTags(obj)
	local list = {}
	for slot = 1, _mfRCLModuleSlots do
		local module = obj.modules and obj.modules[slot]
		if module ~= nil then table.insert(list, {slot=slot, name=module.name, quality=module.quality}) end
	end
	return #list > 0 and list or nil
end

function RCL.tagsToModules(obj, list)
	obj.modules, obj.effects = {}, nil
	for _, entry in pairs(list or {}) do
		if prototypes.item[entry.name] ~= nil then obj.modules[entry.slot] = {name=entry.name, quality=IS.knownQuality(entry.quality)} end
	end
end
