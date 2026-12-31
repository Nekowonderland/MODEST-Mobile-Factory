-- WINDOW OF THE DATA ASSEMBLER AND THE PROCESS LINE --
-- Extends DA (scripts/objects/data-assembler.lua), both buildings share it.
--
--   summary line:  Network · Quatron · Energy, always visible
--   left:          one compact card per machine/stage, details (needs, products, modules) fold out
--   right (tabs):  Production, Status (network, Quatron and energy in detail), Info
--
-- Everything that changes is written into existing labels (GUITable.vars), a card is only built
-- again when its content really is another one (cardKey): the window must not jump.

local config = _mfNetworkConfig

local cardWidth = 500

-- Shared with the other windows (scripts/GUI/status-blocks.lua) --
local grey, levels = SB.grey, SB.levels
local dot, unit, percent, duration = SB.dot, SB.unit, SB.percent, SB.duration
local setLabel, addBlock, setRow = SB.setLabel, SB.addBlock, SB.setRow

-------------------------------------------------- Status data --------------------------------------------------

-- Network connection. online, level, reason (text next to the dot), demand (items/s at full speed), --
-- now (items/s measured), bandwidth (Quatron level and research included), channels, ... --
function DA:networkStatus()
	local info = {level="good", reason={"gui-description.DAStatusOnline"}, now=0, bandwidth=0}
	info.needIn, info.needOut, info.internal = self:networkDemand()
	info.demand = info.needIn + info.needOut
	local def = config.devices[self.ent.name]
	info.machines = CN.machineCount(self)
	info.perChannel = def ~= nil and def.machinesPerChannel or 1
	info.wanted = math.max(1, math.ceil(info.machines / info.perChannel))
	info.channels = 0
	info.tier, info.tierBandwidth = DA.cableForDemand(info.demand, info.wanted)
	SB.readDevice(info, self)
	if info.online ~= true or info.level == "warn" and info.uplinkFull ~= true then return info end
	if info.channels < info.wanted then
		info.level, info.reason = "warn", {"gui-description.DAStatusFewChannels"}
	elseif info.demand > info.bandwidth then
		info.level, info.reason = "warn", {"gui-description.DAStatusTooSlow"}
	end
	return info
end

-- Electric power a machine takes at full speed and its drain, in W (0 = burner machine) --
-- consumption_bonus holds modules, beacons and the scale of a Process Line stage --
function DA.machinePower(ent)
	if ent.electric_drain == nil then return 0, 0 end
	local usage = ent.prototype.get_max_energy_usage(ent.quality.name) or 0
	local drain = ent.electric_drain * 60
	return usage * 60 * math.max(0.2, 1 + ent.consumption_bonus) + drain, drain
end

local working = {
	[defines.entity_status.working] = true,
	[defines.entity_status.low_power] = true
}

-- Electric energy: machines of this building and the network that supplies them, in W and J --
function DA:energyStatus()
	local info = {level="good", reason={"gui-description.DAStatusOK"}, now=0, full=0, satisfaction=0}
	local top = 0
	for i = 1, self:slotCount() do
		local slot = self.slots and self.slots[i]
		local ent = slot ~= nil and slot.assemblerEnt or nil
		if ent ~= nil and ent.valid then
			local full, drain = DA.machinePower(ent)
			info.full = info.full + full
			info.now = info.now + (working[ent.status] and full or drain)
			if full > top then top, info.topSlot, info.topIndex, info.topPower = full, slot, i, full end
		end
	end
	local pole = self.hiddenPole
	if CN.legacy() then
		-- Old wireless mode: a hidden accumulator, filled out of the Mobile Factory --
		local source, cube = self.powerSource, self.MF ~= nil and self.MF.internalEnergyObj or nil
		local charge = source ~= nil and source.valid and source.energy or 0
		info.satisfaction = charge > 0 and 1 or 0
		if cube ~= nil and cube.ent ~= nil and cube.ent.valid then
			info.accumulators, info.accumulatorCapacity = cube.ent.energy, cube.ent.electric_buffer_size
		end
	else
		local sub = pole ~= nil and pole.valid and self.powerPole ~= nil and self.powerPole.valid and pole.electric_network or nil
		local network = sub ~= nil and sub.parent_network or nil
		if network == nil then
			info.level, info.reason, info.now = "bad", {"gui-description.DAStatusNoPole"}, 0
			return info
		end
		info.linked = true
		SB.readPower(info, network)
	end
	info.now = info.now * info.satisfaction
	SB.ratePower(info)
	return info
end

-------------------------------------------------- Status tab --------------------------------------------------

