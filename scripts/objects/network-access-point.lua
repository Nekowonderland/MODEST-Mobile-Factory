-- NETWORK ACCESS POINT OBJECT --
-- Used for both Access Point entities: the big NetworkAccessPoint and the 1x1 MFMiniAccessPoint,
-- and for the hubs (MFMiniHub, MFHub; design document §21.4): a hub is a wired root that reaches
-- the pool over the backbone to the terminal of its level instead of a coupling. The terminal
-- itself (scripts/objects/terminal.lua) inherits from this class.
-- Legacy wireless mode: the old behaviour, devices inside _mfNAPAreaSize connect wirelessly.
-- Cable mode (see scripts/network/cable-network.lua):
--   * on the factory floor, Gun Deck or outside, an AP is the root of a cable network
--   * inside the Control Room an AP is a port: it can be coupled to APs on other surfaces
--     and gives them access to the pool (Data Network)
--   * every AP burns Quatron (base + channels + devices, cheaper with a higher level),
--     ports pay for the APs coupled to them and recharge them with their own Quatron
--   * a higher Quatron level also gives the AP more bandwidth (CN.apFactor)

local config = _mfNetworkConfig

-- Create the Network Access Point base object --
NAP = {
	ent = nil,
	player = "",
	MF = nil,
	entID = 0,
	isMini = false,
	isHub = false,
	dataNetwork = nil,
	networkAccessPoint = nil,
	consumption = _mfNAPQuatronDrainPerUpdate,
	totalConsumption = 0,
	showArea = false,
	areaRenderID = 0,
	animID = 0,
	noQuatronSpriteID = 0,
	objTable = nil,
	updateTick = 60,
	lastUpdate = 0,
	energyCharge = 0,
	energyLevel = 1,
	energyBuffer = _mfNAPQuatronCapacity,
	-- Cable network --
	links = nil, -- port only: [ap unit_number] = true, APs coupled to this port
	uplinkPort = nil, -- unit_number of the port this AP is coupled to
	starved = false, -- no Quatron left: bandwidth reduced, a backup AP takes over
}

-- Constructor --
function NAP:new(object)
	if object == nil then return end
	local t = {}
	local mt = {}
	setmetatable(t, mt)
	mt.__index = NAP
	t.ent = object
	if object.last_user == nil then return end
	t.player = object.last_user.name
	t.MF = getMF(t.player)
	t.entID = object.unit_number
	t.isMini = (config.accessPoints[object.name] or {}).mini == true
	t.isHub = (config.accessPoints[object.name] or {}).hub == true
	t.dataNetwork = t.MF.dataNetwork
	t.dataNetwork.networkAccessPointTable[object.unit_number] = t
	t.networkAccessPoint = t
	t.objTable = {}
	t.links = {}
	t.energyBuffer = t:apType().quatronBuffer
	if t.isMini ~= true and t.isHub ~= true then
		t.animID = rendering.draw_animation{animation="NetworkAccessPointA", target={object.position.x, object.position.y-0.9}, surface=object.surface, render_layer=131}
	end
	UpSys.addObj(t)
	return t
end

-- Reconstructor --
function NAP:rebuild(object)
	if object == nil then return end
	local mt = {}
	mt.__index = NAP
	setmetatable(object, mt)
end

-- Destructor --
function NAP:remove()
	-- Destroy the Animation and the Area --
	rendering_destroy(self.animID)
	rendering_destroy(self.areaRenderID)
	rendering_destroy(self.noQuatronSpriteID)
	-- Remove from the Update System --
	UpSys.removeObj(self)
	-- Remove all Couplings --
	self:decoupleAll()
	-- Remove from the Data Network --
	self.dataNetwork.networkAccessPointTable[self.entID] = nil
end

-- Is valid --
function NAP:valid()
	if self.ent ~= nil and self.ent.valid then return true end
	return false
end

