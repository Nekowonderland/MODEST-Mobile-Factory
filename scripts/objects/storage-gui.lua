-- WINDOWS OF DEEP STORAGE, DEEP TANK AND DATA STORAGE --
-- Extends DSR (deep-storage.lua), DTK (deep-tank.lua) and DS (data-storage.lua), blocks from scripts/GUI/status-blocks.lua.
-- Left: content (amount, in/out, forecast, qualities or temperature), right: settings.
-- The elements are created once, a refresh only writes values: the filter and the text field stay.

-- texts: title, filter and Max of the window, names: GUI names used by DSR/DTK.interaction --
local function createWindow(obj, GUITable, mainFrame, texts, rows)
	mainFrame.clear()
	GUITable.vars.GUITitle.caption = {"", texts.title, " ", obj.ID}
	local root = GAPI.addFlow(GUITable, "", mainFrame, "vertical")
	SB.addSummary(GUITable, root, {"Store", "StoreFlow"})
	local columns = GAPI.addFlow(GUITable, "", root, "horizontal")
	local function column()
		local frame = GAPI.addFrame(GUITable, "", columns, "vertical")
		frame.style = "MFFrame1"
		frame.style.vertically_stretchable = true
		frame.style.left_padding = 6
		frame.style.right_padding = 6
		frame.style.bottom_padding = 6
		return frame
	end

	local content = column()
	content.style.right_margin = 3
	content.style.minimal_width = 330
	SB.addBlock(GUITable, content, "Store", rows)

	local settings = column()
	settings.style.minimal_width = 190
	GAPI.addSubtitle(GUITable, "", settings, {"gui-description.Settings"})
	local tags = {ID=obj.entID}
	GAPI.addLabel(GUITable, "", settings, {"gui-description.StoreFilter"}, nil, texts.filterTT, false, nil, _mfLabelType.yellowTitle)
	local row = GAPI.addFlow(GUITable, "", settings, "horizontal")
	row.style.vertical_align = "center"
	row.style.horizontal_spacing = 8
	GUITable.vars.filter = GAPI.addFilter(GUITable, texts.name .. "Filter", row, texts.filterTT, false, texts.type, 40, tags)
	local name = GAPI.addLabel(GUITable, "Store.FilterName", row, "", _mfWhite, nil, true)
	name.style.single_line = false
	name.style.maximal_width = 140
	GAPI.addLabel(GUITable, "", settings, texts.max, nil, texts.maxTT, false, nil, _mfLabelType.yellowTitle).style.top_margin = 6
	local field = GAPI.addTextField(GUITable, texts.name .. "Max", settings, texts.maxValue ~= nil and string.format("%.0f", texts.maxValue) or "", texts.maxTT, false, true, false, false, false, tags)
	field.style.width = 120
	return content, settings
end

local function name(obj, type, thing)
	local proto = prototypes[type][thing]
	return proto ~= nil and {"", "[" .. type .. "=" .. thing .. "] ", proto.localised_name} or thing
end

-- Practically full: a tank in use swings a little below its limit --
local function isFull(count, max) return max ~= nil and count >= max * 0.999 end

