-- TESSERACT QUATRON CUBE --
-- All TQC instances for the same player share one quatron pool (MF.tesseractQuatron /
-- MF.tesseractQuatronLevel). The entity buffer is managed entirely by script since
-- quatron does not flow through the Factorio electric network (I/O = 0J).
--
-- Two tiers share this same class (see utils/functions.lua createTableList, both
-- entity names are registered under the "TQC" tag):
--   - TesseractQuatronCube      ("large"): contributes its buffer to the pool's total
--     capacity and gets an equal share of the pool back every update.
--   - TesseractQuatronCubeMini  ("mini"): an I/O tap - it contributes only its own tiny
--     buffer to the pool's capacity (just enough to top itself back up from what it just
--     drained in) so neighboring Quatron structures (via EI.shareEnergy) always have
--     something to push into / pull from, even with no large cube around.

local TESSERACT_QUATRON_BUFFER = 200e3       -- 200k quatron per large cube (must match prototype buffer_capacity)
local TESSERACT_QUATRON_BUFFER_MINI = 10e3   -- 10k quatron per mini cube (2x the 5k EI transfer speed, ~5% of the large buffer)

TQC = {
	ent = nil,
	player = "",
	MF = nil,
	entID = 0,
	spriteID = 0,
	updateTick = 60,
	lastUpdate = 0,
	energyLevel = 1
}

function TQC:new(object)
	if object == nil then return end
	local t = {}
	local mt = {}
	setmetatable(t, mt)
	mt.__index = TQC
	t.ent = object
	if object.last_user == nil then return end
	t.player = object.last_user.name
	t.MF = getMF(t.player)
	t.entID = object.unit_number
	UpSys.addObj(t)
	return t
end

function TQC:rebuild(object)
	if object == nil then return end
	local mt = {}
	mt.__index = TQC
	setmetatable(object, mt)
end

function TQC:remove()
	-- Drain remaining quatron into shared pool before leaving UpSys
	if self.ent ~= nil and self.ent.valid and self.MF ~= nil then
		local e = self.ent.energy
		if e > 0 then
			TQC._mergeIntoPool(self.MF, e, self.energyLevel)
			self.ent.energy = 0
		end
	end
	rendering_destroy(self.spriteID)
	UpSys.removeObj(self)
end

function TQC:valid()
	if self.ent ~= nil and self.ent.valid then return true end
	return false
end

-- Is this the small I/O-only variant (as opposed to the pool-contributing large cube)?
function TQC:isMini()
	return self.ent ~= nil and self.ent.valid and self.ent.name == "TesseractQuatronCubeMini"
end

-- This entity's own buffer capacity, depending on its tier
function TQC:bufferSize()
	return self:isMini() and TESSERACT_QUATRON_BUFFER_MINI or TESSERACT_QUATRON_BUFFER
end

function TQC:itemTagsToContent(tags)
	-- Quatron lives in the shared MF pool; nothing to restore from the item.
end

function TQC:contentToItemTags(tags)
	-- Called before the entity is mined. Drain entity quatron into pool so it is not lost.
	if self.ent ~= nil and self.ent.valid and self.MF ~= nil then
		local e = self.ent.energy
		if e > 0 then
			TQC._mergeIntoPool(self.MF, e, self.energyLevel)
			self.ent.energy = 0
		end
	end
end

-- Merge an amount of quatron at a given purity level into the MF pool
function TQC._mergeIntoPool(MF, amount, level)
	if MF == nil or amount <= 0 then return end
	if MF.tesseractQuatron == nil then MF.tesseractQuatron = 0 end
	if MF.tesseractQuatronLevel == nil then MF.tesseractQuatronLevel = 1 end

	local pool = MF.tesseractQuatron
	if pool <= 0 then
		MF.tesseractQuatron = amount
		MF.tesseractQuatronLevel = level
	else
		local total = pool + amount
		local effectiveCharge = pool * (MF.tesseractQuatronLevel ^ _mfQuatronScalePower)
		                      + amount * (level ^ _mfQuatronScalePower)
		MF.tesseractQuatron = total
		MF.tesseractQuatronLevel = (effectiveCharge / total) ^ (1 / _mfQuatronScalePower)
	end
end

-- Number of active LARGE cubes for this player - only these count toward the pool's capacity.
function TQC:_countActive()
	local count = 0
	for _, tqc in pairs(storage.tesseractQCTable) do
		if tqc.player == self.player and valid(tqc) and tqc:isMini() == false then
			count = count + 1
		end
	end
	return count