-- Update --
function NAP:update()

	-- Set the lastUpdate variable --
	self.lastUpdate = game.tick

	-- Check the Validity --
	if valid(self) == false then
		self:remove()
		return
	end

	-- The Quatron capacity depends on the AP type (Mini Access Points have a smaller buffer) --
	self.energyBuffer = self:apType().quatronBuffer

	-- Render the Animation --
	if EI.energy(self) <= 0 and rendering_is_valid(self.noQuatronSpriteID) == false then
		local scale = self.isMini == true and 0.12 or 0.25
		self.noQuatronSpriteID = rendering.draw_sprite{sprite="QuatronIconDisabled", render_layer=131, target=self.ent, surface=self.ent.surface, x_scale=scale, y_scale=scale}
		rendering_destroy(self.animID)
	elseif EI.energy(self) > 0 and rendering_is_valid(self.noQuatronSpriteID) == true then
		rendering_destroy(self.noQuatronSpriteID)
	end
	if self.isMini ~= true and self.isHub ~= true and EI.energy(self) > 0 and rendering_is_valid(self.animID) == false then
		self.animID = rendering.draw_animation{animation="NetworkAccessPointA", target={self.ent.position.x,self.ent.position.y-0.9}, surface=self.ent.surface, render_layer=131}
	end

	-- Render the Area (legacy wireless mode only) --
	if self.showArea == true and CN.legacy() and rendering_is_valid(self.areaRenderID) == false then
			self.areaRenderID = rendering.draw_rectangle{color=_mfGreen, width=5, filled=false, left_top={self.ent.position.x-_mfNAPAreaSize, self.ent.position.y-_mfNAPAreaSize}, right_bottom={self.ent.position.x+_mfNAPAreaSize, self.ent.position.y+_mfNAPAreaSize}, surface=self.ent.surface}
	elseif self.showArea == false or CN.legacy() == false then
			rendering_destroy(self.areaRenderID)
	end

	-- Ports recharge the APs coupled to them (cable mode only) --
	if CN.legacy() == false and CN.isPort(self) then
		self:chargeLinks()
	end

	-- Calculate the total Consumption --
	self:updateTotalConsumption()

	-- Remove the Quatron --
	self:removeConsumption()

	-- Without Quatron the AP is starved (cable mode only) --
	if CN.legacy() == false then
		self:updateStarved()
	end

	-- Create the Signals --
	self:createDNSignals()
end

-------------------------------------------------- Cable network --------------------------------------------------

-- Return the configuration of this AP type --
function NAP:apType()
	return config.accessPoints[self.ent.name] or config.accessPoints.NetworkAccessPoint
end

-- Return the cable network infos of this AP (channels, active/standby) --
function NAP:networkInfos()
	return CN.data().apState[self.entID] or {active=false, used=0, max=self:apType().channels, devices={}, storages={}, nets={}}
end

-- Return the number of port slots used by the coupled APs --
function NAP:usedPortSlots()
	local used = 0
	for unit, _ in pairs(self.links or {}) do
		local ap = CN.getAP(unit)
		if ap ~= nil then
			used = used + ap:apType().slotCost
		else
			self.links[unit] = nil
		end
	end
	return used
end

-- Return true if this port can take the given AP --
function NAP:canCouple(ap)
	if CN.isPort(self) == false or ap == nil or CN.isPort(ap) then return false end
	-- Hubs and terminals are wired over the backbone, never coupled --
	if CN.isHub(ap) or CN.isTerminal(ap) then return false end
	if ap.dataNetwork ~= self.dataNetwork then return false end
	if self.links ~= nil and self.links[ap.entID] == true then return false end
	local slots = self:apType().portSlots
	-- A Mini port only serves one Mini Access Point --
	if self.isMini == true and ap.isMini ~= true then return false end
	return self:usedPortSlots() + ap:apType().slotCost <= slots
end

-- Couple an AP to this port --
function NAP:couple(ap)
	if self:canCouple(ap) == false then return false end
	-- An AP can only be coupled to one port --
	ap:decoupleUplink()
	self.links = self.links or {}
	self.links[ap.entID] = true
	ap.uplinkPort = self.entID
	CN.markDirty(ap.ent.surface.index)
	return true
end

-- Remove the coupling of this AP to its port --
function NAP:decoupleUplink()
	if self.uplinkPort == nil then return end
	local port = storage.networkAccessPointTable[self.uplinkPort]
	if port ~= nil and port.links ~= nil then port.links[self.entID] = nil end
	self.uplinkPort = nil
	if self.ent ~= nil and self.ent.valid then CN.markDirty(self.ent.surface.index) end
end

-- Remove every coupling (as port and as coupled AP) --
function NAP:decoupleAll()
	for unit, _ in pairs(self.links or {}) do
		local ap = storage.networkAccessPointTable[unit]
		if ap ~= nil and ap.uplinkPort == self.entID then
			ap.uplinkPort = nil
			if ap.ent ~= nil and ap.ent.valid then CN.markDirty(ap.ent.surface.index) end
		end
	end
	self.links = {}
	self:decoupleUplink()
