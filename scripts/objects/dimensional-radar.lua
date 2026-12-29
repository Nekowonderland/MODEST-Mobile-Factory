-- DIMENSIONAL RADAR OBJECT --
-- One per Mobile Factory, placed in the Control Room. Reveals the map of the surface the Mobile --
-- Factory stands on, centered on the Mobile Factory:
--   * live view: a square around it stays visible (_mfRadar.liveRadius)
--   * exploration: chunk by chunk from the inside out (_mfRadar.range, .speed), stops when all is known
--   * Deep Scan (research): an area chosen on the map or by coordinates (RDR.requestScan)
--   * Resource Scan (research): resources and enemy nests of known chunks become chart tags; chunks of
--     the same kind that touch each other share one tag
-- Paid with Quatron from the Internal Quatron Cube, the entity itself needs electricity.
-- Settings and found resources belong to the Mobile Factory (MF.radarOptions, MF.radarSurvey), so
-- the radar can be moved.

RDR = {
	ent = nil,
	player = "",
	MF = nil,
	entID = 0,
	updateTick = 15,
	lastUpdate = 0,
	lastLive = 0,
	work = 0,            -- exploration progress of the next chunk
	cursor = 1,          -- next entry of the chunk order
	center = nil,        -- key of the chunk the exploration is centered on
	completeTick = nil,
	queue = nil,         -- Deep Scan: {{surface, x, y}, ...}
	pending = nil,       -- chunks whose resources must be counted: {{surface, x, y, tries}, ...}
	state = "scanning",
	spent = 0,
	spentStart = 0,
	quatronPerSecond = 0,
}

local NEST = "@nest"

-------------------------------------------------- Helpers --------------------------------------------------

function RDR.get(MF)
	local obj = MF ~= nil and MF.radarObj or nil
	if obj ~= nil and obj.ent ~= nil and obj.ent.valid == true then return obj end
	return nil
end

local function researched(force, name)
	local technology = force.technologies[name]
	return technology ~= nil and technology.researched == true
end

