-- FLUID STORAGE HELPERS --
-- Factorio 2.1 removed LuaEntity::fluidbox (LuaFluidBox); the fluid storages are now read and
-- written through methods of the entity, indexed from 1 to LuaEntity::fluids_count.

FB = {}

-- Number of fluid storages of the entity --
function FB.count(ent)
	return ent.fluids_count or 0
end

-- Fluid in the storage i, or nil --
function FB.get(ent, i)
	if i < 1 or i > FB.count(ent) then return nil end
	return ent.get_fluid(i)
end

-- Set the fluid of the storage i (nil or an empty amount clears it) --
function FB.set(ent, i, fluid)
	if fluid == nil or fluid.amount == nil or fluid.amount <= 0 then
		ent.clear_fluid(i)
	else
		ent.set_fluid(i, fluid)
	end
end

-- Capacity of the storage i --
function FB.capacity(ent, i)
	return ent.get_fluid_capacity(i)
end

-- Runtime filter of the storage i (LuaFluidPrototype, e.g. the fluid the current recipe expects), or nil --
function FB.filter(ent, i)
	local ok, filter = pcall(ent.get_fluid_filter, i)
	if ok then return filter end
	return nil
end

-- Prototype of the storage i (LuaFluidBoxPrototype), or nil. A crafting machine can merge several --
-- fluidbox prototypes into one storage (a table of prototypes is returned then): use the first one --
function FB.prototype(ent, i)
	local ok, proto = pcall(ent.get_fluid_box_prototype, i)
	if ok == false or proto == nil then return nil end
	if proto.object_name == nil and proto[1] ~= nil then return proto[1] end
	return proto
end