end

-- Recharge every AP coupled to this port with the port's Quatron (self is the port) --
-- The coupled AP gets the Quatron level of the port --
function NAP:chargeLinks()
	for unit, _ in pairs(self.links or {}) do
		local ap = CN.getAP(unit)
		if ap == nil or ap.uplinkPort ~= self.entID then
			self.links[unit] = nil
		elseif CN.isCoupled(ap) and EI.energy(self) > 0 then
			-- Read the level first: emptying the port resets it to 1 --
			local level = EI.energyLevel(self)
			local amount = math.min(EI.missingEnergy(ap), EI.energy(self))
			if amount > 0 then
				local added = EI.addEnergy(ap, amount, level)
				if added ~= nil and added > 0 then EI.removeEnergy(self, added) end
			end
			-- Remember the delivered level for the AP's GUI (mixing with older Quatron lowers it) --
			ap.portLevel = level
		end
	end
end

-- Update the starved state: an AP without Quatron runs with strongly reduced bandwidth --
function NAP:updateStarved()
	local starved = EI.energy(self) <= 0
	if starved ~= (self.starved == true) then
		self.starved = starved
		-- A starved AP hands its network over to a backup AP, if there is one --
		CN.markDirty(self.ent.surface.index)
		if starved == true then
			self.ent.force.print({"gui-description.MFNetAPStarved", "[gps=" .. self.ent.position.x .. "," .. self.ent.position.y .. "," .. self.ent.surface.name .. "]"})
		end
	end
end

-------------------------------------------------- Signals / Consumption --------------------------------------------------

-- Create all Signals --
function NAP:createDNSignals()
	local behavior = self.ent.get_control_behavior()
	if behavior == nil then return end
	local section
	if behavior.sections_count > 0 then
		section = behavior.get_section(1)
		section.filters = {}
	else
		section = behavior.add_section()
	end

	local i = 1
	local function addSignal(signalType, name, quality, count)
		if i > 999 then return end
		section.set_slot(i, {value={type=signalType, name=name, quality=quality or "normal"}, min=math.min(math.floor(count), 2147483647)})
		i = i + 1
	end

	-- Network status (cable mode): channels used/max, uplink usage in %, Quatron charge --
	if CN.legacy() == false then
		local infos = self:networkInfos()
		addSignal("virtual", "signal-C", nil, infos.used or 0)
		addSignal("virtual", "signal-M", nil, infos.max or 0)
		addSignal("virtual", "signal-B", nil, self:uplinkUsage())
		addSignal("virtual", "signal-Q", nil, EI.energy(self))
	end

	-- The Items this AP can reach: the pool if coupled, otherwise its local Network Storages --
	if CN.legacy() or CN.isCoupled(self) then
		for _, entry in pairs(self.dataNetwork.invObj:contents()) do
			addSignal("item", entry.name, entry.quality, entry.count)
		end
		for _, ds in pairs(self.dataNetwork.DSRTable) do
			if ds.inventoryItem ~= nil then
				for _, entry in pairs(ds:contentList()) do
					addSignal("item", ds.inventoryItem, entry.quality, entry.count)
				end
			end
		end
	else
		for _, ns in pairs(CN.localStorages(self)) do
			for _, entry in pairs(ns:contents()) do
				addSignal("item", entry.name, entry.quality, entry.count)
			end
		end
	end

	-- Fluid signals are not supported in constant-combinator sections in Factorio 2.0
end

-- Percent for the GUI: one decimal below 10 %, so a lightly used coupling doesn't show 0 % --
function NAP.usageText(usage)
	if usage > 0 and usage < 10 then return string.format("%.1f", usage) end
	return tostring(math.floor(usage))
end

-- Return the usage of the coupling bandwidth in percent (0 = idle, 100 = saturated) --
-- Measured traffic over the last few seconds (CN.uplinkUsage) --
function NAP:uplinkUsage()
	if CN.isCoupled(self) == false then return 0 end
	return CN.uplinkUsage(self)
end