function DA:createStatusBlocks(GUITable, parent)
	local legacy = CN.legacy()
	addBlock(GUITable, parent, "Network", legacy and {{"Demand"}} or {{"Throughput", true}, {"Demand"}, {"Internal"}, {"Uplink", true}, {"Channels"}, {"Cable"}})
	-- Channel priority (or the network in the old wireless mode) --
	DN.addNetworkSelectors(GUITable, parent, self)
	addBlock(GUITable, parent, "Quatron", {{"Charge", true}, {"Purity"}, {"OwnQuatron"}, {"APQuatron"}, {"Reserve"}})
	addBlock(GUITable, parent, "Energy", legacy and {{"OwnEnergy"}, {"Accumulators", true}, {"TopConsumer"}}
		or {{"Supply", true}, {"OwnEnergy"}, {"NetEnergy"}, {"Accumulators", true}, {"TopConsumer"}})
end

function DA:updateStatus(GUITable)
	local network, quatron, energy = self:networkStatus(), SB.deviceQuatron(self), self:energyStatus()
	SB.setNetworkState(GUITable, network)
	SB.setState(GUITable, "Quatron", quatron, {"gui-description.DASumQuatron", Util.toRNumber(quatron.charge)})
	SB.setState(GUITable, "Energy", energy, {"gui-description.DASumEnergy", percent(energy.satisfaction)})

	-- Network --
	local rate = Util.toRNumber
	setRow(GUITable, "Throughput", {"gui-description.DAValThroughput", rate(network.now), rate(network.bandwidth)}, network.bandwidth > 0 and network.now / network.bandwidth or 0)
	setRow(GUITable, "Demand", {"gui-description.DAValDemand", rate(network.demand), rate(network.needIn), rate(network.needOut)})
	setLabel(GUITable, "DA.RowDemand", GUITable.vars["DA.RowDemand"].caption, (CN.legacy() or network.online ~= true or network.demand <= network.bandwidth) and _mfWhite or _mfYellow)
	setRow(GUITable, "Internal", {"gui-description.DAValInternal", rate(network.internal)})
	SB.setUplinkRow(GUITable, network)
	setRow(GUITable, "Channels", network.channels .. " / " .. network.wanted, nil, nil, {self.isLine and "gui-description.PLNetIOChannels" or "gui-description.DANetIOChannels", network.wanted, network.machines, network.perChannel})
	setLabel(GUITable, "DA.RowChannels", network.channels .. " / " .. network.wanted, network.channels >= network.wanted and _mfWhite or _mfYellow)
	if network.tier ~= nil then
		setRow(GUITable, "Cable", {"gui-description.DAValCable", Util.getLocEntityName(config.cableName(network.tier.name, "neutral")), rate(network.tierBandwidth)})
	else
		setRow(GUITable, "Cable", {"gui-description.DANetIONoCable"})
	end

	SB.setQuatronRows(GUITable, quatron)

	-- Energy --
	setRow(GUITable, "OwnEnergy", {"gui-description.DAValOwnEnergy", unit(energy.now, "W"), unit(energy.full, "W")})
	SB.setPowerRows(GUITable, energy)
	if energy.topSlot ~= nil then
		local count = self.isLine and (energy.topSlot.count or 1) > 1 and " ×" .. energy.topSlot.count or ""
		setRow(GUITable, "TopConsumer", {"gui-description.DAValTop", energy.topIndex, {"", energy.topSlot.assemblerEnt.localised_name, count}, unit(energy.topPower, "W")})
	else
		setRow(GUITable, "TopConsumer", "-")
	end
end

-------------------------------------------------- Status of a machine --------------------------------------------------

-- Real state of the hidden machine --
-- kind: run, full (Max reached, wanted), wait (material is missing), problem, empty --
local status = defines.entity_status
local slotStatusMap = {
	[status.no_power] = {"NoPower", "problem"},
	[status.low_power] = {"LowPower", "run", "warn"},
	[status.no_ingredients] = {"Waiting", "wait"},
	[status.item_ingredient_shortage] = {"Waiting", "wait"},
	[status.fluid_ingredient_shortage] = {"Waiting", "wait"},
	[status.no_input_fluid] = {"Waiting", "wait"},
	[status.low_input_fluid] = {"Waiting", "wait"},
	[status.missing_required_fluid] = {"Waiting", "wait"},
	[status.missing_science_packs] = {"Waiting", "wait"},
	[status.no_fuel] = {"NoFuel", "problem"},
	[status.full_output] = {"OutputFull", "problem"},
	[status.full_burnt_result_output] = {"AshFull", "problem"},
	[status.disabled] = {"Disabled", "problem"},
	[status.disabled_by_control_behavior] = {"Disabled", "problem"},
	[status.disabled_by_script] = {"Disabled", "problem"},
	[status.normal] = {"Idle", "wait", "off"}
}
local kindLevel = {run="good", full="off", wait="warn", problem="bad", empty="off"}

