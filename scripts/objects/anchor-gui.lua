-- WINDOW OF THE DIMENSIONAL ANCHOR --
-- Extends ANC (scripts/objects/dimensional-anchor.lua), blocks from scripts/GUI/status-blocks.lua:
--   summary line:  Anchor · Quatron (Internal Quatron Cube) · crystals
--   status:        stage, what it does and what comes next, buffer, upkeep, Quatron, crystals
--   levels:        most important one on top, the last one goes to rest first
-- The level rows are only built again when their order or state changes, so no click gets lost.

local stageLevels = {off="off", stable="good", low="warn", unstable="bad", contraction="bad", collapse="bad"}

-- What happens next, for the row below the stage --
function ANC:nextStep()
	if self.stage == "off" then return "-" end
	local severity = self.severity or 0
	if severity == 0 then
		if self.stage == "low" then return {"gui-description.AnchorNextUnstable", SB.duration(self.charge / math.max(0.001, self.demand))} end
		return {"gui-description.AnchorNextNothing"}
	end
	-- Supply is back: everything unfolds in reverse order --
	if self.charge > 0 then
		local key = self:nextToUnfold()
		if self.charge < self.maxCharge * _mfAnchor.unfoldAbove then return {"gui-description.AnchorNextRecover", SB.percent(_mfAnchor.unfoldAbove)} end
		return key ~= nil and {"gui-description.AnchorNextUnfold", TRM.levelCaption(key)} or {"gui-description.AnchorNextRecovering"}
	end
	local empty = self.emptySeconds or 0
	if severity == 1 then return {"gui-description.AnchorNextContract", SB.duration(math.max(0, _mfAnchor.contractAfter - empty))} end
	local key = self:nextToFreeze()
	if key == nil then return {"gui-description.AnchorNextAllAtRest"} end
	local seconds = _mfAnchor.restAfter - empty
	if severity >= 3 then seconds = _mfAnchor.freezeInterval - (game.tick - (self.lastFreeze or 0)) / 60 end
	return {"gui-description.AnchorNextRest", TRM.levelCaption(key), SB.duration(math.max(0, seconds))}
end

function ANC:createWindow(GUITable, mainFrame)
	mainFrame.clear()
	GUITable.vars.GUITitle.caption = {"gui-description.AnchorTitle"}
	local root = GAPI.addFlow(GUITable, "", mainFrame, "vertical")
	SB.addSummary(GUITable, root, {"Anchor", "Quatron", "Crystals"})
	local frame = GAPI.addFrame(GUITable, "AnchorFrame", root, "vertical", true)
	frame.style = "MFFrame1"
	frame.style.vertically_stretchable = true
	frame.style.left_padding = 6
	frame.style.right_padding = 6
	frame.style.bottom_padding = 6

	SB.addBlock(GUITable, frame, "Anchor", {{"AnchorEffect"}, {"AnchorNext"}, {"AnchorBuffer", true}, {"AnchorUpkeep"}, {"AnchorQuatron"}, {"AnchorCrystals"}})
	for _, name in pairs({"AnchorEffect", "AnchorNext", "AnchorUpkeep", "AnchorCrystals"}) do GUITable.vars["DA.Row" .. name].style.maximal_width = 520 end
	GUITable.vars["DA.RowAnchorBuffer"].style.maximal_width = 400
	local button = GAPI.addSimpleButton(GUITable, "A.N.C.Crystals", frame, {"gui-description.AnchorInsertCrystals"}, {"gui-description.AnchorInsertCrystalsTT"}, false, {ID=self.entID})
	button.style.top_margin = 4
	button.style.left_margin = 6

	GAPI.addSubtitle(GUITable, "", frame, {"gui-description.AnchorLevels"})
	local list = GAPI.addTable(GUITable, "AnchorLevelTable", frame, 5, true)
	list.style.left_margin = 6
	list.style.horizontal_spacing = 14
	list.style.vertical_spacing = 4
	list.style.column_alignments[2] = "right"
	list.style.column_alignments[3] = "right"
end

