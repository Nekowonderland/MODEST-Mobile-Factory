-- BIG RESOURCE CATCHERS (5x5 and 9x9) --
-- The ore under the center decides the kind. Field by field, from the top left to the bottom right,
-- all ore of this kind in the area is pulled into the catcher (self.stored). Meanwhile enemies around
-- it attack in waves (ACT.danger, map settings MF-catcher-*).
--   mined:     the filled item keeps what is inside, also when it is not done yet
--   destroyed: a share of the content is lost (MF-catcher-loss), the rest stays on the ground
--   placed filled: the ore is spread over the Dimensional Tiles of the area
-- Fluids, fissures and infinite ores are only for the small Resource Catcher.
-- Numbers: _mfNetworkConfig.catcher. The filled items use the tags of the small one (RC.contentToItemTags).

local config = _mfNetworkConfig.catcher
local colors = {idle={1, 0.12, 0.16}, catching={1, 0.6, 0.12}, done={0.24, 1, 0.31}}

ACT = {
	ent = nil,
	player = "",
	MF = nil,
	entID = 0,
	updateTick = 12,
	lastUpdate = 0,
	state = "start",     -- start, catching, done, release, none
	resourceName = nil,
	stored = 0,
	index = 0,           -- fields looked at
	fields = 0,          -- fields caught
	total = 0,
	nextField = 0,
	nextWave = 0,
	sent = nil,          -- unit numbers of the enemies already sent
	light = nil,
	text = nil,
}

local function setting(name) return settings.global[name].value end

function ACT:type() return config.types[self.ent.name] end

function ACT:new(object)
	if object == nil or object.last_user == nil then return end
	local t = setmetatable({}, {__index = ACT})
	t.ent = object
	t.player = object.last_user.name
	t.MF = getMF(t.player)
	t.entID = object.unit_number
	t.sent = {}
	-- A moment to take it away again when it stands wrong --
	t.nextField = game.tick + 60
	t:updateLight()
	UpSys.addObj(t)
	return t
end

function ACT:rebuild(object)
	if object == nil then return end
	setmetatable(object, {__index = ACT})
end

function ACT:remove()
	rendering_destroy(self.light)
	rendering_destroy(self.text)
	UpSys.removeObj(self)
	storage.areaCatcherTable[self.entID] = nil
end

function ACT:valid()
	return self.ent ~= nil and self.ent.valid
end

function ACT:update()
	self.lastUpdate = game.tick
	if valid(self) == false then
		self:remove()
		return
	end
	if game.tick >= self.nextField then
		if self.state == "start" then
			self:start()
		elseif self.state == "catching" then
			self:catchField()
		elseif self.state == "release" then
			self:release()
			if self.ent == nil or self.ent.valid == false then return end
		end
	end
	if self.state == "catching" and game.tick >= self.nextWave then self:sendWave() end
	self:updateLight()
end

-------------------------------------------------- Looks --------------------------------------------------

function ACT:updateLight()
	if rendering_is_valid(self.light) == false then
		self.light = rendering.draw_animation{animation=self.ent.name .. "Light", target=self.ent, surface=self.ent.surface, render_layer="higher-object-under", tint=colors.idle}
	end
	self.light.color = colors[self.state] or colors.idle
end

local function resourceText(name)
	return prototypes.entity[name] ~= nil and {"", "[entity=" .. name .. "] ", prototypes.entity[name].localised_name} or name
end

function ACT:setText(text)
	if rendering_is_valid(self.text) == false then
		self.text = rendering.draw_text{text="", target={entity=self.ent, offset={0, -self:type().size / 2 - 1}}, surface=self.ent.surface, color={1, 1, 1}, scale=1.5, alignment="center", vertical_alignment="middle", use_rich_text=true, forces={self.ent.force}}
	end
	self.text.text = text
end