-- Rows both storages share. info: level, reason; max = nil: no limit --
local function update(obj, GUITable, type, stored, max, info)
	local rate = Util.toRNumber
	local count = obj.inventoryCount or 0
	local thing = stored or obj.filter
	local caption = thing ~= nil and name(obj, type, thing) or {"gui-description.Empty"}
	SB.setState(GUITable, "Store", info, info.level == "good" and {"", caption, ": ", rate(math.floor(count))} or {"", caption, ": ", info.reason})
	SB.setRow(GUITable, "StoreContent", caption)

	-- Amount, the bar only makes sense with a limit --
	local share = max ~= nil and max > 0 and count / max or 0
	SB.setRow(GUITable, "StoreAmount", max ~= nil and {"gui-description.StoreValAmount", rate(math.floor(count)), rate(max), SB.percent(share)} or {"gui-description.StoreValNoLimit", rate(math.floor(count))}, share, info.level == "good" and "good" or "warn", string.format("%.0f", count))
	GUITable.vars["DA.RowStoreAmountBar"].visible = max ~= nil

	-- In and out, forecast --
	local flowIn, flowOut = obj.flowIn or 0, obj.flowOut or 0
	local function perMinute(value) return rate(math.floor(value * 60 + 0.5)) end
	local net = flowIn - flowOut
	local moving = flowIn > 0 or flowOut > 0
	SB.setRow(GUITable, "StoreIn", {"gui-description.DARate", perMinute(flowIn)})
	SB.setRow(GUITable, "StoreOut", {"gui-description.DARate", perMinute(flowOut)})
	local forecast = {"gui-description.StoreSteady"}
	-- Small differences are noise, not a trend --
	if math.abs(net) > math.max(0.05, 0.03 * math.max(flowIn, flowOut)) then
		if net < 0 and count > 0 then
			forecast = {"gui-description.StoreEmptyIn", SB.duration(count / -net)}
		elseif net > 0 and max ~= nil and isFull(count, max) == false then
			forecast = {"gui-description.StoreFullIn", SB.duration((max - count) / net)}
		elseif net > 0 and max == nil then
			forecast = {"gui-description.StoreGrowing"}
		end
	end
	SB.setRow(GUITable, "StoreForecast", forecast)
	SB.setState(GUITable, "StoreFlow", {level=moving and "good" or "off", reason={"gui-description.DARowStoreInTT"}}, {"gui-description.StoreSumFlow", perMinute(flowIn), perMinute(flowOut)})

	-- Only written when it changed: an open selection must not be closed --
	local filter = GUITable.vars.filter
	if filter.elem_value ~= obj.filter then filter.elem_value = obj.filter end
	SB.setLabel(GUITable, "Store.FilterName", obj.filter ~= nil and prototypes[type][obj.filter] ~= nil and prototypes[type][obj.filter].localised_name or {"gui-description.None"})
end

-- Problems both have: another filter than the content, full --
local function commonState(obj, stored, max)
	if stored ~= nil and obj.filter ~= nil and stored ~= obj.filter then return {level="warn", reason={"gui-description.StoreWrongContent"}} end
	if isFull(obj.inventoryCount or 0, max) then return {level="warn", reason={"gui-description.StoreFull"}} end
	if (obj.inventoryCount or 0) <= 0 then return {level="off", reason={"gui-description.Empty"}} end
	return {level="good", reason={"gui-description.DAStatusOK"}}
end

-------------------------------------------------- Deep Storage --------------------------------------------------

function DSR:storageState()
	-- Without a filter it takes nothing, see DSR:canAccept --
	if self.filter == nil then return {level="bad", reason={"gui-description.StoreNoFilter"}} end
	if #self:contentList() > self:qualitySlots() then return {level="warn", reason={"gui-description.StoreQualities"}} end
	return commonState(self, self.inventoryItem, self.max)
end

