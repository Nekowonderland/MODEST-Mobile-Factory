-- INTERPLANETARY UPLINK OBJECT --
-- Stands on a planet, at most one per surface and Mobile Factory. While the Mobile Factory is
-- somewhere else, its Access Points on this surface keep their coupling through the uplink
-- (CN.remoteLink). All of them share its small bandwidth, every item (100 fluid = 1 item) costs
-- Quatron from the Internal Quatron Cube; without traffic it costs nothing.
-- Numbers: _mfNetworkConfig.interplanetary, map settings MF-interplanetary-bandwidth (0 = off) and
-- MF-interplanetary-quatron. Blocks of the window: scripts/GUI/status-blocks.lua

local config = _mfNetworkConfig

IPU = {
	ent = nil,
	player = "",
	MF = nil,
	entID = 0,
	surfaceIndex = 0,
	updateTick = 60,
	lastUpdate = 0,
	state = nil,       -- on, same, noMF, quatron, off, legacy
	bucket = nil,      -- {value, tick} budget, see CN.refill
	moved = 0,         -- items since the last update, not paid yet
	owed = 0,          -- Quatron still to pay
	rate = 0,          -- items per second, smoothed
	costRate = 0,      -- Quatron per second, smoothed
}

local function setting(name, default)
	local entry = settings.global ~= nil and settings.global[name] or nil
	return entry ~= nil and entry.value or default
end

function IPU.get(MF, surfaceIndex)
	local obj = MF ~= nil and MF.uplinks ~= nil and MF.uplinks[surfaceIndex] or nil
	if obj ~= nil and obj.ent ~= nil and obj.ent.valid == true then return obj end
	return nil
end

-- Reason (locale key) why an uplink can't stand here, or nil --
function IPU.placeRefusal(MF, surface)
	if surface.platform ~= nil then return "IPUNoPlatform" end
	if IPU.get(MF, surface.index) ~= nil then return "IPUOnlyOne" end
	return nil
end

function IPU:new(object)
	if object == nil or object.last_user == nil then return end
	local t = {}
	local mt = {}
	setmetatable(t, mt)
	mt.__index = IPU
	t.ent = object
	t.player = object.last_user.name
	t.MF = getMF(t.player)
	t.entID = object.unit_number
	t.surfaceIndex = object.surface.index
	t.bucket = {value=0, tick=game.tick}
	t.MF.uplinks = t.MF.uplinks or {}
	t.MF.uplinks[t.surfaceIndex] = t
	t:updateState()
	UpSys.addObj(t)
	return t
end

function IPU:rebuild(object)
	if object == nil then return end
	local mt = {}
	mt.__index = IPU
	setmetatable(object, mt)
end

function IPU:remove()
	self:pay()
	UpSys.removeObj(self)
	local uplinks = self.MF ~= nil and self.MF.uplinks or nil
	if uplinks ~= nil and uplinks[self.surfaceIndex] == self then uplinks[self.surfaceIndex] = nil end
end

function IPU:valid()
	return self.ent ~= nil and self.ent.valid == true
end

-------------------------------------------------- Bandwidth and Quatron --------------------------------------------------

