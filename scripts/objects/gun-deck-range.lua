-- GUN DECK RANGE CIRCLES (extends GD) --
-- One colored circle per turret type around the Mobile Factory, turrets with a limited firing arc
-- show the sector they cover. The game doesn't tell mods where the mouse is, only which entity it
-- points at: the circles appear while the player points at the Mobile Factory, or all the time.
-- The drawings hang on the entities, so they move along without any script.
--
-- Options per player: MFPlayer.varTable.gunDeckRange = {mode, hidden={[turret name]=true}, colors={[turret name]=index}}
-- State per player: MFPlayer.rangeView = {key=what is drawn, objects={LuaRenderObject}}

GD.rangeModes = {"off", "hover", "always"}

local palette = {
	{1, 0.75, 0.1}, {0.25, 0.75, 1}, {1, 0.35, 0.3}, {0.4, 1, 0.4}, {0.85, 0.45, 1},
	{0.2, 1, 0.85}, {1, 0.55, 0.8}, {0.75, 0.9, 0.2}, {0.55, 0.6, 1}, {0.9, 0.9, 0.9}
}

function GD.rangeOptions(MFPlayer)
	local vars = MFPlayer.varTable
	if vars.gunDeckRange == nil then
		-- The old debug display was only on or off --
		vars.gunDeckRange = {mode=vars.gunDeckDebug == true and "always" or "hover", hidden={}, colors={}}
		vars.gunDeckDebug = nil
	end
	return vars.gunDeckRange
end

