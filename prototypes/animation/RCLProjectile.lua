-- RCL Projectiles --
local _rclRegistered = {}
function createRCLProjectile(ore)
	if ore == nil or ore.name == nil then return end
	if _rclRegistered[ore.name] then return end
	_rclRegistered[ore.name] = true
	if data.raw.projectile["RCLProjectile-" .. ore.name] then return end
	local icon = ore.icon
	    or (ore.icons and ore.icons[1] and (ore.icons[1].icon or ore.icons[1].filename))
	local iconSize = ore.icon_size
	    or (ore.icons and ore.icons[1] and (ore.icons[1].icon_size or ore.icons[1].size))
	    or 64
	if not icon then icon = "__MODEST_Factory__/graphics/Alpha.png" end
	local ocOP = {}
	ocOP.name = "RCLProjectile-" .. ore.name
	ocOP.type = "projectile"
	ocOP.acceleration = 0
	ocOP.animation = {
		filename = icon,
		size = iconSize,
		draw_as_glow = true,
		frame_count = 1,
		scale = 1/iconSize*32
	}
	data:extend{ocOP}
end

for _, resource in pairs(data.raw.resource) do
	if resource.minable ~= nil then
		if resource.minable.result ~= nil then
			if data.raw.item[resource.minable.result] ~= nil then
				createRCLProjectile(data.raw.item[resource.minable.result])
			elseif data.raw.fluid[resource.minable.result] ~= nil then
				createRCLProjectile(data.raw.fluid[resource.minable.result])
			end
		elseif resource.minable.results ~= nil then
			for _, result in pairs(resource.minable.results) do
				if data.raw.item[result.name] ~= nil then
					createRCLProjectile(data.raw.item[result.name])
				elseif data.raw.fluid[result.name] ~= nil then
					createRCLProjectile(data.raw.fluid[result.name])
				end
			end
		end
	end
end