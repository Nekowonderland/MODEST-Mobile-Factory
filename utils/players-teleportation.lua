require("utils/functions.lua")

-- Teleport the player inside the Mobile Factory --
function teleportPlayerInside(player, MF)
	if player == nil then return end
	if MF == nil then return end
	-- Check if the Player can enter --
	if player.name ~= MF.player and MF.locked == true then return end
	-- Check Internal Surface and Player --
	if MF.fS == nil then player.print({"", {"gui-description.FSLost"}}) return end
	-- Get the Player direction --
	local direction = player.walking_state.direction
	-- Calcul the future position --
	local position
	if direction == defines.direction.north then
		position = {0,-2}
	elseif direction == defines.direction.northeast or direction == defines.direction.east or direction == defines.direction.southeast then
		position = {2,0}
	elseif direction == defines.direction.south then
		position = {0,2}
	else
		position = {-2,0}
	end
	--Test where the Player can be teleported and teleport the Player --
	if MF.fS.can_place_entity{name="character", position = position} then
		player.teleport(position, MF.fS)
	elseif MF.fS.can_place_entity{name="character", position = {2, 0}} then
		player.teleport({2,0}, MF.fS)
	elseif MF.fS.can_place_entity{name="character", position = {-2, 0}} then
		player.teleport({-2,0}, MF.fS)
	elseif MF.fS.can_place_entity{name="character", position = {0, 2}} then
		player.teleport({0,2}, MF.fS)
	else
		player.teleport({0,-2}, MF.fS)
	end
	-- Play the sound --
	player.surface.play_sound{path="MFEnter", position=player.position}
	-- Save the Mobile Factory last surface and position --
	MF.lastSurface = MF.ent.surface
	MF.lastPosX = MF.ent.position.X
	MF.lastPosY = MF.ent.position.Y
end

-- Teleport the player outside the Mobile Factory --
function teleportPlayerOutside(player)
	-- Find the Mobile Factory --
	local MF = getMFBySurface(player.surface)
	if MF == nil then return end
	-- Check if the Mobile Factory Vehicle is valid --
	if MF.ent == nil or MF.ent.valid == false then
		-- Unable to find the Mobile Factory --
		player.print({"", {"gui-description.MFTeleportToLastPos"}})
		if MF.lastSurface ~= nil then
			-- Teleport the Player to the last know position --
			player.teleport({MF.lastPosX,MF.lastPosY}, MF.lastSurface)
		else
			-- Teleport the Player to the spawm point --
			player.teleport({0,0}, "nauvis")
		end
		return
	end
	-- Get the Player direction --
	local direction = player.walking_state.direction
	-- Calcul the future position --
	local position
	if direction == defines.direction.north then
		position = {MF.ent.position.x, MF.ent.position.y -5}
	elseif direction == defines.direction.northeast or direction == defines.direction.east or direction == defines.direction.southeast then
		position = {MF.ent.position.x + 2, MF.ent.position.y}
	elseif direction == defines.direction.south then
		position = {MF.ent.position.x, MF.ent.position.y + 5}
	else
		position = {MF.ent.position.x -5, MF.ent.position.y}
	end
	-- Teleport the Player --
	if MF.ent.surface.can_place_entity{name="character", position=position} then
		player.teleport(position, MF.ent.surface)
	elseif MF.ent.surface.can_place_entity{name="character", position = {MF.ent.position.x + 5, MF.ent.position.y}} then
		player.teleport({MF.ent.position.x + 5, MF.ent.position.y}, MF.ent.surface)
	elseif MF.ent.surface.can_place_entity{name="character", position = {MF.ent.position.x -5, MF.ent.position.y}} then
		player.teleport({MF.ent.position.x - 5, MF.ent.position.y}, MF.ent.surface)
	elseif MF.ent.surface.can_place_entity{name="character", position = {MF.ent.position.x, MF.ent.position.y - 7}} then
		player.teleport({MF.ent.position.x, MF.ent.position.y - 7}, MF.ent.surface)
	else
		player.teleport({MF.ent.position.x, MF.ent.position.y + 7}, MF.ent.surface)
	end
	-- Play the sound --
	player.surface.play_sound{path="MFLeave", position=player.position}
end

-- Teleport the Player to the Driver Seat --
function teleportPlayerToDriverSeat(player)
-- Find the Mobile Factory --
	local MF = getMFBySurface(player.surface)
	if MF == nil then return end
	-- Check if the Mobile Factory Vehicle is valid --
	if MF.ent == nil or MF.ent.valid == false then
		-- Unable to find the Mobile Factory --
		player.print({"", {"gui-description.TPDriverSeatMFNoFound"}})
		return
	end
	-- Check the Mobile Factory Seats --
	if MF.ent.get_driver() ~= nil and MF.ent.get_passenger() ~= nil then
		-- There are already a Driver and a Passenger --
		player.print({"", {"gui-description.TPDriverSeatAlreadyInUse"}})
		return
	elseif MF.ent.get_driver() ~= nil and MF.ent.get_passenger() == nil then
		-- Send the Player to the Passenger Seat --
		player.teleport({0,0}, MF.ent.surface)
		MF.ent.set_passenger(player)
	else
		-- Send the Driver to the Passenger Seat --
		player.teleport({0,0}, MF.ent.surface)
		MF.ent.set_driver(player)
	end
end

-- Teleport the player to another level of the Mobile Factory (Terminal GUI, design document §21.12). --
-- The player arrives next to the terminal of that level, or at its default terminal spot if the --
-- terminal was mined --
function teleportPlayerToLevel(player, MF, key)
	if player == nil or MF == nil then return end
	local surface = MF[key]
	if surface == nil or surface.valid == false then player.print({"", {"gui-description.MFLevelLost"}}) return end
	-- A level at rest can't be entered (Dimensional Anchor, design document §22.6) --
	if ANC.isFrozen(surface) then player.print({"gui-description.AnchorLevelAtRest"}) return end
	local terminal = TRM.get(MF, key)
	local default = TRM.defaultPosition(key)
	local pos = terminal ~= nil and terminal.position or {x=default[1], y=default[2]}
	-- South of the terminal (the console faces south) --
	local target = {x=pos.x, y=pos.y + 2}
	target = surface.find_non_colliding_position("character", target, 10, 0.5) or target
	player.teleport(target, surface)
	player.surface.play_sound{path="MFEnter", position=player.position}
end