-- Message to everybody of this force on the map --
function ACT:alert(message)
	for _, player in pairs(self.ent.force.connected_players) do
		player.add_custom_alert(self.ent, {type="item", name=self.ent.name}, message, true)
	end
end

-------------------------------------------------- Catching --------------------------------------------------

-- Only ore that runs out: no fluids, no infinite sources --
local function isOre(proto)
	if proto == nil or proto.infinite_resource == true then return false end
	for _, product in pairs(proto.mineable_properties.products or {}) do
		if product.type ~= "item" then return false end
	end
	return true
end

-- Position of the field number i, row by row --
function ACT:fieldPosition(i)
	local size, center = self:type().size, self.ent.position
	return {x=center.x - (size - 1) / 2 + i % size, y=center.y - (size - 1) / 2 + math.floor(i / size)}
end

function ACT:oresAt(position)
	return self.ent.surface.find_entities_filtered{area={{position.x - 0.45, position.y - 0.45}, {position.x + 0.45, position.y + 0.45}}, type="resource", name=self.resourceName}
end

function ACT:start()
	self.state = "none"
	for _, resource in pairs(self:oresAt(self.ent.position)) do
		if isOre(resource.prototype) then self.resourceName = resource.name break end
	end
	if self.resourceName == nil then
		self:setText({"info.ACTNoOre"})
		return
	end
	for i = 0, self:type().size ^ 2 - 1 do
		if #self:oresAt(self:fieldPosition(i)) > 0 then self.total = self.total + 1 end
	end
	self.state = "catching"
	self.nextWave = game.tick
	-- Half of the pollution at once, the rest with the fields --
	self:pollute(self.total / 2)
	self:showProgress()
end

function ACT:pollute(fields)
	local amount = fields * setting("MF-catcher-pollution")
	if amount > 0 then self.ent.surface.pollute(self.ent.position, amount) end
end

function ACT:showProgress()
	self:setText({"info.ACTProgress", self.fields, self.total, Util.toRNumber(self.stored), resourceText(self.resourceName)})
end

function ACT:catchField()
	local size = self:type().size
	while self.index < size * size do
		local position = self:fieldPosition(self.index)
		self.index = self.index + 1
		local amount = 0
		for _, resource in pairs(self:oresAt(position)) do
			amount = amount + resource.amount
			resource.destroy()
		end
		if amount > 0 then
			self.stored = self.stored + amount
			self.fields = self.fields + 1
			self:pollute(0.5)
			rendering.draw_line{color=colors.catching, width=4, from=position, to={entity=self.ent, offset={0, -0.4}}, surface=self.ent.surface, time_to_live=30}
			self.ent.surface.create_trivial_smoke{name="smoke-fast", position=position}
			self:showProgress()
			-- Without enemies it takes longer --
			self.nextField = game.tick + config.fieldTicks * (self:danger() and 1 or config.safeFactor)
			return
		end
	end
	-- Fields that were emptied by others in the meantime don't count --
	self.state = self.stored > 0 and "done" or "none"
	self:setText(self.stored > 0 and {"info.ACTDone", Util.toRNumber(self.stored), resourceText(self.resourceName)} or {"info.ACTNoOre"})
	if self.stored > 0 then self:alert({"info.ACTDone", Util.toRNumber(self.stored), resourceText(self.resourceName)}) end
end

-------------------------------------------------- Attack --------------------------------------------------

-- Do enemies react here? Peaceful mode belongs to the surface. Without pollution there is nothing --
-- living that would care (Fulgora, Aquilo, levels of the Mobile Factory) --
function ACT:danger()
	local surface = self.ent.surface
	if setting("MF-catcher-attack") == false or surface.no_enemies_mode == true or surface.pollutant_type == nil then return false end
	if surface.peaceful_mode == true and setting("MF-catcher-peaceful") == false then return false end
	return getMFBySurface(surface) == nil
end

