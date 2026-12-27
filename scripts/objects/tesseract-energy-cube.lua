-- TESSERACT ENERGY CUBE --
-- All TEC instances for the same player share one energy pool (MF.tesseractEnergy).
-- The entity buffer (real electric-network accumulator) acts as a bridge to the Factorio
-- electric network; on each update the entity's charge is drained into the pool and
-- redistributed equally.
--
-- Two tiers share this same class (see utils/functions.lua createTableList, both entity
-- names are registered under the "TEC" tag):
--   - TesseractEnergyCube      ("large"): contributes its buffer to the pool's total
--     capacity and gets an equal share of the pool back every update.
--   - TesseractEnergyCubeMini  ("mini"): a pure I/O tap - its own tiny buffer never counts
--     toward the pool's capacity, it just tops itself back up from the pool every update
--     so the electric network always has something to charge from / discharge into.

local TESSERACT_BUFFER = 200e6       -- 200MJ per large cube (must match prototype buffer_capacity)
local TESSERACT_BUFFER_MINI = 10e6   -- 10MJ per mini cube (~5% of the large buffer, same ratio as the Quatron mini)

TEC = {
	ent = nil,
	player = "",
	MF = nil,
	entID = 0,
	spriteID = 0,
	updateTick = 60,
	lastUpdate = 0
}

function TEC:new(object)
	if object == nil then return end
	local t = {}
	local mt = {}
	setmetatable(t, mt)
	mt.__index = TEC
	t.ent = object
	if object.last_user == nil then return end
	t.player = object.last_user.name
	t.MF = getMF(t.player)
	t.entID = object.unit_number
	UpSys.addObj(t)
	return t
end

function TEC:rebuild(object)
	if object == nil then return end
	local mt = {}
	mt.__index = TEC
	setmetatable(object, mt)
end

function TEC:remove()
	-- Drain remaining entity energy into shared pool before leaving UpSys
	if self.ent ~= nil and self.ent.valid and self.MF ~= nil then
		self.MF.tesseractEnergy = (self.MF.tesseractEnergy or 0) + self.ent.energy
	end
	rendering_destroy(self.spriteID)
	UpSys.removeObj(self)
end

function TEC:valid()
	if self.ent ~= nil and self.ent.valid then return true end
	return false
end

-- Is this the small I/O-only variant (as opposed to the pool-contributing large cube)?
function TEC:isMini()
	return self.ent ~= nil and self.ent.valid and self.ent.name == "TesseractEnergyCubeMini"
end

-- This entity's own buffer capacity, depending on its tier
function TEC:bufferSize()
	return self:isMini() and TESSERACT_BUFFER_MINI or TESSERACT_BUFFER
end

function TEC:itemTagsToContent(tags)
	-- Energy lives in the shared MF pool; nothing to restore from the item.
end

function TEC:contentToItemTags(tags)
	-- Called before the entity is mined. Drain entity charge into pool so it is not lost.
	if self.ent ~= nil and self.ent.valid and self.MF ~= nil then
		self.MF.tesseractEnergy = (self.MF.tesseractEnergy or 0) + self.ent.energy
		self.ent.energy = 0
	end
end

-- Number of active LARGE cubes for this player - only these count toward the pool's capacity.
function TEC:_countActive()
	local count = 0
	for _, tec in pairs(storage.tesseractECTable) do
		if tec.player == self.player and valid(tec) and tec:isMini() == false then
			count = count + 1
		end
	end
	return count
end

-- Sum of energy actually held right now across every cube (large + mini) for this player,
-- used for exact tooltip reporting instead of assuming all cubes hold an equal share.
function TEC:_totalHeldEnergy()
	local total = 0
	for _, tec in pairs(storage.tesseractECTable) do
		if tec.player == self.player and valid(tec) then
			total = total + tec.ent.energy
		end
	end
	return total
end