-- Items per second --
function IPU:bandwidth()
	local ipu = config.interplanetary
	local level = CN.researchLevel(self.ent.force, ipu.prefix, #ipu.factor)
	return setting("MF-interplanetary-bandwidth", ipu.bandwidth) * (level > 0 and ipu.factor[level] or 1) * CN.qualityBandwidth(self.ent)
end

-- Quatron per item with the purity of the Internal Quatron Cube --
function IPU:price()
	local cube = self.MF.internalQuatronObj
	return setting("MF-interplanetary-quatron", config.interplanetary.quatron) / math.max(1, cube ~= nil and EI.energyLevel(cube) or 1) ^ config.quatronCostPower
end

-- Whole items that may be sent this moment --
function IPU:budget()
	return math.max(0, math.floor(CN.refill(self.bucket, self:bandwidth()).value))
end

-- Negative count: items that came back --
function IPU:spend(count)
	self.bucket.value = self.bucket.value - count
	self.moved = self.moved + count
end

-- Pay what was sent, the rest stays owed --
function IPU:pay()
	self.owed = self.owed + self.moved * self:price()
	self.moved = 0
	local cube = self.MF.internalQuatronObj
	if self.owed <= 0 or cube == nil or cube.ent == nil or cube.ent.valid == false then return end
	local paid = math.min(self.owed, EI.energy(cube))
	if paid > 0 then
		EI.removeEnergy(cube, paid)
		self.owed = self.owed - paid
	end
end

function IPU:updateState()
	local MF, old = self.MF, self.state
	local cube = MF.internalQuatronObj
	local bandwidth = self:bandwidth()
	if CN.legacy() then
		self.state = "legacy"
	elseif bandwidth <= 0 then
		self.state = "off"
	elseif MF.ent == nil or MF.ent.valid == false then
		self.state = "noMF"
	elseif MF.ent.surface.index == self.surfaceIndex then
		self.state = "same"
	elseif self:price() > 0 and (cube == nil or cube.ent == nil or cube.ent.valid == false or self.owed > 0 or EI.energy(cube) < bandwidth * self:price()) then
		-- Enough for one second of full traffic --
		self.state = "quatron"
	else
		self.state = "on"
	end
	if self.state == "quatron" and old == "on" then
		local pos = self.ent.position
		self.ent.force.print({"gui-description.IPUStarved", "[gps=" .. pos.x .. "," .. pos.y .. "," .. self.ent.surface.name .. "]"})
	end
end

-- May the Access Points of this surface use it right now --
function IPU:active()
	return self.state == "on"
end

function IPU:usage()
	local bandwidth = self:bandwidth()
	return bandwidth > 0 and math.min(100, self.rate / bandwidth * 100) or 0
end

function IPU:update()
	local seconds = math.max(1, game.tick - self.lastUpdate) / 60
	if self.lastUpdate == 0 then seconds = 1 end
	self.lastUpdate = game.tick
	if self:valid() == false then
		self:remove()
		return
	end
	local rate = math.max(0, self.moved) / seconds
	local cost = rate * self:price()
	self.rate = self.rate + (rate - self.rate) * 0.25
	self.costRate = self.costRate + (cost - self.costRate) * 0.25
	if self.rate < 0.05 then self.rate, self.costRate = 0, 0 end
	self:pay()
	self:updateState()
end

-------------------------------------------------- Window --------------------------------------------------

local levels = {on="good", same="off", noMF="off", quatron="bad", off="off", legacy="off"}

-- Access Points of this surface that are coupled to a port of the Mobile Factory --
function IPU:accessPoints()
	local count = 0
	for _, ap in pairs(storage.networkAccessPointTable) do
		if ap.uplinkPort ~= nil and ap.ent ~= nil and ap.ent.valid and ap.ent.surface.index == self.surfaceIndex then
			local port = CN.getAP(ap.uplinkPort)
			if port ~= nil and port.MF == self.MF then count = count + 1 end
		end
	end
	return count
end

local function surfaceName(ent)
	if ent == nil or ent.valid == false then return "-" end
	local surface = ent.surface
	return surface.localised_name or surface.planet ~= nil and surface.planet.prototype.localised_name or surface.name
end

function IPU:createWindow(GUITable, mainFrame)
	mainFrame.clear()
	GUITable.vars.GUITitle.caption = {"entity-name.MFInterplanetaryUplink"}
	local root = GAPI.addFlow(GUITable, "", mainFrame, "vertical")
	SB.addSummary(GUITable, root, {"Interplanetary", "IPUQuatron"})
	local frame = GAPI.addFrame(GUITable, "IPUFrame", root, "vertical", true)
	frame.style = "MFFrame1"
	frame.style.vertically_stretchable = true
	frame.style.left_padding = 6
	frame.style.right_padding = 6
	frame.style.bottom_padding = 6
	SB.addBlock(GUITable, frame, "Interplanetary", {{"IPURoute"}, {"IPUThroughput", true}, {"IPUPoints"}})
	SB.addBlock(GUITable, frame, "IPUQuatron", {{"IPUCube", true}, {"IPUPrice"}, {"IPUCost"}})
end

function IPU:getTooltipInfos(GUITable, mainFrame, justCreated)
	if justCreated == true then self:createWindow(GUITable, mainFrame) end
	local number = function(value) return value < 100 and string.format("%.1f", value) or Util.toRNumber(value) end
	local bandwidth, points, state = self:bandwidth(), self:accessPoints(), self.state or "same"
	local link = {level=levels[state], reason={"gui-description.IPUState-" .. state}}
	if state == "on" and points == 0 then
		link.level, link.reason = "warn", {"gui-description.IPUNoPoints"}
	elseif state == "on" and self:usage() >= 95 then
		link.level, link.reason = "warn", {"gui-description.IPUFull"}
	end
	local traffic = {"gui-description.IPUValThroughput", number(self.rate), number(bandwidth)}
	SB.setState(GUITable, "Interplanetary", link, {"", {"gui-description.IPUSum"}, " ", traffic})
	SB.setRow(GUITable, "IPURoute", {"", surfaceName(self.ent), " → ", surfaceName(self.MF.ent)})
	SB.setRow(GUITable, "IPUThroughput", traffic, self:usage() / 100, link.level == "warn" and "warn" or "good")
	SB.setRow(GUITable, "IPUPoints", tostring(points))

	local cube = self.MF.internalQuatronObj
	local charge, capacity = cube ~= nil and EI.energy(cube) or 0, cube ~= nil and EI.maxEnergy(cube) or 0
	local quatron = {level="good", reason={"gui-description.DAStatusOK"}}
	if state == "quatron" or charge <= 0 then
		quatron = {level="bad", reason={"gui-description.DAStatusEmpty"}}
	elseif capacity > 0 and charge < capacity * 0.1 then
		quatron = {level="warn", reason={"gui-description.DAStatusLow"}}
	end
	SB.setState(GUITable, "IPUQuatron", quatron, {"gui-description.DASumQuatron", Util.toRNumber(math.floor(charge))})
	SB.setRow(GUITable, "IPUCube", Util.toRNumber(math.floor(charge)) .. " / " .. Util.toRNumber(math.floor(capacity)), capacity > 0 and charge / capacity or 0, quatron.level)
	SB.setRow(GUITable, "IPUPrice", string.format("%.2f", self:price()))
	SB.setRow(GUITable, "IPUCost", {"gui-description.IPUValCost", number(self.costRate), number(bandwidth * self:price())})
end