local function productName(product)
	local proto = prototypes[product.type][product.name]
	return proto ~= nil and proto.localised_name or product.name
end

local function icon(product)
	if product.type == "item" then return IS.richText(product.name, product.quality) .. " " end
	return "[" .. product.type .. "=" .. product.name .. "] "
end

-- Names of the materials the machine has too little of for the next craft (at most 2) --
function DA:missingText(slot)
	local ent = slot.assemblerEnt
	local needed = {}
	if ent.type ~= "lab" then
		local recipe = DA.getRecipe(ent)
		if recipe == nil and ent.type == "furnace" then recipe = DA.furnaceRecipeForResource(ent, slot.resourceFilter) end
		for _, ingredient in pairs(recipe ~= nil and recipe.ingredients or {}) do needed[ingredient.type .. "/" .. ingredient.name] = ingredient.amount end
	end
	local text, count = {""}, 0
	for _, info in ipairs((self:getSlotIOInfo(slot))) do
		if info.amount < (needed[info.type .. "/" .. info.name] or 1) and count < 2 then
			count = count + 1
			table.insert(text, count > 1 and ", " or "")
			table.insert(text, icon(info))
			table.insert(text, productName(info))
		end
	end
	return count > 0 and text or nil
end

-- Return text, level, kind, tooltip --
function DA:getSlotStatus(slot)
	local function result(text, kind, level, tooltip) return text, level or kindLevel[kind], kind, tooltip end
	local ent = slot.assemblerEnt
	if ent == nil or not ent.valid then
		if slot.plan ~= nil then return result({"gui-description.DAPlanned"}, "wait", nil, {"gui-description.DAPlannedTT"}) end
		return result({"gui-description.DASlotEmpty"}, "empty")
	end
	local isLab = ent.type == "lab"
	local recipe = nil
	if isLab then
		if ent.force.current_research == nil then return result({"gui-description.DALabNoResearch"}, "wait", "off") end
	else
		recipe = DA.getRecipe(ent)
		if recipe == nil and ent.type == "furnace" then recipe = DA.furnaceRecipeForResource(ent, slot.resourceFilter) end
		if recipe == nil then return result({ent.type == "furnace" and "gui-description.DASlotNoResource" or "gui-description.DASlotNoRecipe"}, "wait") end
	end
	local condition, value = self:unmetSurfaceCondition(recipe, ent.prototype)
	if condition ~= nil then return result({"gui-description.DAWrongSurface"}, "problem", nil, DA.surfaceConditionText(condition, value)) end
	if self:isPaused(slot) then return result({"gui-description." .. (slot.paused and "DASlotPaused" or "DASlotPausedAll")}, "wait", "off", {"gui-description.DASlotPausedTT"}) end
	if not self.active then return result({"gui-description.Stopped"}, "problem") end
	if isLab == false then
		-- Max reached: new ingredients are held back on purpose --
		local reached, product, stock, limit = self:slotLimitReached(slot, recipe)
		if reached then
			return result({"gui-description.DASlotFull", icon(product), Util.toRNumber(math.floor(stock)), Util.toRNumber(limit)}, "full", nil, {"gui-description.DASlotFullTT", productName(product)})
		end
	end
	local mapped = slotStatusMap[ent.status]
	if mapped ~= nil then
		if mapped[1] == "Waiting" then
			local missing = self:missingText(slot)
			return result(missing ~= nil and {"gui-description.DASlotWaiting", missing} or {"gui-description.DASlotWaitingAny"}, "wait")
		end
		if mapped[1] == "OutputFull" then
			-- "Inside only": the machine waits for the others, that is what the player asked for --
			for _, product in pairs(recipe ~= nil and recipe.products or {}) do
				if product.name ~= nil and DA.productMode(slot, product.name) == "internal" then
					return result({"gui-description.DASlotInternalFull"}, "wait", "off")
				end
			end
		end
		return result({"gui-description.DASlot" .. mapped[1]}, mapped[2], mapped[3])
	end
	-- Process Line: the recipe forbids speed effects, the extra machines don't help --
	if slot.scale ~= nil and slot.scale < slot.count * 0.99 then
		return result({"gui-description.PLNotScaled"}, "run", "warn", {"gui-description.PLNotScaledTT", string.format("%.1f", slot.scale), slot.count})
	end
	if isLab then return result({"gui-description.DALabResearching", ent.force.current_research.localised_name}, "run") end
	return result({"gui-description.Running"}, "run")
end

-------------------------------------------------- Window --------------------------------------------------

local function hasMachine(slot) return slot.assemblerEnt ~= nil and slot.assemblerEnt.valid end