-- The closest enemies in range that were not sent yet attack the catcher. Turrets on their way distract them --
function ACT:sendWave()
	self.nextWave = game.tick + config.waveTicks
	if self:danger() == false then return end
	local def = self:type()
	local radius, limit = setting("MF-catcher-radius") * def.radius, setting("MF-catcher-wave") * def.wave
	if radius <= 0 or limit <= 0 then return end
	local forces = {}
	for _, force in pairs(game.forces) do
		if self.ent.force.is_enemy(force) then table.insert(forces, force) end
	end
	if #forces == 0 then return end
	local center, units = self.ent.position, {}
	for _, unit in pairs(self.ent.surface.find_entities_filtered{type={"unit", "spider-unit"}, force=forces, position=center, radius=radius}) do
		if self.sent[unit.unit_number] == nil then
			local x, y = unit.position.x - center.x, unit.position.y - center.y
			table.insert(units, {ent=unit, id=unit.unit_number, distance=x * x + y * y})
		end
	end
	table.sort(units, function(a, b)
		if a.distance ~= b.distance then return a.distance < b.distance end
		return a.id < b.id
	end)
	local count = 0
	for _, unit in ipairs(units) do
		if count >= limit then break end
		local commandable = unit.ent.commandable
		if commandable ~= nil then
			commandable.set_command{type=defines.command.attack, target=self.ent, distraction=defines.distraction.by_enemy}
			self.sent[unit.id] = true
			count = count + 1
		end
	end
	if count > 0 then self:alert({"info.ACTAttack", count}) end
end

-------------------------------------------------- Filled item --------------------------------------------------

function ACT:filledItem()
	return self.stored > 0 and self.resourceName ~= nil and self:type().filled or nil
end

function ACT:contentToItemTags(stack)
	if self.stored <= 0 or self.resourceName == nil then return end
	RC.contentToItemTags({resourceName=self.resourceName, resourceAmount=self.stored}, stack)
end

function ACT:itemTagsToContent(tags)
	if tags.resourceName == nil or (tags.resourceAmount or 0) <= 0 then return end
	self.resourceName, self.stored, self.state = tags.resourceName, tags.resourceAmount, "release"
end

-- Destroyed: a share of the content is gone, the rest lies on the ground as a filled item --
function ACT:died()
	local saved = math.floor(self.stored * (1 - setting("MF-catcher-loss") / 100))
	self.ent.force.print({"info.ACTDied", Util.toRNumber(self.stored - saved), resourceText(self.resourceName)})
	if saved <= 0 then return end
	local inv = game.create_inventory(1)
	inv.insert{name=self:type().filled, count=1, quality=self.ent.quality}
	RC.contentToItemTags({resourceName=self.resourceName, resourceAmount=saved}, inv[1])
	self.ent.surface.spill_item_stack{position=self.ent.position, stack=inv[1], enable_looted=true, allow_belts=false}
	inv.destroy()
end

-- Spread the ore evenly over the free Dimensional Tiles of the area --
function ACT:release()
	self.nextField = game.tick + 100
	if prototypes.entity[self.resourceName] == nil then
		self:setText({"info.ResourceMissing"})
		return
	end
	local surface, free = self.ent.surface, {}
	for i = 0, self:type().size ^ 2 - 1 do
		local position = self:fieldPosition(i)
		if RC.isDimensionalTile(surface.get_tile(position.x, position.y)) and surface.count_entities_filtered{position=position, type="resource"} == 0 then table.insert(free, position) end
	end
	if #free == 0 then
		self:setText({"info.NoDimTile"})
		return
	end
	local left = self.stored
	for i, position in ipairs(free) do
		local amount = math.floor(left / (#free - i + 1))
		if amount > 0 and surface.create_entity{name=self.resourceName, position=position, amount=amount} ~= nil then left = left - amount end
	end
	self.stored = left
	-- All placed: used up like the small one --
	if left <= 0 then
		local ent = self.ent
		self:remove()
		ent.destroy()
	end
end