-- A turret type keeps its color --
function GD.rangeColor(options, name)
	if options.colors[name] == nil then options.colors[name] = table_size(options.colors) + 1 end
	return palette[(options.colors[name] - 1) % #palette + 1]
end

-- Turrets that shoot the same way: {name, count, radius, min, arc (0..0.5 or nil), facing, anchor}, sorted --
function GD.rangeGroups(MF)
	local groups, list = {}, {}
	local box = MF.ent.prototype.selection_box
	local hull = math.max(math.abs(box.left_top.x), math.abs(box.right_bottom.x), math.abs(box.left_top.y), math.abs(box.right_bottom.y))
	for _, td in pairs(MF.gunDeck ~= nil and MF.gunDeck.turrets or {}) do
		local turret = td.entity
		local twin = td.twin ~= nil and td.twin.valid and td.twin or nil
		if turret ~= nil and turret.valid and (twin ~= nil or td.turretType ~= nil) then
			local attack = turret.prototype.attack_parameters or {}
			local group = {name=turret.name, count=0, min=attack.min_range or 0, anchor=MF.ent}
			local turn
			if twin ~= nil then
				group.radius = td.range * turret.quality.range_multiplier
				-- With ammo that could hit the Mobile Factory the twin has a smaller arc than the turret --
				turn = twin.prototype.attack_parameters.turn_range or 1
				if td.twinOutside then
					group.anchor = twin
					group.facing = twin.direction / 16
				end
			else
				-- Script combat: measured from the hull, the arc turns with the Mobile Factory --
				group.radius = td.range + hull
				turn = td.turnRange or 1
				group.facing = math.floor(((td.gdDirection or 0) / 16 + MF.ent.orientation) % 1 * 64 + 0.5) / 64 % 1
			end
			if turn < 1 then group.arc = math.min(turn, 0.5) elseif group.anchor == MF.ent then group.facing = nil end
			group.key = string.format("%s|%.2f|%s|%s|%s", group.name, group.radius, tostring(group.arc), tostring(group.facing), group.anchor == MF.ent and "m" or "t")
			if groups[group.key] == nil then
				groups[group.key] = group
				list[#list + 1] = group
			end
			groups[group.key].count = groups[group.key].count + 1
		end
	end
	table.sort(list, function(a, b) return a.key < b.key end)
	return list
end

function GD.clearRange(MFPlayer)
	local view = MFPlayer.rangeView
	if view == nil then return end
	for _, object in pairs(view.objects) do if object.valid then object.destroy() end end
	MFPlayer.rangeView = nil
end

local function offset(orientation, distance)
	local angle = orientation * 2 * math.pi
	return {distance * math.sin(angle), -distance * math.cos(angle)}
end

-- Draw what changed. legend: list of all shown types above the Mobile Factory --
function GD.drawRange(MF, MFPlayer, legend)
	local options = GD.rangeOptions(MFPlayer)
	local groups, key = {}, {tostring(legend), MF.ent.unit_number, MF.ent.surface.index}
	for _, group in ipairs(GD.rangeGroups(MF)) do
		if options.hidden[group.name] ~= true then
			groups[#groups + 1] = group
			key[#key + 1] = group.key .. "|" .. group.count
		end
	end
	key = table.concat(key, ";")
	local view = MFPlayer.rangeView
	if view ~= nil and view.key == key then
		-- The game removes drawings when their entity is gone (twin replaced) --
		local complete = true
		for _, object in pairs(view.objects) do if object.valid == false then complete = false break end end
		if complete then return end
	end
	GD.clearRange(MFPlayer)
	local objects = {}
	MFPlayer.rangeView = {key=key, objects=objects}

	local surface, players = MF.ent.surface, {MFPlayer.index}
	local function draw(type, values)
		values.surface, values.players = surface, players
		objects[#objects + 1] = rendering["draw_" .. type](values)
	end
	local function text(anchor, position, caption, color)
		draw("text", {text=caption, target={entity=anchor, offset=position}, color=color, scale=2, alignment="center", vertical_alignment="middle", use_rich_text=true})
	end

	local legendRows, byName = {}, {}
	for i, group in ipairs(groups) do
		local c = GD.rangeColor(options, group.name)
		local color = {c[1], c[2], c[3], 1}
		-- Labels next to each other, else those of similar circles lie on top of each other --
		local labelAt = (i - 1) * 0.04 - (#groups - 1) * 0.02
		if group.arc ~= nil then
			local from, to = group.facing - group.arc / 2, group.facing + group.arc / 2
			local start, angle = from * 2 * math.pi - math.pi / 2, group.arc * 2 * math.pi
			-- Colors with alpha are premultiplied --
			draw("arc", {color={c[1] * 0.08, c[2] * 0.08, c[3] * 0.08, 0.08}, min_radius=group.min, max_radius=group.radius, start_angle=start, angle=angle, target=group.anchor, draw_on_ground=true})
			draw("arc", {color=color, min_radius=group.radius - 0.12, max_radius=group.radius, start_angle=start, angle=angle, target=group.anchor})
			for _, edge in ipairs({from, to}) do
				draw("line", {color=color, width=3, from={entity=group.anchor, offset=offset(edge, group.min)}, to={entity=group.anchor, offset=offset(edge, group.radius)}})
			end
			labelAt = group.facing
		else
			draw("circle", {color=color, radius=group.radius, width=4, target=group.anchor})
			-- Closer than this the turret can't shoot, only worth a circle outside of the hull --
			if group.min > 4 then draw("circle", {color=color, radius=group.min, width=2, target=group.anchor}) end
		end
		text(group.anchor, offset(labelAt, group.radius), "[entity=" .. group.name .. "] " .. group.count .. "×", color)

		local row = byName[group.name]
		if row == nil then
			row = {name=group.name, count=0, radius=0, color=color}
			byName[group.name] = row
			legendRows[#legendRows + 1] = row
		end
		row.count, row.radius = row.count + group.count, math.max(row.radius, group.radius)
	end
	if legend ~= true then return end
	for i, row in ipairs(legendRows) do
		text(MF.ent, {0, -5 - (#legendRows - i) * 1.5}, {"", "[entity=" .. row.name .. "] ", {"gui-description.GunDeckRangeRow", row.count, string.format("%.3g", row.radius)}}, row.color)
	end
end

-- Show, refresh or remove the circles of the owner: twice per second and when he points at something else --
function GD.updateRange(MF)
	local player, MFPlayer = getPlayer(MF.player), getMFPlayer(MF.player)
	if player == nil or MFPlayer == nil then return end
	local mode = GD.rangeOptions(MFPlayer).mode
	local hovered = MF.ent ~= nil and MF.ent.valid and player.selected == MF.ent
	if player.connected and MF.ent ~= nil and MF.ent.valid and (mode == "always" or (mode == "hover" and hovered)) then
		GD.drawRange(MF, MFPlayer, hovered)
	else
		GD.clearRange(MFPlayer)
	end
end

-- The mouse points at another entity --
function GD.onSelectedEntityChanged(event)
	local player = getPlayer(event.player_index)
	local MF = player ~= nil and getMF(player.name) or nil
	if MF == nil or MF.ent == nil or MF.ent.valid == false then return end
	if player.selected == MF.ent or event.last_entity == MF.ent then GD.updateRange(MF) end
end