-- Height of the scrolling columns: the centered window must leave the quickbar free on every --
-- resolution and interface scale (the player needs it to grab machines) --
function DA.contentHeight(MFPlayer)
	local player = MFPlayer ~= nil and MFPlayer.ent or nil
	if player == nil or player.valid == false then return 460 end
	return math.max(220, math.min(460, math.floor(player.display_resolution.height / player.display_scale) - 400))
end

-- Shows what a click does: stop while it runs, play while it is stopped --
local function addPauseButton(GUITable, parent, name, paused, text, tags)
	local sprite = paused and "utility/play" or "utility/stop"
	return GAPI.addButton(GUITable, name, parent, sprite, sprite, {"gui-description." .. text .. (paused and "PlayTT" or "StopTT")}, 24, true, true, nil, nil, tags)
end

function DA:updatePauseButton(GUITable, name, paused, text)
	local button = GUITable.vars[name]
	if button == nil or button.valid == false then return end
	button.sprite = paused and "utility/play" or "utility/stop"
	button.hovered_sprite = button.sprite
	button.tooltip = {"gui-description." .. text .. (paused and "PlayTT" or "StopTT")}
end

-- Stop or start one slot, without slotIndex the whole building --
function DA:togglePause(slotIndex)
	if slotIndex == nil then
		self.paused = self.paused ~= true or nil
	else
		local slot = self.slots and self.slots[slotIndex]
		if slot ~= nil then slot.paused = slot.paused ~= true or nil end
	end
	-- At once, not with the next update --
	for _, slot in pairs(self.slots or {}) do
		if hasMachine(slot) then self:checkSlotConditions(slot) end
	end
end

function DA:createWindow(GUITable, mainFrame)
	mainFrame.clear()
	GUITable.vars.GUITitle.caption = {self.isLine and "entity-name.MFProcessLine" or "gui-description.DataAssembler"}
	GUITable.vars.DA = self
	local height = DA.contentHeight(GUITable.MFPlayer)
	local root = GAPI.addFlow(GUITable, "", mainFrame, "vertical")

	SB.addSummary(GUITable, root, {"Network", "Quatron", "Energy"})
	local columns = GAPI.addFlow(GUITable, "", root, "horizontal")

	-- Machines / stages --
	local slotsFrame = GAPI.addFrame(GUITable, "DASlotsFrame", columns, "vertical", true)
	slotsFrame.style = "MFFrame1"
	slotsFrame.style.vertically_stretchable = true
	slotsFrame.style.left_padding = 3
	slotsFrame.style.right_padding = 3
	slotsFrame.style.right_margin = 3
	GAPI.addSubtitle(GUITable, "", slotsFrame, {self.isLine and "gui-description.PLStages" or "gui-description.Assembler"})
	local header = GAPI.addFlow(GUITable, "", slotsFrame, "horizontal")
	header.style.vertical_align = "center"
	header.style.left_margin = 6
	GAPI.addLabel(GUITable, "DA.Counts", header, "", _mfWhite, {"gui-description.DACountsTT"}, true).style.width = cardWidth - 104
	GAPI.addButton(GUITable, "D.A.UpgradeAll", header, "item/upgrade-planner", "item/upgrade-planner", "", 24, true, true, nil, nil, {ID=self.entID})
	addPauseButton(GUITable, header, "D.A.PauseAll", self.paused, "DAPauseAll", {ID=self.entID})
	GAPI.addButton(GUITable, "D.A.ToggleAll", header, "utility/expand_dots", "utility/expand_dots", {"gui-description.DAToggleAllTT"}, 24, false, true, nil, nil, {ID=self.entID})
	local slotsScrollPane = GAPI.addScrollPane(GUITable, "", slotsFrame)
	slotsScrollPane.style.minimal_height = height - 28
	slotsScrollPane.style.maximal_height = height - 28
	slotsScrollPane.style.minimal_width = cardWidth + 26
	slotsScrollPane.style.bottom_margin = 3
	GAPI.addTable(GUITable, "DASlotsTable", slotsScrollPane, 1, true)

	-- Tabs --
	local infoFrame = GAPI.addFrame(GUITable, "DAInfoFrame", columns, "vertical", true)
	infoFrame.style = "MFFrame1"
	infoFrame.style.vertically_stretchable = true
	infoFrame.style.left_padding = 3
	infoFrame.style.right_padding = 3
	local statusParent, infoParent = self:createTabs(GUITable, infoFrame, height)
	self:createStatusBlocks(GUITable, statusParent)

	-- Display icon: player-chosen alt-mode icon shown above the DA entity --
	GAPI.addSubtitle(GUITable, "", infoParent, {"gui-description.DisplayIcon"})
	local iconRow = GAPI.addFlow(GUITable, "", infoParent, "horizontal", false)
	GAPI.addLabel(GUITable, "", iconRow, "Icon: ", _mfWhite)
	local filter = GAPI.addFilter(GUITable, "D.A.ProductIcon", iconRow, "Icon shown above the DA in alt-mode", false, "signal", 32, {ID=self.entID})
	filter.elem_filters = {{filter="type", type="item"}, {filter="type", type="fluid", mode="or"}}
	if self.productIcon then filter.elem_value = DA._normalizeProductIcon(self.productIcon) end
