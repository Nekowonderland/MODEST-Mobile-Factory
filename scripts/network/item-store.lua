-- ITEM STORE HELPERS --
-- Shared bookkeeping for the Data Network's virtual item storages (Internal Inventory,
-- Deep Storage, Network Storage). Two things live here:
--   * quality-aware keys: every stored entry is keyed by item name AND quality name
--   * an averaged spoil model: instead of tracking every single item, an entry keeps one
--     count-weighted "expiry" tick (the tick at which the average item is fully spoiled).
--     Adding items blends the expiry, taking items hands back the matching spoil_percent,
--     and once game.tick passes the expiry the whole entry turns into its spoil_result.
--     This is an approximation (all items of one entry spoil at the same moment), but it
--     costs one operation per item type instead of one per stack.

IS = IS or {}

IS.defaultQuality = "normal"

-- Prototype data never changes at runtime, so a plain Lua cache (not storage) is safe --
local spoilTicksCache = {}

-- Normalize a quality argument (nil, name string or LuaQualityPrototype) to a name --
function IS.quality(quality)
	if quality == nil then return IS.defaultQuality end
	if type(quality) == "string" then return quality end
	return quality.name or IS.defaultQuality
end

-- Number of qualities a player can actually get (hidden ones like "quality-unknown" don't count). --
-- 1 without a quality mod; quality mods can add or remove qualities, so this is read at runtime --
local qualityCountCache = nil
function IS.qualityCount()
	if qualityCountCache == nil then
		qualityCountCache = 0
		for _, q in pairs(prototypes.quality) do
			if q.hidden ~= true then qualityCountCache = qualityCountCache + 1 end
		end
		qualityCountCache = math.max(1, qualityCountCache)
	end
	return qualityCountCache
end

-- Return the number of ticks a fresh item needs to fully spoil, or 0 if it never spoils --
function IS.spoilTicks(name, quality)
	quality = IS.quality(quality)
	local key = name .. "|" .. quality
	local cached = spoilTicksCache[key]
	if cached ~= nil then return cached end
	local ticks = 0
	local proto = prototypes.item[name]
	if proto ~= nil then
		local ok, result = pcall(proto.get_spoil_ticks, quality)
		if ok and type(result) == "number" then ticks = result end
	end
	spoilTicksCache[key] = ticks
	return ticks
end

-- Return the name of the item this item spoils into, or nil --
function IS.spoilResult(name)
	local proto = prototypes.item[name]
	if proto == nil or proto.spoil_result == nil then return nil end
	return proto.spoil_result.name
end

-- Convert a spoil_percent (0 = fresh, 1 = spoiled) into an absolute expiry tick --
function IS.expiryFromPercent(name, quality, spoilPercent)
	local ticks = IS.spoilTicks(name, quality)
	if ticks <= 0 then return nil end
	local percent = math.max(0, math.min(1, spoilPercent or 0))
	return game.tick + (1 - percent) * ticks
end

-- Convert an absolute expiry tick back into a spoil_percent for the given moment --
function IS.percentFromExpiry(name, quality, expiry)
	if expiry == nil then return 0 end
	local ticks = IS.spoilTicks(name, quality)
	if ticks <= 0 then return 0 end
	local percent = 1 - (expiry - game.tick) / ticks
	-- Never hand out a fully spoiled stack - those get converted by IS.isExpired first --
	return math.max(0, math.min(0.999, percent))
end

-- Blend the expiry of existing items with the expiry of newly added items --
function IS.blendExpiry(oldExpiry, oldCount, newExpiry, newCount)
	if newExpiry == nil then return oldExpiry end
	if oldExpiry == nil or oldCount <= 0 then return newExpiry end
	return (oldExpiry * oldCount + newExpiry * newCount) / (oldCount + newCount)
end

-- Return true if the given expiry tick has been reached --
function IS.isExpired(expiry)
	return expiry ~= nil and game.tick >= expiry
end

-- Read quality and spoil data out of a LuaItemStack --
function IS.stackInfos(stack)
	local quality = (stack.quality and stack.quality.name) or IS.defaultQuality
	local spoil = 0
	local ok, value = pcall(function() return stack.spoil_percent end)
	if ok and type(value) == "number" then spoil = value end
	return quality, spoil
end

-- Build an ItemStackDefinition for LuaInventory.insert(), including quality and spoil --
function IS.stackDef(name, count, quality, spoilPercent)
	local def = {name=name, count=count, quality=IS.quality(quality)}
	if spoilPercent ~= nil and spoilPercent > 0 and IS.spoilTicks(name, quality) > 0 then
		def.spoil_percent = spoilPercent
	end
	return def
end

-- Rich-text icon for an item, with a quality badge when it isn't normal quality --
function IS.richText(name, quality)
	quality = IS.quality(quality)
	if quality == IS.defaultQuality then return "[item=" .. name .. "]" end
	return "[item=" .. name .. ",quality=" .. quality .. "]"
end

-- Return all Items of a LuaInventory as a list of {name=, quality=, count=} --
function IS.inventoryEntries(inv)
	local list = {}
	if inv == nil or inv.valid == false then return list end
	for key, entry in pairs(inv.get_contents()) do
		if type(entry) == "table" and entry.name ~= nil then
			table.insert(list, {name=entry.name, quality=IS.quality(entry.quality), count=entry.count or 0})
		elseif type(entry) == "number" and type(key) == "string" then
			table.insert(list, {name=key, quality=IS.defaultQuality, count=entry})
		end
	end
	return list
end

-- Remove up to count Items of one name/quality from a LuaInventory, stack by stack --
-- Return the amount removed and its count-weighted spoil percent --
-- Stacks carrying unique data (blueprints, items with tags/inventory/entity data) are skipped --
function IS.takeFromInventory(inv, name, quality, count)
	quality = IS.quality(quality)
	local removed, spoilSum = 0, 0
	if inv == nil or inv.valid == false or count <= 0 then return 0, 0 end
	for i = 1, #inv do
		local stack = inv[i]
		if stack.valid_for_read and stack.name == name and IS.quality(stack.quality) == quality and IS.isPlainStack(stack) then
			local stackQuality, spoil = IS.stackInfos(stack)
			local take = math.min(stack.count, count - removed)
			if take >= stack.count then
				stack.clear()
			else
				stack.count = stack.count - take
			end
			removed = removed + take
			spoilSum = spoilSum + take * spoil
			if removed >= count then break end
		end
	end
	return removed, removed > 0 and spoilSum / removed or 0
end

-- Return true if a stack can be stored as a plain counter without losing data --
function IS.isPlainStack(stack)
	if stack.is_blueprint or stack.is_blueprint_book or stack.is_deconstruction_item or stack.is_upgrade_item then return false end
	if stack.is_item_with_tags or stack.is_item_with_inventory or stack.is_item_with_entity_data then return false end
	if stack.is_item_with_label or stack.is_selection_tool then return false end
	if stack.is_armor and stack.grid ~= nil then return false end
	return true
end