-- Calculate the Total Consumption --
-- Legacy mode: own consumption + fixed device consumption, divided by level ^ _mfQuatronScalePower, rounded up --
-- Cable mode: AP base cost + used channels (+ coupled APs for a port) + devices, where Data Assemblers, --
-- Matter and Fluid Interactors pay pocket upkeep + transfers (CN.pocketCost), divided by --
-- level ^ quatronCostPower. A higher level also raises the bandwidth (CN.apFactor) --
function NAP:updateTotalConsumption()
	local legacy = CN.legacy()
	local totalConsumption = self.consumption
	local pocket = 0
	if legacy == false then
		totalConsumption = self:apType().quatronBase + config.quatronPerChannel * (self:networkInfos().used or 0)
		if CN.isPort(self) then
			totalConsumption = totalConsumption + config.quatronPerLink * table_size(self.links or {})
		end
	end
	for k, obj in pairs(self.objTable) do
		if valid(obj) == false then
			self.objTable[k] = nil
		else
			local cost = legacy == false and CN.pocketCost(obj) or nil
			if cost ~= nil then
				pocket = pocket + cost
				totalConsumption = totalConsumption + cost
			else
				totalConsumption = totalConsumption + (obj.consumption or 0)
			end
		end
	end
	local level = EI.energyLevel(self) or 1
	if legacy then
		self.totalConsumption = math.ceil(totalConsumption / (level ^ _mfQuatronScalePower))
	else
		local divisor = level ^ config.quatronCostPower
		self.totalConsumption = totalConsumption / divisor
		self.pocketConsumption = pocket / divisor
	end
end

-- Remove the Quatron Consumed --
function NAP:removeConsumption()
	-- Check and Remove Quatron --
	if self.totalConsumption >= EI.energy(self) then
		self.energyCharge = 0
	else
		self.energyCharge = EI.energy(self) - self.totalConsumption
	end
end

-------------------------------------------------- GUI --------------------------------------------------

-- Tooltip Infos --
function NAP:getTooltipInfos(GUITable, mainFrame, justCreated)

	-- Create the Data Network Frame --
	DN.addDataNetworkFrame(GUITable, mainFrame, self, justCreated)

	if justCreated == true then

		-- Set the GUI Title --
		GUITable.vars.GUITitle.caption = {"", Util.getLocEntityName(self.ent.name)}

		-- Set the Main Frame Height --
		mainFrame.style.height = 450

		-- Create the Information Frame --
		local infoFrame = GAPI.addFrame(GUITable, "", mainFrame, "vertical")
		infoFrame.style = "MFFrame1"
		infoFrame.style.vertically_stretchable = true
		infoFrame.style.minimal_width = 200
		infoFrame.style.left_margin = 3
		infoFrame.style.left_padding = 3
		infoFrame.style.right_padding = 3

		-- Create the Tite --
		GAPI.addSubtitle(GUITable, "", infoFrame, {"gui-description.Information"})

		-- Create the Show Area Label (legacy wireless mode only) --
		if CN.legacy() then
			GAPI.addLabel(GUITable, "", infoFrame, {"gui-description.ShowNAPArea"}, nil, nil, false, nil, _mfLabelType.yellowTitle)
			GAPI.addSwitch(GUITable, "N.A.P.AreaSwitch,", infoFrame, {"gui-description.Off"}, {"gui-description.On"}, "", "", self.showArea == true and "right", false, {ID=self.ent.unit_number})
		end

		-- Create the Information Flow --
		GAPI.addFlow(GUITable, "InformationFlow", infoFrame, "vertical", true)

		-- Create the Connected Structures Frame --
		local conStructuresFrame = GAPI.addFrame(GUITable, "", mainFrame, "vertical")
		conStructuresFrame.style = "MFFrame1"
		conStructuresFrame.style.vertically_stretchable = true
		conStructuresFrame.style.minimal_width = 200
		conStructuresFrame.style.left_margin = 3
		conStructuresFrame.style.left_padding = 3
		conStructuresFrame.style.right_padding = 3

		-- Create the Tite --
		local title = {"gui-description.NAPConnectedStructures"}
		if CN.legacy() == false and CN.isPort(self) then title = {"gui-description.MFNetPortLinks"} end
		GAPI.addSubtitle(GUITable, "", conStructuresFrame, title)

		-- Create the Scroll Pane --
		local conStructuresSC = GAPI.addScrollPane(GUITable, "", conStructuresFrame, nil, false)
		conStructuresSC.style.vertically_stretchable = true
		conStructuresSC.style.bottom_margin = 3

		-- Create the Connected Structures Table --
		GAPI.addTable(GUITable, "ConnectedStructuresTable", conStructuresSC, 1, true)

	end

	-- Get the Information flow and the Connected Structures Table --
	local infoFlow = GUITable.vars.InformationFlow
	local conStructuresTable = GUITable.vars.ConnectedStructuresTable

	-- Clear the Flow and the Table --
	infoFlow.clear()
	conStructuresTable.clear()

	-- Add the Quatron Charge --
	GAPI.addLabel(GUITable, "", infoFlow, {"gui-description.QuatronCharge", Util.toRNumber(EI.energy(self))}, _mfOrange)
	GAPI.addProgressBar(GUITable, "", infoFlow, "", EI.energy(self) .. "/" .. EI.maxEnergy(self), false, _mfPurple, EI.energy(self)/EI.maxEnergy(self), 100)

	-- Create the Quatron Purity --
	GAPI.addLabel(GUITable, "", infoFlow, {"gui-description.Quatronlevel", string.format("%.3f", EI.energyLevel(self))}, _mfOrange)
	GAPI.addProgressBar(GUITable, "", infoFlow, "", "", false, _mfPurple, EI.energyLevel(self)/20, 100)

	-- Cable network informations --
	if CN.legacy() == false then
		self:addNetworkInfos(GUITable, infoFlow)
		if CN.isPort(self) then
			self:addPortList(GUITable, conStructuresTable)
			return
		end
	end

	-- Show the Connected Structures List --
	for _, obj in pairs(self.objTable) do
		-- Check the Structure --
		if valid(obj) == true then
			-- Create the Label --
			GAPI.addLabel(GUITable, "", conStructuresTable, {"", Util.getLocEntityName(obj.ent.name)}, nil, {"", {"gui-description.mfPosition"}, ": ", obj.ent.position.x, ";", obj.ent.position.y, " - ", obj.ent.surface.name})
		end
	end