-- Tooltip Infos --
function ANC:getTooltipInfos(GUITable, mainFrame, justCreated)
	if justCreated == true then self:createWindow(GUITable, mainFrame) end
	local rate = Util.toRNumber
	local off = self.stage == "off"

	-- Stage --
	local stage = {level=stageLevels[self.stage] or "good", reason={"gui-description.AnchorShort-" .. self.stage}}
	SB.setState(GUITable, "Anchor", stage, {"", {"gui-description.AnchorSum"}, " ", stage.reason})
	SB.setRow(GUITable, "AnchorEffect", {"gui-description.AnchorStage-" .. self.stage})
	SB.setRow(GUITable, "AnchorNext", self:nextStep())
	for _, name in pairs({"AnchorNext", "AnchorBuffer", "AnchorUpkeep", "AnchorQuatron"}) do SB.showRow(GUITable, name, off == false) end

	-- Buffer and upkeep --
	if off == false then
		local text = rate(math.floor(self.charge)) .. " / " .. rate(math.floor(self.maxCharge))
		if self.demand > 0 then text = {"gui-description.AnchorValBuffer", text, SB.duration(self.charge / self.demand)} end
		SB.setRow(GUITable, "AnchorBuffer", text, self.maxCharge > 0 and self.charge / self.maxCharge or 0, stage.level)
		SB.setRow(GUITable, "AnchorUpkeep", {"gui-description.AnchorValUpkeep", string.format("%.1f", self.demand), string.format("%.1f", self.fullDemand)}, nil, nil, {"gui-description.AnchorUpkeepTT"})
		local cube = self.MF.internalQuatronObj
		local efficiency = _mfAnchorQuatronEfficiency(cube ~= nil and EI.energyLevel(cube) or 1)
		SB.setRow(GUITable, "AnchorQuatron", {"gui-description.AnchorValQuatron", string.format("%.1f", self.demand / efficiency), string.format("%.1f", efficiency)})
	end

	-- Reserve of the whole Mobile Factory --
	local quatron = TRM.quatronReserve(self.MF)
	local text = {"gui-description.DASumQuatron", rate(quatron.charge)}
	if quatron.reserve ~= nil and quatron.charge > 0 then text = {"gui-description.AnchorSumQuatron", rate(quatron.charge), SB.duration(quatron.reserve)} end
	SB.setState(GUITable, "Quatron", quatron, text)

	-- Emergency crystals --
	local crystals = self.ent.get_inventory(defines.inventory.chest).get_item_count("DimensionalCrystal")
	SB.setState(GUITable, "Crystals", {level=(crystals > 0 or off) and "good" or "off", reason={"gui-description.AnchorCrystalsTT"}}, {"gui-description.AnchorSumCrystals", crystals})
	local worth = self.demand > 0 and SB.duration(crystals * _mfAnchor.crystalValue / self.demand) or nil
	SB.setRow(GUITable, "AnchorCrystals", worth ~= nil and {"gui-description.AnchorValCrystals", crystals, worth} or tostring(crystals), nil, nil, {"gui-description.AnchorCrystalsTT"})

	self:updateLevels(GUITable)
end

-- Levels with the most important one on top: fixed ones, then the priority list backwards --
function ANC:sortedLevels()
	local keys, known = {}, {}
	local function add(key)
		if known[key] == nil then
			known[key] = true
			table.insert(keys, key)
		end
	end
	for _, key in ipairs(self:levelKeys()) do if _mfAnchor.fixed[key] ~= nil then add(key) end end
	for i = #(self.priority or {}), 1, -1 do
		local surface = self.MF[self.priority[i]]
		if surface ~= nil and surface.valid == true then add(self.priority[i]) end
	end
	for _, key in ipairs(self:levelKeys()) do add(key) end
	return keys
end

-- Text and level of the state of one level --
function ANC:levelState(key)
	local state = self:level(key)
	local function clock(tick) return SB.duration(math.max(0, ((tick or game.tick) - game.tick) / 60)) end
	if state.state == "unfolding" then return {"gui-description.AnchorState-unfolding", clock(state.readyAt)}, "warn" end
	if state.state == "rest" then
		if state.auto == true then return {"gui-description.AnchorState-restAuto"}, "bad" end
		return {"gui-description.AnchorState-rest"}, "off"
	end
	if state.contracted == true then
		if state.expandAt ~= nil then return {"gui-description.AnchorState-expanding", clock(state.expandAt)}, "warn" end
		return {"gui-description.AnchorState-contracted", ANC.coreSize(key) * 2}, "warn"
	end
	return {"gui-description.AnchorState-active"}, "good"
end

