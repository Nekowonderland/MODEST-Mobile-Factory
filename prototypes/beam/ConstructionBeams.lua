------------------------- CONSTRUCTION BEAMS ---------------------------
-- Beams of the Build and the Deconstruction Laser: recoloured copies of the Green Beam --

local function tintAll(value, tint)
	if type(value) ~= "table" then return end
	if value.filename ~= nil and value.tint ~= nil then value.tint = tint end
	for key, child in pairs(value) do
		if key ~= "tint" then tintAll(child, tint) end
	end
end

for name, tint in pairs({BuildBeam={r=0, g=200, b=255}, DeconstructBeam={r=255, g=90, b=0}}) do
	local beam = table.deepcopy(data.raw.beam.GreenBeam)
	beam.name = name
	tintAll(beam.graphics_set, tint)
	-- Many beams at once: quieter than a single Laser --
	beam.working_sound.sound.volume = 0.4
	beam.working_sound.max_sounds_per_type = 2
	data:extend{beam}
end