end

-- Number of active MINI cubes for this player.
function TQC:_countActiveMini()
	local count = 0
	for _, tqc in pairs(storage.tesseractQCTable) do
		if tqc.player == self.player and valid(tqc) and tqc:isMini() == true then
			count = count + 1
		end
	end
	return count
end

-- Sum of quatron actually held right now across every cube (large + mini) for this player,
-- used for exact tooltip reporting instead of assuming all cubes hold an equal share.
function TQC:_totalHeldEnergy()
	local total = 0
	for _, tqc in pairs(storage.tesseractQCTable) do
		if tqc.player == self.player and valid(tqc) then
			total = total + tqc.ent.energy
		end
	end
	return total
end

function TQC:update()
	self.lastUpdate = game.tick

	if valid(self) == false then
		self:remove()
		return
	end

	local MF = self.MF
	if MF == nil then return end
	if MF.tesseractQuatron == nil then MF.tesseractQuatron = 0 end
	if MF.tesseractQuatronLevel == nil then MF.tesseractQuatronLevel = 1 end

	-- Drain entity quatron into shared pool (quatron enters via script, not network)
	local e = self.ent.energy
	if e > 0 then
		TQC._mergeIntoPool(MF, e, self.energyLevel)
		self.ent.energy = 0
	end

	-- Cap the shared pool at the combined capacity of the currently active cubes. Large
	-- cubes contribute their full buffer; mini cubes only contribute their own tiny buffer
	-- (they still need to be able to top themselves back up to what they just drained into
	-- the pool - without this, a mini cube with no large cube around would drain its own
	-- energy into the pool and immediately have it capped away to 0 before it could refill).
	local largeCount = self:_countActive()
	local miniCount = self:_countActiveMini()
	local maxPool = largeCount * TESSERACT_QUATRON_BUFFER + miniCount * TESSERACT_QUATRON_BUFFER_MINI
	if MF.tesseractQuatron > maxPool then
		MF.tesseractQuatron = maxPool
	end

	if self:isMini() then
		-- Mini cubes don't divide the pool among themselves - they just top themselves
		-- back up to their own small buffer every update.
		if MF.tesseractQuatron > 0 then
			local share = math.min(MF.tesseractQuatron, TESSERACT_QUATRON_BUFFER_MINI)
			self.ent.energy = share
			self.energyLevel = MF.tesseractQuatronLevel
			MF.tesseractQuatron = math.max(MF.tesseractQuatron - share, 0)
		end
	elseif largeCount > 0 and MF.tesseractQuatron > 0 then
		-- Redistribute an equal share back to this (large) entity
		local share = math.min(MF.tesseractQuatron / largeCount, TESSERACT_QUATRON_BUFFER)
		self.ent.energy = share
		self.energyLevel = MF.tesseractQuatronLevel
		MF.tesseractQuatron = math.max(MF.tesseractQuatron - share, 0)
	end

	-- Charge sprite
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

function TQC:getTooltipInfos(GUITable, mainFrame, justCreated)

	if justCreated == true then
		GUITable.vars.GUITitle.caption = self:isMini() and {"gui-description.TesseractQuatronCubeMini"} or {"gui-description.TesseractQuatronCube"}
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
	local pool = MF ~= nil and (MF.tesseractQuatron or 0) or 0
	local largeCount = self:_countActive()
	local totalQuatron = pool + self:_totalHeldEnergy()
	local totalMax = largeCount * TESSERACT_QUATRON_BUFFER
	local purity = MF ~= nil and (MF.tesseractQuatronLevel or self.energyLevel or 1) or (self.energyLevel or 1)

	GAPI.addLabel(GUITable, "", infoFrame, {"gui-description.QuatronCharge", Util.toRNumber(totalQuatron)}, _mfOrange)
	GAPI.addProgressBar(GUITable, "", infoFrame, "",
		math.floor(totalQuatron) .. "/" .. math.floor(totalMax),
		false, _mfPurple, totalMax > 0 and totalQuatron/totalMax or 0, 100)
	GAPI.addLabel(GUITable, "", infoFrame, {"gui-description.Quatronlevel", string.format("%.3f", purity)}, _mfOrange)
	GAPI.addProgressBar(GUITable, "", infoFrame, "", "", false, _mfPurple, purity / 20, 100)
	GAPI.addLabel(GUITable, "", infoFrame, {"gui-description.TesseractCubeCount", largeCount}, _mfOrange)

end