end

-- Tooltip GUI --
function DA:getTooltipInfos(GUITable, mainFrame, justCreated)
	if justCreated == true then self:createWindow(GUITable, mainFrame) end

	self:updateStatus(GUITable)
	self:updateBalance(GUITable)
	self:updatePauseButton(GUITable, "D.A.PauseAll", self.paused, "DAPauseAll")
	self:updateUpgradeAll(GUITable)
	if self.isLine then self:updateBufferInfos(GUITable) end

	-- planRevision: machines of a blueprint plan arrived --
	local rebuild = justCreated or GUITable.vars.DADirty or GUITable.vars["DA.PlanRevision"] ~= self.planRevision
	GUITable.vars["DA.PlanRevision"] = self.planRevision
	GUITable.vars.DADirty = nil

	local slotsTable = GUITable.vars.DASlotsTable
	local counts = {run=0, full=0, wait=0, problem=0, empty=0}
	for i = 1, self:slotCount() do
		-- Slots unlocked by the Pocket Expansion research --
		if self.slots ~= nil and self.slots[i] == nil then self.slots[i] = DA.newSlot(i) end
		local slot = self.slots and self.slots[i]
		if slot ~= nil then
			local card = GUITable.vars["D.A.Card_" .. i]
			if card == nil or card.valid == false then
				card = GAPI.addFrame(GUITable, "D.A.Card_" .. i, slotsTable, "vertical", true)
				card.style.top_margin = 2
				card.style.bottom_margin = 2
				card.style.left_padding = 2
				card.style.right_padding = 2
				card.style.width = cardWidth
				GUITable.vars["DA.CardKey_" .. i] = nil
			end
			local key = self:cardKey(slot, i)
			if rebuild or GUITable.vars["DA.CardKey_" .. i] ~= key then
				GUITable.vars["DA.CardKey_" .. i] = key
				self:fillSlotCard(GUITable, card, slot, i)
			end
			local kind = self:updateSlotCard(GUITable, slot, i)
			self:updatePauseButton(GUITable, "D.A.PauseSlot_" .. i, slot.paused, "DAPause")
			self:updateUpgradeButton(GUITable, slot, i)
			counts[kind] = counts[kind] + 1
		end
	end
	setLabel(GUITable, "DA.Counts", {"gui-description.DACounts", counts.run, counts.full, counts.wait, counts.problem}, counts.problem > 0 and _mfRed or _mfWhite)
end