function TEC:update()
	self.lastUpdate = game.tick

	if valid(self) == false then
		self:remove()
		return
	end

	local MF = self.MF
	if MF == nil then return end
	if MF.tesseractEnergy == nil then MF.tesseractEnergy = 0 end

	-- Absorb this entity's electric-network charge into the shared pool
	MF.tesseractEnergy = MF.tesseractEnergy + self.ent.energy
	self.ent.energy = 0

	-- Cap the shared pool at the combined capacity of the currently active LARGE cubes.
	-- Mini cubes are pure I/O pass-throughs and never contribute capacity, so this has to
	-- hold regardless of which tier is running this particular update - otherwise, with no
	-- large cube around, mini cubes could keep merging into an uncapped pool with nothing
	-- ever enforcing the "large cubes only" capacity rule.
	local largeCount = self:_countActive()
	local maxPool = largeCount * TESSERACT_BUFFER
	if MF.tesseractEnergy > maxPool then
		MF.tesseractEnergy = maxPool
	end

	if self:isMini() then
		-- Mini cubes don't divide the pool among themselves - they just top themselves
		-- back up to their own small buffer every update.
		if MF.tesseractEnergy > 0 then
			local share = math.min(MF.tesseractEnergy, TESSERACT_BUFFER_MINI)
			self.ent.energy = share
			MF.tesseractEnergy = math.max(MF.tesseractEnergy - share, 0)
		end
	elseif largeCount > 0 and MF.tesseractEnergy > 0 then
		-- Redistribute an equal share from the pool back to this (large) entity
		local share = math.min(MF.tesseractEnergy / largeCount, TESSERACT_BUFFER)
		self.ent.energy = share
		MF.tesseractEnergy = math.max(MF.tesseractEnergy - share, 0)
	end

	-- Charge sprite: fill level relative to this entity's own buffer size
	local fillPct = self.ent.energy / self:bufferSize()
	local spriteNumber = math.min(math.ceil(fillPct * 16), 16)
	rendering_destroy(self.spriteID)
	self.spriteID = rendering.draw_sprite{
		sprite = "CubeChargeSprite" .. spriteNumber,
		x_scale = 1/7, y_scale = 1/7,
		target = self.ent,
		surface = self.ent.surface,
		target_offset = {0, -0.3},
		render_layer = 131
	}
end

function TEC:getTooltipInfos(GUITable, mainFrame, justCreated)

	if justCreated == true then
		GUITable.vars.GUITitle.caption = self:isMini() and {"gui-description.TesseractEnergyCubeMini"} or {"gui-description.TesseractEnergyCube"}
		local infoFrame = GAPI.addFrame(GUITable, "InformationFrame", mainFrame, "vertical", true)
		infoFrame.style = "MFFrame1"
		infoFrame.style.vertically_stretchable = true
		infoFrame.style.minimal_width = 200
		infoFrame.style.left_margin = 3
		infoFrame.style.left_padding = 3
		infoFrame.style.right_padding = 3
	end

	local infoFrame = GUITable.vars.InformationFrame
	infoFrame.clear()
	GAPI.addSubtitle(GUITable, "", infoFrame, {"gui-description.Information"})

	local MF = self.MF
	local pool = MF ~= nil and (MF.tesseractEnergy or 0) or 0
	local largeCount = self:_countActive()
	local totalEnergy = pool + self:_totalHeldEnergy()
	local totalMax = largeCount * TESSERACT_BUFFER

	GAPI.addLabel(GUITable, "", infoFrame, {"gui-description.EnergyLevel", Util.toRNumber(totalEnergy)}, _mfOrange)
	GAPI.addProgressBar(GUITable, "", infoFrame, "",
		math.floor(totalEnergy) .. "/" .. math.floor(totalMax),
		false, _mfBlue, totalMax > 0 and totalEnergy/totalMax or 0, 100)
	GAPI.addLabel(GUITable, "", infoFrame, {"gui-description.TesseractCubeCount", largeCount}, _mfOrange)

end
