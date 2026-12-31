-- ITEM LISTS OF THE NETWORK EXPLORER (also used by the terminal, TRM:explorerView) --
-- Extends NE. Sorted like the crafting menu (group, subgroup, order of the prototype), the network list
-- either in foldable groups ("type") or by where it is stored ("storage").
-- The buttons are only built again when a kind of item appears or disappears, otherwise only the
-- numbers change (no jumping). Settings per player: MFPlayer.explorerMode, MFPlayer.explorerFold[group].

local fluidGroup = "fluids"
local kindOrder = {DTK=1, DSR=2, Inv=3, PInv=4}

-------------------------------------------------- Sorting --------------------------------------------------

-- Sort key and group of an item or fluid, the same on every machine --
local infos = {}
local function info(name, fluid)
	local key = (fluid and "f/" or "i/") .. name
	if infos[key] == nil then
		local proto = fluid and prototypes.fluid[name] or not fluid and prototypes.item[name] or nil
		if proto == nil then return nil end
		local group, sub = proto.group, proto.subgroup
		infos[key] = {
			group = fluid and fluidGroup or group.name,
			-- Fluids last --
			groupSort = (fluid and "2" or "1") .. group.order .. "\1" .. group.name,
			sort = table.concat({sub.order, sub.name, proto.order, name}, "\1"),
			localised = proto.localised_name,
		}
		if fluid then infos[key].groupSort = "2" end
	end
	return infos[key]
end

local function qualityLevel(name)
	local quality = prototypes.quality[name]
	return quality ~= nil and quality.level or 0
end

local function compare(a, b)
	if a.section ~= b.section then return a.section < b.section end
	if a.info.sort ~= b.info.sort then return a.info.sort < b.info.sort end
	if a.kind ~= b.kind then return kindOrder[a.kind] < kindOrder[b.kind] end
	local levelA, levelB = qualityLevel(a.quality), qualityLevel(b.quality)
	if levelA ~= levelB then return levelA < levelB end
	return a.key < b.key
end

-------------------------------------------------- Search --------------------------------------------------

-- The translation of a name arrives later (GUI.onStringTranslated), until then the internal name counts --
local function matches(GUITable, entry, search)
	if search == "" then return true end
	local names = GUITable.vars.translated
	local text = names ~= nil and names[helpers.table_to_json(entry.info.localised)] or entry.name
	return string.find(string.lower(text), search, 1, true) ~= nil
end

-------------------------------------------------- Content --------------------------------------------------

local function add(list, GUITable, search, entry)
	entry.info = info(entry.name, entry.fluid)
	-- Left over from a removed mod --
	if entry.info == nil or matches(GUITable, entry, search) == false then return end
	table.insert(list, entry)
end

-- Everything in the network. Storages with a filter stay visible at 0 --
function NE:networkEntries(GUITable, search)
	local list, dn = {}, self.MF.dataNetwork
	for _, tank in pairs(dn.DTKTable) do
		local name = valid(tank) and (tank.inventoryFluid or tank.filter) or nil
		if name ~= nil then
			add(list, GUITable, search, {kind="DTK", fluid=true, name=name, count=tank.inventoryCount or 0, key="N.E.DTK," .. tank.ent.unit_number, style="MF_Button_Purple"})
		end
	end
	for _, storage in pairs(dn.DSRTable) do
		local name = valid(storage) and (storage.inventoryItem or storage.filter) or nil
		if name ~= nil then
			local entries = storage:contentList()
			if #entries == 0 then entries = {{quality=IS.defaultQuality, count=0}} end
			for _, entry in ipairs(entries) do
				local unit = storage.ent.unit_number
				add(list, GUITable, search, {kind="DSR", name=name, quality=entry.quality, count=entry.count, key="N.E.DSR" .. unit .. "_" .. entry.quality, style="shortcut_bar_button_green", tags={ID=unit, quality=entry.quality}})
			end
		end
	end
	for _, entry in ipairs(self.MF.II:contents()) do
		add(list, GUITable, search, {kind="Inv", name=entry.name, quality=entry.quality, count=entry.count, key="N.E.Inv" .. entry.name .. "|" .. entry.quality, style="shortcut_bar_button_blue", tags={ID=self.entID, name=entry.name, quality=entry.quality}})
	end
	return list
end

function NE:playerEntries(GUITable, MFPlayer, search)
	local list = {}
	for _, entry in ipairs(IS.inventoryEntries(MFPlayer.ent.get_main_inventory())) do
		if entry.count > 0 then
			add(list, GUITable, search, {kind="PInv", name=entry.name, quality=entry.quality, count=entry.count, key="N.E.PInv" .. entry.name .. "|" .. entry.quality, style="shortcut_bar_button_blue", tags={ID=self.entID, name=entry.name, quality=entry.quality}})
		end
	end
	return list
end

-------------------------------------------------- Buttons --------------------------------------------------

local colors = {DTK="purple", DSR="green", Inv="blue", PInv="blue"}

local function tooltip(entry)
	local icon = entry.fluid and "" or IS.richText(entry.name, entry.quality) .. " "
	return {"", icon, "[color=" .. colors[entry.kind] .. "]", entry.info.localised, "[/color]\n[color=yellow]", Util.toRNumber(entry.count), "[/color]"}
end