end

-- Add the cable network informations of this AP --
function NAP:addNetworkInfos(GUITable, gui)
	local infos = self:networkInfos()
	GAPI.addLine(GUITable, "", gui, "horizontal")

	-- Quatron cost and level bonus --
	-- Quatron level vs. the level its port delivers: mixing with older, purer or less pure Quatron --
	if CN.isCoupled(self) and CN.isPort(self) == false and self.portLevel ~= nil then
		local own = EI.energyLevel(self) or 1
		local color = own + 0.05 < self.portLevel and _mfYellow or _mfOrange
		GAPI.addLabel(GUITable, "", gui, {"gui-description.MFNetPortLevel", string.format("%.2f", own), string.format("%.2f", self.portLevel)}, color, {"gui-description.MFNetPortLevelTT"})
	end
	GAPI.addLabel(GUITable, "", gui, {"gui-description.MFNetQuatronCost", string.format("%.2f", self.totalConsumption or 0), string.format("%.0f", math.max(0, CN.apFactor(self) - 1) * 100)}, _mfOrange, {"gui-description.MFNetQuatronCostTT"})
	GAPI.addLabel(GUITable, "", gui, {"gui-description.MFNetPocketCost", string.format("%.2f", self.pocketConsumption or 0), string.format("%.0f", (1 - CN.pocketCostFactor(self.ent.force)) * 100)}, _mfOrange, {"gui-description.MFNetPocketCostTT"})
	if self.starved == true then
		GAPI.addLabel(GUITable, "", gui, {"gui-description.MFNetStarved"}, _mfRed)
	end

	-- A port only shows its slots --
	if CN.isPort(self) then
		GAPI.addLabel(GUITable, "", gui, {"gui-description.MFNetPortSlots", self:usedPortSlots(), self:apType().portSlots}, _mfOrange, {"gui-description.MFNetPortSlotsTT"})
		return
	end

	-- Active / Standby --
	if infos.active == true then
		GAPI.addLabel(GUITable, "", gui, {"gui-description.MFNetAPActive"}, _mfGreen)
	else
		GAPI.addLabel(GUITable, "", gui, {"gui-description.MFNetAPStandby"}, _mfYellow, {"gui-description.MFNetAPStandbyTT"})
	end

	-- Channels --
	GAPI.addLabel(GUITable, "", gui, {"gui-description.MFNetChannels", infos.used or 0, infos.max or 0}, _mfOrange)

	-- Pool access: hubs over the backbone, the terminal always, APs over a coupling --
	if CN.isHub(self) or CN.isTerminal(self) then
		if CN.isCoupled(self) then
			GAPI.addLabel(GUITable, "", gui, {"gui-description.MFNetBackboneLinked", Util.toRNumber(CN.uplinkBandwidth(self)), NAP.usageText(self:uplinkUsage())}, _mfGreen)
		else
			GAPI.addLabel(GUITable, "", gui, {"gui-description.MFNetBackboneMissing"}, _mfYellow, {"gui-description.MFNetBackboneMissingTT"})
		end
	elseif CN.isCoupled(self) then
		GAPI.addLabel(GUITable, "", gui, {"gui-description.MFNetCoupled", Util.toRNumber(CN.uplinkBandwidth(self)), NAP.usageText(self:uplinkUsage())}, _mfGreen)
	elseif self.uplinkPort ~= nil and CN.isOutside(self) then
		GAPI.addLabel(GUITable, "", gui, {"gui-description.MFNetCoupledOtherPlanet"}, _mfYellow)
	else
		GAPI.addLabel(GUITable, "", gui, {"gui-description.MFNetNotCoupled"}, _mfYellow, {"gui-description.MFNetNotCoupledTT"})
	end