-- Index into the lists of _mfRadar: 1 + researched range levels --
function RDR:level()
	return 1 + CN.researchLevel(self.ent.force, "MFRadarRange", #_mfRadar.range - 1)
end

function RDR:options()
	if self.MF.radarOptions == nil then
		self.MF.radarOptions = {live = true, explore = true, generatedOnly = false, resources = true, nests = true}
	end
	return self.MF.radarOptions
end

local function chunkKey(x, y) return x .. "/" .. y end

local function chartChunk(force, surface, x, y)
	force.chart(surface, {{x * 32, y * 32}, {x * 32 + 31, y * 32 + 31}})
end

-- Chunks of a circle from the inside out. Same result on every machine, so it needs no storage --
local orders = {}
local function chunkOrder(radius)
	if orders[radius] == nil then
		local list = {}
		for x = -radius, radius do
			for y = -radius, radius do
				local distance = x * x + y * y
				if distance <= radius * radius then table.insert(list, {x, y, distance}) end
			end
		end
		table.sort(list, function(a, b)
			if a[3] ~= b[3] then return a[3] < b[3] end
			if a[1] ~= b[1] then return a[1] < b[1] end
			return a[2] < b[2]
		end)
		orders[radius] = list
	end
	return orders[radius]
end

-- Surface and chunk the Mobile Factory stands on, nil while there is nothing to reveal --
function RDR:origin()
	local ent = self.MF ~= nil and self.MF.ent or nil
	if ent == nil or ent.valid == false or ent.surface.platform ~= nil then return nil end
	return ent.surface, math.floor(ent.position.x / 32), math.floor(ent.position.y / 32)
end

-- Quatron price with the purity of the Internal Quatron Cube --
function RDR:price(amount)
	local iqc = self.MF.internalQuatronObj
	return amount / math.max(1, iqc ~= nil and EI.energyLevel(iqc) or 1) ^ _mfRadar.costPower
end

function RDR:pay(amount)
	local iqc = self.MF.internalQuatronObj
	local price = self:price(amount)
	if iqc == nil or iqc.ent == nil or iqc.ent.valid == false or EI.energy(iqc) < price then
		self.starved = true
		self.state = "noQuatron"
		return false
	end
	self.starved = false
	EI.removeEnergy(iqc, price)
	self.spent = self.spent + price
	return true
end

-- Share of the electricity it gets, 0..1 --
function RDR:power()
	-- A fully supplied machine also spends a part of its buffer every tick --
	local status = self.ent.status
	if status == defines.entity_status.working then return 1 end
	if status == defines.entity_status.no_power then return 0 end
	local buffer = self.ent.electric_buffer_size or 0
	return buffer > 0 and math.min(1, self.ent.energy / buffer) or 0
end

-------------------------------------------------- Object --------------------------------------------------

function RDR:new(object)
	if object == nil then return end
	local MF = getMFBySurface(object.surface)
	if MF == nil then return end
	local t = {}
	local mt = {}
	setmetatable(t, mt)
	mt.__index = RDR
	t.ent = object
	t.MF = MF
	t.player = MF.player
	t.entID = object.unit_number
	t.queue = {}
	t.pending = {}
	MF.radarObj = t
	UpSys.addObj(t)
	return t
end

function RDR:rebuild(object)
	if object == nil then return end
	local mt = {}
	mt.__index = RDR
	setmetatable(object, mt)
end

function RDR:remove()
	UpSys.removeObj(self)
	if self.MF ~= nil and self.MF.radarObj == self then self.MF.radarObj = nil end
end

function RDR:valid()
	return self.ent ~= nil and self.ent.valid == true
end

-- Resources of removed mods --
function RDR:validate()
	for _, survey in pairs(self.MF ~= nil and self.MF.radarSurvey or {}) do
		for name, _ in pairs(survey.layers) do
			if name ~= NEST and prototypes.entity[name] == nil then
				survey.layers[name] = nil
				for id, cluster in pairs(survey.clusters) do
					if cluster.name == name then
						if cluster.tag ~= nil and cluster.tag.valid then cluster.tag.destroy() end
						survey.clusters[id] = nil
					end
				end
			end
		end
	end
end

-- Update (4x per second, so the work is spread) --
function RDR:update()
	self.lastUpdate = game.tick
	if valid(self) == false then
		self:remove()
		return
	end
	if game.tick - self.spentStart >= 300 then
		self.quatronPerSecond = self.spent / ((game.tick - self.spentStart) / 60)
		self.spent = 0
		self.spentStart = game.tick
	end
	local surface, cx, cy = self:origin()
	if surface == nil then self.state = "noTarget" return end
	local power = self:power()
	if power <= 0.01 then self.state = "noPower" return end
	self.state = self.starved == true and "noQuatron" or "scanning"
	self:updateLive(surface, cx, cy)
	self:updateQueue(power)
	self:updateExploration(surface, cx, cy, power)
	for _ = 1, _mfRadar.surveyPerUpdate do self:surveyNext() end
end

-------------------------------------------------- Revealing --------------------------------------------------

function RDR:updateLive(surface, cx, cy)
	if self:options().live ~= true or game.tick - self.lastLive < _mfRadar.liveSeconds * 60 then return end
	local radius = _mfRadar.liveRadius[self:level()]
	local count = (2 * radius + 1) ^ 2
	if self:pay((_mfRadar.liveCost + count * _mfRadar.liveCostPerChunk) * _mfRadar.liveSeconds) == false then return end
	self.lastLive = game.tick
	local force = self.ent.force
	force.chart(surface, {{(cx - radius) * 32, (cy - radius) * 32}, {(cx + radius) * 32 + 31, (cy + radius) * 32 + 31}})
	-- Resources get less, nests disappear: count the visible chunks again now and then --
	if researched(force, "MFRadarResourceScan") then
		local done = self:survey(surface).done
		for x = cx - radius, cx + radius do
			for y = cy - radius, cy + radius do
				local last = done[chunkKey(x, y)]
				if #self.pending < 200 and (last == nil or game.tick - last > _mfRadar.surveyLiveSeconds * 60) then
					done[chunkKey(x, y)] = game.tick
					table.insert(self.pending, {surface, x, y, 0})
				end
			end
		end
	end
end

-- Chosen areas of the Deep Scan --
function RDR:updateQueue(power)
	local surface, cx, cy = self:origin()
	self.deepWork = math.min(_mfRadar.deepPerSecond, (self.deepWork or 0) + _mfRadar.deepPerSecond * self.updateTick / 60 * power)
	while self.queue[1] ~= nil and self.deepWork >= 1 do
		local entry = self.queue[1]
		if entry[1].valid then
			if self:pay(RDR.deepCost(entry[2] - cx, entry[3] - cy)) == false then return end
			self.deepWork = self.deepWork - 1
			chartChunk(self.ent.force, entry[1], entry[2], entry[3])
			table.insert(self.pending, {entry[1], entry[2], entry[3], 0})
		end
		table.remove(self.queue, 1)
	end
end

function RDR.deepCost(dx, dy)
	return _mfRadar.deepCost * (1 + math.sqrt(dx * dx + dy * dy) / _mfRadar.deepDistance)
end

-- From the inside out: reveal unknown chunks, count the resources of the known ones --
function RDR:updateExploration(surface, cx, cy, power)
	local options = self:options()
	local level = self:level()
	local count = researched(self.ent.force, "MFRadarResourceScan")
	local center = surface.index .. "/" .. chunkKey(cx, cy) .. "/" .. level .. "/" .. tostring(options.generatedOnly) .. "/" .. tostring(count)
	if self.center ~= center then
		self.center = center
		self.cursor = 1
		self.completeTick = nil
	end
	if self.completeTick ~= nil then
		if game.tick - self.completeTick < _mfRadar.rescanMinutes * 3600 then return end
		self.completeTick = nil
		self.cursor = 1
	end
	if options.explore ~= true then return end
	self.work = math.min(4, self.work + _mfRadar.speed[level] * self.updateTick / 60 * power)
	local order = chunkOrder(_mfRadar.range[level])
	local force = self.ent.force
	local done = count and self:survey(surface).done or nil
	-- Known chunks are skipped quickly, but not all at once --
	for _ = 1, 200 do
		local offset = order[self.cursor]
		if offset == nil then
			self.completeTick = game.tick
			return
		end
		local x, y = cx + offset[1], cy + offset[2]
		if force.is_chunk_charted(surface, {x, y}) then
			if done ~= nil and done[chunkKey(x, y)] == nil then
				if #self.pending >= 20 then return end
				done[chunkKey(x, y)] = game.tick
				table.insert(self.pending, {surface, x, y, 0})
			end
		elseif options.generatedOnly ~= true or surface.is_chunk_generated({x, y}) then
			if self.work < 1 then return end
			if self:pay(_mfRadar.exploreCost) == false then return end
			self.work = self.work - 1
			chartChunk(force, surface, x, y)
			if done ~= nil then
				done[chunkKey(x, y)] = game.tick
				table.insert(self.pending, {surface, x, y, 0})
			end
		end
		self.cursor = self.cursor + 1
	end
end

-- Explored share of the range, 0..1 --
function RDR:progress()
	if self.completeTick ~= nil then return 1 end
	return math.min(1, (self.cursor - 1) / #chunkOrder(_mfRadar.range[self:level()]))
end

-- Deep Scan of an area (selection tool or coordinates). Prints the result to the player --
function RDR.requestScan(MF, player, surface, area)
	local obj = RDR.get(MF)
	if obj == nil then player.print({"gui-description.RadarMissing"}) return false end
	if researched(obj.ent.force, "MFRadarDeepScan") == false then player.print({"gui-description.RadarNoDeepScan"}) return false end
	local origin, cx, cy = obj:origin()
	if origin == nil or origin ~= surface then player.print({"gui-description.RadarOtherSurface"}) return false end
	local left, top = area.left_top or area[1], area.right_bottom or area[2]
	local x1, y1 = math.floor((left.x or left[1]) / 32), math.floor((left.y or left[2]) / 32)
	local x2, y2 = math.floor((top.x or top[1]) / 32), math.floor((top.y or top[2]) / 32)
	-- A simple click: the chunk with its neighbours --
	if x1 == x2 and y1 == y2 then x1, y1, x2, y2 = x1 - 1, y1 - 1, x2 + 1, y2 + 1 end
	if x2 - x1 + 1 > _mfRadar.deepSize or y2 - y1 + 1 > _mfRadar.deepSize then
		player.print({"gui-description.RadarTooBig", _mfRadar.deepSize, _mfRadar.deepSize * 32})
		return false
	end
	local list, cost = {}, 0
	for x = x1, x2 do
		for y = y1, y2 do
			if (x - cx) ^ 2 + (y - cy) ^ 2 > _mfRadar.deepRange ^ 2 then
				player.print({"gui-description.RadarTooFar", _mfRadar.deepRange * 32})
				return false
			end
			table.insert(list, {surface, x, y})
			cost = cost + obj:price(RDR.deepCost(x - cx, y - cy))
		end
	end
	if #obj.queue + #list > _mfRadar.deepQueue then player.print({"gui-description.RadarQueueFull"}) return false end
	for _, entry in ipairs(list) do table.insert(obj.queue, entry) end
	player.print({"gui-description.RadarScanStarted", #list, Util.toRNumber(math.ceil(cost))})
	return true
end

-------------------------------------------------- Resource Scan --------------------------------------------------

-- Found resources of a surface: done[chunk] = tick, layers[resource][chunk] = {n, amount, x, y, cx, cy, id}, --
-- clusters[id] = {name, tag}: touching chunks with the same resource --
function RDR:survey(surface)
	self.MF.radarSurvey = self.MF.radarSurvey or {}
	local all = self.MF.radarSurvey
	if all[surface.index] == nil then
		for index, _ in pairs(all) do
			if game.get_surface(index) == nil then all[index] = nil end
		end
		all[surface.index] = {done = {}, layers = {}, clusters = {}, nextID = 1}
	end
	return all[surface.index]
end

function RDR:surveyNext()
	local entry = table.remove(self.pending, 1)
	if entry == nil or entry[1].valid == false then return end
	local force = self.ent.force
	if researched(force, "MFRadarResourceScan") == false then return end
	local surface, x, y = entry[1], entry[2], entry[3]
	-- Generating and charting takes a moment --
	if surface.is_chunk_generated({x, y}) == false or force.is_chunk_charted(surface, {x, y}) == false then
		entry[4] = entry[4] + 1
		if entry[4] < 60 then table.insert(self.pending, entry) else self:survey(surface).done[chunkKey(x, y)] = nil end
		return
	end
	local found = {}
	local function add(name, position, amount, icon)
		if math.floor(position.x / 32) ~= x or math.floor(position.y / 32) ~= y then return end
		local f = found[name]
		if f == nil then
			f = {n = 0, amount = 0, x = 0, y = 0, cx = x, cy = y, icon = icon}
			found[name] = f
		end
		f.n, f.amount, f.x, f.y = f.n + 1, f.amount + amount, f.x + position.x, f.y + position.y
	end
	local area = {{x * 32, y * 32}, {x * 32 + 32, y * 32 + 32}}
	for _, ent in pairs(surface.find_entities_filtered{area = area, type = "resource"}) do add(ent.name, ent.position, ent.amount) end
	for _, ent in pairs(surface.find_entities_filtered{area = area, type = "unit-spawner"}) do
		if force.is_enemy(ent.force) then add(NEST, ent.position, 1, ent.name) end
	end
	local survey = self:survey(surface)
	survey.done[chunkKey(x, y)] = game.tick
	for name, f in pairs(found) do self:setChunk(surface, survey, name, chunkKey(x, y), f) end
	for name, layer in pairs(survey.layers) do
		if found[name] == nil and layer[chunkKey(x, y)] ~= nil then self:setChunk(surface, survey, name, chunkKey(x, y), nil) end
	end
end

-- New content of one chunk: touching chunks share one cluster and one tag --
function RDR:setChunk(surface, survey, name, key, content)
	survey.layers[name] = survey.layers[name] or {}
	local layer = survey.layers[name]
	local old = layer[key]
	if old ~= nil and content ~= nil and old.n == content.n and old.amount == content.amount then return end
	layer[key] = content
	if content ~= nil then content.id = old ~= nil and old.id or nil end
	local claimed, visited = {}, {}
	local x, y = (content or old).cx, (content or old).cy
	local function cluster(startKey)
		if layer[startKey] == nil or visited[startKey] then return end
		visited[startKey] = true
		local chunks, ids, index = {layer[startKey]}, {}, 1
		while chunks[index] ~= nil do
			local chunk = chunks[index]
			if chunk.id ~= nil then ids[chunk.id] = true end
			for dx = -1, 1 do
				for dy = -1, 1 do
					local k = chunkKey(chunk.cx + dx, chunk.cy + dy)
					if layer[k] ~= nil and not visited[k] then
						visited[k] = true
						table.insert(chunks, layer[k])
					end
				end
			end
			index = index + 1
		end
		-- Keep one of the old clusters, the others are merged into it --
		local id = nil
		for oldID, _ in pairs(ids) do
			if claimed[oldID] == nil and (id == nil or oldID < id) then id = oldID end
		end
		for oldID, _ in pairs(ids) do
			if oldID ~= id and claimed[oldID] == nil then self:removeCluster(survey, oldID) end
		end
		if id == nil then
			id = survey.nextID
			survey.nextID = id + 1
		end
		claimed[id] = true
		survey.clusters[id] = survey.clusters[id] or {name = name}
		local c = survey.clusters[id]
		local n, amount, sx, sy, best = 0, 0, 0, 0, nil
		for _, chunk in pairs(chunks) do
			chunk.id = id
			n, amount, sx, sy = n + chunk.n, amount + chunk.amount, sx + chunk.x, sy + chunk.y
			if best == nil or chunk.n > best.n then best = chunk end
		end
		c.n, c.amount, c.icon = n, amount, best.icon
		c.x, c.y = sx / n, sy / n
		-- A bent patch can have its middle in an unknown chunk --
		if self.ent.force.is_chunk_charted(surface, {math.floor(c.x / 32), math.floor(c.y / 32)}) == false then c.x, c.y = best.x / best.n, best.y / best.n end
		self:updateTag(surface, c)
	end
	if content ~= nil then
		cluster(key)
	else
		for dx = -1, 1 do
			for dy = -1, 1 do cluster(chunkKey(x + dx, y + dy)) end
		end
		if old.id ~= nil and claimed[old.id] == nil then self:removeCluster(survey, old.id) end
	end
end

function RDR:removeCluster(survey, id)
	local cluster = survey.clusters[id]
	if cluster == nil then return end
	if cluster.tag ~= nil and cluster.tag.valid then cluster.tag.destroy() end
	survey.clusters[id] = nil
end

-- Map icon of a cluster: what the resource yields --
local function clusterIcon(cluster)
	if cluster.name == NEST then return {type = "entity", name = cluster.icon} end
	local products = prototypes.entity[cluster.name].mineable_properties.products
	local product = products ~= nil and products[1] or nil
	if product ~= nil and (product.type == "item" or product.type == "fluid") then return {type = product.type, name = product.name} end
	return {type = "entity", name = cluster.name}
end

function RDR:updateTag(surface, cluster)
	local options = self:options()
	local tag = cluster.tag ~= nil and cluster.tag.valid and cluster.tag or nil
	local shown = options.resources
	if cluster.name == NEST then shown = options.nests end
	if shown ~= true then
		if tag ~= nil then tag.destroy() end
		cluster.tag = nil
		return
	end
	local text
	if cluster.name == NEST then
		text = tostring(cluster.n)
	else
		local proto = prototypes.entity[cluster.name]
		if proto.infinite_resource then
			text = math.floor(cluster.amount / math.max(1, proto.normal_resource_amount) * 100 + 0.5) .. "%"
		else
			text = Util.toRNumber(cluster.amount)
		end
	end
	if tag ~= nil then
		if tag.text ~= text then tag.text = text end
		return
	end
	cluster.tag = self.ent.force.add_chart_tag(surface, {position = {cluster.x, cluster.y}, icon = clusterIcon(cluster), text = text})
end

-- Show or hide all tags after a setting changed --
function RDR:refreshTags()
	for index, survey in pairs(self.MF.radarSurvey or {}) do
		local surface = game.get_surface(index)
		if surface ~= nil then
			for _, cluster in pairs(survey.clusters) do self:updateTag(surface, cluster) end
		end
	end
end

-------------------------------------------------- GUI --------------------------------------------------

local stateColors = {scanning = _mfGreen, complete = _mfGreen, paused = _mfYellow, noQuatron = _mfRed, noPower = _mfRed, noTarget = _mfYellow}

function RDR:getTooltipInfos(GUITable, mainFrame, justCreated)
	local force = self.ent.force
	local level = self:level()
	local options = self:options()
	if justCreated == true then
		GUITable.vars.GUITitle.caption = {"entity-name.MFDimensionalRadar"}
		mainFrame.clear()
		local frame = GAPI.addFrame(GUITable, "RadarFrame", mainFrame, "vertical", true)
		frame.style = "MFFrame1"
		frame.style.vertically_stretchable = true
		frame.style.minimal_width = 340
		frame.style.left_padding = 6
		frame.style.right_padding = 6
		GAPI.addSubtitle(GUITable, "", frame, {"gui-description.Information"})
		GAPI.addLabel(GUITable, "RadarState", frame, "", _mfGreen, nil, true)
		GAPI.addLabel(GUITable, "RadarTarget", frame, "", _mfOrange, nil, true)
		GAPI.addLabel(GUITable, "RadarRange", frame, "", _mfOrange, {"gui-description.RadarRangeTT"}, true)
		GAPI.addLabel(GUITable, "RadarProgress", frame, "", _mfOrange, nil, true)
		GAPI.addProgressBar(GUITable, "RadarBar", frame, "", "", true, _mfPurple, 0)
		GAPI.addLabel(GUITable, "RadarCost", frame, "", _mfOrange, {"gui-description.RadarCostTT"}, true)

		GAPI.addSubtitle(GUITable, "", frame, {"gui-description.RadarSettings"})
		local boxes = {"live", "explore", "generatedOnly"}
		if researched(force, "MFRadarResourceScan") then
			table.insert(boxes, "resources")
			table.insert(boxes, "nests")
		end
		for _, name in ipairs(boxes) do
			GAPI.addCheckBox(GUITable, "R.D.R.Option_" .. name, frame, {"gui-description.RadarOption-" .. name}, {"gui-description.RadarOptionTT-" .. name}, options[name] == true, false, {ID = self.entID, option = name})
		end

		GAPI.addSubtitle(GUITable, "", frame, {"gui-description.RadarDeepScan"})
		if researched(force, "MFRadarDeepScan") then
			GAPI.addSimpleButton(GUITable, "R.D.R.Tool", frame, {"gui-description.RadarTool"}, {"gui-description.RadarToolTT", _mfRadar.deepRange * 32, _mfRadar.deepSize * 32}, false, {ID = self.entID})
			local row = GAPI.addFlow(GUITable, "RadarCoordinates", frame, "horizontal", true)
			row.style.vertical_align = "center"
			row.style.top_margin = 4
			for _, axis in ipairs({"X", "Y"}) do
				GAPI.addLabel(GUITable, "", row, axis .. ":", _mfWhite)
				GAPI.addTextField(GUITable, "R.D.R.Field" .. axis, row, "", {"gui-description.RadarCoordinatesTT"}, true, true, false, true).style.width = 70
			end
			GAPI.addSimpleButton(GUITable, "R.D.R.Coordinates", row, {"gui-description.RadarScan"}, {"gui-description.RadarCoordinatesTT"}, false, {ID = self.entID})
			GAPI.addLabel(GUITable, "RadarQueue", frame, "", _mfOrange, nil, true)
		else
			GAPI.addLabel(GUITable, "", frame, {"gui-description.RadarNoDeepScan"}, _mfYellow)
		end
	end

	-- Values --
	local vars = GUITable.vars
	local state = self.state
	if state == "scanning" and options.explore ~= true then state = "paused" end
	if state == "scanning" and self.completeTick ~= nil then state = "complete" end
	vars.RadarState.caption = {"gui-description.RadarState-" .. state}
	vars.RadarState.style.font_color = stateColors[state]
	local surface, cx, cy = self:origin()
	vars.RadarTarget.caption = surface ~= nil and {"gui-description.RadarTarget", surface.localised_name or surface.planet and surface.planet.prototype.localised_name or surface.name, cx * 32 + 16, cy * 32 + 16} or {"gui-description.RadarNoTarget"}
	vars.RadarRange.caption = {"gui-description.RadarRange", _mfRadar.range[level] * 32, _mfRadar.liveRadius[level] * 32, _mfRadar.speed[level]}
	local progress = self:progress()
	vars.RadarProgress.caption = {"gui-description.RadarProgress", math.floor(progress * 100)}
	vars.RadarBar.value = progress
	vars.RadarCost.caption = {"gui-description.RadarCost", string.format("%.1f", self.quatronPerSecond), math.floor(self:power() * 100)}
	if vars.RadarQueue ~= nil and vars.RadarQueue.valid then vars.RadarQueue.caption = {"gui-description.RadarQueue", #self.queue} end
end

function RDR.interaction(event, player)
	local element = event.element
	local obj = element.tags ~= nil and storage.radarTable[element.tags.ID] or nil
	if valid(obj) == false then return end

	-- Setting: arrives by click and by change, only the change counts --
	if element.type == "checkbox" then
		if event.name ~= defines.events.on_gui_checked_state_changed then return end
		obj:options()[element.tags.option] = element.state
		if element.tags.option == "resources" or element.tags.option == "nests" then obj:refreshTags() end
		return
	end

	if element.name == "R.D.R.Tool" then
		if player.clear_cursor() then
			player.cursor_stack.set_stack{name = "MFRadarScanner", count = 1}
			player.opened = nil
		end
		return
	end

	if element.name == "R.D.R.Coordinates" then
		local x, y = tonumber(element.parent["R.D.R.FieldX"].text), tonumber(element.parent["R.D.R.FieldY"].text)
		local surface = obj:origin()
		if x == nil or y == nil or surface == nil then player.print({"gui-description.RadarNoCoordinates"}) return end
		RDR.requestScan(obj.MF, player, surface, {{x, y}, {x, y}})
	end
end

-- The Deep Scan tool selected an area --
function RDR.areaSelected(event)
	if event.item ~= "MFRadarScanner" then return end
	local player = getPlayer(event.player_index)
	if player ~= nil then RDR.requestScan(getCurrentMF(event.player_index), player, event.surface, event.area) end
end
