-- Construction Lasers (build ghosts / mine marked structures), scripts/objects/construction-laser.lua --
local clT = {}
clT.name = "TechConstructionLaser"
clT.type = "technology"
clT.icon = "__Mobile_Factory__/graphics/icons/BuildLaserE.png"
clT.icon_size = 256
clT.unit = {
	count=10,
	time=60,
	ingredients={
		{"DimensionalSample", 200},
		{"DimensionalCrystal", 1}
	}
}
clT.prerequisites = {"TechItemDrain", "construction-robotics"}
clT.effects = {{type="nothing", effect_description={"description.TechConstructionLaser"}}}
data:extend{clT}
