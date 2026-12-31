-- ITEM STORE HELPERS --
-- Shared bookkeeping for the Data Network's virtual item storages (Internal Inventory,
-- Deep Storage, Network Storage). Two things live here:
--   * quality-aware keys: every stored entry is keyed by item name AND quality name
--   * the spoil model: instead of tracking every single item, an entry keeps about ten age
--     groups with one average "expiry" tick each (see "Age groups" below). Only the oldest
--     group turns into the spoil result, machines take the oldest Items first.
--     It costs one operation per item type instead of one per stack.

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

-------------------------------------------------- Age groups --------------------------------------------------
-- An entry of any storage: {count=n} for Items that never spoil, else {count=n, batches={{count=,
-- expiry=}, ...}}, oldest first. Items of a similar age share a group (average expiry inside of it),
-- so only the oldest group spoils at a time and an entry never holds more than about 2 x ageGroups.

local ageGroups = 10

-- Return the shelf life of the entry or nil. Converts entries of old saves ({count, expiry}) --
local function prepare(entry, name, quality)
	local ticks = IS.spoilTicks(name, quality)
	if ticks <= 0 then
		entry.batches, entry.expiry = nil, nil
		return nil
	end
	if entry.batches == nil then
		entry.batches = {}
		if entry.count > 0 then entry.batches[1] = {count=entry.count, expiry=entry.expiry or game.tick + ticks} end
		entry.expiry = nil
	end
	return ticks
end

-- Add Items to an entry (nil = new one), return the entry --
function IS.entryAdd(entry, name, quality, count, spoilPercent)
	entry = entry or {count=0}
	local ticks = prepare(entry, name, quality)
	entry.count = entry.count + count
	if ticks == nil or count <= 0 then return entry end
	local expiry = IS.expiryFromPercent(name, quality, spoilPercent)
	local position, nearest, distance = #entry.batches + 1, nil, ticks / ageGroups / 2
	for i, batch in ipairs(entry.batches) do
		local d = math.abs(batch.expiry - expiry)
		if d <= distance then nearest, distance = batch, d end
		if batch.expiry > expiry then position = math.min(position, i) end
	end
	if nearest ~= nil then
		nearest.expiry = IS.blendExpiry(nearest.expiry, nearest.count, expiry, count)
		nearest.count = nearest.count + count
	else
		table.insert(entry.batches, position, {count=count, expiry=expiry})
	end
	return entry
end

-- Take Items out, the oldest first or the freshest first. Return the amount and its spoil percent --
function IS.entryTake(entry, name, quality, count, fresh)
	local ticks = prepare(entry, name, quality)
	count = math.min(count, entry.count)
	if count <= 0 then return 0, 0 end
	entry.count = entry.count - count
	if ticks == nil then return count, 0 end
	local left, spoilSum = count, 0
	while left > 0 and #entry.batches > 0 do
		local i = #entry.batches
		if fresh ~= true then
			-- Already spoiled, only not converted yet: not while there is something better --
			i = 1
			while i < #entry.batches and IS.isExpired(entry.batches[i].expiry) do i = i + 1 end
		end
		local batch = entry.batches[i]
		local taken = math.min(left, batch.count)
		spoilSum = spoilSum + taken * IS.percentFromExpiry(name, quality, batch.expiry)
		batch.count = batch.count - taken
		left = left - taken
		if batch.count <= 0 then table.remove(entry.batches, i) end
	end
	return count, spoilSum / count
end

-- Remove the spoiled groups, return how many Items they held --
function IS.entrySpoiled(entry, name, quality)
	if prepare(entry, name, quality) == nil then return 0 end
	local count = 0
	while #entry.batches > 0 and IS.isExpired(entry.batches[1].expiry) do count = count + table.remove(entry.batches, 1).count end
	entry.count = entry.count - count
	return count
end

-- Slow down: move every expiry by this many ticks, never fresher than new --
function IS.entryExtend(entry, name, quality, amount)
	local ticks = prepare(entry, name, quality)
	if ticks == nil then return end
	for _, batch in ipairs(entry.batches) do batch.expiry = math.min(batch.expiry + amount, game.tick + ticks) end
end

-- Items spoiled at most by this share --
function IS.entryFresh(entry, name, quality, share)
	if entry == nil then return 0 end
	if prepare(entry, name, quality) == nil then return entry.count end
	local count = 0
	for _, batch in ipairs(entry.batches) do
		if IS.isExpired(batch.expiry) == false and IS.percentFromExpiry(name, quality, batch.expiry) <= share then count = count + batch.count end
	end
	return count
end

-- Expiry of the group that would be taken first, or nil --
function IS.entryEdge(entry, name, quality, fresh)
	if entry == nil or prepare(entry, name, quality) == nil or #entry.batches == 0 then return nil end
	return entry.batches[fresh and #entry.batches or 1].expiry
end

-- Average spoil percent, size of the oldest group and ticks until it spoils. nil = never spoils --
function IS.entryInfo(entry, name, quality)
	if entry == nil or prepare(entry, name, quality) == nil or #entry.batches == 0 then return nil end
	local sum = 0
	for _, batch in ipairs(entry.batches) do sum = sum + batch.count * IS.percentFromExpiry(name, quality, batch.expiry) end
	return sum / math.max(1, entry.count), entry.batches[1].count, math.max(0, entry.batches[1].expiry - game.tick)
end

-- All groups as {count=, spoilPercent=}, e.g. for Item tags --
function IS.entryList(entry, name, quality)
	if prepare(entry, name, quality) == nil then return {{count=entry.count, spoilPercent=0}} end
	local list = {}
	for _, batch in ipairs(entry.batches) do table.insert(list, {count=batch.count, spoilPercent=IS.percentFromExpiry(name, quality, batch.expiry)}) end
	return list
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
	-- Structures that can keep their content in tags (always count as "with label" too): fine while empty --
	if stack.is_item_with_tags then return next(stack.tags) == nil and stack.label == nil end
	if stack.is_item_with_inventory or stack.is_item_with_entity_data then return false end
	if stack.is_item_with_label or stack.is_selection_tool then return false end
	if stack.is_armor and stack.grid ~= nil then return false end
	return true
end