end

-- Add the coupled and the couplable APs of this port --
function NAP:addPortList(GUITable, gui)
	-- The coupling needs a research --
	local researched = Util.technologyUnlocked("MFNetworkUplink", self.ent.force) ~= false
	if researched == false then
		GAPI.addLabel(GUITable, "", gui, {"gui-description.MFNetUplinkNotResearched"}, _mfRed)
	end
	-- Coupled APs --
	for unit, _ in pairs(self.links or {}) do
		local ap = CN.getAP(unit)
		if ap ~= nil then
			local flow = GAPI.addFlow(GUITable, "", gui, "horizontal")
			GAPI.addSimpleButton(GUITable, "N.A.P.Decouple" .. unit, flow, {"gui-description.MFNetDecouple"}, "", false, {ID=self.entID, target=unit})
			GAPI.addLabel(GUITable, "", flow, {"", Util.getLocEntityName(ap.ent.name), " - ", ap.ent.surface.name, " [gps=", ap.ent.position.x, ",", ap.ent.position.y, ",", ap.ent.surface.name, "]"}, _mfGreen)
		end
	end
	-- Couplable APs --
	if researched == false then return end
	GAPI.addLine(GUITable, "", gui, "horizontal")
	for unit, ap in pairs(storage.networkAccessPointTable or {}) do
		if valid(ap) == true and ap.dataNetwork == self.dataNetwork and CN.isPort(ap) == false and CN.isHub(ap) == false and (self.links == nil or self.links[unit] == nil) then
			local flow = GAPI.addFlow(GUITable, "", gui, "horizontal")
			if self:canCouple(ap) then
				GAPI.addSimpleButton(GUITable, "N.A.P.Couple" .. unit, flow, {"gui-description.MFNetCouple"}, "", false, {ID=self.entID, target=unit})
			end
			local text = {"", Util.getLocEntityName(ap.ent.name), " - ", ap.ent.surface.name, " [gps=", ap.ent.position.x, ",", ap.ent.position.y, ",", ap.ent.surface.name, "]"}
			if ap.uplinkPort ~= nil then text = {"", text, " ", {"gui-description.MFNetCoupledElsewhere"}} end
			GAPI.addLabel(GUITable, "", flow, text, _mfOrange)
		end
	end
end

-- Called if the Player interacted with the GUI --
function NAP.interaction(event)

	-- Show the Area --
	if string.match(event.element.name, "N.A.P.AreaSwitch") then
		-- Get the Object --
		local objID = event.element.tags.ID
		local obj = storage.networkAccessPointTable[objID]
		if valid(obj) == false then return end
		if event.element.switch_state == "left" then
			obj.showArea = false
		else
			obj.showArea = true
		end
		return
	end

	-- Couple an AP to a port --
	if string.match(event.element.name, "N.A.P.Couple") then
		local port = CN.getAP(event.element.tags.ID)
		local ap = CN.getAP(event.element.tags.target)
		if port == nil or ap == nil then return end
		if Util.technologyUnlocked("MFNetworkUplink", port.ent.force) == false then return end
		port:couple(ap)
		return
	end

	-- Decouple an AP from a port --
	if string.match(event.element.name, "N.A.P.Decouple") then
		local port = CN.getAP(event.element.tags.ID)
		local ap = storage.networkAccessPointTable[event.element.tags.target]
		if port == nil or ap == nil or ap.uplinkPort ~= port.entID then return end
		ap:decoupleUplink()
		return
	end

end