local function groupHeader(GUITable, pane, group, kinds, open)
	local row = GAPI.addFlow(GUITable, "", pane, "horizontal")
	row.style.vertical_align = "center"
	row.style.top_margin = 3
	local arrow = open and "utility/collapse" or "utility/expand"
	GAPI.addButton(GUITable, "N.E.Fold", row, arrow, arrow, {"gui-description.DAToggleTT"}, 20, false, true, nil, nil, {group=group})
	local proto = prototypes.item_group[group]
	local sprite = "item-group/" .. group
	if helpers.is_valid_sprite_path(sprite) then
		local icon = row.add{type="sprite", sprite=sprite, resize_to_sprite=false}
		icon.style.size = 20
	end
	local label = GAPI.addLabel(GUITable, "", row, {"", proto ~= nil and proto.localised_name or group, " (" .. kinds .. ")"}, nil, nil, false, nil, _mfLabelType.yellowTitle)
	label.style.maximal_width = 230
end

-- saved: name of the table with the state of this list in GUITable.vars --
local function showList(GUITable, pane, saved, entries, grouped, fold)
	for _, entry in ipairs(entries) do entry.section = grouped and entry.info.groupSort or "" end
	table.sort(entries, compare)

	-- The same buttons as last time: only the numbers --
	local parts = {tostring(grouped)}
	for _, entry in ipairs(entries) do table.insert(parts, entry.key .. "/" .. entry.name) end
	for group, closed in pairs(grouped and fold or {}) do if closed then table.insert(parts, "-" .. group) end end
	local layout = table.concat(parts, "\n")
	local state = GUITable.vars[saved]
	local rebuild = state == nil or state.layout ~= layout
	if rebuild then
		pane.clear()
		state = {layout=layout, buttons={}, counts={}}
		GUITable.vars[saved] = state
	end

	local kinds, names = {}, {}
	if rebuild and grouped then
		for _, entry in ipairs(entries) do
			local group = entry.info.group
			local key = group .. "\1" .. entry.name
			if names[key] == nil then
				names[key] = true
				kinds[group] = (kinds[group] or 0) + 1
			end
		end
	end

	local current, target = nil, nil
	for _, entry in ipairs(entries) do
		if rebuild then
			local section = grouped and entry.info.group or ""
			if section ~= current then
				current, target = section, nil
				local open = fold == nil or fold[section] ~= true
				if grouped then groupHeader(GUITable, pane, section, kinds[section], open) end
				if open then target = GAPI.addTable(GUITable, "", pane, 8) end
			end
			if target ~= nil then
				local sprite = (entry.fluid and "fluid/" or "item/") .. entry.name
				state.buttons[entry.key] = GAPI.addButton(GUITable, entry.key, target, sprite, sprite, tooltip(entry), 37, false, true, entry.count, entry.style, entry.tags)
				state.counts[entry.key] = entry.count
			end
		elseif state.counts[entry.key] ~= nil and state.counts[entry.key] ~= entry.count then
			local button = state.buttons[entry.key]
			if button ~= nil and button.valid then
				button.number = entry.count
				button.tooltip = tooltip(entry)
			end
			state.counts[entry.key] = entry.count
		end
	end
end

function NE:clearLists(GUITable)
	GUITable.vars.NENetworkList, GUITable.vars.NEPlayerList = nil, nil
	GUITable.vars.InventoryScrollPane.clear()
	GUITable.vars.PlayerInventoryScrollPane.clear()
end

function NE:updateLists(GUITable, MFPlayer, searchText)
	local search = string.lower(searchText or "")
	local grouped = MFPlayer.explorerMode ~= "storage"
	local entries = self:networkEntries(GUITable, search)
	if grouped == false then
		-- One storage after the other, without headers --
		for _, entry in ipairs(entries) do entry.info = setmetatable({sort=kindOrder[entry.kind] .. entry.info.sort}, {__index=entry.info}) end
	end
	-- While searching every group with a match is open --
	showList(GUITable, GUITable.vars.InventoryScrollPane, "NENetworkList", entries, grouped, search == "" and MFPlayer.explorerFold or nil)
	showList(GUITable, GUITable.vars.PlayerInventoryScrollPane, "NEPlayerList", self:playerEntries(GUITable, MFPlayer, search), false, nil)
end

-------------------------------------------------- Settings --------------------------------------------------

function NE.addModeSwitch(GUITable, parent, MFPlayer)
	GAPI.addLabel(GUITable, "", parent, {"gui-description.NEMode"}, nil, {"gui-description.NEModeTT"}, false, nil, _mfLabelType.yellowTitle)
	GAPI.addSwitch(GUITable, "N.E.Mode", parent, {"gui-description.NEModeType"}, {"gui-description.NEModeStorage"}, {"gui-description.NEModeTT"}, {"gui-description.NEModeTT"}, MFPlayer.explorerMode == "storage" and "right" or "left", false)
end

-- Return true if the element was a setting of the list --
function NE.listInteraction(event, MFPlayer)
	local name = event.element.name
	if name == "N.E.Mode" then
		MFPlayer.explorerMode = event.element.switch_state == "right" and "storage" or "type"
		return true
	elseif name == "N.E.Fold" then
		local group = event.element.tags.group
		MFPlayer.explorerFold = MFPlayer.explorerFold or {}
		MFPlayer.explorerFold[group] = MFPlayer.explorerFold[group] ~= true or nil
		return true
	end
	return false
end