function DSR:getTooltipInfos(GUITable, mainFrame, justCreated)
	self:migrate()
	if justCreated == true then
		local content, settings = createWindow(self, GUITable, mainFrame, {
			title={"gui-description.DeepStorage"}, name="D.S.R.", type="item", filterTT={"gui-description.StoreFilterItemTT"},
			max={"gui-description.DSDTMaxItemsAmount"}, maxTT={"gui-description.DSDTMaxItemsAmountTT"}, maxValue=self.max
		}, {{"StoreContent"}, {"StoreAmount", true}, {"StoreIn"}, {"StoreOut"}, {"StoreForecast"}, {"StoreSpoil"}, {"StoreNextSpoil"}, {"StoreStasis"}, {"StoreQualities"}})
		GUITable.vars["Store.QualityTable"] = GAPI.addTable(GUITable, "", content, 2)
		GUITable.vars["Store.QualityTable"].style.left_margin = 6
		GUITable.vars["Store.QualityTable"].style.horizontal_spacing = 20
		GUITable.vars["Store.QualityKey"] = nil

		-- Quality Cards, only when the game has more than one quality --
		if self:maxCards() > 0 or (self.cards or 0) > 0 then
			GAPI.addLabel(GUITable, "Store.Cards", settings, "", nil, {"gui-description.DSRQualitiesTT"}, true, nil, _mfLabelType.yellowTitle).style.top_margin = 6
			local row = GAPI.addFlow(GUITable, "", settings, "horizontal")
			row.style.horizontal_spacing = 4
			for _, button in ipairs({"CardAdd", "CardRemove"}) do
				local element = GAPI.addSimpleButton(GUITable, "D.S.R." .. button, row, {"gui-description.DSR" .. button}, {"gui-description.DSR" .. button .. "TT"}, true, {ID=self.entID})
				element.style.minimal_width = 0
				element.style.width = 88
			end
		end

		-- Stasis Card, only when something can spoil in this game --
		local card = prototypes.item["MFStasisCard"]
		if self.stasis or (card ~= nil and card.hidden ~= true) then
			GAPI.addLabel(GUITable, "Store.Stasis", settings, "", nil, {"gui-description.DARowStoreStasisTT"}, true, nil, _mfLabelType.yellowTitle).style.top_margin = 6
			GAPI.addSimpleButton(GUITable, "D.S.R.CardStasis", settings, "", {"gui-description.DARowStoreStasisTT"}, true, {ID=self.entID}).style.width = 120
		end
	end

	update(self, GUITable, "item", self.inventoryItem, self.max, self:storageState())

	-- Qualities: one line each, built again only when another quality arrives --
	local list = self:contentList()
	local multiple = self:maxCards() > 0 or (self.cards or 0) > 0
	SB.showRow(GUITable, "StoreQualities", multiple)
	SB.setRow(GUITable, "StoreQualities", {"gui-description.StoreValQualities", #list, self:qualitySlots()})
	local content = GUITable.vars["Store.QualityTable"]
	content.visible = multiple and #list > 0
	local key = tostring(self.inventoryItem)
	for _, entry in ipairs(list) do key = key .. ";" .. entry.quality end
	if GUITable.vars["Store.QualityKey"] ~= key then
		GUITable.vars["Store.QualityKey"] = key
		content.clear()
		for _, entry in ipairs(list) do
			GAPI.addLabel(GUITable, "", content, {"", IS.richText(self.inventoryItem, entry.quality), " ", prototypes.quality[entry.quality].localised_name}, _mfWhite)
			GAPI.addLabel(GUITable, "", content, "", _mfWhite)
		end
	end
	local cells, amount, spoil, nextCount, nextTicks = content.children, 0, 0, 0, nil
	for i, entry in ipairs(list) do
		cells[i * 2].caption = Util.toRNumber(entry.count)
		local percent, count, ticks = IS.entryInfo(self.contents[entry.quality], self.inventoryItem, entry.quality)
		if percent ~= nil then
			amount, spoil = amount + entry.count, spoil + percent * entry.count
			if nextTicks == nil or ticks < nextTicks then nextCount, nextTicks = count, ticks end
		end
	end
	SB.showRow(GUITable, "StoreSpoil", nextTicks ~= nil)
	SB.showRow(GUITable, "StoreNextSpoil", nextTicks ~= nil)
	SB.showRow(GUITable, "StoreStasis", self.stasis == true)
	if nextTicks ~= nil then
		-- With a working Stasis Card the clock runs slower --
		local slower = self.stasisState == "on" and DSR.stasisFactor() or 1
		SB.setRow(GUITable, "StoreSpoil", SB.percent(spoil / amount))
		SB.setRow(GUITable, "StoreNextSpoil", {"gui-description.StoreValNextSpoil", Util.toRNumber(nextCount), SB.duration(nextTicks / 60 * slower)})
	end
	if self.stasis then
		SB.setRow(GUITable, "StoreStasis", {"gui-description.StoreStasis-" .. (self.stasisState or "idle"), string.format("%.4g", DSR.stasisFactor()), string.format("%.3g", self:stasisCost())})
	end
	if GUITable.vars["Store.Stasis"] ~= nil then
		SB.setLabel(GUITable, "Store.Stasis", {"gui-description.DSRStasis", self.stasis and 1 or 0})
		GUITable.vars["D.S.R.CardStasis"].caption = {self.stasis and "gui-description.DSRCardRemove" or "gui-description.DSRCardAdd"}
	end

	if GUITable.vars["Store.Cards"] ~= nil then
		SB.setLabel(GUITable, "Store.Cards", {"gui-description.DSRCards", self.cards or 0, self:maxCards()})
		GUITable.vars["D.S.R.CardAdd"].enabled = (self.cards or 0) < self:maxCards()
		GUITable.vars["D.S.R.CardRemove"].enabled = (self.cards or 0) > 0
	end
end

-------------------------------------------------- Deep Tank --------------------------------------------------

function DTK:getTooltipInfos(GUITable, mainFrame, justCreated)
	local max = self.max or _dtMaxFluid
	if justCreated == true then
		local _, settings = createWindow(self, GUITable, mainFrame, {
			title={"gui-description.DeepTank"}, name="D.T.", type="fluid", filterTT={"gui-description.StoreFilterFluidTT"},
			max={"gui-description.DSDTMaxFluidAmount"}, maxTT={"gui-description.DSDTMaxFluidAmountTT"}, maxValue=max
		}, {{"StoreContent"}, {"StoreAmount", true}, {"StoreIn"}, {"StoreOut"}, {"StoreForecast"}, {"StoreTemperature"}})
		local button = GAPI.addSimpleButton(GUITable, "D.T.Empty", settings, {"gui-description.DTKEmptyButton"}, {"gui-description.DTKEmptyButtonTT"}, true, {ID=self.entID})
		button.style.width = 120
		button.style.top_margin = 8
	end
	update(self, GUITable, "fluid", self.inventoryFluid, max, commonState(self, self.inventoryFluid, max))
	local filled = self.inventoryFluid ~= nil and self.inventoryCount > 0
	SB.setRow(GUITable, "StoreTemperature", filled and {"gui-description.StoreValTemperature", math.floor((self.inventoryTemperature or 15) + 0.5)} or "-")
	GUITable.vars["D.T.Empty"].enabled = filled
end

-------------------------------------------------- Data Storage --------------------------------------------------

function DS:getTooltipInfos(GUITable, mainFrame, justCreated)
	if justCreated == true then
		mainFrame.clear()
		GUITable.vars.GUITitle.caption = {"gui-description.DataStorage"}
		local root = GAPI.addFrame(GUITable, "", mainFrame, "vertical")
		root.style = "MFFrame1"
		root.style.vertically_stretchable = true
		root.style.minimal_width = 330
		root.style.left_padding = 6
		root.style.right_padding = 6
		root.style.bottom_padding = 6
		SB.addBlock(GUITable, root, "Capacity", {{"CapacityOwn"}, {"CapacityAll", true}, {"CapacityCards"}, {"CapacityQuatron"}})
		-- Capacity Cards, not when the map setting switches them off --
		if DS.maxCards() > 0 or self.cards > 0 then
			local row = GAPI.addFlow(GUITable, "", root, "horizontal")
			row.style.top_margin = 6
			row.style.left_margin = 6
			row.style.horizontal_spacing = 4
			for _, button in ipairs({"Add", "Remove"}) do
				local element = GAPI.addSimpleButton(GUITable, "DSC." .. button, row, {"gui-description.DSRCard" .. button}, {"gui-description.DSC" .. button .. "TT"}, true, {ID=self.entID})
				element.style.minimal_width = 0
				element.style.width = 88
			end
		end
	end

	local rate, inv = Util.toRNumber, self.MF.II
	local info = {level="good", reason={"gui-description.DAStatusOK"}}
	if inv.usedCapacity >= inv.maxCapacity then info = {level="warn", reason={"gui-description.StoreFull"}} end
	if self.cardState == "quatron" then info = {level="bad", reason={"gui-description.CapacityState-quatron"}} end
	SB.setState(GUITable, "Capacity", info, "")
	SB.setRow(GUITable, "CapacityOwn", {"gui-description.CapacityValOwn", rate(self:capacity())})
	local share = inv.maxCapacity > 0 and inv.usedCapacity / inv.maxCapacity or 0
	SB.setRow(GUITable, "CapacityAll", {"gui-description.StoreValAmount", rate(inv.usedCapacity), rate(inv.maxCapacity), SB.percent(share)}, share, share >= 1 and "warn" or "good", inv.usedCapacity .. "/" .. inv.maxCapacity)
	SB.showRow(GUITable, "CapacityCards", GUITable.vars["DSC.Add"] ~= nil)
	SB.showRow(GUITable, "CapacityQuatron", self.cards > 0)
	SB.setRow(GUITable, "CapacityCards", {"gui-description.CapacityValCards", self.cards, DS.maxCards(), rate(settings.global["MF-capacity-items"].value)})
	SB.setRow(GUITable, "CapacityQuatron", {"gui-description.CapacityState-" .. (self.cardState or "off"), string.format("%.3g", self:cardCost())})
	if GUITable.vars["DSC.Add"] ~= nil then
		GUITable.vars["DSC.Add"].enabled = self.cards < DS.maxCards()
		GUITable.vars["DSC.Remove"].enabled = self.cards > 0
	end
end