-- Changes when a card needs other elements: folded out, materials, products --
function DA:cardKey(slot, slotIndex)
	local parts = {slot.guiOpen and "open" or "closed", tostring(slot.assemblerItemName), tostring(self:slotCount()), tostring(#self:qualities()), DA.slotQuality(slot), self:freshKey(slot), self:nextMachine(slot) or ""}
	local inputs, outputs = self:getSlotIOInfo(slot)
	for _, info in ipairs(inputs) do table.insert(parts, "<" .. info.type .. "/" .. info.name) end
	for _, info in ipairs(outputs) do table.insert(parts, ">" .. info.type .. "/" .. info.name) end
	return table.concat(parts, ";")
end

-- Pickers next to the machine: recipe or resource, fuel --
function DA:addSlotPickers(GUITable, parent, slot, slotIndex)
	local installed = hasMachine(slot)
	local ent = slot.assemblerEnt
	local tags = {ID=self.entID, slotIndex=slotIndex}
	if installed and ent.type == "furnace" then
		-- No recipe: the furnace finds it from the resource it gets, like in vanilla --
		local filter = GAPI.addFilter(GUITable, "D.A.ResourceFilter_" .. slotIndex, parent, "Select resource", false, "item", 32, tags)
		if slot.resourceFilter then filter.elem_value = slot.resourceFilter end
	elseif installed == false or ent.type ~= "lab" then
		-- Without another quality the plain picker of before --
		local withQuality = self:usesQuality()
		local function value(recipe, quality) return withQuality and {name=recipe, quality=IS.knownQuality(quality)} or recipe end
		local filter = GAPI.addFilter(GUITable, "D.A.RecipeFilter_" .. slotIndex, parent, "Select recipe", false, withQuality and "recipe-with-quality" or "recipe", 32, tags)
		filter.locked = not installed
		local recipe = installed and DA.getRecipe(ent)
		if recipe then filter.elem_value = value(recipe.name, DA.slotQuality(slot)) end
		if not installed and slot.plan and slot.plan.recipe and prototypes.recipe[slot.plan.recipe] then filter.elem_value = value(slot.plan.recipe, slot.plan.data and slot.plan.data.recipeQuality) end
		-- Only recipes the force has unlocked, in categories this machine can craft --
		if installed then
			local filters = {}
			for category, _ in pairs(ent.prototype.crafting_categories) do table.insert(filters, {filter="category", category=category}) end
			-- NOTE: a single trailing "enabled" filter only ANDs with the last category (Factorio's "and"
			-- outranks "or" in elem_filters), so with >1 category some unresearched recipes of the others
			-- still show up. Attaching "enabled" to every category is the "correct" fix on paper, but the
			-- picker then renders broken numbered fallback tabs instead of real recipe groups - reverted
			-- 2026-07-11, do not reapply without confirming in-game first.
			table.insert(filters, #filters > 0 and {filter="enabled", enabled=true, mode="and"} or {filter="enabled", enabled=true})
			filter.elem_filters = filters
		end
	end
	-- Burner machines, e.g. blast furnaces --
	local burner = installed and ent.prototype.burner_prototype
	if burner then
		local filter = GAPI.addFilter(GUITable, "D.A.FuelFilter_" .. slotIndex, parent, "Select fuel", false, "item", 32, tags)
		if slot.fuelFilter then filter.elem_value = slot.fuelFilter end
		local filters = {}
		for category, _ in pairs(burner.fuel_categories) do table.insert(filters, {filter="fuel-category", ["fuel-category"]=category}) end
		table.insert(filters, #filters > 0 and {filter="fuel", mode="and"} or {filter="fuel"})
		filter.elem_filters = filters
	end
end

-- One card: order arrows, machine, pickers, name + rate, status, button to fold out the rest --
function DA:fillSlotCard(GUITable, card, slot, slotIndex)
	card.clear()
	local installed = hasMachine(slot)
	local tags = {ID=self.entID, slotIndex=slotIndex}
	local row = GAPI.addFlow(GUITable, "", card, "horizontal")
	row.style.vertical_align = "center"
	row.style.horizontal_spacing = 4

	-- Order arrows: click = one step, shift-click = to the top / bottom --
	local moveFlow = GAPI.addFlow(GUITable, "", row, "vertical")
	moveFlow.style.horizontally_stretchable = false
	moveFlow.style.vertical_spacing = 2
	moveFlow.style.width = 24
	GAPI.addButton(GUITable, "D.A.MoveUp_" .. slotIndex, moveFlow, "utility/hint_arrow_up", "utility/hint_arrow_up", {"gui-description.DAMoveUpTT"}, 22, false, slotIndex > 1, nil, nil, {ID=self.entID, slotIndex=slotIndex, dir=-1})
	GAPI.addButton(GUITable, "D.A.MoveDown_" .. slotIndex, moveFlow, "utility/hint_arrow_down", "utility/hint_arrow_down", {"gui-description.DAMoveDownTT"}, 22, false, slotIndex < self:slotCount(), nil, nil, {ID=self.entID, slotIndex=slotIndex, dir=1})

	-- Machine (click = install from cursor / take out) --
	local planned = slot.plan ~= nil and prototypes.item[slot.plan.item] ~= nil
	local sprite = installed and "item/" .. slot.assemblerItemName or planned and "item/" .. slot.plan.item or "utility/empty_module_slot"
	local tooltip = self.isLine and self:lineMachineTooltip(slot)
		or installed and {"gui-description.DAMachineTT", slot.assemblerEnt.localised_name}
		or slot.plan and {"gui-description.DAPlannedTT"} or {"gui-description.DAEmptySlotTT"}
	GAPI.addButton(GUITable, "D.A.AssemblerSlotBtn_" .. slotIndex, row, sprite, sprite, tooltip, 46, false, true, self.isLine and slot.count or nil, installed and "MF_Fake_Button_Green" or "MF_Fake_Button_Red", tags)

	local pickers = GAPI.addFlow(GUITable, "", row, "horizontal")
	pickers.style.horizontally_stretchable = false
	pickers.style.horizontal_spacing = 2
	self:addSlotPickers(GUITable, pickers, slot, slotIndex)

	-- Name + rate, status + progress --
	local body = GAPI.addFlow(GUITable, "", row, "vertical")
	body.style.left_margin = 4
	local top = GAPI.addFlow(GUITable, "", body, "horizontal")
	top.style.horizontal_spacing = 10
	GAPI.addLabel(GUITable, "D.A.NameLabel_" .. slotIndex, top, "", _mfWhite, nil, true, "LabelFont2").style.maximal_width = 230
	GAPI.addLabel(GUITable, "D.A.RateLabel_" .. slotIndex, top, "", grey, {"gui-description.DARateTT"}, true)
	GAPI.addLabel(GUITable, "D.A.StatusLabel_" .. slotIndex, body, "", _mfWhite, nil, true).style.maximal_width = 330
	if installed then
		local bar = GAPI.addProgressBar(GUITable, "D.A.ProgressBar_" .. slotIndex, body, "", "", true, self.active and _mfGreen or _mfRed, 0)
		bar.style.bar_width = 4
	end
	local planLabel = GAPI.addLabel(GUITable, "D.A.PlanLabel_" .. slotIndex, body, "", _mfYellow, {"gui-description.DAMissingTT"}, true)
	planLabel.style.single_line = false
	planLabel.style.maximal_width = 330

	if installed then
		-- Below each other, so the card stays as wide as before --
		local control = GAPI.addFlow(GUITable, "", row, "vertical")
		control.style.horizontally_stretchable = false
		control.style.vertical_spacing = 2
		addPauseButton(GUITable, control, "D.A.PauseSlot_" .. slotIndex, slot.paused, "DAPause", tags)
		self:addUpgradeButton(GUITable, control, slot, slotIndex)
		local arrow = slot.guiOpen and "utility/collapse" or "utility/expand"
		GAPI.addButton(GUITable, "D.A.CardToggle_" .. slotIndex, row, arrow, arrow, {"gui-description.DAToggleTT"}, 24, false, true, nil, nil, tags)
		if slot.guiOpen then self:addSlotDetails(GUITable, card, slot, slotIndex) end
	end
end

-- Folded out part: needs, products with destination and Max, modules --
function DA:addSlotDetails(GUITable, card, slot, slotIndex)
	local details = GAPI.addFlow(GUITable, "", card, "vertical")
	details.style.left_margin = 32
	details.style.top_margin = 4
	details.style.bottom_margin = 4
	details.style.vertical_spacing = 3
	local inputs, outputs = self:getSlotIOInfo(slot)
	local title = {"gui-description.DADetailNeeds"}

	local function line(kind, k, info)
		local row = GAPI.addFlow(GUITable, "", details, "horizontal")
		row.style.horizontal_spacing = 8
		GAPI.addLabel(GUITable, "", row, k == 1 and title or "", grey).style.width = 60
		local name = GAPI.addLabel(GUITable, "", row, {"", icon(info), productName(info)}, _mfWhite, productName(info))
		name.style.width = 170
		GAPI.addLabel(GUITable, "D.A." .. kind .. "_" .. slotIndex .. "_" .. k, row, "", _mfWhite, {"gui-description.DADetail" .. kind .. "TT"}, true)
	end

	for k, info in ipairs(inputs) do line("Input", k, info) end
	self:addResourceQuality(GUITable, details, slot, slotIndex)
	self:addFreshFirst(GUITable, details, slot, slotIndex)
	title = {"gui-description.DADetailMakes"}
	local recipe = DA.slotRecipePrototype(slot)
	for k, info in ipairs(outputs) do
		line("Output", k, info)
		if info.type == "item" or info.type == "fluid" then
			local row = GAPI.addFlow(GUITable, "", details, "horizontal")
			row.style.vertical_align = "center"
			row.style.horizontal_spacing = 8
			GAPI.addLabel(GUITable, "", row, "→", grey, {"gui-description.DAModeTT"}).style.left_margin = 50
			local items, selected = {}, 1
			local current = DA.productMode(slot, info.name)
			for index, mode in ipairs(DA.productModes) do
				items[index] = {"gui-description.DAMode-" .. mode}
				if current == mode then selected = index end
			end
			local tags = {ID=self.entID, slotIndex=slotIndex, product=info.name}
			local dropDown = GAPI.addDropDown(GUITable, "D.A.ProductMode_" .. slotIndex .. "_" .. k, row, items, selected, false, {"gui-description.DAModeTT"}, tags)
			dropDown.style.maximal_width = 240
			dropDown.style.width = 240
			-- Max, only for products that go into the network (see D.A.ProductMode_ in DA.interaction) --
			local maxFlow = GAPI.addFlow(GUITable, "MaxFlow", row, "horizontal")
			maxFlow.style.vertical_align = "center"
			maxFlow.visible = DA.modesWithLimit[current] == true
			GAPI.addLabel(GUITable, "", maxFlow, {"gui-description.DADetailMax"}, grey, {"gui-description.DAMaxTT"})
			local limit = DA.productLimit(slot, info.name, recipe)
			local field = GAPI.addTextField(GUITable, "D.A.LimitField_" .. slotIndex .. "_" .. k, maxFlow, limit and tostring(limit) or "", {"gui-description.DAMaxTT"}, false, true, false, false, false, tags)
			field.style.width = 75
			if info.type == "item" then
				self:addGoodFrom(GUITable, details, slot, slotIndex, k, info.name)
				self:addReserve(GUITable, details, slot, slotIndex, k, info.name)
			end
		end
	end

	local modInv = DA.moduleInv(slot.assemblerEnt)
	if modInv ~= nil and #modInv > 0 then
		local row = GAPI.addFlow(GUITable, "", details, "horizontal")
		row.style.vertical_align = "center"
		GAPI.addLabel(GUITable, "", row, {"gui-description.DADetailModules"}, grey).style.width = 68
		for mi = 1, #modInv do
			local stack = modInv[mi]
			local filled = stack.valid_for_read
			local sprite = filled and "item/" .. stack.name or "utility/empty_module_slot"
			local tooltip = self.isLine and {"gui-description.PLModuleTT", slot.count or 1, filled and stack.prototype.localised_name or "-"}
				or filled and {"gui-description.DAModuleTT", stack.prototype.localised_name} or {"gui-description.DAEmptyModuleTT"}
			GAPI.addButton(GUITable, "D.A.ModuleSlotBtn_" .. slotIndex .. "_" .. mi, row, sprite, sprite, tooltip, 28, false, true, self.isLine and slot.count or nil, filled and "MF_Fake_Button_Green" or "MF_Fake_Button_Red", {ID=self.entID, slotIndex=slotIndex, moduleSlot=mi})
		end
	end
end

-- Write the current values into a card, return the kind of its status --
function DA:updateSlotCard(GUITable, slot, slotIndex)
	local text, level, kind, tooltip = self:getSlotStatus(slot)
	setLabel(GUITable, "D.A.StatusLabel_" .. slotIndex, {"", dot(level), text}, levels[level].color, tooltip or "")
	self:updatePlanLabel(GUITable, slot, slotIndex)

	local installed = hasMachine(slot)
	local ent = slot.assemblerEnt
	local inputs, outputs = self:getSlotIOInfo(slot)
	local main = outputs[1]
	local name, rate = "", ""
	if main ~= nil then
		name = {"", productName(main), #outputs > 1 and " +" .. (#outputs - 1) or ""}
		rate = {"gui-description.DARate", Util.toRNumber(main.rate)}
	elseif installed then
		name = ent.localised_name
	elseif slot.plan ~= nil and prototypes.item[slot.plan.item] ~= nil then
		name = prototypes.item[slot.plan.item].localised_name
	else
		name = {self.isLine and "gui-description.DAEmptyStage" or "gui-description.DAEmptySlot"}
	end
	setLabel(GUITable, "D.A.NameLabel_" .. slotIndex, name, main ~= nil and _mfWhite or grey, name)
	setLabel(GUITable, "D.A.RateLabel_" .. slotIndex, rate)

	local bar = GUITable.vars["D.A.ProgressBar_" .. slotIndex]
	if bar ~= nil and bar.valid then
		bar.value = installed and (ent.type == "lab" and ent.force.research_progress or ent.type ~= "lab" and ent.crafting_progress) or 0
	end
	if slot.guiOpen then
		for k, info in ipairs(inputs) do
			local has = {"gui-description.DADetailHas", Util.toRNumber(math.floor(info.amount))}
			-- Labs have no rate --
			setLabel(GUITable, "D.A.Input_" .. slotIndex .. "_" .. k, info.exact ~= nil and {"", {"gui-description.DARate", Util.toRNumber(info.rate)}, " · ", has} or has)
		end
		for k, info in ipairs(outputs) do
			setLabel(GUITable, "D.A.Output_" .. slotIndex .. "_" .. k, {"", {"gui-description.DARate", Util.toRNumber(info.rate)}, " · ", {"gui-description.DADetailMade", Util.toRNumber(math.floor(info.amount))}})
		end
	end
	return kind
end

-- Fold one card in or out, without an index all of them --
function DA:toggleCard(slotIndex)
	if slotIndex ~= nil then
		local slot = self.slots and self.slots[slotIndex]
		if slot ~= nil then slot.guiOpen = slot.guiOpen ~= true or nil end
		return
	end
	-- One open card is enough to fold all in --
	local open = true
	for _, slot in pairs(self.slots or {}) do if slot.guiOpen then open = nil end end
	for _, slot in pairs(self.slots or {}) do slot.guiOpen = open end
end