function ANC:updateLevels(GUITable)
	local list = GUITable.vars.AnchorLevelTable
	local keys = self:sortedLevels()
	local off = self.stage == "off"
	local cardKey = tostring(off)
	for _, key in ipairs(keys) do cardKey = cardKey .. ";" .. key .. self:level(key).state end
	if GUITable.vars["ANC.Key"] ~= cardKey then
		GUITable.vars["ANC.Key"] = cardKey
		list.clear()
		for _, header in ipairs({"AnchorColLevel", "AnchorColArea", "AnchorColUpkeep", "AnchorColState", "AnchorColActions"}) do
			GAPI.addLabel(GUITable, "", list, {"gui-description." .. header}, SB.grey, header == "AnchorColActions" and {"gui-description.AnchorOrderTT"} or nil)
		end
		local rank, count = {}, #(self.priority or {})
		for i, key in ipairs(self.priority or {}) do rank[key] = i end
		for _, key in ipairs(keys) do
			GAPI.addLabel(GUITable, "ANC.Name" .. key, list, "", _mfWhite, nil, true).style.minimal_width = 160
			GAPI.addLabel(GUITable, "ANC.Area" .. key, list, "", _mfWhite, nil, true)
			GAPI.addLabel(GUITable, "ANC.Upkeep" .. key, list, "", _mfWhite, {"gui-description.AnchorUpkeepTT"}, true)
			GAPI.addLabel(GUITable, "ANC.State" .. key, list, "", _mfWhite, nil, true).style.minimal_width = 150
			self:addLevelActions(GUITable, list, key, rank[key], count)
		end
	end
	local nextKey = self:nextToFreeze()
	for _, key in ipairs(keys) do
		local text, level = self:levelState(key)
		SB.setLabel(GUITable, "ANC.Name" .. key, {"", SB.dot(level), TRM.levelCaption(key)})
		SB.setLabel(GUITable, "ANC.Area" .. key, tostring(self:levelArea(key)))
		local cost = self:levelUpkeep(key)
		if self:level(key).state ~= "active" then cost = cost * _mfAnchor.restFactor end
		SB.setLabel(GUITable, "ANC.Upkeep" .. key, off and "-" or string.format("%.1f /s", cost))
		SB.setLabel(GUITable, "ANC.State" .. key, text, SB.levels[level].color)
		SB.setLabel(GUITable, "ANC.Note" .. key, key == nextKey and off == false and {"gui-description.AnchorRestsFirst"} or "")
	end
end

function ANC:addLevelActions(GUITable, list, key, rank, count)
	local actions = GAPI.addFlow(GUITable, "", list, "horizontal")
	actions.style.vertical_align = "center"
	actions.style.horizontal_spacing = 4
	if _mfAnchor.fixed[key] ~= nil then
		GAPI.addLabel(GUITable, "", actions, {"gui-description.AnchorFixed"}, SB.grey, {"gui-description.AnchorFixedTT"})
		return
	end
	local tags = {ID=self.entID, key=key}
	local state = self:level(key).state
	local button = nil
	if state == "rest" then
		button = GAPI.addSimpleButton(GUITable, "A.N.C.Unfold" .. key, actions, {"gui-description.AnchorUnfold"}, {"gui-description.AnchorUnfoldTT", _mfAnchor.unfoldSeconds}, false, tags)
	else
		button = GAPI.addSimpleButton(GUITable, "A.N.C.Rest" .. key, actions, {"gui-description.AnchorRest"}, {"gui-description.AnchorRestTT", math.floor(_mfAnchor.restFactor * 100)}, false, tags)
	end
	button.style.width = 80
	button.enabled = self.stage ~= "off" and state ~= "unfolding"
	local up = GAPI.addSimpleButton(GUITable, "A.N.C.Up" .. key, actions, "▲", {"gui-description.AnchorPriorityUpTT"}, false, tags)
	up.style.width = 28
	up.enabled = rank ~= nil and rank < count
	local down = GAPI.addSimpleButton(GUITable, "A.N.C.Down" .. key, actions, "▼", {"gui-description.AnchorPriorityDownTT"}, false, tags)
	down.style.width = 28
	down.enabled = rank ~= nil and rank > 1
	GAPI.addLabel(GUITable, "ANC.Note" .. key, actions, "", _mfYellow, {"gui-description.AnchorOrderTT"}, true)
end
